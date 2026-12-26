#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Launch the SigmaOS Debian Live ISO in QEMU with automatic KVM detection.
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
ISO_PATH="${SIGMAOS_DEBIAN_ISO:-$ROOT_DIR/out/debian/sigmaos-debian-amd64.hybrid.iso}"
MEMORY_MB="${SIGMAOS_QEMU_MEMORY_MB:-3072}"
SMP_CPUS="${SIGMAOS_QEMU_CPUS:-2}"
DISK_PATH="${SIGMAOS_QEMU_DISK:-}"
DISK_SIZE="${SIGMAOS_QEMU_DISK_SIZE:-20G}"
MODE="auto"
DRY_RUN=0
BOOT_CHECK=0
BOOT_TIMEOUT_SECS=120

usage() {
  cat <<'EOF'
Usage: run_debian_live.sh [OPTIONS]

Launch the SigmaOS Debian Live ISO in QEMU (KVM when available, TCG fallback).
Extracts /live/vmlinuz and /live/initrd.img via xorriso so boot starts
immediately without stalling at the ISOLINUX menu.

Options:
  --iso PATH       Path to sigmaos-debian-amd64.hybrid.iso
  --disk PATH      Attach a qcow2 virtual disk (created if missing, size 20G)
  --memory MB      Guest RAM in MiB (default: 3072)
  --cpus N         Guest vCPU count (default: 2)
  --gui            Force graphical QEMU window (auto-logins to XFCE as sigmaos)
  --headless       Run without display (-display none -serial stdio)
  --boot-check     Headless boot until SIGMAOS_LIVE_CREDENTIAL_READY + login: then exit
  --dry-run        Validate inputs and print the QEMU command without launching
  -h, --help       Show this help
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --iso)
      shift
      ISO_PATH="${1:?--iso requires a path}"
      ;;
    --iso=*)
      ISO_PATH="${1#--iso=}"
      ;;
    --disk)
      shift
      DISK_PATH="${1:?--disk requires a path}"
      ;;
    --disk=*)
      DISK_PATH="${1#--disk=}"
      ;;
    --memory)
      shift
      MEMORY_MB="${1:?--memory requires a value}"
      ;;
    --cpus)
      shift
      SMP_CPUS="${1:?--cpus requires a value}"
      ;;
    --gui)
      MODE="gui"
      ;;
    --headless)
      MODE="headless"
      ;;
    --boot-check)
      MODE="headless"
      BOOT_CHECK=1
      ;;
    --dry-run)
      DRY_RUN=1
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      echo "Unknown option: $1" >&2
      usage >&2
      exit 2
      ;;
  esac
  shift
done

[[ -s "$ISO_PATH" ]] || {
  echo "ISO not found or empty: $ISO_PATH" >&2
  echo "Download or build it first (see SigmaOS-ISO/README.md)." >&2
  exit 1
}

for tool in qemu-system-x86_64 xorriso; do
  command -v "$tool" >/dev/null 2>&1 || {
    echo "Required tool not found: $tool" >&2
    exit 1
  }
done

if [[ "$MODE" == "auto" ]]; then
  if [[ -n "${DISPLAY:-}" || -n "${WAYLAND_DISPLAY:-}" ]]; then
    MODE="gui"
  else
    MODE="headless"
  fi
fi

accel_args=(-machine accel=tcg)
if [[ -r /dev/kvm && -w /dev/kvm ]]; then
  accel_args=(-enable-kvm -cpu host)
fi

if [[ "$MODE" == "gui" ]]; then
  display_args=(-vga std)
  append_console="console=tty0 console=ttyS0,115200n8"
else
  display_args=(-display none -monitor none)
  append_console="console=ttyS0,115200n8"
fi

disk_args=()
if [[ -n "$DISK_PATH" ]]; then
  if [[ ! -e "$DISK_PATH" && "$DRY_RUN" -eq 0 ]]; then
    command -v qemu-img >/dev/null 2>&1 || {
      echo "qemu-img is required to create $DISK_PATH" >&2
      exit 1
    }
    mkdir -p "$(dirname "$DISK_PATH")"
    qemu-img create -f qcow2 "$DISK_PATH" "$DISK_SIZE" >/dev/null
  fi
  disk_args=(-drive "file=$DISK_PATH,if=virtio,format=qcow2")
fi

work_dir="$(mktemp -d "${TMPDIR:-/tmp}/sigmaos-run-debian.XXXXXX")"
qemu_pid=""
cleanup() {
  if [[ -n "$qemu_pid" ]]; then
    kill "$qemu_pid" 2>/dev/null || true
    wait "$qemu_pid" 2>/dev/null || true
  fi
  rm -rf "$work_dir"
}
trap cleanup EXIT

if [[ "$DRY_RUN" -eq 1 ]]; then
  echo "ISO=$ISO_PATH"
  echo "MODE=$MODE"
  echo "ACCEL=${accel_args[*]}"
  echo "qemu-system-x86_64 ${accel_args[*]} -m $MEMORY_MB -smp $SMP_CPUS ${display_args[*]} -nic user,model=virtio-net-pci ${disk_args[*]} -cdrom $ISO_PATH -kernel <vmlinuz> -initrd <initrd.img> -append \"boot=live components username=sigmaos hostname=sigmaos locales=en_US.UTF-8 $append_console\" -no-reboot"
  exit 0
fi

xorriso -osirrox on -indev "$ISO_PATH" \
  -extract /live/vmlinuz "$work_dir/vmlinuz" \
  -extract /live/initrd.img "$work_dir/initrd.img" >/dev/null 2>&1

[[ -s "$work_dir/vmlinuz" && -s "$work_dir/initrd.img" ]] || {
  echo "Failed to extract /live/vmlinuz and /live/initrd.img from $ISO_PATH" >&2
  exit 1
}

if [[ "$BOOT_CHECK" -eq 1 ]]; then
  log_file="$work_dir/serial.log"
  : > "$log_file"
  qemu-system-x86_64 \
    "${accel_args[@]}" \
    -m "$MEMORY_MB" -smp "$SMP_CPUS" \
    "${display_args[@]}" \
    -nic user,model=virtio-net-pci \
    "${disk_args[@]}" \
    -serial "file:$log_file" \
    -cdrom "$ISO_PATH" \
    -kernel "$work_dir/vmlinuz" \
    -initrd "$work_dir/initrd.img" \
    -append "boot=live components username=sigmaos hostname=sigmaos locales=en_US.UTF-8 $append_console" \
    -no-reboot &
  qemu_pid=$!

  elapsed=0
  while (( elapsed < BOOT_TIMEOUT_SECS )); do
    if grep -Fq 'SIGMAOS_LIVE_CREDENTIAL_READY' "$log_file" && grep -Fq 'login:' "$log_file"; then
      echo "SigmaOS Debian Live booted cleanly in ${elapsed}s (SIGMAOS_LIVE_CREDENTIAL_READY + login:)."
      exit 0
    fi
    if ! kill -0 "$qemu_pid" 2>/dev/null; then
      break
    fi
    sleep 2
    elapsed=$((elapsed + 2))
  done

  cat "$log_file" >&2 || true
  echo "Boot check timed out after ${elapsed}s." >&2
  exit 1
fi

if [[ "$MODE" == "headless" ]]; then
  echo "Starting SigmaOS Debian Live in headless serial mode (use --gui for XFCE desktop; Ctrl-C to stop)." >&2
  qemu-system-x86_64 \
    "${accel_args[@]}" \
    -m "$MEMORY_MB" -smp "$SMP_CPUS" \
    "${display_args[@]}" \
    -nic user,model=virtio-net-pci \
    "${disk_args[@]}" \
    -serial stdio \
    -cdrom "$ISO_PATH" \
    -kernel "$work_dir/vmlinuz" \
    -initrd "$work_dir/initrd.img" \
    -append "boot=live components username=sigmaos hostname=sigmaos locales=en_US.UTF-8 $append_console" \
    -no-reboot
else
  qemu-system-x86_64 \
    "${accel_args[@]}" \
    -m "$MEMORY_MB" -smp "$SMP_CPUS" \
    "${display_args[@]}" \
    -nic user,model=virtio-net-pci \
    "${disk_args[@]}" \
    -cdrom "$ISO_PATH" \
    -kernel "$work_dir/vmlinuz" \
    -initrd "$work_dir/initrd.img" \
    -append "boot=live components username=sigmaos hostname=sigmaos locales=en_US.UTF-8 $append_console" \
    -no-reboot
fi
