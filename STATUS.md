# SigmaOS-ISO Status and Development Rules

> Updated 2026-12-29: **Arch installer-e2e BIOS leg added and green —
> run 52516130424 matrixed `uefi`+`bios` in one dispatch** (Phase A
> `SIGMAOS_FIRMWARE=$leg` install, Phase B ESP grub.cfg serial patch +
> installed-system boot under OVMF/SeaBIOS, login, snapshot/rollback,
> pacman -Syu) on ISO build 52447141352. BIOS leg uses i386-pc GRUB on
> the EF02 partition + ESP grub.cfg; workflow gained a `firmwares`
> JSON dispatch input driving a strategy matrix.
>
> Updated 2026-12-29: **debian-installer-e2e fully green — run
> 52480215515 passed both BIOS and UEFI legs end-to-end** (Phase A
> unattended install, Phase B installed filesystem, Phase C installed
> boot to login, Phase D first-boot `sigmaos-base` install +
> installed-component smoke check) on the keyring-enabled ISO built by
> run 52447141311 (commit `bcb688b`, snapshot 20261220T000000Z, detached
> GPG signature verified). Earlier same-day run 52474048235 proved the
> grub fix (install/boot green on both legs) and exposed a Phase D
> harness bug — fstab comment lines matched the `/boot` awk lookup —
> fixed in `8293e70`.
>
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
  is rejected for BIOS targets. Both firmware paths are now QEMU-verified
  end-to-end: `installer-e2e.yml` run `52516130424` matrixed `uefi`+`bios`
  legs green (install → ESP grub.cfg serial patch → installed-system boot →
  login → snapshot/rollback → pacman -Syu) on ISO build `52447141352`.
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

1. **Installer e2e green — DONE 2026-12-29:** `debian-installer-e2e.yml`
   run `52480215515` passed **both firmware legs end-to-end** — Phase A
   (unattended install), Phase B (installed filesystem), Phase C
   (installed system reaches serial login), and Phase D (first-boot
   `sigmaos-debian-extras.service` installs `sigmaos-base` from the
   signed `trixie-sigmaos` overlay + installed-component smoke check:
   0 failures on both legs — BIOS 1482 packages / 144151 payload files,
   UEFI 1490 packages / 144239 payload files (UEFI additionally pulls
   `grub-efi-amd64-signed`+`shim-signed` via apt). BIOS leg
   08:17→09:03Z, UEFI leg
   08:17→09:05Z. Historical context: run `50845221369` (6h34m) fixed
   `-cdrom` media attach (PR #6), preseed owner syntax (PR #10), GRUB
   boot-device preseeding, reboot-signal detection (PR #13); UEFI
   coverage proven by `51259805934`/`51264858658`; the 2026-12-28
   grub-protected-package regression was fixed by `6ee5db1` (signed
   grub chain kept out of the live rootfs) and the Phase D `/boot`
   fstab-comment awk bug by `8293e70`.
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
   end-to-end in clean trixie. Expanded publish run `53015641196`
   (2026-12-31) deployed 101 binary package outputs and verified the served
   `InRelease` and `Release.gpg`. Follow-up publish run `53030437441`
   (2026-12-31) cross-built every component for arm64 — the archive now
   serves the full 101-package set on amd64 and arm64, and `sigmaos-base`
   installed cleanly on an arm64 trixie container. A
   The pinned-snapshot co-install of all 101 published packages passed
   2026-12-31 on Debian snapshot `20261220T000000Z`.
   `SIGMAOS_DEB_REPO_URL` repo variable is set;
   `SIGMAOS_ARCHIVE_KEYRING_B64` + `SIGMAOS_GPG_KEY_FILE`
   secrets are configured on this repo. **Verified end-to-end
   2026-12-29:** keyring-enabled ISO (build run `52447141311`, published
   to `sigmaos-debian-rolling` with `.sig`) installs `sigmaos-base` on
   first boot via `sigmaos-debian-extras.service` — Phase D of e2e run
   `52480215515` green on both firmware legs.
3. **Release signatures verified; signing-key custody is unverified.**
   Release ISOs carry detached `.sig` signatures, but this status previously
   described the offline master key `5D84C58B…F8871302` as imported in CI.
   The package runbook also previously used `gpg --export-secret-keys` for
   CI. Audit the configured secret payloads offline before claiming the
   primary key is absent from CI; rotate to subkeys-only exports if needed.
   Signature verification does not prove key separation.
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
   installer scope, hardware matrix); `SigmaOS-pkgs-deb` repo-install
   upgrade `0.1.0-1→0.1.0-2` verified via `repo-install.sh`. **Installed-
   system upgrade verified 2026-12-29:** debootstrap of the pinned
   snapshot `20261220T000000Z` repointed to current trixie +
   `trixie-sigmaos`/`trixie-sigmaos-security` overlay — `apt-get update`
   verified `InRelease` for both overlay suites, `apt-get dist-upgrade`
   applied pending security updates (openssl 3.5.9→3.5.10, passwd,
   login.defs, libssl3t64), and post-upgrade `apt-get install
   sigmaos-base sigmaos-doctor` succeeded from the signed overlay.
   Remaining: exercise the next Debian point-release → current
   `apt dist-upgrade` once a newer point release exists (trixie is
   current today, so no older→newer point-release pair is available).
7. Keep Wiki pages synchronized after the hosted Wiki is initialized.
8. Expand hardware claims only with reproducible test evidence.

<!-- sigmaos-whats-next:begin -->

## What's next

- **Declared maturity:** `Beta`
- **Next milestone:** physical-hardware install/update/recovery validation matrix (installer e2e green 2026-12-29 run 52480215515; installed-system snapshot→current dist-upgrade verified; support/upgrade/hardware policy in wiki/Support.md)
- **Test evidence:** Arch live image and installer full-install QEMU e2e green on both firmware paths in a single matrixed run (`installer-e2e.yml` run `52516130424`: `uefi` leg under OVMF, `bios` leg under SeaBIOS with i386-pc GRUB; earlier BIOS run `50845221369`, UEFI runs `51259805934`/`51264858658`); Debian trixie live image reaches SIGMAOS_LIVE_CREDENTIAL_READY in QEMU; reproducible builds byte-identical (run 51010218156); **Debian unattended install → filesystem verify → installed boot → first-boot sigmaos-base install → smoke check green on BOTH BIOS and UEFI (run 52480215515, ISO build 52447141311)**; Debian profile pinned to snapshot 20261220T000000Z; release ISO detached GPG signature verified
- Declared next milestone: physical-hardware install/update/recovery validation matrix (installer e2e green 2026-12-29 run 52480215515; installed-system snapshot→current dist-upgrade verified; support/upgrade/hardware policy in wiki/Support.md)
- Harden edge cases, extend differential tests against the reference behavior, and wire the component into the ISO image / dependent suites.
- Agent entry points: `AGENTS.md` (rules), `STATUS.md` (current state + fleet connections), `COMPONENT.toml` (contract), `wiki/` (full docs).

<!-- sigmaos-whats-next:end -->
