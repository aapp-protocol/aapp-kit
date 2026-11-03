#!/usr/bin/env bash
# Tests: `aapp issue` behaviour contract (lib/docs/verbs/issue.md)
# Part: issue.fixes.sh (fixes alongside plans, in plan worktrees, for groups).
KIT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
source "$KIT/tests/test_helpers.sh"
R=$(mktemp -d); PASS=0; FAIL=0
trap 'rm -rf "$R"' EXIT
confine_test_runtime "$R"

ok()  { printf "  \033[32m✔\033[0m %-52s %s\n" "$1" "PASS"; PASS=$((PASS+1)); }
bad() { printf "  \033[31m✘\033[0m %-52s %s\n" "$1" "$2"; FAIL=$((FAIL+1)); }

init_sandbox_project "$R/p"
cd "$R/p" || exit 1
# A failing provider is a failure in this suite: the offline staging of P-75
# has its own (tests/verbs/offline.sh).
git config aapp.offlineEnabled false

# Known ledgers: three active issues (one with an escaped pipe), one archived.
cat > .plans/ISSUES.md <<'EOF'
# Issues

| # | Sev | Type | Date | Location | Symptom / Problem | Target Plan / Fix | Status |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| #10 | `Low` | `CLI` | 2026-09-01 | `a.sh` | Pipe `a\|b` breaks. |  | 🟡 `Incubated` |
| #11 | `Medium` | `CORE` | 2026-09-02 | `b.sh` | Second defect. |  | 🟡 `Incubated` |
| #12 | `Low` | `CORE` | 2026-09-03 | `c.sh` | Third defect. |  | 🟡 `Incubated` |
EOF
cat > .plans/done/000-issues-archive.md <<'EOF'
# Archive

| # | Sev | Type | Date Opened | Date Resolved | Target Commit / Release | Plan / Resolution Summary |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| #5 | `Low` | `CLI` | 2026-08-01 | 2026-08-02 | `0000000` | Old. |
EOF
cat > .plans/issues_road_map.md <<'EOF'
# Board

## 🧱 Plan Blockers

## 📋 Queued
- [ ] #11 -> Second defect.
- [ ] #10 -> Pipe breaks.
- [ ] #12 -> Third defect.
EOF
git -C .plans add -A && git -C .plans commit -qm "fixture ledgers" >/dev/null 2>&1
git config aapp.issueId 13
SHA="$(git rev-parse --short=7 HEAD)"

echo "== the counter, through issue log (P-74) =="
# The rows these tests log are dropped again below: the tests that follow
# count on the fixture's rows.
LEDGER0="$(git -C .plans rev-parse HEAD)"
has_row() { grep -qE "^\| #$1 \|" .plans/ISSUES.md; }
out="$(aapp issue log Low CLI "The counter numbers this one" file a.sh 2>&1)"; rc=$?
if [ "$rc" -eq 0 ] && has_row 13 && [ "$(git config aapp.issueId)" = "14" ]; then
  ok "test_allocate_claims_and_advances"
else
  bad "test_allocate_claims_and_advances" "rc=$rc out=$out"
fi

git config aapp.issueId abc
out="$(aapp issue log Low CLI "The counter is not a number" file a.sh 2>&1)"; rc1=$?
if [ "$rc1" -ne 0 ] && [ "$(git config aapp.issueId)" = "abc" ] && [ -z "$(git -C .plans status --porcelain)" ] && \
   echo "$out" | grep -qF "git config --unset aapp.issueId"; then
  ok "test_non_integer_counter_fails_closed"
else
  bad "test_non_integer_counter_fails_closed" "rc1=$rc1 out=$out"
fi
git config aapp.issueId 14

echo "== provider plugin =="
PDIR=.agents/skills/aapp-issue-tracker
mkdir -p "$PDIR"
printf '%s\n' '#!/bin/sh' '[ "$AAPP_ACTION" = log ] && echo "{\"id\": \"#40\"}"' > "$PDIR/run"
chmod +x "$PDIR/run"
out="$(aapp issue log Low CLI "The tracker numbers this one" file a.sh 2>&1)"; rc=$?
if [ "$rc" -eq 0 ] && has_row 40 && [ "$(git config aapp.issueId)" = "41" ]; then
  ok "test_provider_allocate_ratchets_counter"
else
  bad "test_provider_allocate_ratchets_counter" "rc=$rc out=$out counter=$(git config aapp.issueId)"
fi

printf '%s\n' '#!/bin/sh' 'echo "{\"error\": \"tracker offline\"}"' 'exit 1' > "$PDIR/run"
n0="$(grep -cE '^\| #[0-9]' .plans/ISSUES.md)"
aapp issue log Low CLI "The tracker is offline" file a.sh >/dev/null 2>&1; rc=$?
if [ "$rc" -ne 0 ] && [ "$(git config aapp.issueId)" = "41" ] && [ "$(grep -cE '^\| #[0-9]' .plans/ISSUES.md)" = "$n0" ]; then
  ok "test_failing_provider_refuses_allocation"
else
  bad "test_failing_provider_refuses_allocation" "rc=$rc"
fi
git -C .plans reset -q --hard "$LEDGER0"

echo "== close =="
out="$(aapp issue close 10 sha "$SHA" 2>&1)"; rc=$?
arow="$(grep -E '^\| #10 \|' .plans/done/000-issues-archive.md)"
if [ "$rc" -eq 0 ] && ! grep -qE '^\| #10 \|' .plans/ISSUES.md && \
   echo "$arow" | grep -qF "| \`$SHA\` | Direct fix (no plan) |" && \
   [ "$(grep -E '^\| #[0-9]' .plans/done/000-issues-archive.md | head -n 1 | cut -d'|' -f2 | tr -d ' ')" = "#10" ] && \
   ! grep -q '#10 ->' .plans/issues_road_map.md && \
   git -C .plans log -1 --format=%s | grep -qF 'issue(close): archive #10' && \
   [ -z "$(git -C .plans status --porcelain)" ]; then
  ok "test_close_relocates_prunes_and_commits"
else
  bad "test_close_relocates_prunes_and_commits" "rc=$rc row=$arow log=$(git -C .plans log -1 --format=%s) status=$(git -C .plans status --porcelain)"
fi
if echo "$out" | grep -q 'aapp-issue-tracker failed (tracker offline)'; then
  ok "test_close_plugin_failure_only_warns"
else
  bad "test_close_plugin_failure_only_warns" "out=$out"
fi

# A recording provider: the close envelope carries data, the stripped remote and extra.
git remote add origin "https://bot:s3cret@example.com/acme/app.git"
printf '%s\n' '#!/bin/sh' "cat > \"$R/close.stdin\"" 'echo "{\"status\": \"queued\", \"extra\": {\"ticket\": 7}}"' > "$PDIR/run"
out="$(aapp issue close 11 sha "$SHA" summary "Fixed a\|b and c|d" 2>&1)"; rc=$?
arow="$(grep -E '^\| #11 \|' .plans/done/000-issues-archive.md)"
if [ "$rc" -eq 0 ] && echo "$arow" | grep -qF 'Fixed a\|b and c\|d |' && ! grep -q '#11 ->' .plans/issues_road_map.md; then
  ok "test_close_summary_escapes_pipes"
else
  bad "test_close_summary_escapes_pipes" "rc=$rc row=$arow"
fi
if echo "$out" | grep -q 'handed to aapp-issue-tracker: queued' && \
   grep -q '"event": "issue.close"' "$R/close.stdin" && grep -q '"id": "#11"' "$R/close.stdin" && \
   grep -q '"url": "https://example.com/acme/app.git"' "$R/close.stdin" && ! grep -q 's3cret' "$R/close.stdin" && \
   grep -q '"plan": null' "$R/close.stdin" && grep -q '"extra": {}' "$R/close.stdin" && \
   grep -q '"symptom": "' "$R/close.stdin" && grep -q '"sev": "' "$R/close.stdin"; then
  ok "test_close_sends_envelope_and_reports_status"
else
  bad "test_close_sends_envelope_and_reports_status" "out=$out stdin=$(cat "$R/close.stdin" 2>/dev/null)"
fi
rm -rf "$PDIR"

out="$(aapp issue close '#10' 2>&1)"; rc=$?
if [ "$rc" -eq 0 ] && echo "$out" | grep -q 'already archived' && \
   [ "$(grep -cE '^\| #10 \|' .plans/done/000-issues-archive.md)" -eq 1 ]; then
  ok "test_close_archived_is_idempotent"
else
  bad "test_close_archived_is_idempotent" "rc=$rc out=$out"
fi

aapp issue close 99 >/dev/null 2>&1; rc1=$?
aapp issue close 12 bogus >/dev/null 2>&1; rc2=$?
aapp issue close >/dev/null 2>&1; rc3=$?
if [ "$rc1" -ne 0 ] && [ "$rc2" -ne 0 ] && [ "$rc3" -ne 0 ] && grep -qE '^\| #12 \|' .plans/ISSUES.md; then
  ok "test_close_refuses_unknown_id_and_tokens"
else
  bad "test_close_refuses_unknown_id_and_tokens" "rc1=$rc1 rc2=$rc2 rc3=$rc3"
fi

echo "== list =="
for n in $(seq 20 44); do printf '| #%s | `Low` | `CORE` | 2026-10-01 | `a.sh` | Filler %s. |  | 🟡 `Incubated` |\n' "$n" "$n" >> .plans/ISSUES.md; done
out="$(aapp issue list 2>&1)"; rc=$?
if [ "$rc" -eq 0 ] && [ "$(echo "$out" | grep -cE '^  #[0-9]+ ')" -eq 20 ] && echo "$out" | tail -n 1 | grep -q '6 more (aapp issue list all)' && \
   echo "$out" | head -n 1 | grep -qE '^  #12 '; then
  ok "test_list_default_cap_in_ledger_order"
else
  bad "test_list_default_cap_in_ledger_order" "rc=$rc out=$out"
fi
out1="$(aapp issue list 3 2>&1)"; out2="$(aapp issue list all 2>&1)"
aapp issue list -n >/dev/null 2>&1; rc=$?
if [ "$(echo "$out1" | grep -cE '^  #[0-9]+ ')" -eq 3 ] && [ "$(echo "$out2" | grep -cE '^  #[0-9]+ ')" -eq 26 ] && [ "$rc" -ne 0 ]; then
  ok "test_list_cap_tokens"
else
  bad "test_list_cap_tokens" "rc=$rc"
fi
git -C .plans checkout -q -- issues_road_map.md

echo "== done closes its target issue =="
id="P-$(git config aapp.planId)"
aapp draft close-twelve >/dev/null 2>&1
f="$(ls .plans/current/P"${id#P-}"-*.md)"
sed -i -E "s|src/path/to/file\.ext|src/twelve.py|g; /src\/path\/to\/new_file\.ext/d" "$f"
sed -i -E 's/^\* \[ \] \*\*Question/* [x] **Question/' "$f"
sed -i -E 's/^(\* \*\*Target Issue \/ Milestone:\*\*).*/\1 #12/' "$f"
sed -i -E "s/^\* \*\*Commits:\*\*.*/\* \*\*Commits:\*\* \`$SHA\` ($(git rev-parse --abbrev-ref HEAD))/" "$f"
git -C .plans commit -qam "prepare $id" >/dev/null 2>&1
aapp freeze-start "$id" >/dev/null 2>&1
aapp done "$id" >/dev/null 2>&1; rc=$?
arow="$(grep -E '^\| #12 \|' .plans/done/000-issues-archive.md)"
if [ "$rc" -eq 0 ] && ! grep -qE '^\| #12 \|' .plans/ISSUES.md && echo "$arow" | grep -qF "[$id](" && \
   ! grep -q '#12 ->' .plans/issues_road_map.md && [ -z "$(git -C .plans status --porcelain)" ]; then
  ok "test_done_closes_target_issue"
else
  bad "test_done_closes_target_issue" "rc=$rc row=$arow"
fi

id="P-$(git config aapp.planId)"
aapp draft dangling-target >/dev/null 2>&1
f="$(ls .plans/current/P"${id#P-}"-*.md)"
sed -i -E "s|src/path/to/file\.ext|src/dangling.py|g; /src\/path\/to\/new_file\.ext/d" "$f"
sed -i -E 's/^\* \[ \] \*\*Question/* [x] **Question/' "$f"
sed -i -E 's/^(\* \*\*Target Issue \/ Milestone:\*\*).*/\1 #77/' "$f"
sed -i -E "s/^\* \*\*Commits:\*\*.*/\* \*\*Commits:\*\* \`$SHA\` ($(git rev-parse --abbrev-ref HEAD))/" "$f"
git -C .plans commit -qam "prepare $id" >/dev/null 2>&1
aapp freeze-start "$id" >/dev/null 2>&1
out="$(aapp done "$id" 2>&1)"; rc=$?
if [ "$rc" -ne 0 ] && [ -f "$f" ] && echo "$out" | grep -q 'Target issue #77 is in neither'; then
  ok "test_done_refuses_dangling_target_issue"
else
  bad "test_done_refuses_dangling_target_issue" "rc=$rc"
fi

echo "== first use without a counter (config is not cloned) =="
# New project: init installs the template ledgers; the first issue is #1.
init_sandbox_project "$R/new"
cd "$R/new" || exit 1
git config --unset aapp.issueId 2>/dev/null
out2="$(aapp issue log Low CLI "The first issue of a new project" file main.py 2>&1)"; rc=$?
if [ "$rc" -eq 0 ] && grep -qF '| The first issue of a new project |' .plans/ISSUES.md && \
   grep -F '| The first issue of a new project |' .plans/ISSUES.md | grep -qE '^\| #1 \|' && [ "$(git config aapp.issueId)" = "2" ]; then
  ok "test_new_project_first_issue_is_1"
else
  bad "test_new_project_first_issue_is_1" "rc=$rc log=$out2"
fi

# Clone: ledgers arrive with real rows, the counter does not.
init_sandbox_project "$R/clone"
cd "$R/clone" || exit 1
cat > .plans/ISSUES.md <<'EOF'
| # | Sev | Type | Date | Location | Symptom / Problem | Target Plan / Fix | Status |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| #3 | `Low` | `CLI` | 2026-09-01 | `a.sh` | Open. |  | 🟡 `Incubated` |
EOF
cat > .plans/done/000-issues-archive.md <<'EOF'
| # | Sev | Type | Date Opened | Date Resolved | Target Commit / Release | Plan / Resolution Summary |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| #7 | `Low` | `CLI` | 2026-08-01 | 2026-08-02 | `0000000` | Closed. |
EOF
git config --unset aapp.issueId 2>/dev/null
cp .plans/ISSUES.md "$R/clone.issues"
out2="$(aapp issue log Low CLI "Continues after the ledgers" file a.sh 2>&1)"; rc=$?
if [ "$rc" -eq 0 ] && grep -F '| Continues after the ledgers |' .plans/ISSUES.md | grep -qE '^\| #8 \|' && [ "$(git config aapp.issueId)" = "9" ]; then
  ok "test_clone_first_allocate_continues_ledgers"
else
  bad "test_clone_first_allocate_continues_ledgers" "rc=$rc log=$out2"
fi

# Remote-authority clone: no ledger files and no provider -> refuse, never #1.
rm -f .plans/ISSUES.md .plans/done/000-issues-archive.md
git config --unset aapp.issueId 2>/dev/null
out2="$(aapp issue log Low CLI "Nowhere to number it" file a.sh 2>&1)"; rc2=$?
if [ "$rc2" -ne 0 ] && echo "$out2" | grep -q 'aapp-issue-tracker' && \
   [ -z "$(git config --get aapp.issueId)" ] && [ ! -f .plans/ISSUES.md ]; then
  ok "test_no_ledgers_without_provider_refuses"
else
  bad "test_no_ledgers_without_provider_refuses" "rc2=$rc2 out=$out2"
fi

# Same clone once the team provider is installed: the provider issues the id.
cp "$R/clone.issues" .plans/ISSUES.md
mkdir -p .agents/skills/aapp-issue-tracker
printf '%s\n' '#!/bin/sh' '[ "$AAPP_ACTION" = log ] && echo "{\"id\": \"#120\"}"' > .agents/skills/aapp-issue-tracker/run
chmod +x .agents/skills/aapp-issue-tracker/run
out="$(aapp issue log Low CLI "The tracker numbers it" file a.sh 2>&1)"; rc=$?
if [ "$rc" -eq 0 ] && grep -F '| The tracker numbers it |' .plans/ISSUES.md | grep -qE '^\| #120 \|'; then
  ok "test_no_ledgers_with_provider_allocates"
else
  bad "test_no_ledgers_with_provider_allocates" "rc=$rc out=$out"
fi

echo "== hotfix and mini-plan fixes (P-52) =="
init_sandbox_project "$R/hf"
cd "$R/hf" || exit 1
git add CHANGELOG.md && git commit -qm "track the changelog" --no-verify >/dev/null 2>&1
cat > .plans/ISSUES.md <<'EOF'
# Issues

| # | Sev | Type | Date | Location | Symptom / Problem | Target Plan / Fix | Status |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| #10 | `Low` | `CORE` | 2026-10-01 | `a.sh` | Old defect. |  | 🟡 `Incubated` |
EOF
cat > .plans/issues_road_map.md <<'EOF'
# 🗺️ Issue Work Queue

## 📋 Queued
- [ ] #10 -> Old defect.
EOF
cat > .plans/done/000-issues-archive.md <<'EOF'
# Archive

| # | Sev | Type | Date Opened | Date Resolved | Target Commit / Release | Plan / Resolution Summary |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- |
EOF
git -C .plans add ISSUES.md issues_road_map.md done/000-issues-archive.md >/dev/null 2>&1
git -C .plans commit -qm "fixture" >/dev/null 2>&1
git config aapp.issueId 20; git config aapp.issueFixWait 0
hid="P-$(git config aapp.planId)"
aapp draft host-plan >/dev/null 2>&1
hf="$(ls .plans/current/P"${hid#P-}"-*.md)"; hrel="current/$(basename "$hf")"
sed -i -E "s|src/path/to/file\.ext|src/host.py|g; /src\/path\/to\/new_file\.ext/d" "$hf"
sed -i -E 's/^\* \[ \] \*\*Question/* [x] **Question/' "$hf"
git -C .plans commit -qam "prep host" >/dev/null 2>&1
aapp freeze-start "$hid" >/dev/null 2>&1
BUF="$(git rev-parse --git-path aapp_active_plan)"

head0="$(git -C .plans rev-parse HEAD)"
mv "$BUF" "$BUF.save"; aapp issue hotfix "No plan bound" file lib/x.sh >/dev/null 2>&1; r2=$?; mv "$BUF.save" "$BUF"
echo "#99" > "$BUF.mini"; cp "$BUF" "$BUF.keep"; cp "$BUF.mini" "$BUF"; aapp issue hotfix "Mini bound" file lib/x.sh >/dev/null 2>&1; r3=$?; mv "$BUF.keep" "$BUF"; rm -f "$BUF.mini"
if [ "$r2" -ne 0 ] && [ "$r3" -ne 0 ] && [ "$(git -C .plans rev-parse HEAD)" = "$head0" ] && [ "$(git config aapp.issueId)" = "20" ]; then
  ok "test_hotfix_refusals"
else
  bad "test_hotfix_refusals" "rc=$r2/$r3 issueId=$(git config aapp.issueId)"
fi

out="$(aapp issue hotfix "Parser crashes" file lib/x.sh 2>&1)"; rc=$?
rm_first_h2="$(grep -m1 '^## ' .plans/issues_road_map.md)"
if [ "$rc" -eq 0 ] && echo "$out" | grep -qF "#20" && \
   grep -qF '| #20 | `High` | `CORE` |' .plans/ISSUES.md && grep -qF '| `lib/x.sh` | Parser crashes |' .plans/ISSUES.md && \
   grep -qF "| blocks [$hid]($hrel) | 🟡 \`Incubated\` |" .plans/ISSUES.md && \
   [ "$rm_first_h2" = "## 🧱 Plan Blockers" ] && grep -qE '^- \[ \] #20 ' .plans/issues_road_map.md && \
   grep -qxF "* **Status:** 🟥 BLOCKED" "$hf" && grep -qxF "* **Blocked On:** #20 (was ⚡ In Development)" "$hf" && \
   grep -qxF "* **Emergency Hotfixes:** #20" "$hf" && \
   git -C .plans log -1 --format=%s | grep -qxF "issue(hotfix): #20 blocks $hid" && [ -z "$(git -C .plans status --porcelain)" ]; then
  ok "test_hotfix_logs_queues_records_and_blocks"
else
  bad "test_hotfix_logs_queues_records_and_blocks" "rc=$rc out=$out h2=$rm_first_h2 status=$(git -C .plans status --porcelain | tr '\n' ' ')"
fi

out="$(aapp issue fix next-blocker 2>&1)"; rc=$?
mp=".plans/current/fix-20.md"
if [ "$rc" -eq 0 ] && [ -f "$mp" ] && grep -qxF "* **Plan ID:** #20" "$mp" && grep -q '⚡ In Development' "$mp" && \
   grep -qF '`lib/x.sh`' "$mp" && [ "$(cat "$(git -C .workspace/fix-20 rev-parse --git-path aapp_active_plan)")" = "#20" ] && \
   [ "$(cat "$BUF")" = "$hid" ] && \
   git -C .plans log -1 --format=%s | grep -qxF "fix(start): #20"; then
  ok "test_fix_next_blocker_opens_mini_plan"
else
  bad "test_fix_next_blocker_opens_mini_plan" "rc=$rc out=$out buf=$(cat "$BUF" 2>/dev/null)"
fi

git config aapp.issueFixWait 0
head1="$(git -C .plans rev-parse HEAD)"
out="$(aapp issue fix 10 file a.sh "dependency a" 2>&1)"; rc=$?
if [ "$rc" -ne 0 ] && echo "$out" | grep -qF "#20 is still being fixed" && [ ! -f .plans/current/fix-10.md ] && \
   [ "$(git -C .plans rev-parse HEAD)" = "$head1" ]; then
  ok "test_fix_one_at_a_time"
else
  bad "test_fix_one_at_a_time" "rc=$rc out=$out"
fi

aapp issue close 20 >/dev/null 2>&1; rc_nocommit=$?
( cd .workspace/fix-20 && mkdir -p lib && echo "fixed=1" > lib/x.sh && git add lib/x.sh && \
  aapp commit "fix: parser crash (#20)" changelog "the parser no longer crashes" >/dev/null 2>&1 ); rc_c=$?
fsha="$(git rev-parse --short fix/20)"
out="$(aapp issue close 20 2>&1)"; rc=$?
if [ "$rc_nocommit" -ne 0 ] && [ "$rc_c" -eq 0 ] && [ "$rc" -eq 0 ] && [ ! -f "$mp" ] && \
   grep -qF "| #20 |" .plans/done/000-issues-archive.md && grep -qF "\`$fsha\`" .plans/done/000-issues-archive.md && \
   grep -qF "the parser no longer crashes; unblocks $hid" .plans/done/000-issues-archive.md && \
   ! grep -q '#20' .plans/issues_road_map.md && grep -qxF "* **Status:** ⚡ In Development" "$hf" && \
   ! grep -q '^\* \*\*Blocked On:\*\*' "$hf" && grep -qxF "* **Emergency Hotfixes:** #20" "$hf" && \
   [ "$(cat "$BUF")" = "$hid" ] && [ -z "$(git -C .plans status --porcelain)" ]; then
  ok "test_close_archives_and_unblocks"
else
  bad "test_close_archives_and_unblocks" "rc=$rc_nocommit/$rc_c/$rc out=$out status=$(grep -m1 '^\* \*\*Status' "$hf") buf=$(cat "$BUF" 2>/dev/null)"
fi

aapp issue hotfix "Second blocker" file lib/y.sh >/dev/null 2>&1
aapp issue hotfix "Third blocker" file lib/z.sh >/dev/null 2>&1
if grep -qxF "* **Emergency Hotfixes:** #20, #21, #22" "$hf" && grep -q '^\* \*\*Blocked On:\*\* #21, #22 .*hotfix limit reached' "$hf" && \
   grep -qE '^- \[ \] #22 ' .plans/issues_road_map.md; then
  ok "test_hotfix_over_limit_blocks_permanently"
else
  bad "test_hotfix_over_limit_blocks_permanently" "eh=$(grep 'Emergency Hotfixes' "$hf") bo=$(grep 'Blocked On' "$hf")"
fi

aapp issue fix 22 file lib/z.sh >/dev/null 2>&1
out="$(aapp issue fix 22 abort 2>&1)"; rc=$?
if [ "$rc" -eq 0 ] && [ ! -f .plans/current/fix-22.md ] && [ "$(cat "$BUF")" = "$hid" ] && \
   grep -qE '^- \[ \] #22 ' .plans/issues_road_map.md && grep -q '^\* \*\*Blocked On:\*\* .*#22' "$hf"; then
  ok "test_fix_abort_keeps_hotfix_queued"
else
  bad "test_fix_abort_keeps_hotfix_queued" "rc=$rc out=$out"
fi

aapp issue fix next-blocker >/dev/null 2>&1
( cd .workspace/fix-21 && mkdir -p lib && echo "fixed=1" > lib/y.sh && git add lib/y.sh && \
  aapp commit "fix: second (#21)" changelog "the second defect is fixed" >/dev/null 2>&1 )
aapp issue close 21 >/dev/null 2>&1
if grep -qxF "* **Status:** 🟥 BLOCKED" "$hf" && grep -q '^\* \*\*Blocked On:\*\* #22 (was ⚡ In Development); hotfix limit reached' "$hf"; then
  ok "test_permanent_block_survives_close"
else
  bad "test_permanent_block_survives_close" "$(grep -E 'Status|Blocked On' "$hf")"
fi

lock="$(git rev-parse --git-common-dir)/aapp_issue.lock"
mkdir -p "$lock"; echo 999999 > "$lock/pid"
out="$(aapp issue hotfix "Behind a dead lock" file lib/w.sh 2>&1)"; rc=$?
if [ "$rc" -eq 0 ] && echo "$out" | grep -qi "stale" && [ ! -d "$lock" ]; then
  ok "test_stale_lock_taken_over"
else
  bad "test_stale_lock_taken_over" "rc=$rc out=$out"
fi
git config aapp.issueFixWait 1
( aapp issue hotfix "Racer one" file lib/r1.sh >/dev/null 2>&1 & aapp issue hotfix "Racer two" file lib/r2.sh >/dev/null 2>&1 & wait )
git config aapp.issueFixWait 0
n1="$(grep -F 'Racer one' .plans/ISSUES.md | awk -F'|' '{print $2}' | tr -d ' ')"
n2="$(grep -F 'Racer two' .plans/ISSUES.md | awk -F'|' '{print $2}' | tr -d ' ')"
if [ -n "$n1" ] && [ -n "$n2" ] && [ "$n1" != "$n2" ]; then
  ok "test_concurrent_hotfixes_get_distinct_ids"
else
  bad "test_concurrent_hotfixes_get_distinct_ids" "n1=$n1 n2=$n2"
fi

echo "== hotfix plan token and provider next-blocker (P-52) =="
init_sandbox_project "$R/hp"
cd "$R/hp" || exit 1
printf '%s\n' '# Issues' '' '| # | Sev | Type | Date | Location | Symptom / Problem | Target Plan / Fix | Status |' '| :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- |' > .plans/ISSUES.md
printf '%s\n' '# 🗺️ Issue Work Queue' '' '## 📋 Queued' > .plans/issues_road_map.md
printf '%s\n' '# Archive' '' '| # | Sev | Type | Date Opened | Date Resolved | Target Commit / Release | Plan / Resolution Summary |' '| :--- | :--- | :--- | :--- | :--- | :--- | :--- |' > .plans/done/000-issues-archive.md
git -C .plans add ISSUES.md issues_road_map.md done/000-issues-archive.md >/dev/null 2>&1; git -C .plans commit -qm fixture >/dev/null 2>&1
git config aapp.issueId 30
pid="P-$(git config aapp.planId)"; aapp draft blocked-host >/dev/null 2>&1
pf="$(ls .plans/current/P"${pid#P-}"-*.md)"
sed -i -E 's/^\* \[ \] \*\*Question/* [x] **Question/' "$pf"; git -C .plans commit -qam prep >/dev/null 2>&1
aapp freeze-start "$pid" >/dev/null 2>&1
dpid="$(git config aapp.planId)"
out="$(aapp issue hotfix "Needs a redesign" file lib/big.sh plan 2>&1)"; rc=$?
if [ "$rc" -eq 0 ] && grep -qF '| #30 |' .plans/ISSUES.md && grep -F '| #30 |' .plans/ISSUES.md | grep -qF "🔵 \`Planned\`" && \
   grep -F '| #30 |' .plans/ISSUES.md | grep -qF "[P-${dpid}](current/P${dpid}-" && ! grep -q '#30' .plans/issues_road_map.md && \
   grep -q '^\* \*\*Blocked On:\*\* #30' "$pf" && ls .plans/current/P"${dpid}"-*.md >/dev/null 2>&1; then
  ok "test_hotfix_plan_token_promotes"
else
  bad "test_hotfix_plan_token_promotes" "rc=$rc out=$out row=$(grep '#30' .plans/ISSUES.md)"
fi
sed -i '/^## 📋/i ## 🧱 Plan Blockers\n- [ ] #31 -> Provider pick (blocks X)\n' .plans/issues_road_map.md
mkdir -p .agents/skills/aapp-issue-tracker
printf '%s\n' '#!/bin/sh' 'if [ "$AAPP_ACTION" = next-blocker ]; then echo "{\"id\": \"#30\"}"; exit 0; fi' 'exit 1' > .agents/skills/aapp-issue-tracker/run
chmod +x .agents/skills/aapp-issue-tracker/run
out="$(aapp issue fix next-blocker file lib/big.sh "big dependency" 2>&1)"; rc=$?
if [ "$rc" -eq 0 ] && [ -f .plans/current/fix-30.md ]; then
  ok "test_provider_next_blocker_claims"
else
  bad "test_provider_next_blocker_claims" "rc=$rc out=$out"
fi

out="$(aapp issue fix 30 file lib/extra.sh "extra dependency" 2>&1)"; rc=$?
if [ "$rc" -eq 0 ] && grep -qF '`lib/big.sh`' .plans/current/fix-30.md && grep -qF '`lib/extra.sh`' .plans/current/fix-30.md && \
   grep -qxF '* **Commits:** none' .plans/current/fix-30.md && git -C .plans log -1 --format=%s | grep -qxF "fix(files): #30"; then
  ok "test_fix_adds_files_to_open_mini_plan"
else
  bad "test_fix_adds_files_to_open_mini_plan" "rc=$rc out=$out"
fi

echo "== done of a promoted plan unblocks (P-52) =="
cd "$R/hp" || exit 1
rm -f .agents/skills/aapp-issue-tracker/run
aapp issue fix 30 abort >/dev/null 2>&1
dpf="$(ls .plans/current/P"${dpid}"-*.md)"
SHA="$(git rev-parse --short HEAD)"
sed -i -E "s|src/path/to/file\.ext|src/redesign.py|g; /src\/path\/to\/new_file\.ext/d" "$dpf"
sed -i -E 's/^\* \[ \] \*\*Question/* [x] **Question/' "$dpf"
sed -i -E "s/^\* \*\*Commits:\*\*.*/\* \*\*Commits:\*\* \`$SHA\` ($(git rev-parse --abbrev-ref HEAD))/" "$dpf"
git -C .plans commit -qam "prepare P-$dpid" >/dev/null 2>&1
aapp active clear >/dev/null 2>&1
aapp freeze-start "P-$dpid" >/dev/null 2>&1
aapp done "P-$dpid" >/dev/null 2>&1; rc=$?
if [ "$rc" -eq 0 ] && grep -qxF "* **Status:** ⚡ In Development" "$pf" && ! grep -q '^\* \*\*Blocked On:\*\*' "$pf" && \
   git -C .plans show --name-only --format= HEAD | grep -qx "current/$(basename "$pf")"; then
  ok "test_done_of_promoted_plan_unblocks"
else
  bad "test_done_of_promoted_plan_unblocks" "rc=$rc $(grep -E '^\* \*\*(Status|Blocked On)' "$pf" | tr '\n' ' ')"
fi

echo "== hotfix by scope, stash, no stall (P-52, single checkout) =="
init_sandbox_project "$R/st"
cd "$R/st" || exit 1
printf '%s\n' '# Issues' '' '| # | Sev | Type | Date | Location | Symptom / Problem | Target Plan / Fix | Status |' '| :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- |' '| #10 | `Low` | `CORE` | 2026-10-01 | `src/dirty.py` | Old defect. | Fix it. | 🟡 `Incubated` |' > .plans/ISSUES.md
printf '%s\n' '# 🗺️ Issue Work Queue' '' '## 📋 Queued' '- [ ] #10 -> Old defect.' > .plans/issues_road_map.md
printf '%s\n' '# Archive' '' '| # | Sev | Type | Date Opened | Date Resolved | Target Commit / Release | Plan / Resolution Summary |' '| :--- | :--- | :--- | :--- | :--- | :--- | :--- |' > .plans/done/000-issues-archive.md
git -C .plans add ISSUES.md issues_road_map.md done/000-issues-archive.md >/dev/null 2>&1; git -C .plans commit -qm fixture >/dev/null 2>&1
git config aapp.issueId 20; git config aapp.issueFixWait 0
sid="P-$(git config aapp.planId)"; aapp draft scope-host >/dev/null 2>&1
sf="$(ls .plans/current/P"${sid#P-}"-*.md)"
sed -i -E "s|src/path/to/file\.ext|src/host.py|g; s|src/path/to/new_file\.ext|src/other.py|g" "$sf"
sed -i -E 's/^\* \[ \] \*\*Question/* [x] **Question/' "$sf"; git -C .plans commit -qam prep >/dev/null 2>&1
mkdir -p src; printf 'a1 = 1\na2 = 2\na3 = 3\na4 = 4\na5 = 5\n' > src/host.py; echo "o=1" > src/other.py; echo "d=1" > src/dirty.py
git add src CHANGELOG.md && git commit -qm "base files" --no-verify >/dev/null 2>&1
aapp freeze-start "$sid" >/dev/null 2>&1
sed -i 's/^a5 = 5$/a5 = 50/' src/host.py; echo "o=2" > src/other.py
out="$(aapp issue hotfix "Bug in host" file src/host.py 2>&1)"; rc=$?
if [ "$rc" -eq 0 ] && [ -z "$(git status --porcelain -- src/host.py)" ] && [ -n "$(git status --porcelain -- src/other.py)" ] && \
   git rev-parse -q --verify refs/aapp/stash/hotfix-20 >/dev/null && git stash list | grep -qF "aapp-rebase-hotfix-20-"; then
  ok "test_hotfix_own_file_stashes_only_its_files"
else
  bad "test_hotfix_own_file_stashes_only_its_files" "rc=$rc out=$out status=$(git status --porcelain | tr '\n' ' ')"
fi
aapp issue fix next-blocker >/dev/null 2>&1
if ( cd .workspace/fix-20 && .githooks/blast-radius-guard src/host.py >/dev/null 2>&1 ); then
  ok "test_mini_plan_edits_file_listed_by_blocked_plan"
else
  bad "test_mini_plan_edits_file_listed_by_blocked_plan" "guard refused src/host.py"
fi
cout="$(cd .workspace/fix-20 && sed -i 's/^a1 = 1$/a1 = 10/' src/host.py && git add src/host.py && \
        aapp commit "fix: host bug (#20)" changelog "the host bug is fixed" 2>&1)"; rc_c=$?
out="$(aapp issue close 20 2>&1)"; rc=$?
[ "$rc_c" -eq 0 ] || echo "       commit: $(echo "$cout" | grep -E '❌|Staged|plan' | head -3 | tr '\n' ' ')"
if [ "$rc_c" -eq 0 ] && [ "$rc" -eq 0 ] && grep -qx 'a1 = 10' src/host.py && grep -qx 'a5 = 50' src/host.py && \
   ! git rev-parse -q --verify refs/aapp/stash/hotfix-20 >/dev/null && ! git stash list | grep -qF "aapp-rebase-hotfix-20-" && grep -qxF "* **Status:** ⚡ In Development" "$sf"; then
  ok "test_close_reapplies_stash_on_top_of_fix"
else
  bad "test_close_reapplies_stash_on_top_of_fix" "rc=$rc_c/$rc out=$out host=$(tr '\n' '|' < src/host.py)"
fi

echo "== the fix writes its own changelog entry (P-66) =="
init_sandbox_project "$R/ce"
cd "$R/ce" || exit 1
mkdir -p src && echo "c=1" > src/ce.sh && git add src CHANGELOG.md && git commit -qm "base" --no-verify >/dev/null 2>&1
printf '%s\n' '# Issues' '' '| # | Sev | Type | Date | Location | Symptom / Problem | Target Plan / Fix | Status |' '| :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- |' \
  '| #3 | `Low` | `CORE` | 2026-10-11 | `src/ce.sh` | The symptom, not a changelog line. |  | 🟡 `Incubated` |' > .plans/ISSUES.md
printf '%s\n' '# 🗺️ Issue Work Queue' '' '## 📋 Queued' '- [ ] #3 -> Symptom.' > .plans/issues_road_map.md
printf '%s\n' '# Archive' '' '| # | Sev | Type | Date Opened | Date Resolved | Target Commit / Release | Plan / Resolution Summary |' '| :--- | :--- | :--- | :--- | :--- | :--- | :--- |' > .plans/done/000-issues-archive.md
git -C .plans add ISSUES.md issues_road_map.md done/000-issues-archive.md >/dev/null 2>&1; git -C .plans commit -qm fixture >/dev/null 2>&1
git config aapp.issueId 4; git config aapp.issueFixWait 0
aapp issue fix 3 >/dev/null 2>&1
if grep -qxF '* **Changelog:** Fixed:' .plans/current/fix-3.md && ! grep -qF 'The symptom' .plans/current/fix-3.md; then
  ok "test_fix_opens_with_empty_changelog"
else
  bad "test_fix_opens_with_empty_changelog" "line=$(grep 'Changelog:' .plans/current/fix-3.md)"
fi
out="$(aapp issue close 3 2>&1)"; rc=$?
if [ "$rc" -ne 0 ] && grep -qE '^\| #3 \|' .plans/ISSUES.md && [ -f .plans/current/fix-3.md ]; then
  ok "test_close_refuses_without_fix_entry"
else
  bad "test_close_refuses_without_fix_entry" "rc=$rc out=$out"
fi
( cd .workspace/fix-3 && echo "c=2" > src/ce.sh && git add src/ce.sh && \
  aapp commit "fix: ce (#3)" changelog "the ce helper keeps its value" >/dev/null 2>&1 )
out="$(aapp issue close 3 2>&1)"; rc=$?
if [ "$rc" -eq 0 ] && grep -E '^\| #3 \|' .plans/done/000-issues-archive.md | grep -qF "| the ce helper keeps its value |"; then
  ok "test_close_resolution_is_changelog_entry"
else
  bad "test_close_resolution_is_changelog_entry" "rc=$rc out=$out row=$(grep -E '^\| #3 \|' .plans/done/000-issues-archive.md)"
fi

echo "== list over the records (P-92) =="
init_sandbox_project "$R/rec"
cd "$R/rec" || exit 1
git config aapp.offlineEnabled false
{ printf '%s\n' '# Issues' '' '| # | Sev | Type | Date | Location | Symptom / Problem | Target Plan / Fix | Status |' '| :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- |'
  printf '%s\n' '| #1 | `Medium` | `CLI` | 2026-10-01 | `src/a.sh` | First symptom, queued urgently, with a long text that runs well past the width of a narrow terminal pane to show wrapping. |  | 🟡 `Incubated` |'
  printf '%s\n' '| #2 | `Low` | `CORE` | 2026-10-02 | `src/b.sh` | Second symptom, queued. |  | 🟡 `Incubated` |'
  printf '%s\n' '| #3 | `High` | `HOOK` | 2026-10-03 | `src/c.sh` | Third symptom, not queued. |  | 🟡 `Incubated` |'
} > .plans/ISSUES.md
printf '%s\n' '# 🗺️ Issue Work Queue' '' '## 🧱 Plan Blockers' '' '## 📋 Queued' '' '### 🔺 Urgent' \
  '- [ ] #1 -> First symptom, queued urgently, with a long text that runs well past the width of a narrow terminal pane to show wrapping. (queued 2026-10-04)' \
  '' '### Normal' '- [ ] #2 -> Second symptom, queued. (queued 2026-10-05)' '' '### Low' > .plans/issues_road_map.md
git -C .plans add -A >/dev/null 2>&1; git -C .plans commit -qm fixture --no-verify >/dev/null 2>&1
out="$(aapp issue list 2>&1)"
want='  #1  Medium  Incubated  logged 2026-10-01  queued 2026-10-04 (Urgent)
        First symptom, queued urgently, with a long text that runs well past the
        width of a narrow terminal pane to show wrapping.
  #2  Low  Incubated  logged 2026-10-02  queued 2026-10-05 (Normal)
        Second symptom, queued.
  #3  High  Incubated  logged 2026-10-03
        Third symptom, not queued.'
if [ "$out" = "$want" ]; then
  ok "test_list_layout"
else
  bad "test_list_layout" "$(diff <(printf '%s\n' "$want") <(printf '%s\n' "$out"))"
fi

print_test_summary "$PASS" "$FAIL"
