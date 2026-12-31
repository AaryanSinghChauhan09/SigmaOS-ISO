#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Verify credential components survived live-build in the Debian root image.
set -euo pipefail

iso="${1:?Usage: verify_debian_live_contents.sh <iso> [work-dir]}"
work_dir="${2:-$(mktemp -d "${TMPDIR:-/tmp}/sigmaos-debian-content.XXXXXX")}"
cleanup_work_dir=0
if [[ $# -lt 2 ]]; then
	cleanup_work_dir=1
fi
cleanup() {
	if (( cleanup_work_dir )); then
		rm -rf "$work_dir"
	fi
}
trap cleanup EXIT

command -v xorriso >/dev/null 2>&1 || { echo "xorriso is required" >&2; exit 1; }
command -v unsquashfs >/dev/null 2>&1 || { echo "unsquashfs is required" >&2; exit 1; }
[[ -s "$iso" ]] || { echo "ISO not found or empty: $iso" >&2; exit 1; }
mkdir -p "$work_dir"
squashfs="$work_dir/filesystem.squashfs"
xorriso -osirrox on -indev "$iso" -extract /live/filesystem.squashfs "$squashfs" >/dev/null
[[ -s "$squashfs" ]] || { echo "Debian live root filesystem is missing" >&2; exit 1; }

root="$work_dir/root"
unsquashfs -f -d "$root" "$squashfs" \
	usr/local/lib/systemd/system/sigmaos-live-credentials.service \
	usr/local/lib/systemd/system/sigmaos-debian-extras.service \
	etc/systemd/system/multi-user.target.wants/sigmaos-live-credentials.service \
	etc/systemd/system/multi-user.target.wants/sigmaos-debian-extras.service \
	usr/local/sbin/sigmaos-init-live-credentials \
	usr/local/bin/sigmaos-live-password \
	usr/local/bin/sigmaos-doctor \
	usr/local/bin/sigmaos-welcome \
	usr/share/sigmaos/welcome.txt \
	etc/xdg/autostart/sigmaos-live-credential.desktop \
	etc/xdg/autostart/sigmaos-welcome.desktop \
	usr/share/applications/sigmaos-doctor.desktop \
	usr/share/applications/sigmaos-debian-installer.desktop \
	etc/apt/sources.list.d/sigmaos-debian-trixie.sources \
	etc/apt/sources.list.d \
	etc/apt/apt.conf.d/50sigmaos-unattended-upgrades \
	var/lib/dpkg/status \
	etc/sigmaos-release >/dev/null

service="$root/usr/local/lib/systemd/system/sigmaos-live-credentials.service"
enablement="$root/etc/systemd/system/multi-user.target.wants/sigmaos-live-credentials.service"
for required_file in \
	"$service" \
	"$root/usr/local/lib/systemd/system/sigmaos-debian-extras.service" \
	"$root/etc/systemd/system/multi-user.target.wants/sigmaos-debian-extras.service" \
	"$root/usr/local/sbin/sigmaos-init-live-credentials" \
	"$root/usr/local/bin/sigmaos-live-password" \
	"$root/usr/local/bin/sigmaos-doctor" \
	"$root/usr/local/bin/sigmaos-welcome" \
	"$root/usr/share/sigmaos/welcome.txt" \
	"$root/etc/xdg/autostart/sigmaos-live-credential.desktop" \
	"$root/etc/xdg/autostart/sigmaos-welcome.desktop" \
	"$root/usr/share/applications/sigmaos-doctor.desktop" \
	"$root/usr/share/applications/sigmaos-debian-installer.desktop" \
	"$root/etc/apt/sources.list.d/sigmaos-debian-trixie.sources" \
	"$root/etc/apt/apt.conf.d/50sigmaos-unattended-upgrades" \
	"$root/etc/sigmaos-release"; do
	# Enablement entries are absolute symlinks; -s would resolve them
	# against the host root. Their targets are verified as regular files
	# in this same list and by the dedicated -L/readlink checks below.
	if [[ ! -s "$required_file" && ! -L "$required_file" ]]; then
		echo "Debian live root filesystem is missing required file: ${required_file#"$root"/}" >&2
		find "$root" -maxdepth 8 -name '*sigmaos*' -ls >&2
		exit 1
	fi
done
for executable in "$root/usr/local/sbin/sigmaos-init-live-credentials" "$root/usr/local/bin/sigmaos-live-password" "$root/usr/local/bin/sigmaos-doctor" "$root/usr/local/bin/sigmaos-welcome"; do
	if [[ ! -x "$executable" ]]; then
		echo "Debian live credential tool is not executable: ${executable#"$root"/}" >&2
		stat -c '%A %a %n' "$executable" >&2
		exit 1
	fi
done
[[ -L "$enablement" && "$(readlink "$enablement")" == /usr/local/lib/systemd/system/sigmaos-live-credentials.service ]] || {
	echo "Debian live credential service is not enabled for multi-user.target" >&2
	exit 1
}
extras_enablement="$root/etc/systemd/system/multi-user.target.wants/sigmaos-debian-extras.service"
[[ -L "$extras_enablement" && "$(readlink "$extras_enablement")" == /usr/local/lib/systemd/system/sigmaos-debian-extras.service ]] || {
	echo "sigmaos-debian-extras.service is not enabled for multi-user.target" >&2
	exit 1
}
grep -q 'origin=SigmaOS,codename=trixie-sigmaos-security' \
	"$root/etc/apt/apt.conf.d/50sigmaos-unattended-upgrades" || {
	echo "unattended-upgrades missing SigmaOS security origin" >&2
	exit 1
}

# SigmaOS Debian overlay: the build records SIGMAOS_DEB_REPO_URL in
# etc/sigmaos-release when the overlay was enabled, so its presence is the
# authoritative signal (checking for the sources file alone let a
# live-build filename collision silently skip this gate — the overlay apt
# source was being deleted by chroot_prep's archives cleanup, 2026-12-31).
# When set, the chroot package list gains sigmaos-base + sigmaos-tor, so
# the squashfs must contain them — and sigmaos-tor's Depends: tor must
# have pulled the Debian tor daemon along.
if grep -q '^SIGMAOS_DEB_REPO_URL=' "$root/etc/sigmaos-release"; then
	[[ -f "$root/etc/apt/sources.list.d/sigmaos.list" ]] || {
		echo "overlay build is missing shipped apt source: etc/apt/sources.list.d/sigmaos.list" >&2
		exit 1
	}
	for pkg in sigmaos-base sigmaos-tor tor; do
		grep -q "^Package: ${pkg}$" "$root/var/lib/dpkg/status" || {
			echo "overlay build is missing installed package: ${pkg}" >&2
			exit 1
		}
	done
	echo "Debian overlay verified: sigmaos-base, sigmaos-tor, and tor daemon installed."
fi
echo "Debian live ISO contains the credential service, enablement links, overlay security origin, and account tools."
