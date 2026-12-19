# Security Policy

## Reporting a vulnerability

Do **not** open a public issue for security reports. Use GitHub
Security Advisories on this repository (private disclosure). Reports are
acknowledged within 72 hours and triaged within 7 days.

## Supported versions

Only the `sigmaos-rolling` (Arch) and `sigmaos-debian-rolling` (Debian
trixie) release channels are supported; see the wiki `Security.md`
page for the full policy.

## Scope

- ISO build pipeline and signing (`.github/workflows/`, `iso/` —
  Arch `iso/archiso/` and Debian `iso/debian-live/` profiles alike)
- Installer scripts and preseed (`installer/`, `airootfs/`,
  `iso/debian-live/config/includes.installer/`)
- Debian overlay repo tooling (`scripts/build_debian_live.sh` overlay
  wiring, `sigmaos-overlay.sources`)
- Shipped system tools and their pacman/systemd integration
