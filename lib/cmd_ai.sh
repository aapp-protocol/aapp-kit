#!/usr/bin/env bash
# ==============================================================================
# AAPP Command: `ai` (transitional shim until P-122)
#
# `aapp ai` runs in Perl (lib/AAPP/Runner/Ai.pm). This file hands a sourced or
# direct call to the Perl module.
# ==============================================================================

_AAPP_AI_LIB="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

cmd_ai() {
    perl -CSA -I"$_AAPP_AI_LIB" -MAAPP::Runner -e 'AAPP::Runner::run(@ARGV)' -- ai "$@"
}

if [ "${BASH_SOURCE[0]}" = "$0" ]; then
    cmd_ai "$@"
else
    cmd_ai "$@" || exit $?
fi
