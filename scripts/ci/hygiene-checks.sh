#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# hygiene-checks.sh — repo guards for the Arch-derivative contract.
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

# 1. AUR/package-build helpers must not bypass pacman's user-review prompts.
check "no makepkg --noconfirm in shipped helpers" \
    bash -c '! rg -n "makepkg[^#]*--noconfirm" iso/archiso/airootfs/usr/local/bin/ >/dev/null'

# 2. No passwordless sudo anywhere in the image tree.
check "no NOPASSWD sudoers rules" \
    bash -c '! rg -n "NOPASSWD" iso/archiso/airootfs/etc/ >/dev/null'

# 3. pacman.conf must not pin or ignore packages silently.
check "no HoldPkg/IgnorePkg in pacman.conf files" \
    bash -c '! rg -n "^(HoldPkg|IgnorePkg)" iso/archiso/ >/dev/null'

# 4. Default-deny inbound firewall config must ship.
check "nftables.conf present with input policy drop" \
    bash -c 'grep -q "policy drop" iso/archiso/airootfs/etc/nftables.conf'

# 5. Canonical installer must exist and be executable.
check "canonical sigmaos-install present" \
    test -x iso/archiso/airootfs/usr/local/bin/sigmaos-install

# 6. Package manifest must be non-empty.
check "packages.x86_64 non-empty" \
    bash -c 'grep -qv "^#" iso/archiso/packages.x86_64 && grep -vq "^[[:space:]]*$" iso/archiso/packages.x86_64'

# 7. Quarantined trees must stay marked.
check "installer/README.md marks tree experimental" \
    bash -c 'grep -qi "experimental" installer/README.md'
check "iso_root/README.md marks tree legacy" \
    bash -c 'grep -qi "legacy" iso_root/README.md'

exit "$fail"
