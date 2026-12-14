# Swappable installer components

Generated from `iso/archiso/swappable.toml` by
`scripts/gen-swappable-docs.sh` — the same registry `sigmaos-install`
reads to validate `SIGMAOS_*` environment overrides. Edit the TOML,
never this page; regenerate with `scripts/gen-swappable-docs.sh`.

| Subsystem | Environment variable | Default | Valid values | Description |
|---|---|---|---|---|
| session | `SIGMAOS_SESSION` | `hyprland` | `hyprland`, `sway`, `i3`, `plasma` | Desktop session / window manager |
| bootloader | `SIGMAOS_BOOTLOADER` | `grub` | `grub`, `systemd-boot` | Boot loader |
| kernel | `SIGMAOS_KERNEL` | `linux` | `linux`, `linux-lts`, `linux-zen`, `linux-hardened` | Linux kernel flavour |
| shell | `SIGMAOS_SHELL` | `bash` | `bash`, `zsh`, `fish` | Login shell |
| theme | `SIGMAOS_THEME` | `tokyo-night` | `tokyo-night`, `catppuccin`, `gruvbox` | Desktop colour theme |
| dm | `SIGMAOS_DM` | `none` | `none`, `sddm` | Display manager (none = tty1 autologin) |
| encrypt | `SIGMAOS_ENCRYPT` | `none` | `none`, `luks` | Full-disk encryption |

Free-form overrides (not enumerated): `SIGMAOS_LOCALE`,
`SIGMAOS_KEYMAP`, `SIGMAOS_TIMEZONE`, `SIGMAOS_LUKS_PASSPHRASE`,
and `SIGMAOS_NONINTERACTIVE=1`. See [Installer](Installer.md) for the
full flag and environment reference.
