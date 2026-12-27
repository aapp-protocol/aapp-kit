#!/usr/bin/env bash
# ==============================================================================
# Adopter Showcase Hook: `test-gate.sh`
#
# Quality Gate (mode: gate) triggered on `pre-done`.
# Runs the project's test command where the plan's code lives (its worktree, or
# the repository root) and refuses `aapp done` unless it passes.
#
# Setup:
#   cp examples/hooks/test-gate.sh.sample .agents/hooks/test-gate.sh
#   set TEST_CMD below, then register (timeout covers the whole suite):
#   aapp hook-hash .agents/hooks/test-gate.sh pre-done 900 gate
#
# DOCS_PATHS (optional) lets a plan that changed documentation only run the
# shorter DOCS_TEST_CMD instead (link and path checks, say). Patterns, space
# separated: one ending in `/` matches every file below that folder from the
# repository root (`docs/` matches docs/a.md, not lib/docs/a.md); one without
# `/` matches top-level files only, as a glob (`*.md`); one with `/` inside
# names that one file (`templates/seeds/AGENTS.md`). Empty: always TEST_CMD.
# The changed files come from the plan's recorded commits; when they cannot be
# listed, TEST_CMD runs. DOCS_PATHS set with DOCS_TEST_CMD empty refuses.
#
# The registry pins this file by SHA-256: changing TEST_CMD is a reviewed commit.
#
# Exit codes: 0 green; 1 red, TEST_CMD unset, DOCS_PATHS without DOCS_TEST_CMD,
# or uncommitted tracked changes.
# ==============================================================================
set -u

TEST_CMD='./aapp test strict quiet'
DOCS_PATHS='docs/ *.md templates/seeds/AGENTS.md templates/seeds/PROJECT.MD'
DOCS_TEST_CMD='AAPP_TEST_SANDBOX_STRICT=1 ./aapp test file doc_links verb_contracts template_sync issue quiet'

envelope="$(cat)"
field() { printf '%s\n' "$envelope" | sed -nE "s/.*\"$1\":[[:space:]]*\"([^\"]*)\".*/\1/p" | head -n 1; }
plan_id="$(field plan_id)"
payload_type="$(field type)"
worktree="$(field worktree)"
root="${AAPP_REPO_ROOT:-$(git rev-parse --show-toplevel)}"

if [ -z "$TEST_CMD" ]; then
    echo "❌ [Test Gate] TEST_CMD is not set in ${BASH_SOURCE[0]}." >&2
    exit 1
fi

dir="${worktree:-$root}"
cd "$dir" || {
    echo "❌ [Test Gate] Cannot enter $dir." >&2
    exit 1
}

# Plan worktrees are clean-checked by `done`; a single checkout is checked here.
if [ -z "$worktree" ] && [ -n "$(git status --porcelain --untracked-files=no)" ]; then
    echo "❌ [Test Gate] Uncommitted tracked changes in $dir: tests must run on committed code." >&2
    exit 1
fi

# Open review findings and unticked review fixes refuse `done` (P-138), until the Perl `done` checks
# them itself (P-119). The kit's own checkout runs its own aapp, which knows `review`.
if [ -n "$plan_id" ] && { [ "$payload_type" = "plan" ] || [ "$payload_type" = "group" ]; }; then
    aapp_bin="aapp"
    [ -x ./aapp ] && aapp_bin="./aapp"
    if ! review_out="$("$aapp_bin" review check "$plan_id" 2>&1)"; then
        echo "❌ [Test Gate] ${plan_id} has open review items; answer them with 'aapp review fix' first:" >&2
        printf '%s\n' "$review_out" >&2
        exit 1
    fi
fi

# Which command: DOCS_TEST_CMD when every file the plan's commits change is documentation.
run_cmd="$TEST_CMD"
label="tests"
if [ -n "$DOCS_PATHS" ]; then
    if [ -z "$DOCS_TEST_CMD" ]; then
        echo "❌ [Test Gate] DOCS_PATHS is set but DOCS_TEST_CMD is not, in ${BASH_SOURCE[0]}." >&2
        exit 1
    fi
    read -r -a docs_patterns <<<"$DOCS_PATHS"
    docs_path() {
        local p
        for p in "${docs_patterns[@]}"; do
            case "$p" in
            */) case "$1" in "$p"*) return 0 ;; esac ;;
            */*) [ "$1" = "$p" ] && return 0 ;;
            *) case "$1" in */*) ;; $p) return 0 ;; esac ;;
            esac
        done
        return 1
    }
    why=""
    files=""
    shas="$(printf '%s' "$envelope" | tr -d '\n' | sed -nE 's/.*"commits":[[:space:]]*\[([^]]*)\].*/\1/p' | grep -oE '[0-9a-f]{7,64}')"
    [ -z "$shas" ] && why="no recorded commits in the payload"
    for sha in $shas; do
        if ! out="$(git diff-tree --root --no-commit-id --name-only -r "$sha" 2>/dev/null)"; then
            why="cannot list the files of $sha"
            break
        fi
        files="$files$out"$'\n'
    done
    if [ -z "$why" ]; then
        files="$(printf '%s' "$files" | sed '/^$/d' | sort -u)"
        [ -z "$files" ] && why="the recorded commits change no files"
    fi
    if [ -z "$why" ]; then
        while IFS= read -r f; do
            docs_path "$f" || {
                why="$f is not documentation"
                break
            }
        done <<<"$files"
    fi
    if [ -z "$why" ]; then
        run_cmd="$DOCS_TEST_CMD"
        label="docs only ($(printf '%s\n' "$files" | wc -l | tr -d ' ') files): '$DOCS_TEST_CMD'"
    else
        echo "🧪 [Test Gate] Running TEST_CMD: $why."
    fi
fi

log="$(mktemp)"
trap 'rm -f "$log"' EXIT
bash -c "$run_cmd" >"$log" 2>&1
rc=$?
if [ "$rc" -eq 0 ]; then
    echo "✅ [Test Gate] ${label} green for ${plan_id}."
    exit 0
fi
# The last test runner's summary line to the end: its counts and the failure recap. Output with no
# summary line (the command stopped before one) shows its last 20 lines instead.
summary="$(awk '/Test Summary/ { n = NR } { line[NR] = $0 } END { if (n) for (i = n; i <= NR; i++) print line[i] }' "$log")"
{
    if [ -n "$summary" ]; then
        echo "❌ [Test Gate] '$run_cmd' failed in $dir (exit $rc). From the test summary:"
        printf '%s\n' "$summary"
    else
        echo "❌ [Test Gate] '$run_cmd' failed in $dir (exit $rc). Last 20 lines:"
        tail -n 20 "$log"
    fi
} >&2

exit 1
