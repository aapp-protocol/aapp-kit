# 🗺️ Plan P-221: Group Done Checks Before Merge
* **Created:** 2026-11-24 | **Last Refined:** 2026-11-24
* **Target Issue / Milestone:** #282
* **Plan ID:** P-221
* **Changelog:** Changed: Group Done Checks Before Merge
* **Commit Mode:** microcommits
* **Changelog Mode:** plan
* **Status:** ✅ Done
* **Base:** `55e86037` (develop)
* **Worktree:** .workspace/P221 (plan/P221-group-done-checks-before-merge)
* **Commits:** `9a26a275`
<!-- AAPP-PROTOCOL:START v0.9.0 -->
<!-- AAPP-PROTOCOL:END -->

---

## 1. Context & Architectural Goal
`aapp plan done <group>` currently runs `AAPP::Plan::group_done_prepare` before `has_changes`, `tdd_gate`, `commits_gate`, `Governance::check_gate`, and `ig_preflight`. `group_done_prepare` releases active-plan buffers across worktrees, creates `.workspace/P<n>`, merges the parent branch into the feature branch, and writes the `Worktree` header field. If a later check or the `pre-done` gate hook vetoes, those mutations remain on disk and on the feature branch.

Per `docs/reference/04-plugin-and-hook-engine.md`, `pre-done` is a **pre-mutation quality gate** (never an `on-*` action delegate): on success (`0`, or `2` with warning) the verb proceeds; on failure (`1` / `124` in `gate` mode) the verb must abort with **no state changes left behind**, while still evaluating the merged result on `pre-done`.

**Goal:** Run every read-only check before any mutation, record pre-merge state when `group_done_prepare` merges the parent into the feature branch for `pre-done`, and roll back the merge, worktree, `Worktree` header, and released buffers if `pre-done` (or any post-merge step before archive) fails.

---

## 2. Technical Blueprint

### 2.1 Split `group_done_prepare` into check, prepare, and rollback (`lib/AAPP/Plan.pm`)
1. **`group_done_check($gf, $gid)` (read-only):**
   - Verifies no open members (`member_file`), valid `Feature Branch` (`$fb`) and parent (`$pref`), `$fb` is not checked out elsewhere, `.workspace/P<n>` (if it already exists) is on `$fb` with no uncommitted changes, and `group_docs_check` passes for `ARCHITECTURE.md` and `.agents/CODEMAP.md`.
2. **`group_done_prepare($gf, $gid)` (mutating, returns `($rc, $prep)`):**
   - Captures `$prep = { wt => $wt, fb => $fb, created_wt => 0, pre_merge_sha => undef, prev_worktree => ..., released => [] }`.
   - Releases active-plan buffers holding `$gid` in other worktrees, recording each `{ buf, prev }` in `$prep->{released}`.
   - Creates `.workspace/P<n>` if absent (`created_wt => 1`) and links the kit.
   - Records the feature branch tip (`pre_merge_sha`) before calling `_merge_in($wt, $pref)` (if `$pref` is not already an ancestor of `$fb`).
   - Records the existing `Worktree` header value (or `undef`), writes `Worktree: $wt_rel ($fb)`, and writes `$gid` to `.workspace/P<n>`'s active buffer.
3. **`group_done_rollback($gf, $gid, $prep)`:**
   - If `$prep->{pre_merge_sha}` was recorded and `$fb` advanced, resets `$fb` (`git reset --hard $prep->{pre_merge_sha}` in `$wt`, or `update-ref` before removing `$wt`).
   - If `$prep->{created_wt}`, removes `.workspace/P<n>` via `drop_worktree($wt)`; otherwise restores its previous active buffer if any.
   - Restores `Worktree:` in `$gf` (to `$prep->{prev_worktree}`, or removes the field if it was absent).
   - Restores every `{ buf, prev }` in `$prep->{released}`.

### 2.2 Reorder `AAPP::Runner::Plan::Done::run` (`lib/AAPP/Runner/Plan/Done.pm`)
For a group plan (`$d{group}`):
1. Run `protocol_check`, `open_requests`, and `group_done_check($pf, $d{pid})`.
2. Check uncommitted changes if `.workspace/P<n>` already exists, then run `tdd_gate`, `commits_gate` (resolving `$fb` when `Worktree` is not yet set), and `Governance::check_gate('done', $d{pid}, $pf)`.
3. Set `@{$ig}{qw(do mode)} = (1, 'ff')` and run `ig_preflight($pf, $d{pid}, $ig)` (resolving `$br` from `Feature Branch` when `Worktree` is unset and skipping the `is_ancestor($t, $br)` check for groups since `group_done_prepare` merges `$t` into `$fb`).
4. Run `my ($rc, $prep) = AAPP::Plan::group_done_prepare($pf, $d{pid})`, refresh `AAPP::State::forget($pf)`, populate `$d{wt}` / `$d{wt_br}` / `$d{wt_rel}`, and call `read_commits(\%d)` so `pre-done` sees the merged tip SHA and worktree.
5. Run `$result = archive(\%d)`. If `$result != RETURN_OK` before the archive commit lands, call `AAPP::Plan::group_done_rollback($pf, $d{pid}, $prep)` before `ig_release($ig, $result)`.

### 🔄 Migration & Compatibility Strategy
- **Compatibility Mode**: `Clean Break`
- **Fallback Inventory**: `None (Clean Break)`

---

## 🔨 3. Implementation Steps & Execution Checklist

### 🧪 Required Tests (Failure & Boundary Assertions)
- [x] `t/core/integrate.t::test_group_done_checks_before_merge` -> `tdd_gate`, `commits_gate`, and governance refusals happen before releasing buffers, creating `.workspace/P<n>`, or merging the parent into the feature branch
- [x] `t/core/integrate.t::test_group_done_veto_rolls_back_parent_merge` -> with parent commits ahead of the feature branch, a `pre-done` veto resets the feature branch to its pre-merge commit, removes a newly created worktree, restores `Worktree` and released buffers, and a subsequent run lands the group

### Phase 1: Split check, prepare, and rollback
- [x] Task 1.1: Extract `group_done_check`, update `group_done_prepare` to return `($rc, $prep)`, and add `group_done_rollback` in `lib/AAPP/Plan.pm`.
- [x] Task 1.2: Allow `commits_gate` and `ig_preflight` to resolve a group's `Feature Branch` before `Worktree` is written.

### Phase 2: Reorder `Done::run`
- [x] Task 2.1: Reorder `AAPP::Runner::Plan::Done::run` in `lib/AAPP/Runner/Plan/Done.pm` so all read-only checks and `ig_preflight` precede `group_done_prepare`, refresh `%d` for `pre-done`, and invoke `group_done_rollback` when `archive` fails before archiving.

### Phase 3: Verification & Documentation
- [x] Task 3.1: Add `test_group_done_checks_before_merge` and `test_group_done_veto_rolls_back_parent_merge` in `t/core/integrate.t` and register them in `lib/docs/core/integrate.md`.
- [x] Task 3.2: Run `prove -l t/core/integrate.t t/verb/plan/done.t` and `./aapp test strict quiet`.
- [x] Task 3.3: Log every finding outside the Target Files as an issue (`aapp issue log`); none stays in chat only.

---

## 💥 4. Blast Radius & System Boundaries

### 📂 Target Files (Modifications & Additions)
- [ ] `lib/AAPP/Plan.pm` -> Split `group_done_prepare` into `group_done_check`, `group_done_prepare`, and `group_done_rollback`; support pre-prepare `Feature Branch` lookup in `ig_preflight`.
- [ ] `lib/AAPP/Runner/Plan/Done.pm` -> Run all read-only checks before `group_done_prepare`, refresh `%d` before `pre-done`, and roll back on `archive` failure.
- [ ] `t/core/integrate.t` -> Add `test_group_done_checks_before_merge` and `test_group_done_veto_rolls_back_parent_merge`.
- [ ] `lib/docs/core/integrate.md` -> Document the two new test assertions under `## Tests`.

### 🛑 Out of Bounds (Do Not Touch)
- [ ] `lib/AAPP/Hook.pm` -> Hook dispatch contract is unchanged.
- [ ] `lib/AAPP/GroupDocs.pm` -> Section drift checks are unchanged.

---

## ❓ 5. Open Questions (Optional / Gate)
*(None — design is fully specified)*

---

## 📦 6. Change Log & Refinement History
* **2026-11-24:** Plan implementation completed and archived to done/.
* **2026-11-24:** Plan activated into ⚡ In Development via start.
* **2026-11-24:** Plan locked and frozen into 🔷 Frozen via freeze.
* **2026-11-24:** Plan initialized from `#282`.
* **2026-11-24:** Refined §1–§4: run read-only checks before `group_done_prepare` and roll back parent merge, worktree, header, and buffers on `pre-done` veto or post-merge failure.
* **2026-11-24:** Implemented §3 tasks; `./aapp test strict quiet` passed (79/79 files, 1148/1148 tests).

