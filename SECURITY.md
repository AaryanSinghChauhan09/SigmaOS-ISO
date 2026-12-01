# Security Policy

## Reporting a vulnerability

Do **not** open a public issue for security reports. Use GitHub
Security Advisories on this repository (private disclosure). Reports are
acknowledged within 72 hours and triaged within 7 days.

## Supported versions

Only the `sigmaos-rolling` release channel is supported; see the wiki
`Security.md` page for the full policy.

## Scope

- ISO build pipeline and signing (`.github/workflows/`, `iso/`)
- Installer scripts (`installer/`, `airootfs/usr/local/bin/sigmaos-*`)
- Shipped system tools and their pacman/systemd integration
