#!/usr/bin/env bash
# qemu_boot_smoke.sh — resolve a SigmaOS ISO and run the real QEMU boot test.
#
# Resolution order:
#   1. Explicit ISO path argument
#   2. Newest ISO in out/ (local builds)
#   3. Latest published GitHub release (downloaded, reassembled, verified)
#
# Requires: qemu-system-x86_64, gh (only for the release fallback), and an
# ISO extraction tool (xorriso/bsdtar/isoinfo/7z — auto-detected).
set -euo pipefail

cd "$(dirname "$0")/../.."

ISO="${1:-}"
WORK="${SIGMAOS_QEMU_WORK:-build/qemu-boot}"
TIMEOUT="${SIGMAOS_QEMU_TIMEOUT:-1200}"

if [[ -z "$ISO" ]]; then
    ISO="$(ls -t out/*.iso 2>/dev/null | head -1 || true)"
fi

if [[ -z "$ISO" || ! -f "$ISO" ]]; then
    echo "[boot-smoke] no local ISO — fetching latest published release"
    command -v gh >/dev/null || { echo "gh CLI required for release fallback" >&2; exit 1; }
    # The rolling release is tagged sigmaos-rolling (marked --latest);
    # dated sigmaos-desktop-* tags are legacy. Prefer the latest release.
    TAG="$(gh release list --limit 50 --json tagName,isLatest \
        -q '.[] | select(.isLatest) | .tagName' | head -1)"
    [[ -n "$TAG" ]] || TAG="$(gh release list --limit 50 --json tagName \
        -q '.[].tagName' | grep -E '^(sigmaos-rolling|sigmaos-desktop-)' | head -1)"
    [[ -n "$TAG" ]] || { echo "no sigmaos release found" >&2; exit 1; }
    DL="build/release-download"
    mkdir -p "$DL"
    gh release download "$TAG" --dir "$DL" --clobber \
        --pattern '*.part' --pattern '*.sha256'
    bash scripts/reassemble-iso.sh "$DL"
    ISO="$(find "$DL" -maxdepth 1 -name '*.iso' -printf '%T@ %p\n' | sort -rn | head -1 | cut -d' ' -f2-)"
    [[ -n "$ISO" && -f "$ISO" ]] || { echo "reassembly produced no ISO" >&2; exit 1; }
fi

echo "[boot-smoke] testing ISO: $ISO"

# The two live images have different on-disc layouts and boot contracts:
#   Arch archiso  -> sigmaos/boot/x86_64/{vmlinuz-linux,initramfs-linux.img}
#                    + archiso kernel cmdline (qemu_iso_boot.sh)
#   Debian live   -> /live/{vmlinuz,initrd.img} + live-boot cmdline
#                    (qemu_debian_live_boot.sh)
# Probe the ISO content first (authoritative), fall back to the filename.
is_debian_live() {
    case "$ISO" in
        *debian*) return 0 ;;
    esac
    if command -v xorriso >/dev/null 2>&1; then
        local probe
        probe="$(mktemp -d)"
        if xorriso -osirrox on -indev "$ISO" -extract /live/vmlinuz "$probe/vmlinuz" >/dev/null 2>&1 \
            && [[ -s "$probe/vmlinuz" ]]; then
            rm -rf "$probe"; return 0
        fi
        rm -rf "$probe"
    fi
    return 1
}

if is_debian_live; then
    echo "[boot-smoke] Debian live layout detected — using qemu_debian_live_boot.sh"
    exec bash scripts/ci/qemu_debian_live_boot.sh "$ISO" "$WORK/debian-boot"
fi

exec bash scripts/ci/qemu_iso_boot.sh "$ISO" "$WORK" "$TIMEOUT"
