#!/usr/bin/env bash
# installed_component_smoke.sh — static installed-component smoke check.
#
# Audits an installed SigmaOS Debian root filesystem (mounted read-only or
# read-write) for component-level integrity WITHOUT booting it:
#
#   1. Every package marked "install ok installed" in /var/lib/dpkg/status
#      has a /var/lib/dpkg/info/<pkg>.list whose payload files exist.
#   2. .desktop launchers under /usr/share/applications have Exec targets
#      that resolve to real files (no launcher → missing binary).
#   3. systemd unit files referenced by /etc/systemd/system/*.wants
#      symlinks exist in /usr/lib/systemd/system (or /lib/systemd/system).
#   4. ExecStart= binaries in enabled units exist on disk.
#   5. Optionally (--expect PKG[,PKG...]) asserts key packages are
#      installed — e.g. the sigmaos-base suite members.
#
# This is the static half of the installed-component smoke test: it proves
# required packages/payloads/launchers exist. Dynamic half (actually
# launching apps/services) stays in the QEMU e2e phases.
#
# Usage:
#   installed_component_smoke.sh <rootfs-mount> [--expect pkg1,pkg2] [--json]
#
# Exit: 0 = all checks pass, 1 = failures found, 2 = usage/environment error.

set -u

MNT=""
EXPECT=""
JSON=0
while [ $# -gt 0 ]; do
    case "$1" in
        --expect) EXPECT="${2:-}"; shift 2 ;;
        --json)   JSON=1; shift ;;
        -h|--help) sed -n '2,30p' "$0"; exit 0 ;;
        -*) echo "unknown option: $1" >&2; exit 2 ;;
        *)  [ -z "$MNT" ] && MNT="$1" || { echo "extra arg: $1" >&2; exit 2; }
            shift ;;
    esac
done

[ -n "$MNT" ] || { echo "usage: $0 <rootfs-mount> [--expect pkgs] [--json]" >&2; exit 2; }
[ -f "$MNT/var/lib/dpkg/status" ] || {
    echo "error: $MNT does not look like a Debian rootfs (no var/lib/dpkg/status)" >&2
    exit 2
}

STATUS="$MNT/var/lib/dpkg/status"
INFO="$MNT/var/lib/dpkg/info"
APPS="$MNT/usr/share/applications"
# systemd.unit(5) search order: /etc, /run, /usr/local/lib, /usr/lib, /lib.
UNIT_DIRS=(
    "$MNT/etc/systemd/system"
    "$MNT/run/systemd/system"
    "$MNT/usr/local/lib/systemd/system"
    "$MNT/usr/lib/systemd/system"
    "$MNT/lib/systemd/system"
)

fail=0; warn=0; checked_pkgs=0; checked_files=0; checked_desktops=0; checked_units=0
report() { # level msg
    if [ "$JSON" = 1 ]; then
        esc="$(printf '%s' "$2" | sed 's/\\/\\\\/g; s/"/\\"/g')"
        printf '{"level":"%s","message":"%s"}\n' "$1" "$esc"
    else
        printf '%-4s %s\n' "$1" "$2"
    fi
}

# --- 1. dpkg payload integrity ---------------------------------------------
cur_pkg=""
while IFS= read -r line; do
    case "$line" in
        Package:\ *) cur_pkg="${line#Package: }" ;;
        Status:\ install\ ok\ installed)
            [ -n "$cur_pkg" ] || continue
            checked_pkgs=$((checked_pkgs+1))
            # Multiarch systems store lists as <pkg>.list or <pkg>:<arch>.list.
            lists="$(find "$INFO" -maxdepth 1 \( -name "$cur_pkg.list" -o -name "${cur_pkg}:*.list" \) 2>/dev/null)"
            if [ -z "$lists" ]; then
                # Some packages may lack .list; warn, not fail.
                warn=$((warn+1))
                report WARN "no .list for installed package: $cur_pkg"
                cur_pkg=""
                continue
            fi
            # Conffiles are admin-mutable by definition (dpkg may leave them
            # absent after admin removal or never write them), so a missing
            # conffile is drift, not payload corruption — warn, don't fail.
            conf_files="$(find "$INFO" -maxdepth 1 \( -name "$cur_pkg.conffiles" -o -name "${cur_pkg}:*.conffiles" \) 2>/dev/null)"
            conf="$(printf '%s\n' "$conf_files" | while IFS= read -r cf; do [ -n "$cf" ] && cat "$cf"; done)"
            while IFS= read -r f; do
                [ -n "$f" ] || continue
                case "$f" in /*) ;; *) continue ;; esac
                checked_files=$((checked_files+1))
                [ -e "$MNT$f" ] || [ -L "$MNT$f" ] || {
                    # /var is runtime state — admin/runtime cleanup is expected
                    # drift; only payload under /usr|/bin|/sbin|/etc|/lib is a
                    # hard integrity failure.
                    case "$f" in
                        /var/*) warn=$((warn+1)); report WARN "missing runtime path: $cur_pkg -> $f" ;;
                        *)
                            # Conffile itself, or a directory that only
                            # holds conffiles (dpkg drops emptied dirs).
                            if printf '%s\n' "$conf" | grep -qxF "$f" \
                                || printf '%s\n' "$conf" | awk -v p="$f/" 'index($0,p)==1{f=1} END{exit !f}'; then
                                warn=$((warn+1)); report WARN "missing conffile: $cur_pkg -> $f"
                            else
                                fail=$((fail+1)); report FAIL "missing payload: $cur_pkg -> $f"
                            fi ;;
                    esac
                }
            done < <(printf '%s\n' "$lists" | while IFS= read -r lf; do [ -n "$lf" ] && cat "$lf"; done)
            cur_pkg=""
            ;;
        Status:\ *) cur_pkg="" ;;
    esac
done < "$STATUS"

# --- 2. .desktop launcher Exec targets --------------------------------------
if [ -d "$APPS" ]; then
    for d in "$APPS"/*.desktop; do
        [ -f "$d" ] || continue
        checked_desktops=$((checked_desktops+1))
        # Extract Exec= value; strip field codes (%f %u etc) and env prefixes.
        exec_line="$(grep -m1 '^Exec=' "$d" | cut -d= -f2-)"
        [ -n "$exec_line" ] || continue
        # First token is the command; skip env assignments and flatpak/dbus wrappers.
        cmd="$(printf '%s' "$exec_line" | awk '{for(i=1;i<=NF;i++){if($i !~ /=/){print $i; exit}}}')"
        case "$cmd" in
            /usr/bin/*|/usr/local/bin/*|/bin/*|/sbin/*|/usr/sbin/*)
                [ -e "$MNT$cmd" ] || {
                    fail=$((fail+1))
                    report FAIL "desktop launcher points to missing binary: $(basename "$d") -> $cmd"
                } ;;
            flatpak|dbus-launch|env|sh|bash|"" ) : ;;  # wrappers — skip deep check
            *)
                # bare command name — verify it exists in PATH dirs
                found=0
                for p in /usr/bin /usr/local/bin /bin; do
                    [ -e "$MNT$p/$cmd" ] && { found=1; break; }
                done
                [ "$found" = 1 ] || {
                    warn=$((warn+1))
                    report WARN "desktop launcher bare command not found: $(basename "$d") -> $cmd"
                } ;;
        esac
    done
fi

# --- 3+4. enabled systemd units + ExecStart binaries ------------------------
if [ -d "$MNT/etc/systemd/system" ]; then
    for link in "$MNT/etc/systemd/system"/*.wants/*; do
        [ -L "$link" ] || [ -f "$link" ] || continue
        # Resolve unit file across the systemd.unit(5) search path. The wants
        # symlink may point at any of these dirs (e.g. /usr/local/lib for
        # SigmaOS-shipped units), so search rather than trusting one root.
        unit="$(basename "$link")"
        checked_units=$((checked_units+1))
        # Template instances (getty@tty1.service) are backed by the template
        # unit file (getty@.service) — check the instance name first, then
        # the template name across the systemd.unit(5) search path.
        cands=("$unit")
        case "$unit" in *@*.service) cands+=("${unit%%@*}@.service") ;; esac
        unit_path=""
        for cand in "${cands[@]}"; do
            for d in "${UNIT_DIRS[@]}"; do
                [ -f "$d/$cand" ] && { unit_path="$d/$cand"; break 2; }
            done
        done
        if [ ! -f "$unit_path" ]; then
            fail=$((fail+1))
            report FAIL "enabled unit has no unit file: $unit"
            continue
        fi
        # Check ExecStart= absolute-path binaries exist. systemd prefixes
        # (@ - : + ! and combos) must be stripped BEFORE the absolute-path
        # test, otherwise "-/usr/bin/x" slips through unchecked.
        while IFS= read -r ex; do
            [ -n "$ex" ] || continue
            p="$(printf '%s' "$ex" | sed 's/^[-@:+!]*//' | awk '{print $1}')"
            case "$p" in
                /*)
                    [ -e "$MNT$p" ] || {
                        fail=$((fail+1))
                        report FAIL "unit ExecStart binary missing: $unit -> $p"
                    } ;;
            esac
        done < <(grep -h '^ExecStart=' "$unit_path" 2>/dev/null | sed 's/^ExecStart=//')
    done
fi

# --- 5. expected packages ----------------------------------------------------
if [ -n "$EXPECT" ]; then
    IFS=',' read -ra pkgs <<< "$EXPECT"
    for p in "${pkgs[@]}"; do
        p="$(printf '%s' "$p" | tr -d ' ')"
        [ -n "$p" ] || continue
        if grep -A12 "^Package: $p\$" "$STATUS" | grep -q 'Status: install ok installed'; then
            report OK "expected package installed: $p"
        else
            fail=$((fail+1))
            report FAIL "expected package NOT installed: $p"
        fi
    done
fi

# --- summary ------------------------------------------------------------------
if [ "$JSON" = 1 ]; then
    printf '{"summary":{"packages":%d,"files":%d,"desktops":%d,"units":%d,"failures":%d,"warnings":%d}}\n' \
        "$checked_pkgs" "$checked_files" "$checked_desktops" "$checked_units" "$fail" "$warn"
else
    echo "---"
    echo "smoke check: $checked_pkgs packages, $checked_files payload files, $checked_desktops desktop launchers, $checked_units enabled units"
    echo "result: $fail failure(s), $warn warning(s)"
fi
[ "$fail" -eq 0 ]
