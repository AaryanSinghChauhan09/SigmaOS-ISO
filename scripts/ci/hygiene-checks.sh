#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# hygiene-checks.sh — image profile and security guards.
# Runs on ubuntu-latest in repository-hygiene.yml; pure grep/test, no root.
set -euo pipefail
cd "$(dirname "$0")/../.."

fail=0
check() { # check <description> <command...>
    local desc="$1"; shift
    if "$@" >/dev/null 2>&1; then
        echo "  ok   $desc"
    else
        echo "  FAIL $desc"
        fail=1
    fi
}

echo "== SigmaOS-ISO hygiene checks =="

# Debian live media must replace the shared account password at boot.
check "Debian live account gets a random per-boot credential" \
    bash -c 'grep -q "passwd -l" iso/debian-live/config/includes.chroot/usr/local/sbin/sigmaos-init-live-credentials && grep -q "chpasswd" iso/debian-live/config/includes.chroot/usr/local/sbin/sigmaos-init-live-credentials && grep -q "/dev/urandom" iso/debian-live/config/includes.chroot/usr/local/sbin/sigmaos-init-live-credentials'
check "Debian desktop reveals credential through one-time handoff" \
    bash -c 'grep -q "mv -T" iso/debian-live/config/includes.chroot/usr/local/bin/sigmaos-live-password && grep -q "sigmaos-live-password" iso/debian-live/config/includes.chroot/etc/xdg/autostart/sigmaos-live-credential.desktop'
check "Debian credential and QEMU scripts parse" \
    bash -c 'sh -n iso/debian-live/config/includes.chroot/usr/local/sbin/sigmaos-init-live-credentials iso/debian-live/config/includes.chroot/usr/local/bin/sigmaos-live-password && bash -n scripts/ci/qemu_debian_live_boot.sh'
check "Debian live image-content verifier parses" \
    bash -n scripts/ci/verify_debian_live_contents.sh
check "Debian installer preseed verifier parses" \
    bash -n scripts/ci/verify_debian_installer_preseed.sh
check "Debian extras service ships and is enabled" \
    bash -c 'test -f iso/debian-live/config/includes.chroot/usr/local/lib/systemd/system/sigmaos-debian-extras.service && test -L iso/debian-live/config/includes.chroot/etc/systemd/system/multi-user.target.wants/sigmaos-debian-extras.service'
check "Debian unattended-upgrades covers SigmaOS security suite" \
    bash -c 'grep -q "origin=SigmaOS,codename=trixie-sigmaos-security" iso/debian-live/config/includes.chroot/etc/apt/apt.conf.d/50sigmaos-unattended-upgrades'
check "Debian preseed creates sigmaos user without preseeded password" \
    bash -c 'grep -q "passwd/username string sigmaos" iso/debian-live/config/includes.installer/preseed.cfg && ! grep -qE "passwd/user-password" iso/debian-live/config/includes.installer/preseed.cfg'

# 1. AUR/package-build helpers must not bypass pacman's user-review prompts.
check "no makepkg --noconfirm in shipped helpers" \
    bash -c '! rg -n "makepkg[^#]*--noconfirm" iso/archiso/airootfs/usr/local/bin/ >/dev/null'

# 2. Live credentials are locked in the image and provisioned per boot.
check "no password hash for liveuser in image" \
    bash -c 'grep -Eq "^liveuser:!:" iso/archiso/airootfs/etc/shadow'
check "README does not publish a shared live password" \
    bash -c '! grep -Fq "**password:** \`sigmaos\`" README.md'
check "live credential service enabled" \
    test -L iso/archiso/airootfs/etc/systemd/system/multi-user.target.wants/sigmaos-live-credentials.service
check "serial console autologin is limited to the live account" \
    bash -c 'grep -q -- "--autologin liveuser" iso/archiso/airootfs/etc/systemd/system/serial-getty@ttyS0.service.d/autologin.conf'
check "live credential generator uses a random source and chpasswd" \
    bash -c 'grep -q "openssl rand -hex" iso/archiso/airootfs/usr/local/bin/sigmaos-init-live-credentials && grep -q chpasswd iso/archiso/airootfs/usr/local/bin/sigmaos-init-live-credentials'
check "live credential directory is private to liveuser" \
    bash -c 'grep -q '\''install -d -o "$user" -g "$user" -m 0700'\'' iso/archiso/airootfs/usr/local/bin/sigmaos-init-live-credentials'
check "live credential handoff is owner-only and atomically one-time" \
    bash -c 'grep -q "chmod 0600" iso/archiso/airootfs/usr/local/bin/sigmaos-init-live-credentials && grep -q "mv -T -- \"\$password_file\" \"\$claimed_file\"" iso/archiso/airootfs/usr/local/bin/sigmaos-live-password && grep -q "rm -f -- \"\$claimed_file\"" iso/archiso/airootfs/usr/local/bin/sigmaos-live-password'
check "live welcome consumes the one-time password" \
    bash -c 'grep -q sigmaos-live-password iso/archiso/airootfs/usr/local/bin/sigmaos-welcome'

# 3. Interactive sudo remains password-required.
check "sudoers has no NOPASSWD rules" \
    bash -c '! rg -n "NOPASSWD" iso/archiso/airootfs/etc/ >/dev/null'

# 4. ssh password authentication is disabled in the live image.
check "live SSH password authentication disabled" \
    bash -c 'grep -q "^PasswordAuthentication no$" iso/archiso/airootfs/etc/ssh/sshd_config.d/10-sigmaos-live.conf'

# 5. pacman.conf must not pin or ignore packages silently.
check "no HoldPkg/IgnorePkg in pacman.conf files" \
    bash -c '! rg -n "^(HoldPkg|IgnorePkg)" iso/archiso/ >/dev/null'

# 6. Default-deny inbound firewall config must ship.
check "nftables.conf present with input policy drop" \
    bash -c 'grep -q "policy drop" iso/archiso/airootfs/etc/nftables.conf'

# 7. Canonical installer must exist and be executable.
check "canonical sigmaos-install present" \
    test -x iso/archiso/airootfs/usr/local/bin/sigmaos-install

# 8. Package manifest must be non-empty.
check "packages.x86_64 non-empty" \
    bash -c 'grep -qv "^#" iso/archiso/packages.x86_64 && grep -vq "^[[:space:]]*$" iso/archiso/packages.x86_64'

# 8b. Swappable-component registry: single source of truth for installer
# env-var validation and generated wiki docs; profile copy and live-image
# copy must stay identical.
check "swappable.toml present in profile and live image" \
    bash -c 'test -s iso/archiso/swappable.toml && test -s iso/archiso/airootfs/usr/share/sigmaos/swappable.toml'
check "swappable.toml profile and airootfs copies identical" \
    bash -c 'cmp -s iso/archiso/swappable.toml iso/archiso/airootfs/usr/share/sigmaos/swappable.toml'
check "swappable.toml covers installer choice env vars" \
    bash -c 'for v in SESSION BOOTLOADER KERNEL SHELL THEME DM ENCRYPT; do grep -q "SIGMAOS_$v" iso/archiso/swappable.toml || exit 1; done'
check "installer validates env overrides before disk work" \
    bash -c 'grep -q "validate_env_overrides" iso/archiso/airootfs/usr/local/bin/sigmaos-install'
# 8c. wiki/Swappable-Components.md must be regenerable from the registry.
check "wiki/Swappable-Components.md matches swappable.toml" \
    bash -c 'tmp=$(mktemp); bash scripts/gen-swappable-docs.sh "$tmp" >/dev/null && cmp -s "$tmp" wiki/Swappable-Components.md; rm -f "$tmp"'
# 9. Quarantined trees must stay marked.
check "installer/README.md marks tree experimental" \
    bash -c 'grep -qi "experimental" installer/README.md'
check "iso_root/README.md marks tree legacy" \
    bash -c 'grep -qi "legacy" iso_root/README.md'

exit "$fail"
