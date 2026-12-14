# Changelog

All notable changes to SigmaOS-ISO are documented in this file.

> **Rolling release**: SigmaOS follows a rolling-release model. There are no numbered releases. Each snapshot represents the state of the ISO at a given point in time.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/).

## [Unreleased]

### Added
- Swappable component registry (`iso/archiso/swappable.toml`)
- Wiki auto-sync via GitHub Actions
- ShellCheck CI job for installer scripts
- Dry-run installer CI job
- Invalid env-var rejection CI job
- `tools-sigmaos.sh` with `deps` subcommand

### Changed
- `sigmaos-doctor`: replaced `archlinux.org` ping with `1.1.1.1`; fixed summary footer docs URL
- `sigmaos-install`: added `validate_env_overrides()` to reject unrecognised SIGMAOS_* values before any disk operation

## [2026-12-06] — Snapshot rollback CI

### Added
- Snapshot rollback CI workflow

## [2026-11-24] — UEFI boot fix

### Fixed
- UEFI boot regression introduced in previous snapshot

## [2026-11-01] — Debian stable live image

### Added
- Initial Debian stable-based live image
