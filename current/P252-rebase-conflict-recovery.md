# 🗺️ Plan P-252: Rebase Conflict Recovery
* **Created:** 2026-12-27
* **Last Refined:** 2026-12-28
* **Target Issue:** #327
* **Plan ID:** P-252
* **Changelog:** Fixed: a conflict of `aapp plan rebase` waits in the plan's worktree, naming its lines and the parent's commits; run again it finishes, `aapp plan rebase <id> abort` undoes it
* **Commit Mode:** microcommits
* **Changelog Mode:** plan
* **Status:** ⚡ In Development
* **Base:** `ae1ac99a` (develop)
* **Worktree:** .workspace/P252 (plan/P252-rebase-conflict-recovery)
* **Commits:** `73f53f47`, `f0134047`, `854f1192`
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
`aapp plan rebase` undoes a rebase that conflicts and names only the commit and the files. The conflict is gone from disk, the parent's commit it clashed with is not named, and no command leads on. The contract of `plan rebase` promises that a conflicting rebase stops with the commands to finish.

**Goal:** a conflict of `aapp plan rebase` waits in the plan's worktree to be resolved, and the same command run again finishes the rebase, as `aapp group merge` does with a merge. The message says where the conflict is, what it clashed with and what to run.

---

## 2. Technical Blueprint

### The user's flow
1. `aapp plan rebase P-3` stops on a conflict. The markers stay in `.workspace/P3`, uncommitted work stays set aside, exit 1:

```text
The rebase of plan/P3-widget onto develop waits in .workspace/P3, at 4c1d2e3 feat: widget parser:
     lib/widget.pl (lines 12, 40)
        9ab8c7d fix: widget default (#12)
     lib/old.pl (no markers: deleted or binary)
        77fe001 refactor: drop old.pl
   Resolve these files there and 'git add' (or 'git rm') them; do not commit.
   Then run 'aapp plan rebase P-3' again, or 'aapp plan rebase P-3 abort' to undo the rebase.
```

2. The person or agent resolves and stages the files, and runs `aapp plan rebase P-3` again. It continues the rebase; the next conflicting commit stops it the same way.
3. After the last commit the work set aside is put back and the plan's `* **Base:**` is updated, as in a rebase without conflicts.
4. `aapp plan rebase P-3 abort` undoes the waiting rebase: the branch is at its tip again and the work set aside is back.

### `AAPP::Git::Tree`
- `rebase($onto, { keep => 1 })`: a rebase that stops on conflicting files stays in progress. Without `keep`, or when it stops with no conflicting file, it is aborted.
- `rebase_continue(\%opt)`: `git rebase --continue` with `GIT_EDITOR=true`. It stops at the next conflict and never aborts.
- `rebase_abort(\%opt)`: `git rebase --abort`.
- `rebase` and `rebase_continue` return the same hash: `conflicts`, `stopped` and the new `commit` (the full id of the stopping commit, read from `REBASE_HEAD` before any abort). One private sub reads it for both.
- The hooks stay on: git runs `post-rewrite` once, when the rebase ends, and it maps the plan's `* **Commits:**` for every commit.

### `AAPP::Rebase`
- `rebase_onto($wt, $parent, $id, $again, { keep => 1 })`: with `keep` a conflict waits, the work stays set aside under `refs/aapp/stash/<id>` and the message is the one above. Without `keep` the rebase is undone and the work put back.
- `resume($wt, $parent, $id, $again)`: refuses while a file is unmerged, naming the files; otherwise continues the rebase, then calls `put_back`. A continue that fails without a conflict (a commit that cannot be signed) returns git's message and leaves the rebase waiting.
- `give_up($wt, $id, $again)`: `rebase_abort`, then `put_back`.
- **Resolved means staged**, not "no marker left": a file one side deleted, and a binary file, conflict without markers.
- **What it clashed with:** per file, the parent's commits that touched it since the fork (`merge-base` of the stopping commit and the parent), newest first, at most `REBASE_CLASH_COMMITS` (3, in `AAPP::Constants`), then `and <n> more`. Both messages, kept and undone, list them.
- **Marker lines:** `_marker_lines($path)` returns the line numbers that open a conflict; `_has_markers` gives way to it.

### `aapp plan rebase <id> [ abort ]`
The runner acts on what it finds in the worktree, in this order:
1. A rebase in progress: `give_up` with `abort`, else `resume`. This comes before the check for work set aside, which is also there while a rebase waits.
2. `abort` with no rebase in progress is refused; nothing changes.
3. Work still set aside: `put_back`.
4. `rebase_onto` with `keep`. It does nothing when the branch holds the parent's tip.
5. `* **Base:**` is synced.

Steps 1 (`resume`) and 3 go on to step 4. So the Base line never names a commit the branch lacks: when the parent moved while the rebase waited, or the rebase was undone by hand with git, the branch is rebased onto the parent's tip. A rebase finished by hand with `git rebase --continue` is picked up at step 3.

`moved` in the `plan rebase` event compares the plan branch, not `HEAD`, which is detached while a rebase waits.

### The other callers keep undoing
`aapp done` with `aapp.autoRebase`, a fix's or `land-now` amendment's landing, and the requester's rebase after a landing run under a lock or as a side step, so they never leave a rebase waiting.
- `done` and the requester's rebase already name `aapp plan rebase <id>`, which keeps the conflict.
- A landing (`AAPP::MiniPlan::land`) has no such command. Its refusal gives the git commands instead: `git -C <worktree> rebase <branch>`, resolve and `git add`, `git -C <worktree> rebase --continue`, then the landing's own retry command.

### 🔄 Migration & Compatibility Strategy
- **Compatibility Mode**: `Clean Break` (Default)
- **Fallback Inventory**: `None (Clean Break)`

---

## 🔨 3. Implementation Steps & Execution Checklist

### 🧪 Required Tests (Failure & Boundary Assertions)
> Each new or altered assertion is seen failing before its task's code; the number is its task.

- [ ] `t/core/git/tree.t::test_rebase_keep_continue_abort` -> asserts a kept conflict waits, continue stops at the next one or finishes, abort restores the tip (1.1)
- [ ] `t/core/rebase.t::test_kept_conflict_names_lines_and_commits` -> asserts the message names marker lines, files without markers and the parent's commits (1.2)
- [ ] `t/core/rebase.t::test_resume_refuses_unmerged_then_finishes` -> asserts an unmerged file is refused; once staged the rebase ends and the work is back (1.2)
- [ ] `t/core/rebase.t::test_give_up_restores_branch_and_work` -> asserts the branch is at its tip and the work is back (1.2)
- [ ] `t/core/rebase.t::test_rebase_conflict_leaves_branch_and_work` -> asserts altered: the undone rebase names the parent's commits too (1.2)
- [ ] `t/verb/plan/rebase.t::test_rebase_conflict_waits_then_finishes` -> asserts two conflicting commits are resolved in two runs, Base at the parent (2.1)
- [ ] `t/verb/plan/rebase.t::test_rebase_parent_moved_while_waiting` -> asserts Base names a commit the branch holds (2.1)
- [ ] `t/verb/plan/rebase.t::test_rebase_abort_undoes_waiting_rebase` -> asserts branch and work are restored; refused with no rebase in progress (2.1)
- [ ] `t/core/worktree_hooks.t::test_plan_worktree_commit_record_follows_rewrites` -> asserts altered: the record holds the new commits after a continued rebase (2.1)
- [ ] `t/verb/issue.t::test_close_rebase_conflict_names_commands` -> asserts the refusal names the git commands and the retry, both branches unchanged (2.2)

### Phase 1: The modules
- [ ] Task 1.1: `AAPP::Git::Tree`: `keep`, `commit`, `rebase_continue`, `rebase_abort`. The test, seen failing first: a kept conflict is in progress; continue stops at the next conflict with the same hash; a commit emptied by its resolution is dropped; abort puts the branch at its tip. Checked unchanged: `test_squash_merge_rebase`.
- [ ] Task 1.2: `AAPP::Rebase`: `keep`, `resume`, `give_up`, `_marker_lines`, the clash list, and `REBASE_CLASH_COMMITS` in `AAPP::Constants`. The tests, seen failing first: marker lines and parent commits named, a deleted file named without lines, the commit list cut at the limit; `resume` refuses an unmerged file with and without markers; set-aside work back after `resume` and after `give_up`; the undone rebase names the parent's commits too. Checked unchanged: the other tests of `t/core/rebase.t`.

### Phase 2: The commands
- [ ] Task 2.1: `aapp plan rebase <id> [ abort ]` in `lib/AAPP/Runner/Plan/Rebase.pm`. The tests, seen failing first: two conflicting commits resolved in two runs, uncommitted work back at the end, Base at the parent; the parent moved during the wait, Base names a commit the branch holds; `abort` restores branch and work, and is refused with no rebase in progress; with the hooks on, `* **Commits:**` holds the new commits after a continued rebase. Checked unchanged: the other tests of `t/verb/plan/rebase.t`, `t/core/integrate.t::test_auto_rebase_conflict_aborts_cleanly`.
- [ ] Task 2.2: The refusal of a landing in `lib/AAPP/MiniPlan.pm`. The test, seen failing first: `aapp issue close` on a conflicting fix names the git commands and `aapp issue close <n>`, the fix branch and the parent unchanged.

### Phase 3: Documentation & Verification
- [ ] Task 3.1: Contracts, each with its test lines: `lib/docs/core/git.md`, `lib/docs/core/rebase.md`, `lib/docs/core/worktree_hooks.md`, `lib/docs/verbs/plan.md`, `lib/docs/verbs/issue.md`.
- [ ] Task 3.2: User pages: `docs/reference/02-cli-commands-and-verbs.md`, `docs/reference/10-integration-and-rebase.md`, `CHEATSHEET.md` (a row for `plan rebase`), `README.md` (its rebase line names `aapp plan rebase <id>`).
- [ ] Task 3.3: Skill templates: `templates/skills/aapp-start/SKILL.md` and `templates/skills/aapp-done/SKILL.md` (a conflict waits: resolve, stage, run the command again).
- [ ] Task 3.4: `ARCHITECTURE.md` (the rebase section and the `Rebase.pm` line) and `.agents/CODEMAP.md` (`Rebase.pm`, `Git::Tree`).
- [ ] Task 3.5: Run the test files of Phases 1 and 2, then the full `aapp test`; all pass.
- [ ] Task 3.6: Log every finding outside the Target Files as an issue (`aapp issue log`); none stays in chat only.

---

## 💥 4. Blast Radius & System Boundaries

### 📂 Target Files (Modifications & Additions)
> **Rule for Execution Agent:** You are strictly forbidden from modifying any files outside of this explicit list without prior human approval.
- [ ] `lib/AAPP/Git/Tree.pm` -> `keep`, `rebase_continue`, `rebase_abort`.
- [ ] `lib/AAPP/Rebase.pm` -> `keep`, `resume`, `give_up`, the conflict message.
- [ ] `lib/AAPP/Constants.pm` -> `REBASE_CLASH_COMMITS`.
- [ ] `lib/AAPP/Runner/Plan/Rebase.pm` -> The order of steps and the `abort` token.
- [ ] `lib/AAPP/MiniPlan.pm` -> The refusal of a landing that conflicts.
- [ ] `t/core/git/tree.t` -> `test_rebase_keep_continue_abort`.
- [ ] `t/core/rebase.t` -> Three new tests, one altered.
- [ ] `t/core/worktree_hooks.t` -> The record after a continued rebase.
- [ ] `t/verb/plan/rebase.t` -> Three new tests.
- [ ] `t/verb/issue.t` -> `test_close_rebase_conflict_names_commands`.
- [ ] `lib/docs/core/git.md` -> The three subs and their test.
- [ ] `lib/docs/core/rebase.md` -> The module's contract and tests.
- [ ] `lib/docs/core/worktree_hooks.md` -> The altered test's line.
- [ ] `lib/docs/verbs/plan.md` -> `rebase`: form, failure modes, effects, tests.
- [ ] `lib/docs/verbs/issue.md` -> The refusal of `close` and its test.
- [ ] `docs/reference/02-cli-commands-and-verbs.md` -> `plan rebase`.
- [ ] `docs/reference/10-integration-and-rebase.md` -> Resolving a conflict.
- [ ] `CHEATSHEET.md` -> The `plan rebase` row.
- [ ] `README.md` -> The rebase line.
- [ ] `templates/skills/aapp-start/SKILL.md` -> A conflict when resuming.
- [ ] `templates/skills/aapp-done/SKILL.md` -> A conflict before `done`.
- [ ] `ARCHITECTURE.md` -> The rebase section and the `Rebase.pm` line.
- [ ] `.agents/CODEMAP.md` -> The `Rebase.pm` and `Git` entries.

### 🧪 Required Test Files
> Test files that must prove this plan's failure cases. Frozen with the blast radius.

- [ ] `t/core/git/tree.t`
- [ ] `t/core/rebase.t`
- [ ] `t/verb/plan/rebase.t`
- [ ] `t/core/worktree_hooks.t`
- [ ] `t/verb/issue.t`

### 🛑 Out of Bounds (Do Not Touch)
- [ ] `lib/AAPP/Plan.pm` -> `done` keeps undoing a conflicting automatic rebase.
- [ ] `lib/AAPP/Runner/Commit/Request.pm` -> The requester's rebase keeps undoing.
- [ ] `lib/AAPP/Runner/Group/Merge.pm` -> A group's merge is unchanged.
- [ ] `lib/AAPP/Hooks/PostRewrite.pm` -> It maps a continued rebase as it is.

---

## ❓ 5. Open Questions (Optional / Gate)
*(None — design is fully specified)*

---

## 📦 6. Change Log & Refinement History
* **2026-12-29:** Plan frozen and activated into ⚡ In Development via freeze-start.
* **2026-12-27:** Drafted from #327.
* **2026-12-28:** Blueprint written.
