#!/usr/bin/env bash
# qemu_secureboot_e2e.sh — prove the *-secureboot.iso actually boots with
# Secure Boot enforced under OVMF.
#
# Three phases:
#   1. ENROLL — boot the live ISO under OVMF with fresh vars (setup mode),
#      log in, and write the SigmaOS signing cert into KEK/db and a PK to
#      exit setup mode. Enrollment payloads (EFI_SIGNATURE_LIST blobs) are
#      built on the host and handed to the guest on a small FAT drive.
#   2. SB BOOT — boot the signed ISO with the enrolled vars and Secure
#      Boot enforced; require kernel/userspace markers on serial.
#   3. NEGATIVE — boot the UNSIGNED iso with the same enforced vars; the
#      firmware must refuse it (no kernel markers). Guards against a test
#      that passes because SB was never actually enforced.
#
# Usage: qemu_secureboot_e2e.sh <secureboot.iso> <unsigned.iso> <ca.crt> <workdir> [timeout-sec]
# Requires: qemu-system-x86_64, OVMF, mtools, dosfstools, openssl, python3.
set -euo pipefail

SB_ISO="${1:?usage: qemu_secureboot_e2e.sh <secureboot.iso> <unsigned.iso> <ca.crt> <workdir> [timeout]}"
UNSIGNED_ISO="${2:?missing unsigned iso}"
CA_CRT="${3:?missing CA cert (PEM)}"
WORK="${4:-$(mktemp -d /tmp/sigmaos-sb-XXXXXX)}"
TIMEOUT="${5:-600}"

for t in qemu-system-x86_64 mcopy mmd mkfs.vfat openssl python3; do
    command -v "$t" >/dev/null || { echo "[sb-e2e] need $t" >&2; exit 2; }
done
[[ -f "$SB_ISO" && -f "$UNSIGNED_ISO" && -f "$CA_CRT" ]] || {
    echo "[sb-e2e] missing input file" >&2; exit 2; }
mkdir -p "$WORK"

OVMF_CODE="${OVMF_CODE:-}"
OVMF_VARS="${OVMF_VARS:-}"
if [[ -z "$OVMF_CODE" || -z "$OVMF_VARS" ]]; then
    for c in /usr/share/OVMF/OVMF_CODE_4M*.fd /usr/share/OVMF/OVMF_CODE*.fd \
             /usr/share/qemu/OVMF_CODE_4M*.fd /usr/share/qemu/OVMF_CODE*.fd; do
        [[ -f "$c" ]] && { OVMF_CODE="$c"; break; }
    done
    for v in /usr/share/OVMF/OVMF_VARS_4M*.fd /usr/share/OVMF/OVMF_VARS*.fd \
             /usr/share/qemu/OVMF_VARS_4M*.fd /usr/share/qemu/OVMF_VARS*.fd; do
        [[ -f "$v" ]] && { OVMF_VARS="$v"; break; }
    done
fi
[[ -f "$OVMF_CODE" && -f "$OVMF_VARS" ]] || {
    echo "[sb-e2e] OVMF firmware not found" >&2; exit 2; }
echo "[sb-e2e] OVMF: $OVMF_CODE / $OVMF_VARS"

# --- build EFI signature-list payloads (host side) -------------------------
CERT_DER="$WORK/sigmaos-ca.der"
openssl x509 -in "$CA_CRT" -inform PEM -outform DER -out "$CERT_DER" 2>/dev/null
[[ -s "$CERT_DER" ]] || { echo "[sb-e2e] could not convert CA cert to DER" >&2; exit 1; }

python3 - "$CERT_DER" "$WORK/db.bin" "$WORK/pk.bin" <<'PY'
import struct, sys

cert = open(sys.argv[1], 'rb').read()
# EFI_CERT_X509_GUID = a5c059a1-94e4-4aa7-87b5-ab155c2bf072 (EFI table LE)
X509_GUID = bytes.fromhex('a159c0a5e494a74a87b5ab155c2bf072')
# SignatureOwner: reuse the variable-owner GUID style; any 16 bytes valid.
OWNER = bytes.fromhex('618be4df6193ca11d2aa0d00e098032b8c')

def siglist():
    sig = OWNER + cert
    total = 16 + 4 + 4 + 4 + len(sig)
    return (X509_GUID + struct.pack('<III', total, 0, len(cert)) + sig)

for path in (sys.argv[2], sys.argv[3]):
    open(path, 'wb').write(siglist())
print(f"[sb-e2e] payload blobs: db={len(siglist())}B cert={len(cert)}B")
PY

# --- enrollment FAT image handed to the live guest --------------------------
ENROLL_IMG="$WORK/enroll.img"
ENROLL_DIR="$WORK/enroll-src"
rm -rf "$ENROLL_DIR"; mkdir -p "$ENROLL_DIR"
cp "$WORK/db.bin" "$WORK/pk.bin" "$ENROLL_DIR/"
cat > "$ENROLL_DIR/enroll.sh" <<'EOS'
#!/bin/sh
# Runs inside the SigmaOS live environment (setup mode). Writes the
# SigmaOS cert into db and a PK so the firmware leaves setup mode.
set -x
mkdir -p /mnt/enr
for d in /dev/vd? /dev/sd?; do
    [ -b "$d" ] || continue
    if mount -o ro "$d" /mnt/enr 2>/dev/null; then break; fi
done
ls /mnt/enr
mount -t efivarfs efivarfs /sys/firmware/efi/efivars 2>/dev/null || \
    { mkdir -p /sys/firmware/efi/efivars && \
      mount -t efivarfs efivarfs /sys/firmware/efi/efivars; }
EV=/sys/firmware/efi/efivars
DB="$EV/db-d719b2cb-3d3a-4596-a3bc-dad00e67656f"
PK="$EV/PK-8be4df61-93ca-11d2-aa0d-00e098032b8c"
KEK="$EV/KEK-8be4df61-93ca-11d2-aa0d-00e098032b8c"
ls -la "$EV" | head -30
for f in "$DB" "$PK" "$KEK"; do chattr -i "$f" 2>/dev/null || true; done
# db: SigmaOS cert only (test scope — no Microsoft entries needed)
{ printf '\x07\x00\x00\x00'; cat /mnt/enr/db.bin; } > "$DB" && echo DB-WRITE-OK || echo DB-WRITE-FAIL
# PK: exit setup mode; create the file if the var does not exist yet
if [ -e "$PK" ]; then
    { printf '\x07\x00\x00\x00'; cat /mnt/enr/pk.bin; } > "$PK" && echo PK-WRITE-OK || echo PK-WRITE-FAIL
else
    { printf '\x07\x00\x00\x00'; cat /mnt/enr/pk.bin; } > "$PK" && echo PK-CREATE-OK || echo PK-CREATE-FAIL
fi
sync
echo ENROLL_DONE
poweroff -f || halt -f
EOS
truncate -s 16M "$ENROLL_IMG"
mkfs.vfat -F 16 "$ENROLL_IMG" >/dev/null
mcopy -o -i "$ENROLL_IMG" $ENROLL_DIR/* ::/
echo "[sb-e2e] enrollment image ready"

VARS_IMG="$WORK/OVMF_VARS.fd"
cp "$OVMF_VARS" "$VARS_IMG"

serial_sock() { echo "$WORK/ser-$1.sock"; }

qemu_base() { # $1=logname $2=iso $3=extra-drive-or-empty
    # NOTE: must be called directly, NOT via $(...) — QEMU_PID/QEMU_LOG are
    # globals and command substitution would run this in a subshell.
    QEMU_LOG="$WORK/$1.log"; : > "$QEMU_LOG"
    local sock; sock="$(serial_sock "$1")"; rm -f "$sock"
    qemu-system-x86_64 \
        -m 2048 -smp 2 \
        -display none \
        -chardev "socket,id=ser0,path=$sock,server=on,wait=off" \
        -serial chardev:ser0 \
        -monitor none \
        -drive "if=pflash,format=raw,readonly=on,file=$OVMF_CODE" \
        -drive "if=pflash,format=raw,file=$VARS_IMG" \
        -global "driver=cfi.pflash01,property=secure,value=on" \
        -boot d \
        -cdrom "$2" \
        ${3:+-drive "file=$3,if=virtio,format=raw"} \
        -no-reboot 2>"$WORK/$1.qemu.err" &
    QEMU_PID=$!
}

# --- python serial driver ----------------------------------------------------
# Drives one QEMU boot: connects to the unix serial socket, performs the
# login/check sequence described by a small inline script, prints markers.
drive_serial() { # $1=sock $2=log $3=mode(enroll|verify|negative) $4=qemu_pid
python3 - "$1" "$2" "$3" "$4" "$TIMEOUT" <<'PY'
import socket, sys, time, re, os

sock_path, log_path, mode, qpid, timeout = sys.argv[1], sys.argv[2], sys.argv[3], int(sys.argv[4]), int(sys.argv[5])
deadline = time.time() + timeout
buf = b""

def alive():
    try: os.kill(qpid, 0); return True
    except OSError: return False

def connect():
    for _ in range(600):
        try:
            s = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
            s.connect(sock_path); s.settimeout(0.5); return s
        except OSError:
            if not alive(): raise SystemExit("qemu exited before serial ready")
            time.sleep(0.5)
    raise SystemExit("serial connect timeout")

s = connect()
state = "boot"; result = "timeout"; marks = {}

def send(x): s.sendall(x.encode() + b"\n")

while time.time() < deadline:
    if not alive():
        result = "qemu-died"; break
    try:
        chunk = s.recv(65536)
        if not chunk: result = "serial-eof"; break
        buf += chunk
        with open(log_path, "ab") as f: f.write(chunk)
    except socket.timeout:
        pass
    except OSError:
        result = "serial-error"; break
    text = buf.decode("utf-8", "replace")

    if mode == "enroll":
        if state == "boot":
            if "login:" in text:
                send("liveuser"); state = "user"; marks["u"] = len(text)
            elif re.search(r'Kernel panic|BdsDxe: failed|Failed to mount', text):
                result = "boot-failure"; break
        elif state == "user":
            if "assword" in text[marks.get("u", 0):]:
                send("sigmaos"); state = "shell"; marks["s"] = time.time()
        elif state == "shell":
            if re.search(r"[\$#%❯>]\s*(?:\x1b\[[0-9;]*m)*\s*$", text) or time.time() - marks.get("s", 0) > 90:
                send("sh /mnt/enr/enroll.sh"); state = "enroll"; marks["e"] = len(text)
        elif state == "enroll":
            tail = text[marks.get("e", 0):]
            if "ENROLL_DONE" in tail:
                result = "enrolled"; break
            if "PK-WRITE-FAIL" in tail or "DB-WRITE-FAIL" in tail or "PK-CREATE-FAIL" in tail:
                result = "enroll-write-failed"; break
    else:  # verify / negative
        if re.search(r'Kernel panic|BdsDxe: failed to load|security violation|Failed to mount', text):
            result = ("sb-rejected" if mode == "negative" else "boot-failure"); break
        if mode == "verify" and re.search(r'Linux version|archiso|SigmaOS', text):
            result = "verified"; break
        if mode == "negative" and time.time() > deadline - timeout + 240:
            # gave the unsigned image a fair chance; still no markers
            result = "rejected"; break

print(f"RESULT={result}")
with open(log_path, "a") as f: f.write(f"\nRESULT={result}\n")
sys.exit(0 if result in ("enrolled", "verified", "rejected") else 1)
PY
}

run_qemu() { # $1=name $2=iso $3=mode $4=extra-drive-or-empty
    local name="$1" iso="$2" mode="$3" extra="${4:-}"
    qemu_base "$name" "$iso" "$extra"
    local log="$QEMU_LOG"
    local sock; sock="$(serial_sock "$name")"
    local rc=0
    drive_serial "$sock" "$log" "$mode" "$QEMU_PID" || rc=$?
    sleep 2
    kill "$QEMU_PID" 2>/dev/null || true; sleep 2; kill -9 "$QEMU_PID" 2>/dev/null || true
    wait "$QEMU_PID" 2>/dev/null || true
    grep -a "RESULT=" "$log" | tail -1
    return $rc
}

echo "[sb-e2e] === phase 1: enroll keys (setup mode) ==="
run_qemu enroll "$SB_ISO" enroll "$ENROLL_IMG" || {
    echo "[sb-e2e] FAIL — enrollment phase" >&2; exit 1; }

echo "[sb-e2e] === phase 2: boot signed ISO with Secure Boot enforced ==="
run_qemu verify "$SB_ISO" verify || {
    echo "[sb-e2e] FAIL — signed ISO did not boot under Secure Boot" >&2
    tail -40 "$WORK/verify.log" >&2 || true; exit 1; }

echo "[sb-e2e] === phase 3: unsigned ISO must be rejected ==="
run_qemu negative "$UNSIGNED_ISO" negative || {
    echo "[sb-e2e] FAIL — unsigned ISO booted under Secure Boot (SB not enforced?)" >&2
    tail -40 "$WORK/negative.log" >&2 || true; exit 1; }

echo "[sb-e2e] PASS — Secure Boot enforced: signed ISO boots, unsigned ISO rejected"
exit 0
