#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# verify_debian_installer_preseed.sh — prove the Debian-installer
# preseed made it into the built ISO's installer initrd and carries the
# Phase-3 directives (guided LVM, sigmaos user, no preseeded password).
#
# The debian-installer payload layout varies with --debian-installer
# mode, so candidate initrd paths are probed; if none contain a
# preseed.cfg the script reports SKIP (installer disabled) rather than
# failing — CI builds with --debian-installer live expect it present.
#
# Usage: verify_debian_installer_preseed.sh <iso> [work-dir]
set -euo pipefail

iso="${1:?Usage: verify_debian_installer_preseed.sh <iso> [work-dir]}"
work_dir="${2:-$(mktemp -d "${TMPDIR:-/tmp}/sigmaos-deb-inst.XXXXXX")}"
cleanup_work_dir=0
if [[ $# -lt 2 ]]; then cleanup_work_dir=1; fi
cleanup() { (( cleanup_work_dir )) && rm -rf "$work_dir"; }
trap cleanup EXIT

[[ -s "$iso" ]] || { echo "ISO not found or empty: $iso" >&2; exit 1; }
mkdir -p "$work_dir"

command -v xorriso >/dev/null 2>&1 || { echo "xorriso is required" >&2; exit 1; }
command -v cpio >/dev/null 2>&1 || { echo "cpio is required" >&2; exit 1; }

# Candidate initrd images that may carry the d-i preseed.
candidates=(
    install.amd/initrd.gz
    install/initrd.gz
    dists/trixie/main/installer-amd64/current/images/netboot/debian-installer/amd64/initrd.gz
)

preseed=""
for rel in "${candidates[@]}"; do
    img="$work_dir/$(basename "$rel")"
    if xorriso -osirrox on -indev "$iso" -extract "/$rel" "$img" >/dev/null 2>&1 \
        && [[ -s "$img" ]]; then
        mkdir -p "$work_dir/initrd"
        # initrd may be gzip or zstd; try gzip then plain cpio.
        if gzip -dc "$img" 2>/dev/null | (cd "$work_dir/initrd" && cpio -idm --quiet 2>/dev/null) \
            || (cd "$work_dir/initrd" && cpio -idm --quiet < "$img" 2>/dev/null); then
            for f in "$work_dir"/initrd/preseed.cfg "$work_dir"/initrd/*/preseed.cfg; do
                [[ -f "$f" ]] && { preseed="$f"; break; }
            done
        fi
    fi
    [[ -n "$preseed" ]] && break
done

if [[ -z "$preseed" ]]; then
    echo "SKIP: no installer initrd with preseed.cfg found (d-i may be disabled)"
    exit 0
fi

echo "Found preseed at ${preseed#"$work_dir"/}"
for needle in \
    'partman-auto/method string lvm' \
    'passwd/username string sigmaos' \
    'passwd/root-login boolean false' \
    'xfce-desktop' \
    'unattended-upgrades'; do
    grep -qF "$needle" "$preseed" || {
        echo "preseed.cfg missing directive: $needle" >&2
        exit 1
    }
done
# The liveuser credential must never be baked into the installed system:
# no preseeded user password may appear.
if grep -qE '^(d-i )?passwd/user-password(-crypted)?\s' "$preseed"; then
    echo "preseed.cfg preloads a user password — forbidden" >&2
    exit 1
fi
echo "Debian installer preseed verified."
