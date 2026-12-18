# SigmaOS-ISO

SigmaOS is a rolling-release Linux distribution delivered as live ISOs with integrated installers for developers, power users, and AI-assisted workflows:
- **Arch Flagship Edition (`iso/archiso/`):** `scripts/build_iso.sh` (Hyprland/Wayland, `sigmaos-install`).
- **Debian Trixie Edition (`iso/debian-live/`):** `scripts/build_debian_live.sh` (pinned `trixie`, XFCE, PipeWire/WirePlumber, `deb822` `trixie-security` sources, `unattended-upgrades`, CUPS/Bluetooth/Orca, `preseed.cfg`, `SOURCE_DATE_EPOCH` + manifest, ephemeral `/run` live credentials).

## Download

The latest rolling image is always available at:

https://github.com/AaryanSinghChauhan09/SigmaOS-ISO/releases/tag/rolling

> **Note**: SigmaOS does not use numbered release tags. The `rolling` tag always points to the most recent snapshot.

## Navigation

- [Architecture](Architecture.md) — Component map and design decisions
- [Installer](Installer.md) — Installation flags, env overrides, examples
- [Swappable Components](Swappable-Components.md) — Subsystems you can swap at install time
- [Security](Security.md) — Firewall, LUKS2 encryption, Secure Boot, live session password
- [Development](Development.md) — Building, testing, and contributing
- [Changelog](Changelog.md) — History of notable changes

## About the wiki

This wiki is auto-synced from the `wiki/` directory of the main repository. Edit the Markdown files in that directory and open a pull request; the sync workflow pushes them here on merge to `main`.
