# Installer

SigmaOS has two install paths, one per base track:

- **Arch track** — `sigmaos-install`, documented below. Runs from the live
  Arch environment and installs the pacman-based system.
- **Debian track** — Debian Installer (d-i) with the unattended preseed at
  `iso/debian-live/config/includes.installer/preseed.cfg`. The Debian live
  ISO is also installable media; `sigmaos-install` does not run on it.
  Validation: the `debian-installer-e2e` workflow installs the image under
  QEMU with the preseed applied.

## Arch track: `sigmaos-install`

`sigmaos-install` is the SigmaOS installer script. It runs from the live environment and installs the system to a target disk.

## Flags

| Flag | Description |
|------|-------------|
| `--dry-run` | Perform all checks and validations but do not write to disk. Exits 0 on success. |
| `--confirm-disk <device>` | Target block device (e.g. `/dev/sda`). Required unless `--dry-run` is used without a disk target. |
| `--noninteractive` | Suppress all prompts. Requires all mandatory env vars to be set. Same as `SIGMAOS_NONINTERACTIVE=1`. |

## Environment variable overrides

Set these variables before invoking `sigmaos-install` to override defaults. Unrecognised values are rejected with an error before any disk operation.

| Variable | Default | Valid Values | Description |
|----------|---------|--------------|-------------|
| `SIGMAOS_SESSION` | `hyprland` | `hyprland`, `sway`, `i3`, `plasma` | Desktop session / compositor |
| `SIGMAOS_BOOTLOADER` | `grub` | `grub`, `systemd-boot` | Boot loader |
| `SIGMAOS_KERNEL` | `linux` | `linux`, `linux-lts`, `linux-zen`, `linux-hardened` | Kernel package |
| `SIGMAOS_SHELL` | `bash` | `bash`, `zsh`, `fish` | Default user shell |
| `SIGMAOS_THEME` | `tokyo-night` | `tokyo-night`, `catppuccin`, `gruvbox` | System colour theme |
| `SIGMAOS_DM` | `none` | `none`, `sddm` | Display manager |
| `SIGMAOS_ENCRYPT` | `none` | `none`, `luks` | Full-disk encryption |
| `SIGMAOS_LOCALE` | `en_US.UTF-8` | Any valid locale string | System locale |
| `SIGMAOS_KEYMAP` | `us` | Any valid keymap | Console and X keymap |
| `SIGMAOS_TIMEZONE` | `UTC` | Any valid tz database entry | System timezone |
| `SIGMAOS_NONINTERACTIVE` | _(unset)_ | `1` | Suppress all prompts |
| `SIGMAOS_LUKS_PASSPHRASE` | _(unset)_ | Any string | LUKS2 passphrase (required when `SIGMAOS_ENCRYPT=luks`) |

## Examples

### Dry run

```bash
bash sigmaos-install --dry-run --confirm-disk /dev/null
```

Expected: exits 0, prints validation summary, writes nothing to disk.

### Full install with defaults

```bash
sudo bash sigmaos-install --confirm-disk /dev/sda
```

### Full install with LUKS encryption and ZSH

```bash
sudo SIGMAOS_ENCRYPT=luks \
     SIGMAOS_LUKS_PASSPHRASE="hunter2" \
     SIGMAOS_SHELL=zsh \
     bash sigmaos-install --confirm-disk /dev/sda --noninteractive
```

### Invalid env var (exits 1)

```bash
SIGMAOS_SESSION=invalid bash sigmaos-install --dry-run
# ERROR: SIGMAOS_SESSION=invalid is not a recognised value.
# Valid values: hyprland|sway|i3|plasma
```
