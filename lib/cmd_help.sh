#!/usr/bin/env bash
# ==============================================================================
# AAPP Command: `help` (P-27, P-118)
#
# Transitional bash shim delegating to AAPP::Runner::Help.
# ==============================================================================

AAPP_BASE="${AAPP_BASE:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." 2>/dev/null && pwd)}"
AAPP_LIB="${AAPP_LIB:-$AAPP_BASE/lib}"

perl -CSA -I"$AAPP_LIB" -MAAPP::Runner -e 'AAPP::Runner::run(@ARGV)' -- "help" "$@"
exit $?
