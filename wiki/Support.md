# Support & Release Policy

What SigmaOS currently guarantees, what is still experimental, and how to
recover. This page states only what is backed by test evidence; claims
expand only when reproducible evidence exists.

## Release model

SigmaOS is a **rolling release**. There are no numbered point releases or
support windows in the traditional stable-distro sense. Each track
publishes a continuously rebuilt rolling image:

- **Arch flagship edition** — `sigmaos-rolling` release, rebuilt from
  `main` on every push.
- **Debian trixie edition** — `sigmaos-debian-rolling` release, built
  against a **dated `snapshot.debian.org` pin**
  (`SIGMAOS_DEBIAN_SNAPSHOT`, default `20261220T000000Z`) so the image
  contents are reproducible. Installed systems, however, track live
  Debian mirrors (`trixie`, `trixie-updates`, `trixie-security`), not the
  build-time snapshot.

## Updates on installed systems

| Track | Mechanism | Safety nets |
|-------|-----------|-------------|
| Debian trixie | `unattended-upgrades` (security suite), `apt` for the rest | Timeshift pre-upgrade snapshot hook (`80sigmaos-timeshift-snapshot`), `needrestart` reporting (`90sigmaos-needrestart`), trixie-security sources |
| Arch flagship | `sigmaos-update` helper + pacman hooks | Btrfs pre/post-transaction snapshots with retention (`sigmaos-snapshot`), paccache via pacman-contrib |

The Debian overlay (`trixie-sigmaos` suite on GitHub Pages) is now
**signed**: `dists/trixie-sigmaos/InRelease` verifies against the
`sigmaos-archive-keyring`, and `sigmaos-base` resolves via
`signed-by` in a clean trixie container (publish run `52115057146`).
Images built after the keyring secret was configured embed the keyring
and the `trixie-sigmaos` apt source, so `sigmaos-debian-extras.service`
can install `sigmaos-base` on first boot.

## Upgrade policy — current state

- **Fresh installs are the supported path today.** The overlay suite is
  a curated set (`sigmaos-base`, `sigmaos-desktop-xfce`,
  `sigmaos-changelog`, `sigmaos-doctor`, `sigmaos-welcome`,
  `sigmaos-live-credentials`, `sigmaos-archive-keyring`), not the full
  component fleet.
- **Installed-system upgrade testing is pending.** Point-release →
  current `apt dist-upgrade` with the overlay enabled has not yet been
  exercised end-to-end. Until that test exists, treat upgrades of an
  installed SigmaOS Debian system as experimental; a fresh install from
  the latest rolling image is the reliable path.
- Debian base packages themselves follow normal Debian trixie
  security/updates cadence via `unattended-upgrades`.

## Recovery path

- **Timeshift snapshots** are created automatically before apt
  transactions on installed Debian systems (when Timeshift is
  configured). Restore via the Timeshift live/boot entry or
  `sigmaos-rescue`.
- **Live ISO**: the Debian live image and Arch live image both boot to
  a usable desktop for repair; the Debian live image ships
  `sigmaos-forensic-mode` and credential tooling.
- **Reinstall**: the Debian installer path is unattended-preseed based
  and idempotent; reinstalling over a broken system is the documented
  fallback until upgrade-path testing lands.

## Installer experience — explicit decision

- **Debian track**: installs go through **Debian Installer (d-i) with
  `preseed.cfg`** — guided LVM partitioning, trixie mirror,
  `xfce-desktop` task, `unattended-upgrades`. It is a competent
  automated/preseeded installer, **not** the guided SigmaOS installer.
  Interactive customization beyond the preseed's scope is a known
  limitation; the Arch track's `sigmaos-install` is the guided
  experience today.
- **Arch track**: `sigmaos-install` with dry-run default, destructive
  guards, and firmware-aware GRUB/systemd-boot selection
  (`SIGMAOS_FIRMWARE`).

## Feature-parity baseline — Debian edition (current scope)

In scope and shipped in the image: XFCE desktop, NetworkManager,
PipeWire/WirePlumber audio, CUPS printing, Bluetooth + Orca
accessibility, `sigmaos-base` overlay tools, `unattended-upgrades`,
Timeshift integration, live-credentials first-boot flow.

Out of scope for the Debian edition today: the Hyprland/Wayland
flagship desktop, the guided `sigmaos-install` flow, and the full
component fleet. x86_64 only; ARM is a separate explicit decision not
yet made.

## Tested-hardware matrix

| Environment | Status | Evidence |
|-------------|--------|----------|
| QEMU BIOS boot (live + install) | Verified | installer e2e run `50845221369` |
| QEMU UEFI/OVMF boot (live + install) | Verified | run `51259805934`, matrix run `51264858658` |
| Reproducible ISO builds | Verified | run `51010218156` byte-identical SHA-256 |
| Debian live image boot to credential-ready | Verified | `qemu_debian_live_boot.sh`, re-verified 2026-12-24 |
| Signed apt overlay consumption | Verified | clean `debian:trixie` container, `apt-get update` + `sigmaos-base` resolution |
| Physical hardware (any) | **Untested** | no physical install/boot evidence yet |
| Secure Boot enforcement | **Untested** | signing helpers exist; no enrolled-key boot test |
| NVIDIA / suspend-resume / real Wi-Fi/BT adapters | **Untested** | QEMU uses virtio/virtual devices only |

Claims in this table expand only with reproducible evidence; see
[Development](Development.md) for how tests are run.
