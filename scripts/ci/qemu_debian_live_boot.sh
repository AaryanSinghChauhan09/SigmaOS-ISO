#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Boot the Debian live ISO and require per-boot credential initialization.
#
# Architecture is taken from SIGMAOS_DEBIAN_ARCH or detected from the ISO
# basename (sigmaos-debian-<arch>.hybrid.iso).
set -euo pipefail

iso="${1:?Usage: qemu_debian_live_boot.sh <iso> [log-dir]}"
log_dir="${2:-out/debian/qemu-boot}"
log_file="$log_dir/serial.log"
[[ -s "$iso" ]] || { echo "ISO not found or empty: $iso" >&2; exit 1; }

arch="${SIGMAOS_DEBIAN_ARCH:-}"
if [[ -z "$arch" ]]; then
	case "$(basename "$iso")" in
		*-arm64.*|*-aarch64.*) arch=arm64 ;;
		*-armhf.*|*-armel.*) arch=armhf ;;
		*-riscv64.*) arch=riscv64 ;;
		*) arch=amd64 ;;
	esac
fi
case "$arch" in
	amd64|arm64|armhf|riscv64) ;;
	*) echo "Unsupported SIGMAOS_DEBIAN_ARCH '$arch'" >&2; exit 2 ;;
esac

# Per-arch QEMU invocation: binary, machine, CPU, and serial console.
# console=ttyS0 on x86; aarch64/riscv64 virt machines expose PL011 (ttyAMA0),
# armhf virt uses ttyAMA0 as well.
case "$arch" in
	amd64)
		qemu_bin=qemu-system-x86_64
		qemu_machine="accel=tcg"
		qemu_cpu=""
		serial_console="console=ttyS0,115200n8"
		;;
	arm64)
		qemu_bin=qemu-system-aarch64
		qemu_machine="virt,accel=tcg"
		qemu_cpu="cortex-a57"
		serial_console="console=ttyAMA0,115200n8"
		;;
	armhf)
		qemu_bin=qemu-system-arm
		qemu_machine="virt,accel=tcg"
		qemu_cpu="cortex-a15"
		serial_console="console=ttyAMA0,115200n8"
		;;
	riscv64)
		qemu_bin=qemu-system-riscv64
		qemu_machine="virt,accel=tcg"
		qemu_cpu="rv64"
		serial_console="console=ttyAMA0,115200n8"
		;;
esac
command -v "$qemu_bin" >/dev/null 2>&1 || {
	echo "$qemu_bin is required for $arch boot smoke" >&2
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
	-extract /live/initrd.img "$work_dir/initrd.img" >/dev/null 2>&1 || true
if [[ ! -s "$work_dir/vmlinuz" || ! -s "$work_dir/initrd.img" ]]; then
	# Multi-kernel images ship only versioned names under /live
	# (vmlinuz-<ver+deb13-arch>, initrd.img-<ver+deb13-arch>) with no
	# generic vmlinuz/initrd.img. Pick the lowest-version pair — that
	# matches live-build's default menuentry ordering.
	krel="$(xorriso -indev "$iso" -find /live -name 'vmlinuz-*' 2>/dev/null \
		| tr -d "'" | sed 's#^/live/##' | sort -V | head -1)"
	irel="$(xorriso -indev "$iso" -find /live -name 'initrd.img-*' 2>/dev/null \
		| tr -d "'" | sed 's#^/live/##' | sort -V | head -1)"
	if [[ -n "$krel" && -n "$irel" ]]; then
		xorriso -osirrox on -indev "$iso" \
			-extract "/live/$krel" "$work_dir/vmlinuz" \
			-extract "/live/$irel" "$work_dir/initrd.img" >/dev/null
	fi
fi
[[ -s "$work_dir/vmlinuz" && -s "$work_dir/initrd.img" ]] || {
	echo "Could not extract the Debian live kernel and initrd." >&2
	exit 1
}

qemu_args=(
	-machine "$qemu_machine"
	-m 3072 -smp 2
)
if [[ -n "$qemu_cpu" ]]; then
	qemu_args+=(-cpu "$qemu_cpu")
fi
# The QEMU `virt` machines used for ARM/RISC-V have no IDE controller, so
# `-cdrom` cannot attach the live media there. Attach it as a virtio-scsi
# CD instead; x86 keeps the simple `-cdrom` path.
if [[ "$arch" == "amd64" ]]; then
	qemu_args+=(
		-display none
		-monitor none
		-serial "file:$log_file"
		-cdrom "$iso"
		-kernel "$work_dir/vmlinuz"
		-initrd "$work_dir/initrd.img"
		-append "boot=live components username=sigmaos hostname=sigmaos locales=en_US.UTF-8 console=tty0 $serial_console"
		-no-reboot
	)
else
	qemu_args+=(
		-display none
		-monitor none
		-serial "file:$log_file"
		-drive "file=$iso,if=none,id=cd0,media=cdrom,readonly=on"
		-device virtio-scsi-pci,id=scsi0
		-device scsi-cd,drive=cd0,bus=scsi0.0
		-kernel "$work_dir/vmlinuz"
		-initrd "$work_dir/initrd.img"
		-append "boot=live components username=sigmaos hostname=sigmaos locales=en_US.UTF-8 console=tty0 $serial_console"
		-no-reboot
	)
fi

"$qemu_bin" "${qemu_args[@]}" &
qemu_pid=$!

# TCG emulation is much slower on non-x86 targets; give them a longer
# budget to reach the live-credentials marker.
case "$arch" in
	amd64) boot_timeout=240 ;;
	*) boot_timeout=900 ;;
esac

elapsed=0
while (( elapsed < boot_timeout )); do
	if grep -Fq 'SIGMAOS_LIVE_CREDENTIAL_READY' "$log_file"; then
		echo "Debian live boot ($arch) initialized per-boot credentials."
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
	echo "Debian live ISO ($arch) did not initialize its per-boot credential within ${elapsed}s." >&2
	exit 1
fi
