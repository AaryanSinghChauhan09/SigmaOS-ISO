# SigmaOS-ISO Status and Development Rules

> Updated 2026-12-28: installer-e2e regression root-caused and fixed —
> (1) `shim-signed`/`grub-efi-amd64-signed` removed from the live package
> list (they belong only in the El Torito image; in the rootfs they make
> d-i's BIOS-path grub purge fail on protected packages), and
> (2) dead `file:/run/live/medium` apt source stripped from installed
> systems via installer `late_command` + extras-unit `ExecStartPre`
> (it made every `apt-get update` exit 100 on first boot).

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
2. **Overlay repo live — SIGNED:** `SigmaOS-pkgs-deb` published its
   first `trixie-sigmaos` repo to GitHub Pages —
   `https://aaryansinghchauhan09.github.io/SigmaOS-pkgs-deb/` serves
   `sigmaos-base`, `sigmaos-desktop-xfce`, `sigmaos-changelog`,
   `sigmaos-doctor`, `sigmaos-welcome`, `sigmaos-live-credentials`,
   `sigmaos-archive-keyring`; verified consumable by apt in a clean
   trixie container (run `51041204229`). **Signed publish landed
   2026-12-27** (pkgs-deb run `52115057146`): `InRelease` verifies
   against the archive keyring, `sigmaos-archive-keyring 0.1.0-1`
   ships in the pool, and apt `signed-by` resolution was verified
   end-to-end in clean trixie. `SIGMAOS_DEB_REPO_URL` repo variable is
   set; `SIGMAOS_ARCHIVE_KEYRING_B64` + `SIGMAOS_GPG_KEY_FILE`
   secrets are configured on this repo, and the keyring-enabled ISO
   rebuild is dispatched so `sigmaos-debian-extras.service` can
   `apt install sigmaos-base` on first boot.
3. **GPG signing custody — DONE:** `SIGMAOS_GPG_KEY_FILE` is configured
   (offline master key `5D84C58B…F8871302` imported in CI); release
   ISOs now carry detached `.sig` signatures.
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
6. **Upgrade path:** ~~document and test~~ — policy documented in
   `wiki/Support.md` (snapshot pin, update mechanisms, recovery,
   installer scope, hardware matrix). Remaining: exercise
   previous-point-release → current `apt dist-upgrade` with the
   overlay enabled on an installed system.
7. Keep Wiki pages synchronized after the hosted Wiki is initialized.
8. Expand hardware claims only with reproducible test evidence.

<!-- sigmaos-whats-next:begin -->

## What's next

- **Declared maturity:** `Beta`
- **Next milestone:** Verify keyring-enabled ISO rebuild (run 52116014319) installs sigmaos-base on first boot; then upgrade-path test and physical-hardware matrix verification — support/upgrade/hardware policy documented in wiki/Support.md
- **Test evidence:** Arch live image and installer full-install QEMU e2e green on both firmware paths (BIOS run 50845221369, UEFI runs 51259805934 and 51264858658 matrix); Debian trixie live image reaches SIGMAOS_LIVE_CREDENTIAL_READY in QEMU; reproducible builds byte-identical (run 51010218156); Debian unattended install -> filesystem verify -> installed-system boot phases green; Debian profile pinned to snapshot 20261220T000000Z
- Declared next milestone: Verify keyring-enabled ISO rebuild (run 52116014319) installs sigmaos-base on first boot; then upgrade-path test and physical-hardware matrix verification — support/upgrade/hardware policy documented in wiki/Support.md
- Harden edge cases, extend differential tests against the reference behavior, and wire the component into the ISO image / dependent suites.
- Agent entry points: `AGENTS.md` (rules), `STATUS.md` (current state + fleet connections), `COMPONENT.toml` (contract), `wiki/` (full docs).

<!-- sigmaos-whats-next:end -->
