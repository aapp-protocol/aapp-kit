#!/usr/bin/env bash
# lib/cmd_hook.sh: transitional shim (P-121) until P-122 removes lib/*.sh. The hook and plugin verbs run
# in Perl (AAPP::Hook); the first argument is the verb, hooks when none.
_aapp_shim_lib="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
[ $# -gt 0 ] || set -- hooks
exec perl -CSA -I"$_aapp_shim_lib" -MAAPP::Runner -e 'AAPP::Runner::run(@ARGV)' -- "$@"
