#!/usr/bin/env bash
# lib/cmd_init.sh: transitional shim (P-121) until P-122 removes lib/*.sh. `aapp init` runs in Perl
# (AAPP::Runner::Init); this file stays because older kits look for it.
_aapp_shim_lib="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
exec perl -CSA -I"$_aapp_shim_lib" -MAAPP::Runner -e 'AAPP::Runner::run(@ARGV)' -- init "$@"
