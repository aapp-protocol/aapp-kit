#!/usr/bin/env bash
# lib/cmd_commit.sh - Plan-bound commit helper (transitional shim until P-122)
# `aapp commit` runs in Perl (lib/AAPP/Runner/Commit.pm). This file keeps the bash
# names other bash code calls, and the amendment step P-130 ports with the ledger.

# Sourced dependencies
_LIB_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=/dev/null
[ -f "$_LIB_DIR/aapp-lib.sh" ] && . "$_LIB_DIR/aapp-lib.sh"
# shellcheck source=/dev/null
[ -f "$_LIB_DIR/attribution.sh" ] && . "$_LIB_DIR/attribution.sh"
# shellcheck source=/dev/null
[ -f "$_LIB_DIR/commit_engine.sh" ] && . "$_LIB_DIR/commit_engine.sh"

# changelog_sync_plan_entry <plan-file> <plan-id> (P-48): AAPP::Runner::Commit::changelog_sync.
changelog_sync_plan_entry() {
    perl -CSA -I"$_LIB_DIR" -MAAPP::Runner::Commit -e \
        'my ($rc) = AAPP::Runner::Commit::changelog_sync(@ARGV); exit( $rc == 1 ? 0 : 1 )' -- "$1" "$2"
}

# cmd_commit <args>: `aapp commit` in Perl.
cmd_commit() {
    perl -CSA -I"$_LIB_DIR" -MAAPP::Runner -e 'AAPP::Runner::run(@ARGV)' -- commit "$@"
}

# _commit_amendment <plan_file> <plan_id> <n> <msg> <agent> <vendor> <model> <note>
# (P-129): the one commit of approved request R<n>, made by its requester (the
# active plan), holding R<n>'s file only (and CHANGELOG.md when the requester owns
# it), with the trailer `Amendment: R<n>`; not recorded in the plan's Commits. A
# request the requester owns becomes `committed`; one another plan owns lands at
# once on the requester's parent branch (_commit_amendment_land).
_commit_amendment() {
    local pf="$1" pid="$2" n="$3" msg="$4" ao="$5" vo="$6" mo="$7" note="$8"
    local af l p owner state f extra="" parent="" tip="" identity="" attr_mode tmp_msg sha
    # shellcheck source=/dev/null
    AAPP_PLAN_LIB_ONLY=1 . "$_LIB_DIR/cmd_plan.sh" || return 1
    if [ -z "$msg" ]; then
        echo "❌ [Commit Refusal] Commit message cannot be empty." >&2; return 1
    fi
    if ! af="$(amend_member_of "$pf")"; then
        echo "❌ [Commit Refusal] $pid is in no group with an amendments member; there is no request R$n." >&2; return 1
    fi
    if ! l="$(amend_request_line "$af" "$n")"; then
        echo "❌ [Commit Refusal] $(parse_plan_field "$af" "Plan ID") has no request R$n." >&2; return 1
    fi
    p="$(amend_request_path "$l")"; state="$(amend_request_state "$l")"; owner="$(amend_request_owner "$l")"
    if [ -z "$p" ]; then
        echo "❌ [Commit Refusal] R$n names no file; a correction of the group's text is applied with 'decision'." >&2; return 1
    fi
    if [ "$(amend_request_requester "$l")" != "$pid" ]; then
        echo "❌ [Commit Refusal] R$n was requested by $(amend_request_requester "$l"); only its requester makes its commit." >&2; return 1
    fi
    case "$state" in
        approved*) ;;
        committed|"landed "*|closed*) echo "❌ [Commit Refusal] R$n already has its commit ($state); a further change to \`$p\` is a new request." >&2; return 1 ;;
        *) echo "❌ [Commit Refusal] R$n is not approved ($state)." >&2; return 1 ;;
    esac
    if git diff --cached --quiet -- "$p"; then
        echo "❌ [Commit Refusal] Stage R$n's file first: git add $p" >&2; return 1
    fi
    while IFS= read -r f; do
        [ "$f" = "$p" ] && continue
        [ "$owner" = "$pid" ] && [ "$f" = "CHANGELOG.md" ] && continue
        extra="$extra $f"
    done < <(git diff --cached --name-only)
    if [ -n "$extra" ]; then
        echo "❌ [Commit Refusal] R$n's commit holds \`$p\` only; also staged:$extra" >&2; return 1
    fi
    if [ "$owner" != "$pid" ]; then
        parent="$(plan_base_branch "$pf")"
        if [ -z "$parent" ] || ! git show-ref --verify --quiet "refs/heads/$parent"; then
            echo "❌ [Commit Refusal] $pid has no parent branch to land R$n on (its * **Base:**)." >&2; return 1
        fi
        tip="$(git rev-parse "refs/heads/$parent")"
        if [ "$(git rev-parse -q --verify "$tip:$p" 2>/dev/null)" != "$(git rev-parse -q --verify "HEAD:$p" 2>/dev/null)" ]; then
            echo "❌ [Commit Refusal] \`$p\` changed on $parent since this branch took it; rebase onto $parent first: aapp plan rebase $pid" >&2
            return 1
        fi
    else
        changelog_sync_plan_entry "$pf" "$pid" || return 1
    fi

    if declare -f resolve_ai_identity >/dev/null; then identity="$(resolve_ai_identity "$ao" "$vo" "$mo")"; fi
    attr_mode="$(git config aapp.aiAttribution 2>/dev/null || echo "none")"
    if [ "$attr_mode" = "strict" ] && [ -z "$identity" ]; then
        echo "❌ [Commit Refusal] Strict attribution mode requires valid AI identity." >&2; return 1
    fi
    tmp_msg="$(mktemp)" || return 1
    printf '%s\n' "$msg" > "$tmp_msg"
    if declare -f attribution_decorate >/dev/null && ! attribution_decorate "$tmp_msg" "$identity"; then
        rm -f "$tmp_msg"; echo "❌ [Commit Refusal] Attribution decoration failed." >&2; return 1
    fi
    if ! git interpret-trailers --in-place --trailer "Amendment: R$n" "$tmp_msg"; then
        rm -f "$tmp_msg"; echo "❌ [Commit Refusal] Could not add the Amendment trailer." >&2; return 1
    fi
    if ! AAPP_COMMIT_HELPER=1 AAPP_AMENDMENT_OWNER="$owner" git commit -F "$tmp_msg"; then
        rm -f "$tmp_msg"; return 1
    fi
    rm -f "$tmp_msg"
    sha="$(git rev-parse --short HEAD)"
    if [ -n "$note" ] || { [ -n "$identity" ] && { [ "$attr_mode" = "notes" ] || [ "$(git config aapp.aiNotes 2>/dev/null)" = "true" ]; }; }; then
        if declare -f attribution_note >/dev/null && ! attribution_note "$sha" "$identity" "$note"; then
            echo "❌ [Commit Refusal] Note attachment failed for $sha." >&2; return 1
        fi
    fi

    if [ "$owner" = "$pid" ]; then
        amend_request_set_state "$af" "$n" "committed"
        plans_commit "plan(record): R$n committed for $pid" "current/$(basename "$af")" || {
            echo "❌ [Plan Commit Failure] R$n's commit $sha is made, but the request was not marked; its 'done' still finds it by the trailer." >&2; return 1; }
        echo "🧩 [Amendment] R$n committed ($sha) on $(git rev-parse --abbrev-ref HEAD); $pid's 'done' records it in its plan."
        return 0
    fi
    _commit_amendment_land "$pf" "$pid" "$af" "$l" "$n" "$p" "$owner" "$parent"
}

# _commit_amendment_land <plan_file> <plan_id> <amend_file> <line> <n> <path> <owner>
# <parent>: lands R<n>'s commit (HEAD) on the parent branch under the lock
# `integrate/<parent>`: the same change (<path> only, same message and author) on
# the parent's tip, which moves to it (a worktree holding the parent fast-forwards;
# otherwise the ref moves only from the tip it was read at). Then the request and
# the owner's record in one plans commit, and the requester's rebase onto the
# parent, which drops its own copy. A failed landing undoes the local commit (the
# change stays staged) and lands nothing.
_commit_amendment_land() {
    local pf="$1" pid="$2" af="$3" l="$4" n="$5" p="$6" owner="$7" parent="$8"
    local tip idx entry tree new short sign="" holder of today ref old wt
    old="$(git rev-parse HEAD)"
    _amend_undo() { git reset -q --soft HEAD~1; echo "   Nothing landed; R$n's change is staged again." >&2; }
    aapp_lock_acquire "integrate/$parent" "" "Parent branch '$parent'" || { _amend_undo; return 1; }
    tip="$(git rev-parse "refs/heads/$parent")"
    if [ "$(git rev-parse -q --verify "$tip:$p" 2>/dev/null)" != "$(git rev-parse -q --verify "HEAD~1:$p" 2>/dev/null)" ]; then
        aapp_lock_release "integrate/$parent"
        echo "❌ [Commit Refusal] \`$p\` changed on $parent meanwhile; rebase onto $parent first: aapp plan rebase $pid" >&2
        _amend_undo; return 1
    fi
    idx="$(mktemp)" || { aapp_lock_release "integrate/$parent"; _amend_undo; return 1; }
    entry="$(git ls-tree HEAD -- "$p")"
    if ! GIT_INDEX_FILE="$idx" git read-tree "$tip" || \
       { [ -n "$entry" ] && ! GIT_INDEX_FILE="$idx" git update-index --add --cacheinfo "$(printf '%s' "$entry" | awk '{ print $1 "," $3 }'),$p"; } || \
       { [ -z "$entry" ] && ! GIT_INDEX_FILE="$idx" git update-index --force-remove -- "$p"; } || \
       ! tree="$(GIT_INDEX_FILE="$idx" git write-tree)"; then
        rm -f "$idx"; aapp_lock_release "integrate/$parent"
        echo "❌ [Commit Refusal] Could not build R$n's commit on $parent." >&2; _amend_undo; return 1
    fi
    rm -f "$idx"
    [ "$(git config --type=bool --get commit.gpgsign 2>/dev/null)" = "true" ] && sign="-S"
    if ! new="$(git log -1 --format=%B HEAD | GIT_AUTHOR_NAME="$(git log -1 --format=%an HEAD)" \
        GIT_AUTHOR_EMAIL="$(git log -1 --format=%ae HEAD)" GIT_AUTHOR_DATE="$(git log -1 --format=%aD HEAD)" \
        git commit-tree $sign "$tree" -p "$tip")"; then
        aapp_lock_release "integrate/$parent"
        echo "❌ [Commit Refusal] Could not make R$n's commit on $parent." >&2; _amend_undo; return 1
    fi
    holder="$(git worktree list --porcelain | awk -v b="refs/heads/$parent" '/^worktree / { w = substr($0, 10) } $1 == "branch" && $2 == b { print w; exit }')"
    if [ -n "$holder" ]; then
        if [ "$(git -C "$holder" rev-parse HEAD)" != "$tip" ] || ! git -C "$holder" merge -q --ff-only "$new" >/dev/null 2>&1; then
            aapp_lock_release "integrate/$parent"
            echo "❌ [Commit Refusal] $parent could not be fast-forwarded in $holder (moved, or changed there)." >&2; _amend_undo; return 1
        fi
    elif ! git update-ref "refs/heads/$parent" "$new" "$tip" 2>/dev/null; then
        aapp_lock_release "integrate/$parent"
        echo "❌ [Commit Refusal] $parent moved during the landing; nothing landed." >&2; _amend_undo; return 1
    fi
    aapp_lock_release "integrate/$parent"
    short="$(git rev-parse --short "$new")"
    for ref in ai commits; do
        if git notes --ref="$ref" show "$old" >/dev/null 2>&1; then git notes --ref="$ref" copy "$old" "$new" >/dev/null 2>&1 || echo "⚠️  [Amendment] Could not copy the refs/notes/$ref note to $short." >&2; fi
    done
    echo "🔀 [Amendment] R$n landed on $parent ($short)."

    # The request and the owner's record, in one plans commit.
    of="$(ls "$PLANS_DIR"/current/P"${owner#P-}"-*.md 2>/dev/null | head -n 1)"
    [ -n "$of" ] || of="$(ls "$PLANS_DIR"/done/P"${owner#P-}"-*.md 2>/dev/null | head -n 1)"
    today="$(date +%Y-%m-%d)"
    amend_request_set_state "$af" "$n" "landed \`$short\`"
    if [ -z "$of" ] || ! amend_record_in_owner "$of" "$n" "$p" "$(amend_request_summary "$l")" "$pid" "$short" "$today" || \
       ! plans_commit "plan(record): land R$n $short for $owner" "current/$(basename "$af")" "${of#"$PLANS_DIR"/}"; then
        echo "❌ [Plan Commit Failure] R$n landed ($short) on $parent, but its record in $(parse_plan_field "$af" "Plan ID") and $owner was not committed; check 'git -C .plans status'." >&2
        return 1
    fi

    # The requester takes the parent: its own copy of the change is dropped. AAPP::Rebase sets
    # the uncommitted work aside by name and puts it back; a rebase that stops is undone.
    wt="$(git rev-parse --show-toplevel)"
    if ! perl -CSA -I"$_LIB_DIR" -MAAPP::Rebase -e 'exit( AAPP::Rebase::rebase_onto(@ARGV) == 1 ? 0 : 1 )' -- "$wt" "$parent" "$pid"; then
        echo "❌ [Amendment] R$n landed, but the rebase of $pid onto $parent stopped and was undone; run 'aapp plan rebase $pid'." >&2
        return 1
    fi
    _land_name_members "$af" "$parent"
    if [ -f "$_LIB_DIR/hook_dispatcher.sh" ]; then
        # shellcheck source=/dev/null
        source "$_LIB_DIR/hook_dispatcher.sh"
        local land_data="{\"command\": \"commit\", \"event\": \"land\", \"group_id\": \"$(parse_plan_field "$af" Group)\", \"amendment_id\": \"$(parse_plan_field "$af" "Plan ID")\", \"feature_branch\": \"$parent\", \"commit_sha\": \"$short\"}"
        dispatch_hook "post-land" "$land_data" || true
    fi
    echo "   $pid is rebased onto $parent; $owner records R$n."
}

# _land_name_members <plan_file> <feature-branch>: the members in development
# whose branch lacks the new tip; they rebase.
_land_name_members() {
    local m
    for m in $(amend_must_rebase "$1"); do
        echo "   $m must rebase onto $2: aapp plan rebase $m"
    done
}
