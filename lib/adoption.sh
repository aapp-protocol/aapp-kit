#!/usr/bin/env bash
# ==============================================================================
# AAPP Adoption Advisories & Setup Checklist (Plan P-63, P-118)
#
# Transitional bash shim delegating to AAPP::Adoption.
# ==============================================================================

AAPP_BASE="${AAPP_BASE:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)}"

get_all_adoption_doc_targets() {
    perl -CSA -Mutf8 -I"$AAPP_BASE/lib" -MAAPP::Adoption -e 'print join("\n", AAPP::Adoption::get_all_adoption_doc_targets()), "\n"'
}

get_all_adoption_manual_headings() {
    get_all_adoption_doc_targets
}

adoption_open_count() {
    local target="${1:-}"
    perl -CSA -Mutf8 -I"$AAPP_BASE/lib" -MAAPP::Adoption -e 'print AAPP::Adoption::adoption_open_count($ARGV[0]), "\n"' "$target"
}

sync_adoption_checklist() {
    local root="${1:-}"
    local plans_dir="${2:-}"
    perl -CSA -Mutf8 -I"$AAPP_BASE/lib" -MAAPP::Adoption -e 'AAPP::Adoption::sync_adoption_checklist($ARGV[0], $ARGV[1])' "$root" "$plans_dir"
}
