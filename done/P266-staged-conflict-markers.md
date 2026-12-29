# 🗺️ Plan P-266: Staged Conflict Markers
* **Created:** 2026-12-29
* **Last Refined:** 2026-12-29
* **Target Issue:** #353
* **Plan ID:** P-266
* **Changelog:** Fixed: `aapp plan rebase` and `aapp group merge` refuse a staged file that still has conflict markers, naming its lines
* **Commit Mode:** microcommits
* **Changelog Mode:** plan
* **Status:** ✅ Done
* **Base:** `bcceb749` (develop)
* **Worktree:** .workspace/P266 (plan/P266-staged-conflict-markers)
* **Commits:** `7c35cb04`
<!-- AAPP-PROTOCOL:START v0.9.0 -->
<!-- AAPP-PROTOCOL:END -->

---

## 1. Context & Architectural Goal
`aapp plan rebase` and `aapp group merge` leave a conflict waiting and go on once its files are staged. A file staged with its conflict markers still in it is accepted, and the markers are committed to the plan or feature branch. No hook looks for them. Putting the uncommitted work back already refuses leftover markers.

**Goal:** a conflicting file is resolved when it is staged and its staged content holds no conflict marker. Both commands ask one check.

---

## 2. Technical Blueprint

### The user's flow
A run with a marker left is refused, exit 1, nothing continued or committed:

```text
The rebase in .workspace/P3 still has conflict markers in staged files:
     lib/widget.pl (lines 12, 40)
   Resolve these files there and 'git add' (or 'git rm') them; do not commit.
   Then run 'aapp plan rebase P-3' again, or 'aapp plan rebase P-3 abort' to undo the rebase.
```

`aapp group merge` says the same of the merge, with its own closing lines.

### The check
- **Which files:** those that conflicted, from the index's resolve-undo record (`git ls-files --resolve-undo -z`), which `git add` and `git rm` fill in a rebase and in a merge. A file that did not conflict is never checked, so a doc or test with intended marker lines passes.
- **What is read:** the staged content, not the file on disk. A file corrected on disk but not staged again would still be committed with its markers.
- **What counts:** a line opening a conflict, as `_marker_lines` matches it now (`<<<<<<<` alone or followed by a space, at the line's start).
- **Deleted and binary files:** a file no longer in the index is resolved; a binary file has no marker line. Staging is enough for both, as before.
- **Order:** unmerged files are refused first, as now; then markers.

### The modules
- `AAPP::Git::Tree::marker_lines($text)`: the one matcher; `AAPP::Rebase::_marker_lines` reads its file and asks it.
- `AAPP::Git::Tree::staged_markers(\%opt)` -> array ref of `{ path, lines }`: the files that conflicted and whose staged content holds a marker. A git failure is returned as a failure, and the callers then refuse.
- `AAPP::Rebase::resume` and `AAPP::Runner::Group::Merge::_conclude` refuse on a non-empty list.

### Limits
- A file that conflicted and holds an intended line of this form is refused. The way on is git's own: `git rebase --continue` or `git commit` in the worktree; the command run again picks that up.
- A rebase or merge finished by hand with git is not checked.

### 🔄 Migration & Compatibility Strategy
- **Compatibility Mode**: `Clean Break` (Default)
- **Fallback Inventory**: `None (Clean Break)`

---

## 🔨 3. Implementation Steps & Execution Checklist

### 🧪 Required Tests (Failure & Boundary Assertions)
> Each new or altered assertion is seen failing before its task's code; the number is its task.

- [x] `t/core/git/tree.t::test_staged_markers` -> asserts only files that conflicted are listed, with their lines, from the staged content; a deleted and a binary file are not (1.1)
- [x] `t/core/rebase.t::test_resume_refuses_staged_markers` -> asserts the file and lines are named, the rebase still waits, the branch is unchanged; once resolved it finishes (1.2)
- [x] `t/verb/plan/rebase.t::test_rebase_refuses_staged_markers` -> asserts exit 1, the file, lines and both commands named, the plan untouched (1.2)
- [x] `t/verb/group.t::test_merge_refuses_staged_markers` -> asserts the merge still waits, also when the file is corrected on disk but not staged again; once staged it is committed (1.3)

### Phase 1: The check and its callers
- [x] Task 1.1: `AAPP::Git::Tree`: `marker_lines`, `staged_markers`. The test, seen failing first, in a rebase and in a merge.
- [x] Task 1.2: `AAPP::Rebase::resume`, and `_marker_lines` over the shared matcher. The tests, seen failing first. Checked unchanged: the other tests of `t/core/rebase.t` and `t/verb/plan/rebase.t`.
- [x] Task 1.3: `aapp group merge` (`_conclude`). The test, seen failing first. Checked unchanged: `test_merge_conflict_kept_then_finished`; a merge finished by hand is picked up by the next run.

### Phase 2: Documentation & Verification
- [x] Task 2.1: Contracts, each with its test lines: `lib/docs/core/git.md`, `lib/docs/core/rebase.md`, `lib/docs/verbs/plan.md`, `lib/docs/verbs/group.md`.
- [x] Task 2.2: User pages: `docs/reference/02-cli-commands-and-verbs.md`, `docs/reference/10-integration-and-rebase.md`, `CHEATSHEET.md`.
- [x] Task 2.3: `ARCHITECTURE.md` (the rebase and feature-branch merge sections) and `.agents/CODEMAP.md`.
- [x] Task 2.4: Run the test files of Phase 1, then the full `aapp test`; all pass.
- [x] Task 2.5: Log every finding outside the Target Files as an issue (`aapp issue log`); none stays in chat only.

---

## 💥 4. Blast Radius & System Boundaries

### 📂 Target Files (Modifications & Additions)
> **Rule for Execution Agent:** You are strictly forbidden from modifying any files outside of this explicit list without prior human approval.
- [ ] `lib/AAPP/Git/Tree.pm` -> `marker_lines`, `staged_markers`.
- [ ] `lib/AAPP/Rebase.pm` -> `resume` refuses staged markers.
- [ ] `lib/AAPP/Runner/Group/Merge.pm` -> `_conclude` refuses staged markers.
- [ ] `t/core/git/tree.t` -> `test_staged_markers`.
- [ ] `t/core/rebase.t` -> `test_resume_refuses_staged_markers`.
- [ ] `t/verb/plan/rebase.t` -> `test_rebase_refuses_staged_markers`.
- [ ] `t/verb/group.t` -> `test_merge_refuses_staged_markers`.
- [ ] `lib/docs/core/git.md` -> The two subs and their test.
- [ ] `lib/docs/core/rebase.md` -> What resolved means; the test.
- [ ] `lib/docs/verbs/plan.md` -> `rebase`: failure modes, effects, test.
- [ ] `lib/docs/verbs/group.md` -> `merge`: failure modes, test.
- [ ] `docs/reference/02-cli-commands-and-verbs.md` -> `plan rebase`, `group merge`.
- [ ] `docs/reference/10-integration-and-rebase.md` -> Resolving a conflict; the group merge.
- [ ] `CHEATSHEET.md` -> The two rows.
- [ ] `ARCHITECTURE.md` -> The rebase and merge sections.
- [ ] `.agents/CODEMAP.md` -> The `Git` entry.

### 🧪 Required Test Files
> Test files that must prove this plan's failure cases. Frozen with the blast radius.

- [ ] `t/core/git/tree.t`
- [ ] `t/core/rebase.t`
- [ ] `t/verb/plan/rebase.t`
- [ ] `t/verb/group.t`

### 🛑 Out of Bounds (Do Not Touch)
- [ ] `.githooks/` -> No marker check at commit time.
- [ ] `lib/AAPP/GroupDocs.pm` -> `group refresh` has its own markers and check.

---

## ❓ 5. Open Questions (Optional / Gate)
*(None — design is fully specified)*

---

## 📦 6. Change Log & Refinement History
* **2026-12-29:** Plan implementation completed and archived to done/.
* **2026-12-29:** Plan frozen and activated into ⚡ In Development via freeze-start.
* **2026-12-29:** Drafted from #353.
* **2026-12-29:** Blueprint written.
