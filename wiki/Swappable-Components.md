# Swappable Components

> These overrides apply to `sigmaos-install` on the **Arch track**. The
> Debian track configures installs through the d-i preseed
> (`iso/debian-live/config/includes.installer/preseed.cfg`) — see
> [Installer](Installer.md).

SigmaOS-ISO supports run-time substitution of several subsystems via
environment variables. Set the variable before invoking `sigmaos-install`
to override the default.

| Subsystem | Env Var | Default | Valid Values | Description |
|-----------|---------|---------|--------------|-------------|
| session | `SIGMAOS_SESSION` | `hyprland` | hyprland|sway|i3|plasma | Wayland compositor / desktop session. hyprland is the SigmaOS default tiling compositor. |
| bootloader | `SIGMAOS_BOOTLOADER` | `grub` | grub|systemd-boot | Boot loader installed on the target system. grub supports both BIOS and UEFI; systemd-boot requires UEFI. |
| kernel | `SIGMAOS_KERNEL` | `linux` | linux|linux-lts|linux-zen|linux-hardened | Kernel package installed on the target system. |
| shell | `SIGMAOS_SHELL` | `bash` | bash|zsh|fish | Default interactive shell for new users. |
| theme | `SIGMAOS_THEME` | `tokyo-night` | tokyo-night|catppuccin|gruvbox | System-wide colour theme applied to the terminal, compositor, and GTK/Qt apps. |
| dm | `SIGMAOS_DM` | `none` | none|sddm | Display manager. none means auto-login to the configured session via a systemd service. |
| encrypt | `SIGMAOS_ENCRYPT` | `none` | none|luks | Full-disk encryption method. luks uses LUKS2 with the passphrase from SIGMAOS_LUKS_PASSPHRASE. |
