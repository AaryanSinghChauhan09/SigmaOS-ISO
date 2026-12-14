# SigmaOS-ISO

SigmaOS-ISO is the bootable SigmaOS system repository: the Arch-based
Hyprland live image, a Debian stable XFCE live image, the canonical
installer (`sigmaos-install`), and the verification pipeline that proves the
images boot and install. This wiki is the component's documentation; the
standalone [SigmaOS-ISO-Wiki](https://github.com/AaryanSinghChauhan09/SigmaOS-ISO-Wiki)
repository is **auto-synced** from the canonical `wiki/` directory in
SigmaOS-ISO by the `sync-wiki.yml` GitHub Actions workflow on every push to
`main` — never edit the wiki repository directly.

## What ships

- Arch live image: Hyprland (Wayland) desktop with Waybar, Rofi, foot and
  hyprlock; boots via BIOS (syslinux) and UEFI (systemd-boot).
- Debian stable live image: XFCE desktop on the Debian kernel/APT stack,
  built by `scripts/build_debian_live.sh` from `iso/debian-live/`.
- Live tools inside the image: `sigmaos-install`, `sigmaos-doctor`,
  `sigmaos-welcome`, `sigmaos-live-password`, `sigmaos-update`,
  `sigmaos-snapshot`, `sigmaos-theme`, and the rest of the `sigmaos-*` set.
- Swappable installer stack: session (Hyprland/Sway/i3/KDE Plasma),
  bootloader (GRUB/systemd-boot), kernel flavour, shell, theme, display
  manager, and LUKS2 full-disk encryption — see
  [Swappable Components](Swappable-Components.md).
- Per-boot random live-session password held only in volatile `/run`; see
  [Security](Security.md).

## Download

SigmaOS-ISO is a rolling release: images are built from `main` on every push
and published as rolling build output. Download the current image from the
[rolling ISO build workflow](https://github.com/AaryanSinghChauhan09/SigmaOS-ISO/actions/workflows/build-iso.yml)
or the project download page
(<https://aaryansinghchauhan09.github.io/Sigma/download.html>). The GitHub
*Releases* page is not the download entry point; its historical tags are
deprecated under the rolling model and slated for removal.

Downloaded images are verified with SHA-256 checksums published alongside
the artifacts.

## Navigation

- [Architecture](Architecture.md) — component graph, what the ISO consumes.
- [Development](Development.md) — building the images, QEMU verification,
  AI-agent rules, known gaps.
- [Installer](Installer.md) — `sigmaos-install` flags, environment
  overrides, dry-run and full-install examples.
- [Swappable Components](Swappable-Components.md) — the swappable subsystem
  registry (generated from `iso/archiso/swappable.toml`).
- [Security](Security.md) — firewall, encryption, Secure Boot, live-session
  credentials.
- [Changelog](Changelog.md) — dated record of what landed on `main`.

## Reporting problems

Open an issue at
<https://github.com/AaryanSinghChauhan09/SigmaOS-ISO/issues>. For the live
image's own diagnostics, run `sigmaos-doctor` in the live session.
