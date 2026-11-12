#!/usr/bin/env bash
# lib/cmd_develop.sh: transitional shim (P-121) until P-122 removes lib/*.sh. `aapp develop` runs in
# Perl (AAPP::Runner::Develop).
_aapp_shim_lib="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
exec perl -CSA -I"$_aapp_shim_lib" -MAAPP::Runner -e 'AAPP::Runner::run(@ARGV)' -- develop "$@"
