#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Boot the Debian live ISO and require per-boot credential initialization.
set -euo pipefail

iso="${1:?Usage: qemu_debian_live_boot.sh <iso> [log-dir]}"
log_dir="${2:-out/debian/qemu-boot}"
log_file="$log_dir/serial.log"
[[ -s "$iso" ]] || { echo "ISO not found or empty: $iso" >&2; exit 1; }
command -v qemu-system-x86_64 >/dev/null 2>&1 || {
	echo "qemu-system-x86_64 is required" >&2
	exit 1
}
command -v timeout >/dev/null 2>&1 || { echo "timeout is required" >&2; exit 1; }

mkdir -p "$log_dir"
set +e
timeout --signal=TERM 180 qemu-system-x86_64 \
	-machine accel=tcg \
	-m 3072 \
	-cdrom "$iso" \
	-boot order=d \
	-display none \
	-monitor none \
	-serial stdio \
	-no-reboot >"$log_file" 2>&1
qemu_status=$?
set -e

if ! grep -Fq 'SIGMAOS_LIVE_CREDENTIAL_READY' "$log_file"; then
	cat "$log_file" >&2
	echo "Debian live ISO did not initialize its per-boot credential (QEMU status $qemu_status)." >&2
	exit 1
fi
echo "Debian live boot initialized per-boot credentials; QEMU stopped with status $qemu_status."
