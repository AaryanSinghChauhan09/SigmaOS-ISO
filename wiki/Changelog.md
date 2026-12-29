# Changelog

All notable changes to SigmaOS-ISO are documented in this file.

> **Rolling release**: SigmaOS follows a rolling-release model. There are no numbered releases. Each snapshot represents the state of the ISO at a given point in time.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/).

## [2026-12-29] — Debian installer e2e fully green (BIOS + UEFI)

### Added
- **End-to-end verification:** `debian-installer-e2e.yml` run
  `52480215515` passed both firmware legs on the keyring-enabled ISO
  (build run `52447141311`, `sigmaos-debian-rolling`, detached GPG
  signature verified): unattended install → installed filesystem
  verify → installed-system serial boot → first-boot
  `sigmaos-debian-extras.service` installing `sigmaos-base` from the
  signed `trixie-sigmaos` overlay → installed-component smoke check
  (0 failures; BIOS 1482 packages, UEFI 1490).

### Fixed
- **Phase D `/boot` resolution:** the fstab awk lookup did not skip
  comment lines, so a `# /boot ...` comment yielded mount spec `#` and
  the separate `/boot` partition was never mounted for the smoke
  check — every `linux-image` `/boot/*` payload false-failed. Now
  guarded with `!/^#/`, matching Phase B.

## [2026-12-29] — Installed-component smoke check + launcher cleanup

### Fixed
- **Installed smoke check false positives:** Phase D now mounts the
  separate `/boot` partition (partman LVM recipe) before auditing, so
  kernel `.list` payload entries resolve; missing dpkg conffiles (and
  directories holding only conffiles) are WARN not FAIL; template unit
  instances (`getty@tty1.service`) resolve to their `getty@.service`
  template across the `systemd.unit(5)` search path.
- **Dangling installer launcher:** `sigmaos-debian-installer.desktop`
  (shipped via `includes.chroot`) pointed at
  `/usr/sbin/debian-installer-launcher`, which is not carried into
  installed systems. The first-boot extras unit now removes it,
  guarded by `[ -d /run/live/medium ]` so the live image keeps the
  "Install SigmaOS" menu entry.

## [2026-12-28] — Debian installer e2e regression fixes

### Fixed
- **BIOS install (Phase A):** removed `shim-signed` and
  `grub-efi-amd64-signed` from `sigmaos.list.chroot`. They were redundant
  in the live rootfs (live-build's `binary_grub-efi` already builds the
  signed chain into the El Torito image) and, once copied into the d-i
  install target, made grub-installer's BIOS-path purge of EFI
  bootloaders fail — `grub-efi-amd64-signed` is Essential/protected and
  `shim-signed` blocks `grub-efi-amd64-bin` removal.
- **First-boot extras (Phase D):** the installed system inherited the
  live rootfs's `file:/run/live/medium` apt source, which is dead after
  install and made `apt-get update` exit 100 — so
  `sigmaos-debian-extras.service` never installed `sigmaos-base`. The
  installer `preseed/late_command` (shipped + CI preseed) now strips
  live-medium/cdrom entries, and the extras unit repeats the strip in
  `ExecStartPre` for installs done without the preseed.

## [2026-12-20] — Debian rolling release published

### Added
- `sigmaos-debian-rolling` GitHub release now carries the full Debian
  trixie hybrid ISO split parts (`*.part`), checksums, build manifest,
  and metadata — downloadable installation media for the Debian track.
- Publish step hardened: release is created empty, then assets upload
  with retries (fixes transient uploads.github.com 404 seen on run
  50623135699).

## [2026-12-20] — Debian release publish fix

### Fixed
- `publish-debian-release` uploaded the unsplit 2.6 GB ISO alongside the
  `.part` splits, exceeding GitHub's 2 GiB asset limit (HTTP 422). The
  full ISO is now removed from the staged assets after splitting; the
  release carries only `*.part` files, `*.parts.sha256`,
  `*.iso.sha256`, `build-manifest.txt`, `build-metadata.txt`, and the
  optional detached signature.

## [2026-12-20] — Installer e2e artifact name fix

### Fixed
- `debian-installer-e2e.yml` referenced
  `sigmaos-debian-stable-live-iso`, but the build workflow uploads
  `sigmaos-debian-trixie-live-iso`; the resolve step would have failed
  to locate the ISO. Corrected, and the workflow was dispatched against
  build run 50585987645 for a real end-to-end run.

## [2026-12-20] — Installer e2e cdrom-detect fix

### Fixed
- First real `debian-installer-e2e` run exposed an infinite loop: d-i
  booted fine but sat on "Retry mounting installation media?" —
  `auto=true` kept answering the default Yes while the attached live
  ISO is not recognized as installer media. The CI preseed now sets
  `cdrom-detect/retry=false` and `manual_config=false` so the install
  proceeds via the preseeded network mirror.

## [2026-12-20] — Debian live build fixes

### Fixed
- Pinned snapshot bumped to `20261220T000000Z`; new
  `config/hooks/normal/8000-sigmaos-apt-snapshot.hook.chroot` (moved
  2026-12-27 from the unscanned `hooks.chroot/` dir — live-build only
  runs `config/hooks/{normal,live}/*.chroot`) writes
  `/etc/apt/apt.conf.d/99sigmaos-snapshot` (`Acquire::Check-Valid-Until
  "false"`) whenever image sources point at snapshot.debian.org, covering
  apt invocations `--apt-options` cannot reach (debian-installer chroot).
- `verify_debian_live_contents.sh`: `-s` no longer applied to absolute
  enablement symlinks (resolved against host root); symlinks accepted,
  targets still verified.

## [2026-12-19] — Debian live snapshot pinning

### Added
- `SIGMAOS_DEBIAN_SNAPSHOT` pin for the Debian live build (default
  `20261220T000000Z`; `off` uses live mirrors). `auto/config` and
  `scripts/build_debian_live.sh` point bootstrap/chroot/binary/security/
  installer mirrors at `snapshot.debian.org` when pinned and set
  `Acquire::Check-Valid-Until=false` for immutable archives.
- Build manifest now records the snapshot pin, `SOURCE_DATE_EPOCH`,
  `filesystem.packages`, best-effort `apt-cache policy`, and the
  live-build config file list; `/etc/sigmaos-release` records the pin.

### Fixed
- `iso/debian-live/auto/config` re-enters `lb config` with `noauto` so
  live-build's automatic `auto/config` execution cannot recurse.

## [2026-12-14] — Debian live image expansion; swappable registry; wiki sync

### Added
- Swappable component registry (`iso/archiso/swappable.toml`) with seven
  enumerated subsystems (session, bootloader, kernel, shell, theme, display
  manager, encryption); single source of truth for installer validation and
  generated documentation.
- Wiki auto-sync via GitHub Actions (`sync-wiki.yml`): canonical `wiki/`
  pages are pushed to the standalone SigmaOS-ISO-Wiki repository on every
  push to `main`.
- ShellCheck CI job (`ci.yml`) over all shipped `sigmaos-*` tools.
- Installer dry-run CI job: `--dry-run --confirm-disk /dev/null` must exit 0
  for every valid session value.
- Invalid env-var rejection CI job: unrecognised `SIGMAOS_*` values must
  exit 1 and print the valid list.
- `tools-sigmaos.sh` with `deps`, `peers`, `link`, `check`, and `sync`
  subcommands for fleet interconnect.
- Debian stable live image package list expanded to match a Debian live
  standard profile: non-free firmware (`firmware-linux-nonfree`,
  `firmware-iwlwifi`, `firmware-atheros`, `firmware-realtek`,
  `firmware-amd-graphics`, `firmware-misc-nonfree`), laptop power management
  (`tlp`, `acpi`, `acpid`), full XFCE extras (`xfce4-terminal`,
  `xfce4-screenshooter`, `xfce4-whiskermenu-plugin`, `xfce4-power-manager`,
  `thunar`, `mousepad`, `ristretto`, `engrampa`), media stack (`vlc`,
  `gstreamer1.0-plugins-good`), accessibility (`at-spi2-core`), security
  hardening (`apparmor`, `apparmor-profiles`, `ufw`), fonts
  (`fonts-liberation`, `fonts-noto`, `fonts-noto-color-emoji`), and
  networking (`network-manager-gnome`, `wpasupplicant`).

### Changed
- `sigmaos-doctor`: replaced `archlinux.org` ping target with `1.1.1.1`;
  fixed summary footer docs URL to point at the SigmaOS ISO wiki.
- `sigmaos-install`: added `validate_env_overrides()` — rejects unrecognised
  `SIGMAOS_*` values before any target-disk resolution, partitioning, or
  formatting; exits 1 with the valid-value list while all disks are untouched.

## [2026-12-06] — Snapshot rollback CI

### Added
- Snapshot rollback CI workflow

## [2026-11-24] — UEFI boot fix

### Fixed
- UEFI boot regression introduced in previous snapshot

## [2026-11-01] — Debian stable live image

### Added
- Initial Debian stable-based live image
