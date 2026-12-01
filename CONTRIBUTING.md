# Contributing to SigmaOS-ISO

Thanks for helping build SigmaOS. This repo produces the bootable ISO,
installer, and release pipeline.

## Ground rules

- GPL-3.0-or-later. SigmaOS identity only — no references to other
  projects in user-facing code or docs.
- No stubs or demo behavior in shipping paths; label unfinished work
  clearly as experimental.
- Single `main` branch; feature branches only for work needing tests,
  merged after tests pass. See `AGENTS.md` for agent rules.
- Secrets live in environment variables or a secret manager — never
  commit keys, tokens, or passwords.

## Before you open a PR

1. `bash -n` every shell script you touched.
2. Shell tools shipped in the image (`iso/archiso/airootfs/usr/local/bin/`)
   must honor `SIGMAOS_NONINTERACTIVE=1` / `--yes` where they prompt, so CI
   automation can drive them.
3. Do not break the QEMU CI path: `scripts/ci/qemu_*.sh` must keep working
   with serial-console automation.
4. Keep `COMPONENT.toml`, `README.md`, and `tools-sigmaos.sh` in sync with
   reality.

## CI gates that must stay green

- `build-iso` — mkarchiso profile build, QEMU boot smoke, BIOS+UEFI
  firmware boot, installer dry-run, Secure Boot signing, rolling release.
- `installer-e2e` — full install → OVMF boot → snapshot/rollback (manual
  dispatch / weekly).
- `repository-hygiene` — manifest and docs checks.

## Reporting issues

- Bugs: GitHub Issues on this repo.
- Security: private GitHub Security Advisory — see the
  [Security policy](https://github.com/AaryanSinghChauhan09/sigmaos-wiki-staging/blob/master/Security.md)
  in the wiki.
