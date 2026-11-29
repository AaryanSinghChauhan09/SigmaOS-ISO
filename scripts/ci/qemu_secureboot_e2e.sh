#!/usr/bin/env bash
# qemu_secureboot_e2e.sh — prove the *-secureboot.iso actually boots with
# Secure Boot enforced under OVMF.
#
# Three phases:
#   1. ENROLL — boot the live ISO under OVMF with fresh vars (setup mode).
#      systemd-boot's entry editor is driven over the QEMU monitor
#      (sendkey) to add 'break' to the kernel cmdline; the initramfs
#      break-shell mounts efivarfs and writes PK/KEK/db as
#      EFI_VARIABLE_AUTHENTICATION_2 blobs carried on a FAT drive.
#   2. SB BOOT — boot the signed ISO with the enrolled vars and Secure
#      Boot enforced; the same break-shell path drops a DONEBOOT marker
#      on the FAT drive, proving the kernel was accepted and started.
#   3. NEGATIVE — boot the UNSIGNED iso with the same enforced vars; the
#      firmware must refuse it, so no marker ever appears.
#
# No serial console is required: the OVMF *.secboot.fd builds shipped by
# some distros lack one. Host<->guest signalling is via files on the FAT
# payload image and keystrokes via the QEMU monitor.
#
# Usage: qemu_secureboot_e2e.sh <secureboot.iso> <unsigned.iso> <ca.crt> <workdir> [timeout-sec]
# Requires: qemu-system-x86_64, OVMF (secboot build preferred), mtools,
#           dosfstools, openssl, python3.
set -euo pipefail

SB_ISO="${1:?usage: qemu_secureboot_e2e.sh <secureboot.iso> <unsigned.iso> <ca.crt> <workdir> [timeout]}"
UNSIGNED_ISO="${2:?missing unsigned iso}"
CA_CRT="${3:?missing CA cert (PEM)}"
WORK="${4:-$(mktemp -d /tmp/sigmaos-sb-XXXXXX)}"
TIMEOUT="${5:-600}"

for t in qemu-system-x86_64 mcopy mmd mkfs.vfat openssl python3; do
    command -v "$t" >/dev/null || { echo "[sb-e2e] need $t" >&2; exit 2; }
done
command -v xorriso >/dev/null || command -v isoinfo >/dev/null || {
    echo "[sb-e2e] need xorriso or isoinfo (ISO volume id)" >&2; exit 2; }
[[ -f "$SB_ISO" && -f "$UNSIGNED_ISO" && -f "$CA_CRT" ]] || {
    echo "[sb-e2e] missing input file" >&2; exit 2; }
mkdir -p "$WORK"

OVMF_CODE="${OVMF_CODE:-}"
OVMF_VARS="${OVMF_VARS:-}"
if [[ -z "$OVMF_CODE" || -z "$OVMF_VARS" ]]; then
    # Prefer the SecureBoot-enabled OVMF build — distros ship a separate
    # *.secboot.fd; the plain OVMF_CODE lacks the auth-var service.
    for c in /usr/share/OVMF/OVMF_CODE_4M.secboot.fd /usr/share/OVMF/OVMF_CODE.secboot.fd \
             /usr/share/qemu/OVMF_CODE_4M.secboot.fd /usr/share/qemu/OVMF_CODE.secboot.fd \
             /usr/share/OVMF/OVMF_CODE_4M*.fd /usr/share/OVMF/OVMF_CODE*.fd \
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
OWNER = bytes.fromhex('618be4df6193ca11d2aa0d-00e098032b8c'.replace('-',''))

def siglist():
    sig = OWNER + cert
    total = 16 + 4 + 4 + 4 + len(sig)
    return (X509_GUID + struct.pack('<III', total, 0, len(cert)) + sig)

for path in (sys.argv[2], sys.argv[3]):
    open(path, 'wb').write(siglist())
print(f"[sb-e2e] payload blobs: db={len(siglist())}B cert={len(cert)}B")
PY

# --- authenticated-variable blobs ------------------------------------------
# PK/KEK/db are authenticated UEFI variables: efivarfs rejects raw
# signature lists (EINVAL). They need an EFI_VARIABLE_AUTHENTICATION_2
# descriptor — EFI_TIME + WIN_CERTIFICATE_UEFI_GUID (PKCS7 signature) —
# prepended to the payload, attributes 0x27 (NV|BS|RT|TIME_BASED_AUTH).
# Signed content: Name(UTF-16LE) + GUID + Attributes + TimeStamp + payload
# (edk2 AuthVarLib / go-uefi signature.SignEFIVariable). In SetupMode the
# firmware does not chain-verify the signer, so a throwaway self-signed
# cert suffices for the test.
ENROLL_KEY="$WORK/enroll-key.pem"; ENROLL_CERT="$WORK/enroll-cert.pem"
openssl req -x509 -newkey rsa:2048 -keyout "$ENROLL_KEY" -out "$ENROLL_CERT" \
    -days 3650 -nodes -subj "/CN=SigmaOS E2E Enroll/" 2>/dev/null

python3 - "$WORK" "$ENROLL_CERT" "$ENROLL_KEY" <<'PY'
import struct, subprocess, sys, datetime, os

work, cert_pem, key_pem = sys.argv[1], sys.argv[2], sys.argv[3]

PKCS7_GUID = bytes.fromhex('9dd2af4adf68ee498aa9347d375665a7')  # EFI_CERT_TYPE_PKCS7_GUID (LE wire)

def guid_wire(d1, d2, d3, d4hex):
    return struct.pack('<IHH', d1, d2, d3) + bytes.fromhex(d4hex)

DB_GUID     = guid_wire(0xd719b2cb, 0x3d3a, 0x4596, 'a3bcdad00e67656f')
GLOBAL_GUID = guid_wire(0x8be4df61, 0x93ca, 0x11d2, 'aa0d00e098032b8c')

now = datetime.datetime.now(datetime.UTC)
ts = struct.pack('<HBBBBBBIHBB', now.year, now.month, now.day, now.hour,
                 now.minute, now.second, 0, 0, 0, 0, 0)
ATTR = struct.pack('<I', 0x27)

def name16(n): return b''.join(bytes([c, 0]) for c in n.encode())

def first_child(buf):
    i = 1; lb = buf[i]; i += 1
    if lb & 0x80:
        n = lb & 0x7f; ln = int.from_bytes(buf[i:i+n], 'big'); i += n
    else:
        ln = lb
    return buf[0], buf[i:i+ln], i + ln

def extract_signeddata(ci):
    _, content, _ = first_child(ci)          # ContentInfo SEQUENCE content
    off = 0
    while off < len(content):
        t, c, tl = first_child(content[off:])
        if t == 0xa0:                          # [0] EXPLICIT -> SignedData
            assert c and c[0] == 0x30
            return c
        off += tl
    raise ValueError('no [0] in ContentInfo')

def make(name, guid, payload_name, out_name):
    payload = open(os.path.join(work, payload_name), 'rb').read()
    signed = name16(name) + guid + ATTR + ts + payload
    sp = os.path.join(work, '_signed.bin'); open(sp, 'wb').write(signed)
    ci = os.path.join(work, '_ci.der')
    subprocess.run(['openssl', 'cms', '-sign', '-binary', '-in', sp,
                    '-signer', cert_pem, '-inkey', key_pem,
                    '-outform', 'DER', '-out', ci],
                   check=True, stderr=subprocess.DEVNULL)
    sigdata = extract_signeddata(open(ci, 'rb').read())
    authinfo = struct.pack('<IHH', 24 + len(sigdata), 0x0200, 0x0EF1) \
               + PKCS7_GUID + sigdata
    blob = ATTR + ts + authinfo + payload
    open(os.path.join(work, out_name), 'wb').write(blob)
    print(f"[sb-e2e] {out_name}: {len(blob)}B (sigdata {len(sigdata)}B)")

make('db',  DB_GUID,     'db.bin', 'db-auth.bin')
make('PK',  GLOBAL_GUID, 'pk.bin', 'pk-auth.bin')
make('KEK', GLOBAL_GUID, 'db.bin', 'kek-auth.bin')
PY

# --- FAT payload/marker image ------------------------------------------------
# Carries the auth blobs, the enrollment script, and receives DONE* markers
# written by the guest. Writable so guest marker files persist.
IMG="$WORK/payload.img"
IMG_DIR="$WORK/img-src"
rm -rf "$IMG_DIR"; mkdir -p "$IMG_DIR"
cp "$WORK"/db-auth.bin "$WORK"/pk-auth.bin "$WORK"/kek-auth.bin "$IMG_DIR/"
cat > "$IMG_DIR/enroll.sh" <<'EOS'
#!/bin/sh
# Runs in the initramfs break-shell. /mnt/enr is already mounted rw.
mount -t efivarfs efivarfs /sys/firmware/efi/efivars 2>/dev/null
EV=/sys/firmware/efi/efivars
cat /mnt/enr/db-auth.bin  >$EV/db-d719b2cb-3d3a-4596-a3bc-dad00e67656f
cat /mnt/enr/pk-auth.bin  >$EV/PK-8be4df61-93ca-11d2-aa0d-00e098032b8c
cat /mnt/enr/kek-auth.bin >$EV/KEK-8be4df61-93ca-11d2-aa0d-00e098032b8c
sync
touch /mnt/enr/DONEENROLL
sync
EOS
truncate -s 16M "$IMG"
mkfs.vfat -F 16 "$IMG" >/dev/null
mcopy -o -i "$IMG" $IMG_DIR/* ::/
echo "[sb-e2e] payload image ready"

# ISO volume label is date-derived — the edited kernel cmdline keeps the
# original archisolabel, so we don't need it; but read it anyway for logs.
VOL_ID=""
if command -v xorriso >/dev/null; then
    VOL_ID="$(xorriso -indev "$SB_ISO" -pvd_info 2>/dev/null | sed -n 's/^Volume id: //p' | head -1)"
fi
if [[ -z "$VOL_ID" ]] && command -v isoinfo >/dev/null; then
    VOL_ID="$(isoinfo -d -i "$SB_ISO" 2>/dev/null | sed -n 's/^Volume id: //p' | head -1)"
fi
VOL_ID="$(echo "$VOL_ID" | tr -d '[:space:]')"
echo "[sb-e2e] ISO volume id: ${VOL_ID:-unknown}"

VARS_IMG="$WORK/OVMF_VARS.fd"
cp "$OVMF_VARS" "$VARS_IMG"

MON="unix:$WORK/monitor.sock,server=on,wait=off"

qemu_boot() { # $1=name $2=iso
    QEMU_LOG="$WORK/$1.log"; : > "$QEMU_LOG"
    local monsock; monsock="$WORK/monitor-$1.sock"; rm -f "$monsock"
    qemu-system-x86_64 \
        -m 4096 -smp 4 \
        -display none \
        -monitor "unix:$monsock,server=on,wait=off" \
        -drive "if=pflash,format=raw,readonly=on,file=$OVMF_CODE" \
        -drive "if=pflash,format=raw,file=$VARS_IMG" \
        -global "driver=cfi.pflash01,property=secure,value=on" \
        -boot d \
        -cdrom "$2" \
        -drive "file=$IMG,if=virtio,format=raw" \
        -no-reboot 2>"$WORK/$1.qemu.err" &
    QEMU_PID=$!
    MON_SOCK="$monsock"
}

# --- QEMU monitor driver ------------------------------------------------------
# Types into the guest via sendkey. The systemd-boot entry editor is used
# to append ' break' to the kernel cmdline (End key -> cursor to EOL ->
# type -> Enter). mkinitcpio's break=premount then drops to a busybox
# shell on tty0 where we type the mount+script command.

# The monitor driver is embedded via a heredoc-written python file to keep
# quoting sane.
cat > "$WORK/drive.py" <<'PYEOF'
import socket, sys, time

sock_path, mode, budget = sys.argv[1], sys.argv[2], int(sys.argv[3])

KEYMAP = {' ': 'spc', '/': 'slash', '.': 'dot', ';': 'semicolon',
          '-': 'minus', '_': 'shift-minus', '=': 'equal', ',': 'comma'}

def keyname(ch): return KEYMAP.get(ch, ch)

s = None
for _ in range(400):
    try:
        s = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
        s.connect(sock_path); s.settimeout(0.3); break
    except OSError:
        time.sleep(0.25)
if s is None: raise SystemExit('monitor connect timeout')

def drain():
    try:
        while s.recv(65536): pass
    except Exception: pass

def cmd(c):
    try:
        s.sendall(c.encode() + b'\n'); time.sleep(0.15); drain()
    except OSError: pass

def sendkey(k): cmd('sendkey ' + k)
def type_str(t):
    for ch in t:
        sendkey(keyname(ch))

if mode == 'enroll':
    guest_cmd = 'mkdir /mnt/enr;mount /dev/vda /mnt/enr;sh /mnt/enr/enroll.sh'
else:
    guest_cmd = 'mkdir /mnt/enr;mount /dev/vda /mnt/enr;touch /mnt/enr/DONEBOOT;sync'

# menu -> top entry -> editor -> append ' break' -> boot edited entry
time.sleep(55)
for _ in range(3): sendkey('k')
time.sleep(0.5)
sendkey('e')
time.sleep(4)
sendkey('end')
type_str(' break')
time.sleep(0.3)
sendkey('ret')

# initramfs break shell -> guest command
time.sleep(55)
type_str(guest_cmd)
sendkey('ret')

# allow marker write, then stop the VM
time.sleep(45)
cmd('system_powerdown'); time.sleep(3); cmd('quit')
PYEOF'
import socket, sys, time

sock_path, mode, budget = sys.argv[1], sys.argv[2], int(sys.argv[3])

KEYMAP = {' ': 'spc', '/': 'slash', '.': 'dot', ';': 'semicolon',
          '-': 'minus', '_': 'shift-minus', '=': 'equal', ',': 'comma'}

def keyname(ch):
    return KEYMAP.get(ch, ch)

class Mon:
    def __init__(self, path):
        self.s = None
        for _ in range(400):
            try:
                self.s = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
                self.s.connect(path); self.s.settimeout(0.5)
                self._prompt(); return
            except OSError:
                time.sleep(0.25)
        raise SystemExit('monitor connect timeout')
    def _prompt(self):
        buf = b''
        try:
            while b'(qemu)' not in buf:
                c = self.s.recv(4096)
                if not c: break
                buf += c
        except socket.timeout:
            pass
    def cmd(self, c):
        self.s.sendall(c.encode() + b'\n')
        self._prompt()
    def sendkey(self, k): self.cmd('sendkey ' + k)
    def type_str(self, s):
        for ch in s:
            self.sendkey(keyname(ch)); time.sleep(0.02)
    def powerdown(self):
        try: self.cmd('system_powerdown')
        except Exception: pass
    def quit(self):
        try: self.cmd('quit')
        except Exception: pass

m = Mon(sock_path)

if mode == 'enroll':
    guest_cmd = 'mkdir /mnt/enr;mount /dev/vda /mnt/enr;sh /mnt/enr/enroll.sh'
else:
    guest_cmd = 'mkdir /mnt/enr;mount /dev/vda /mnt/enr;touch /mnt/enr/DONEBOOT;sync'

# 1) systemd-boot menu -> top entry -> editor -> append ' break' -> boot
time.sleep(55)
for _ in range(3): m.sendkey('k')
time.sleep(0.5)
m.sendkey('e')
time.sleep(4)
m.sendkey('end')
m.type_str(' break')
time.sleep(0.3)
m.sendkey('ret')

# 2) initramfs break shell -> run guest command
time.sleep(55)
m.type_str(guest_cmd)
m.sendkey('ret')

# 3) allow marker write, then stop
time.sleep(45)
m.powerdown(); time.sleep(3); m.quit()
PYEOF

run_phase() { # $1=name $2=iso $3=mode(enroll|boot) $4=budget
    qemu_boot "$1" "$2"
    python3 "$WORK/drive.py" "$MON_SOCK" "$3" "$4" &
    local drv=$!
    # wait for QEMU to exit (quit) or budget+margin
    local waited=0
    while kill -0 "$QEMU_PID" 2>/dev/null && [ $waited -lt $(( ${4:-300} + 120 )) ]; do
        sleep 5; waited=$((waited+5))
    done
    kill "$QEMU_PID" 2>/dev/null || true; sleep 2; kill -9 "$QEMU_PID" 2>/dev/null || true
    wait "$QEMU_PID" 2>/dev/null || true
    wait "$drv" 2>/dev/null || true
}

marker_exists() { # $1=filename
    mcopy -i "$IMG" -o "::$1" "$WORK/_marker_check" >/dev/null 2>&1 && [[ -f "$WORK/_marker_check" ]]
}

echo "[sb-e2e] === phase 1: enroll keys (setup mode) ==="
run_phase enroll "$SB_ISO" enroll 300
if marker_exists DONEENROLL; then
    echo "[sb-e2e] enrollment marker present — keys enrolled"
else
    echo "[sb-e2e] FAIL — no DONEENROLL marker" >&2
    mdir -i "$IMG" ::/ >&2 2>/dev/null || true
    exit 1
fi

echo "[sb-e2e] === phase 2: boot signed ISO with Secure Boot enforced ==="
rm -f "$WORK/_marker_check"
run_phase verify "$SB_ISO" boot 300
if marker_exists DONEBOOT; then
    echo "[sb-e2e] DONEBOOT marker present — signed ISO booted under SB"
else
    echo "[sb-e2e] FAIL — signed ISO produced no boot marker" >&2
    exit 1
fi

echo "[sb-e2e] === phase 3: unsigned ISO must be rejected ==="
rm -f "$WORK/_marker_check"
run_phase negative "$UNSIGNED_ISO" boot 300
if marker_exists DONEBOOT; then
    echo "[sb-e2e] FAIL — unsigned ISO booted under Secure Boot (SB not enforced?)" >&2
    exit 1
else
    echo "[sb-e2e] no marker — unsigned ISO rejected as expected"
fi

echo "[sb-e2e] PASS — Secure Boot enforced: signed ISO boots, unsigned ISO rejected"
exit 0
