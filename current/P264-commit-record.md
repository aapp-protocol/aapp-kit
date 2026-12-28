# 🗺️ Plan P-264: Commit Record
* **Created:** 2026-12-28
* **Last Refined:** 2026-12-28
* **Target Issue:** none
* **Plan ID:** P-264
* **Changelog:** Added: the kit records the hash of every commit that passed its checks; `aapp done` checks the plan's hashes and the landing hash, so a commit made with `--no-verify` or other hooks is found
* **Commit Mode:** microcommits
* **Changelog Mode:** plan
* **Status:** 🟣 Under Review
* **Base:** none
* **Commits:** none
<!-- AAPP-PROTOCOL:START v0.9.0 -->
<!-- AAPP-PROTOCOL:END -->

---

## 1. Context & Architectural Goal
A commit can skip the kit's checks: `git commit --no-verify`, another `core.hooksPath`, a hook that was removed. Nothing notices it today.

**Goal:** the kit records the hash of each commit that passed its checks. Looking back, a hash without a record skipped them, however that was done. `aapp done` checks the plan's hashes and the landing hash.

**Level:** it finds accidents and shortcuts. The record lies in `.git`, so an agent can forge it on purpose; a check it cannot reach is CI's.

**What git does** (tried with git 2.43):
| Commit | `pre-commit`, `commit-msg` | `post-commit` |
| :--- | :--- | :--- |
| normal, `--amend`, cherry-pick, `-- <path>` | run | runs; the commit's tree is the one `commit-msg` saw |
| `--no-verify` | skipped | runs |
| rebase | skipped | runs; then `post-rewrite` with old and new hashes |
| another `core.hooksPath` | skipped | skipped |

---

## 2. Technical Blueprint
### 2.1 The record (`AAPP::CommitRecord`)
- One file, `<git common dir>/aapp-commits`, shared by all worktrees of the clone: a first line with the time it was started, then one full hash per line, only added to.
- Code branches only; the kit's own worktrees (`.plans`, `.agents`, `.githooks`) are not recorded.
- `add(@hashes)`, `has($hash)`, `missing(@hashes)`. A commit dated before the start line counts as recorded, so plans in development when the record starts are not stopped.

### 2.2 Who writes it
1. `pre-commit` clears the mark of this worktree, and sets it when its checks pass.
2. `commit-msg` adds the index tree to the mark, when it passes. The tree is read here because a hook may still change files after the kit's check.
3. `post-commit` records `HEAD` when its tree is the marked one, and clears the mark. Without a matching mark it prints one line: the commit skipped the checks, with the command that checks it (2.4). It is silent during a rebase.
4. `post-rewrite` records each new hash whose old one was recorded, before anything else it does.
5. **Commits the kit makes without hooks** record themselves: the squash of `done`, a mini plan's landing commit, its merges.

### 2.3 `aapp done`
- **The plan's hashes, before anything is written:** every hash in `* **Commits:**`, and every commit on the plan's own branch since its base. Checked again after an automatic rebase.
    - A hash without a record refuses, naming each commit and `aapp commit adopt <sha>`.
- **The landing hash, before the plan is archived:**
    - squash: the new commit has the tree of the plan's checked tip, and its parent is the parent branch's old tip
    - fast-forward: it is the plan's checked tip
    - the parent branch is at that hash, and the hash is recorded
    - anything else refuses and puts the branches back, as a failed archive does today
- Without a landing (`done` on the current branch) the plan's hashes are the check. With `hook` the handler makes the landing commit, so only the plan's hashes are checked.
- A group's `done` checks the commits on the group's branch in the same way.

### 2.4 `aapp commit adopt <sha>`
- For a commit without a record it compares the commit's files with the plan's Target Files, by the same decision as `pre-commit` (`decide_boundary`).
    - All allowed: the hash is recorded and added to the plan.
    - Otherwise it refuses, naming the files; nothing is recorded.
- A commit the plan already lists is checked too, when it has no record.

### 2.5 `aapp status`
- One warning line for the plans in development with commits that have no record.

### 🔄 Migration & Compatibility Strategy
- **Compatibility Mode**: `Clean Break`
- **Fallback Inventory**: `None (Clean Break)`

---

## 🔨 3. Implementation Steps & Execution Checklist
*Phased progression checklist. Mark tasks completed (`[x]`) as you progress so any interrupted or resumed session knows exactly where to pick up. A task given up is closed by a deviation (`aapp amend deviation <id> task <n.m> "<reason>"`, written `[-]`); `aapp done` refuses open tasks.*

### Phase 1: The record
- [ ] Task 1.1: `AAPP::CommitRecord`. Test: `test_record_add_and_missing`.
- [ ] Task 1.2: The four hooks. Tests: `test_checked_commit_recorded`, `test_skipped_checks_not_recorded`, `test_rewrite_carries_record`.
- [ ] Task 1.3: List every commit the kit makes without hooks on a code branch; each records itself. Test: `test_kit_commits_recorded`.

### Phase 2: Looking back
- [ ] Task 2.1: `adopt` checks and records. Test: `test_adopt_checks_unrecorded`.
- [ ] Task 2.2: `done`: the plan's hashes, then the landing hash. Tests: `test_done_refuses_unrecorded`, `test_done_checks_landing`.
- [ ] Task 2.3: The status line. Test: `test_status_names_unrecorded`.

### Phase 3: Verification & Documentation
- [ ] Task 3.1: Update the documents in Target Files.
- [ ] Task 3.2: The full suite passes (`aapp test`); the time a commit takes before and after is noted in the Change Log.
- [ ] Task 3.3: Log every finding outside the Target Files as an issue (`aapp issue log`).

### Required Tests
- `t/core/commit_record.t::test_record_add_and_missing` (new): added hashes are found from every worktree of the clone; an unknown one is missing; one dated before the start is not.
- `t/core/commit_record.t::test_checked_commit_recorded` (new): a normal commit, an amend, a cherry-pick, a commit of one path with others staged, and one whose hook reformats a file are recorded.
- `t/core/commit_record.t::test_skipped_checks_not_recorded` (new): `--no-verify` is not recorded and prints the line; a commit with another `core.hooksPath` is not recorded; a mark left by a refused commit does not record the next one.
- `t/core/commit_record.t::test_rewrite_carries_record` (new): after a rebase a recorded commit's new hash is recorded, an unrecorded one's is not, and nothing is printed for each step.
- `t/core/commit_record.t::test_kit_commits_recorded` (new): the squash, a mini plan's landing and the kit's merges.
- `t/verb/commit.t::test_adopt_checks_unrecorded` (new): files inside the plan are adopted and recorded; one outside refuses, naming it, with nothing recorded; a listed commit without a record is checked.
- `t/verb/plan/done.t::test_done_refuses_unrecorded` (new): a listed commit and an unlisted one on the plan's branch each refuse before anything changes; after `adopt`, `done` passes.
- `t/verb/plan/done.t::test_done_checks_landing` (new): squash and fast-forward pass; a landing with another tree or parent refuses, and both branches are where they were.
- `t/verb/status.t::test_status_names_unrecorded` (new).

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
- [ ] `lib/AAPP/Hooks/PreCommit.pm` -> the mark.
- [ ] `lib/AAPP/Hooks/CommitMsg.pm` -> the tree in the mark.
- [ ] `lib/AAPP/Hooks/PostCommit.pm` -> records, or prints the line.
- [ ] `lib/AAPP/Hooks/PostRewrite.pm` -> carries the record.
- [ ] `lib/AAPP/Plan.pm` -> the squash and merges record themselves; the landing check.
- [ ] `lib/AAPP/MiniPlan.pm` -> the landing commit records itself.
- [ ] `lib/AAPP/Runner/Group/Merge.pm` -> the merge records itself.
- [ ] `lib/AAPP/Runner/Commit/Adopt.pm` -> checks and records.
- [ ] `lib/AAPP/Runner/Plan/Done.pm` -> both checks.
- [ ] `lib/AAPP/Runner/Status.pm` -> the warning line.
- [ ] `t/verb/commit.t` -> test above.
- [ ] `t/verb/plan/done.t` -> tests above.
- [ ] `t/verb/status.t` -> test above.
- [ ] `lib/docs/verbs/commit.md` -> `adopt`, test contract.
- [ ] `lib/docs/verbs/plan.md` -> `done`, test contract.
- [ ] `lib/docs/verbs/status.md` -> the line, test contract.
- [ ] `ARCHITECTURE.md` -> `AAPP::CommitRecord`.
- [ ] `CHEATSHEET.md` -> `adopt`.
- [ ] `docs/reference/02-cli-commands-and-verbs.md` -> `commit adopt`, `done`.
- [ ] `docs/reference/12-git-plumbing.md` -> the record file and the hooks' part.
- [ ] `docs/concepts/04-security-and-threat-model.md` -> what `--no-verify` leaves behind, and the level.

### 🛑 Out of Bounds (Do Not Touch)
- [ ] `lib/AAPP/Git/` -> the git layer learns nothing of the record.
- [ ] `templates/` -> the hook wrappers and engines stay as they are.

---

## ❓ 5. Open Questions (Optional / Gate)
*Use this section ONLY for genuine, unresolved decisions requiring human input. Write `*(None — design is fully specified)*` only when a plan has no open questions at draft time.*
*Do NOT invent already-decided questions or answer questions yourself.*
*Once the developer answers a question, do NOT delete it — check it off and record the decision taken (`* [x] **Question N:** ... — **Decision:** <decision taken>`) so the decision trail stays in the plan.*
*(None — design is fully specified)*

---

## 📦 6. Change Log & Refinement History
*Tracks how the plan evolved across sessions.*
* **2026-12-28:** Designed: the record of checked hashes; `done` checks the plan's hashes and the landing hash.
* **2026-12-28:** Plan initialized from `pickup.md`.
* **2026-12-28:** Refined blast radius and locked module boundaries.

