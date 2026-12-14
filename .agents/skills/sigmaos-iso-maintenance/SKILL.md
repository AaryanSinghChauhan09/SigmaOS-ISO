---
name: sigmaos-iso-maintenance
description: Maintain the SigmaOS live image profile, boot credentials, installer entry point, and image verification pipeline safely.
---

# SigmaOS ISO maintenance

## Read first

- `COMPONENT.toml` for the component contract.
- `STATUS.md` for current verification and known gaps.
- `wiki/ISO_Wiki.md` for source ownership and boot behavior.
- `README.md` for supported build and platform claims.

## Required invariants

- Keep the image's `liveuser` password locked in committed source. Generate a
  fresh random password at boot, keep the handoff file in volatile `/run`
  with mode `0600`, and consume it when displaying it.
- Never log or put credentials in command-line arguments. Keep `sudo`
  password-required and disable SSH password authentication in the live image.
- Ensure credential provisioning completes before getty/display-manager
  startup; failure must leave the account locked and fail QEMU CI.
- Preserve the canonical installer path and destructive-operation
  confirmations. Do not weaken filesystem or boot verification to make a
  failing build pass.
- Keep generated ISO claims tied to QEMU or recorded hardware evidence.
- Preserve user review prompts in package-build helpers; do not add
  `--noconfirm` to `makepkg` invocations.

## Change and verification flow

1. Make scoped changes in canonical files under `iso/archiso/` and `scripts/`;
   avoid duplicate implementations.
2. Run `bash -n` on changed shell scripts and
   `bash scripts/ci/hygiene-checks.sh`.
3. Run `cargo test --offline` for crate changes and image/QEMU workflows for
   profile, boot, or credential lifecycle changes.
4. Update `CHANGELOG.md`, `STATUS.md`, and Wiki staging pages when behavior or
   support claims change.
5. Merge tested work to `main` and refresh generated fleet status.
