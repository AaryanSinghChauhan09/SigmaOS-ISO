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
| `--dry-run` | Default mode. Perform checks and planning without writing to disk. |
| `--destructive` | Authorize disk partitioning and installation. Required for a real install. |
| `--confirm-disk <device>` | Name the target block device (for example, `/dev/sda`). It must match the target device exactly. |
| `--noninteractive` | Suppress supported prompts. Same as `SIGMAOS_NONINTERACTIVE=1`; mandatory values must be supplied. |

## Environment variable overrides

Set these variables before invoking `sigmaos-install` to override defaults. Unrecognised values are rejected before any disk operation.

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
sudo sigmaos-install --dry-run --confirm-disk /dev/sda
```

Expected: prints the plan and writes nothing to disk. Replace `/dev/sda` with
the intended target device.

### Full install with defaults

```bash
sudo sigmaos-install --destructive --confirm-disk /dev/sda
```

The destructive command erases and repartitions the target disk. Before
running it, check the device with `lsblk`; the installer requires both
`--destructive` and a `--confirm-disk` value that exactly matches the target.

### Full install with LUKS encryption and ZSH

```bash
sudo SIGMAOS_ENCRYPT=luks \
     SIGMAOS_LUKS_PASSPHRASE="$SIGMAOS_LUKS_PASSPHRASE" \
     SIGMAOS_SHELL=zsh \
     sigmaos-install --destructive --confirm-disk /dev/sda --noninteractive
```

### Invalid env var (exits 1)

```bash
SIGMAOS_SESSION=invalid bash sigmaos-install --dry-run
# ERROR: SIGMAOS_SESSION=invalid is not a recognised value.
# Valid values: hyprland|sway|i3|plasma
```
