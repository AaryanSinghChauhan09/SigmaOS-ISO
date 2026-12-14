# SigmaOS-ISO Status and Development Rules

> Updated 2026-12-12 after the Debian live credential QEMU pass.

## Current status

- **Component:** SigmaOS live image and installer pipeline.
- **Canonical repo:** `SigmaOS-ISO`; routine work targets `main`.
- **Current branch:** `feat/debian-live-ephemeral-credentials`; Debian live
  build and credential boot CI passed at `d3221ebe`.
- **Image architecture:** Arch x86_64 BIOS and UEFI with QEMU coverage; Debian
  stable x86_64 hybrid image has a separate build pipeline.
- **Rust tests:** 42 library and 3 binary tests passed with `cargo test --offline`.
- **Shell checks:** all 15 repository hygiene checks pass; changed scripts pass
  `bash -n`.
- **Runtime credential boot check:** the ISO build/QEMU workflow passed; the
  credential handoff now uses a liveuser-private directory and atomic claim.
- **Debian live target:** XFCE, APT, live-boot/live-config, and NetworkManager.
  Build, root-filesystem credential-content audit, and per-boot credential
  initialization passed in QEMU at `d3221ebe`. No Debian-native installer or
  installation QEMU verification exists yet.
- **Installer input handling:** shell, encryption, locale, keyboard, and
  timezone choices are validated before destructive steps and passed to the
  installed system as data. This change still needs the required installer
  QEMU workflow before it is considered verified.
- **Installer firmware paths:** GPT now reserves a BIOS boot partition, and
  GRUB installs in BIOS or UEFI mode according to how the live medium was
  booted, with `SIGMAOS_FIRMWARE` available for an explicit target. systemd-boot
  is rejected for BIOS targets. BIOS installation and first boot have not been
  QEMU-verified; existing full-install evidence covers UEFI.
- **Installer cleanup:** the canonical installer now refuses a mounted or
  non-empty target mount directory and has an exit trap that unmounts target
  filesystems and closes an encrypted root mapper it opened. This cleanup
  change has syntax and hygiene validation only; full installer QEMU
  verification remains pending.
- **Installed service wiring:** missing firewall config or failure to enable
  NetworkManager, nftables, time synchronization, or selected SDDM now stops
  installation. Optional hardware services remain warnings.
- **Wiki:** reviewed staging pages are in `wiki/`; hosted Wiki Git endpoint
  initialization remains pending.

## Connections

- **Provides:** bootable SigmaOS live media and installer entry point.
- **Direct dependency declarations:** none in `COMPONENT.toml`.
- **Fleet registry:** central `SigmaOS/COMPONENTS.toml`.
- **Interconnect helper:** `tools-sigmaos.sh`.

## Agent rules

- Read `.agents/skills/sigmaos-iso-maintenance/SKILL.md` for work touching
  image credentials, boot wiring, signing/release behavior, or QEMU gates.
- Keep secrets out of image source and logs. The image account starts locked;
  boot provisions a random temporary password in volatile storage.
- Preserve password-required sudo and disabled SSH password authentication
  in the live image.
- Keep build failures fail-fast, preserve installer disk-safety gates, and
  record only tested platform support.
- Run shell syntax/hygiene checks and `cargo test --offline`; use image/QEMU CI
  to validate profile and boot integration before merging.
- Keep changes on one `main` branch except temporary, tested feature work.

## Next steps

1. Confirm the rerun of formatter, Clippy, and unit-test CI passes.
2. Add a Debian-native installer path with the existing disk safety
   invariants before claiming installation support.
3. Keep Wiki pages synchronized after the hosted Wiki is initialized.
4. Expand hardware claims only with reproducible test evidence.
5. Run the installer QEMU workflow for the validated chroot-input change
   before merging it.
6. Add BIOS-mode full-install and first-boot QEMU coverage for the new GRUB
   path; the existing installer workflow covers UEFI only.
