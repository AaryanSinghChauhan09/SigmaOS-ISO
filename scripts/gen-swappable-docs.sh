#!/usr/bin/env bash
# gen-swappable-docs.sh — Generate wiki/Swappable-Components.md from
# iso/archiso/swappable.toml.
#
# Usage: bash scripts/gen-swappable-docs.sh [output-file]
# Run from the repository root. Defaults to wiki/Swappable-Components.md.

set -euo pipefail

SWAPPABLE_TOML="iso/archiso/swappable.toml"
OUTPUT="${1:-wiki/Swappable-Components.md}"

if [[ ! -f "$SWAPPABLE_TOML" ]]; then
  echo "ERROR: $SWAPPABLE_TOML not found. Run from the repository root." >&2
  exit 1
fi

python3 - "$SWAPPABLE_TOML" "$OUTPUT" <<'PY'
import sys
import tomllib

src, out = sys.argv[1], sys.argv[2]
with open(src, "rb") as f:
    data = tomllib.load(f)

lines = [
    "# Swappable Components",
    "",
    "> These overrides apply to `sigmaos-install` on the **Arch track**. The",
    "> Debian track configures installs through the d-i preseed",
    "> (`iso/debian-live/config/includes.installer/preseed.cfg`) — see",
    "> [Installer](Installer.md).",
    "",
    "SigmaOS-ISO supports run-time substitution of several subsystems via",
    "environment variables. Set the variable before invoking `sigmaos-install`",
    "to override the default.",
    "",
    "| Subsystem | Env Var | Default | Valid Values | Description |",
    "|-----------|---------|---------|--------------|-------------|",
]
for c in data.get("component", []):
    lines.append(
        "| {subsystem} | `{env_var}` | `{default}` | {valid_values} | {description} |".format(
            subsystem=c["subsystem"],
            env_var=c["env_var"],
            default=c["default"],
            valid_values=c["valid_values"],
            description=c["description"],
        )
    )

with open(out, "w") as f:
    f.write("\n".join(lines) + "\n")
PY

echo "Written: $OUTPUT"
