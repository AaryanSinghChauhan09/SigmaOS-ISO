#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Verify scripts/build-live-credentials-deb.sh produces a valid .deb with
# the expected Debian paths and enabled systemd unit.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

"${ROOT}/scripts/build-live-credentials-deb.sh" \
    --version "0.1.0-1" --output "$WORK" >/dev/null

DEB="$WORK/sigmaos-live-credentials_0.1.0-1_all.deb"
[ -f "$DEB" ] || { echo "FAIL: missing $DEB" >&2; exit 1; }

check_field() {
    local want="$1" got
    got="$(dpkg-deb --field "$DEB" "$2")"
    [ "$got" = "$want" ] || { echo "FAIL: $2: want '$want' got '$got'" >&2; exit 1; }
}

check_field "sigmaos-live-credentials" Package
check_field "0.1.0-1" Version
check_field "all" Architecture
check_field "passwd" Depends

dpkg-deb -x "$DEB" "$WORK/root"

for f in \
    usr/sbin/sigmaos-init-live-credentials \
    usr/bin/sigmaos-live-password \
    usr/lib/systemd/system/sigmaos-live-credentials.service \
    usr/lib/systemd/system-preset/50-sigmaos.preset \
    etc/xdg/autostart/sigmaos-live-credential.desktop \
    usr/share/doc/sigmaos-live-credentials/copyright \
    usr/share/doc/sigmaos-live-credentials/changelog.Debian.gz; do
    [ -f "$WORK/root/$f" ] || { echo "FAIL: missing payload $f" >&2; exit 1; }
done

# No legacy /usr/local paths inside the package.
if find "$WORK/root" -path '*/usr/local/*' | grep -q .; then
    echo "FAIL: package contains /usr/local paths" >&2
    find "$WORK/root" -path '*/usr/local/*' >&2
    exit 1
fi

# Unit must reference the packaged /usr/sbin path and preset must enable it.
grep -q '^ExecStart=/usr/sbin/sigmaos-init-live-credentials$' \
    "$WORK/root/usr/lib/systemd/system/sigmaos-live-credentials.service" \
    || { echo "FAIL: unit ExecStart path" >&2; exit 1; }
grep -q 'enable sigmaos-live-credentials.service' \
    "$WORK/root/usr/lib/systemd/system-preset/50-sigmaos.preset" \
    || { echo "FAIL: preset does not enable unit" >&2; exit 1; }
grep -q '/usr/bin/sigmaos-live-password' \
    "$WORK/root/etc/xdg/autostart/sigmaos-live-credential.desktop" \
    || { echo "FAIL: autostart path" >&2; exit 1; }

sh -n "$WORK/root/usr/sbin/sigmaos-init-live-credentials"
sh -n "$WORK/root/usr/bin/sigmaos-live-password"

echo "PASS: sigmaos-live-credentials .deb builds with Debian paths and enabled unit"
