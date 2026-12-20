# Development

## Building the ISO

### Docker build (recommended)

```bash
docker run --rm --privileged \
  -v "$(pwd)":/build \
  -w /build \
  archlinux:latest \
  bash -c "pacman -Sy --noconfirm archiso && mkarchiso -v -w /tmp/work -o out iso/archiso"
```

### Native build

Requires an Arch Linux host with `archiso` installed.

```bash
sudo mkarchiso -v -w /tmp/work -o out iso/archiso
```

## Local testing with QEMU

```bash
# BIOS boot
qemu-system-x86_64 -cdrom out/sigmaos-*.iso -m 2G -boot d

# UEFI boot (requires OVMF)
qemu-system-x86_64 \
  -bios /usr/share/ovmf/OVMF.fd \
  -cdrom out/sigmaos-*.iso \
  -m 2G -boot d
```

## CI jobs

| Job | Trigger | What it checks |
|-----|---------|----------------|
| shellcheck | push, PR | ShellCheck over `iso/archiso/airootfs/usr/local/bin/sigmaos-*` |
| dry-run-installer | push, PR | `bash sigmaos-install --dry-run --confirm-disk /dev/null` exits 0 |
| invalid-env-var | push, PR | `SIGMAOS_SESSION=invalid bash sigmaos-install --dry-run` exits 1 |
| QEMU BIOS boot | push to main | ISO boots to live shell under QEMU BIOS |
| QEMU UEFI boot | push to main | ISO boots to live shell under QEMU UEFI+OVMF |
| snapshot-rollback | push to main | Snapshot rollback smoke test |

## AI-agent rules

**Domain**: live ISO build scripts and the `sigmaos-install` installer.

**Principles**:
1. All paths in scripts must be absolute or explicitly relative to a documented working directory.
2. Every SIGMAOS_* environment variable must be validated against `swappable.toml` before use.
3. Commits must include a description of what was tested and the result.
4. No commit may remove an existing validation guard.
5. Script changes must pass ShellCheck before commit.

**Known gaps** (out of scope for automated agents):
- Secure Boot on hardware with enrolled custom keys
- NVIDIA proprietary driver installation paths
- aarch64 / ARM target architecture
- Physical hardware installs (agents run in QEMU only)
- Debian-native installer parity: the Debian live image installs via d-i
  preseed (`config/includes.installer/preseed.cfg`) and ships
  `sigmaos-live-credentials` + the `sigmaos-debian-extras` first-boot
  overlay, but has no `sigmaos-install`-equivalent guided installer yet.
  Remaining Debian-edition gaps (see `STATUS.md` readiness checklist):
  green `debian-installer-e2e` on main, live `SigmaOS-pkgs-deb` overlay
  repo (`SIGMAOS_DEB_REPO_URL`), GPG key custody, reproducible-build
  SHA-256 match, BIOS-path coverage, and a documented upgrade path.
