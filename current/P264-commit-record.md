# 🗺️ Plan P-264: Commit Record
* **Created:** 2026-12-28
* **Last Refined:** 2026-12-30
* **Target Issue:** none
* **Plan ID:** P-264
* **Changelog:** Added: the kit records the hash of every commit that passed its checks; `aapp done` checks the plan's hashes and the landing hash, so a commit made with `--no-verify` or other hooks is found
* **Commit Mode:** microcommits
* **Changelog Mode:** plan
* **Status:** 🏁 Implemented
* **Base:** `e693830b` (develop)
* **Worktree:** .workspace/P264 (plan/P264-commit-record)
* **Commits:** `f00784ed`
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
A commit can skip the kit's checks: `git commit --no-verify`, another `core.hooksPath`, a hook that was removed. Nothing notices it today.

**Goal:** the kit records the hash of each commit that passed its checks. Looking back, a hash without a record skipped them, however that was done. `aapp done` checks the plan's hashes and the landing hash.

**Level:** it finds accidents and shortcuts. The record lies in `.git`, so an agent can forge it on purpose; a check it cannot reach is CI's.

**What git does** (tried with git 2.43):
| Commit | `pre-commit`, `commit-msg` | `post-commit` |
| :--- | :--- | :--- |
| normal, `--amend`, `--allow-empty`, `-- <path>` | run | runs; the commit's tree is the one `commit-msg` saw; after `--amend` also `post-rewrite` |
| `--no-verify` | skipped | runs; with `--amend` also `post-rewrite` |
| cherry-pick and revert without a conflict | skipped | runs |
| cherry-pick after a conflict | run | runs |
| rebase, also after a conflict | skipped | runs; then `post-rewrite` with old and new hashes; a squash or fixup lists each old commit with the same new hash |
| `git merge` | only `commit-msg` | skipped (`post-merge` runs) |
| another `core.hooksPath` | skipped | skipped |

---

## 2. Technical Blueprint
### 2.1 The record (`AAPP::CommitRecord`)
- One file, `<git common dir>/aapp-commits`, shared by all worktrees of the clone: a first line with the time it was started, then one full hash per line, only added to.
- Code branches only; the kit's own worktrees (`.plans`, `.agents`, `.githooks`, `.offline`: `AAPP::Git::Worktree::is_kit_mount`) are not recorded.
- `add(@hashes)`, `has($hash)`, `missing(@hashes)`. A commit whose committer date is the start second or earlier counts as recorded, so plans in development when the record starts are not stopped. While there is no record file, nothing is missing.
- Only `post-commit` starts the file; everything else adds to it once it exists. A clone where that hook does not run has no record, so its `done` is not refused.
- Starting the file and adding to it hold `flock` on the open file itself, since several worktrees may commit at once; there is no lock file beside it.
- The file's mode follows `core.sharedRepository`, so in a repository shared by a group each member can add to them.
- It belongs to one clone. A commit made in another clone has no record here: `aapp commit adopt` checks and records it.

### 2.2 Who writes it
1. `pre-commit` clears the mark of this worktree (`<git dir>/aapp-commit-mark`), and sets it when its checks pass, an empty commit included. With `SKIP_BLAST_RADIUS=1` it sets none: the check was not made.
2. `commit-msg` adds the index tree to the mark, when it passes. The tree is read here (`AAPP::Git::Index::write_tree`) because a hook may still change files after the kit's check. Its early returns, as for a revert message, add the tree too. Without a mark it writes nothing: `pre-commit` did not run, as for `git merge`.
3. `post-commit` records `HEAD` when its tree is the marked one, and clears the mark. Without a matching mark it prints one line: the commit was not checked, with the command that checks it (2.4). A clean cherry-pick or revert gets this line too. It is silent during a rebase.
4. `post-rewrite` carries the record after a rebase, before any of its early returns. It takes the lines by new hash, since a squash or fixup joins several old commits: the new one is recorded when every old one was, and when it touches no file outside those of all of them together (a conflict may have been resolved in it).
    - After `--amend` it carries nothing: the hooks of the amend decide, so `--amend --no-verify` of a recorded commit has no record.
5. **Commits the kit makes without hooks** record themselves: the squash of `done`, a mini plan's landing commit, its merges. A merge that only moved the branch forward made no commit and records nothing.
    - A mini plan's landing commit is recorded only when every commit of the fix has a record. Else `aapp issue close` lands it as today and warns, naming those without.
    - A conflict resolved by hand in `aapp group merge` is recorded with its merge: that command commits it, once no file is unmerged or holds markers.

### 2.3 `aapp done`
- **The plan's hashes, before anything is written:** every hash in `* **Commits:**`, and every commit on the plan's own branch that is neither in its base nor on the parent branch (`rev-list <branch> --not <base> <parent-branch>`, all ancestry): what others landed on the parent is left out, what came from a side branch is not. Checked again after an automatic rebase; a refusal there releases the parent's integration lock.
    - A hash without a record refuses, naming each commit and the `aapp commit adopt` line that checks it (2.4).
- **The landing hash, before the plan is archived:**
    - squash: the new commit has the tree of the checked tip (a group's: after the merge and the docs commit its `done` makes), and its parent is the parent branch's old tip
    - fast-forward: it is the plan's checked tip
    - the parent branch is at that hash, and the hash is recorded
    - anything else refuses and puts the branches back, as a failed archive does today
- Without a landing (`done` on the current branch) the plan's hashes are the check. With `hook` the handler makes the landing commit, so only the plan's hashes are checked.
- A group's `done` checks the group's branch in the same way; without a worktree it is the `Feature Branch` header's.
- **An archived plan landed later** (`standalone`) gets both checks.
- **A branch that landed already** (a retry after a refused cleanup): the landing hash is the plan's recorded commit, on the parent branch.

### 2.4 `aapp commit adopt <sha>`
- For a commit without a record it compares the commit's files with the plan's Target Files, by the same decision as `pre-commit` (`decide_boundary`, with the paths granted by amendments). All given commits are checked before any is recorded.
    - A merge commit: the files that differ from every parent (`diff-tree --cc --name-only`), which are those changed in the merge itself. The commits it brought are checked one by one.
    - All allowed: the hash is recorded and added to the plan.
    - Otherwise it refuses, naming the files; nothing is recorded.
- A commit the plan already lists is checked too, when it has no record.
- **`aapp commit adopt <sha> [ <sha> ]... plan <id>`** checks for the plan named, whatever its status and wherever it is bound. It is the line a refused `done` names, so there is always a way on:
    - a plan ⚡ In Development or 🏁 Implemented: its Target Files and the paths its amendments grant decide
    - an archived plan landed later: its own Target Files decide
    - a group: the Target Files of all its members decide
    - only the record is written, the plan's file stays as it is

### 2.5 `aapp status`
- One warning line for the ⚡ In Development and 🏁 Implemented plans with commits that have no record, listed or on their branch.

### 🔄 Migration & Compatibility Strategy
- **Compatibility Mode**: `Clean Break`
- **Fallback Inventory**: `None (Clean Break)`

---

## 🔨 3. Implementation Steps & Execution Checklist
*Phased progression checklist. Mark tasks completed (`[x]`) as you progress so any interrupted or resumed session knows exactly where to pick up. A task given up is closed by a deviation (`aapp amend deviation <id> task <n.m> "<reason>"`, written `[-]`); `aapp done` refuses open tasks.*

### Phase 1: The record
- [x] Task 1.1: `AAPP::CommitRecord` and `AAPP::Git::Index::write_tree`. Tests: `test_record_add_and_missing`, `test_write_tree`.
- [x] Task 1.2: The four hooks. Tests: `test_checked_commit_recorded`, `test_skipped_checks_not_recorded`, `test_rewrite_carries_record`.
- [x] Task 1.3: List every commit the kit makes without hooks on a code branch; each records itself. Test: `test_kit_commits_recorded`.

### Phase 2: Looking back
- [x] Task 2.1: `adopt` checks and records. Tests: `test_merge_own_files`, `test_adopt_checks_unrecorded`.
- [x] Task 2.2: `done`: the plan's hashes, then the landing hash. Tests: `test_done_refuses_unrecorded`, `test_done_checks_landing`, `test_done_checks_later_landing`, `test_group_done_refuses_unrecorded`.
- [x] Task 2.3: The status line. Test: `test_status_names_unrecorded`.

### Phase 3: Verification & Documentation
- [x] Task 3.1: Update the documents in Target Files.
- [x] Task 3.2: The full suite passes (`aapp test`); the time a commit takes before and after is noted in the Change Log.
- [x] Task 3.3: Log every finding outside the Target Files as an issue (`aapp issue log`).

### Required Tests
- `t/core/commit_record.t::test_record_add_and_missing` (new): added hashes are found from every worktree of the clone; an unknown one is missing; one of the start second or before is not, by committer date; without the file nothing is missing, and only `post-commit` starts it; two writers at once lose no line.
- `t/core/commit_record.t::test_checked_commit_recorded` (new): a normal commit, an amend, an empty one, a cherry-pick after a conflict, a hand-made revert message, a commit of one path with others staged, and one whose hook reformats a file are recorded; with `core.sharedRepository` set to group the file is writable by the group.
- `t/core/commit_record.t::test_skipped_checks_not_recorded` (new): `--no-verify`, `--amend --no-verify` of a recorded commit, a clean cherry-pick and a clean revert are not recorded and print the line; `commit-msg` without a mark leaves none; `SKIP_BLAST_RADIUS=1` is not recorded; a commit with another `core.hooksPath` is not recorded; a mark left by a refused commit does not record the next one.
- `t/core/commit_record.t::test_rewrite_carries_record` (new): after a rebase a recorded commit's new hash is recorded, an unrecorded one's is not, nor one that touches another file after a conflict; a squash and a fixup are recorded when all their commits were, and not when one was not; nothing is printed for each step; it works with no plan bound.
- `t/core/commit_record.t::test_kit_commits_recorded` (new): the squash, a mini plan's landing and the kit's merges; the landing of a fix with an unrecorded commit is not, and the warning names that commit; a merge that only moved forward records nothing.
- `t/verb/commit.t::test_adopt_checks_unrecorded` (new): files inside the plan are adopted and recorded; one outside refuses, naming it, with nothing recorded; a listed commit without a record is checked; a merge with a change of its own outside the plan refuses, a clean one from the parent passes; one bad commit of several records none. With `plan`: the commit of an implemented plan, of one bound in another worktree, of an archived plan and of a group is recorded and the plan's file is unchanged; a file outside refuses; an unknown id refuses.
- `t/verb/plan/done.t::test_done_refuses_unrecorded` (new): a listed commit and an unlisted one on the plan's branch each refuse before anything changes; after the `adopt` line it names, `done` of the implemented plan passes. A commit merged from a side branch is found; others' commits merged from the parent are not named.
- `t/verb/plan/done.t::test_done_checks_landing` (new): squash and fast-forward pass; a landing with another tree or parent refuses, and both branches are where they were.
- `t/verb/plan/done.t::test_done_checks_later_landing` (new): an archived plan landed later refuses on a hash without a record, and passes after the `adopt` line it names; a refusal after an automatic rebase leaves no lock; a retry after a refused cleanup passes.
- `t/verb/group.t::test_group_done_refuses_unrecorded` (new): with a worktree and with a feature branch alone; after the `adopt` line it names, `done` passes.
- `t/core/git/index.t::test_write_tree` (new).
- `t/core/git/history.t::test_merge_own_files` (new): a clean merge has none; one with a change of its own names that file.
- `t/verb/status.t::test_status_names_unrecorded` (new): for both statuses.

---

## 💥 4. Blast Radius & System Boundaries
*Defines exactly what files may be modified or created. Serves as a strict boundary wall for execution.*

### 📂 Target Files (Modifications & Additions)
> **Rule for Execution Agent:** You are strictly forbidden from modifying any files outside of this explicit list without prior human approval.
>
> **Authoring rule:** the **first** `backticked path` on a line is the target. Everything after it is prose — the pre-commit hook ignores it, so naming another file in a description does *not* grant access to it. To add a second file, give it its own line. (`NEW FILE` and similar markers are skipped, so the path after them is used.)
- [ ] `NEW FILE` -> `lib/AAPP/CommitRecord.pm` -> the record and the mark.
- [ ] `NEW FILE` -> `t/core/commit_record.t` -> its tests.
- [ ] `NEW FILE` -> `lib/docs/core/commit_record.md` -> its contract.
- [ ] `lib/AAPP/Git/Index.pm` -> `write_tree`.
- [ ] `lib/AAPP/Git/History.pm` -> the files a merge changed itself.
- [ ] `t/core/git/index.t` -> test above.
- [ ] `t/core/git/history.t` -> test above.
- [ ] `lib/docs/core/git.md` -> test contract.
- [ ] `lib/AAPP/Hooks/PreCommit.pm` -> the mark.
- [ ] `lib/AAPP/Hooks/CommitMsg.pm` -> the tree in the mark.
- [ ] `lib/AAPP/Hooks/PostCommit.pm` -> records, or prints the line.
- [ ] `lib/AAPP/Hooks/PostRewrite.pm` -> carries the record.
- [ ] `lib/AAPP/Plan.pm` -> the squash and merges record themselves; the landing check.
- [ ] `lib/AAPP/MiniPlan.pm` -> the landing commit records itself, or the warning.
- [ ] `lib/AAPP/Runner/Group/Merge.pm` -> the merge records itself.
- [ ] `lib/AAPP/Runner/Commit/Adopt.pm` -> checks and records.
- [ ] `lib/AAPP/Runner/Plan/Done.pm` -> both checks.
- [ ] `lib/AAPP/Runner/Status.pm` -> the warning line.
- [ ] `t/verb/commit.t` -> test above.
- [ ] `t/verb/plan/done.t` -> tests above.
- [ ] `t/verb/group.t` -> test above.
- [ ] `t/verb/status.t` -> test above.
- [ ] `lib/docs/verbs/commit.md` -> `adopt`, test contract.
- [ ] `lib/docs/verbs/plan.md` -> `done`, test contract.
- [ ] `lib/docs/verbs/group.md` -> `done`, test contract.
- [ ] `lib/docs/verbs/issue.md` -> the warning of `close`.
- [ ] `lib/docs/verbs/status.md` -> the line, test contract.
- [ ] `ARCHITECTURE.md` -> `AAPP::CommitRecord`.
- [ ] `.agents/CODEMAP.md` -> `AAPP::CommitRecord`.
- [ ] `MANUAL.md` -> the record and `adopt`.
- [ ] `CHEATSHEET.md` -> `adopt`.
- [ ] `docs/reference/02-cli-commands-and-verbs.md` -> `commit adopt`, `done`.
- [ ] `docs/reference/12-git-plumbing.md` -> the record file, that it belongs to one clone, and the hooks' part.
- [ ] `docs/concepts/04-security-and-threat-model.md` -> what `--no-verify` leaves behind, and the level.

Shares files with P-265 and P-268: not in development at the same time.

### 🛑 Out of Bounds (Do Not Touch)
- [ ] `lib/AAPP/Git.pm` -> the git layer learns nothing of the record.
- [ ] `templates/` -> the hook wrappers and engines stay as they are.

### Amendments
- **R1** 2026-12-30 · P-264 · `t/actions/E6.pm` · its fixtures commit with --no-verify and then run done, which refuses a commit without a record — committed
- **R2** 2026-12-30 · P-264 · `t/core/worktree_hooks.t` · A578 adopts a commit of a file outside the plan, which adopt refuses — committed

---

## ❓ 5. Open Questions (Optional / Gate)
*Use this section ONLY for genuine, unresolved decisions requiring human input. Write `*(None — design is fully specified)*` only when a plan has no open questions at draft time.*
*Do NOT invent already-decided questions or answer questions yourself.*
*Once the developer answers a question, do NOT delete it — check it off and record the decision taken (`* [x] **Question N:** ... — **Decision:** <decision taken>`) so the decision trail stays in the plan.*
*(None — design is fully specified)*

---

## 📦 6. Change Log & Refinement History
* **2026-12-30:** Plan activated into ⚡ In Development via start.
* **2026-12-30:** Plan locked and frozen into 🔷 Frozen via freeze.
*Tracks how the plan evolved across sessions.*
* **2026-12-30:** Implemented. A commit takes 500 ms, before 443 ms (3 rounds of 12). Commits the kit makes without hooks: `Plan::sq_run`, `Plan::_merge_in`, `Group::Merge`, `MiniPlan::squash`. The `plan <id>` cases of `adopt` are in `test_adopt_for_any_plan`.
* **2026-12-30:** A later landing is checked before its rebase too: afterwards no branch holds the commit `adopt` would be given.
* **2026-12-30:** Checked against the landed P-263: `adopt … plan <id>` takes an implemented plan and one bound elsewhere; only `post-commit` starts the record.
* **2026-12-30:** `adopt … plan <id>` for archived plans and groups; `flock` on the record file.
* **2026-12-29:** Second review carried in: nothing carried on amend, squash and fixup by new hash, a fix with unrecorded commits, shared repositories, one record per clone.
* **2026-12-28:** Review carried in: what git runs for cherry-pick, revert and merge; merges in `adopt`; later landings and groups; the start of the record.
* **2026-12-28:** Designed: the record of checked hashes; `done` checks the plan's hashes and the landing hash.
* **2026-12-28:** Plan initialized from `pickup.md`.
* **2026-12-28:** Refined blast radius and locked module boundaries.

