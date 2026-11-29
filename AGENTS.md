# AGENTS — SigmaOS-ISO

SigmaOS live & installable ISO builder — Arch-based with Hyprland desktop, btrfs snapshots, and secure boot support.

Automated agents working on this component must:
- Maintain `#![forbid(unsafe_code)]` where applicable (except low-level kernel/MM/driver modules).
- Keep all code and documentation SigmaOS-native (no foreign distro references).
- Run `scripts/build_archiso.sh --validate-only` to verify profile integrity before committing.
- Keep `COMPONENT.toml`, `README.md` (`## See Also`), and `tools-sigmaos.sh` up to date.
- Use `panic = "abort"` profile for release builds (no_std kernel requirement).
- Ensure ISO builds pass `scripts/ci/qemu_iso_boot.sh` and `scripts/ci/qemu_firmware_boot.sh`.
