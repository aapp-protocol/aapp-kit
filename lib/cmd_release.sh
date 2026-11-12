#!/usr/bin/env bash
# lib/cmd_release.sh: transitional shim (P-121) until P-122 removes lib/*.sh. `aapp release` runs in
# Perl (AAPP::Runner::Release).
_aapp_shim_lib="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
exec perl -CSA -I"$_aapp_shim_lib" -MAAPP::Runner -e 'AAPP::Runner::run(@ARGV)' -- release "$@"
