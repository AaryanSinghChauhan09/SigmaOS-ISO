#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Register QEMU user-mode binfmt handlers so foreign-arch Debian packages can
# execute inside a privileged container (required by live-build/debootstrap
# --foreign for SIGMAOS_DEBIAN_ARCH != host arch).
#
# Usage (inside a privileged debian container with qemu-user-static installed):
#   bash scripts/ci/qemu-user-binfmt.sh arm64|armhf|riscv64|all
#
# Magic lines are taken verbatim from the qemu-user-binfmt package's
# /usr/lib/binfmt.d/qemu-<arch>.conf files — never hand-edit them.
set -euo pipefail

binfmt_dir=/proc/sys/fs/binfmt_misc
if [[ ! -e "$binfmt_dir/register" ]]; then
	# binfmt_misc may be unmounted inside a fresh privileged container.
	if [[ -d "$binfmt_dir" ]] && [[ "$(id -u)" -eq 0 ]]; then
		mount -t binfmt_misc binfmt_misc "$binfmt_dir" 2>/dev/null || true
	fi
fi
[[ -e "$binfmt_dir/register" ]] || {
	echo "binfmt_misc is not mounted; run: mount -t binfmt_misc binfmt_misc $binfmt_dir" >&2
	exit 1
}
command -v dpkg >/dev/null 2>&1 || { echo "dpkg is required (Debian container)" >&2; exit 1; }

declare -A arch_map=( [arm64]=aarch64 [armhf]=arm [riscv64]=riscv64 )

dpkg -s qemu-user-static >/dev/null 2>&1 || {
	echo "qemu-user-static is not installed" >&2
	exit 1
}
dpkg -s qemu-user-binfmt >/dev/null 2>&1 || {
	DEBIAN_FRONTEND=noninteractive apt-get install -y -qq qemu-user-binfmt >/dev/null
}

register_one() {
	local qemu_arch="$1" conf magic name status=0
	conf="/usr/lib/binfmt.d/qemu-${qemu_arch}.conf"
	[[ -f "$conf" ]] || { echo "no binfmt conf for qemu-${qemu_arch}" >&2; return 1; }
	name="qemu-${qemu_arch}"
	# Already registered? binfmt_misc exposes each handler as a file.
	[[ -e "$binfmt_dir/$name" ]] && { echo "$name already registered"; return 0; }
	# The conf's payload line is already in binfmt_misc register format.
	magic="$(grep -E "^:${name}:M::" "$conf" | head -n1)"
	[[ -n "$magic" ]] || { echo "no register line in $conf" >&2; return 1; }
	if printf '%s\n' "$magic" > "$binfmt_dir/register" 2>/dev/null; then
		echo "$name registered"
	else
		echo "failed to register $name" >&2
		return 1
	fi
}

targets=("$@")
[[ ${#targets[@]} -eq 0 ]] && targets=(all)
if [[ "${targets[0]}" == "all" ]]; then
	targets=(arm64 armhf riscv64)
fi

for arch in "${targets[@]}"; do
	qemu_arch="${arch_map[$arch]:-}"
	[[ -n "$qemu_arch" ]] || {
		echo "unsupported arch '$arch' (expected arm64|armhf|riscv64|all)" >&2
		exit 2
	}
	register_one "$qemu_arch"
done
