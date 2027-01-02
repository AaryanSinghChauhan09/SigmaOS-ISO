# SigmaOS-ISO — Gaps to Become a Complete Debian Linux Distribution Component

> **Component:** `SigmaOS-ISO` · **Language:** `rust` · **Declared Status:** `Beta`
> **Description:** Bootable SigmaOS live images and installer pipeline for Arch and Debian trixie

## Current Debian-Track Readiness Snapshot

- **`.deb` Builder (`scripts/build-deb.sh` / `debian/control`):** Missing
- **Registered in `SigmaOS-pkgs-deb` (`trixie-sigmaos`):** Yes
- **`debian/` Packaging Metadata:** Missing
- **Tests (`tests/` or inline):** Missing
- **CI Workflows (`.github/workflows/`):** Present
- **Wiki Staging (`wiki/Home.md`):** Present
- **Rust Memory Safety:** Enforced (`#![forbid(unsafe_code)]`)
- **Contract Provides:** `sigmaos-iso`
- **Next Declared Milestone:** Physical-hardware install/update/recovery validation matrix (installed-system snapshot-to-current dist-upgrade verified 2026-12-29) — support/upgrade/hardware policy documented in wiki/Support.md

## Gaps to Fill for Full Debian Distribution Parity

- [ ] **Debian `.deb` builder missing:** Add `scripts/build-deb.sh` (or `debian/control` + `debian/rules`) with `Architecture`, `Depends`, `Description`, `conffiles`, `changelog.Debian.gz`, DEP-5 `copyright`, and compressed manpage(s).
- [ ] **Missing `debian/` metadata:** Add `debian/changelog` and DEP-5 `debian/copyright` for reproducible `.deb` packaging.
- [ ] **Add AAA unit & integration tests:** Add `tests/*.rs` CLI/library tests covering normal paths, boundary values, and deterministic failure paths.
- [ ] **Clean-room `piuparts` & `autopkgtest` (DEP-8):** Verify install -> upgrade -> purge lifecycle in a clean `debian:trixie` chroot (`piuparts`) and add `debian/tests/control` smoke tests.
- [ ] **Reproducible build & multiarch parity:** Verify deterministic output with pinned `SOURCE_DATE_EPOCH` and cross-build parity for both `amd64` and `arm64`.
- [ ] **`arm64` installer & first-boot E2E:** Add `arm64` QEMU unattended `d-i` install -> serial boot -> `sigmaos-base` smoke gate matching `amd64` BIOS+UEFI.
- [ ] **UEFI Secure Boot (`shim-signed`):** Complete signed `shim` + MOK/kernel signing chain for installed `trixie` targets.
- [ ] **Recovery / refresh partition:** Add a `/home`-preserving refresh/recovery install option in the installer.
- [ ] **Physical hardware certification:** Validate suspend/resume, hybrid GPU, HiDPI fractional scaling, Wi-Fi/Bluetooth, and PipeWire on real laptops/desktops.

## References

- [SigmaOS Debian Edition & Packaging Guide](https://github.com/AaryanSinghChauhan09/SigmaOS/wiki/Debian-Edition-And-Packaging-Guide)
- [SigmaOS Debian & Derivatives Gap Analysis](https://github.com/AaryanSinghChauhan09/SigmaOS/wiki/Debian-And-Derivatives-Gap-Analysis)
- [SigmaOS-pkgs-deb Overlay](https://github.com/AaryanSinghChauhan09/SigmaOS-pkgs-deb)
- [SigmaOS-ISO Live & Installer](https://github.com/AaryanSinghChauhan09/SigmaOS-ISO)
