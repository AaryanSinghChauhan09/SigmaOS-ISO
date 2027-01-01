# SigmaOS-ISO

Bootable SigmaOS live images and installer pipeline for Arch and Debian trixie

**Status:** Beta · rust · GPL-3.0-or-later

## Component Contract

- **Provides:** `sigmaos-iso`
- **Depends on:** none declared
- **Test evidence:** `Arch live image and installer full-install QEMU e2e green on both firmware paths (BIOS run 50845221369, UEFI runs 51259805934 and 51264858658 matrix); Debian trixie live image reaches SIGMAOS_LIVE_CREDENTIAL_READY in QEMU; reproducible builds byte-identical (run 51010218156); Debian unattended install -> filesystem verify -> installed-system boot -> first-boot sigmaos-base install -> installed-component smoke check green on BOTH BIOS and UEFI (run 52480215515 on keyring-enabled ISO build 52447141311, detached GPG signature verified); Debian profile pinned to snapshot 20261220T000000Z`
- **Next milestone:** Physical-hardware install/update/recovery validation matrix (installed-system snapshot-to-current dist-upgrade verified 2026-12-29) — support/upgrade/hardware policy documented in wiki/Support.md

## Overview

The bootable SigmaOS system: an Arch-based live ISO with a pre-configured
Hyprland desktop and a Debian trixie XFCE live image, plus the installer and
release pipeline. This repository produces downloadable `.iso` images.

The Arch image ships the standard Linux kernel and Arch packages (`pacman`).
The Debian live image uses the Debian trixie kernel and APT packages and
installs via the Debian installer (d-i) driven by a reviewed preseed
(`iso/debian-live/config/includes.installer/preseed.cfg`); the
`debian-installer-e2e` workflow validates unattended install → filesystem
verify → installed-system boot under QEMU.

## What you get

- Live Hyprland (Wayland) desktop, autologin as `liveuser`
- Waybar status bar, Rofi launcher, foot terminal, hyprlock
- 3 tested themes: catppuccin, tokyo-night, gruvbox (`sigmaos-theme`)
- `sigmaos-doctor` — one-command health check (session, network, audio, disk, updates)
- `sigmaos-welcome` — first-login cheatsheet
- `sigmaos-install` — installer (dry-run by default; destructive steps are guarded).
  It refuses a busy/non-empty target mount directory and cleans up installer
  mounts and any LUKS mapper it opened when the run exits; this cleanup change
  still needs a full-install QEMU run.
  Interactive installs offer single-select choices for session/DE+WM
  (Hyprland, Sway, i3, KDE Plasma), bootloader (GRUB, systemd-boot),
  login shell/dotfiles (bash, zsh, fish), and color theme
  (tokyo-night, catppuccin, gruvbox). Serial/automation runs use
  `SIGMAOS_SESSION`/`SIGMAOS_BOOTLOADER`/`SIGMAOS_SHELL`/`SIGMAOS_THEME`
  env overrides or defaults.
- Boots via BIOS (syslinux) **and** UEFI (systemd-boot)

## Live session credentials

- The `liveuser` account starts with a locked password. Each boot creates a
  fresh random password, shown once in the first-run welcome terminal and
  used by `sudo` for that live session. It is held only in a `liveuser`-private
  directory in volatile `/run`, and is consumed when revealed. It is not
  included in the image or installation.
- The live image disables SSH password authentication. The live account is
  not copied to an installed system; the installer creates the installed
  user's credentials separately.
- Local virtual consoles, including the serial console, autolog in as
  `liveuser`; privileged commands still require the per-boot password.
- If the welcome terminal was closed before showing it, run
  `sigmaos-live-password` to reveal the one-time password.
- `root` is locked in the live image. `sigmaos-install` prompts for new
  credentials on install.

## Download

Rolling image: the latest image is built from `main` on every push and
published as rolling build output — download it from the
[rolling ISO build workflow](https://github.com/AaryanSinghChauhan09/SigmaOS-ISO/actions/workflows/build-iso.yml)
or the project download page
(<https://aaryansinghchauhan09.github.io/Sigma/download.html>).

The GitHub *Releases* page is **not** the download entry point: SigmaOS-ISO is
a rolling release, and the historical release tags and split release assets
there are deprecated under the rolling model and slated for removal.

The ISO is published as split parts (`*.part00`, `*.part01`, …) to stay under
GitHub's 2 GiB asset limit. Reassemble and verify:

```bash
cat sigmaos-desktop-*.iso.part* > sigmaos-desktop.iso
sha256sum -c sigmaos-desktop-*.iso.sha256   # or .parts.sha256 for the parts
```

*See `../README.md` for full documentation.*

## See Also

- [Repository](https://github.com/AaryanSinghChauhan09/SigmaOS-ISO)
- [README](../README.md) · [AGENTS](../AGENTS.md) · [COMPONENT.toml](../COMPONENT.toml)
- [SigmaOS Fleet Registry](https://github.com/AaryanSinghChauhan09/SigmaOS)
- [SigmaOS Documentation](https://github.com/AaryanSinghChauhan09/SigmaOS/wiki)
