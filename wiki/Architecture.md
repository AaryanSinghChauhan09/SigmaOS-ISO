# Architecture

## Component Map

SigmaOS-ISO is the root component. It consumes eleven downstream components.

```mermaid
graph TD
  ISO[sigmaos-iso]
  ISO --> mirror[SigmaOS-mirror]
  ISO --> update[SigmaOS-update-system]
  ISO --> config[SigmaOS-config-system]
  ISO --> security[SigmaOS-security-hardening]
  ISO --> build[SigmaOS-build-system]
  ISO --> recovery[SigmaOS-recovery-system]
  ISO --> optimizer[SigmaOS-arch-system-optimizer]
  ISO --> doctor[SigmaOS-doctor]
  ISO --> welcome[SigmaOS-welcome]
  ISO --> livepass[SigmaOS-live-password]
  ISO --> firstboot[SigmaOS-first-boot]
```

## Component Descriptions

| Component | Role |
|-----------|------|
| SigmaOS-mirror | Pacman mirror selection and ranking |
| SigmaOS-update-system | System update orchestration, snapshot rollback |
| SigmaOS-config-system | Dotfile and configuration management |
| SigmaOS-security-hardening | nftables firewall rules, hardening profiles |
| SigmaOS-build-system | ISO build scripts, Docker build environment |
| SigmaOS-recovery-system | Recovery shell, chroot helpers |
| SigmaOS-arch-system-optimizer | Performance tuning, kernel parameter management |
| SigmaOS-doctor | Health check and diagnostic tool |
| SigmaOS-welcome | First-run welcome script |
| SigmaOS-live-password | Per-boot randomised live session password |
| SigmaOS-first-boot | Post-install first-boot configuration wizard |

## Design Decisions

**Rolling release over point releases.** SigmaOS ships a single rolling image. The `rolling` Git tag always points to the latest snapshot. This avoids maintaining multiple release branches and ensures users always install from an up-to-date base.

**Swappable subsystems via environment variables.** Key subsystems (session, bootloader, kernel, shell, theme, display manager, encryption) are overridable at install time via `SIGMAOS_*` environment variables. Valid values are declared in `iso/archiso/swappable.toml` and enforced by `sigmaos-install` before any disk operation.

**AI-agent boundaries.** The domain of automated agents is limited to the live ISO and installer layer. Agents do not interact with physical hardware installs, Secure Boot on enrolled hardware, NVIDIA-specific paths, or aarch64 targets. See [Development](Development.md) for the full rules.

**Single-repo governance.** Each component lives in its own repository and declares its dependencies in `COMPONENT.toml`. The ISO repository is the integration point and does not duplicate component logic.

## Debian-edition pipeline (`iso/debian-live/`)

The Debian trixie track reuses this repo's governance but a different
build chain:

- `lb config` profile (`iso/debian-live`-style layout under
  `iso/debian-live/`) pins the Debian snapshot via
  `auto/snapshot.env` (`SIGMAOS_DEBIAN_SNAPSHOT`, default
  `20261220T000000Z`) so bootstrap, chroot, binary, security, and
  installer mirrors all resolve to `snapshot.debian.org`.
- `config/includes.chroot/` overlays SigmaOS payloads: `sigmaos-doctor`
  and `sigmaos-welcome` `.deb`s (built by their component repos'
  `scripts/build-deb.sh`), live-credential and first-boot units.
- `config/includes.installer/preseed.cfg` drives the Debian installer
  unattended; `debian-installer-e2e.yml` validates install → filesystem
  verify → installed-system boot under QEMU.
- `sigmaos-debian-extras.service` activates the apt overlay on first
  boot from the published `trixie-sigmaos` archive. A 2026-12-31 status
  update reports signing artifacts served from Pages, but no linked signature
  check for the expanded package set; record that verification before treating
  signed consumption as confirmed.
- ISO assembly: xorriso hybrid (BIOS+UEFI) with `SOURCE_DATE_EPOCH` and a
  build manifest for reproducibility checks (`debian-live-build.yml`
  double-build SHA-256 compare).
