# 🗺️ Plan P-247: On Freeze And On Done Hooks
* **Created:** 2026-12-27
* **Last Refined:** 2026-12-27
* **Target Issue:** #339
* **Plan ID:** P-247
* **Changelog:** Added: on-freeze and on-done action delegates, run before the freeze and done commits; a refusal restores every file
* **Commit Mode:** microcommits
* **Changelog Mode:** plan
* **Status:** 🟣 Under Review
* **Base:** none
* **Commits:** none
<!-- AAPP-PROTOCOL:START v0.9.0 -->
<!-- AAPP-PROTOCOL:END -->

---

## 1. Context & Architectural Goal
`start`, `refine`, `sync`, `release` and the landing have an `on-*` action delegate: a handler that runs inside the transaction, after the kit's writes and before their commit, and whose refusal rolls everything back. `freeze` and `done` have only `pre-*` and `post-*`: a team cannot add a file to the freeze commit, or refuse a done once the archive is written (the last point where a refusal still costs nothing).

Goal:
1. **`on-freeze`**: after the lock is written, before the freeze commit; a refusal restores the plan file.
2. **`on-done`**: before the archive and ledger writes, after the landing; the handler may do any of the work itself, and a refusal runs the archive's own undo (files back, landing undone).
3. **Hooks honing (#339)**: the event lists say what the kit sends: the `post-issue` catalog line and its payload table name the actions issue really sends; the registry template, CHEATSHEET.md and the hook reference list every `on-*` event, none that does not exist.

`post-issue` stays one event for every issue action: its `data.event` names the action, and a handler switches on it.

---

## 2. Technical Blueprint

### 2.1 `on-freeze`
- `AAPP::Runner::Plan::Freeze`: after `set_status` (or the Blocked On rewrite) and `change_log_add`, before `plans_commit`, `hook('on-freeze', gate_data($pf, $pid))`. Non-zero: the plan file is restored from a snapshot taken before the writes, nothing is committed, and the refusal is `on-freeze action delegate failed for '<pid>'.` (as `on-start`'s).
- `freeze-start`: the lock and the start are one commit (`plan(start): freeze and activate …`). `on-freeze` runs there before `on-start`, in `AAPP::Runner::Plan::Start::in_place` (single checkout) and `AAPP::Plan::start_in_worktree` (worktree), only when `$freeze` is set; its refusal takes the same way back as `on-start`'s (`rollback` / `wt_fail`).
- `data`: `gate_data` (plan id, plan file, Target Files), as `pre-freeze`.

### 2.2 `on-done`
- `AAPP::Runner::Plan::Done::archive`: after the landing and the snapshot of the files the archive changes (`%snap`, `$undo`), before `plan_move` and every archive, ledger, issue and queue write, `hook('on-done', $data)`. Non-zero: `$undo->("on-done action delegate failed for '<pid>'; the plan and ledgers are restored.")`, the path every later failure there already takes (files restored, the landing's ref rolled back); the snapshot is taken first, so a handler's own writes to those files go back too.
- The handler may do any of the work itself (its own ledger, a release note, a copy of the plan); the kit's writes follow it.
- It runs wherever `archive` runs: plan and group done. The archived-plan retry (`done <id>` on an archived plan, integration only) writes no archive and fires no `on-done`. A mini plan's close (`aapp issue close`) keeps its own path: no `on-done`.
- `data`: the `pre-done` data, with the landed commit (`commit_sha`) and the integration mode.

### 2.3 Catalog and lists (#339)
- `AAPP::Hook` catalog: `on-freeze` and `on-done` under Action Delegates; the `post-issue` line names `log, queue, unqueue, fix, close, hotfix, abort, commit, branch, note`.
- `docs/reference/09-event-telemetry.md` §`post-issue`: the Withdraw row becomes Abort (`"abort"`, `issue_id`, `reason`); rows for Commit (`issue_ids`, `commit_sha`), Branch (`issue_id`, `branch`, `commit_sha`) and Note (`issue_id`, `author`, `date`).
- `templates/skills/aapp-hooks/registry.tsv` event comment: `on-freeze`, `on-done`, and the missing `on-release`.
- CHEATSHEET.md hook tiers: the `on-*` row names `on-start`, `on-freeze`, `on-done`, `on-refine`, `on-sync`, `on-integrate`, `on-release` (drops the non-existent `on-pickup`, `on-digest`).
- `docs/reference/04-plugin-and-hook-engine.md`: the event table and the diagram gain both events.

### 🔄 Migration & Compatibility Strategy
- **Compatibility Mode**: `Clean Break` (Default)
- **Fallback Inventory**: `None (Clean Break)`: new events only; no event is renamed.

---

## 🔨 3. Implementation Steps & Execution Checklist
*Phased progression checklist. Mark tasks completed (`[x]`) as you progress so any interrupted or resumed session knows exactly where to pick up.*

### Phase 1: Tests first
- [ ] Task 1.1: `t/verb/plan/freeze.t`: `test_on_freeze_refusal_restores_plan` (a refusing `on-freeze` leaves the plan unfrozen and no commit) and `test_on_freeze_runs_before_commit` (the handler's plan edit is in the freeze commit).
- [ ] Task 1.2: `t/verb/plan/freeze-start.t`: `test_on_freeze_refusal_starts_nothing` (no lock, no worktree, no commit; `on-start` not run).
- [ ] Task 1.3: `t/verb/plan/done.t`: `test_on_done_refusal_restores_archive` (plan back in current/, ledgers unchanged, branch not landed) and `test_on_done_runs_before_archive` (the handler sees the plan still in current/ and the branch landed; its edit to a plans-worktree file is in the done commit).

### Phase 2: Core Implementation
- [ ] Task 2.1: §2.1 in `lib/AAPP/Runner/Plan/Freeze.pm`, `lib/AAPP/Runner/Plan/Start.pm` and `lib/AAPP/Plan.pm`.
- [ ] Task 2.2: §2.2 in `lib/AAPP/Runner/Plan/Done.pm`.
- [ ] Task 2.3: §2.3 catalog in `lib/AAPP/Hook.pm`.

### Phase 3: Verification & Documentation
- [ ] Task 3.1: Verb contracts: `lib/docs/verbs/plan.md` (effects, refusals, the Phase 1 test lines), `lib/docs/verbs/group.md` (done's events).
- [ ] Task 3.2: §2.3 lists: `docs/reference/09-event-telemetry.md`, `docs/reference/04-plugin-and-hook-engine.md`, `templates/skills/aapp-hooks/registry.tsv`, `CHEATSHEET.md`.
- [ ] Task 3.3: `ARCHITECTURE.md`: the lifecycle hooks name both delegates.
- [ ] Task 3.4: Run `./aapp test strict quiet`; verify the `CHANGELOG.md` entry.
- [ ] Task 3.5: Log every finding outside the Target Files as an issue (`aapp issue log`); none stays in chat only.

---

## 💥 4. Blast Radius & System Boundaries
*Defines exactly what files may be modified or created. Serves as a strict boundary wall for execution.*

### 📂 Target Files (Modifications & Additions)
> **Rule for Execution Agent:** You are strictly forbidden from modifying any files outside of this explicit list without prior human approval.
>
> **Authoring rule:** the **first** `backticked path` on a line is the target. Everything after it is prose — the pre-commit hook ignores it, so naming another file in a description does *not* grant access to it. To add a second file, give it its own line. (`NEW FILE` and similar markers are skipped, so the path after them is used.)
- [ ] `lib/AAPP/Runner/Plan/Freeze.pm` -> `on-freeze` before the freeze commit.
- [ ] `lib/AAPP/Runner/Plan/Start.pm` -> `on-freeze` in a single-checkout freeze-start.
- [ ] `lib/AAPP/Plan.pm` -> `on-freeze` in a worktree freeze-start.
- [ ] `lib/AAPP/Runner/Plan/Done.pm` -> `on-done` before the done commit.
- [ ] `lib/AAPP/Hook.pm` -> catalog: both delegates, the `post-issue` actions.
- [ ] `t/verb/plan/freeze.t` -> `on-freeze` cases.
- [ ] `t/verb/plan/freeze-start.t` -> `on-freeze` refusal case.
- [ ] `t/verb/plan/done.t` -> `on-done` cases.
- [ ] `lib/docs/verbs/plan.md` -> effects, refusals, test lines.
- [ ] `lib/docs/verbs/group.md` -> done's events.
- [ ] `docs/reference/09-event-telemetry.md` -> `post-issue` actions and payloads.
- [ ] `docs/reference/04-plugin-and-hook-engine.md` -> event table and diagram.
- [ ] `templates/skills/aapp-hooks/registry.tsv` -> event comment.
- [ ] `CHEATSHEET.md` -> hook tiers.
- [ ] `ARCHITECTURE.md` -> lifecycle hooks.

### 🛑 Out of Bounds (Do Not Touch)
- [ ] `lib/AAPP/HookDispatcher.pm` -> dispatch and default modes stay as they are.
- [ ] `.agents/skills/aapp-hooks/registry.tsv` -> the project's own registry; the template is the source.

---

## ❓ 5. Open Questions (Optional / Gate)
*Use this section ONLY for genuine, unresolved decisions requiring human input. If the design is fully determined, write `*(None — design is fully specified)*`.*
*Do NOT populate with already-decided choices or answer questions yourself.*
* [ ] **Question 1 (`pre-issue` gate):** one `pre-issue` gate, mirroring `post-issue` (`data.event` names the action), run before an issue action writes anything or asks the tracker. Default: left out; no team policy needs it yet, and it touches every issue runner (about 10 files) and the tracker order; a plan of its own when a real use appears. Alternative: in this plan.
* [ ] **Question 2 (`on-freeze` in freeze-start):** Default: it runs, before `on-start`, in the one freeze-start transaction. Alternative: freeze-start runs `on-start` only.
* [ ] **Question 3 (an `on-done` handler's own changes):** Default: tracked files it changes in the plans worktree go into the done commit, as an `on-refine` handler's edit lands in the draft's commit. Alternative: the kit commits only its own paths; the handler commits its own.

---

## 📦 6. Change Log & Refinement History
*Tracks how the plan evolved across sessions.*
* **2026-12-27:** Drafted: `on-freeze`, `on-done`, #339.
