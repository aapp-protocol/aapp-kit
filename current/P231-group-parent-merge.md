# 🗺️ Plan P-231: Group Parent Merge
* **Created:** 2026-12-14 | **Last Refined:** 2026-12-14
* **Target Issue / Milestone:** #307
* **Plan ID:** P-231
* **Changelog:** Added: `aapp group merge <gid>` brings the parent into a group's feature branch, conflicts included; `group done` names it on a conflict and cleans up from any checkout
* **Commit Mode:** microcommits
* **Changelog Mode:** plan
* **Status:** ⚡ In Development
* **Base:** `f9e3fd3a` (develop)
* **Worktree:** .workspace/P231 (plan/P231-group-parent-merge)
* **Commits:** `2388e9bd`, `588a913e`, `3cf0db57`, `faa773d7`, `2c813a3a`
<!-- AAPP-PROTOCOL:START v0.9.0 -->
<!-- AAPP-INVARIANTS v0.9.0 -->
> ### ⚡ Critical Execution Invariants (Read Before Writing Code)
> 1. **Blast Radius Lock**: You are strictly confined to the files listed under `### 📂 Target Files`. If write-guard refuses an edit, **do NOT bypass it** with shell scripts or sed — ask the user to add the file to Target Files first.
> 2. **Changelog Requirement**: Every commit touching source code **must** update `CHANGELOG.md` (or `.plans/CHANGELOG.md`). Run syntax checks and automated tests *before* updating the changelog.
> 3. **Attribution Trailer**: Respect configured repo attribution (`git config aapp.aiAttribution`: `none | lax | strict | notes`). When operating in `lax` or `strict` mode, AI commits must carry standard emailless semantic trailers (`AI-Agent:`, `AI-Vendor:`, `AI-Model:`). Synthetic emails are forbidden.
> 4. **Plan-Bound Commits**: Commit implementation with `aapp commit [ note "<text>" ] [ agent <Agent> vendor <Vendor> model <Model> ] "<msg>"` (or set `AAPP_AGENT_*`) so the plan records its commits. Never stage or commit the plan file yourself — the helper commits it alone. `aapp done` archives only recorded work.
> 5. **Mid-Execution Bugs**:
>    - *Non-blocking* (a bug, gap or stale text, including outside your Target Files): do not fix it; log it as an issue (`aapp issue log <sev> <type> file <path> [ file <path> ]... "<symptom>"`) and continue your plan.
>    - *Blocking and unrelated to this plan's change* (even in one of your own Target Files): run `aapp issue hotfix file <path> [ file <path> ]... "<symptom>"` (`plan` after `hotfix` when it clearly needs its own plan) and stop; it logs the issue, queues it and blocks this plan (in a single checkout it also stashes your uncommitted work in those files). The fix runs in the main checkout (`aapp issue fix next-blocker`).
>    - *Caused by this plan's change, or in code it must rewrite anyway*: that is plan work; fix it here.
> 6. **User Documentation Sync**: If your implementation introduces or alters user-facing behavior, CLI commands/options, configuration flags, or operational workflows, you **must** update documentation in accordance with the locations and conventions defined in `.agents/PROJECT.MD` (e.g. `MANUAL.md`, `README.md`, or `docs/`). End users and adopters must never be left guessing about new or changed system behavior. Documentation files and `.agents/PROJECT.MD` are always-allowed workspace invariants.
> 7. **Architecture & Codemap Sync**: If your implementation introduces new files, functions, CLI verbs, or alters architectural boundaries, you **must** update `ARCHITECTURE.md` and `.agents/CODEMAP.md` (or repo-root `CODEMAP.md`). Both files are always-allowed workspace invariants. A group member (`* **Group:**`) leaves both to its group plan's `## Architecture & Codemap` section, which the group's `done` applies.
> 8. **Fail-Closed Invariant**: Silent fallbacks (`|| true`, `|| pwd`, unchecked defaults, empty catch blocks) are strictly prohibited. Every operation must fail closed with a clear diagnostic unless a fallback is explicitly justified in code comments and registered under §2's Fallback Inventory.
> 9. **Execution Scratchpad (Optional Helper)**: Use `.plans/pickup/scratch/<plan-id>.md` as a shared working board when a task benefits from it—jotting notes, edge cases, or breaking a large §3 task into micro-tasks to resume across sessions or delegate to subagents (tick the §3 task only once its micro-tasks are verified). Check it when resuming if non-empty, and update its `Handoff State` before yielding. Out-of-scope findings still follow Invariant 5 at once, and anything that must last goes into the plan or a commit before done/abort removes the file; never cite the scratch file in a plan, a commit or the changelog.
> 10. **Project Rules**: Apply every rule in `.agents/PROJECT.MD` while implementing: its conventions, checks and documentation targets bind this plan as much as the invariants above.
<!-- AAPP-PROTOCOL:END -->

---

## 1. Context & Architectural Goal
A group's feature branch takes its parent by merge: `group done` merges it in `.workspace/P<n>` (`group_done_prepare`), and `issue close` merges it early for a blocked member (`Plan::group_merge_parent`). Both only handle a clean merge. On a conflict, `done` refuses with "resolve it on the feature branch" and no command does that; `aapp plan rebase <group>` refuses with "rebased like any branch", which is wrong for a group. A worktree made by hand at `.workspace/P<n>` is reused by `done` without the kit links, so its test gate fails there. `done` run from inside `.workspace/P<n>` removes that worktree first; its later "branch in parent" check then runs git in a deleted directory, fails, and warns that the branch is not merged when it is.

Goal: one command brings the parent into a feature branch, clean or conflicting; `done` names it; cleanup checks from the main checkout and tells a failed check from unmerged work.

---

## 2. Technical Blueprint

### 2.1 `aapp group merge <gid>`
- A new group word, `lib/AAPP/Runner/Group/Merge.pm`, in `@WORDS` (and `@NOUN_EVENTS`: it fires `pre-group`/`post-group`).
- Refused, nothing changed: not a group; a group not in development; a `parent` landing group (no feature branch); the feature branch missing; uncommitted tracked changes in `.workspace/P<n>`.
- Works in `.workspace/P<n>` on the feature branch: created with the kit links when missing, relinked when present (2.3).
- The parent already in the feature branch: "nothing to merge", rc OK.
- A clean merge: through `Plan::group_merge_parent` (hooks off, as `done` and `issue close` merge). Message: `Merged '<parent>' into '<feature>' (<sha>).`; a step line names the members in development, each to rebase with `aapp plan rebase <id>`.
- A conflict: the merge stays in progress in `.workspace/P<n>`. Refusal lists the conflicted files, then: resolve them, `git add` them, run `aapp group merge <gid>` again.
- Run again with the merge in progress (`MERGE_HEAD` present): files still unmerged are refused, named; none left, it commits the merge (`--no-edit`, hooks off) and ends as a clean merge does.
- `AAPP::Git::Tree::merge` gains `keep => 1`: a conflict is left in place, not aborted. One merge function; `group_merge_parent` passes `keep` through.

### 2.2 The commands that point to it
- `aapp plan rebase <group>`: refused, naming `aapp group merge <gid>` (a feature branch takes its parent by merge).
- `group done`'s merge refusal names the conflicted files and `aapp group merge <gid>`.
- `issue close`'s warning when the parent does not merge cleanly names `aapp group merge <gid>`.

### 2.3 `group done` on an existing worktree
- `group_done_prepare` runs `link_kit` on `.workspace/P<n>` whether it created it or not (`link_kit` adds only missing links). `group merge` reuses the same step: one helper prepares the group worktree for both.

### 2.4 Cleanup
- `ig_cleanup` runs its git calls (ancestor check, branch delete) from the main checkout (`dir => primary_root`), so `done` from inside the worktree it removes works.
- A check git could not run: `[Cleanup] Could not check whether '<br>' is in '<t>': <git error>; the branch is kept.`
- A branch with commits not in the target:
  ```
  [Cleanup] '<br>' has <n> commits not in '<t>'; the branch is kept so they are not lost.
     See them:  git log --oneline <t>..<br>
     Drop them: git branch -D <br>
  ```
- No switch deletes an unmerged branch.

### 🔄 Migration & Compatibility Strategy
- **Compatibility Mode**: `Clean Break`
- **Fallback Inventory**: `None (Clean Break)`

---

## 🔨 3. Implementation Steps & Execution Checklist

### 🧪 Required Tests (Failure & Boundary Assertions)
- [x] `t/verb/group.t::test_merge_clean_brings_parent` -> the feature branch holds the parent after `group merge`; `.workspace/P<n>` has the kit links; the members in development are named; a second run says nothing to merge
- [x] `t/verb/group.t::test_merge_conflict_kept_then_finished` -> a conflict leaves the merge in `.workspace/P<n>` and names its files; a run with files still unmerged is refused naming them; after `git add`, a run commits the merge
- [x] `t/verb/group.t::test_merge_refusals` -> not a group, not in development, a `parent` group, uncommitted changes in the worktree: refused, nothing changed
- [x] `t/verb/plan/rebase.t::test_rebase_group_names_group_merge` -> `aapp plan rebase <group>` is refused naming `aapp group merge <gid>`
- [x] `t/core/integrate.t::test_group_done_conflict_names_merge` -> a conflicting parent: `done` refuses naming the conflicted files and `aapp group merge <gid>`
- [x] `t/core/integrate.t::test_group_done_links_existing_worktree` -> a `.workspace/P<n>` made without the kit links gets them; the gate runs there
- [x] `t/core/integrate.t::test_cleanup_from_inside_worktree` -> `done` run from inside `.workspace/P<n>` removes the worktree and the merged branch, no warning
- [x] `t/core/integrate.t::test_cleanup_unmerged_branch_message` -> an unmerged branch is kept with the commit count, the `git log` and `git branch -D` lines; a check that cannot run says so

### Phase 1: The command
- [x] Task 1.1: `Tree::merge` `keep`; the group worktree helper (create or relink) shared by `group_done_prepare` and `group merge`; `group_merge_parent` passes `keep` (2.1, 2.3). Tests: `test_group_done_links_existing_worktree`.
- [x] Task 1.2: `aapp group merge <gid>` (2.1). Tests: `test_merge_clean_brings_parent`, `test_merge_conflict_kept_then_finished`, `test_merge_refusals`. Docs: `group.md` (verb).

### Phase 2: Pointers and cleanup
- [x] Task 2.1: `plan rebase <group>`, `group done`'s and `issue close`'s conflict lines name `aapp group merge <gid>` (2.2). Tests: `test_rebase_group_names_group_merge`, `test_group_done_conflict_names_merge`. Docs: `plan.md` (verb), `integrate.md` (core).
- [x] Task 2.2: `ig_cleanup` from the main checkout, its two messages (2.4). Tests: `test_cleanup_from_inside_worktree`, `test_cleanup_unmerged_branch_message`.

### Phase 3: Documentation & verification
- [x] Task 3.1: `10-integration-and-rebase.md`, `02-cli-commands-and-verbs.md`, `CHEATSHEET.md`, the AGENTS seed (a group's member blocked on a fix; a feature branch takes its parent by `aapp group merge`), `ARCHITECTURE.md` and `CODEMAP.md` (the new word).
- [x] Task 3.2: Full suite (`aapp test strict quiet`); log every finding outside the Target Files as an issue (`aapp issue log`).

---

## 💥 4. Blast Radius & System Boundaries

### 📂 Target Files (Modifications & Additions)
- [ ] `NEW FILE` -> `lib/AAPP/Runner/Group/Merge.pm` -> `aapp group merge <gid>`.
- [ ] `lib/AAPP/Runner/Group.pm` -> `merge` in `@WORDS` and `@NOUN_EVENTS`.
- [ ] `lib/AAPP/Plan.pm` -> The group worktree helper; `group_merge_parent` `keep`; `group done`'s conflict refusal; `ig_cleanup`.
- [ ] `lib/AAPP/Git/Tree.pm` -> `merge` `keep`.
- [ ] `lib/AAPP/Runner/Plan/Rebase.pm` -> A group refused, naming `aapp group merge`.
- [ ] `lib/AAPP/Issue.pm` -> `issue_bring_fix_to_groups`' warning names `aapp group merge`.
- [ ] `t/verb/group.t` -> The `group merge` tests.
- [ ] `t/verb/plan/rebase.t` -> `test_rebase_group_names_group_merge`.
- [ ] `t/core/integrate.t` -> The `group done` and cleanup tests.
- [ ] `lib/docs/verbs/group.md` -> `merge`: contract and tests.
- [ ] `lib/docs/verbs/plan.md` -> `rebase` on a group; its test.
- [ ] `lib/docs/core/integrate.md` -> The `group done` and cleanup tests.
- [ ] `docs/reference/10-integration-and-rebase.md` -> A feature branch takes its parent by `aapp group merge`; the cleanup messages.
- [ ] `docs/reference/02-cli-commands-and-verbs.md` -> `aapp group merge <gid>`.
- [ ] `CHEATSHEET.md` -> `aapp group merge <gid>`.
- [ ] `templates/seeds/AGENTS.md` -> A feature branch takes its parent by `aapp group merge`.
- [ ] `ARCHITECTURE.md` -> The group noun's `merge` word.
- [ ] `.agents/CODEMAP.md` -> `Runner/Group/Merge.pm`.

### 🛑 Out of Bounds (Do Not Touch)
- [ ] `lib/AAPP/Rebase.pm` -> Members keep rebasing onto the feature branch as they do.

### Amendments
- **R1** 2026-12-14 · P-231 · `lib/docs/core/git.md` · Git::Tree::merge gains 'keep' (a conflict left in progress) and the merge in progress is read and concluded through Tree (merging, merge_continue): its contract line and the 'no operation in progress' rule change — approved (Lorand Veres)

---

## ❓ 5. Open Questions (Optional / Gate)
* [x] **Question 1:** The word: `aapp group merge <gid>`.

---

## 📦 6. Change Log & Refinement History
* **2026-12-14:** Plan frozen and activated into ⚡ In Development via freeze-start.
* **2026-12-14:** Drafted from #307.
