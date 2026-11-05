#!/usr/bin/env bash
# ==============================================================================
# AAPP Command: `note` (transitional shim until P-122)
#
# `aapp note` runs in Perl (lib/AAPP/Runner/Note.pm). This file keeps the bash
# names other bash commands call (`cmd_sync.sh` pushes and pulls notes) and
# hands every one to the Perl module.
# ==============================================================================

_AAPP_NOTE_LIB="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

cmd_note() {
    perl -CSA -I"$_AAPP_NOTE_LIB" -MAAPP::Runner -e 'AAPP::Runner::run(@ARGV)' -- note "$@"
}

cmd_note_status() { cmd_note status "$@"; }
cmd_note_stage()  { cmd_note stage "$@"; }
cmd_note_push()   { cmd_note push "$@"; }
cmd_note_pull()   { cmd_note pull "$@"; }

if [ "${BASH_SOURCE[0]}" = "$0" ]; then
    cmd_note "$@"
fi
