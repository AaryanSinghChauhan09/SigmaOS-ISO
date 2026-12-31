# SigmaOS-ISO Regression Matrix

This matrix describes automated checks that exist in this repository. It does
not claim byte-for-byte compatibility with a Debian reference command: the ISO
project does not currently maintain a point-release or CLI-flag differential
test suite.

| Area | Workflow or script | Coverage |
|---|---|---|
| Arch ISO build and boot | [`build-iso.yml`](https://github.com/AaryanSinghChauhan09/SigmaOS-ISO/blob/main/.github/workflows/build-iso.yml) | Profile validation, ISO build, QEMU boot smoke, BIOS and UEFI boot, installer dry-run, and desktop render checks. |
| Arch installed system | [`installer-e2e.yml`](https://github.com/AaryanSinghChauhan09/SigmaOS-ISO/blob/main/.github/workflows/installer-e2e.yml) | QEMU install and installed-system boot in BIOS and UEFI; the installed system also exercises update and rollback paths. This runs manually or weekly. |
| Debian live image | [`debian-live-build.yml`](https://github.com/AaryanSinghChauhan09/SigmaOS-ISO/blob/main/.github/workflows/debian-live-build.yml) | Profile validation, ISO build, image content and installer-preseed checks, QEMU live boot, and an optional manual reproducibility job that compares two build hashes. |
| Debian arm64 live boot smoke | [`qemu_debian_live_boot.sh`](https://github.com/AaryanSinghChauhan09/SigmaOS-ISO/blob/main/scripts/ci/qemu_debian_live_boot.sh) | Reached `SIGMAOS_LIVE_CREDENTIAL_READY` under QEMU on 2026-12-31; this is a live-boot check only and does not establish unattended installation, overlay package installation, or physical-hardware support. |
| Debian installed system | [`debian-installer-e2e.yml`](https://github.com/AaryanSinghChauhan09/SigmaOS-ISO/blob/main/.github/workflows/debian-installer-e2e.yml) | Unattended install, installed-filesystem checks, installed-system boot, first-boot package install and smoke checks, and `apt dist-upgrade` in BIOS and UEFI. This runs manually or weekly. |
| Live-credentials package | [`ci.yml`](https://github.com/AaryanSinghChauhan09/SigmaOS-ISO/blob/main/.github/workflows/ci.yml) and [`verify_live_credentials_deb.sh`](https://github.com/AaryanSinghChauhan09/SigmaOS-ISO/blob/main/scripts/ci/verify_live_credentials_deb.sh) | Builds the `.deb`, checks its metadata and payload paths, validates the unit and preset, checks shell syntax, and runs lintian. |
| Secure Boot | [`secureboot-e2e.yml`](https://github.com/AaryanSinghChauhan09/SigmaOS-ISO/blob/main/.github/workflows/secureboot-e2e.yml) | Tests the signing pipeline and QEMU firmware enforcement with test keys; this does not test user enrollment with the release signing key. |

## Recorded end-to-end runs

- Arch installed-system QEMU run [`52516130424`](https://github.com/AaryanSinghChauhan09/SigmaOS-ISO/actions/runs/52516130424), 2026-12-29: BIOS and UEFI legs passed.
- Debian installed-system QEMU run [`52775096006`](https://github.com/AaryanSinghChauhan09/SigmaOS-ISO/actions/runs/52775096006), 2026-12-30: BIOS and UEFI legs passed through the first-boot package smoke check and `apt dist-upgrade`.

## Architecture evidence

Debian arm64 live-image boot reached the credential-ready marker under QEMU
on 2026-12-31. The check is a live-boot smoke only; unattended installer,
first-boot package installation, and physical-hardware coverage remain open
for arm64. Arch aarch64 and Debian armhf/riscv64 boot paths are also open.


Only add a run to this record after checking its completed workflow result. A
configured workflow or a successful local script run does not establish that a
GitHub Actions run passed.

## See Also

- [Home](Home.md) — component overview
- [AGENTS.md](https://github.com/AaryanSinghChauhan09/SigmaOS-ISO/blob/main/AGENTS.md) — engineering rules
- [STATUS.md](https://github.com/AaryanSinghChauhan09/SigmaOS-ISO/blob/main/STATUS.md) — current state dashboard
