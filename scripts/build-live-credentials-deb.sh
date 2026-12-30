#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Build the sigmaos-live-credentials .deb from iso/debian-live/packages/.
#
# The payload is the canonical Debian-path copy of the live-session
# credential service (usr/sbin init script, usr/bin reveal tool, systemd
# unit + preset, XFCE autostart entry). It packages what
# config/includes.chroot currently installs verbatim so the overlay
# repository can eventually replace the chroot files.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PKGDIR="${ROOT}/iso/debian-live/packages/sigmaos-live-credentials"
VERSION="${SIGMAOS_LIVE_CREDENTIALS_VERSION:-0.1.0-1}"
OUTPUT="${SIGMAOS_DEB_OUTPUT:-${ROOT}/out/debs}"
ARCH=all

usage() {
    cat <<'EOF'
Usage: build-live-credentials-deb.sh [--version VER] [--output DIR]

Build sigmaos-live-credentials_<ver>_<arch>.deb from the packaged payload
in iso/debian-live/packages/sigmaos-live-credentials.
EOF
}

while [ $# -gt 0 ]; do
    case "$1" in
        --version) VERSION="$2"; shift 2 ;;
        --output) OUTPUT="$2"; shift 2 ;;
        -h|--help) usage; exit 0 ;;
        *) echo "error: unknown argument: $1" >&2; usage >&2; exit 2 ;;
    esac
done

if [ ! -d "$PKGDIR" ]; then
    echo "error: package payload not found: $PKGDIR" >&2
    exit 1
fi
command -v dpkg-deb >/dev/null 2>&1 || {
    echo "error: dpkg-deb not found" >&2
    exit 1
}

STAGE="$(mktemp -d)"
trap 'rm -rf "$STAGE"' EXIT
ROOTDIR="$STAGE/root"
DEBIAN="$ROOTDIR/DEBIAN"
mkdir -p "$DEBIAN" "$OUTPUT"

cat > "$DEBIAN/control" <<EOF
Package: sigmaos-live-credentials
Version: ${VERSION}
Section: utils
Priority: optional
Architecture: ${ARCH}
Maintainer: SigmaOS Maintainers <maintainers@sigmaos.org>
Depends: passwd
Description: Random per-boot live-session credential for SigmaOS Debian
 Provisions a random password for the live user before login services
 start, hands it off through a volatile /run file, and lets the live
 session reveal it exactly once.
EOF

# Payload: copy the packaged tree into the package root.
mkdir -p "$ROOTDIR"
cp -a "$PKGDIR"/. "$ROOTDIR/"

# conffiles: every regular file shipped under /etc is administrator-editable
# configuration (dpkg-deb does not mark /etc files automatically).
if [ -d "$ROOTDIR/etc" ]; then
    find "$ROOTDIR/etc" -type f | sed "s|^${ROOTDIR}||" | LC_ALL=C sort > "$DEBIAN/conffiles"
fi

# changelog.Debian.gz — Debian policy changelog for the overlay package.
{
    printf '%s (%s) trixie-sigmaos; urgency=medium\n\n' "sigmaos-live-credentials" "$VERSION"
    printf '  * Initial SigmaOS overlay packaging.\n\n'
    printf ' -- SigmaOS Contributors <sigmaos@users.noreply.github.com>  %s\n' \
        "$(date -u '+%a, %d %b %Y %H:%M:%S %z')"
} | gzip -9n > "$ROOTDIR/usr/share/doc/sigmaos-live-credentials/changelog.Debian.gz"

# Minimal manpages — clears lintian no-manual-page (bin→man1, sbin→man8).
PKG_DESC="$(sed -n 's/^Description: //p' "$DEBIAN/control" | head -1)"
for _bindir in usr/bin usr/sbin; do
    [ -d "$ROOTDIR/$_bindir" ] || continue
    case "$_bindir" in *sbin*) _mansec=8 ;; *) _mansec=1 ;; esac
    mkdir -p "$ROOTDIR/usr/share/man/man${_mansec}"
    for _bin in "$ROOTDIR/$_bindir"/*; do
        [ -f "$_bin" ] || continue
        _bname="$(basename "$_bin")"
        {
            printf '.TH %s %s\n' "$(echo "$_bname" | tr 'a-z' 'A-Z')" "$_mansec"
            printf '.SH NAME\n%s \\- %s\n' "$_bname" "$PKG_DESC"
            printf '.SH SYNOPSIS\n.B %s\n.RI [ options ]\n' "$_bname"
            printf '.SH DESCRIPTION\n%s\n' "$PKG_DESC"
        } | gzip -9n > "$ROOTDIR/usr/share/man/man${_mansec}/${_bname}.${_mansec}.gz"
    done
done

# Normalize permissions — source-tree umask and generated files can leak
# group/other-writable modes into the .deb (lintian non-standard-*-perm).
find "$ROOTDIR" -type d -exec chmod 755 {} +
find "$ROOTDIR" -type f -exec chmod 644 {} +
find "$ROOTDIR" \( -path '*/bin/*' -o -path '*/sbin/*' \) -type f -exec chmod 755 {} +

dpkg-deb --build -Zxz --root-owner-group "$ROOTDIR" "$OUTPUT/sigmaos-live-credentials_${VERSION}_${ARCH}.deb" >/dev/null

echo "built: $OUTPUT/sigmaos-live-credentials_${VERSION}_${ARCH}.deb"
