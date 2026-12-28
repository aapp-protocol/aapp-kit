# 🗺️ Plan P-261: Done Refuses Open Tasks
* **Created:** 2026-12-27
* **Last Refined:** 2026-12-27
* **Target Issue:** #310
* **Plan ID:** P-261
* **Changelog:** Changed: `done` refuses a plan with open §3 tasks; a dropped task is closed by `aapp amend deviation <id> task <n.m>`
* **Commit Mode:** microcommits
* **Changelog Mode:** plan
* **Status:** ✅ Done
* **Base:** `49b3b14f` (develop)
* **Worktree:** .workspace/P261 (plan/P261-done-refuses-open-tasks)
* **Commits:** `29a3fb13`
<!-- AAPP-PROTOCOL:START v0.9.0 -->
<!-- AAPP-PROTOCOL:END -->

---

## 1. Context & Architectural Goal
`aapp done` archives a plan with no §3 task ticked: it checks only Required Tests boxes and review items (#310). A plan is archived as finished, so every task must be closed first. A task given up must not block `done` forever: it is closed by a deviation, which records why in the amendment ledger.

Scope: the first two points of pickup `task-gates-phase-checkpoints.md` (done refuses open tasks; deviation-closed tasks). Phase checkpoints stay out.

---

## 2. Technical Blueprint

### Closed tasks (`AAPP::Doc::Plan`)
- `AAPP::Doc::Body::checkbox_parse` reads a third box state, `- [-]`: `{ ticked => 0, dropped => 1, text }`. Every caller keeps its meaning of `ticked`.
- `task_boxes($doc)`: §3's checkboxes, each with `closed`: ticked, or dropped with a trailing `(DEV-<k>)` naming a deviation in force (not withdrawn) in the plan's `### Amendments` (`AAPP::Amend::deviations`).
- `task_counts` counts closed boxes; `open_tasks($doc)` lists the texts of the others; `next_task` skips closed ones. One reader for `done`, `implemented_ready`, `plan status` and `aapp status`.

### `done` refuses open tasks (`AAPP::Runner::Plan::Done`)
- `tasks_gate`, after `tdd_gate` (its Required Tests message stays the first answer for a TDD plan) and before `commits_gate`: a plan in no group or a member (not a group plan; a mini plan never reaches `done`) with `open_tasks` → exit 1, `Plan has open §3 tasks:` and each, then `Tick each finished task (aapp plan commit), or close a dropped one with 'aapp amend deviation <id> task <n.m> "<reason>"'.` Before any lock or landing.

### Closing a dropped task (`aapp amend deviation … task <n.m>`)
- `aapp amend deviation <pid> [ file <path> ] [ task <n.m> ] "<reason>"`: `task` names an open §3 line `Task <n.m>:`; the deviation line is written as today, and that task line becomes `- [-] Task <n.m>: … (DEV-<k>)`, in the same `amend(deviation):` commit. An unknown or closed task is refused, nothing written.
- `aapp amend withdraw <pid> DEV-<k>` puts a task it closed back to `- [ ] Task <n.m>: …` (the `(DEV-<k>)` dropped) in its commit.
- Both run the implemented switch (`AAPP::Implemented`, triggers `amend deviation`, `amend withdraw`) in their commit: closing the last open task can make a plan ready; a withdraw reopens it.
- A hand edit to `[-]` stays refused by the design lock (`ticks()` accepts ` `, `x`, `X` only): a task is dropped only through a deviation.

### Tests
- Test plans reach `done` with their tasks ticked: `AAPP::Tests::tick_tasks($doc)` ticks every `- [ ] Task` line; `tasks_ticked($id)` does it for a plan in `current/` and commits that file alone in `.plans`, unsigned and without hooks (no implemented switch). A plan with nothing to tick is left alone; one with an uncommitted edit dies (tick before the edit). The `done` helpers call it; a test that snapshots `.plans` or sets a trap (a lock, a signing failure) calls it first; a plan whose commits are recorded by hand is ticked at setup.

### 🔄 Migration & Compatibility Strategy
- **Compatibility Mode**: `Clean Break`
- **Fallback Inventory**: `None (Clean Break)`

---

## 🔨 3. Implementation Steps & Execution Checklist

### Phase 1: Closed tasks
- [x] Task 1.1: `checkbox_parse` reads `[-]`; `task_boxes`, `open_tasks`; `task_counts` and `next_task` through them (§2 Closed tasks). Tests: `t/core/doc_body.t::test_checkbox_dropped` (new), `t/core/doc_plan.t::test_task_boxes_closed_by_deviation` (new: ticked closed; dropped with a deviation in force closed; dropped with a withdrawn or missing one open; counts and next task follow).
- [x] Task 1.2: `plan status` lists a dropped task as `[-]`. Test: `t/verb/plan/status.t::test_tasks_show_dropped` (new).

### Phase 2: done refuses open tasks
- [x] Task 2.1: the refusal in `done` (§2). Test: `t/verb/plan/done.t::test_done_refuses_open_tasks` (new: open tasks listed, nothing changed; a deviation-closed task passes).
- [x] Task 2.2: `AAPP::Tests::tick_tasks` and `tasks_ticked`; their calls in the `done` helpers of `t/core/integrate.t`, `t/actions/E0.pm` (`verb_ok`), `t/actions/E6.pm` (`started_plan` ticks at setup; `done_case`, `done_call`), `t/core/event_telemetry.t` (`posted`), and before the `done` calls of `t/verb/plan/done.t` (`done_ready`), `t/verb/issue.t` and `t/core/hooks.t` (A582).

### Phase 3: deviation closes a task
- [x] Task 3.1: `amend deviation … task <n.m>` and the withdraw undo, with the implemented switch (§2). Tests: `t/verb/amend.t::test_deviation_closes_task` (new: the task line `[-] … (DEV-k)` and the deviation in one commit; unknown or closed task refused; the last task closed turns the plan Implemented), `t/verb/amend.t::test_withdraw_reopens_task` (new).

### Phase 4: Documentation
- [x] Task 4.1: contracts `lib/docs/core/doc_body.md`, `lib/docs/core/doc_plan.md`, `lib/docs/verbs/plan.md` (`done` refusal; `status` `[-]`), `lib/docs/verbs/amend.md` (`task`, withdraw), `lib/docs/core/implemented.md` (closed tasks, triggers).
- [x] Task 4.2: `MANUAL.md`, `docs/reference/01-lifecycle-state-machine.md` (done preconditions, Implemented ready), `docs/reference/02-cli-commands-and-verbs.md` (`amend deviation … task`), `docs/reference/16-group-amendments.md` (deviation closes a task), `docs/reference/09-event-telemetry.md` and `docs/reference/04-plugin-and-hook-engine.md` (triggers), `templates/documents/plan-template.md` (§3 note: a dropped task closes by a deviation), `.agents/CODEMAP.md`.

### Phase 5: Verification
- [x] Task 5.1: Run the full kit suite (`./aapp test`) and syntax checks.
- [x] Task 5.2: Log every finding outside the Target Files as an issue (`aapp issue log`); none stays in chat only.

---

## 💥 4. Blast Radius & System Boundaries

### 📂 Target Files (Modifications & Additions)
> **Rule for Execution Agent:** You are strictly forbidden from modifying any files outside of this explicit list without prior human approval.
>
> **Authoring rule:** the **first** `backticked path` on a line is the target. Everything after it is prose — the pre-commit hook ignores it, so naming another file in a description does *not* grant access to it. To add a second file, give it its own line. (`NEW FILE` and similar markers are skipped, so the path after them is used.)
- [ ] `lib/AAPP/Doc/Body.pm` -> `checkbox_parse` reads `[-]` (Task 1.1).
- [ ] `lib/AAPP/Doc/Plan.pm` -> `task_boxes`, `open_tasks`, `task_counts`, `next_task` (Task 1.1).
- [ ] `lib/AAPP/Runner/Plan/Status.pm` -> `[-]` in the task list (Task 1.2).
- [ ] `lib/AAPP/Runner/Plan/Done.pm` -> the open-task refusal (Task 2.1).
- [ ] `lib/AAPP/Runner/Amend.pm` -> `deviation … task`, withdraw undo, implemented switch (Task 3.1).
- [ ] `lib/AAPP/Tests.pm` -> `tasks_ticked` (Task 2.2).
- [ ] `t/core/doc_body.t` -> new test (Task 1.1).
- [ ] `t/core/doc_plan.t` -> new test (Task 1.1).
- [ ] `t/verb/plan/status.t` -> new test (Task 1.2).
- [ ] `t/verb/plan/done.t` -> new test; ticks before done (Tasks 2.1, 2.2).
- [ ] `t/verb/amend.t` -> new tests (Task 3.1).
- [ ] `t/core/integrate.t` -> ticks in its done helpers (Task 2.2).
- [ ] `t/actions/E0.pm` -> ticks in `verb_ok` for done (Task 2.2).
- [ ] `t/actions/E6.pm` -> `done_call` (Task 2.2).
- [ ] `t/core/event_telemetry.t` -> ticks before done (Task 2.2).
- [ ] `t/verb/issue.t` -> ticks before done (Task 2.2).
- [ ] `t/core/hooks.t` -> ticks before done (Task 2.2).
- [ ] `lib/docs/core/doc_body.md` -> contract (Task 4.1).
- [ ] `lib/docs/core/doc_plan.md` -> contract (Task 4.1).
- [ ] `lib/docs/verbs/plan.md` -> contract (Task 4.1).
- [ ] `lib/docs/verbs/amend.md` -> contract (Task 4.1).
- [ ] `lib/docs/core/implemented.md` -> contract (Task 4.1).
- [ ] `MANUAL.md` -> invariants (Task 4.2).
- [ ] `docs/reference/01-lifecycle-state-machine.md` -> done, Implemented (Task 4.2).
- [ ] `docs/reference/02-cli-commands-and-verbs.md` -> amend deviation task (Task 4.2).
- [ ] `docs/reference/16-group-amendments.md` -> deviation closes a task (Task 4.2).
- [ ] `docs/reference/09-event-telemetry.md` -> triggers (Task 4.2).
- [ ] `docs/reference/04-plugin-and-hook-engine.md` -> triggers (Task 4.2).
- [ ] `templates/documents/plan-template.md` -> §3 note (Task 4.2).
- [ ] `.agents/CODEMAP.md` -> Doc::Plan readers (Task 4.2).

### 🛑 Out of Bounds (Do Not Touch)
- [ ] `lib/AAPP/Runner/Plan/Commit.pm` -> `ticks()` stays as is: `[-]` comes only through a deviation.

---

## ❓ 5. Open Questions (Optional / Gate)
* [x] **Question 1:** Scope: done refusal and deviation-closed tasks only, or phase checkpoints too? — **Decision:** points 1 and 2 only; phase checkpoints later.

---

## 📦 6. Change Log & Refinement History
* **2026-12-28:** Plan implementation completed and archived to done/.
* **2026-12-27:** Plan frozen and activated into ⚡ In Development via freeze-start.
*Tracks how the plan evolved across sessions.*
* **2026-12-27:** Plan initialized from issue #310.
* **2026-12-27:** Design, tasks and Target Files written; test fallout measured on a prototype.
