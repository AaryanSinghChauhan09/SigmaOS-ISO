#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# gen-swappable-docs.sh — generate wiki/Swappable-Components.md from
# iso/archiso/swappable.toml so the installer registry and the documentation
# share one source of truth. Usage: scripts/gen-swappable-docs.sh [output]
# (default output: wiki/Swappable-Components.md relative to the repo root).
set -euo pipefail
here="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
root="$(cd -- "$here/.." && pwd)"
registry="${SIGMAOS_SWAPPTABLE:-$root/iso/archiso/swappable.toml}"
out="${1:-$root/wiki/Swappable-Components.md}"
[ -r "$registry" ] || { echo "gen-swappable-docs: registry not readable: $registry" >&2; exit 1; }
mkdir -p "$(dirname -- "$out")"
{
  echo "# Swappable installer components"
  echo
  echo "Generated from \`iso/archiso/swappable.toml\` by"
  echo "\`scripts/gen-swappable-docs.sh\` — the same registry \`sigmaos-install\`"
  echo "reads to validate \`SIGMAOS_*\` environment overrides. Edit the TOML,"
  echo "never this page; regenerate with \`scripts/gen-swappable-docs.sh\`."
  echo
  echo "| Subsystem | Environment variable | Default | Valid values | Description |"
  echo "|---|---|---|---|---|"
  awk '
    function flush() {
      if (subsys != "")
        printf "| %s | `%s` | `%s` | %s | %s |\n", subsys, ev, dflt, valid_disp, desc
    }
    /^\[\[component\]\]/ { flush(); subsys = ev = dflt = valid_disp = desc = ""; next }
    /^[[:space:]]*subsystem[[:space:]]*=/ { s = $0; sub(/^[^=]*=/, "", s); gsub(/["[:space:]]/, "", s); subsys = s }
    /^[[:space:]]*env_var[[:space:]]*=/ { s = $0; sub(/^[^=]*=/, "", s); gsub(/["[:space:]]/, "", s); ev = s }
    /^[[:space:]]*default[[:space:]]*=/ { s = $0; sub(/^[^=]*=/, "", s); gsub(/["[:space:]]/, "", s); dflt = s }
    /^[[:space:]]*valid[[:space:]]*=/ {
      s = $0; sub(/^[^=]*=/, "", s)
      gsub(/,/, " ", s); gsub(/[][" \t]+/, " ", s)
      sub(/^ /, "", s); sub(/ $/, "", s)
      valid_disp = s
      n = split(s, parts, " ")
      for (i = 1; i <= n; i++) valid_disp_pretty = (i == 1 ? "`" parts[i] "`" : valid_disp_pretty ", `" parts[i] "`")
      valid_disp = valid_disp_pretty; valid_disp_pretty = ""
    }
    /^[[:space:]]*description[[:space:]]*=/ { s = $0; sub(/^[^=]*=/, "", s); gsub(/^["[:space:]]+|["[:space:]]+$/, "", s); desc = s }
    END { flush() }
  ' "$registry"
  echo
  echo "Free-form overrides (not enumerated): \`SIGMAOS_LOCALE\`,"
  echo "\`SIGMAOS_KEYMAP\`, \`SIGMAOS_TIMEZONE\`, \`SIGMAOS_LUKS_PASSPHRASE\`,"
  echo "and \`SIGMAOS_NONINTERACTIVE=1\`. See [Installer](Installer.md) for the"
  echo "full flag and environment reference."
} > "$out"
echo "gen-swappable-docs: wrote $out"
