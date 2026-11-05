#!/usr/bin/env bash
# lib/group_docs.sh: the bash callers' way into AAPP::GroupDocs (lib/AAPP/GroupDocs.pm), which stamps
# and applies a group plan's `## Architecture & Codemap` sections. Removed with the bash kit (P-122).

_GD_LIB="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# group_docs_stamp <plan> <file-key> <doc>: gives each section without a base line one.
group_docs_stamp() {
    perl -CSA -I"$_GD_LIB" -MAAPP::GroupDocs -MAAPP::Constants=RETURN_OK -e 'exit( AAPP::GroupDocs::group_docs_stamp(@ARGV) == RETURN_OK ? 0 : 1 )' -- "$@"
}

# group_docs_apply <plan> <file-key> <doc>: checks and applies every section; prints
# `replaced: <heading>` / `added: <heading>` / `unchanged: <heading>`; a mismatch refuses, <doc> unchanged.
group_docs_apply() {
    perl -CSA -I"$_GD_LIB" -MAAPP::GroupDocs -MAAPP::Constants=RETURN_OK -e 'my ( $rc, $report ) = AAPP::GroupDocs::group_docs_apply(@ARGV); print "$_\n" foreach @{$report}; exit( $rc == RETURN_OK ? 0 : 1 )' -- "$@"
}
