# SigmaOS-ISO Status and Development Rules

> Updated 2026-12-22 after the Debian installer-e2e green run,
> live-credentials .deb lintian pass, `sigmaos-debian-rolling` release
> publication, and verified byte-identical reproducible builds.

## Current status

- **Component:** SigmaOS live image and installer pipeline.
- **Canonical repo:** `SigmaOS-ISO`; routine work targets `main`.
- **Current branch:** `main`; Debian work lands via PRs (#7 release-upload
  retry, #8 `SOURCE_DATE_EPOCH` host pin, #10 preseed owner-field fix,
  #11 squashfs timestamp clamp, #12 repro diff diagnostics).
- **Image architecture:** Arch x86_64 BIOS and UEFI with QEMU coverage; Debian
  stable x86_64 hybrid image has a separate build pipeline.
- **Rust tests:** 42 library and 3 binary tests passed with `cargo test --offline`.
- **Shell checks:** all 15 repository hygiene checks pass; changed scripts pass
  `bash -n`.
- **Runtime credential boot check:** the ISO build/QEMU workflow passed; the
  credential handoff now uses a liveuser-private directory and atomic claim.
- **Debian live target:** XFCE, APT, live-boot/live-config, and NetworkManager.
  Build, root-filesystem credential-content audit, and per-boot credential
  initialization passed in QEMU at `d3221ebe`; re-verified 2026-12-24 on the
  current `out/debian/sigmaos-debian-amd64.hybrid.iso` via
  `scripts/ci/qemu_debian_live_boot.sh` (reached `SIGMAOS_LIVE_CREDENTIAL_READY`).
- **Debian base pinning:** profile builds `trixie` (never `stable`) against a
  dated `snapshot.debian.org` pin (`SIGMAOS_DEBIAN_SNAPSHOT`, default
  `20261220T000000Z`, `off` for live mirrors), emits
  `*.manifest.txt` + `*.sha256`, and ships trixie/trixie-updates/
  trixie-security apt sources plus unattended-upgrades config.
- **Debian installer:** `--debian-installer live` ships a credential-free
  `preseed.cfg` (guided LVM, trixie mirror, xfce-desktop task,
  unattended-upgrades); `sigmaos-debian-extras.service` installs
  `sigmaos-base` on first boot once the `trixie-sigmaos` overlay source
  exists. `scripts/ci/qemu_debian_install_e2e.sh` drives an unattended
  install → filesystem verify → installed-system serial boot.
- **Debian .deb tooling:** `scripts/build-live-credentials-deb.sh` builds a
  lintian-clean `sigmaos-live-credentials` deb (conffiles, GPL
  License-Reference, max-compression changelog, xz payload, stripped
  binaries); `scripts/build_debian_live.sh` can embed the overlay
  keyring + `sigmaos-debian-trixie.sources` when `SIGMAOS_DEB_REPO_URL`
  and `SIGMAOS_ARCHIVE_KEYRING` are set.
- **Release path:** `debian-live-build.yml` publishes a rolling release
  with detached GPG signature when `SIGMAOS_GPG_KEY_FILE` is configured;
  a manual `reproducibility` job builds twice and diffs SHA-256.
- **Installer input handling:** shell, encryption, locale, keyboard, and
  timezone choices are validated before destructive steps and passed to the
  installed system as data. This change still needs the required installer
  QEMU workflow before it is considered verified.
- **Installer firmware paths:** GPT now reserves a BIOS boot partition, and
  GRUB installs in BIOS or UEFI mode according to how the live medium was
  booted, with `SIGMAOS_FIRMWARE` available for an explicit target. systemd-boot
  is rejected for BIOS targets. BIOS installation and first boot have not been
  QEMU-verified; existing full-install evidence covers UEFI.
- **Installer cleanup:** the canonical installer now refuses a mounted or
  non-empty target mount directory and has an exit trap that unmounts target
  filesystems and closes an encrypted root mapper it opened. This cleanup
  change has syntax and hygiene validation only; full installer QEMU
  verification remains pending.
- **Installed service wiring:** missing firewall config or failure to enable
  NetworkManager, nftables, time synchronization, or selected SDDM now stops
  installation. Optional hardware services remain warnings.
- **Wiki:** reviewed staging pages are in `wiki/`; hosted Wiki Git endpoint
  initialization remains pending.

## Connections

- **Provides:** sigmaos-iso
- **Direct dependency declarations:** none in `COMPONENT.toml`.
- **Fleet registry:** central `SigmaOS/COMPONENTS.toml`.
- **Interconnect helper:** `tools-sigmaos.sh`.

## Agent rules

- Read `.agents/skills/sigmaos-iso-maintenance/SKILL.md` for work touching
  image credentials, boot wiring, signing/release behavior, or QEMU gates.
- Keep secrets out of image source and logs. The image account starts locked;
  boot provisions a random temporary password in volatile storage.
- Preserve password-required sudo and disabled SSH password authentication
  in the live image.
- Keep build failures fail-fast, preserve installer disk-safety gates, and
  record only tested platform support.
- Run shell syntax/hygiene checks and `cargo test --offline`; use image/QEMU CI
  to validate profile and boot integration before merging.
- Keep changes on one `main` branch except temporary, tested feature work.

## Next steps

Debian-edition readiness checklist (verify each with CI evidence before
claiming "ready to use"; process modeled on Debian's install/upgrade/
security release gates):

1. **Installer e2e green:** `debian-installer-e2e.yml` must pass Phase A
   (unattended install), Phase B (installed filesystem), and Phase C
   (installed system reaches serial login). Phase A completes unattended
   end-to-end and the full workflow is green: run 50845221369 succeeded
   (6h34m) after fixes for `-cdrom` media attach (PR #6), preseed owner
   syntax `d-i passwd/root-login` (PR #10), GRUB boot-device preseeding,
   and reboot-signal completion detection (PR #13). The UEFI path is
   green too: run `51259805934` passed all phases under OVMF
   (`firmwares='["uefi"]'` matrix leg), so both BIOS and UEFI installer
   coverage exist and run every dispatch/schedule.
2. **Overlay repo live:** `SigmaOS-pkgs-deb` published its first
   (unsigned dev) `trixie-sigmaos` repo to GitHub Pages —
   `https://aaryansinghchauhan09.github.io/SigmaOS-pkgs-deb/` serves
   `sigmaos-base`, `sigmaos-desktop-xfce`, `sigmaos-changelog`,
   `sigmaos-doctor`, `sigmaos-welcome`, `sigmaos-live-credentials`;
   verified consumable by apt in a clean trixie container (run
   `51041204229`). `SIGMAOS_DEB_REPO_URL` repo variable is set and
   `debian-live-build.yml` forwards it plus `SIGMAOS_ARCHIVE_KEYRING_B64`
   (secret, pending key custody) into the image build. Rebuild with the
   keyring secret so `sigmaos-debian-extras.service` can
   `apt install sigmaos-base` on first boot; signed publish still needs
   `SIGMAOS_DEB_SIGN_KEY` + `SIGMAOS_ARCHIVE_PUBKEY` secrets.
3. **GPG signing custody:** configure `SIGMAOS_GPG_KEY_FILE` (offline
   master + CI signing subkey) so release ISOs carry `.sig`.
4. **Reproducibility — VERIFIED:** run 51010218156 built the ISO twice
   from the pinned snapshot and produced byte-identical SHA-256
   (`da2239a327022bd9cc0925024b9b43fef13ddb4b86f447d2f6731d2f7cdf8c1d`).
   The fix chain: `SOURCE_DATE_EPOCH` pinned to HEAD commit time; squashfs
   `-mkfs-time`/`-all-time` via mksquashfs wrappers plus live-build's
   native `config/rootfs/excludes` for `/var/cache/apt/{src,}pkgcache.bin`
   (the squashfs is built inside the chroot, so host-side `-ef` never
   applied); initrd gzip headers via a `gzip -n` wrapper; initrd cpio via
   `cpio -i -m` (preserve mtimes), `touch -h -d @SDE` on every entry
   (directory mtimes reset on extraction), and `cpio --reproducible`
   (normalizes st_ino/st_dev header fields); `includes.installer` file
   mtimes clamped to SDE. Keep the manual `reproducibility` job green on
   future changes.
5. **Firmware coverage:** ~~existing full-install evidence is the BIOS
   path only~~ — **both paths verified green.** BIOS: run `50845221369`.
   UEFI: run `51259805934` under OVMF (`firmwares` matrix leg). The UEFI
   path patches the ISO's on-medium GRUB config (serial console + CI
   preseed on the Install menuentry), rebuilds with xorriso, and runs
   Phase A/B/C under OVMF; patching targets `boot/grub/install_start*.cfg`
   for the linux lines and `grub.cfg` for serial/`set default`/`set
   timeout` — efi.img holds only `bootx64.efi`; see `wiki/Development.md`
   "UEFI boot". `debian-installer-e2e.yml` matrixes the `firmwares` JSON
   input (default `["bios","uefi"]`), so the weekly schedule covers both
   firmware paths — matrix validated end-to-end by run `51264858658`
   (both `bios` and `uefi` legs green in one dispatch).
6. **Upgrade path:** document and test previous-point-release → current
   `apt dist-upgrade` once the overlay suite exists.
7. Keep Wiki pages synchronized after the hosted Wiki is initialized.
8. Expand hardware claims only with reproducible test evidence.

<!-- sigmaos-whats-next:begin -->

## What's next

- **Declared maturity:** `In Progress`
- **Next milestone:** Point-release upgrade path — previous Debian `13.x` → current `apt dist-upgrade` test once the signed `trixie-sigmaos` overlay suite exists; signed overlay publish (keyring secrets `SIGMAOS_ARCHIVE_KEYRING_B64` / `SIGMAOS_DEB_GPG_KEY` still pending on the maintainer)
- **Test evidence:** Arch live image and UEFI installer have QEMU CI coverage; BIOS GRUB install path verified. Debian-native installer path implemented and verified end-to-end: `debian-installer-e2e.yml` matrix run `51264858658` green on both `bios` and `uefi` legs (unattended preseed install → filesystem verify → installed-system serial boot). trixie live profile validate-only passes with pinned snapshot `20261220T000000Z`; prior Debian image build, credential-content check, and per-boot credential QEMU check passed at commit `d3221ebe`. Overlay debs pass lintian + smoke + `piuparts -d trixie` in SigmaOS-pkgs-deb CI.
- Declared next milestone: Point-release upgrade path test; signed overlay publish once maintainer key custody lands.
- Verify declared maturity against `cargo test` evidence in STATUS.md; close any gap before claiming a higher tier.
- Agent entry points: `AGENTS.md` (rules), `STATUS.md` (current state + fleet connections), `COMPONENT.toml` (contract), `wiki/` (full docs).

<!-- sigmaos-whats-next:end -->
