#!/usr/bin/env bash
# ==============================================================================
# Blast Radius Guard - PreToolUse Hook Entrypoint
# ==============================================================================
# Loads AAPP::* from $AAPP_LIB when set, else from the installed kit: the system kit, then the home kit
AAPP_PERL_LIB="${AAPP_LIB:-}"
if [ -z "$AAPP_PERL_LIB" ]; then
    AAPP_PERL_LIB="${AAPP_SYSTEM_PREFIX:-/usr/local}/share/aapp-kit/lib"
    if [ ! -r "$AAPP_PERL_LIB/AAPP/JSON.pm" ]; then
        AAPP_PERL_LIB="${XDG_DATA_HOME:-${HOME:-}/.local/share}/aapp-kit/lib"
    fi
fi

if ! command -v perl >/dev/null 2>&1 || [ ! -r "$AAPP_PERL_LIB/AAPP/JSON.pm" ]; then
    echo "❌ [Blast Radius Guard Violation] Perl core missing: perl and ${AAPP_PERL_LIB}/AAPP/JSON.pm are required. Install the kit: aapp install." >&2
    exit 2
fi

exec perl -CSA -Mutf8 -I"$AAPP_PERL_LIB" -MAAPP::Hooks::WriteGuard -e 'exit AAPP::Hooks::WriteGuard->run(@ARGV)' -- "$@"
