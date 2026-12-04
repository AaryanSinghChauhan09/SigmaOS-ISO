#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# package-inventory.sh — generate a package provenance report for the ISO.
#
# Reads iso/archiso/packages.x86_64 and queries the synced pacman database
# for each package's repository, version, license, and description.
#
# Run inside an Arch (or Arch-chroot) environment with pacman databases
# synced (`pacman -Sy`). Use --sync to refresh databases first.
#
# Usage: scripts/package-inventory.sh [--sync] [packages.x86_64]
# Output: TSV on stdout (name, repository, version, license, description).

set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PKG_FILE="$REPO_ROOT/iso/archiso/packages.x86_64"
DO_SYNC=0

while [[ $# -gt 0 ]]; do
    case "$1" in
        --sync) DO_SYNC=1; shift ;;
        -h|--help)
            sed -n '2,15p' "$0"
            exit 0
            ;;
        *) PKG_FILE="$1"; shift ;;
    esac
done

[[ -f "$PKG_FILE" ]] || { echo "package manifest not found: $PKG_FILE" >&2; exit 1; }
command -v pacman >/dev/null 2>&1 || { echo "pacman not found (run in an Arch environment)" >&2; exit 1; }

if [[ $DO_SYNC -eq 1 ]]; then
    pacman -Sy >/dev/null
fi

printf 'name\trepository\tversion\tlicense\tdescription\n'

missing=0
total=0
while IFS= read -r line; do
    # Strip comments and whitespace; skip blanks.
    pkg="${line%%#*}"
    pkg="$(echo "$pkg" | tr -d '[:space:]')"
    [[ -z "$pkg" ]] && continue
    total=$((total + 1))

    info="$(pacman -Si "$pkg" 2>/dev/null || true)"
    provided=""
    if [[ -z "$info" ]]; then
        # The manifest name may be satisfied by another package's Provides
        # (e.g. p7zip -> 7zip). Resolve the provider and report its metadata.
        prov="$(pacman -Ss "^${pkg}$" 2>/dev/null | awk 'NR==1{split($1,a,"/"); print a[2]}' || true)"
        if [[ -n "$prov" && "$prov" != "$pkg" ]]; then
            info="$(pacman -Si "$prov" 2>/dev/null || true)"
            provided="$prov"
        fi
    fi
    if [[ -z "$info" ]]; then
        printf '%s\t%s\t%s\t%s\t%s\n' "$pkg" "MISSING" "-" "-" "not found in synced pacman db"
        missing=$((missing + 1))
        continue
    fi

    field() { awk -v k="$1" '{n=$1; gsub(/[ \t]/,"",n); if(n==k){v=$0; sub(/^[^:]*:[ \t]*/,"",v); gsub(/[ \t]+$/,"",v); print v; exit}}' <<<"$info"; }
    repo="$(field Repository)"
    ver="$(field Version)"
    lic="$(field Licenses)"
    desc="$(field Description)"
    # Collapse tabs/newlines in description for TSV safety.
    desc="$(printf '%s' "$desc" | tr '\t\n' '  ')"
    [[ -n "$provided" ]] && desc="$desc (provided by $provided)"
    printf '%s\t%s\t%s\t%s\t%s\n' "$pkg" "${repo:--}" "${ver:--}" "${lic:--}" "$desc"
done < "$PKG_FILE"

echo "# total=$total missing=$missing file=$PKG_FILE" >&2
[[ $missing -eq 0 ]]
