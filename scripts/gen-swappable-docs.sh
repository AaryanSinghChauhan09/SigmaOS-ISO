#!/usr/bin/env bash
# gen-swappable-docs.sh — Generate wiki/Swappable-Components.md from
# iso/archiso/swappable.toml.
#
# Usage: bash scripts/gen-swappable-docs.sh
# Run from the repository root.

set -euo pipefail

SWAPPABLE_TOML="iso/archiso/swappable.toml"
OUTPUT="wiki/Swappable-Components.md"

if [[ ! -f "$SWAPPABLE_TOML" ]]; then
  echo "ERROR: $SWAPPABLE_TOML not found. Run from the repository root." >&2
  exit 1

fi

mkdir -p wiki

# Parse the TOML file with awk and emit a Markdown table.
# We collect fields for each [[component]] block, then flush on the next
# [[component]] header or end of file.
awk '
BEGIN {
  print "# Swappable Components"
  print ""
  print "SigmaOS-ISO supports run-time substitution of several subsystems via"
  print "environment variables. Set the variable before invoking `sigmaos-install`"
  print "to override the default."
  print ""
  print "| Subsystem | Env Var | Default | Valid Values | Description |"
  print "|-----------|---------|---------|--------------|-------------|"
  subsystem = ""; env_var = ""; default = ""; valid_values = ""; description = ""
}

function flush() {
  if (subsystem != "") {
    printf "| %s | `%s` | `%s` | %s | %s |\n",
      subsystem, env_var, default, valid_values, description
  }
}

/^\[\[component\]\]/ { flush(); subsystem = ""; env_var = ""; default = ""; valid_values = ""; description = ""; next }
/^subsystem/ { gsub(/subsystem[[:space:]]*=[[:space:]]*"|"/, ""); subsystem = $0; next }
/^env_var/   { gsub(/env_var[[:space:]]*=[[:space:]]*"|"/, ""); env_var = $0; next }
/^default/   { gsub(/default[[:space:]]*=[[:space:]]*"|"/, ""); default = $0; next }
/^valid_values/ { gsub(/valid_values[[:space:]]*=[[:space:]]*"|"/, ""); valid_values = $0; next }
/^description/  { gsub(/description[[:space:]]*=[[:space:]]*"|"/, ""); description = $0; next }

END { flush() }
' "$SWAPPABLE_TOML" > "$OUTPUT"

echo "Written: $OUTPUT"
