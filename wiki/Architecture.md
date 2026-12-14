# Architecture

SigmaOS-ISO is the integration root of the SigmaOS desktop fleet: it
consumes the specced Rust components and the extracted tool repositories,
and produces the bootable live images plus the installer that deploys the
installed system.

```mermaid
graph TD
    ISO["SigmaOS-ISO<br/>Arch + Debian live images"]
    INSTALL["sigmaos-install<br/>airootfs/usr/local/bin"]
    DOCTOR["SigmaOS-doctor<br/>extracted tool repo"]
    WELCOME["SigmaOS-welcome<br/>extracted tool repo"]
    LIVEPASS["SigmaOS-live-password<br/>extracted tool repo"]
    FIRSTBOOT["SigmaOS-first-boot"]
    MIRROR["SigmaOS-mirror"]
    UPDATE["SigmaOS-update-system"]
    CFG["SigmaOS-config-system"]
    SEC["SigmaOS-security-hardening"]
    BUILD["SigmaOS-build-system"]
    RECOVERY["SigmaOS-recovery-system"]
    OPT["SigmaOS-arch-system-optimizer"]

    ISO --> INSTALL
    ISO --> DOCTOR
    ISO --> WELCOME
    ISO --> LIVEPASS
    ISO --> FIRSTBOOT
    INSTALL -->|mirror probe before pacstrap| MIRROR
    INSTALL -->|post-install update timer| UPDATE
    INSTALL -->|initial declarative config| CFG
    INSTALL -->|initial hardening posture| SEC
    INSTALL -->|initial btrfs snapshot| RECOVERY
    INSTALL -->|sysctl tuning after install| OPT
    BUILD -->|builds packages consumed by the image| ISO
    DOCTOR -->|reads update status| UPDATE
    DOCTOR -->|reads security posture| SEC
    WELCOME -->|first-boot welcome| FIRSTBOOT
```

## Repository contents

| Path | Role |
|---|---|
| `iso/archiso/` | Arch live image profile: package set, boot entries, airootfs overlay, `swappable.toml` registry |
| `iso/archiso/airootfs/usr/local/bin/sigmaos-install` | Canonical installer (dry-run by default, destructive path gated) |
| `iso/archiso/airootfs/usr/local/bin/sigmaos-doctor` | Live-image diagnostics copy of the `SigmaOS-doctor` component |
| `iso/archiso/airootfs/usr/local/bin/sigmaos-welcome` | First-login cheatsheet copy of the `SigmaOS-welcome` component |
| `iso/archiso/airootfs/usr/local/bin/sigmaos-live-password` | Per-boot password reveal copy of the `SigmaOS-live-password` component |
| `iso/archiso/airootfs/usr/share/sigmaos/swappable.toml` | Live-image copy of the swappable-component registry |
| `iso/debian-live/` | Debian stable XFCE live-build package profile |
| `scripts/` | Build, signing, reassembly, wiki generation, and CI helpers |
| `installer/`, `iso_root/` | Quarantined experimental/legacy trees, not consumed by the build |

## Cross-component wiring

The graph above is mirrored in machine-readable manifests:

- `COMPONENT.toml` in SigmaOS-ISO declares `consumes` for the seven specced
  Rust components (`SigmaOS-mirror`, `SigmaOS-update-system`,
  `SigmaOS-config-system`, `SigmaOS-security-hardening`,
  `SigmaOS-build-system`, `SigmaOS-recovery-system`,
  `SigmaOS-arch-system-optimizer`) plus `SigmaOS-doctor`,
  `SigmaOS-welcome`, `SigmaOS-live-password`, and `SigmaOS-first-boot`.
  `consumed_by` is empty: the ISO is the leaf of the dependency graph.
- Back-wiring: each of the seven specced Rust repositories lists
  `"SigmaOS-ISO"` in its own `COMPONENT.toml` `consumed_by` array, so the
  edge is visible from both ends and fleet tooling (`tools-sigmaos.sh`)
  can resolve the graph in either direction.
- `tools-sigmaos.sh` in SigmaOS-ISO lists the seven Rust repositories as
  deps; its `check` command verifies each resolves to a sibling checkout.

## Verification architecture

- ISO build workflows produce the Arch and Debian images.
- QEMU jobs verify BIOS and UEFI boot, firmware-level boot, and desktop
  rendering from the built ISO.
- Installer jobs verify the dry-run safety property, environment-override
  validation, and (on a weekly/`workflow_dispatch` cadence) a full
  destructive install, first boot, and snapshot rollback inside QEMU.
- Hygiene jobs guard the live credential mechanism, firewall defaults,
  package manifest, and registry/docs consistency.
