#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Build the Debian trixie based SigmaOS live desktop image.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(dirname "$SCRIPT_DIR")"
PROFILE_DIR="$ROOT_DIR/iso/debian-live/config"
WORK_ROOT="${SIGMAOS_DEBIAN_WORK_ROOT:-$ROOT_DIR/work/debian-live}"
if [[ -z "${SIGMAOS_DEBIAN_WORK_ROOT:-}" ]] && command -v findmnt >/dev/null 2>&1; then
  mount_opts="$(findmnt -no OPTIONS -T "$ROOT_DIR" 2>/dev/null || true)"
  case ",$mount_opts," in
    *,nodev,*|*,noexec,*)
      WORK_ROOT="/var/tmp/sigmaos-debian-live-work"
      ;;
  esac
fi
OUT_DIR="$ROOT_DIR/out/debian"
IMAGE_NAME="sigmaos-debian"
DEBIAN_DIST="${SIGMAOS_DEBIAN_DIST:-trixie}"
DEBIAN_ARCH="${SIGMAOS_DEBIAN_ARCH:-amd64}"
case "$DEBIAN_ARCH" in
  amd64|arm64|armhf|riscv64) ;;
  *) echo "Unsupported SIGMAOS_DEBIAN_ARCH '$DEBIAN_ARCH' (supported: amd64, arm64, armhf, riscv64)" >&2; exit 2 ;;
esac
DEBIAN_INSTALLER="${SIGMAOS_DEBIAN_INSTALLER:-live}"
if [[ -z "${SIGMAOS_DEBIAN_INSTALLER:-}" ]] && [[ -f /usr/lib/live/build/lb_binary_debian-installer ]] \
   && grep -Fq 'linux-image-2.6-amd64' /usr/lib/live/build/lb_binary_debian-installer; then
  echo "Warning: host live-build hardcodes legacy lilo/linux-image-2.6-amd64; using --debian-installer none (run inside debian:trixie-slim for live d-i)." >&2
  DEBIAN_INSTALLER="none"
fi

. "$ROOT_DIR/iso/debian-live/auto/snapshot.env"
APT_OPTIONS="--yes -o Acquire::Retries=5 -o Acquire::ForceIPv4=true"
if [[ -n "$SIGMAOS_DEBIAN_SNAPSHOT_BASE" ]]; then
  # snapshot.debian.org serves immutable archives; Release Valid-Until may
  # be in the past for older pins, so don't treat it as a freshness failure.
  APT_OPTIONS="$APT_OPTIONS -o Acquire::Check-Valid-Until=false"
fi

usage() {
  cat <<'EOF'
Usage: scripts/build_debian_live.sh [--validate-only | --build]

  --validate-only  Check the profile and live-build configuration without
                   acquiring packages or building an image.
  --build          Build an amd64 hybrid live ISO from the pinned Debian
                   trixie snapshot (SIGMAOS_DEBIAN_SNAPSHOT, default
                   20261220T000000Z; set to 'off' for live mirrors).
                   Requires root and live-build, debootstrap, and xorriso.

  Environment:
    SIGMAOS_DEB_REPO_URL     When set, ship the SigmaOS trixie-sigmaos
                             overlay keyring + sources entry in the image.
    SIGMAOS_ARCHIVE_KEYRING  Path to the sigmaos-archive-keyring .gpg
                             (required when SIGMAOS_DEB_REPO_URL is set).
    SIGMAOS_APT_PROXY        Optional HTTP proxy URL (e.g. http://127.0.0.1:3142
                             from SigmaOS-apt-cacher-ng) for live-build APT.
EOF
}

mode="${1:---validate-only}"
case "$mode" in
  --validate-only|--build) ;;
  -h|--help) usage; exit 0 ;;
  *) usage >&2; exit 2 ;;
esac
if [[ $# -gt 1 ]]; then
  usage >&2
  exit 2
fi

package_list="$PROFILE_DIR/package-lists/sigmaos.list.chroot"
[[ -s "$package_list" ]] || { echo "Missing Debian live package list: $package_list" >&2; exit 1; }
credential_service="$PROFILE_DIR/includes.chroot/usr/local/lib/systemd/system/sigmaos-live-credentials.service"
credential_initializer="$PROFILE_DIR/includes.chroot/usr/local/sbin/sigmaos-init-live-credentials"
password_reveal="$PROFILE_DIR/includes.chroot/usr/local/bin/sigmaos-live-password"
desktop_autostart="$PROFILE_DIR/includes.chroot/etc/xdg/autostart/sigmaos-live-credential.desktop"
credential_enablement="$PROFILE_DIR/includes.chroot/etc/systemd/system/multi-user.target.wants/sigmaos-live-credentials.service"
[[ -s "$credential_service" && -x "$credential_initializer" && -x "$password_reveal" \
   && -s "$desktop_autostart" && -L "$credential_enablement" \
   && "$(readlink "$credential_enablement")" == /usr/local/lib/systemd/system/sigmaos-live-credentials.service ]] || {
  echo "Debian live credential service, initializer, reveal command, or desktop autostart is missing." >&2
  exit 1
}
sh -n "$credential_initializer" "$password_reveal"
doctor_tool="$PROFILE_DIR/includes.chroot/usr/local/bin/sigmaos-doctor"
welcome_tool="$PROFILE_DIR/includes.chroot/usr/local/bin/sigmaos-welcome"
welcome_data="$PROFILE_DIR/includes.chroot/usr/share/sigmaos/welcome.txt"
[[ -x "$doctor_tool" && -x "$welcome_tool" && -s "$welcome_data" ]] || {
  echo "Debian live SigmaOS tools (sigmaos-doctor, sigmaos-welcome, welcome.txt) are missing." >&2
  exit 1
}
bash -n "$doctor_tool" "$welcome_tool"
forensic_tool="$PROFILE_DIR/includes.chroot/usr/local/sbin/sigmaos-forensic-mode"
forensic_rule="$PROFILE_DIR/includes.chroot/etc/udev/rules.d/85-sigmaos-forensic-noautomount.rules"
[[ -x "$forensic_tool" && -s "$forensic_rule" ]] || {
  echo "Debian live forensic no-automount helper or udev rule is missing." >&2
  exit 1
}
sh -n "$forensic_tool"
if awk 'NF && $1 !~ /^#/ && $1 !~ /^[[:alnum:]][[:alnum:]+.-]*$/ { bad = 1 } END { exit bad }' "$package_list"; then
  :
else
  echo "Package list contains an invalid entry: $package_list" >&2
  exit 1
fi
for package in task-xfce-desktop live-boot live-config network-manager; do
  grep -Fxq "$package" "$package_list" || {
    echo "Required Debian live package is missing: $package" >&2
    exit 1
  }
done

command -v lb >/dev/null 2>&1 || {
  echo "Required build tool not found: lb" >&2
  exit 1
}

configure_live_build() (
  cd "$1"
  lb_args=(
    --ignore-system-defaults
    --mode debian
    --distribution "$DEBIAN_DIST"
    --archive-areas "main contrib non-free non-free-firmware"
    --architectures "$DEBIAN_ARCH"
    --binary-image iso-hybrid
    --iso-volume SIGMAOS_DEBIAN
    --apt-recommends true
    --apt-options "$APT_OPTIONS"
    --initsystem systemd
    --security false
    --firmware-chroot false
    --firmware-binary false
    --debian-installer "$DEBIAN_INSTALLER"
    --bootappend-live "boot=live components username=sigmaos hostname=sigmaos locales=en_US.UTF-8 console=tty0 console=ttyS0,115200n8"
  )
  if [[ -n "$SIGMAOS_DEBIAN_SNAPSHOT_BASE" ]]; then
    lb_args+=(
      --mirror-bootstrap "$SIGMAOS_DEBIAN_SNAPSHOT_BASE"
      --mirror-chroot "$SIGMAOS_DEBIAN_SNAPSHOT_BASE"
      --mirror-chroot-security "$SIGMAOS_DEBIAN_SECURITY_SNAPSHOT_BASE"
      --mirror-binary "$SIGMAOS_DEBIAN_SNAPSHOT_BASE"
      --mirror-binary-security "$SIGMAOS_DEBIAN_SECURITY_SNAPSHOT_BASE"
      --mirror-debian-installer "$SIGMAOS_DEBIAN_SNAPSHOT_BASE"
    )
  fi
  if [[ -n "${SIGMAOS_APT_PROXY:-}" ]]; then
    lb_args+=(--apt-http-proxy "$SIGMAOS_APT_PROXY")
  fi
  lb config "${lb_args[@]}"
)

validate_live_build_config() {
  local validation_dir
  validation_dir="$(mktemp -d "${TMPDIR:-/tmp}/sigmaos-debian-profile.XXXXXX")"
  trap 'rm -rf "$validation_dir"' RETURN
  cp -a "$PROFILE_DIR" "$validation_dir/config"
  (
    configure_live_build "$validation_dir"
  )
  [[ -s "$validation_dir/config/package-lists/sigmaos.list.chroot" \
     && -s "$validation_dir/config/includes.chroot/usr/local/lib/systemd/system/sigmaos-live-credentials.service" ]] || {
    echo "live-build configuration did not preserve the SigmaOS package list and chroot includes." >&2
    return 1
  }
}

validate_live_build_config
if [[ "$mode" == "--validate-only" ]]; then
  package_count="$(awk 'NF && $1 !~ /^#/ { count++ } END { print count+0 }' "$package_list")"
  echo "Debian $DEBIAN_DIST live profile validated ($package_count packages; snapshot=$SIGMAOS_DEBIAN_SNAPSHOT)."
  exit 0
fi

for tool in debootstrap xorriso; do
  command -v "$tool" >/dev/null 2>&1 || {
    echo "Required build tool not found: $tool" >&2
    exit 1
  }
done
[[ "$(id -u)" -eq 0 ]] || {
  echo "Debian live-build must run as root; use sudo scripts/build_debian_live.sh --build" >&2
  exit 1
}

mkdir -p "$WORK_ROOT" "$OUT_DIR"
rm -rf "$WORK_ROOT/config" "$WORK_ROOT/auto" "$WORK_ROOT/local" \
  "$WORK_ROOT/chroot" "$WORK_ROOT/binary" "$WORK_ROOT/cache" \
  "$WORK_ROOT/.build" "$WORK_ROOT/.stage"
export SOURCE_DATE_EPOCH="${SOURCE_DATE_EPOCH:-$(git -C "$ROOT_DIR" log -1 --format=%ct 2>/dev/null || date +%s)}"
cp -a "$PROFILE_DIR" "$WORK_ROOT/config"
{
  echo "SIGMAOS_DEBIAN_SNAPSHOT=$SIGMAOS_DEBIAN_SNAPSHOT"
  echo "SOURCE_DATE_EPOCH=$SOURCE_DATE_EPOCH"
} >> "$WORK_ROOT/config/includes.chroot/etc/sigmaos-release"

# SigmaOS Debian overlay: when SIGMAOS_DEB_REPO_URL is set, ship the archive
# public keyring and an apt sources entry so installed systems can
# `apt install sigmaos-*` from trixie-sigmaos. SIGMAOS_ARCHIVE_KEYRING must
# point at the sigmaos-archive-keyring .gpg built by SigmaOS-pkgs-deb.
if [[ -n "${SIGMAOS_DEB_REPO_URL:-}" ]]; then
  keyring_src="${SIGMAOS_ARCHIVE_KEYRING:-}"
  [[ -n "$keyring_src" && -f "$keyring_src" ]] || {
    echo "SIGMAOS_DEB_REPO_URL is set but SIGMAOS_ARCHIVE_KEYRING is missing or not a file." >&2
    echo "Build sigmaos-archive-keyring with SigmaOS-pkgs-deb/scripts/build-keyring-deb.sh first." >&2
    exit 1
  }
  keyrings_dir="$WORK_ROOT/config/includes.chroot/usr/share/keyrings"
  apt_sources_dir="$WORK_ROOT/config/includes.chroot/etc/apt/sources.list.d"
  mkdir -p "$keyrings_dir" "$apt_sources_dir"
  install -m 0644 "$keyring_src" "$keyrings_dir/sigmaos-archive-keyring.gpg"
  # One-line .list format (not deb822): live-build's config/archives only
  # installs *.list.chroot before the chroot apt update, and includes.chroot
  # is copied later — using the same filename lets the includes copy
  # overwrite the build-time entry below with the signed-by version that
  # ships in the image. Two different files declaring the same suites with
  # different Trusted options make apt fail ("Conflicting values set for
  # option Trusted").
  cat > "$apt_sources_dir/sigmaos.list" <<EOF
deb [signed-by=/usr/share/keyrings/sigmaos-archive-keyring.gpg] ${SIGMAOS_DEB_REPO_URL} trixie-sigmaos main
deb [signed-by=/usr/share/keyrings/sigmaos-archive-keyring.gpg] ${SIGMAOS_DEB_REPO_URL} trixie-sigmaos-security main
EOF
  {
    echo "SIGMAOS_DEB_REPO_URL=$SIGMAOS_DEB_REPO_URL"
    echo "SIGMAOS_ARCHIVE_KEYRING=$(basename "$keyring_src")"
  } >> "$WORK_ROOT/config/includes.chroot/etc/sigmaos-release"

  # The live image's sources.list.d does not reliably reach the installed
  # system (d-i's copy semantics differ between deb822 .sources and one-line
  # .list entries — the installer e2e caught sigmaos.list missing on the
  # installed disk). Inject the overlay source deterministically via the
  # preseed late_command instead: it runs in-target at the end of install.
  # Merge with the existing late_command (live-medium/cdrom cleanup) by
  # rewriting that single line in the per-build WORK_ROOT copy only — the
  # checked-in preseed.cfg stays untouched for non-overlay builds.
  preseed_dst="$WORK_ROOT/config/includes.installer/preseed.cfg"
  [[ -f "$preseed_dst" ]] || { echo "preseed.cfg missing under WORK_ROOT config" >&2; exit 1; }
  late_cmd="d-i preseed/late_command string in-target sh -c 'sed -i -e \"/run\\/live\\/medium/d\" -e \"/^deb .*cdrom:/d\" /etc/apt/sources.list; printf \"%s\\n\" \"deb [signed-by=/usr/share/keyrings/sigmaos-archive-keyring.gpg] $SIGMAOS_DEB_REPO_URL trixie-sigmaos main\" \"deb [signed-by=/usr/share/keyrings/sigmaos-archive-keyring.gpg] $SIGMAOS_DEB_REPO_URL trixie-sigmaos-security main\" > /etc/apt/sources.list.d/sigmaos.list'"
  grep -q '^d-i preseed/late_command ' "$preseed_dst" || {
    echo "preseed.cfg has no late_command line to extend" >&2; exit 1; }
  # Replace every late_command line (there must be exactly one) with the
  # merged command; fail loudly if the file shape is unexpected.
  late_count="$(grep -c '^d-i preseed/late_command ' "$preseed_dst")"
  [[ "$late_count" == "1" ]] || { echo "expected exactly 1 preseed late_command, found $late_count" >&2; exit 1; }
  # Pure-bash rewrite (the trixie-slim build container has no python3/awk
  # guarantee); ENVIRON-free so backslash escapes in late_cmd survive.
  preseed_tmp="$preseed_dst.tmp.$$"
  while IFS= read -r _line; do
    case "$_line" in
      "d-i preseed/late_command "*) printf '%s\n' "$late_cmd" ;;
      *) printf '%s\n' "$_line" ;;
    esac
  done < "$preseed_dst" > "$preseed_tmp"
  mv "$preseed_tmp" "$preseed_dst"
  grep -q 'trixie-sigmaos-security main' "$preseed_dst" || {
    echo "failed to inject overlay source into preseed late_command" >&2; exit 1; }
  echo "preseed late_command extended: installed system gets sigmaos.list overlay source"

  # The trixie-sigmaos overlay is signed (InRelease + sigmaos-archive-keyring).
  # Do NOT add a config/archives entry for it: live-build's chroot_archives
  # install pass copies *.list.chroot into sources.list.d on EVERY pass
  # (chroot, binary, source), so a build-time trusted=yes entry would (a)
  # collide with the shipped signed-by sigmaos.list on apt's Trusted option
  # during the hooks and binary stages, and (b) ship trusted=yes in the final
  # image. Instead a chroot hook installs the overlay set AFTER
  # chroot_includes_after_packages has placed sigmaos.list + the keyring —
  # the signed-by entry is then the only view of the overlay all build long.
  # Component debs are amd64/all only — skip non-amd64 arches.
  if [[ "$DEBIAN_ARCH" == "amd64" ]]; then
    hooks_dir="$WORK_ROOT/config/hooks/normal"
    mkdir -p "$hooks_dir"
    cat > "$hooks_dir/4900-sigmaos-overlay-debs.hook.chroot" <<'HOOK'
#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Install the SigmaOS overlay set from trixie-sigmaos. Runs after
# chroot_includes_after_packages, so the shipped signed-by sigmaos.list and
# sigmaos-archive-keyring.gpg are already in place. sigmaos-tor pulls the
# Debian tor daemon via Depends, giving the live image a running Tor
# service plus the SigmaOS controller CLI.
set -e
# Pinned snapshot.debian.org Release files carry an immutable Valid-Until
# that expires while the snapshot is still fetchable; without this override
# `apt-get update` exits non-zero (CI run 52903281526). Harmless on live mirrors.
apt-get -o Acquire::Check-Valid-Until=false update
# includes.chroot ships /etc files (e.g. xdg autostart .desktop) that the
# overlay debs also carry as conffiles; without confold dpkg stops on a
# conffile prompt with no tty (CI 52904285741: sigmaos-live-credentials).
apt-get install -y --no-install-recommends \
    -o Dpkg::Options::="--force-confdef" \
    -o Dpkg::Options::="--force-confold" \
    sigmaos-base sigmaos-tor
HOOK
    chmod 0755 "$hooks_dir/4900-sigmaos-overlay-debs.hook.chroot"
    echo "SigmaOS Debian overlay enabled: $SIGMAOS_DEB_REPO_URL (sigmaos-base, sigmaos-tor installed via chroot hook)"
  else
    echo "SigmaOS Debian overlay sources shipped for $DEBIAN_ARCH, but component debs are amd64-only — overlay debs not installed" >&2
  fi
fi
configure_live_build "$WORK_ROOT"
cd "$WORK_ROOT"
# live-build invokes mksquashfs without timestamp flags; the chroot-side
# wrapper (includes.chroot/usr/local/bin/mksquashfs) only exists once the
# chroot is populated, so also wrap the host binary for the non-chroot
# binary-rootfs path. Both clamp all squashfs timestamps to
# SOURCE_DATE_EPOCH when it is set.
if [[ -x /usr/bin/mksquashfs && ! -e /usr/local/bin/mksquashfs ]]; then
  cat > /usr/local/bin/mksquashfs <<'WRAPPER'
#!/bin/sh
if [ -n "${SOURCE_DATE_EPOCH:-}" ]; then
    exec /usr/bin/mksquashfs -mkfs-time "$SOURCE_DATE_EPOCH" \
        -all-time "$SOURCE_DATE_EPOCH" "$@"
fi
exec /usr/bin/mksquashfs "$@"
WRAPPER
  chmod 0755 /usr/local/bin/mksquashfs
fi
# live-build's Repack_initrd pipes cpio through plain `gzip -9`, which stamps
# the wall-clock time into the gzip header. Wrap gzip so compression is
# deterministic when SOURCE_DATE_EPOCH is set (-n omits name+timestamp).
if [[ -x /usr/bin/gzip && ! -e /usr/local/bin/gzip ]]; then
  cat > /usr/local/bin/gzip <<'WRAPPER'
#!/bin/sh
if [ -n "${SOURCE_DATE_EPOCH:-}" ]; then
    exec /usr/bin/gzip -n "$@"
fi
exec /usr/bin/gzip "$@"
WRAPPER
  chmod 0755 /usr/local/bin/gzip
fi
# live-build's Repack_initrd extracts the downloaded d-i initrd with plain
# `cpio -i`, which stamps wall-clock extraction time into every file; the
# re-archive (`cpio -H newc -o`) then embeds those times in each header.
# Patch the vendored script to preserve archive mtimes on extraction so
# the repacked initrd is byte-identical across builds.
DI_INSTALLER=/usr/lib/live/build/installer_debian-installer
if [[ -f "$DI_INSTALLER" ]] && ! grep -q 'SOURCE_DATE_EPOCH:-0' "$DI_INSTALLER"; then
  # -m preserves file mtimes from the downloaded initrd, but directory
  # mtimes are always reset to extraction time (contents are written
  # into them during unpack), so every entry is additionally clamped to
  # SOURCE_DATE_EPOCH immediately before re-archiving.
  sed -i \
    -e 's|cpio -i --make-directories|cpio -i -m --make-directories|' \
    -e 's#find -print0 | cpio -H newc -o0#find . -exec touch -h -d "@${SOURCE_DATE_EPOCH:-0}" {} + \&\& find -print0 | cpio -H newc -o0 --reproducible#' \
    "$DI_INSTALLER"
fi
# The installer chroot is a fresh cache/bootstrap copy — chroot hooks and
# includes.chroot never reach its /etc/apt, and --apt-options does not
# reach its bare `apt-get update`. When the Debian mirror is a dated
# snapshot whose Release Valid-Until has lapsed, that update fails. Patch
# the vendored script to (a) pass Check-Valid-Until=false on that update
# and (b) add the same option to the generated udeb apt.conf, which uses
# a private Dir::Etc and ignores /etc/apt/apt.conf.d. Build-time only;
# nothing here ships in the image.
if [[ -n "$SIGMAOS_DEBIAN_SNAPSHOT_BASE" && -f "$DI_INSTALLER" ]]; then
  sed -i \
    -e 's|Chroot chroot "apt-get update"|Chroot chroot "apt-get -o Acquire::Check-Valid-Until=false update"|' \
    -e 's|Acquire::Languages "none";|Acquire::Languages "none";\n\t\tAcquire::Check-Valid-Until "false";|' \
    "$DI_INSTALLER"
fi
# includes.installer files are copied into the repacked initrd with their
# on-disk mtimes (git checkout time). Clamp them to SOURCE_DATE_EPOCH so
# the initrd does not depend on when the workspace was checked out.
if [[ -n "${SOURCE_DATE_EPOCH:-}" && -d "$PROFILE_DIR/includes.installer" ]]; then
  find "$PROFILE_DIR/includes.installer" -exec touch -h -d "@$SOURCE_DATE_EPOCH" {} +
fi
lb build 2>&1 | tee "$OUT_DIR/build.log"

image="$WORK_ROOT/live-image-${DEBIAN_ARCH}.hybrid.iso"
[[ -s "$image" ]] || { echo "live-build did not produce $image" >&2; exit 1; }
size="$(stat -c '%s' "$image")"
(( size >= 104857600 )) || { echo "ISO is suspiciously small: $size bytes" >&2; exit 1; }
xorriso -indev "$image" -find / -maxdepth 0 >/dev/null
output="$OUT_DIR/${IMAGE_NAME}-${DEBIAN_ARCH}.hybrid.iso"
manifest="$OUT_DIR/${IMAGE_NAME}-${DEBIAN_ARCH}.manifest.txt"
install -m 0644 "$image" "$output"
sha256sum "$output" > "$output.sha256"
{
  echo "SIGMAOS_DEBIAN_DIST=$DEBIAN_DIST"
  echo "SIGMAOS_DEBIAN_SNAPSHOT=$SIGMAOS_DEBIAN_SNAPSHOT"
  echo "SOURCE_DATE_EPOCH=$SOURCE_DATE_EPOCH"
  echo "# dpkg-query -W equivalent (live-build filesystem.packages)"
  if [[ -f "$WORK_ROOT/binary/live/filesystem.packages" ]]; then
    cat "$WORK_ROOT/binary/live/filesystem.packages"
  else
    echo "# filesystem.packages missing"
  fi
  echo "# apt-cache policy (build chroot, best-effort)"
  if [[ -x "$WORK_ROOT/chroot/usr/bin/apt-cache" ]]; then
    chroot "$WORK_ROOT/chroot" /usr/bin/apt-cache policy 2>/dev/null || echo "# apt-cache policy failed"
  else
    echo "# apt-cache policy unavailable: chroot not present after build"
  fi
  echo "# live-build config files"
  if [[ -d "$WORK_ROOT/config" ]]; then
    find "$WORK_ROOT/config" -type f -printf '%P\n' | sort
  else
    echo "# config tree missing"
  fi
} > "$manifest"
echo "Validated Debian $DEBIAN_DIST live ISO: $output ($size bytes; snapshot=$SIGMAOS_DEBIAN_SNAPSHOT)"
