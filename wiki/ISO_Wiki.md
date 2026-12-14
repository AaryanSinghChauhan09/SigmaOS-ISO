# SigmaOS-ISO Component Wiki

## Purpose and boundaries

This repository builds the SigmaOS live image and owns its boot profile,
first-boot session, installer entry point, and ISO verification pipeline. The
Rust crate contains planning and support code; the image profile and its shell
scripts produce the bootable artifact.

## Source map

- `iso/archiso/`: packages, boot entries, live root filesystem, and profile
- `iso/debian-live/`: Debian stable XFCE package profile
- `scripts/build_archiso.sh`: profile validation and ISO build entry point
- `scripts/build_debian_live.sh`: Debian live profile validation and hybrid ISO builder
- `scripts/ci/`: boot, installer, firmware, and repository checks
- `installer/gui_wizard.rs`: checked sysfs disk and partition discovery
- `iso/archiso/airootfs/usr/local/bin/sigmaos-install`: canonical installer
- `COMPONENT.toml`: component contract and maturity evidence

The installer validates all selectable shell, encryption, locale, keyboard,
and timezone values before destructive work. Configuration values cross the
chroot boundary as environment data rather than being inserted into a root
shell program.

For LUKS installs, the installer generates the `encrypt` initramfs hook after
block discovery, writes the LUKS UUID to `crypttab`, and adds the mapper root
and unlock parameters to the selected bootloader entry. The encrypted path
still requires a full QEMU install and boot run before it is treated as
verified.

The systemd-boot path checks both the SigmaOS loader entry and the removable
media fallback binary after attempting firmware registration. If NVRAM
registration is unavailable, installation may continue only when those
fallback boot files are present.

The installer reserves a GPT BIOS boot partition and selects the GRUB target
from the mode used to boot the live medium. Set `SIGMAOS_FIRMWARE=bios|uefi`
to target a different firmware mode (the installer QEMU flow uses this to
configure UEFI while direct-booting the live kernel). BIOS mode installs
`i386-pc` GRUB to the selected disk; UEFI mode installs `x86_64-efi` GRUB to
the EFI system partition. systemd-boot is refused for a BIOS target. The BIOS
install path is implemented but still needs a full QEMU install and first-boot
verification; current full-install evidence is UEFI.

Target service enablement is fail-fast for NetworkManager, nftables,
systemd-timesyncd, and the selected SDDM greeter. Missing required units or a
missing target firewall configuration stop installation; optional hardware
and maintenance services can still be skipped with a warning.

The installer refuses to reuse a mounted or non-empty `/mnt/sigmaos-target`.
An exit handler unmounts its target filesystems from deepest to shallowest and
closes the LUKS mapper opened by that run, including after an installation
error. This cleanup path still needs a full installer QEMU run.

For installed Btrfs systems, the installer copies `sigmaos-snapshot.service`
and `sigmaos-snapshot.timer` from the live image and enables the weekly timer.
The snapshot service is a non-persistent oneshot so each timer activation can
run a new snapshot. The timer path has not yet been verified by a post-install
QEMU assertion.

## Debian stable live image

The Debian profile builds a separate amd64 XFCE live image from the stable
suite using the APT and live-boot/live-config stacks. Build with
`sudo scripts/build_debian_live.sh --build`; the ISO and checksum are written
to `out/debian/`. The dedicated `debian-live-build.yml` workflow builds and
uploads it independently of Arch releases.

The Debian image currently has no SigmaOS installer. The canonical installer
and its disk safety/QEMU coverage remain attached to the Arch live image until
a Debian-native installation path is implemented and verified.

The Debian image runs a systemd oneshot service after live-config to replace the
live account's shared password with a random value. The handoff uses a
live-user-private directory under volatile `/run`, and an XFCE autostart
terminal consumes and displays it once. The current build workflow validates
the service files in the image and boots the ISO in QEMU, requiring the
credential-ready marker. Build, content audit, and credential boot passed at
commit `d3221ebe`.

## Live-session credential lifecycle

The intended image flow starts with a locked `sigmaos` password.
`sigmaos-live-credentials.service` is configured to create a fresh random
password, write it to the shadow database, and place a mode-0600 copy in a
sigmaos-private mode-0700 directory in volatile `/run`. The welcome terminal calls
`sigmaos-live-password`, which atomically claims, displays, and removes that
copy. If the welcome window is closed first, run that command once.
Password authentication through SSH is disabled in the live image. The
installer provisions installed-user credentials independently. Local
virtual consoles, including the serial console, autolog in as `liveuser`;
privileged commands still require the per-boot password.

If provisioning fails, the account remains locked and the systemd unit fails;
the QEMU check fails unless the initializer reaches its success marker. The
Debian live target remains unverified for installation because it does not yet
include an installer.

## Verification

Run repository checks before merging:

```sh
bash -n iso/archiso/airootfs/usr/local/bin/sigmaos-install
bash scripts/ci/hygiene-checks.sh
cargo test --offline
```

The Debian build workflow validates the image contents and requires the
credential-ready marker during QEMU boot. Its latest run at `d3221ebe` passed
all three steps. The Arch installer BIOS path still needs a separate full
install and first-boot QEMU run.

## Current gaps and next work

- QEMU and CI are the supported verification environment; physical hardware
  coverage is recorded separately in `README.md`.
- Debian stable ISO build, content audit, and per-boot credential QEMU check
  passed at commit `d3221ebe`. Installer, Secure Boot, and physical-device
  support are not claimed for that target yet.
- Develop a Debian-native installer integration and QEMU boot verification
  before presenting Debian media as installation-ready.
- The component Wiki Git endpoint must be initialized through the repository
  Wiki interface before these reviewed staging pages can be published there.
- Keep published artifacts and rolling build metadata synchronized. Do not
  claim hardware or architecture support without boot evidence.
