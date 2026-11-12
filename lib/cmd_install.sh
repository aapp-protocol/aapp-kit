#!/usr/bin/env bash
# lib/cmd_install.sh: transitional shim (P-121) until P-122 removes lib/*.sh. `aapp install` runs in
# Perl (AAPP::Runner::Install); an older kit's `upgrade` sources this file from the new clone.
_aapp_shim_lib="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
exec perl -CSA -I"$_aapp_shim_lib" -MAAPP::Runner -e 'AAPP::Runner::run(@ARGV)' -- install "$@"
