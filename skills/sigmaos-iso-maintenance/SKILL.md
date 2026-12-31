---
name: sigmaos-iso-maintenance
description: Maintenance rules, current status, competitor gap analysis, and verification gates for SigmaOS-ISO.
---

# SigmaOS-ISO — Component Maintenance Skill

Use this skill whenever modifying `SigmaOS-ISO` code, tests, manifests, or documentation.

## 1. Component Identity

| Field | Value |
|-------|-------|
| **Name** | `SigmaOS-ISO` |
| **Kebab** | `iso` |
| **Description** | Archiso live-ISO pipeline: archiso profile, installer payload, QEMU boot verification, release publishing |
| **Version** | 0.1.0 |
| **Kind** | component |
| **Category** | Platform |
| **Language** | shell |
| **License** | GPL-3.0-or-later |
| **Tier** | Tier 0 |
| **Provides** | "sigmaos-iso" |
| **Depends on** | None declared |

## 2. Current Status

- **Working State:** Implemented — Arch x86_64 live ISO (BIOS+UEFI) plus Debian trixie XFCE live image with d-i preseed installer; release pipeline and QEMU e2e gates
- **Maturity:** Production-track; Debian installer e2e fully green on BIOS+UEFI (run 52480215515: install → fs verify → boot → first-boot sigmaos-base → smoke check, 0 failures); Secure Boot signing still pending release key
- **Test Evidence:** 42 lib + 3 bin cargo tests; boot-smoke, installer-e2e, debian-live-build, debian-installer-e2e, secureboot-e2e workflows; lintian-clean sigmaos-live-credentials deb
- **Next Milestone:** physical-hardware install/update/recovery validation matrix + installed-system `apt dist-upgrade` now exercised by e2e Phase E (injected oneshot unit + second installed-disk boot, `E2E_UPGRADE_RC=` console marker; `SIGMAOS_E2E_SKIP_UPGRADE=1` opts out)
- **CI Workflows:** build-iso.yml, boot-smoke.yml, installer-e2e.yml, debian-live-build.yml, debian-installer-e2e.yml, secureboot-e2e.yml, ci.yml, repository-hygiene.yml, sigmaos-ci.yml, sync-wiki.yml
- **Git State:** `main` @ 377d405; clean, pushed

## 3. Rules & Guidelines

### 3.1 Non-Negotiable Directives (all SigmaOS repos)

- **SigmaOS Identity Only:** No upstream distro names, trademarks, or project references in shipped code, CLI output, comments, or UI strings. Internal skills and gap matrices may name competitors for benchmarking only.
- **No Demo, No Stub:** Every scaffold, `todo!()`, `unimplemented!()`, or dummy output must be real, tested, production-ready code before the work is considered done.
- **No Unsafe Code:** Rust crates enforce `#![forbid(unsafe_code)]` at the crate root. Exceptions only for kernel/driver/FFI crates with explicit, justified, reviewed `unsafe` blocks.
- **GPL-3.0-or-later:** All SigmaOS components carry `GPL-3.0-or-later`. Never introduce an incompatible license or strip license headers.
- **Zero Hardcoded Secrets:** No API keys, tokens, passwords, or private keys in source, configuration files, or logs. Use environment variables or `SigmaOS-secret-manager`.

### 3.2 Component-Specific Rules

### Debian-Specific Rules
- **deb822 Compliance:** Preserve field ordering and continuation-line folding (space/tab) in `.sources` and control files; synthesize MD5sum/SHA1/SHA256/Size checksums cleanly.
- **dpkg Parity:** Maintain differential test parity with dpkg 1.22 / apt 2.x; never use `SKIP` checksums in PKGBUILDs — replace with real `sha256sums`.
- **Reproducible Builds:** Record SOURCE_DATE_EPOCH, snapshot.debian.org timestamps, and dpkg-query/apt-cache policy manifests; eliminate timestamp nondeterminism in ar/tar/squashfs/xorriso outputs.
- **Rootfs Bootstrap:** Support cross-architecture rootfs bootstrapping via qemu-*-static user-mode staging when host != target architecture.
- **Foreign-Arch Live Builds (2026-12-30):** `SIGMAOS_DEBIAN_ARCH=arm64|armhf|riscv64` works through `build_debian_live.sh`, gated per-arch by the `validate-arches` matrix in `debian-live-build.yml`. Inside the privileged build container, register binfmt with `scripts/ci/qemu-user-binfmt.sh <arch>` (requires `qemu-user-static`; magic lines come from `qemu-user-binfmt`'s `/usr/lib/binfmt.d/*.conf`). Boot smoke via `scripts/ci/qemu_debian_live_boot.sh` auto-detects arch (`virt` machine, virtio-scsi CD, `ttyAMA0`). Bootloader reality (verified 2026-12-30): `lb config` auto-selects a bootloader only for amd64 + arm64 — `armhf` and `riscv64` emit "no bootloaders" because stock live-build has no bootloader module for them (Debian ships no armhf/riscv64 live images either). Treat arm64 as the supported cross-arch ISO target; armhf/riscv64 remain `--validate-only` config checks until a custom bootloader path (U-Boot/RPi firmware, grub-riscv64) is added. **Boot-smoke host deps (verified 2026-12-30):** the dev host only has `qemu-system-x86_64` — `qemu-system-aarch64/arm/riscv64` are absent, but `debian:trixie-slim` + `apt install --no-install-recommends qemu-system-arm qemu-system-misc xorriso` provides all three (TCG, no KVM needed). Run `qemu_debian_live_boot.sh` inside that container with the repo + ISO mounted; non-amd64 boots get a 900s budget (TCG is slow). **arm64 smoke verified 2026-12-31:** ISO `out/debian/sigmaos-debian-arm64.hybrid.iso` (2.56GB) boots under `qemu-system-aarch64 -machine virt,accel=tcg` to `SIGMAOS_LIVE_CREDENTIAL_READY` at ~222s kernel time. Three gotchas found: (a) multi-kernel arm64 ISOs have NO `/live/vmlinuz`/`initrd.img` — only versioned `/live/vmlinuz-<ver>+deb13-arm64` names (grub.cfg references them); extract the default menuentry's pair and pass `-kernel`/`-initrd` manually. (b) `--no-install-recommends` strips `ipxe-qemu`, which owns `efi-virtio.rom` — virtio-scsi CD attach fails with "failed to find romfile"; install `qemu-system-arm ipxe-qemu`. (c) If `build_debian_live.sh` is edited while a build runs, bash resumes at a stale byte offset and can die post-`lb build` (observed `ps: command not found` at a comment line) — the ISO is still in `$WORK_ROOT`; recover with `docker cp <ctr>:/var/tmp/sigmaos-debian-live-work/live-image-<arch>.hybrid.iso` before removing the container.
- **E2E Green End-to-End (2026-12-30):** `debian-installer-e2e` run `52775096006` PASSED on both BIOS and UEFI — Phase A unattended install, Phase B overlay contract (sigmaos.list + keyring + sigmaos-release marker + extras unit), Phase C installed-system boot, Phase D first-boot `sigmaos-base` install + installed-component smoke, Phase E real `apt-get dist-upgrade` rc=0 (first upgrade-path CI gate on the Debian track).
- **E2E Preseed Override (2026-12-30):** `qemu_debian_install_e2e.sh` boots d-i with `preseed/url=` pointing at a GENERATED `preseed-ci.cfg` (shipped `preseed.cfg` + CI additions) — the media's shipped preseed is never consulted, and debconf keeps only the LAST `late_command` value. The script therefore emits its own merged `late_command` (live-medium/cdrom strip + `sigmaos.list` write when `SIGMAOS_DEB_REPO_URL` is set, passed via repo vars) AFTER the heredoc; the build-time WORK_ROOT injection covers real installs only.
- **Installed-System Source Injection (2026-12-30):** `includes.chroot/etc/apt/sources.list.d/*.list` does NOT reliably reach the d-i-installed system (e2e run 52706061301: `sigmaos.list` missing on installed disk; deb822 `.sources` entries DID propagate on the Dec-29 run — d-i copy semantics differ by format). `build_debian_live.sh` therefore ALSO extends the d-i `preseed/late_command` (merged with the live-medium/cdrom cleanup, rewritten only in the per-build WORK_ROOT copy) to write `/etc/apt/sources.list.d/sigmaos.list` in-target at end of install — deterministic regardless of copy semantics.
- **Overlay-In-Chroot (2026-12-31, hook-based):** `SIGMAOS_DEB_REPO_URL` + `SIGMAOS_ARCHIVE_KEYRING` ship the keyring + `sigmaos.list` apt source (one-line `signed-by=` format) into the installed system via `includes.chroot`, and on `amd64` only, `build_debian_live.sh` emits `config/hooks/normal/4900-sigmaos-overlay-debs.hook.chroot` which runs `apt-get install sigmaos-base sigmaos-tor` AFTER `chroot_includes_after_packages` — the signed-by entry + keyring are already in place, so the overlay is installed under signature verification. The hook MUST pass `-o Acquire::Check-Valid-Until=false` on `apt-get update` (pinned snapshot Release Valid-Until lapses while the snapshot stays fetchable — CI 52903281526) and `-o Dpkg::Options::="--force-confdef" -o Dpkg::Options::="--force-confold"` on install (includes.chroot ships /etc conffiles the debs also carry; dpkg's conffile prompt has no tty — CI 52904285741). Do NOT reintroduce a `config/archives/*.list.chroot` entry: live-build's `chroot_archives` install pass copies `*.list.chroot` into `sources.list.d` on EVERY pass (chroot, binary, source — the `.chroot` suffix only controls the remove pass), so a build-time `trusted=yes` entry collides with the shipped `signed-by` entry on apt's Trusted option during hooks/binary stages AND would ship `trusted=yes` in the final image (CI run 52893920732 failed exactly here). Non-amd64 arches skip the hook because component debs are amd64/`all` only.

- **debconf Protocol:** Implement frontend/backend wire protocol, selections store, question database; support template expansion and gettext.
- **Clean-Room Packaging:** Build .deb packages in clean chroots (sbuild/pbuilder/mmdebstrap); mandatory lintian, piuparts, autopkgtest gates.
- **Signed Archives:** Use signed-by keyrings; never use deprecated apt-key; manage trixie-sigmaos via reprepro/aptly with GPG-signed InRelease.
- **Installer Parity:** Support declarative unattended preseed, automatic UEFI+BIOS detection, LUKS2 encryption, guided/manual partitioning; destructive ops default to --dry-run.
- **Boot-Loader Package Placement (learned 2026-12-28):** never list `shim-signed`/`grub-efi-amd64-signed` (or their `-bin`/`-unsigned` deps) in `package-lists/*.list.chroot`. live-build's `binary_grub-efi` stage installs the signed chain transiently for the El Torito image *after* `binary_rootfs` seals the squashfs, so the live ISO keeps Secure Boot without polluting the rootfs. If they land in the rootfs they are copied into the d-i install target, where grub-installer's BIOS path must purge EFI bootloaders — dpkg refuses (`grub-efi-amd64-signed` is Essential/protected; `shim-signed` blocks `grub-efi-amd64-bin` removal) and the install fails. UEFI installs fetch the signed grub via apt like stock Debian.
- **Dead Live-Medium Apt Source (learned 2026-12-28):** the live rootfs `/etc/apt/sources.list` begins with `deb [trusted=yes] file:/run/live/medium ...`. d-i copies it into the installed system where the path is dead, and `apt-get update` exits 100 ("does not have a Release file") — breaking every apt operation including first-boot `sigmaos-debian-extras.service`. Strip it via installer `preseed/late_command` (`in-target sed -i '/run\/live\/medium/d;/^deb .*cdrom:/d'`) and repeat defensively in units that run apt on first boot.
- **Unattended Apt Installs (learned 2026-12-28):** any systemd unit running `apt-get install` on first boot must set `DEBIAN_FRONTEND=noninteractive` and pass `-o Dpkg::Options::=--force-confdef -o Dpkg::Options::=--force-confold`. The live image ships files under `/etc` (e.g. `xdg/autostart/*.desktop`) that overlap deb conffiles; without the force options dpkg stops on a `Y/I/N/O/D/Z` prompt with no tty and the unit fails. Also guard live-medium source edits with `[ -d /run/live/medium ]` — the unit is enabled in the live image too, where that source is valid.
- **Fstab Comment Trap (learned 2026-12-29):** when parsing `/etc/fstab` with awk for a mountpoint, ALWAYS guard with `!/^#/` — d-i/partman fstab files contain comment lines whose fields can alias a real lookup (`# /boot ...` made Phase D's `awk '$2=="/boot"'` return spec `#`, silently skipping the /boot mount and false-failing every kernel payload in the smoke check). Phase B already used the guarded form; keep every fstab parse consistent.
- **Installed-Smoke Check False Positives (learned 2026-12-28):** `scripts/ci/installed_component_smoke.sh` audits a mounted rootfs — three traps bit run 52436604392. (1) `/boot` is a separate partition under the partman LVM recipe; mount it (fstab → findfs) before auditing or every `/boot/*` `.list` entry false-fails. (2) Missing paths listed in `<pkg>.conffiles` are admin-mutable drift → WARN, not FAIL (also dirs holding only conffiles). (3) Template units (`getty@tty1.service`) have no literal unit file — resolve `name@inst.service` → `name@.service`. Also: `.desktop`/files shipped via `includes.chroot` persist into the install target, so anything referencing live-only payloads (e.g. `debian-installer-launcher`, which d-i does not carry over) must be removed on first boot — same `/run/live/medium` guard pattern.

### 3.3 Build & Test Commands

```sh
bash -n <script.sh>
./tools-sigmaos.sh check
```

## 4. Competitor Gap Analysis

Compare this component against open-source operating system equivalents. Never surface competitor names in shipped code or UI — use them only in internal skills, gap matrices, and wiki benchmarks.

| Competitor OS | Equivalent Feature | SigmaOS Status | Gap | Action |
|---------------|-------------------|----------------|-----|--------|
| Arch Linux (archiso, mkinitcpio) | Live ISO build & installer | SigmaOS-ISO exists | Verify BIOS + UEFI boot, QEMU verification | Add QEMU boot verification to CI |
| Debian (live-build, mmdebstrap) | Debian live image build | Partial | Cross-arch QEMU staging, reproducible builds | Complete ISO-build integration |
| NixOS (nixos-rebuild, flakes) | Atomic generation rollback | SigmaOS-generations partial | Complete bootloader hook | Add bootloader rollback integration |

## 5. Installer/Boot E2E Debugging Playbook (learned 2026-12-28/29)

When `debian-installer-e2e` (or any QEMU install/boot gate) fails, work this
order before burning another ~45 min CI cycle:

1. **Serial logs first.** `gh run view <id> --log` + download the
   `*-serial-*` artifacts. d-i runs under ncurses — package names/errors
   rarely appear; grep for phase markers (`Phase A/B/C/D/E`), `Err:`,
   `dpkg:`, `grub`, and the smoke-check `FAIL`/`WARN` lines.
2. **RAM forensics when logs are inconclusive.** Boot the ISO locally under
   QEMU+KVM with `-serial file:...` and a QEMU monitor socket; at the failure
   point run `pmemsave <addr> <size> <file>` and `strings`/`grep -a` the dump
   for dpkg errors — this is how the grub purge dep conflict
   (`shim-signed depends on grub-efi-amd64-bin`, `grub-efi-amd64-signed:
   protected package`) was proven.
3. **Read the live-build/live-installer source before guessing.** Package
   placement is stage-dependent: `binary_grub-efi` installs the signed boot
   chain *transiently* after `binary_rootfs` seals squashfs — listing those
   packages in `*.list.chroot` pollutes the d-i target. Check
   `/usr/share/live/build/` (or the live-build source) for what each stage
   does to the rootfs vs the El Torito image.
4. **Static-audit the mounted target.** Loop-mount the installed disk's root
   LV (+ separate `/boot` partition — partman LVM recipe), then audit
   `/var/lib/dpkg/{status,info/*.list,*.conffiles}`, `/etc/systemd/system/*.wants`,
   and `.desktop` `Exec=` targets. This is what `installed_component_smoke.sh`
   automates — its false-positive classes are documented above.
5. **Reproduce locally before pushing.** KVM is available on the dev host;
   `scripts/ci/qemu_debian_install_e2e.sh` runs standalone with sudo. A local
   run gives you the actual disk image for `debugfs`/`mount` inspection that
   CI artifacts never include.

## 6. Verification Gate (before any commit)

```sh
bash -n <script.sh>
./tools-sigmaos.sh check
```

For `[contract]` (`provides` / `depends_on`) changes, also run:
```sh
make verify   # in sigmaos-work/SigmaOS/
```

## 7. Fleet Sync Requirements

- Keep `COMPONENT.toml` truthful: `description` must not be a placeholder, `provides` and `depends_on` must be accurate.
- Keep `AGENTS.md` current — must reference this skill and build/test commands.
- Keep `tools-sigmaos.sh` functional (`info`, `test`, `build`, `check`, `status` commands).
- Keep `wiki/` free of `$comp` placeholders; sync to GitHub Wiki (`SigmaOS.wiki.git`).
- Keep `STATUS.md` dated and accurate.
- Run `make verify` in `sigmaos-work/SigmaOS/` when `[contract]` fields change.

## 8. How to Apply This Skill

AI agents must load this skill before modifying `SigmaOS-ISO`:

```
Load: ~/.agents/skills/sigmaos-universal-component-maintenance/SKILL.md
Load: ~/.agents/skills/sigmaos-engineering-principles-extended/SKILL.md
Load: .agents/skills/sigmaos-iso-maintenance/SKILL.md
Load: skills/sigmaos-iso-maintenance/SKILL.md   (alternate path)
```

For domain-specific rules (Debian packaging, kernel development, desktop GUI, network protocols, security/auth, storage/filesystem), also load the matching domain skill from `~/.agents/skills/`.

## Debian-Derived Discipline (ISO Track)

- **live-build contract**: `lb config`/`lb build`/`lb clean` — Debian's official live image builder; `auto/config` + `config/includes.chroot/` + `config/hooks/` + `config/package-lists/`; `--distribution trixie`/`--architectures amd64`/`--archive-areas main contrib non-free non-free-firmware`.
- **Debian live image variants**: `standard` (GNOME?), `gnome`, `kde`, `xfce`, `lxde`, `lxqt`, `mate`, `cinnamon`, `i3`, `none` — `debian-live-<variant>-<arch>-<date>.iso`; `live-build` `--debian-installer live|none|cdrom` controls installer inclusion.
- **debian-installer integration**: `d-i` components (`partman`, `pkgsel`, `apt-setup`, `finish-install`) live on the ISO's second partition/volume; `--debian-installer live` boots d-i from RAM; `preseed/file` injects answers.
- **ISO hybrid boot**: `isohybrid`/`xorriso` produce BIOS+UEFI bootable images; `EFI/` partition for UEFI; `isolinux` for BIOS; `syslinux` configs in `boot/syslinux/`; `grub` for UEFI.
- **Debian CD image tools**: `debian-cd`/`cdimage`/`simple-cdd`/`fai-cd`/`live-build`/`vmdebootstrap` — `live-build` is the maintained path; `cdimage`/`simple-cdd` are legacy.
- **Reproducible builds**: `SOURCE_DATE_EPOCH` pinned; `xorriso` `--modification-date`/`--volume-date`; `diffoscope` compares two builds; Debian reproducible-builds project verifies ISO byte-identity.
- **Signing**: `gpg --detach-sign SHA256SUMS` + `.sig`; `debsums`/`debian-keyring` for verification; `shasum -c SHA256SUMS` on downloaded image.
- **Debian cloud images**: `genericcloud`/`nocloud`/`openstack`/`ec2`/`azure`/`gce` variants — `cloud-init` preinstalled; `nocloud` uses `cidata` labeled volume for config drive.
- **SigmaOS Debian ISO**: `SigmaOS-ISO/scripts/build_debian_live.sh` uses live-build; `iso/debian-live/` config; overlay debs from `trixie-sigmaos` suite installed into chroot — VERIFIED 2026-12-30: `sigmaos-debian-rolling` ISO ships 9 sigmaos-* packages (sigmaos-base, changelog, doctor, live-credentials, mintbackup, mintsources, mintstick, mintupdate, welcome); manifest lists `hooks/normal/4900-sigmaos-overlay-debs.hook.chroot` + `includes.chroot/.../sigmaos.list`; apt policy shows trixie-sigmaos(-security) at priority 500.
- **Size budget**: Debian live images ~1-4GB; `apt-get clean`/`rm -rf /var/cache/apt` in chroot hooks reduces size; `squashfs` compression `-comp xz -Xbcj` for final image.
