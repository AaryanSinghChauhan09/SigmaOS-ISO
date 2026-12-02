#!/usr/bin/env bash
# qemu_desktop_render.sh — graphical-session smoke test for a SigmaOS
# archiso image.
#
# The serial-console boot test proves systemd reaches userspace, but a
# live ISO can still "not work at all" if the graphical session fails:
# autologin -> compositor never renders, leaving a dead VT. This test
# boots the REAL firmware path (syslinux/GRUB -> kernel), attaches a
# bochs-display PCI GPU, waits for multi-user, gives the tty1
# autologin -> session chain time to start, then takes a QEMU
# screendump and requires a non-uniform frame — i.e. actual pixels,
# not a black screen.
#
# Requires: qemu-system-x86_64, xorriso not needed (boots ISO directly),
# python3 (monitor socket + PPM analysis).
#
# Usage: qemu_desktop_render.sh <path-to.iso> [work-dir] [timeout-sec]
set -uo pipefail

ISO="${1:?usage: qemu_desktop_render.sh <iso> [workdir] [timeout]}"
WORK="${2:-$(mktemp -d /tmp/sigmaos-vdesk-XXXXXX)}"
TIMEOUT="${3:-900}"
LOG="$WORK/serial.log"
MON="$WORK/mon.sock"
SHOT="$WORK/screen.ppm"
mkdir -p "$WORK"
: > "$LOG"
rm -f "$MON" "$SHOT"

[[ -f "$ISO" ]] || { echo "vdesk: ISO not found: $ISO" >&2; exit 1; }

QEMU_ACCEL=()
if [[ -w /dev/kvm ]]; then
    QEMU_ACCEL=(-enable-kvm -cpu host)
fi

echo "[vdesk] booting $ISO via firmware path (bochs-display)"
# -vga none: QEMU's default std VGA is itself a bochs-drm device, so adding
# -device bochs-display would create TWO GPUs and make the screendump target
# ambiguous. One GPU = one console surface.
qemu-system-x86_64 "${QEMU_ACCEL[@]}" \
    -m 3072 -smp 2 \
    -display none \
    -vga none \
    -serial "file:$LOG" \
    -monitor "unix:$MON,server=on,wait=off" \
    -device bochs-display \
    -drive "file=$ISO,media=cdrom,readonly=on" \
    -boot d \
    -no-reboot &
QPID=$!

# Post-sysinit markers — same rationale as qemu_iso_boot.sh: bare
# 'Reached target' matches early units and would pass on a hung boot.
MARKERS=(
    'Reached target Multi-User System'
    'Reached target Graphical'
    'login:'
)

FOUND=""
ELAPSED=0
while (( ELAPSED < TIMEOUT )); do
    if ! kill -0 "$QPID" 2>/dev/null; then
        echo "[vdesk] QEMU exited early" >&2
        break
    fi
    for m in "${MARKERS[@]}"; do
        if grep -qF "$m" "$LOG" 2>/dev/null; then
            FOUND="$m"
            break 2
        fi
    done
    if grep -qE 'Kernel panic|Failed to mount|Emergency shell' "$LOG" 2>/dev/null; then
        echo "[vdesk] boot failure detected in log" >&2
        break
    fi
    if (( ELAPSED >= 480 )) && tail -30 "$LOG" 2>/dev/null | grep -q 'start job is running'; then
        echo "[vdesk] boot hang detected after ${ELAPSED}s" >&2
        break
    fi
    sleep 5
    ELAPSED=$((ELAPSED + 5))
done

if [[ -z "$FOUND" ]]; then
    echo "[vdesk] FAIL — no userspace marker within ${TIMEOUT}s" >&2
    tail -40 "$LOG" >&2 || true
    kill "$QPID" 2>/dev/null || true
    wait "$QPID" 2>/dev/null || true
    exit 1
fi
echo "[vdesk] userspace reached (marker: '$FOUND') at ~${ELAPSED}s"

# tty1 autologin -> .bash_profile -> compositor needs time to spawn and
# paint the first frame. On TCG (no KVM) this is slow, and the compositor
# may show a solid background color before wallpaper/panel clients paint —
# a uniform frame that is NOT a failure. Poll screendumps until the frame
# is non-uniform or the settle budget runs out.
SETTLE="${SIGMAOS_VDESK_SETTLE:-240}"
POLL="${SIGMAOS_VDESK_POLL:-20}"

screendump() {
python3 - "$MON" "$SHOT" <<'PYEOF'
import socket, sys, time
mon, shot = sys.argv[1], sys.argv[2]
s = None
for _ in range(150):
    try:
        s = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
        s.connect(mon)
        break
    except OSError:
        time.sleep(0.2)
if s is None:
    sys.exit("monitor socket unavailable")
s.settimeout(5)
def drain():
    try:
        while s.recv(65536):
            pass
    except socket.timeout:
        pass
drain()
s.sendall(f"screendump {shot}\n".encode())
time.sleep(2)
drain()
s.close()
PYEOF
}

# Exits 0 when the frame has rendered content (non-uniform), 1 when it
# is still a blank/solid frame.
frame_renders() {
python3 - "$SHOT" <<'PYEOF'
import sys, collections
path = sys.argv[1]
with open(path, 'rb') as f:
    magic = f.readline().strip()
    if magic != b'P6':
        sys.exit(f"not a P6 ppm: {magic!r}")
    line = f.readline()
    while line.startswith(b'#'):
        line = f.readline()
    w, h = map(int, line.split())
    f.readline()  # maxval
    data = f.read()
colors = collections.Counter()
step = max(1, len(data) // 3 // 20000)
for i in range(0, len(data) - 2, 3 * step):
    colors[data[i:i+3]] += 1
uniq = len(colors)
total = sum(colors.values())
dominant = (colors.most_common(1)[0][1] / total) if total else 1.0
print(f"[vdesk] frame {w}x{h}: {uniq} sampled colors, dominant={dominant:.1%}")
if uniq < 8 or dominant > 0.98:
    sys.exit("uniform frame")
PYEOF
}

echo "[vdesk] polling screendump for rendered frame (up to ${SETTLE}s)"
ELAPSED=0
PASS=0
while (( ELAPSED < SETTLE )); do
    if ! kill -0 "$QPID" 2>/dev/null; then
        echo "[vdesk] QEMU exited during settle" >&2
        break
    fi
    if screendump && [[ -s "$SHOT" ]] && frame_renders; then
        PASS=1
        break
    fi
    sleep "$POLL"
    ELAPSED=$((ELAPSED + POLL))
done

kill "$QPID" 2>/dev/null || true
wait "$QPID" 2>/dev/null || true

if (( PASS )); then
    echo "[vdesk] PASS — graphical session rendered pixels"
    exit 0
fi
echo "[vdesk] FAIL — no non-uniform frame within ${SETTLE}s" >&2
exit 1
