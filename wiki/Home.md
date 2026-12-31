# SigmaOS-ISO

SigmaOS is a rolling-release Linux distribution delivered as live ISOs with integrated installers for developers, power users, and AI-assisted workflows:
- **Arch Flagship Edition (`iso/archiso/`):** `scripts/build_archiso.sh` (Hyprland/Wayland, `sigmaos-install`).
- **Debian Trixie Edition (`iso/debian-live/`):** `scripts/build_debian_live.sh` (pinned `trixie`, XFCE, PipeWire/WirePlumber, `deb822` `trixie-security` sources, `unattended-upgrades`, CUPS/Bluetooth/Orca, `preseed.cfg`, `SOURCE_DATE_EPOCH` + manifest, ephemeral `/run` live credentials).

## Download

SigmaOS is a rolling release — there are no numbered tags. Each base
track publishes its own rolling release:

- **Arch flagship edition:**
  [sigmaos-rolling](https://github.com/AaryanSinghChauhan09/SigmaOS-ISO/releases/tag/sigmaos-rolling)
- **Debian trixie edition:**
  [sigmaos-debian-rolling](https://github.com/AaryanSinghChauhan09/SigmaOS-ISO/releases/tag/sigmaos-debian-rolling)

Fresh images are also built from `main` on every push — see the
[rolling ISO build workflow](https://github.com/AaryanSinghChauhan09/SigmaOS-ISO/actions/workflows/build-iso.yml)
and the
[Debian live build workflow](https://github.com/AaryanSinghChauhan09/SigmaOS-ISO/actions/workflows/debian-live-build.yml).

ISO assets are split into `*.part*` files to stay under GitHub's 2 GiB
asset limit — reassemble with `cat sigmaos-*.iso.part* > image.iso` and
verify against the published `.sha256` files.

## Navigation

- [Architecture](Architecture.md) — Component map and design decisions
- [Installer](Installer.md) — Installation flags, env overrides, examples
- [Swappable Components](Swappable-Components.md) — Subsystems you can swap at install time
- [Security](Security.md) — Firewall, LUKS2 encryption, Secure Boot, live session password
- [Support](Support.md) — Release model, update/upgrade/recovery policy, installer scope, hardware matrix
- [Development](Development.md) — Building, testing, and contributing
- [Changelog](Changelog.md) — History of notable changes

## About the wiki

This wiki is auto-synced from the `wiki/` directory of the main repository. Edit the Markdown files in that directory and open a pull request; the sync workflow pushes them here on merge to `main`.

## Debian overlay packaging

The ISO repository builds `sigmaos-live-credentials` for the `trixie-sigmaos`
APT overlay. The [builder](https://github.com/AaryanSinghChauhan09/SigmaOS-ISO/blob/main/scripts/build-live-credentials-deb.sh)
packages the staged payload in `iso/debian-live/packages/sigmaos-live-credentials`
with `dpkg-deb`; it generates package control and changelog metadata and
man pages. The command accepts `--output DIR` (or `SIGMAOS_DEB_OUTPUT`).

The repository's
[package verifier](https://github.com/AaryanSinghChauhan09/SigmaOS-ISO/blob/main/scripts/ci/verify_live_credentials_deb.sh)
checks package metadata, installed paths, the systemd unit and preset, and
shell syntax. The
[CI workflow](https://github.com/AaryanSinghChauhan09/SigmaOS-ISO/blob/main/.github/workflows/ci.yml)
runs that verifier, builds the package, and runs lintian. The Debian live
build has a separate
[image contents check](https://github.com/AaryanSinghChauhan09/SigmaOS-ISO/blob/main/scripts/ci/verify_debian_live_contents.sh).
Publication and fleet-wide package co-install checks belong to the
`SigmaOS-pkgs-deb` repository.
