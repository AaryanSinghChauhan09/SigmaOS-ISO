#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# qemu_debian_install_e2e.sh — unattended Debian-installer install test.
#
# Phase A: extracts the d-i kernel/initrd from the ISO, serves a CI-only
# preseed over user-mode networking (the shipped preseed.cfg plus a
# throwaway user password — the shipped file still never bakes
# credentials), attaches a blank virtio disk, and boots with
# auto=true priority=critical. Waits for "Installation complete", lets
# the installer reboot into the installed system, then powers down.
#
# Phase B: mounts the installed disk read-only via loop devices and
# requires Debian release markers, the sigmaos user, a kernel+initrd in
# /boot, and GRUB config. Patches console=ttyS0 into the installed
# grub.cfg so the serial console works.
#
# Phase C: boots the installed disk under the same firmware and requires
# a login prompt on serial — proving GRUB + LVM root actually boot.
#
# Phase D: re-inspects the installed disk and requires the first-boot
# sigmaos-debian-extras unit to have installed sigmaos-base, then runs
# the static installed-component smoke check. Before unmounting it also
# installs a oneshot e2e-apt-upgrade.service.
#
# Phase E: boots the installed disk a second time; the injected unit runs
# `apt-get update && apt-get -y dist-upgrade` and writes
# E2E_UPGRADE_RC=<rc> to the serial console. Requires rc=0 — proving the
# installed system's apt sources (trixie + trixie-sigmaos overlay),
# keyring, and needrestart/timeshift hooks survive a real upgrade.
# Skip with SIGMAOS_E2E_SKIP_UPGRADE=1.
#
# Firmware: SIGMAOS_E2E_FIRMWARE=uefi boots the ISO's own EFI path
# (OVMF + cdrom) instead of direct -kernel boot. The ISO is patched
# first: serial console lines and the CI preseed parameters are injected
# into the d-i "Install" menuentry inside the El Torito EFI image, then
# the ISO is rebuilt with xorriso -boot_image any replay. Phase B/C then
# run under OVMF as well.
#
# Requires: qemu-system-x86_64, qemu-img, xorriso/bsdtar/7z, python3,
#           cpio, sudo (passwordless), losetup/util-linux, kpartx or
#           loop partition scanning, mtools (UEFI path only), OVMF
#           firmware files (UEFI path only). Runs under TCG when KVM
#           is absent.
#
# Usage: qemu_debian_install_e2e.sh <iso> [workdir] [install-timeout] [boot-timeout]
set -euo pipefail

ISO="${1:?usage: qemu_debian_install_e2e.sh <iso> [workdir] [install-timeout] [boot-timeout]}"
WORK="${2:-$(mktemp -d /tmp/sigmaos-deb-e2e-XXXXXX)}"
INSTALL_TIMEOUT="${3:-5400}"
BOOT_TIMEOUT="${4:-900}"
FIRMWARE="${SIGMAOS_E2E_FIRMWARE:-bios}"
case "$FIRMWARE" in bios|uefi) ;; *) echo "SIGMAOS_E2E_FIRMWARE must be bios or uefi" >&2; exit 2 ;; esac
LOOP=""
QEMU_PID=""
PRESEED_SRC="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)/iso/debian-live/config/includes.installer/preseed.cfg"

SOCK="$WORK/serial.sock"
MON_SOCK="$WORK/monitor.sock"
CHARDNV_LOG="$WORK/serial-chardev.log"
QEMU_ERR="$WORK/qemu.err"
INSTALL_LOG="$WORK/install-serial.log"
BOOT_LOG="$WORK/boot-serial.log"
DISK="$WORK/installdisk.img"
HTTP_PORT="${SIGMAOS_E2E_HTTP_PORT:-18923}"

[[ -f "$ISO" ]] || { echo "ISO not found: $ISO" >&2; exit 1; }
[[ -f "$PRESEED_SRC" ]] || { echo "shipped preseed.cfg not found: $PRESEED_SRC" >&2; exit 1; }
mkdir -p "$WORK"
: > "$INSTALL_LOG"; : > "$CHARDNV_LOG"; : > "$QEMU_ERR"
rm -f "$SOCK" "$MON_SOCK"

extract_file() {
    local rel="$1" out="$2"
    if command -v xorriso >/dev/null 2>&1; then
        xorriso -osirrox on -indev "$ISO" -extract "/$rel" "$out" >/dev/null
    elif command -v bsdtar >/dev/null 2>&1; then
        bsdtar -xOf "$ISO" "/$rel" > "$out"
    elif command -v 7z >/dev/null 2>&1; then
        7z e -so "$ISO" "$rel" > "$out"
    else
        echo "no ISO extraction tool" >&2; return 1
    fi
}

# --- locate the d-i kernel/initrd -------------------------------------------
KERNEL_REL=""; INITRD_REL=""
for cand in \
    "install.amd/vmlinuz install.amd/initrd.gz" \
    "install/vmlinuz install/initrd.gz" \
    "dists/trixie/main/installer-amd64/current/images/netboot/debian-installer/amd64/linux dists/trixie/main/installer-amd64/current/images/netboot/debian-installer/amd64/initrd.gz"; do
    set -- $cand
    ktmp="$WORK/probe-k"; itmp="$WORK/probe-i"
    if extract_file "$1" "$ktmp" 2>/dev/null && [[ -s "$ktmp" ]] \
        && extract_file "$2" "$itmp" 2>/dev/null && [[ -s "$itmp" ]]; then
        KERNEL_REL="$1"; INITRD_REL="$2"
        mv "$ktmp" "$WORK/vmlinuz"; mv "$itmp" "$WORK/initrd"
        break
    fi
done
[[ -n "$KERNEL_REL" ]] || { echo "no d-i kernel/initrd found in ISO" >&2; exit 1; }
echo "d-i payload: $KERNEL_REL + $INITRD_REL"

# --- CI preseed --------------------------------------------------------------
# The shipped preseed stays credential-free; CI appends a throwaway
# password so the install is fully unattended. Never shipped in the ISO.
cat "$PRESEED_SRC" > "$WORK/preseed-ci.cfg"
cat >> "$WORK/preseed-ci.cfg" <<'EOF'

# --- CI-only additions (generated by qemu_debian_install_e2e.sh) ---
d-i passwd/user-password password ci-e2e-not-a-secret
d-i passwd/user-password-again password ci-e2e-not-a-secret
d-i user-setup/crypt-shares-user-setup boolean false
# The d-i kernel/initrd is booted directly; cdrom-detect cannot mount
# the attached live ISO as installer media and would otherwise loop on
# the "Retry mounting installation media?" prompt forever (auto=true
# keeps answering the default Yes). Decline the retry so the install
# proceeds via the preseeded network mirror instead.
d-i cdrom-detect/retry boolean false
d-i cdrom-detect/manual_config boolean false
# CI-only: the QEMU target disk is virtio (/dev/vda). Answer the
# "GRUB boot device" prompt without touching the shipped preseed —
# real hardware still gets the interactive chooser.
d-i grub-installer/only_debian boolean true
# with_other_os keeps the boot-device chooser on the simple path when
# os-prober finds nothing; harmless on a blank disk.
d-i grub-installer/with_other_os boolean true
d-i grub-installer/bootdev string /dev/vda
# The installed system inherits the live rootfs's /etc/apt/sources.list,
# whose first entry points at the (now absent) live medium. apt-get update
# fails fatally on it ("does not have a Release file"), which also breaks
# first-boot sigmaos-debian-extras.service. Strip dead live/cdrom entries.
# NOTE: the late_command itself is emitted AFTER this heredoc — debconf
# keeps only the last value for a key, and the generated command must be
# the complete merged form (see below).
EOF

# late_command override: debconf keeps only the LAST value for a key, so
# this appended line replaces the shipped preseed's late_command entirely.
# It must therefore carry the full command — the live-medium/cdrom strip
# plus, when SIGMAOS_DEB_REPO_URL is set, the sigmaos.list overlay-source
# write. This mirrors build_debian_live.sh's WORK_ROOT preseed rewrite:
# the e2e boots d-i with preseed/url= pointing at THIS generated file, so
# the media's shipped preseed.cfg (with the build-time injection) is never
# consulted and the overlay source must be re-injected here.
late_cmd="in-target sh -c 'sed -i -e \"/run\\/live\\/medium/d\" -e \"/^deb .*cdrom:/d\" /etc/apt/sources.list"
if [[ -n "${SIGMAOS_DEB_REPO_URL:-}" ]]; then
    late_cmd+="; printf \"%s\\n\" \"deb [signed-by=/usr/share/keyrings/sigmaos-archive-keyring.gpg] $SIGMAOS_DEB_REPO_URL trixie-sigmaos main\" \"deb [signed-by=/usr/share/keyrings/sigmaos-archive-keyring.gpg] $SIGMAOS_DEB_REPO_URL trixie-sigmaos-security main\" > /etc/apt/sources.list.d/sigmaos.list'"
else
    late_cmd+="'"
    echo "warning: SIGMAOS_DEB_REPO_URL unset — preseed will not write sigmaos.list; Phase B will fail on overlay-source check" >&2
fi
printf 'd-i preseed/late_command string %s\n' "$late_cmd" >> "$WORK/preseed-ci.cfg"

# --- serve preseed over user-mode networking ---------------------------------
(cd "$WORK" && python3 -m http.server "$HTTP_PORT" --bind 0.0.0.0 >/dev/null 2>&1) &
HTTP_PID=$!
cleanup() {
    [[ -n "${QEMU_PID:-}" ]] && { kill "$QEMU_PID" 2>/dev/null || true; wait "$QEMU_PID" 2>/dev/null || true; }
    kill "$HTTP_PID" 2>/dev/null || true
}
trap cleanup EXIT
sleep 1
kill -0 "$HTTP_PID" 2>/dev/null || { echo "preseed http server failed to start" >&2; exit 1; }

# Best-effort post-mortem: when Phase A fails, mount the partially
# installed disk and copy the target's installer/apt logs into
# $WORK/diag-target so CI artifacts carry the real error instead of only
# the curses screen on serial. Never fails the run itself.
dump_target_logs() {
    local loop vg root_part="" root_fstype="" root_sz=0 dev fstype sz mnt
    mnt="$WORK/diag-mnt"
    loop="$(sudo losetup -fP --show "$DISK" 2>/dev/null)" || return 0
    sudo vgchange -ay >/dev/null 2>&1 || true
    vg="$(sudo pvs --noheadings -o vg_name,pv_name 2>/dev/null \
        | awk -v l="$loop" '$2 ~ ("^" l) {print $1; exit}')"
    while read -r dev; do
        [[ -n "$dev" ]] || continue
        fstype="$(sudo blkid -s TYPE -o value "$dev" 2>/dev/null || true)"
        case "$fstype" in ext4|btrfs|xfs) ;; *) continue ;; esac
        sz=$(sudo blockdev --getsz64 "$dev" 2>/dev/null || echo 0)
        if [[ "$dev" == *root* && "$root_part" != *root* ]]; then
            root_part="$dev"; root_fstype="$fstype"; root_sz=$sz; continue
        fi
        if [[ "$dev" == *root* || "$root_part" == *root* ]]; then continue; fi
        if [[ -z "$root_part" || "$sz" -gt "$root_sz" ]]; then
            root_part="$dev"; root_fstype="$fstype"; root_sz=$sz
        fi
    done < <(if [[ -n "$vg" ]]; then sudo lvs -o lv_path --noheadings "$vg" 2>/dev/null || true; fi)
    for dev in /dev/mapper/*; do
        [[ -b "$dev" ]] || continue
        fstype="$(sudo blkid -s TYPE -o value "$dev" 2>/dev/null || true)"
        case "$fstype" in ext4|btrfs|xfs) ;; *) continue ;; esac
        sz=$(sudo blockdev --getsz64 "$dev" 2>/dev/null || echo 0)
        if [[ -z "$root_part" || "$sz" -gt "$root_sz" ]]; then
            root_part="$dev"; root_fstype="$fstype"; root_sz=$sz
        fi
    done
    if [[ -z "$root_part" ]]; then
        while read -r dev fstype; do
            [[ "$fstype" == ext4 || "$fstype" == btrfs || "$fstype" == xfs ]] || continue
            sz=$(sudo blockdev --getsz64 "$dev" 2>/dev/null || echo 0)
            if [[ "$sz" -gt "$root_sz" ]]; then root_part="$dev"; root_fstype="$fstype"; root_sz=$sz; fi
        done < <(sudo blkid -o device,type ${loop}* 2>/dev/null || true)
    fi
    [[ -n "$root_part" ]] || { sudo losetup -d "$loop"; return 0; }
    sudo mkdir -p "$mnt"
    local mounted=""
    if [[ "$root_fstype" == "btrfs" ]]; then
        for opt in "" "-o subvol=@" "-o subvol=@root" "-o subvol=root"; do
            sudo umount "$mnt" 2>/dev/null || true
            if sudo mount $opt "$root_part" "$mnt" 2>/dev/null \
                && sudo test -f "$mnt/etc/os-release"; then mounted=1; break; fi
        done
    else
        sudo mount "$root_part" "$mnt" 2>/dev/null && mounted=1
    fi
    if [[ -n "$mounted" ]]; then
        mkdir -p "$WORK/diag-target"
        for p in var/log/syslog var/log/installer var/log/apt var/log/partman \
                 var/log/alternatives.log var/log/dpkg.log var/log/bootstrap.log; do
            [[ -e "$mnt/$p" ]] && sudo cp -a "$mnt/$p" "$WORK/diag-target/" 2>/dev/null || true
        done
        sudo umount "$mnt" 2>/dev/null || true
        echo "target diagnostics copied to $WORK/diag-target"
    fi
    [[ -n "$vg" ]] && sudo vgchange -an "$vg" >/dev/null 2>&1 || true
    sudo losetup -d "$loop" 2>/dev/null || true
    return 0
}

# --- optional UEFI path: patch the ISO's GRUB config --------------------------
# Direct -kernel boot cannot present EFI firmware to d-i, so a UEFI install
# must go through the ISO's own El Torito EFI image under OVMF. The efi.img
# El Torito image contains only bootx64.efi — GRUB reads its config from
# /boot/grub/grub.cfg on the medium itself. That file gets serial console
# lines and the CI preseed on the d-i "Install" menuentry only, then the ISO
# is rebuilt preserving all boot records.
ISO_TO_BOOT="$ISO"
OVMF_CODE=""; OVMF_VARS=""
if [[ "$FIRMWARE" == "uefi" ]]; then
    for cand in /usr/share/OVMF/OVMF_CODE_4M.fd /usr/share/qemu/OVMF_CODE.fd \
                /usr/share/OVMF/OVMF_CODE.fd; do
        [[ -f "$cand" ]] && { OVMF_CODE="$cand"; break; }
    done
    for cand in /usr/share/OVMF/OVMF_VARS_4M.fd /usr/share/qemu/OVMF_VARS.fd \
                /usr/share/OVMF/OVMF_VARS.fd; do
        [[ -f "$cand" ]] && { OVMF_VARS="$cand"; break; }
    done
    [[ -n "$OVMF_CODE" && -n "$OVMF_VARS" ]] \
        || { echo "UEFI path requires OVMF firmware files" >&2; exit 1; }

    TREE="$WORK/iso-tree"
    xorriso -osirrox on -indev "$ISO" -extract / "$TREE" >/dev/null
    chmod -R u+w "$TREE"
    GRUB_DIR=""
    for p in boot/grub grub; do
        [[ -f "$TREE/$p/grub.cfg" ]] && { GRUB_DIR="$TREE/$p"; break; }
    done
    [[ -n "$GRUB_DIR" ]] || { echo "no grub.cfg found on ISO medium" >&2; find "$TREE" -name 'grub.cfg' >&2; exit 1; }
    echo "UEFI grub dir: ${GRUB_DIR#"$TREE"/}"

    # live-build splits the menu: grub.cfg sources live.cfg entries plus
    # install_start.cfg ('Start installer' menuentry). Patch both: serial
    # console + default=Start-installer in grub.cfg, CI preseed on the
    # installer's linux line.
    HTTP_PORT="$HTTP_PORT" GRUB_DIR="$GRUB_DIR" python3 - <<'PY'
import os, re, sys
port = os.environ["HTTP_PORT"]
gdir = os.environ["GRUB_DIR"]
extra = (" auto=true priority=critical "
         f"preseed/url=http://10.0.2.2:{port}/preseed-ci.cfg "
         "console=ttyS0,115200n8")

def load(name):
    p = os.path.join(gdir, name)
    return p, open(p, encoding="utf-8", errors="replace").read().splitlines()

# --- install_start*.cfg: append preseed to EVERY linux line --------------
# live-build generates install_start.cfg from the gui or text variant;
# patch every candidate file and every entry so whichever menuentry the
# default index lands on carries the CI preseed + serial console.
import glob
start_files = sorted(glob.glob(os.path.join(gdir, "install_start*.cfg")))
if not start_files:
    sys.exit("no install_start*.cfg found under grub dir")
for start_path in start_files:
    _, slines = load(os.path.basename(start_path))
    for i, ln in enumerate(slines):
        if re.match(r'\s*(linux|linuxefi)\s', ln) and 'preseed/url=' not in ln:
            # Keep d-i params before the ' --- ' boot-param separator.
            if ' --- ' in ln:
                head, tail = ln.split(' --- ', 1)
                slines[i] = head.rstrip() + extra + ' --- ' + tail
            else:
                slines[i] = ln.rstrip() + extra
    open(start_path, "w").write("\n".join(slines) + "\n")

# --- grub.cfg: serial console, default = 'Start installer' ---------------
gpath, glines = load("grub.cfg")

# Count the top-level menuentries GRUB registers before the sourced
# install_start*.cfg file. Sourced files may themselves contribute
# entries (live-build can emit live.cfg), so resolve `source` lines
# recursively: each source's entries count at the position it appears.
def scan(lines, seen):
    """Returns (index of first install_start entry or None,
    total top-level entries)."""
    idx = None
    total = 0
    depth = 0
    for ln in lines:
        stripped = ln.strip()
        if depth == 0:
            if re.match(r'menuentry\b', stripped):
                total += 1
            else:
                m = re.match(r'source\s+(\S+)', stripped)
                if m:
                    target = m.group(1)
                    if re.match(r'.*install_start', target):
                        if idx is None:
                            idx = total
                    elif target not in seen:
                        tp = os.path.join(gdir, os.path.basename(target))
                        if os.path.isfile(tp):
                            seen.add(target)
                            _, tl = load(os.path.basename(tp))
                            sub_idx, sub_total = scan(tl, seen)
                            if idx is None and sub_idx is not None:
                                idx = total + sub_idx
                            total += sub_total
        depth += ln.count('{') - ln.count('}')
    return idx, total

default_idx, _ = scan(glines, set())
if default_idx is None:
    sys.exit("no install_start source line in grub.cfg")
serial = [
    "",
    "# CI e2e: serial console for unattended UEFI install",
    "serial --unit=0 --speed=115200",
    "terminal_input serial console",
    "terminal_output serial console",
    f"set default={default_idx}",
    # config.cfg sets no timeout; without an explicit value GRUB can sit
    # at the menu forever. Force a short countdown so the default entry
    # always boots.
    "set timeout=10",
]
out = []
inserted = False
for ln in glines:
    out.append(ln)
    if not inserted and re.match(r'\s*source\s+/boot/grub/config\.cfg', ln):
        out.extend(serial)
        inserted = True
if not inserted:
    out = serial + [""] + out
# Drop any pre-existing default=/timeout= so ours wins (ours sits after
# config.cfg; a later grub.cfg line could otherwise override it).
kept = []
for ln in out:
    if re.match(r'\s*set\s+default\s*=', ln) and ln not in serial:
        continue
    if re.match(r'\s*set\s+timeout\s*=', ln) and ln not in serial:
        continue
    kept.append(ln)
open(gpath, "w").write("\n".join(kept) + "\n")
PY

    # Rebuild the ISO replacing the patched grub files.
    TOUCHED=("$GRUB_DIR/grub.cfg")
    for f in "$GRUB_DIR"/install_start*.cfg; do
        [[ -f "$f" ]] && TOUCHED+=("$f")
    done
    XARGS=()
    for f in "${TOUCHED[@]}"; do
        rel="${f#"$TREE"/}"
        # -map overwrites an existing ISO path; -rm would swallow the
        # following -map args as removal paths, so it must not be used.
        XARGS+=(-map "$f" "/$rel")
    done
    ISO_TO_BOOT="$WORK/iso-uefi.iso"
    xorriso -indev "$ISO" -outdev "$ISO_TO_BOOT" \
        -boot_image any replay "${XARGS[@]}" >/dev/null
    echo "UEFI ISO patched: $ISO_TO_BOOT"
fi

qemu-img create -f raw "$DISK" 16G >/dev/null

QEMU_ACCEL=()
if [[ -w /dev/kvm ]]; then QEMU_ACCEL=(-enable-kvm -cpu host); else QEMU_ACCEL=(-machine accel=tcg); fi

# OVMF needs a writable vars copy per boot.
OVMF_VARS_COPY=""
if [[ "$FIRMWARE" == "uefi" ]]; then
    OVMF_VARS_COPY="$WORK/OVMF_VARS.fd"
    cp "$OVMF_VARS" "$OVMF_VARS_COPY"
fi

QEMU_PID=""
if [[ "$FIRMWARE" == "uefi" ]]; then
    qemu-system-x86_64 \
        "${QEMU_ACCEL[@]}" \
        -m 3072 -smp 2 \
        -display none -monitor "unix:$MON_SOCK,server,nowait" \
        -serial "file:$INSTALL_LOG" \
        -drive if=pflash,format=raw,readonly=on,file="$OVMF_CODE" \
        -drive if=pflash,format=raw,file="$OVMF_VARS_COPY" \
        -drive "file=$DISK,if=virtio,format=raw" \
        -cdrom "$ISO_TO_BOOT" \
        -netdev user,id=n0 -device virtio-net-pci,netdev=n0 \
        -no-reboot &
else
    qemu-system-x86_64 \
        "${QEMU_ACCEL[@]}" \
        -m 3072 -smp 2 \
        -display none -monitor "unix:$MON_SOCK,server,nowait" \
        -serial "file:$INSTALL_LOG" \
        -drive "file=$DISK,if=virtio,format=raw" \
        -cdrom "$ISO_TO_BOOT" \
        -netdev user,id=n0 -device virtio-net-pci,netdev=n0 \
        -kernel "$WORK/vmlinuz" -initrd "$WORK/initrd" \
        -append "auto=true priority=critical preseed/url=http://10.0.2.2:$HTTP_PORT/preseed-ci.cfg grub-installer/only_debian=true grub-installer/with_other_os=true grub-installer/bootdev=/dev/vda console=ttyS0,115200n8" \
        -no-reboot &
fi
QEMU_PID=$!

qemu_powerdown() {
    python3 - "$MON_SOCK" <<'PY' 2>/dev/null || true
import socket, sys
s = socket.socket(socket.AF_UNIX)
s.connect(sys.argv[1])
s.sendall(b"system_powerdown\n")
s.close()
PY
}

echo "Phase A: unattended install (timeout ${INSTALL_TIMEOUT}s)"
elapsed=0
install_done=0
while (( elapsed < INSTALL_TIMEOUT )); do
    # d-i's final "Installation complete" slide is curses-rendered and can
    # be split by escape codes on serial; the reliable end-of-install
    # signals are the kernel reboot/poweroff printks (with -no-reboot QEMU
    # exits right after) and the shutdown banner.
    if grep -Eq 'Installation complete|reboot: system|reboot: Restarting system|reboot: Power down|Power down|Please remove the installation medium|The system is going down' "$INSTALL_LOG"; then
        install_done=1; break
    fi
    # d-i reports fatal step failures on serial even at critical priority.
    # A mount-media dialog means the install medium is missing/broken and
    # the run can never proceed — fail fast instead of burning the timeout.
    if grep -Eq 'Installation step failed|Unable to install|Go to shell|installation media couldn.t be mounted|Retry mounting installation media|make the newly installed system bootable|Boot disk:' "$INSTALL_LOG"; then
        echo "installer reported a failure:" >&2
        tail -40 "$INSTALL_LOG" >&2
        dump_target_logs
        exit 1
    fi
    if ! kill -0 "$QEMU_PID" 2>/dev/null; then
        # QEMU exits on the installer's final reboot (-no-reboot). The
        # serial file may flush the shutdown markers in the same instant
        # the process dies, so re-check for completion before failing.
        if grep -Eq 'Installation complete|reboot: system|reboot: Restarting system|reboot: Power down|Power down|Please remove the installation medium|The system is going down' "$INSTALL_LOG"; then
            install_done=1; break
        fi
        echo "qemu exited during install" >&2; tail -40 "$INSTALL_LOG" >&2; dump_target_logs; exit 1
    fi
    sleep 10; elapsed=$((elapsed + 10))
done
(( install_done )) || { echo "install timed out after ${INSTALL_TIMEOUT}s" >&2; tail -60 "$INSTALL_LOG" >&2; dump_target_logs; exit 1; }
echo "install finished after ~${elapsed}s; letting installed system boot"

# Grace period for the installed system to come up, then power down.
grace=0
while (( grace < 240 )); do
    if grep -Eq 'login:|Reached target (Multi-User|Graphical)' "$INSTALL_LOG"; then break; fi
    # With -no-reboot + direct -kernel boot, QEMU exits at the installer
    # reboot rather than booting the installed system — don't wait out
    # the full grace period for a login prompt that cannot appear.
    kill -0 "$QEMU_PID" 2>/dev/null || break
    sleep 10; grace=$((grace + 10))
done
qemu_powerdown
for _ in $(seq 1 30); do kill -0 "$QEMU_PID" 2>/dev/null || break; sleep 2; done
kill "$QEMU_PID" 2>/dev/null || true; wait "$QEMU_PID" 2>/dev/null || true
QEMU_PID=""
echo "Phase A complete."

# --- Phase B: verify installed filesystem ------------------------------------
echo "Phase B: verifying installed filesystem"
sudo -n true 2>/dev/null || { echo "passwordless sudo required for disk inspection" >&2; exit 1; }
LOOP="$(sudo losetup -fP --show "$DISK")"
cleanup_loop() { sudo losetup -d "$LOOP" 2>/dev/null || true; }
trap 'cleanup_loop; cleanup' EXIT
sleep 1

# The shipped preseed uses partman lvm, so the root filesystem lives on an
# LVM logical volume, not a partition. Activate VG(s) on the loop device
# and pick the root LV (name match first, then largest). The filesystem
# may be ext4 or btrfs depending on the partman recipe — accept both,
# plus xfs for safety. Fall back to scanning the loop partitions.
sudo vgchange -ay >/dev/null 2>&1 || true
VG_NAME=""
VG_NAME="$(sudo pvs --noheadings -o vg_name,pv_name 2>/dev/null \
    | awk -v loop="$LOOP" '$2 ~ ("^" loop) {print $1; exit}')"
ROOT_PART=""; ROOT_FSTYPE=""; ROOT_SZ=0
consider() { # $1=device — sets ROOT_* if it looks like a root fs
    local dev="$1" fstype sz
    fstype="$(sudo blkid -s TYPE -o value "$dev" 2>/dev/null || true)"
    case "$fstype" in ext4|btrfs|xfs) ;; *) return ;; esac
    sz=$(sudo blockdev --getsz64 "$dev" 2>/dev/null || echo 0)
    # Prefer a volume whose name says 'root'; otherwise largest wins.
    if [[ "$dev" == *root* && "$ROOT_PART" != *root* ]]; then
        ROOT_PART="$dev"; ROOT_FSTYPE="$fstype"; ROOT_SZ=$sz; return
    fi
    if [[ "$dev" != *root* && "$ROOT_PART" == *root* ]]; then return; fi
    if [[ -z "$ROOT_PART" || "$sz" -gt "$ROOT_SZ" ]]; then
        ROOT_PART="$dev"; ROOT_FSTYPE="$fstype"; ROOT_SZ=$sz
    fi
}
while read -r dev; do [[ -n "$dev" ]] && consider "$dev"; done \
    < <(if [[ -n "$VG_NAME" ]]; then sudo lvs -o lv_path --noheadings "$VG_NAME" 2>/dev/null || true; fi)
# mapper device nodes can lag vgchange slightly — also scan /dev/mapper.
for dev in /dev/mapper/*; do [[ -b "$dev" ]] && consider "$dev"; done
if [[ -z "$ROOT_PART" ]]; then
    while read -r dev fstype; do
        [[ "$fstype" == ext4 || "$fstype" == btrfs || "$fstype" == xfs ]] || continue
        sz=$(sudo blockdev --getsz64 "$dev" 2>/dev/null || echo 0)
        if [[ "$sz" -gt "$ROOT_SZ" ]]; then ROOT_PART="$dev"; ROOT_FSTYPE="$fstype"; ROOT_SZ=$sz; fi
    done < <(sudo blkid -o device,type ${LOOP}* 2>/dev/null || true)
fi
[[ -n "$ROOT_PART" ]] || {
    echo "no root filesystem found on $LOOP (VG=${VG_NAME:-none})" >&2
    sudo fdisk -l "$LOOP" >&2 || true
    sudo pvs >&2 || true
    sudo lvs -a -o lv_name,vg_name,lv_path >&2 2>/dev/null || true
    sudo blkid ${LOOP}* /dev/mapper/* >&2 2>/dev/null || true
    exit 1
}
echo "root filesystem: $ROOT_PART ($ROOT_FSTYPE)"
MNT="$WORK/mnt"
sudo mkdir -p "$MNT"
# btrfs installs may keep / in a subvolume (@, @root, root). Try the
# plain mount first, then each common subvolume name until os-release
# appears at the mount root.
mounted=""
if [[ "$ROOT_FSTYPE" == "btrfs" ]]; then
    for opt in "" "-o subvol=@" "-o subvol=@root" "-o subvol=root"; do
        sudo umount "$MNT" 2>/dev/null || true
        if sudo mount $opt "$ROOT_PART" "$MNT" 2>/dev/null \
            && sudo test -f "$MNT/etc/os-release"; then
            mounted="$opt"; break
        fi
    done
else
    sudo mount "$ROOT_PART" "$MNT" && mounted="plain"
fi
[[ -n "$mounted" ]] || {
    echo "could not mount root fs $ROOT_PART ($ROOT_FSTYPE) with a usable /etc/os-release" >&2
    sudo find "$MNT" -maxdepth 4 -name os-release 2>/dev/null | head -10 >&2
    exit 1
}
echo "mounted $ROOT_PART ($ROOT_FSTYPE) at $MNT${mounted:+ [$mounted]}"

# Debian's partman LVM recipe puts /boot on its own partition outside the
# VG — vmlinuz/initrd/grub.cfg live there, not under the root LV. Resolve
# the /boot entry from the installed fstab and mount it at $MNT/boot.
BOOT_MOUNTED=""
boot_spec=""
while read -r spec mntpt _rest; do
    [[ "$mntpt" == "/boot" ]] && { boot_spec="$spec"; break; }
done < <(sudo awk '!/^#/ && NF >= 2 {print $1, $2}' "$MNT/etc/fstab" 2>/dev/null)
if [[ -n "$boot_spec" ]]; then
    boot_dev=""
    case "$boot_spec" in
        /dev/*) boot_dev="$boot_spec" ;;
        UUID=*) boot_dev="$(sudo findfs "$boot_spec" 2>/dev/null || true)" ;;
        LABEL=*) boot_dev="$(sudo findfs "$boot_spec" 2>/dev/null || true)" ;;
        *) boot_dev="$(sudo findfs "UUID=$boot_spec" 2>/dev/null \
                || sudo findfs "LABEL=$boot_spec" 2>/dev/null || true)" ;;
    esac
    if [[ -n "$boot_dev" && -b "$boot_dev" ]]; then
        sudo mkdir -p "$MNT/boot"
        if sudo mount "$boot_dev" "$MNT/boot" 2>/dev/null; then
            BOOT_MOUNTED="$boot_dev"
            echo "mounted /boot partition $boot_dev at $MNT/boot"
        fi
    else
        echo "warning: could not resolve /boot device '$boot_spec'" >&2
    fi
fi

osrel="$(sudo cat "$MNT/etc/os-release" 2>/dev/null || true)"
grep -q 'PRETTY_NAME="Debian' <<<"$osrel" || { echo "installed os-release is not Debian: $osrel" >&2; exit 1; }
grep -q 'sigmaos' "$MNT/etc/passwd" || { echo "sigmaos user missing from installed /etc/passwd" >&2; exit 1; }
sudo ls "$MNT"/boot/vmlinuz-* >/dev/null 2>&1 || { echo "no kernel in installed /boot" >&2; exit 1; }
sudo test -s "$MNT/var/lib/dpkg/status" || { echo "dpkg status DB missing" >&2; exit 1; }
srcfiles=()
for f in "$MNT"/etc/apt/sources.list "$MNT"/etc/apt/sources.list.d/*.list "$MNT"/etc/apt/sources.list.d/*.sources; do
    [[ -f "$f" ]] && srcfiles+=("$f")
done
sudo grep -qs 'trixie' "${srcfiles[@]}" \
    || { echo "no trixie apt sources in installed system (${#srcfiles[@]} files)" >&2; exit 1; }

# SigmaOS overlay contract: the release image must ship the apt source
# for both trixie-sigmaos suites, the archive keyring it references, the
# sigmaos-release marker, and the first-boot extras unit enabled for
# multi-user.target. Without these, installed systems cannot pull
# sigmaos-* packages or run the first-boot sigmaos-base install.
ovsrc="$MNT/etc/apt/sources.list.d/sigmaos.list"
if [[ ! -f "$ovsrc" ]]; then
    echo "sigmaos.list missing — image built without SIGMAOS_DEB_REPO_URL" >&2
    echo "installed /etc/apt/sources.list.d contents:" >&2
    sudo ls -la "$MNT/etc/apt/sources.list.d/" >&2 || true
    exit 1
fi
sudo grep -q 'trixie-sigmaos ' "$ovsrc" \
    || { echo "overlay sources lack trixie-sigmaos suite:" >&2; sudo cat "$ovsrc" >&2; exit 1; }
sudo grep -q 'trixie-sigmaos-security' "$ovsrc" \
    || { echo "overlay sources lack trixie-sigmaos-security suite:" >&2; sudo cat "$ovsrc" >&2; exit 1; }
sudo grep -q 'signed-by=/usr/share/keyrings/sigmaos-archive-keyring.gpg' "$ovsrc" \
    || { echo "overlay sources signed-by does not reference sigmaos-archive-keyring" >&2; exit 1; }
sudo test -s "$MNT/usr/share/keyrings/sigmaos-archive-keyring.gpg" \
    || { echo "sigmaos-archive-keyring.gpg missing or empty" >&2; exit 1; }
sudo grep -q 'SIGMAOS_DEB_REPO_URL=' "$MNT/etc/sigmaos-release" \
    || { echo "sigmaos-release lacks SIGMAOS_DEB_REPO_URL marker" >&2; exit 1; }
sudo test -f "$MNT/usr/local/lib/systemd/system/sigmaos-debian-extras.service" \
    || { echo "sigmaos-debian-extras.service missing from installed system" >&2; exit 1; }
sudo test -L "$MNT/etc/systemd/system/multi-user.target.wants/sigmaos-debian-extras.service" \
    || { echo "sigmaos-debian-extras.service not enabled for multi-user.target" >&2; exit 1; }
echo "installed system verified: Debian userland, sigmaos account, kernel, dpkg DB, trixie + SigmaOS overlay sources, keyring, first-boot extras unit"

# Ensure the serial console is enabled in the installed GRUB for Phase C.
if sudo grep -q 'console=ttyS0' "$MNT"/boot/grub/grub.cfg 2>/dev/null; then
    :
else
    sudo sed -i -E 's/^(\s*linux\s+.*)$/\1 console=ttyS0,115200n8/' "$MNT"/boot/grub/grub.cfg
fi
# For the UEFI path, GRUB's own menu/output must also go to serial — the
# kernel cmdline alone only covers post-boot messages.
if [[ "$FIRMWARE" == "uefi" ]] && ! sudo grep -q '^serial ' "$MNT"/boot/grub/grub.cfg 2>/dev/null; then
    sudo sed -i '1i serial --unit=0 --speed=115200\nterminal_input serial console\nterminal_output serial console' "$MNT"/boot/grub/grub.cfg
fi
[[ -n "$BOOT_MOUNTED" ]] && sudo umount "$MNT/boot" || true
sudo umount "$MNT"
[[ -n "$VG_NAME" ]] && sudo vgchange -an "$VG_NAME" >/dev/null 2>&1 || true
sudo losetup -d "$LOOP"; LOOP=""
echo "Phase B complete."

# --- Phase C: boot the installed disk ----------------------------------------
echo "Phase C: booting installed disk (timeout ${BOOT_TIMEOUT}s)"
: > "$BOOT_LOG"
if [[ "$FIRMWARE" == "uefi" ]]; then
    # Reuse the Phase-A OVMF_VARS_COPY: d-i's grub-efi install registers
    # an efibootmgr entry there, and a fresh vars image would leave OVMF
    # with no boot entry for the disk (no EFI/BOOT fallback is created).
    qemu-system-x86_64 \
        "${QEMU_ACCEL[@]}" \
        -m 2048 -smp 2 \
        -display none -monitor none \
        -serial "file:$BOOT_LOG" \
        -drive if=pflash,format=raw,readonly=on,file="$OVMF_CODE" \
        -drive if=pflash,format=raw,file="$OVMF_VARS_COPY" \
        -drive "file=$DISK,if=virtio,format=raw" \
        -netdev user,id=n0 -device virtio-net-pci,netdev=n0 \
        -no-reboot &
else
    qemu-system-x86_64 \
        "${QEMU_ACCEL[@]}" \
        -m 2048 -smp 2 \
        -display none -monitor none \
        -serial "file:$BOOT_LOG" \
        -drive "file=$DISK,if=virtio,format=raw" \
        -netdev user,id=n0 -device virtio-net-pci,netdev=n0 \
        -no-reboot &
fi
QEMU_PID=$!

elapsed=0; boot_ok=0
while (( elapsed < BOOT_TIMEOUT )); do
    if grep -Eq 'login:|Reached target (Multi-User|Graphical)|sigmaos login' "$BOOT_LOG"; then
        boot_ok=1; break
    fi
    if ! kill -0 "$QEMU_PID" 2>/dev/null; then break; fi
    sleep 10; elapsed=$((elapsed + 10))
done
# The login prompt can appear while first-boot oneshot units are still
# running (e.g. sigmaos-debian-extras.service installing sigmaos-base).
# Give them a bounded grace window and stop early once systemd reports the
# unit's terminal state on the console.
extras_wait=0
while (( extras_wait < "${EXTRAS_TIMEOUT:-600}" )); do
    if grep -Eq 'Finished SigmaOS Debian Edition component packages|Failed to start SigmaOS Debian Edition component packages|debian-extras\.service: (Failed|Main process exited)|Dependency failed for SigmaOS Debian Edition' "$BOOT_LOG"; then
        break
    fi
    kill -0 "$QEMU_PID" 2>/dev/null || break
    sleep 10; extras_wait=$((extras_wait + 10))
done
kill "$QEMU_PID" 2>/dev/null || true; wait "$QEMU_PID" 2>/dev/null || true
QEMU_PID=""
(( boot_ok )) || { echo "installed system did not reach login within ${BOOT_TIMEOUT}s" >&2; tail -60 "$BOOT_LOG" >&2; exit 1; }
echo "installed system booted to login on serial."

# --- Phase D: verify first-boot sigmaos-base install -------------------------
# Phase C waited for the extras unit's terminal console state (or the
# EXTRAS_TIMEOUT grace). Re-inspect the disk: the service must have left
# its .done marker and dpkg must record sigmaos-base plus its SigmaOS
# payload installed.
echo "Phase D: verifying first-boot sigmaos-base install"
LOOP="$(sudo losetup -fP --show "$DISK")"
cleanup_loop_d() { sudo losetup -d "$LOOP" 2>/dev/null || true; }
trap 'cleanup_loop_d; cleanup' EXIT
sleep 1
sudo vgchange -ay >/dev/null 2>&1 || true
VG_NAME="$(sudo pvs --noheadings -o vg_name,pv_name 2>/dev/null \
    | awk -v loop="$LOOP" '$2 ~ ("^" loop) {print $1; exit}')"
ROOT_PART=""; ROOT_FSTYPE=""; ROOT_SZ=0
consider_d() {
    local dev="$1" fstype sz
    fstype="$(sudo blkid -s TYPE -o value "$dev" 2>/dev/null || true)"
    case "$fstype" in ext4|btrfs|xfs) ;; *) return ;; esac
    sz=$(sudo blockdev --getsz64 "$dev" 2>/dev/null || echo 0)
    if [[ "$dev" == *root* && "$ROOT_PART" != *root* ]]; then
        ROOT_PART="$dev"; ROOT_FSTYPE="$fstype"; ROOT_SZ=$sz; return
    fi
    if [[ "$dev" != *root* && "$ROOT_PART" == *root* ]]; then return; fi
    if [[ -z "$ROOT_PART" || "$sz" -gt "$ROOT_SZ" ]]; then
        ROOT_PART="$dev"; ROOT_FSTYPE="$fstype"; ROOT_SZ=$sz
    fi
}
while read -r dev; do [[ -n "$dev" ]] && consider_d "$dev"; done \
    < <(if [[ -n "$VG_NAME" ]]; then sudo lvs -o lv_path --noheadings "$VG_NAME" 2>/dev/null || true; fi)
for dev in /dev/mapper/*; do [[ -b "$dev" ]] && consider_d "$dev"; done
if [[ -z "$ROOT_PART" ]]; then
    while read -r dev fstype; do
        [[ "$fstype" == ext4 || "$fstype" == btrfs || "$fstype" == xfs ]] || continue
        sz=$(sudo blockdev --getsz64 "$dev" 2>/dev/null || echo 0)
        if [[ "$sz" -gt "$ROOT_SZ" ]]; then ROOT_PART="$dev"; ROOT_FSTYPE="$fstype"; ROOT_SZ=$sz; fi
    done < <(sudo blkid -o device,type ${LOOP}* 2>/dev/null || true)
fi
[[ -n "$ROOT_PART" ]] || { echo "Phase D: no root filesystem found" >&2; exit 1; }
MNT="$WORK/mnt-d"
sudo mkdir -p "$MNT"
mounted=""
if [[ "$ROOT_FSTYPE" == "btrfs" ]]; then
    for opt in "" "-o subvol=@" "-o subvol=@root" "-o subvol=root"; do
        sudo umount "$MNT" 2>/dev/null || true
        if sudo mount $opt "$ROOT_PART" "$MNT" 2>/dev/null \
            && sudo test -f "$MNT/etc/os-release"; then
            mounted="$opt"; break
        fi
    done
else
    sudo mount "$ROOT_PART" "$MNT" && mounted="plain"
fi
[[ -n "$mounted" ]] || { echo "Phase D: could not mount $ROOT_PART ($ROOT_FSTYPE)" >&2; exit 1; }

sudo test -f "$MNT/var/lib/sigmaos-debian-extras.done" \
    || { echo "Phase D: /var/lib/sigmaos-debian-extras.done missing — first-boot extras install did not complete" >&2
         grep -aE 'sigmaos-debian-extras|SigmaOS Debian Edition|apt-get|Err:|Failed' "$BOOT_LOG" | tail -30 >&2 || true
         sudo journalctl --root="$MNT" -u sigmaos-debian-extras.service --no-pager 2>/dev/null | tail -30 >&2 || true
         exit 1; }
sudo grep -A8 '^Package: sigmaos-base$' "$MNT/var/lib/dpkg/status" \
    | grep -q 'Status: install ok installed' \
    || { echo "Phase D: sigmaos-base not recorded as installed in dpkg status" >&2; exit 1; }
for bin in sigmaos-changelog sigmaos-doctor sigmaos-welcome; do
    sudo test -x "$MNT/usr/bin/$bin" \
        || { echo "Phase D: /usr/bin/$bin missing after sigmaos-base install" >&2; exit 1; }
done

# Installed-component smoke check (static half): while the rootfs is still
# mounted, audit every installed package's payload, .desktop Exec targets,
# and enabled systemd units. Catches "menu item/launcher → missing binary"
# and broken payloads without booting the system again.
# /boot lives on its own partition outside the root LV (partman LVM
# recipe). Mount it for the smoke check so /boot payload entries
# (kernel images) resolve; Phase B already proved the layout via fstab.
BOOT_D=""
boot_spec="$(sudo awk '!/^#/ && $2 == "/boot" {print $1; exit}' "$MNT/etc/fstab" 2>/dev/null)"
echo "Phase D: /boot fstab spec: '${boot_spec:-<none>}'"
if [[ -n "$boot_spec" ]]; then
    boot_dev=""
    case "$boot_spec" in
        /dev/*) boot_dev="$boot_spec" ;;
        UUID=*|LABEL=*) boot_dev="$(sudo findfs "$boot_spec" 2>/dev/null || true)" ;;
        *) boot_dev="$(sudo findfs "UUID=$boot_spec" 2>/dev/null \
                || sudo findfs "LABEL=$boot_spec" 2>/dev/null || true)" ;;
    esac
    # losetup -P partition nodes can lag udev briefly; retry resolution.
    for _ in 1 2 3 4 5; do
        [[ -n "$boot_dev" && -b "$boot_dev" ]] && break
        sleep 2
        case "$boot_spec" in
            /dev/*) : ;;
            UUID=*|LABEL=*) boot_dev="$(sudo findfs "$boot_spec" 2>/dev/null || true)" ;;
            *) boot_dev="$(sudo findfs "UUID=$boot_spec" 2>/dev/null \
                    || sudo findfs "LABEL=$boot_spec" 2>/dev/null || true)" ;;
        esac
    done
    echo "Phase D: /boot device: '${boot_dev:-<unresolved>}'"
    if [[ -n "$boot_dev" && -b "$boot_dev" ]]; then
        sudo mkdir -p "$MNT/boot"
        if sudo mount "$boot_dev" "$MNT/boot"; then
            BOOT_D="$boot_dev"
            echo "mounted /boot partition $boot_dev at $MNT/boot for smoke check"
        else
            echo "warning: could not mount /boot partition $boot_dev" >&2
        fi
    else
        echo "warning: could not resolve /boot device '$boot_spec'" >&2
    fi
fi

echo "Phase D: installed-component smoke check"
bash "$(dirname "$0")/installed_component_smoke.sh" "$MNT" \
    --expect "sigmaos-base,sigmaos-changelog,sigmaos-doctor,sigmaos-welcome,sigmaos-live-credentials"

# Inject the Phase-E upgrade probe while the rootfs is still mounted:
# a oneshot unit that runs a real `apt-get dist-upgrade` on the next
# boot and reports its rc on the serial console. network-online ordering
# keeps apt off the wire before user-mode networking is usable; the
# sigmaos apt.conf.d hooks (timeshift snapshot, needrestart) run for
# real here, which is the point of the check.
sudo tee "$MNT/etc/systemd/system/e2e-apt-upgrade.service" >/dev/null <<'UNIT'
[Unit]
Description=CI apt dist-upgrade verification
After=network-online.target
Wants=network-online.target

[Service]
Type=oneshot
ExecStart=/bin/sh -c 'rc=1; for i in 1 2 3 4 5 6; do apt-get update > /dev/console 2>&1 && { rc=0; break; }; sleep 10; done; if [ "$rc" = 0 ]; then DEBIAN_FRONTEND=noninteractive apt-get -y dist-upgrade >> /dev/console 2>&1; rc=$?; fi; echo "E2E_UPGRADE_RC=$rc" > /dev/console'
RemainAfterExit=yes

[Install]
WantedBy=multi-user.target
UNIT
sudo mkdir -p "$MNT/etc/systemd/system/multi-user.target.wants"
sudo ln -sf /etc/systemd/system/e2e-apt-upgrade.service \
    "$MNT/etc/systemd/system/multi-user.target.wants/e2e-apt-upgrade.service"
echo "Phase D: injected e2e-apt-upgrade.service for Phase E"

if [[ -n "$BOOT_D" ]]; then sudo umount "$MNT/boot" || true; fi
sudo umount "$MNT"
[[ -n "$VG_NAME" ]] && sudo vgchange -an "$VG_NAME" >/dev/null 2>&1 || true
sudo losetup -d "$LOOP"; LOOP=""
echo "Phase D complete: first-boot sigmaos-base install verified on disk."

# --- Phase E: second installed-disk boot — apt dist-upgrade ---------------
# The e2e-apt-upgrade.service injected in Phase D runs a real
# `apt-get update && apt-get -y dist-upgrade` during boot and prints
# E2E_UPGRADE_RC=<rc> on the serial console. Output-only serial suffices:
# the console marker is the assertion, no guest input is needed.
if [[ "${SIGMAOS_E2E_SKIP_UPGRADE:-0}" == "1" ]]; then
    echo "Phase E: skipped (SIGMAOS_E2E_SKIP_UPGRADE=1)"
else
    echo "Phase E: booting installed disk for apt dist-upgrade (timeout ${UPGRADE_TIMEOUT:-1800}s)"
    UPG_LOG="$WORK/upgrade-serial.log"
    : > "$UPG_LOG"
    if [[ "$FIRMWARE" == "uefi" ]]; then
        # Same OVMF_VARS_COPY as Phase C — the registered boot entry
        # persists in the vars image across both installed-disk boots.
        qemu-system-x86_64 \
            "${QEMU_ACCEL[@]}" \
            -m 2048 -smp 2 \
            -display none -monitor none \
            -serial "file:$UPG_LOG" \
            -drive if=pflash,format=raw,readonly=on,file="$OVMF_CODE" \
            -drive if=pflash,format=raw,file="$OVMF_VARS_COPY" \
            -drive "file=$DISK,if=virtio,format=raw" \
            -netdev user,id=n0 -device virtio-net-pci,netdev=n0 \
            -no-reboot &
    else
        qemu-system-x86_64 \
            "${QEMU_ACCEL[@]}" \
            -m 2048 -smp 2 \
            -display none -monitor none \
            -serial "file:$UPG_LOG" \
            -drive "file=$DISK,if=virtio,format=raw" \
            -netdev user,id=n0 -device virtio-net-pci,netdev=n0 \
            -no-reboot &
    fi
    QEMU_PID=$!

    UPG_TIMEOUT="${UPGRADE_TIMEOUT:-1800}"
    elapsed=0; upg_seen=0
    while (( elapsed < UPG_TIMEOUT )); do
        if grep -q 'E2E_UPGRADE_RC=' "$UPG_LOG"; then upg_seen=1; break; fi
        if ! kill -0 "$QEMU_PID" 2>/dev/null; then break; fi
        sleep 10; elapsed=$((elapsed + 10))
    done
    kill "$QEMU_PID" 2>/dev/null || true; wait "$QEMU_PID" 2>/dev/null || true
    QEMU_PID=""
    upg_rc="$(grep -o 'E2E_UPGRADE_RC=[0-9]*' "$UPG_LOG" | tail -1 | cut -d= -f2 || true)"
    (( upg_seen )) || { echo "Phase E: no E2E_UPGRADE_RC marker within ${UPG_TIMEOUT}s" >&2; tail -60 "$UPG_LOG" >&2; exit 1; }
    [[ "$upg_rc" == "0" ]] || { echo "Phase E: apt dist-upgrade failed rc=${upg_rc:-?}" >&2; tail -80 "$UPG_LOG" >&2; exit 1; }
    echo "Phase E complete: apt dist-upgrade rc=0 on installed system."
fi

echo "PASS: $ISO unattended install + first-boot extras + boot + dist-upgrade"
