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

## Debian stable live image

The Debian profile builds a separate amd64 XFCE live image from the stable
suite using the APT and live-boot/live-config stacks. Build with
`sudo scripts/build_debian_live.sh --build`; the ISO and checksum are written
to `out/debian/`. The dedicated `debian-live-build.yml` workflow builds and
uploads it independently of Arch releases.

The Debian image currently has no SigmaOS installer. The canonical installer
and its disk safety/QEMU coverage remain attached to the Arch live image until
a Debian-native installation path is implemented and verified.

The Debian image includes a systemd oneshot service intended to replace the
live account's shared password with a random value after live-config runs. The
password handoff uses a live-user-private directory under volatile `/run`, and
an XFCE autostart terminal consumes and displays it once. The current QEMU
check reaches Debian's login targets but does not observe the credential-ready
marker; this startup integration is unresolved and the security flow is not
verified for Debian yet.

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

If provisioning fails, the account remains locked. The current QEMU smoke test
fails because it requires the service success marker. The available serial
log confirms login targets are reached but does not identify why the service
did not emit its marker; inspect
`journalctl -u sigmaos-live-credentials.service` after resolving access to the
failed-run artifact.

## Verification

Run repository checks before merging:

```sh
bash -n iso/archiso/airootfs/usr/local/bin/sigmaos-init-live-credentials
bash scripts/ci/hygiene-checks.sh
cargo test --offline
```

The image build succeeds. The latest QEMU credential boot check failed to see
the service marker within 240 seconds, so do not claim Debian credential
initialization as verified until that check passes.

## Current gaps and next work

- QEMU and CI are the supported verification environment; physical hardware
  coverage is recorded separately in `README.md`.
- Debian stable ISO build passes, but credential initialization currently
  fails its QEMU smoke check. Installer, Secure Boot, and physical-device
  support are not claimed for that target yet.
- Develop a Debian-native installer integration and QEMU boot verification
  before presenting Debian media as installation-ready.
- The component Wiki Git endpoint must be initialized through the repository
  Wiki interface before these reviewed staging pages can be published there.
- Keep published artifacts and rolling build metadata synchronized. Do not
  claim hardware or architecture support without boot evidence.
