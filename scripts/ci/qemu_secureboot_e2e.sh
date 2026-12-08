#!/usr/bin/env bash
# qemu_secureboot_e2e.sh — prove Secure Boot is enforced under OVMF and that
# a snakeoil-signed SigmaOS ISO boots while the unsigned ISO is rejected.
#
# Uses the distro-shipped SnakeOil OVMF firmware + test keypair:
#   * OVMF_VARS_4M.snakeoil.fd comes PRE-ENROLLED with the SnakeOil test
#     cert in PK/KEK/db (SecureBoot activated), so no enrollment phase is
#     needed. It pairs with OVMF_CODE_4M.secboot.fd (a.k.a. .snakeoil.fd /
#     .ms.fd — all symlinks to the same SB-capable build).
#   * PkKek-1-snakeoil.{key,pem} (passphrase "snakeoil") signs the ISO via
#     sign-iso-secureboot.sh.
#
# CRITICAL QEMU details (all three are required):
#   * -machine q35 — the secboot/snakeoil OVMF builds do NOT boot on the
#     default i440fx "pc" machine (static no-boot screen for ALL media).
#   * -global driver=cfi.pflash01,property=secure,value=on — enables SMM,
#     which the secboot build requires for Secure Boot verification.
#   * -serial file:... — OVMF logs BdsDxe "Access Denied" on rejection and
#     the kernel cmdline already contains console=ttyS0, so serial is the
#     reliable boot/reject signal (screendumps are NOT trustworthy here).
#
# The ISO is booted as a raw disk image so OVMF uses the isohybrid ESP
# partition — the same path real hardware takes.
#
# Usage: qemu_secureboot_e2e.sh <unsigned.iso> <workdir> [timeout-sec]
# Env:   OVMF_CODE / OVMF_VARS / SNAKEOIL_KEY / SNAKEOIL_CRT override paths.
# Requires: qemu-system-x86_64, mtools, sfdisk, sbsign, openssl, python3.
set -euo pipefail

ISO_IN="${1:?usage: qemu_secureboot_e2e.sh <unsigned.iso> <workdir> [timeout-sec]}"
WORK="${2:-$(mktemp -d /tmp/sigmaos-sb-XXXXXX)}"
TIMEOUT="${3:-420}"
mkdir -p "$WORK"

for t in qemu-system-x86_64 sbsign sbverify openssl python3; do
    command -v "$t" >/dev/null || { echo "[sb-e2e] need $t" >&2; exit 2; }
done
[[ -f "$ISO_IN" ]] || { echo "[sb-e2e] $ISO_IN not found" >&2; exit 2; }

# --- locate snakeoil OVMF + keys -------------------------------------------
OVMF_CODE="${OVMF_CODE:-}"
OVMF_VARS="${OVMF_VARS:-}"
if [[ -z "$OVMF_CODE" || -z "$OVMF_VARS" ]]; then
    for c in /usr/share/OVMF/OVMF_CODE_4M.secboot.fd \
             /usr/share/OVMF/OVMF_CODE_4M.snakeoil.fd \
             /usr/share/OVMF/OVMF_CODE_4M.ms.fd \
             /usr/share/qemu/OVMF_CODE_4M.secboot.fd; do
        [[ -f "$c" ]] && { OVMF_CODE="$c"; break; }
    done
    for v in /usr/share/OVMF/OVMF_VARS_4M.snakeoil.fd \
             /usr/share/qemu/OVMF_VARS_4M.snakeoil.fd \
             /usr/share/OVMF/OVMF_VARS_4M.ms.fd; do
        [[ -f "$v" ]] && { OVMF_VARS="$v"; break; }
    done
fi
SNAKE_KEY="${SNAKEOIL_KEY:-/usr/share/ovmf/PkKek-1-snakeoil.key}"
SNAKE_CRT="${SNAKEOIL_CRT:-/usr/share/ovmf/PkKek-1-snakeoil.pem}"
for f in "$OVMF_CODE" "$OVMF_VARS" "$SNAKE_KEY" "$SNAKE_CRT"; do
    [[ -f "$f" ]] || { echo "[sb-e2e] missing $f (install the ovmf package)" >&2; exit 2; }
done
echo "[sb-e2e] OVMF: $OVMF_CODE / $OVMF_VARS"
echo "[sb-e2e] keys:  $SNAKE_KEY / $SNAKE_CRT"

# --- decrypt snakeoil private key (passphrase is the public test string) ---
KEY_NOPASS="$WORK/snakeoil-nopass.key"
openssl rsa -in "$SNAKE_KEY" -passin pass:snakeoil -out "$KEY_NOPASS" 2>/dev/null \
  || openssl pkey -in "$SNAKE_KEY" -passin pass:snakeoil -out "$KEY_NOPASS" 2>/dev/null \
  || openssl pkey -in "$SNAKE_KEY" -out "$KEY_NOPASS" 2>/dev/null \
  || { echo "[sb-e2e] cannot read snakeoil key" >&2; exit 1; }
chmod 600 "$KEY_NOPASS"

# --- sign the ISO with the snakeoil test key -------------------------------
SB_KEYDIR="$WORK/snakeoil-keydir"; mkdir -p "$SB_KEYDIR"
cp "$KEY_NOPASS" "$SB_KEYDIR/db.key"
cp "$SNAKE_CRT"     "$SB_KEYDIR/db.crt"
SB_ISO="$WORK/sigmaos-snakeoil-signed.iso"
SIGNER="$(cd "$(dirname "$0")/.." && pwd)/sign-iso-secureboot.sh"
if [[ -f "$SIGNER" ]]; then
    echo "[sb-e2e] signing ISO with snakeoil key ..."
    if bash "$SIGNER" "$ISO_IN" "$SB_ISO" "$SB_KEYDIR" >"$WORK/sign.log" 2>&1 \
       && [[ -f "$SB_ISO" ]]; then
        echo "[sb-e2e] signed ISO: $SB_ISO"
    else
        echo "[sb-e2e] FAIL — ISO signing failed" >&2
        tail -8 "$WORK/sign.log" >&2 || true
        exit 1
    fi
else
    echo "[sb-e2e] FAIL — sign-iso-secureboot.sh not found" >&2; exit 1
fi

# --- boot helper ------------------------------------------------------------
# $1=label $2=iso-path $3=timeout-sec
# Boots the ISO as a raw disk under enforced SB, capturing serial. Leaves
# $WORK/$1.serial.log; sets SER_RESULT to booted|denied|timeout.
boot_iso() {
    local label="$1" iso="$2" tmo="$3"
    local disk="$WORK/$label-disk.img" ser="$WORK/$label.serial.log" vars="$WORK/$label-vars.fd"
    cp "$OVMF_VARS" "$vars"
    cp "$iso" "$disk"
    : > "$ser"
    qemu-system-x86_64 \
        -machine q35 -m 4096 -smp 2 \
        -display none \
        -serial "file:$ser" \
        -drive "if=pflash,format=raw,readonly=on,file=$OVMF_CODE" \
        -drive "if=pflash,format=raw,file=$vars" \
        -global "driver=cfi.pflash01,property=secure,value=on" \
        -drive "file=$disk,if=virtio,format=raw" \
        -boot order=c -no-reboot \
        >"$WORK/$label.qemu.log" 2>&1 &
    local pid=$!
    local waited=0 res=timeout
    while [ $waited -lt "$tmo" ]; do
        if grep -aqi 'access denied' "$ser" 2>/dev/null; then res=denied; break; fi
        # boot markers: post-kernel/initramfs/userspace output on ttyS0.
        # (The systemd-boot menu title alone is NOT enough — it only proves
        # the loader verified; the kernel stub is verified separately when
        # systemd-boot LoadImage()s it, so require deeper markers.)
        if grep -aqE 'Linux version|systemd|initramfs|fsck|Starting |Welcome|login:|Hyprland' "$ser" 2>/dev/null; then
            res=booted; break
        fi
        sleep 5; waited=$((waited+5))
        kill -0 "$pid" 2>/dev/null || break
    done
    kill "$pid" 2>/dev/null || true; sleep 1; kill -9 "$pid" 2>/dev/null || true
    wait "$pid" 2>/dev/null || true
    SER_RESULT="$res"
    echo "[sb-e2e] $label -> $res (serial: $(wc -c <"$ser") bytes)"
}

# --- phase 1: signed ISO must boot -------------------------------------------
echo "[sb-e2e] phase 1: signed ISO under enforced SB (expect booted)"
boot_iso iso-signed "$SB_ISO" "$TIMEOUT"
[[ "$SER_RESULT" == booted ]] \
    || { echo "[sb-e2e] FAIL — signed ISO did not boot under SB" >&2
         grep -aiE 'access denied|error|fail' "$WORK/iso-signed.serial.log" | head -5 >&2 || true
         exit 1; }

# --- phase 2: unsigned ISO must be rejected ----------------------------------
echo "[sb-e2e] phase 2: unsigned ISO under enforced SB (expect denied)"
boot_iso iso-unsigned "$ISO_IN" 180
[[ "$SER_RESULT" == denied ]] \
    || { echo "[sb-e2e] FAIL — unsigned ISO was not rejected (SB not enforced?)" >&2; exit 1; }

echo "[sb-e2e] PASS — Secure Boot enforced: snakeoil-signed ISO boots, unsigned ISO denied"
exit 0
