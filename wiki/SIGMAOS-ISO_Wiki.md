# SigmaOS-SigmaOS-ISO Component Wiki

Bootable SigmaOS live images and installer pipeline for Arch and Debian trixie

## Overview

SigmaOS-SigmaOS-ISO is a SigmaOS component. It follows the fleet-wide engineering principles: single responsibility, fail-fast errors, secure defaults, AAA-tested code, and SigmaOS identity only.

## Component Contract

See COMPONENT.toml for the machine-readable contract (provides, depends_on, maturity). See AGENTS.md for agent/contributor rules.

## Development & verification

Run the build/test/lint gates before committing:

```sh
cargo build
cargo test
cargo clippy -- -D warnings
cargo fmt --check
```

## Current coverage and remaining work

- The `sigmaos-live-credentials` package is built and lintian-checked by CI.
  Its package name is `sigmaos-live-credentials`; this repository does not
  publish a `sigmaos-iso` package.
- Debian unattended installation, first-boot `sigmaos-base` installation,
  component smoke checks, and `apt dist-upgrade` passed in QEMU on BIOS and
  UEFI in [run 52775096006](https://github.com/AaryanSinghChauhan09/SigmaOS-ISO/actions/runs/52775096006).
- Debian arm64 live-image boot reached the credential-ready marker under QEMU
  on 2026-12-31. Full installer and physical-hardware coverage remain open for
  that architecture; Arch aarch64 and Debian armhf/riscv64 boot paths also
  remain open.
- Expanded Debian overlay run `53015641196` deployed 101 binary package
  outputs and the served archive signatures verified; follow-up run
  `53030437441` cross-built the full set for arm64 (`sigmaos-base` install
  verified on arm64 trixie). Signing-key custody still needs a
  separate offline audit. See [Security](Security.md) and [Support](Support.md).
- Physical-hardware install, update, and recovery validation remains a future
  milestone. See [Support](Support.md) for platform limits and
  [Regression Matrix](Regression-matrix.md) for the automated gates.

This project does not currently maintain a Debian point-release or CLI-flag
differential test suite. Do not report byte-identical compatibility without
such a test and a recorded result.

## See Also

- [Home](Home.md)
- [SigmaOS connector](https://github.com/AaryanSinghChauhan09/SigmaOS) — fleet registry and hub
