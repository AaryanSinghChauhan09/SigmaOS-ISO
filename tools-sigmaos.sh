#!/usr/bin/env bash
# tools-sigmaos.sh — SigmaOS-ISO developer utility
#
# Usage: bash tools-sigmaos.sh <subcommand>
#
# Subcommands:
#   deps        List the 7 Rust component repositories that this ISO depends on
#   help        Show this help message

set -euo pipefail

SIGMAOS_ORG="https://github.com/AaryanSinghChauhan09"

# The 7 Rust component repos consumed by this ISO.
RUST_COMPONENTS=(
  "SigmaOS-update-system"
  "SigmaOS-config-system"
  "SigmaOS-security-hardening"
  "SigmaOS-build-system"
  "SigmaOS-recovery-system"
  "SigmaOS-arch-system-optimizer"
  "SigmaOS-doctor"
)

usage() {
  grep '^#' "$0" | grep -v '#!/' | sed 's/^# \{0,1\}//'
}

cmd_deps() {
  echo "SigmaOS-ISO Rust component dependencies:"
  echo ""
  for repo in "${RUST_COMPONENTS[@]}"; do
    echo "  ${SIGMAOS_ORG}/${repo}"
  done
  echo ""
  echo "Total: ${#RUST_COMPONENTS[@]} repositories"
  echo "Note: These repos are managed separately (Part 2)."
}

case "${1:-help}" in
  deps)
    cmd_deps
    ;;
  help|--help|-h)
    usage
    ;;
  *)
    echo "Unknown subcommand: $1" >&2
    echo "Run: bash tools-sigmaos.sh help" >&2
    exit 1
    ;;
esac
