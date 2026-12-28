# 🗺️ Plan P-262: Last Tick Needs Committed Work
* **Created:** 2026-12-28
* **Last Refined:** 2026-12-28
* **Target Issue:** #347
* **Plan ID:** P-262
* **Changelog:** Changed: the last §3 tick, deviation or review answer of a plan is refused while its Target Files hold uncommitted changes; files in the shared `.agents` only warn, and `aapp done` warns of both
* **Commit Mode:** microcommits
* **Changelog Mode:** plan
* **Status:** ✅ Done
* **Also Closes:** #349
* **Base:** `a6f9c1a7` (develop)
* **Worktree:** .workspace/P262 (plan/P262-last-tick-needs-committed-work)
* **Commits:** `0c76f75d`
<!-- AAPP-PROTOCOL:START v0.9.0 -->
<!-- AAPP-PROTOCOL:END -->

---

## 1. Context & Architectural Goal
A plan turns 🏁 Implemented when its last §3 task closes, and an Implemented plan commits no code. Nothing looks at the files: with work still uncommitted, `aapp commit` then refuses that work, and a Target File in `.agents` (`CODEMAP.md`) can stay uncommitted unnoticed through `aapp done`.

**Goal:** closing a plan's last item is the final record of its work. While a file of the plan is uncommitted, the command that would close the last item is refused, prints the reason and records nothing.

---

## 2. Technical Blueprint

### The check
`AAPP::Implemented::uncommitted_work($pf)` returns the plan's files that hold uncommitted changes: staged, unstaged, deleted, or new and not ignored.
- **Files:** the Target Files (`AAPP::Doc::Targets::paths`) and the files of its approved, uncommitted requests (`AAPP::Amend::granted_paths`).
- **Where each is read:** a path in a kit worktree (`AAPP::Paths::kit_worktree`) in that worktree, by its path there; any other in the plan's own worktree (`AAPP::Plan::worktree_abs`), or, when it has none, in the checkout the command runs in.
- **How:** one `AAPP::Git::Index::status` per worktree, limited to those paths. A state git cannot read is a failure, never "clean".
- **Group plans and mini plans:** not checked; a group's `done` and an issue's `close` have their own checks.
- **Shared files:** an uncommitted edit of `CODEMAP.md` counts whoever made it; the message names the file.

### The refusal
`AAPP::Implemented::closing_refusal($pf)` gives the message, or undef when every file is committed. A command asks it, before it writes anything, when its change would leave a plan ⚡ In Development with no open §3 task and no open review item:
- `aapp plan commit`: the edited plan has every §3 task closed and no review item open.
- `aapp amend deviation <id> task <n.m>`: that task is the only one open, no review item open.
- `aapp review fix <id> F<n> ( done | decline )`: that finding is the only item open, every §3 task closed.

The message names the files and the order, in both commit modes:

```text
P-3 has uncommitted work; its last item is closed after everything is committed:
     lib/widget.pl
     .agents/CODEMAP.md
   Untick the task, commit these files, then tick it again as the last step.
```

The last line fits the command: a deviation or a review answer is only run again. Nothing is recorded: no plans commit, no Status change, no event. `plan commit` leaves the plan file as the person or agent wrote it; the tick is taken back first because `aapp commit` refuses a plan with uncommitted edits.

### What does not change
- `implemented_ready` and `implemented_sync` keep their rules, so an uncommitted edit made later never takes an Implemented plan back ⚡ In Development.
- `aapp review flag` and `aapp amend withdraw` only reopen work and are not checked.
- A tick that leaves another task open is committed as before.

### `aapp done`
`done` asks `uncommitted_work` before its gates and prints one warning naming the files, then goes on: the exit code and the archive stay the same. This covers the kit worktrees, and plans without a worktree of their own. Its refusal of uncommitted changes in the plan's own worktree stays.

### 🔄 Migration & Compatibility Strategy
- **Compatibility Mode**: `Clean Break` (Default)
- **Fallback Inventory**: `None (Clean Break)`

---

## 🔨 3. Implementation Steps & Execution Checklist

### Phase 1: The check
- [x] Task 1.1: Add `test_uncommitted_work` to `t/core/implemented.t`, seen failing first: a changed, a staged, a deleted and a new Target File are named; a file outside the targets is not; `.agents/CODEMAP.md` is read in `.agents`; an approved request's file counts; a plan with a worktree is read there; a group plan gives none.
- [x] Task 1.2: Add `uncommitted_work` and `closing_refusal` to `lib/AAPP/Implemented.pm`.

### Phase 2: The commands
- [x] Task 2.1: `aapp plan commit`: `test_commit_refuses_last_tick_uncommitted` in `t/verb/plan/commit.t`, seen failing first (refused in both commit modes, files named, no plans commit, Status and plan file unchanged; a tick with another task open passes; after the commit the same tick turns the plan Implemented), then `lib/AAPP/Runner/Plan/Commit.pm`.
- [x] Task 2.2: `aapp amend deviation … task`: `test_deviation_refuses_last_task_uncommitted` in `t/verb/amend.t`, seen failing first (no `DEV-<n>` line written), then `lib/AAPP/Runner/Amend.pm`.
- [x] Task 2.3: `aapp review fix … done` and `decline`: `test_fix_refuses_last_item_uncommitted` in `t/verb/review.t`, seen failing first (the finding's state unchanged), then `lib/AAPP/Runner/Review/Fix.pm`.
- [x] Task 2.4: `aapp done`: `test_done_warns_uncommitted_targets` in `t/verb/plan/done.t`, seen failing first (`.agents/CODEMAP.md` uncommitted; a plan without a worktree with an uncommitted Target File; each named in a warning, the plan archived, exit 0; no warning when all is committed), then `lib/AAPP/Runner/Plan/Done.pm`.

### Phase 3: Documentation & Verification
- [x] Task 3.1: Contracts: `lib/docs/core/implemented.md`, `lib/docs/verbs/plan.md` (`commit`, `done`), `lib/docs/verbs/amend.md`, `lib/docs/verbs/review.md`, each with its test line.
- [x] Task 3.2: User pages: `MANUAL.md`, `docs/reference/01-lifecycle-state-machine.md`, `docs/reference/02-cli-commands-and-verbs.md`, `docs/reference/16-group-amendments.md`, `docs/reference/21-review-process.md`.
- [x] Task 3.3: Skill templates: `templates/skills/aapp-start/SKILL.md` (commit everything, `.agents` files included, then the last tick) and `templates/skills/aapp-done/SKILL.md` (the warning is reported to the user).
- [x] Task 3.4: `ARCHITECTURE.md` (the `Implemented.pm` line) and `.agents/CODEMAP.md` (the two functions).
- [x] Task 3.5: Run the test files of Phases 1 and 2, then the full `aapp test`; all pass.

---

## 💥 4. Blast Radius & System Boundaries

### 📂 Target Files (Modifications & Additions)
> **Rule for Execution Agent:** You are strictly forbidden from modifying any files outside of this explicit list without prior human approval.
- [ ] `lib/AAPP/Implemented.pm` -> `uncommitted_work` and `closing_refusal`.
- [ ] `lib/AAPP/Runner/Plan/Commit.pm` -> The last tick asks before it is recorded.
- [ ] `lib/AAPP/Runner/Amend.pm` -> A deviation closing the last task asks first.
- [ ] `lib/AAPP/Runner/Review/Fix.pm` -> The last review answer asks first.
- [ ] `lib/AAPP/Runner/Plan/Done.pm` -> The warning before the gates.
- [ ] `t/core/implemented.t` -> `test_uncommitted_work`.
- [ ] `t/verb/plan/commit.t` -> `test_commit_refuses_last_tick_uncommitted`.
- [ ] `t/verb/amend.t` -> `test_deviation_refuses_last_task_uncommitted`.
- [ ] `t/verb/review.t` -> `test_fix_refuses_last_item_uncommitted`.
- [ ] `t/verb/plan/done.t` -> `test_done_warns_uncommitted_targets`.
- [ ] `lib/docs/core/implemented.md` -> The two functions and their test.
- [ ] `lib/docs/verbs/plan.md` -> The refusal of `commit`, the warning of `done`, and their tests.
- [ ] `lib/docs/verbs/amend.md` -> The refusal of `deviation` and its test.
- [ ] `lib/docs/verbs/review.md` -> The refusal of `fix` and its test.
- [ ] `MANUAL.md` -> When a plan turns Implemented.
- [ ] `docs/reference/01-lifecycle-state-machine.md` -> The Implemented section and `done`.
- [ ] `docs/reference/02-cli-commands-and-verbs.md` -> `plan commit`, `amend deviation`, `review fix`, `done`.
- [ ] `docs/reference/16-group-amendments.md` -> A deviation closing the last task.
- [ ] `docs/reference/21-review-process.md` -> The last finding settled.
- [ ] `templates/skills/aapp-start/SKILL.md` -> The last tick comes after every commit.
- [ ] `templates/skills/aapp-done/SKILL.md` -> The new warning.
- [ ] `ARCHITECTURE.md` -> The `Implemented.pm` line.
- [ ] `.agents/CODEMAP.md` -> The `Implemented.pm` entry.

### 🛑 Out of Bounds (Do Not Touch)
- [ ] `lib/AAPP/Runner/Commit.pm` -> `aapp commit` keeps refusing a plan with uncommitted edits.
- [ ] `lib/AAPP/Runner/Review/Flag.pm` -> A finding only reopens work.

### Amendments
- **DEV-1** 2026-12-28 · Files in a kit worktree (.agents) only warn at the last item, never refuse: that checkout is shared, so an uncommitted edit may be another session's work and must not be committed by this plan. Code files still refuse; aapp done warns of both.
- **DEV-2** 2026-12-28 · `lib/AAPP/Runner/Plan/Commit.pm` · aapp plan commit takes a reworded, valid Changelog: line while the plan is Frozen or In Development (#349): the rules and aapp commit allow the swap and this plan needs it for its own entry. It stays locked once Implemented.

---

## ❓ 5. Open Questions (Optional / Gate)
*(None — design is fully specified)*

---

## 📦 6. Change Log & Refinement History
* **2026-12-28:** Plan implementation completed and archived to done/.
* **2026-12-28:** Plan frozen and activated into ⚡ In Development via freeze-start.
* **2026-12-28:** Drafted from #347. Decided by the developer: the last tick is refused and not recorded, and the command prints the reason; recording it is the last step. `aapp done` only warns.
