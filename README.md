# SigmaOS-ISO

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

When present, releases also include a `*-secureboot.iso` variant (same
desktop, EFI binaries signed) plus `SigmaOS-SecureBoot-CA.crt` — enrol that
certificate once per machine (MOK or firmware db) before booting the signed
variant with Secure Boot enabled. The standard ISO remains unsigned.

Site download page: <https://aaryansinghchauhan09.github.io/Sigma/download.html>

## Requirements

- x86_64 CPU, 4 GiB RAM (8 GiB recommended), ~10 GiB free disk for install
- UEFI or legacy BIOS boot
- For VMs: QEMU/KVM or any mainstream hypervisor works

## Build

Requires Docker **or** a standard Linux host with `archiso`.

```bash
# Validate the profile only (any host):
scripts/build_archiso.sh --validate-only

# Build via Docker (works on Ubuntu/Debian hosts):
scripts/build_archiso.sh --docker

# Build natively on standard Linux:
sudo scripts/build_archiso.sh --native
```

Output: `out/sigmaos-desktop-<date>-x86_64.iso`. The build fails if the ISO is
missing, suspiciously small, or not a readable ISO9660 image.

The ISO is produced by `mkarchiso` (archiso), which writes a hybrid
MBR/GPT El Torito image with the EFI system partition appended as a GPT
partition — the same mechanism official Arch ISOs use.

### Debian trixie live image

The Debian target is a separate XFCE live image built from the pinned trixie
snapshot (`SIGMAOS_DEBIAN_SNAPSHOT`, default `20261220T000000Z`; set to `off`
for live mirrors). It uses the Debian kernel, APT, and live-boot/live-config
stack. Installation is handled by d-i with a preseed for unattended setup;
the SigmaOS `sigmaos-install` guided installer remains Arch-track only for
now (parity tracked in `STATUS.md`).

Each boot replaces the live user's shared image password with a random
credential, stores its one-time handoff in volatile `/run`, and opens a
terminal to reveal it once. SSH is not included in this target's package set.

```bash
# Validate the package profile without building:
scripts/build_debian_live.sh --validate-only

# On a Debian build host with live-build, debootstrap, and xorriso:
sudo scripts/build_debian_live.sh --build
```

Output: `out/debian/sigmaos-debian-amd64.hybrid.iso`, with a SHA-256 file and
a `.manifest.txt` recording the snapshot pin, `SOURCE_DATE_EPOCH`, package
list, best-effort `apt-cache policy`, and the live-build config file list.
The `debian-live-build.yml` workflow builds the image and runs a QEMU check for
per-boot credential initialization. The build, credential-content audit, and
QEMU credential boot check passed at commit `d3221ebe`. The workflow keeps
Debian artifacts separate from the Arch release channel. The ISO now
ships d-i + preseed and is exercised as installation media by
`debian-installer-e2e.yml` (unattended install → filesystem verify →
installed-system boot); see `STATUS.md` for the remaining readiness gates.

## Verification

```bash
# Direct kernel/initramfs boot test (fast, bypasses firmware):
bash scripts/ci/qemu_iso_boot.sh out/*.iso

# Real firmware boot test — SeaBIOS + OVMF, requires kernel markers on
# the serial console (boot entries include console=ttyS0):
bash scripts/ci/qemu_firmware_boot.sh out/*.iso both
```

Both run in CI on every ISO build. A release is only published after these
pass.

Manual QEMU test:

```bash
qemu-system-x86_64 -m 4G -enable-kvm -cdrom out/*.iso
# UEFI: add OVMF pflash drives and -boot d (see qemu_firmware_boot.sh)
```

## Repository layout

- `iso/archiso/` — archiso profile (packages, bootloader entries, airootfs)
- `iso/debian-live/` — Debian trixie live-build package profile
- `iso_root/` — legacy installer bits, not consumed by the build (see `iso_root/README.md`)
- `scripts/` — build, signing, reassembly, CI helpers, package inventory
- `installer/` — experimental installer prototypes, quarantined (see `installer/README.md`)
- Canonical installer: `iso/archiso/airootfs/usr/local/bin/sigmaos-install`

## Compatibility matrix

| Platform | Status |
|---|---|
| BIOS boot (SeaBIOS, syslinux) | Verified in QEMU |
| UEFI boot (OVMF/EDK2, systemd-boot) | Verified in QEMU (2026.11.24+) |
| `dd`-written USB | Supported (hybrid ISO) |
| Secure Boot | Signed `*-secureboot.iso` variant in releases; enrol `SigmaOS-SecureBoot-CA.crt` once. Standard ISO is unsigned. Enforcement on real hardware untested |
| NVIDIA GPUs | Experimental — untested |
| aarch64 / ARM | Not supported (x86_64 only) |

### Tested hardware matrix

Support claims match this register, not package presence. QEMU rows prove
the boot/install path in CI; physical-hardware rows are added as they are
tested (firmware mode, GPU, kernel, session, result).

| Platform | Firmware | GPU | Test | Result |
|---|---|---|---|---|
| QEMU (TCG) | BIOS + UEFI | virtual | ISO boot → live Hyprland render | Pass (CI) |
| QEMU (TCG) | UEFI | virtual | `sigmaos-install --dry-run` disk safety | Pass (CI) |
| QEMU (TCG) | UEFI | virtual | Full install + first boot + snapshot rollback + pacman -Syu | Pass (installer-e2e run 52516130424, 2026-12-29) |
| QEMU (TCG) | BIOS | virtual | Full GRUB (i386-pc) install + SeaBIOS boot + snapshot rollback + pacman -Syu | Pass (installer-e2e run 52516130424, 2026-12-29) |
| Physical hardware | — | — | — | Untested — experimental until verified |

Untested: Secure Boot enforcement on enrolled hardware, NVIDIA/hybrid
graphics, LUKS+TPM unlock, suspend/resume, HiDPI/multi-monitor.

## Security defaults

- **Firewall:** `nftables` ships `/etc/nftables.conf` — inbound default-deny,
  outbound allow, established/related return traffic permitted. Enabled by
  `sigmaos-install` (`systemctl enable nftables`). Extend per-service rules
  in that file rather than disabling the table. Installation stops if the
  firewall config is absent or the required firewall unit cannot be enabled.
- **Bluetooth:** `bluetoothd` is enabled by default (desktop expectation).
  Disable with `systemctl disable --now bluetooth` if unused.
- **Printing:** CUPS is not enabled by default; install/enable `cups` only
  when needed.
- **Login:** console sessions default to tty1 autologin (one-step desktop);
  `sigmaos-install` offers SDDM as an opt-in greeter (`SIGMAOS_DM=sddm`).
- **Services:** `systemd-timesyncd` (clock sync), `avahi-daemon` (`.local`
  mDNS), `logrotate.timer`, and weekly `sigmaos-paccache` (keeps last 3
  package versions) are enabled on live and installed systems. Installed
  systems also enable the persistent weekly `sigmaos-snapshot.timer`; its
  oneshot service is inactive between timer runs.
- **Hardware support:** fingerprint readers (`fprintd`), Thunderbolt
  (`bolt`), firmware updates (`fwupd`), `sof-firmware` audio, WWAN
  (`modemmanager`), and the NetworkManager OpenVPN plugin are included.
- **Telemetry:** none — no phone-home, analytics, or automatic update
  checks beyond standard pacman/AUR flows you invoke.
- **Updates:** Arch is rolling — apply updates with `sigmaos-update`
  (full `pacman -Syu` only; partial upgrades are unsupported). A daily
  timer runs a **notify-only** check (`sigmaos-arch-update --check
  --notify`); it never installs packages unattended.
- **Vulnerability reports:** see `SECURITY.md` (private GitHub advisories).

## Known issues

- Releases before `sigmaos-desktop-2026.11.24-uefi` have a broken UEFI
  boot path — use BIOS mode or upgrade to the 2026.11.24 release.
- Full OS installation is CI-verified end-to-end in QEMU (UEFI and BIOS,
  blank disk, serial-driven prompts, first boot, snapshot rollback,
  `pacman -Syu`); physical hardware installs remain experimental until
  listed in the matrix above.
- The installer has a BIOS GRUB path; both its UEFI and BIOS full-install
  paths have QEMU evidence (`installer-e2e.yml` run `52516130424`, matrixed
  `uefi`+`bios` legs). It follows the live medium's mode by default; set
  `SIGMAOS_FIRMWARE=bios|uefi` to target another firmware mode.
  systemd-boot requires UEFI.
- Snapshot/rollback is verified end-to-end in QEMU via
  `installer-e2e.yml`; physical-hardware rollback is untested.

## Recovery

- **Bad theme/config:** `sigmaos-theme reset` restores defaults (backs up
  current config first); `sigmaos-doctor` (SUPER+/) diagnoses session,
  network, audio, disk, and update problems.
- **Failed pacman transaction:** btrfs installs get automatic pre/post
  snapshots via pacman hooks — `sigmaos-snapshot list` shows them,
  `sigmaos-snapshot rollback <name>` restores (run from a live ISO or
  recovery environment for root subvolume rollbacks).
- **Manual snapshot:** `sigmaos-snapshot create "before-big-change"`.
  Retention is audited by the post-transaction hook (`sigmaos-snapshot
  clean --keep N`).
- **Boot problems:** boot the ISO in a VM first; the live session needs no
  installation. Serial console (`console=ttyS0`) shows kernel logs.
- **Failed updates:** `sigmaos-snapshot list` → rollback to the pre-update
  snapshot; package state can be inspected with `pacman -Q` /
  `journalctl -b -p err`.

## Support status

- **Verified:** BIOS + UEFI boot in QEMU, live Hyprland session, MVP tools
  present in the shipped image, installer dry-run safety in QEMU, and
  full install→first-boot→snapshot-rollback in QEMU (installer-e2e).
- **Experimental:** physical-hardware installs, Secure Boot enforcement
  on enrolled hardware (the signed variant is built and
  signature-verified in CI, but no CI job boots it with SB policy
  enforced), snapshot/rollback on physical hardware, NVIDIA hardware.

Report issues: <https://github.com/AaryanSinghChauhan09/SigmaOS-ISO/issues>

## Documentation

Detailed Wiki documentation is available in the standalone Wiki repository:

- [SigmaOS-ISO-Wiki](https://github.com/AaryanSinghChauhan09/SigmaOS-ISO-Wiki) - Full Wiki documentation

For the complete SigmaOS Wiki catalog, see:
- [SigmaOS Wiki Staging](https://github.com/AaryanSinghChauhan09/sigmaos-wiki-staging)

## What's next

- Declared next milestone: signed `trixie-sigmaos` overlay publish + signed ISO release (pending maintainer GPG key custody); upgrade-path testing once a point release exists
- Verify declared maturity against `cargo test` evidence in STATUS.md; close any gap before claiming a higher tier.
- Agent entry points: `AGENTS.md` (rules), `STATUS.md` (current state + fleet connections), `COMPONENT.toml` (contract), `wiki/` (full docs).

## See Also

Related SigmaOS **Core System** repositories:

- [SigmaOS-sigma-kernel](https://github.com/AaryanSinghChauhan09/SigmaOS-sigma-kernel) — no_std operating system core — boot info parsing (Multiboot2/Limine), physical memory management, VFS with cpio initramfs, 16550 UART, VirtIO-MMIO queues, syscall ABI, and linear framebuffer output
- [SigmaOS-sigma-sh](https://github.com/AaryanSinghChauhan09/SigmaOS-sigma-sh) — Rescue shell with builtins (ls, ps, mem, reboot, launch) for boot debugging
- [SigmaOS-sigma-sys](https://github.com/AaryanSinghChauhan09/SigmaOS-sigma-sys) — a `no_std` userspace shim
- [SigmaOS-initramfs](https://github.com/AaryanSinghChauhan09/SigmaOS-initramfs) — Initramfs builder with cpio/pack image generation plus a hook planner
- [SigmaOS-apt](https://github.com/AaryanSinghChauhan09/SigmaOS-apt) — APT command integration
- [SigmaOS-dpkg](https://github.com/AaryanSinghChauhan09/SigmaOS-dpkg) — Debian package database and package operations
- [SigmaOS-sigma-bootloader](https://github.com/AaryanSinghChauhan09/SigmaOS-sigma-bootloader) — Multiboot2 boot header and tag generation — produces the MB2 header embedded in the kernel image (magic, arch, header length, checksum, header tags for framebuffer, memory map, and module loading)
- [SigmaOS-live-installer](https://github.com/AaryanSinghChauhan09/SigmaOS-live-installer) — System installer and Debian-style declarative preseed planner
