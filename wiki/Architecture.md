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
