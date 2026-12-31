# Development

## Building the ISO

### Docker build (recommended)

```bash
docker run --rm --privileged \
  -v "$(pwd)":/build \
  -w /build \
  archlinux:latest \
  bash -c "pacman -Sy --noconfirm archiso && mkarchiso -v -w /tmp/work -o out iso/archiso"
```

### Native build

Requires an Arch Linux host with `archiso` installed.

```bash
sudo mkarchiso -v -w /tmp/work -o out iso/archiso
```

## Local testing with QEMU

```bash
# BIOS boot
qemu-system-x86_64 -cdrom out/sigmaos-*.iso -m 2G -boot d

# UEFI boot (requires OVMF)
qemu-system-x86_64 \
  -bios /usr/share/ovmf/OVMF.fd \
  -cdrom out/sigmaos-*.iso \
  -m 2G -boot d
```

## CI jobs

| Job | Trigger | What it checks |
|-----|---------|----------------|
| shellcheck | push, PR | ShellCheck over `iso/archiso/airootfs/usr/local/bin/sigmaos-*` |
| dry-run-installer | push, PR | `bash sigmaos-install --dry-run --confirm-disk /dev/null` exits 0 |
| invalid-env-var | push, PR | `SIGMAOS_SESSION=invalid bash sigmaos-install --dry-run` exits 1 |
| QEMU BIOS boot | push to main | ISO boots to live shell under QEMU BIOS |
| QEMU UEFI boot | push to main | ISO boots to live shell under QEMU UEFI+OVMF |
| snapshot-rollback | push to main | Snapshot rollback smoke test |

## Debian track (trixie live image)

Build: `scripts/build_debian_live.sh` inside `debian:trixie-slim`
(`SOURCE_DATE_EPOCH` pinned to HEAD commit time). CI:
`debian-live-build.yml` (build + QEMU boot + publish),
`debian-installer-e2e.yml` (unattended d-i install under QEMU).

### Installer e2e lessons (learned the hard way)

- **Preseed owner syntax**: `d-i <owner>/<question>` — `passwd
  root-login` (owner `passwd`) is silently ignored and d-i falls back
  to prompting. Same trap for `clock-setup/utc`. Verify against
  `example-preseed.txt`, not intuition.
- **`tasksel`/`unattended-upgrades`** use package-owner form
  (`tasksel tasksel/first`, `unattended-upgrades
  unattended-upgrades/enable_auto_updates`) — different from `d-i`
  questions.
- **GRUB boot device**: without `grub-installer/bootdev` d-i stops on
  "Configuring grub-pc" forever. The shipped `preseed.cfg` deliberately
  leaves it interactive; `qemu_debian_install_e2e.sh` answers it in its
  CI-only block (`/dev/vda` for the virtio disk) plus kernel-cmdline
  preseeds as belt-and-suspenders.
- **Install-complete detection**: the curses "Installation complete"
  slide is unreliable on serial; watch for `reboot: Restarting system` /
  `The system is going down` — with `-no-reboot` QEMU exits immediately
  after, so check success markers before treating a QEMU exit as
  failure.
- **`-cdrom` ISO + direct `-kernel/-initrd` boot**: cdrom-detect can't
  mount the medium; the CI preseed sets `cdrom-detect/retry=false`.
- **UEFI boot**: the `firmwares` matrix leg (`firmwares='["uefi"]'` or
  the default `["bios","uefi"]` on dispatch/schedule) boots the ISO
  under OVMF pflash, but
  GRUB config lives on the ISO medium (`/boot/grub/*.cfg`), not inside
  `efi.img` — efi.img only holds `bootx64.efi`. live-build splits the
  menu: `grub.cfg` sources `config.cfg` + `install_start.cfg`, and the
  `Start installer` menuentry (with the `linux` line carrying
  `vga=788 ... --- quiet`) is in `install_start.cfg`. To inject CI
  preseeds, patch the linux line **before** the ` --- ` separator,
  insert serial-console + `set default=N` lines after the
  `config.cfg` source in `grub.cfg` (N = count of depth-0
  `menuentry`s before the `install_start` source — resolve `source`
  lines recursively because live entries can live in a sourced file),
  and rebuild the ISO with `xorriso -boot_image any replay -map
  <file> /<iso-path>` per touched file. Do NOT use `-rm` with `-map` —
  `-rm` swallows the following `-map` args as removal paths ("Cannot
  find path '-map'"). `-map` alone overwrites the ISO path.
  Two failure modes observed in CI: (1) `config.cfg` sets **no
  `timeout`** — without an explicit `set timeout=N` GRUB can park at
  the menu forever (run `51111833713` sat 90 min with the installer
  entry highlighted); strip pre-existing `set default=`/`set timeout=`
  and inject both after the `config.cfg` source. (2) Patch **every**
  `linux`/`linuxefi` line in **every** `install_start*.cfg` — the gui
  variant has "Start installer" + "speech synthesis" entries and the
  generated file name varies; patching only the first candidate's
  first line can leave the booted entry without `console=ttyS0` /
  `preseed/url=`, producing a silent headless d-i on the invisible
  framebuffer.

### Reproducibility notes

ISO-level dates are clamped by xorriso via `SOURCE_DATE_EPOCH`, but
payload tools need their own clamps:

- `mksquashfs` gets `-mkfs-time`/`-all-time` via wrappers — one shipped
  in `includes.chroot/usr/local/bin/` (must stay mode 755) and one on
  the build host in `build_debian_live.sh`.
- `gzip` gets `-n` via a host wrapper because live-build's
  `Repack_initrd` pipes `cpio | gzip -9` (wall-clock header otherwise).
- If the repro gate still fails, the diagnostics in
  `debian-live-build.yml` emit byte offsets, cpio listings, and
  squashfs metadata diffs — start there before guessing.

## AI-agent rules

**Domain**: live ISO build scripts and the `sigmaos-install` installer.

**Principles**:
1. All paths in scripts must be absolute or explicitly relative to a documented working directory.
2. Every SIGMAOS_* environment variable must be validated against `swappable.toml` before use.
3. Commits must include a description of what was tested and the result.
4. No commit may remove an existing validation guard.
5. Script changes must pass ShellCheck before commit.

**Known gaps** (out of scope for automated agents):
- Secure Boot on hardware with enrolled custom keys
- NVIDIA proprietary driver installation paths
- Arch aarch64 and Debian armhf/riscv64 boot paths; Debian arm64 live boot
  reached the credential-ready marker under QEMU on 2026-12-31, but full
  installer and physical-hardware coverage remain open
- Physical hardware installs (agents run in QEMU only)
- Debian-native installer parity: the Debian live image installs via d-i
  preseed (`config/includes.installer/preseed.cfg`) and has no
  `sigmaos-install`-equivalent guided installer yet. QEMU coverage now includes
  BIOS and UEFI unattended installation, first-boot package smoke checks, and
  `apt dist-upgrade`; physical-hardware validation remains open. See the
  [Regression Matrix](Regression-matrix.md) for automated coverage.
