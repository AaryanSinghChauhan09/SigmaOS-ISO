# Changelog

All notable changes to SigmaOS-ISO are documented in this file.

> **Rolling release**: SigmaOS follows a rolling-release model. There are no numbered releases. Each snapshot represents the state of the ISO at a given point in time.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/).

## [2026-12-30] — Installer e2e preseed late_command carries overlay source

### Fixed
- `scripts/ci/qemu_debian_install_e2e.sh` + `debian-installer-e2e.yml`:
  the e2e boots d-i with `preseed/url=` pointing at a generated
  `preseed-ci.cfg`, so the media's shipped preseed — including the
  build-time `sigmaos.list` injection — is never consulted, and debconf
  keeps only the last `late_command` value. The generated preseed now
  emits a single merged `late_command` (live-medium/cdrom strip +
  `sigmaos.list` write when `SIGMAOS_DEB_REPO_URL` is set, passed from
  repo vars). Fixes the recurring Phase B "sigmaos.list missing"
  failure; Phase B also lists installed `sources.list.d/` on failure.

## [2026-12-30] — Installed-system overlay source via preseed late_command

### Fixed
- `build_debian_live.sh`: the overlay apt source is now ALSO injected
  into the installed system via the d-i `preseed/late_command`
  (merged with the existing live-medium/cdrom cleanup in the per-build
  WORK_ROOT copy of `preseed.cfg`). The installer e2e caught
  `sigmaos.list` missing on the installed disk: live-build's copy of
  `includes.chroot/etc/apt/sources.list.d/*.list` does not reliably
  propagate through the d-i install path (deb822 `.sources` entries
  did propagate on the Dec-29 run; one-line `.list` did not). The
  late_command writes `sigmaos.list` deterministically in-target at
  end of install, so the installed system always gets both
  `trixie-sigmaos` suites with the `signed-by=` keyring reference.
  The checked-in `preseed.cfg` is unchanged; non-overlay builds are
  unaffected.

## [2026-12-30] — Debian overlay apt-source fix for live-build chroot

### Fixed
- `build_debian_live.sh`: the overlay source is now shipped as a
  one-line `sigmaos.list` (`signed-by=` keyring) instead of a deb822
  `sigmaos-overlay.sources`. live-build fetches apt lists at
  `chroot_archives` — before `includes.chroot` is copied — so the
  build declares the overlay via `config/archives/sigmaos.list.chroot`
  (`trusted=yes`, build-time only) under the SAME filename; the
  includes copy later overwrites it with the signed-by version that
  ships in the image. Previously the deb822 file never reached the
  chroot before `apt-get update` (`Unable to locate package
  sigmaos-base`), and pairing it with a differently-named
  `trusted=yes` archives entry made apt fail with "Conflicting
  values set for option Trusted".
- `sigmaos-debian-extras.service` + `qemu_debian_install_e2e.sh`
  updated for the `sigmaos.list` filename and one-line format.

## [2026-12-20] — Debian installer e2e: GRUB bootdev preseed fix

### Fixed
- `qemu_debian_install_e2e.sh`: run `50644254088` stalled ~70 min on
  d-i's "GRUB boot device" free-text dialog (`grub-installer/bootdev`)
  even though the file preseed set it — the `seen` flag path in
  `grub-installer` does not honour URL-preseeded values for this
  question on trixie. Now also preseeded via kernel cmdline
  (`grub-installer/bootdev=/dev/vda`, `only_debian`, `with_other_os`)
  and via `grub-installer/with_other_os` in the file, plus fail-fast
  detection of boot-device chooser dialogs instead of burning the
  install timeout.

## [2026-12-20] — Debian live snapshot expiry fix

### Fixed
- `debian-live-build` CI failures: the pinned snapshot
  `20261201T000000Z` Release files expired (`Valid-Until`), and
  `lb_binary_debian-installer`'s apt run does not receive
  `--apt-options`, so `Acquire::Check-Valid-Until=false` never applied
  to the d-i chroot. Bumped the default pin to `20261220T000000Z` and
  added `hooks.chroot/8000-sigmaos-apt-snapshot.hook.chroot`, which
  writes `/etc/apt/apt.conf.d/99sigmaos-snapshot` disabling the
  Valid-Until check whenever the image sources point at
  snapshot.debian.org — covering every apt invocation including the
  installer chroot copy and future pin expiries.
- **Hook placement fix (2026-12-27):** the snapshot hook lived at
  `iso/debian-live/hooks.chroot/`, which live-build never scans — it
  only executes `config/hooks/{normal,live}/*.chroot`. The pin's
  `Valid-Until` lapsed again and the d-i installer chroot failed with
  "Release file … is expired". Moved the hook to
  `config/hooks/normal/8000-sigmaos-apt-snapshot.hook.chroot` where it
  actually runs.

## [2026-12-20] — Installer e2e cdrom-detect fix

### Fixed
- First real `debian-installer-e2e` run exposed an infinite loop: d-i
  booted fine but sat on "Retry mounting installation media?" —
  `auto=true` kept answering the default Yes while the attached live
  ISO is not recognized as installer media. The CI preseed now sets
  `cdrom-detect/retry=false` and `manual_config=false` so the install
  proceeds via the preseeded network mirror.

## [2026-12-20] — Installer e2e artifact name fix

### Fixed
- `debian-installer-e2e.yml` referenced
  `sigmaos-debian-stable-live-iso`, but the build workflow uploads
  `sigmaos-debian-trixie-live-iso`; the resolve step would have failed
  to locate the ISO. Corrected, and the workflow was dispatched against
  build run 50585987645 for a real end-to-end run.

## [2026-12-20] — Debian release publish fix

### Fixed
- `publish-debian-release` uploaded the unsplit 2.6 GB ISO alongside the
  `.part` splits, exceeding GitHub's 2 GiB asset limit (HTTP 422). The
  full ISO is now removed from the staged assets after splitting; the
  release carries only `*.part` files, `*.parts.sha256`,
  `*.iso.sha256`, `build-manifest.txt`, `build-metadata.txt`, and the
  optional detached signature.

## [2026-12-20] — Debian live verify symlink fix

### Fixed
- `verify_debian_live_contents.sh` failed on
  `etc/systemd/system/multi-user.target.wants/sigmaos-debian-extras.service`:
  the `-s` size test resolves absolute symlinks against the host root,
  so enablement links always failed. The check now accepts symlinks;
  their targets are verified as regular files in the same list and by
  the dedicated `-L`/`readlink` assertions.

## [2026-12-20] — Debian installer install e2e

### Added
- `scripts/ci/qemu_debian_install_e2e.sh` — full unattended d-i install
  test: d-i kernel/initrd extracted from the ISO, CI-only preseed served
  over user-mode networking (`auto=true priority=critical`), blank
  virtio disk, install-complete detection, installed-system reboot,
  LVM-aware read-only filesystem verification (os-release, sigmaos
  user, kernel, dpkg DB, trixie sources), `console=ttyS0` grub.cfg patch,
  and a serial login-prompt proof on the installed system.
- `.github/workflows/debian-installer-e2e.yml` — manual-dispatch + weekly
  job resolving the latest `sigmaos-debian-trixie-live-iso` artifact and
  running the e2e under QEMU/TCG.

## [2026-12-19] — Debian overlay sources in live image

### Added
- `scripts/build_debian_live.sh` now accepts `SIGMAOS_DEB_REPO_URL` +
  `SIGMAOS_ARCHIVE_KEYRING`: when set, the build ships
  `sigmaos-archive-keyring.gpg` under `/usr/share/keyrings/` and a
  `sigmaos-overlay.sources` deb822 entry for the `trixie-sigmaos`
  suite, so installed systems can `apt install sigmaos-*` from the
  SigmaOS Debian overlay. The URLs are recorded in `/etc/sigmaos-release`.

## [2026-12-19] — live-credentials .deb packaging

### Added
- `iso/debian-live/packages/sigmaos-live-credentials/` — canonical Debian
  payload for the live-session credential service at proper FHS paths
  (`/usr/sbin` init script, `/usr/bin` reveal tool,
  `/usr/lib/systemd/system` unit, `system-preset` enablement, XFCE
  autostart, copyright).
- `scripts/build-live-credentials-deb.sh` — packs the payload as
  `sigmaos-live-credentials_<ver>_all.deb` via `dpkg-deb`
  (`Architecture: all`, `Depends: passwd`).
- `scripts/ci/verify_live_credentials_deb.sh` — builds the `.deb` and
  asserts control fields, payload paths (no `/usr/local` leakage),
  unit `ExecStart`, preset enablement, and shell syntax.

The `.deb` feeds the `SigmaOS-pkgs-deb` `trixie-sigmaos` overlay; the
`includes.chroot` copies remain until the live build consumes the repo.

## [2026-12-19] — Debian live snapshot pinning

### Added
- `SIGMAOS_DEBIAN_SNAPSHOT` pin for the Debian live build (default
  `20261220T000000Z`; `off` uses live mirrors). `auto/config` and
  `scripts/build_debian_live.sh` point bootstrap/chroot/binary/security/
  installer mirrors at `snapshot.debian.org` when pinned and set
  `Acquire::Check-Valid-Until=false` for immutable archives.
- Build manifest now records the snapshot pin, `SOURCE_DATE_EPOCH`,
  `filesystem.packages`, best-effort `apt-cache policy`, and the
  live-build config file list; `/etc/sigmaos-release` records the pin.

### Fixed
- `iso/debian-live/auto/config` re-enters `lb config` with `noauto` so
  live-build's automatic `auto/config` execution cannot recurse.

## [2026-12-14] — Debian live image expansion; swappable registry; wiki sync

### Added
- Swappable component registry (`iso/archiso/swappable.toml`) with seven
  enumerated subsystems (session, bootloader, kernel, shell, theme, display
  manager, encryption); single source of truth for installer validation and
  generated documentation.
- Wiki auto-sync via GitHub Actions (`sync-wiki.yml`): canonical `wiki/`
  pages are pushed to the standalone SigmaOS-ISO-Wiki repository on every
  push to `main`.
- ShellCheck CI job (`ci.yml`) over all shipped `sigmaos-*` tools.
- Installer dry-run CI job: `--dry-run --confirm-disk /dev/null` must exit 0
  for every valid session value.
- Invalid env-var rejection CI job: unrecognised `SIGMAOS_*` values must
  exit 1 and print the valid list.
- `tools-sigmaos.sh` with `deps`, `peers`, `link`, `check`, and `sync`
  subcommands for fleet interconnect.
- Debian stable live image package list expanded to match a Debian live
  standard profile: non-free firmware (`firmware-linux-nonfree`,
  `firmware-iwlwifi`, `firmware-atheros`, `firmware-realtek`,
  `firmware-amd-graphics`, `firmware-misc-nonfree`), laptop power management
  (`tlp`, `acpi`, `acpid`), full XFCE extras (`xfce4-terminal`,
  `xfce4-screenshooter`, `xfce4-whiskermenu-plugin`, `xfce4-power-manager`,
  `thunar`, `mousepad`, `ristretto`, `engrampa`), media stack (`vlc`,
  `gstreamer1.0-plugins-good`), accessibility (`at-spi2-core`), security
  hardening (`apparmor`, `apparmor-profiles`, `ufw`), fonts
  (`fonts-liberation`, `fonts-noto`, `fonts-noto-color-emoji`), and
  networking (`network-manager-gnome`, `wpasupplicant`).

### Changed
- `sigmaos-doctor`: replaced `archlinux.org` ping target with `1.1.1.1`;
  fixed summary footer docs URL to point at the SigmaOS ISO wiki.
- `sigmaos-install`: added `validate_env_overrides()` — rejects unrecognised
  `SIGMAOS_*` values before any target-disk resolution, partitioning, or
  formatting; exits 1 with the valid-value list while all disks are untouched.

## [2026-12-06] — Snapshot rollback CI

### Added
- Snapshot rollback CI workflow

## [2026-11-24] — UEFI boot fix

### Fixed
- UEFI boot regression introduced in previous snapshot

## [2026-11-01] — Debian stable live image

### Added
- Initial Debian stable-based live image
