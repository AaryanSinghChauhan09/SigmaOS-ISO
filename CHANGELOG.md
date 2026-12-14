# Changelog

All notable changes to SigmaOS-ISO are documented here.

SigmaOS-ISO is a **rolling release**: `main` is always current, images are
built from `main` on every push, and there are no version tags or GitHub
release milestones. Dates below record when a change landed on `main`, not a
tagged release; historical GitHub release tags predating this model are
deprecated and slated for removal.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/).

## [unreleased]

### Added
- `COMPONENT.toml` component manifest: consumes the seven specced SigmaOS
  Rust components plus the extracted tool repositories (`SigmaOS-doctor`,
  `SigmaOS-welcome`,  `SigmaOS-live-password`) and `SigmaOS-first-boot`;
  `consumed_by` is empty because the ISO is the integration leaf, and all
  twelve installer `SIGMAOS_*` environment overrides are declared as
  capabilities.
- `iso/archiso/swappable.toml` — single registry of every swappable installer
  subsystem (session, bootloader, kernel, shell, theme, display manager,
  encryption), shipped inside the live image at
  `/usr/share/sigmaos/swappable.toml` for runtime validation.
- `scripts/gen-swappable-docs.sh` — generates `wiki/Swappable-Components.md`
  from the registry so installer validation and documentation share one
  source of truth; CI and hygiene checks assert the page stays regenerated.
- `sigmaos-install` now validates every `SIGMAOS_*` override against the
  registry (`validate_env_overrides`) and exits 1 with the list of valid
  values **before** any target-disk resolution, partitioning, or formatting.
- CI jobs: shellcheck over the shipped `sigmaos-*` tools, installer dry-run
  validation (`--dry-run --confirm-disk /dev/null` must exit 0 for every
  valid session), invalid env-var rejection (`SIGMAOS_SESSION=invalid`
  must exit 1 listing valid values), and generated wiki page freshness.
- `.github/workflows/sync-wiki.yml` — pushes the canonical `wiki/` pages to
  the standalone `SigmaOS-ISO-Wiki` repository on every push to `main`.
- Component wiki pages: Home, Architecture (cross-component Mermaid graph),
  Development, Swappable Components, Installer, Security, Changelog.
- `tools-sigmaos.sh` fleet interconnect listing the seven specced Rust
  component repositories as deps.

### Fixed
- `sigmaos-doctor` internet connectivity probe now pings `1.1.1.1`
  instead of a third-party domain, and its summary footer points at the
  SigmaOS ISO wiki only.
- Installer dry runs no longer require a block device or an interactive
  terminal when `--confirm-disk` supplies a planning token; the destructive
  path still requires a real block device.

## [2026-12-12]

### Added
- Debian stable live image target: `iso/debian-live/` package profile,
  `scripts/build_debian_live.sh` validation/build entry point, and a
  dedicated `debian-live-build.yml` workflow publishing the hybrid ISO.
  The Debian image ships the XFCE desktop and Debian kernel/APT stack; it
  does not yet include the installer.

## [2026-12-06]

### Added
- Full installer end-to-end CI (`installer-e2e.yml`): boots the built ISO in
  QEMU/OVMF, drives `sigmaos-install` against a blank virtio disk through
  the serial console, boots the installed disk, and asserts systemd,
  NetworkManager, and nftables are active plus a full `pacman -Syu` on the
  installed system.
- Snapshot rollback verification in the same pipeline: phase C mutates the
  installed system, snapshots, mutates again, rolls back, and asserts the
  rolled-back state.

## [2026-11-24]

### Fixed
- UEFI boot path repaired for the rolling image (`sigmaos-desktop-*-uefi`):
  removable-media fallback loader (`\EFI\BOOT\BOOTX64.EFI`) plus NVRAM-less
  install paths; BIOS (syslinux) booting is unchanged.
