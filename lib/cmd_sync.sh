#!/usr/bin/env bash
# lib/cmd_sync.sh: transitional shim (P-121) until P-122 removes lib/*.sh. `aapp push|pull|sync` run in
# Perl (AAPP::Sync); the first argument is the verb, sync when none.
_aapp_shim_lib="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
[ $# -gt 0 ] || set -- sync
exec perl -CSA -I"$_aapp_shim_lib" -MAAPP::Runner -e 'AAPP::Runner::run(@ARGV)' -- "$@"
