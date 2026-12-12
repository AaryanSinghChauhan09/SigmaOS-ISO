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
command -v xorriso >/dev/null 2>&1 || { echo "xorriso is required" >&2; exit 1; }

mkdir -p "$log_dir"
: > "$log_file"
work_dir="$(mktemp -d "${TMPDIR:-/tmp}/sigmaos-debian-boot.XXXXXX")"
qemu_pid=
cleanup() {
	if [[ -n "$qemu_pid" ]]; then
		kill "$qemu_pid" 2>/dev/null || true
		wait "$qemu_pid" 2>/dev/null || true
	fi
	rm -rf "$work_dir"
}
trap cleanup EXIT
xorriso -osirrox on -indev "$iso" \
	-extract /live/vmlinuz "$work_dir/vmlinuz" \
	-extract /live/initrd.img "$work_dir/initrd.img" >/dev/null
[[ -s "$work_dir/vmlinuz" && -s "$work_dir/initrd.img" ]] || {
	echo "Could not extract the Debian live kernel and initrd." >&2
	exit 1
}

qemu-system-x86_64 \
	-machine accel=tcg \
	-m 3072 -smp 2 \
	-display none \
	-monitor none \
	-serial "file:$log_file" \
	-cdrom "$iso" \
	-kernel "$work_dir/vmlinuz" \
	-initrd "$work_dir/initrd.img" \
	-append "boot=live components username=sigmaos hostname=sigmaos locales=en_US.UTF-8 console=ttyS0,115200n8" \
	-no-reboot &
qemu_pid=$!

elapsed=0
while (( elapsed < 240 )); do
	if grep -Fq 'SIGMAOS_LIVE_CREDENTIAL_READY' "$log_file"; then
		echo "Debian live boot initialized per-boot credentials."
		exit 0
	fi
	if ! kill -0 "$qemu_pid" 2>/dev/null; then
		break
	fi
	sleep 5
	elapsed=$((elapsed + 5))
done

if ! grep -Fq 'SIGMAOS_LIVE_CREDENTIAL_READY' "$log_file"; then
	cat "$log_file" >&2
	echo "Debian live ISO did not initialize its per-boot credential within ${elapsed}s." >&2
	exit 1
fi
