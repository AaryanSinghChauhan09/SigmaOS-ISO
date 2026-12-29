#!/usr/bin/env bash
# qemu_installer_e2e.sh — full destructive-install test in QEMU.
#
# Phase A: boots the ISO (direct kernel/initramfs), attaches a blank virtio
# disk and user-mode networking, uses the serial live-user autologin, and runs
# `sigmaos-install --destructive --confirm-disk /dev/vda`, answering the
# installer's interactive prompts over the serial console.
#
# Phase B: powers off, patches console=ttyS0 into the installed GRUB config
# on the EFI System Partition (via mtools, no root needed), then boots the
# disk under the firmware named by SIGMAOS_E2E_FIRMWARE (uefi=OVMF,
# bios=SeaBIOS; default uefi) and requires systemd/userspace markers on
# serial — proving the installed system actually boots, not just that the
# installer exited 0.
#
# Requires: qemu-system-x86_64, qemu-img, python3, mtools, OVMF firmware,
#           xorriso/bsdtar/7z. Uses KVM when /dev/kvm is writable.
#
# Usage: qemu_installer_e2e.sh <iso> [workdir] [install-timeout] [boot-timeout]
set -euo pipefail

ISO="${1:?usage: qemu_installer_e2e.sh <iso> [workdir] [install-timeout] [boot-timeout]}"
WORK="${2:-$(mktemp -d /tmp/sigmaos-e2e-XXXXXX)}"
INSTALL_TIMEOUT="${3:-1800}"
BOOT_TIMEOUT="${4:-600}"
# Firmware under test for the INSTALLED system: uefi boots Phase B under
# OVMF; bios boots the same ESP grub.cfg under SeaBIOS (i386-pc GRUB).
# Phase A direct -kernel boot is firmware-agnostic either way.
FIRMWARE="${SIGMAOS_E2E_FIRMWARE:-uefi}"
case "$FIRMWARE" in bios|uefi) ;; *) echo "SIGMAOS_E2E_FIRMWARE must be bios or uefi" >&2; exit 2 ;; esac
SOCK="$WORK/serial.sock"
CHARDNV_LOG="$WORK/serial-chardev.log"
QEMU_ERR="$WORK/qemu.err"
DISK="$WORK/installdisk.img"
KERNEL_REL="sigmaos/boot/x86_64/vmlinuz-linux"
INITRD_REL="sigmaos/boot/x86_64/initramfs-linux.img"
ESP_OFF=""

[[ -f "$ISO" ]] || { echo "ISO not found: $ISO" >&2; exit 1; }
mkdir -p "$WORK"
: > "$CHARDNV_LOG"; : > "$QEMU_ERR"
rm -f "$SOCK"

extract_file() {
    local rel="$1" out="$2"
    if command -v xorriso >/dev/null 2>&1; then
        xorriso -osirrox on -indev "$ISO" -extract "/$rel" "$out" >/dev/null
    elif command -v bsdtar >/dev/null 2>&1; then
        bsdtar -xOf "$ISO" "/$rel" > "$out"
    elif command -v 7z >/dev/null 2>&1; then
        7z e -so "$ISO" "$rel" > "$out"
    else
        echo "no ISO extraction tool" >&2; return 1
    fi
}
extract_file "$KERNEL_REL" "$WORK/vmlinuz-linux"
extract_file "$INITRD_REL" "$WORK/initramfs-linux.img"
[[ -s "$WORK/vmlinuz-linux" && -s "$WORK/initramfs-linux.img" ]] || {
    echo "failed to extract kernel/initramfs" >&2; exit 1; }

qemu-img create -f raw "$DISK" 24G >/dev/null

QEMU_ACCEL=()
if [[ -w /dev/kvm ]]; then QEMU_ACCEL=(-enable-kvm -cpu host); fi

OVMF_CODE=""
OVMF_VARS_T=""
for c in /usr/share/OVMF/OVMF_CODE_4M.fd /usr/share/edk2/ovmf/OVMF_CODE_4M.fd \
         /usr/share/OVMF/OVMF_CODE.fd; do
    [[ -f "$c" ]] && OVMF_CODE="$c" && break
done
for v in /usr/share/OVMF/OVMF_VARS_4M.fd /usr/share/edk2/ovmf/OVMF_VARS_4M.fd \
         /usr/share/OVMF/OVMF_VARS.fd; do
    [[ -f "$v" ]] && OVMF_VARS_T="$v" && break
done

echo "[e2e] === Phase A: install to blank disk ==="
qemu-system-x86_64 "${QEMU_ACCEL[@]}" \
    -m 4096 -smp 4 \
    -display none \
    -chardev "socket,id=ser0,path=$SOCK,server=on,wait=off,logfile=$CHARDNV_LOG" \
    -serial chardev:ser0 \
    -monitor none \
    -netdev user,id=n0 -device virtio-net-pci,netdev=n0 \
    -cdrom "$ISO" \
    -kernel "$WORK/vmlinuz-linux" \
    -initrd "$WORK/initramfs-linux.img" \
    -append "archisobasedir=sigmaos archisodevice=${SIGMAOS_QEMU_CDROM_DEV:-/dev/sr0} img_dev=${SIGMAOS_QEMU_CDROM_DEV:-/dev/sr0} console=ttyS0" \
    -drive "file=$DISK,if=virtio,format=raw" \
    -no-reboot 2>"$QEMU_ERR" &
QPID=$!

python3 - "$SOCK" "$WORK/install-serial.log" "$INSTALL_TIMEOUT" "$QPID" "$FIRMWARE" <<'PYEOF'
import socket, sys, time, re, os

sock_path, log_path, timeout = sys.argv[1], sys.argv[2], int(sys.argv[3])
qpid = int(sys.argv[4])
firmware = sys.argv[5]
deadline = time.time() + timeout
buf = b""

def logwrite(data):
    with open(log_path, "ab") as f:
        f.write(data)

def qemu_alive():
    try:
        os.kill(qpid, 0)
        return True
    except OSError:
        return False

def connect():
    for _ in range(600):
        try:
            s = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
            s.connect(sock_path)
            s.settimeout(0.5)
            return s
        except OSError:
            if not qemu_alive():
                raise SystemExit("qemu exited before serial socket was ready")
            time.sleep(0.5)
    raise SystemExit("could not connect to serial socket")

s = connect()
state = "boot"
sudook_since = None
sudo_mark = 0
sent = set()
result = "timeout"

def once(key, data):
    if key not in sent:
        sent.add(key)
        s.sendall(data)

while time.time() < deadline:
    if not qemu_alive():
        result = "qemu-died"
        break
    try:
        chunk = s.recv(65536)
        if chunk:
            buf += chunk
            logwrite(chunk)
        else:
            result = "serial-eof"
            break
    except socket.timeout:
        pass
    except OSError:
        result = "serial-error"
        break
    text = buf.decode("utf-8", "replace")

    if state == "boot":
        # Consume the per-boot password into a shell variable so it is never
        # echoed into this serial log, then validate sudo's password path.
        prompted = re.search(r"[\$#%❯>]\s*(?:\x1b\[[0-9;]*m)*\s*$", text)
        if prompted:
            once("sudo-v", b'LIVE_PASSWORD="$(sigmaos-live-password --quiet)"; printf \'%s\\n\' "$LIVE_PASSWORD" | sudo -S -v >/dev/null 2>&1; SUDO_RC=$?; unset LIVE_PASSWORD; test "$SUDO_RC" -eq 0 && echo SUDO-READY\n')
            state = "sudo"
            sudo_mark = len(text)
    elif state == "sudo":
        newtext = text[sudo_mark:]
        if "SUDO-READY" in newtext:
            state = "sudook"
            sudook_since = time.time()
    elif state == "sudook":
        # sudo -v prints nothing on success; give it a moment then launch.
        if time.time() - sudook_since > 8:
            # DEVICE is positional AND must match --confirm-disk; without the
            # positional arg the installer drops into an interactive prompt.
            # sudo -v above cached credentials, so this sudo won't reprompt.
            once("install", f"sudo env SIGMAOS_FIRMWARE={firmware} SIGMAOS_NONINTERACTIVE=1 sigmaos-install --destructive --confirm-disk /dev/vda /dev/vda\n".encode())
            state = "inst-rootpw"
            pass_since = time.time()
    elif state == "inst-rootpw":
        if "Root password" in text:
            once("rootpw", b"\n")
            state = "inst-user"
    elif state == "inst-user":
        if "Username for daily use" in text:
            once("username", b"\n")
            state = "inst-pw1"
    elif state == "inst-pw1":
        if "assword for sigma" in text:
            once("userpw1", b"test1234\n")
            state = "inst-pw2"
    elif state == "inst-pw2":
        if "onfirm password" in text:
            once("userpw2", b"test1234\n")
            state = "inst-done"
    elif state == "inst-done":
        if "SigmaOS installed on" in text:
            result = "installed"
            break
    if state.startswith("inst-"):
        # pacstrap downloads ~1 GB; on slow links/mirrors this legitimately
        # takes tens of minutes, so the stall limit tracks the outer timeout.
        if pass_since and time.time() - pass_since > timeout - 300:
            result = "install-stalled"
            break
        if "FATAL" in text or "Error:" in text:
            result = "installer-error"
            break
    time.sleep(0.2)

print(f"RESULT={result}")
sys.exit(0 if result == "installed" else 1)
PYEOF
PYRC=$?

sleep 3
if kill -0 "$QPID" 2>/dev/null; then kill "$QPID" 2>/dev/null || true; fi
sleep 2
kill -9 "$QPID" 2>/dev/null || true
wait "$QPID" 2>/dev/null || true

if [[ $PYRC -ne 0 ]]; then
    echo "[e2e] FAIL — install phase did not complete" >&2
    tail -30 "$QEMU_ERR" >&2 || true
    tail -60 "$WORK/install-serial.log" >&2 || true
    exit 1
fi
echo "[e2e] install phase complete — disk now has SigmaOS"

# Sanity: the disk must actually be partitioned now.
if sgdisk -p "$DISK" 2>/dev/null | grep -q "SigmaOS\|EFI\|GPT"; then
    echo "[e2e] disk partition table present"
else
    echo "[e2e] FAIL — disk has no usable partition table" >&2
    exit 1
fi

echo "[e2e] === Phase B: patch ESP grub.cfg for serial, boot installed disk ($FIRMWARE) ==="
# ESP is partition 1 starting at 1 MiB (sgdisk default). Locate it properly.
ESP_START_SECTORS=$(sfdisk -J "$DISK" 2>/dev/null | python3 -c "
import json,sys
d=json.load(sys.stdin)
for p in d['partitiontable']['partitions']:
    if p['type'].lower().startswith('c12a7328') or p.get('name','').upper() in ('EFI','ESP'):
        print(p['start']); break
" 2>/dev/null || true)
if [[ -z "$ESP_START_SECTORS" ]]; then
    ESP_START_SECTORS=2048  # sgdisk default first usable sector
fi
ESP_OFF=$((ESP_START_SECTORS * 512))
echo "[e2e] ESP offset: $ESP_OFF bytes (sector $ESP_START_SECTORS)"

# Pull grub.cfg off the FAT32 ESP, add console=ttyS0 to every linux line,
# and write it back. mtools @@offset addresses a partition inside a disk.
if ! mdir -i "$DISK@@$ESP_OFF" :: 2>/dev/null | grep -qi grub; then
    echo "[e2e] FAIL — could not list ESP via mtools" >&2
    mdir -i "$DISK@@$ESP_OFF" :: >&2 || true
    exit 1
fi
mcopy -o -i "$DISK@@$ESP_OFF" ::grub/grub.cfg "$WORK/grub.cfg" 2>/dev/null || \
mcopy -o -i "$DISK@@$ESP_OFF" ::/grub/grub.cfg "$WORK/grub.cfg"
if [[ ! -s "$WORK/grub.cfg" ]]; then
    echo "[e2e] FAIL — grub.cfg not found on ESP" >&2
    mdir -i -b -s -i "$DISK@@$ESP_OFF" ::/grub >&2 || mdir -i "$DISK@@$ESP_OFF" -s ::/grub >&2 || true
    exit 1
fi
# grub.cfg menuentry bodies are tab-indented — anchor on the first word
# being 'linux' after optional whitespace, not on column 0.
sed -E -i 's/^([[:space:]]*linux[[:space:]][^#]*)$/\1 console=ttyS0/' "$WORK/grub.cfg"
grep -q "console=ttyS0" "$WORK/grub.cfg" || {
    echo "[e2e] FAIL — could not patch grub.cfg" >&2; exit 1; }
mcopy -o -i "$DISK@@$ESP_OFF" "$WORK/grub.cfg" ::grub/grub.cfg
sync

if [[ "$FIRMWARE" == "uefi" ]]; then
# The installer cannot always register an NVRAM boot entry (no efivarfs
# in the live env), so OVMF finds no Boot#### for the disk. Ensure the
# removable-media fallback loader \EFI\BOOT\BOOTX64.EFI exists. The GRUB
# binary's exact path/name varies by grub-install version, so extract the
# whole ESP (it is small — only boot files) and pick any .efi that is not
# already the fallback.
ESP_X="$WORK/esp"
rm -rf "$ESP_X"; mkdir -p "$ESP_X"
if ! mcopy -s -o -i "$DISK@@$ESP_OFF" :: "$ESP_X" 2>/dev/null; then
    echo "[e2e] FAIL — could not extract ESP contents" >&2
    exit 1
fi
find "$ESP_X" -iname '*.efi' | sed "s|$ESP_X/||" | sort >&2
SRC_EFI="$(find "$ESP_X" -ipath '*/EFI/BOOT/*' -prune -o -iname '*.efi' -print | sort | head -1)"
if [[ -z "$SRC_EFI" ]]; then
    echo "[e2e] FAIL — no .efi payload found on ESP" >&2
    exit 1
fi
ESP_REL="${SRC_EFI#$ESP_X/}"
echo "[e2e] ESP payload: $ESP_REL"
mmd -i "$DISK@@$ESP_OFF" ::EFI/BOOT 2>/dev/null || true
mcopy -o -i "$DISK@@$ESP_OFF" "$SRC_EFI" "::EFI/BOOT/BOOTX64.EFI"
sync
echo "[e2e] deployed \\EFI\\BOOT\\BOOTX64.EFI fallback loader"
fi # uefi-only ESP fallback

BOOT_LOG="$WORK/installed-boot.log"
BOOT_SOCK="$WORK/installed-serial.sock"
CHARDNV2_LOG="$WORK/installed-chardev.log"
: > "$BOOT_LOG"; : > "$CHARDNV2_LOG"; rm -f "$BOOT_SOCK"

if [[ "$FIRMWARE" == "uefi" ]]; then
if [[ -z "$OVMF_CODE" || -z "$OVMF_VARS_T" ]]; then
    echo "[e2e] FAIL — OVMF firmware not found" >&2; exit 1
fi
cp "$OVMF_VARS_T" "$WORK/OVMF_VARS.fd"
qemu-system-x86_64 "${QEMU_ACCEL[@]}" \
    -m 4096 -smp 4 \
    -display none \
    -chardev "socket,id=ser1,path=$BOOT_SOCK,server=on,wait=off,logfile=$CHARDNV2_LOG" \
    -serial chardev:ser1 \
    -drive if=pflash,format=raw,readonly=on,file="$OVMF_CODE" \
    -drive if=pflash,format=raw,file="$WORK/OVMF_VARS.fd" \
    -monitor none \
    -netdev user,id=n0 -device virtio-net-pci,netdev=n0 \
    -drive "file=$DISK,if=virtio,format=raw" \
    -no-reboot 2>"$QEMU_ERR" &
else
# BIOS leg: SeaBIOS (default pc machine, no pflash) boots the disk's
# i386-pc GRUB from the MBR via the EF02 BIOS-boot partition; grub.cfg
# on the ESP was patched above with console=ttyS0 exactly like UEFI.
qemu-system-x86_64 "${QEMU_ACCEL[@]}" \
    -m 4096 -smp 4 \
    -display none \
    -chardev "socket,id=ser1,path=$BOOT_SOCK,server=on,wait=off,logfile=$CHARDNV2_LOG" \
    -serial chardev:ser1 \
    -monitor none \
    -netdev user,id=n0 -device virtio-net-pci,netdev=n0 \
    -drive "file=$DISK,if=virtio,format=raw" \
    -no-reboot 2>"$QEMU_ERR" &
fi
QPID=$!

# Interactive Phase B: boot the installed disk, log in on the serial
# console as the user created during install, and verify the system is
# actually usable — pacman database populated, btrfs root, SigmaOS
# tools on PATH. Booting to a login prompt alone does not prove the
# install produced a working system.
python3 - "$BOOT_SOCK" "$BOOT_LOG" "$BOOT_TIMEOUT" "$QPID" <<'PYEOF'
import socket, sys, time, re, os

sock_path, log_path, timeout = sys.argv[1], sys.argv[2], int(sys.argv[3])
qpid = int(sys.argv[4])
deadline = time.time() + timeout
buf = b""

def logwrite(data):
    with open(log_path, "ab") as f:
        f.write(data)

def qemu_alive():
    try:
        os.kill(qpid, 0)
        return True
    except OSError:
        return False

def connect():
    for _ in range(600):
        try:
            s = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
            s.connect(sock_path)
            s.settimeout(0.5)
            return s
        except OSError:
            if not qemu_alive():
                raise SystemExit("qemu exited before serial socket was ready")
            time.sleep(0.5)
    raise SystemExit("could not connect to serial socket")

s = connect()
state = "boot"
marks = {}
checks = {}
order = [
    ("PKGCOUNT", "pacman -Q 2>/dev/null | wc -l"),
    ("FSTYPE",   "findmnt -no FSTYPE /"),
    ("TOOLS",    "for t in sigmaos-update sigmaos-snapshot sigmaos-doctor sigmaos-install sigmaos-rescue sigmaos-menu sigmaos-term sigmaos-calc; do command -v $t || echo MISSING-$t; done"),
    # Default-deny firewall must be enabled with a drop-policy input chain.
    # nft list ruleset needs CAP_NET_ADMIN — run it under sudo.
    ("NFTABLES", "systemctl is-enabled nftables >/dev/null 2>&1 && echo test1234 | sudo -S nft list ruleset 2>/dev/null | grep -q 'policy drop' && echo NFTABLES-OK"),
    # Mirrorlist hygiene: pacman cannot fetch rsync://, ftp:// is plaintext,
    # file:// is host-local — the installed mirrorlist must be http(s)-only
    # with at least one usable mirror (regression: e2e 47647210597).
    ("MIRRORS",  "https=$(grep -cE '^Server = https?://' /etc/pacman.d/mirrorlist); bad=$(grep -cE '^Server = (rsync|ftp|file)://' /etc/pacman.d/mirrorlist || true); echo HTTPS=$https BAD=$bad"),
    ("FAILED",   "systemctl --failed --no-legend --plain 2>/dev/null | wc -l"),
    ("FAILEDNAMES", "systemctl --failed --no-legend --plain 2>/dev/null | awk '{print $1}' | paste -sd, -"),
    # Phase C: snapshot -> mutate -> rollback -> verify (update/recovery milestone).
    # sudo -S feeds the install password; sigmaos-snapshot's inner sudo calls
    # share the tty timestamp, refreshed by its own pre-rollback btrfs snapshot.
    ("SNAP",     "echo test1234 | sudo -S env SIGMAOS_NONINTERACTIVE=1 sigmaos-snapshot create e2e-pre 2>&1 | tail -3"),
    ("MARKER",   "echo e2e-broken | sudo -S tee /etc/sigmaos-e2e-marker >/dev/null && echo MARKER-WRITTEN"),
    ("ROLLBACK", "echo test1234 | sudo -S sigmaos-snapshot rollback $(basename -a /.snapshots/sigmaos_*e2e-pre* | tail -1) --yes 2>&1 | tail -4"),
    ("VERIFY",   "test ! -e /etc/sigmaos-e2e-marker && echo MARKER-GONE || echo MARKER-PRESENT"),
    # Phase D prep: under TCG emulation NM/DHCP can take a while to come up
    # after boot, and the checks above run seconds after login. Wait for
    # real connectivity (DNS resolution of a mirror host) before attempting
    # the upgrade; dump network diagnostics either way for post-mortems.
    ("NETWAIT", "ok=; for i in $(seq 1 90); do getent hosts geo.mirror.pkgbuild.com >/dev/null 2>&1 && { ok=1; break; }; sleep 2; done; echo NETWAIT=$([ -n \"$ok\" ] && echo ok || echo timeout); echo NM=$(systemctl is-active NetworkManager); echo NFT=$(systemctl is-active nftables); echo NFTEN=$(systemctl is-enabled nftables 2>/dev/null); nmcli -t device status 2>/dev/null | head -5; ip -br addr 2>/dev/null | head -5; cat /etc/resolv.conf 2>/dev/null | head -5; echo test1234 | sudo -S nft list ruleset 2>/dev/null | head -30; journalctl -b -u NetworkManager --no-pager 2>/dev/null | tail -8"),
    # Phase D: full-system upgrade must complete cleanly on the installed
    # system (Arch rolling contract — no partial upgrades). UPGRADE_RC is
    # echoed explicitly because the trailing `; echo __NAME__=$?` sees the
    # exit status of the whole compound command, not pacman's.
    ("UPGRADE",  "echo test1234 | sudo -S pacman -Syu --noconfirm >/tmp/e2e-upgrade.log 2>&1; rc=$?; tail -8 /tmp/e2e-upgrade.log; echo UPGRADE_RC=$rc"),
]
idx = 0
result = "timeout"

while time.time() < deadline:
    if not qemu_alive():
        result = "qemu-died"
        break
    try:
        chunk = s.recv(65536)
        if chunk:
            buf += chunk
            logwrite(chunk)
        else:
            result = "serial-eof"
            break
    except socket.timeout:
        pass
    except OSError:
        result = "serial-error"
        break
    text = buf.decode("utf-8", "replace")

    if state == "boot":
        if "login:" in text:
            s.sendall(b"sigma\n")
            state = "user"
            marks["user"] = len(text)
        elif re.search(r'Kernel panic|Failed to mount|Emergency shell|BdsDxe: failed', text):
            result = "boot-failure-marker"
            break
    elif state == "user":
        if "assword" in text[marks.get("user", 0):]:
            s.sendall(b"test1234\n")
            state = "shell"
            marks["shell"] = time.time()
    elif state == "shell":
        prompted = re.search(r"[\$#%❯>]\s*(?:\x1b\[[0-9;]*m)*\s*$", text)
        if prompted or time.time() - marks.get("shell", 0) > 60:
            if idx < len(order):
                name, cmd = order[idx]
                s.sendall(f"{cmd}; echo __{name}__=$?\n".encode())
                marks[f"sent_{name}"] = len(text)
                state = f"check_{name}"
            else:
                result = "verified"
                break
    elif state.startswith("check_"):
        name = state[len("check_"):]
        # The serial console echoes the sent command, which itself contains
        # "__NAME__=$?" — require a digit after '=' so only real output matches.
        matches = list(re.finditer(rf"__{name}__=\d", text))
        if matches:
            pos = matches[-1].start()
            seg = text[marks.get(f"sent_{name}", 0):pos]
            checks[name] = seg
            idx += 1
            state = "shell"
    time.sleep(0.2)

print(f"RESULT={result}")
summary = [f"RESULT={result}"]

def clean(seg):
    # The guest shell emits CSI, OSC (]3008 shell-integration), and stray
    # ESC sequences that can glue onto value lines (e.g. "\x1b\791").
    # Strip every escape form, not just CSI-...-m, before matching values.
    out = []
    for l in seg.splitlines():
        l = re.sub(r'\x1b\].*?(?:\x07|\x1b\\)', '', l)
        l = re.sub(r'\x1b\[[0-9;?]*[ -/]*[@-~]', '', l)
        l = re.sub(r'\x1b[\\^_=>]', '', l)
        out.append(l.replace('\r', '').strip())
    return out

def last_matching(seg, pred):
    vals = [l for l in clean(seg) if pred(l)]
    return vals[-1] if vals else ""

pkgcount = last_matching(checks.get("PKGCOUNT", ""), lambda l: re.fullmatch(r"\d+", l))
fstype   = last_matching(checks.get("FSTYPE", ""), lambda l: re.fullmatch(r"[a-z0-9_]+", l))
toolslines = [l for l in clean(checks.get("TOOLS", ""))
              if l.startswith("/") or l.startswith("MISSING-")]
failedcnt = last_matching(checks.get("FAILED", ""), lambda l: re.fullmatch(r"\d+", l))

summary.append(f"VALUE_PKGCOUNT={pkgcount}")
summary.append(f"VALUE_FSTYPE={fstype}")
summary.append(f"VALUE_TOOLS={';'.join(toolslines)}")
summary.append(f"VALUE_FAILED_UNITS={failedcnt}")
failednames = last_matching(checks.get("FAILEDNAMES", ""), lambda l: l)
summary.append(f"VALUE_FAILED_UNIT_NAMES={failednames}")
for name in ("SNAP", "ROLLBACK", "VERIFY", "NETWAIT", "UPGRADE", "MIRRORS"):
    seg = ";".join(l for l in clean(checks.get(name, "")) if l)
    summary.append(f"VALUE_{name}={seg}")
for line in summary:
    print(line)
# Mirror the summary into the serial log so the bash-side assertions
# can grep it (driver stdout goes to the CI log, not the logfile).
with open(log_path, "a") as f:
    f.write("\n".join(summary) + "\n")
sys.exit(0 if result == "verified" else 1)
PYEOF
PYRC=$?

sleep 2
if kill -0 "$QPID" 2>/dev/null; then kill "$QPID" 2>/dev/null || true; fi
sleep 2
kill -9 "$QPID" 2>/dev/null || true
wait "$QPID" 2>/dev/null || true

if [[ $PYRC -ne 0 ]]; then
    echo "[e2e] FAIL — installed system did not verify" >&2
    tail -30 "$QEMU_ERR" >&2 || true
    tail -80 "$BOOT_LOG" >&2 || true
    exit 1
fi

# Hard verification on the VALUE_* lines the driver appended to the log.
PKGCOUNT="$(grep -oE 'VALUE_PKGCOUNT=[0-9]+' "$BOOT_LOG" | tail -1 | cut -d= -f2)"
FSTYPE="$(grep -oE 'VALUE_FSTYPE=[a-z0-9_]+' "$BOOT_LOG" | tail -1 | cut -d= -f2)"
TOOLS_LINE="$(grep -oE 'VALUE_TOOLS=[^ ]*' "$BOOT_LOG" | tail -1)"
echo "[e2e] installed system: packages=${PKGCOUNT:-?} rootfs=${FSTYPE:-?} tools=${TOOLS_LINE#VALUE_TOOLS=}"

[[ "${PKGCOUNT:-0}" -ge 100 ]] || { echo "[e2e] FAIL — pacman DB has only ${PKGCOUNT:-0} packages" >&2; exit 1; }
[[ "$FSTYPE" == "btrfs" ]] || { echo "[e2e] FAIL — root filesystem is '$FSTYPE', expected btrfs" >&2; exit 1; }
if [[ "$TOOLS_LINE" == *MISSING-* ]]; then
    echo "[e2e] FAIL — SigmaOS tools missing on installed system ($TOOLS_LINE)" >&2; exit 1
fi

# Phase C assertions: snapshot created, rollback restored, marker gone.
SNAP_OUT="$(grep -oE 'VALUE_SNAP=.*' "$BOOT_LOG" | tail -1 | cut -d= -f2-)"
ROLLBACK_OUT="$(grep -oE 'VALUE_ROLLBACK=.*' "$BOOT_LOG" | tail -1 | cut -d= -f2-)"
VERIFY_OUT="$(grep -oE 'VALUE_VERIFY=.*' "$BOOT_LOG" | tail -1 | cut -d= -f2-)"
UPGRADE_OUT="$(grep -oE 'VALUE_UPGRADE=.*' "$BOOT_LOG" | tail -1 | cut -d= -f2-)"
MIRRORS_OUT="$(grep -oE 'VALUE_MIRRORS=.*' "$BOOT_LOG" | tail -1 | cut -d= -f2-)"
NETWAIT_OUT="$(grep -oE 'VALUE_NETWAIT=.*' "$BOOT_LOG" | tail -1 | cut -d= -f2-)"
echo "[e2e] snapshot: ${SNAP_OUT:-?} | rollback: ${ROLLBACK_OUT:-?} | verify: ${VERIFY_OUT:-?} | upgrade: ${UPGRADE_OUT:-?} | mirrors: ${MIRRORS_OUT:-?} | netwait: ${NETWAIT_OUT:-?}"
[[ "$SNAP_OUT" == *"Snapshot created"* ]] || { echo "[e2e] FAIL — snapshot was not created" >&2; exit 1; }
[[ "$ROLLBACK_OUT" == *"Rollback restore complete"* ]] || { echo "[e2e] FAIL — rollback did not complete" >&2; exit 1; }
[[ "$VERIFY_OUT" == *"MARKER-GONE"* ]] || { echo "[e2e] FAIL — post-rollback marker still present ($VERIFY_OUT)" >&2; exit 1; }
# Service-enable regression gate: the installer must leave NetworkManager
# and nftables enabled+active on the installed system (chroot systemctl
# enable silently no-ops on systemd >=256 — see d1534b0).
NM_STATE="$(printf '%s' "$NETWAIT_OUT" | grep -oE 'NM=[a-z]+' | tail -1 | cut -d= -f2)"
# nftables.service is Type=oneshot: it loads the ruleset at boot and exits,
# so is-active legitimately reports "inactive"/"dead" afterwards. The correct
# persistence gate is is-enabled, plus proof the ruleset is actually loaded
# (the NETWAIT dump contains the live `nft list ruleset` output).
NFTEN_STATE="$(printf '%s' "$NETWAIT_OUT" | grep -oE 'NFTEN=[a-z-]+' | tail -1 | cut -d= -f2)"
[[ "$NM_STATE" == "active" ]] || { echo "[e2e] FAIL — NetworkManager is '${NM_STATE:-unknown}' on installed system" >&2; exit 1; }
[[ "$NFTEN_STATE" == "enabled" ]] || { echo "[e2e] FAIL — nftables is '${NFTEN_STATE:-unknown}' (not enabled) on installed system" >&2; exit 1; }
printf '%s' "$NETWAIT_OUT" | grep -q 'policy drop' || { echo "[e2e] FAIL — nftables ruleset not loaded on installed system" >&2; exit 1; }
UPGRADE_RC="$(printf '%s' "$UPGRADE_OUT" | grep -oE 'UPGRADE_RC=[0-9]+' | tail -1 | cut -d= -f2)"
[[ "$UPGRADE_RC" == "0" ]] || { echo "[e2e] FAIL — pacman -Syu exited ${UPGRADE_RC:-unknown}: ${UPGRADE_OUT}" >&2; exit 1; }
MIRROR_HTTPS="$(printf '%s' "$MIRRORS_OUT" | grep -oE 'HTTPS=[0-9]+' | tail -1 | cut -d= -f2)"
MIRROR_BAD="$(printf '%s' "$MIRRORS_OUT" | grep -oE 'BAD=[0-9]+' | tail -1 | cut -d= -f2)"
[[ "${MIRROR_HTTPS:-0}" -ge 1 ]] || { echo "[e2e] FAIL — installed mirrorlist has no http(s) mirrors" >&2; exit 1; }
[[ "${MIRROR_BAD:-0}" == "0" ]] || { echo "[e2e] FAIL — installed mirrorlist has ${MIRROR_BAD} non-http(s) mirrors" >&2; exit 1; }

echo "[e2e] PASS — installed system booted under $FIRMWARE, logged in, verified, snapshot/rollback cycle succeeded, and pacman -Syu completed (btrfs root, ${PKGCOUNT} packages, SigmaOS tools present)"
exit 0
