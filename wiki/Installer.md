# Installer

`sigmaos-install` lives at
`iso/archiso/airootfs/usr/local/bin/sigmaos-install` inside the live image.
It partitions a target disk (GPT), formats an EFI + Btrfs layout, installs
the desktop-parity package set, configures the selected bootloader and
session, provisions the first user, and enables the SigmaOS service set.

## Safety model

- Dry run is the **default**: with neither `--destructive` nor a matching
  `--confirm-disk`, the installer prints its plan and exits 0 without
  writing anything.
- A destructive install requires root plus `--destructive` and
  `--confirm-disk DEV` where `DEV` equals the target disk argument.
- The disk hosting the running root is refused, as is any target with
  mounted partitions.
- Environment overrides are validated against the swappable-component
  registry (`iso/archiso/swappable.toml`, shipped in the image at
  `/usr/share/sigmaos/swappable.toml`) **before** any target-disk
  resolution, partitioning, or formatting. An unrecognised value exits 1
  and lists the valid values with no disk touched.

## Flags

| Flag | Effect |
|---|---|
| `-d`, `--dry-run` | Simulate only (default) — writes nothing |
| `--destructive` | Allow destructive partitioning |
| `--confirm-disk DEV` | Must equal the target disk for a destructive run; in a dry run its value can serve as the planning token |
| `DEVICE` (positional) | Target disk, e.g. `/dev/vda` |
| `-h`, `--help` | Usage, all override variables, valid values |

Init (systemd) and the package manager (pacman) are fixed by the
distribution design and are intentionally not selectable.

## Environment overrides

Enumerated subsystems are validated against the registry — see
[Swappable Components](Swappable-Components.md) for the generated table with
defaults and valid values.

| Variable | Meaning | Default |
|---|---|---|
| `SIGMAOS_SESSION` | Desktop session / window manager | `hyprland` |
| `SIGMAOS_BOOTLOADER` | Boot loader | `grub` |
| `SIGMAOS_KERNEL` | Kernel flavour | `linux` |
| `SIGMAOS_SHELL` | Login shell / dotfile set | `bash` |
| `SIGMAOS_THEME` | Colour theme (Wayland sessions) | `tokyo-night` |
| `SIGMAOS_DM` | Display manager (`none` = tty1 autologin; Plasma always uses SDDM) | `none` |
| `SIGMAOS_ENCRYPT` | Full-disk encryption on `/` | `none` |
| `SIGMAOS_LOCALE` | Locale, e.g. `en_US.UTF-8` | `en_US.UTF-8` |
| `SIGMAOS_KEYMAP` | Console keymap, e.g. `us` | `us` |
| `SIGMAOS_TIMEZONE` | Timezone, e.g. `UTC`, `Asia/Kolkata` | `UTC` |
| `SIGMAOS_LUKS_PASSPHRASE` | LUKS2 passphrase for non-interactive encrypted installs (otherwise prompted) | unset |
| `SIGMAOS_NONINTERACTIVE` | `1` skips every menu and uses env/defaults (serial consoles and CI never block on menus) | unset |

Interactive installs on a real virtual console offer single-select menus for
session, bootloader, kernel, display manager, shell, theme, encryption, and
free-form locale/keymap/timezone prompts.

## Dry-run example

```bash
# Plan only — prints the partition, package, session and bootloader plan:
bash sigmaos-install --dry-run --confirm-disk /dev/null

# Plan a specific stack without any menus:
SIGMAOS_SESSION=sway SIGMAOS_KERNEL=linux-lts SIGMAOS_DM=sddm \
  bash sigmaos-install --dry-run
```

## Full install example

```bash
sudo SIGMAOS_SESSION=hyprland \
     SIGMAOS_BOOTLOADER=grub \
     SIGMAOS_KERNEL=linux \
     SIGMAOS_SHELL=zsh \
     SIGMAOS_THEME=catppuccin \
     SIGMAOS_DM=none \
     SIGMAOS_ENCRYPT=luks \
     SIGMAOS_LOCALE=en_US.UTF-8 \
     SIGMAOS_KEYMAP=us \
     SIGMAOS_TIMEZONE=Asia/Kolkata \
     sigmaos-install --destructive --confirm-disk /dev/nvme0n1 /dev/nvme0n1
```

With `SIGMAOS_ENCRYPT=luks`, a LUKS2 container is created on the root
partition (`SIGMAOS_LUKS_PASSPHRASE` supplies the passphrase non-
interactively; otherwise it is prompted), `/etc/crypttab` and the initramfs
`encrypt` hook are configured on the target, and boot asks for the
passphrase.
