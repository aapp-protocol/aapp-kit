#!/usr/bin/env bash
# lib/cmd_pause.sh: transitional shim (P-121) until P-122 removes lib/*.sh. `aapp pause` and its words
# `status` and `resume` run in Perl (AAPP::Runner::Pause); a leading `pause` argument is the verb.
_aapp_shim_lib="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
[ "${1:-}" = pause ] && shift
exec perl -CSA -I"$_aapp_shim_lib" -MAAPP::Runner -e 'AAPP::Runner::run(@ARGV)' -- pause "$@"
