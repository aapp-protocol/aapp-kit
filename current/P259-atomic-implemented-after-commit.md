# 🗺️ Plan P-259: Atomic Implemented After Commit
* **Created:** 2026-12-27
* **Last Refined:** 2026-12-27
* **Target Issue:** #333
* **Plan ID:** P-259
* **Changelog:** Changed: in atomic commit mode a plan turns Implemented only once its one commit is recorded; `aapp commit`, `adopt` and `record` run the switch
* **Commit Mode:** microcommits
* **Changelog Mode:** plan
* **Status:** ⚡ In Development
* **Base:** `2dd845e5` (develop)
* **Worktree:** .workspace/P259 (plan/P259-atomic-implemented-after-commit)
* **Commits:** `9b149025`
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
🏁 Implemented means a plan's work is finished. In atomic commit mode (`aapp.commitMode = atomic`, the default) a plan's work ends with its one code commit. Today `implemented_ready` looks at §3 ticks and review items only, so ticking the last task before that commit turns the plan Implemented, and `aapp commit` then refuses the commit (an Implemented plan writes no code). The plan is stuck until a task is unticked.

Goal: in atomic mode a plan is ready only once its commit is recorded, and the commit that records it runs the switch. Ticking order stops mattering: tick-then-commit and commit-then-tick both end Implemented.

---

## 2. Technical Blueprint

### Readiness (`AAPP::Implemented::implemented_ready`)
- A plan or member (not a group plan, not a mini plan): at least one §3 task, every one ticked, no review item open, **and**, when `AAPP::Config::commit_mode()` is `atomic`, at least one recorded commit (`$doc->commits()`).
- `microcommits`: unchanged; the plan's commits are not counted.
- Group plans: unchanged (every member archived); a group plan makes no code commit.
- The mode comes from `AAPP::Config::commit_mode()`, the one accessor the atomic check in `AAPP::Runner::Commit::run` already uses; the plan's `* **Commit Mode:**` header stays a record only.

### The switch in the record commit (`AAPP::Runner::Commit::record_plan`)
- `record_plan` is the one place the commit form, `amend`, `adopt` and `record` commit the plan file. It runs `AAPP::Implemented::implemented_sync( $c->{pf}, 'commit' )` before `plans_commit`, so the Status line rides in the `plan(record):` commit, and `AAPP::Implemented::dispatch($change)` after it succeeds.
- It returns the change as a third value; the callers (commit form, `adopt`, `record`) name it in their message with `AAPP::Implemented::note`.
- Trigger value: `commit` (the verb), alongside `plan commit`, `review flag`, `review fix`, `done`, `group add`, `group remove`.
- Both ways: `record none` on a plan in development changes nothing (not ready); the write refusal already keeps `aapp commit` off an Implemented plan, so a record never reopens one.

### Unchanged
- `write_refusal`: an Implemented plan still writes and commits no code. A plan that commits first and ticks last turns Implemented in its `plan commit`, as today.

### 🔄 Migration & Compatibility Strategy
- **Compatibility Mode**: `Clean Break`
- **Fallback Inventory**: `None (Clean Break)`. A plan already Implemented without a commit stays so until a switch runs on it; no migration.

---

## 🔨 3. Implementation Steps & Execution Checklist

### Phase 1: Readiness
- [ ] Task 1.1: `implemented_ready` requires a recorded commit in atomic mode (§2 Readiness). Tests: `t/core/implemented.t::test_ready_atomic_needs_commit` (new: atomic with no commit is not ready, with one it is; microcommits ready without one; a group plan unaffected); `test_ready_plans`, `test_ready_review_items`, `test_sync_both_ways` altered: their fixtures record a commit.

### Phase 2: The record commit runs the switch
- [ ] Task 2.1: `record_plan` runs `implemented_sync` and `dispatch`, returns the change; the commit form, `adopt` and `record` name it in their message (§2). Tests: `t/verb/commit.t::test_commit_turns_atomic_plan_implemented` (new: atomic, every task ticked, no commit: the plan stays ⚡ In Development; `aapp commit` succeeds, its `plan(record):` commit carries 🏁 Implemented, the message names it, `plan.implemented` logged with trigger `commit`, `post-implemented` dispatched; `adopt` on such a plan does the same).

### Phase 3: Tests that relied on the old readiness
- [ ] Task 3.1: `t/verb/plan/commit.t::test_commit_switches_implemented`, `t/verb/review.t::test_review_switches_implemented` and `t/core/event_telemetry.t::test_status_switch_events` give their plan a recorded commit before the last tick (the flow they model). Checked, unchanged: `t/core/write-guard.t::test_implemented_plan_writes_nothing`, `t/verb/commit.t::test_implemented_plan_commits_no_code`, `t/core/pre-commit.t::test_implemented_plan_refused`.

### Phase 4: Documentation
- [ ] Task 4.1: `lib/docs/core/implemented.md` (readiness bullet, trigger list, test lines), `lib/docs/verbs/commit.md` (effect: the switch in the record commit; test line), `lib/docs/verbs/plan.md` and `lib/docs/verbs/review.md` (the last tick or settled item turns a *ready* plan Implemented).
- [ ] Task 4.2: `MANUAL.md` (the Implemented paragraph), `docs/reference/01-lifecycle-state-machine.md` §3.4b (Ready, Triggers), `docs/reference/02-cli-commands-and-verbs.md` (`plan commit` line), `docs/reference/21-review-process.md` (settling all returns), `docs/reference/09-event-telemetry.md` and `docs/reference/04-plugin-and-hook-engine.md` (trigger `commit`), `.agents/CODEMAP.md` (`Implemented.pm` readiness).

### Phase 5: Verification
- [ ] Task 5.1: Run the full kit suite (`./aapp test`) and syntax checks.
- [ ] Task 5.2: Log every finding outside the Target Files as an issue (`aapp issue log`); none stays in chat only.

---

## 💥 4. Blast Radius & System Boundaries

### 📂 Target Files (Modifications & Additions)
> **Rule for Execution Agent:** You are strictly forbidden from modifying any files outside of this explicit list without prior human approval.
>
> **Authoring rule:** the **first** `backticked path` on a line is the target. Everything after it is prose — the pre-commit hook ignores it, so naming another file in a description does *not* grant access to it. To add a second file, give it its own line. (`NEW FILE` and similar markers are skipped, so the path after them is used.)
- [ ] `lib/AAPP/Implemented.pm` -> readiness needs a recorded commit in atomic mode (Task 1.1).
- [ ] `lib/AAPP/Runner/Commit.pm` -> `record_plan` runs the switch; the commit form names it (Task 2.1).
- [ ] `lib/AAPP/Runner/Commit/Adopt.pm` -> names the switch in its message (Task 2.1).
- [ ] `lib/AAPP/Runner/Commit/Record.pm` -> names the switch in its message (Task 2.1).
- [ ] `t/core/implemented.t` -> new readiness test; fixtures record a commit (Task 1.1).
- [ ] `t/verb/commit.t` -> new switch test (Task 2.1).
- [ ] `t/verb/plan/commit.t` -> fixture records a commit (Task 3.1).
- [ ] `t/verb/review.t` -> fixture records a commit (Task 3.1).
- [ ] `t/core/event_telemetry.t` -> fixture records a commit (Task 3.1).
- [ ] `lib/docs/core/implemented.md` -> contract (Task 4.1).
- [ ] `lib/docs/verbs/commit.md` -> contract (Task 4.1).
- [ ] `lib/docs/verbs/plan.md` -> `plan commit` line (Task 4.1).
- [ ] `lib/docs/verbs/review.md` -> `flag`/`fix` line (Task 4.1).
- [ ] `MANUAL.md` -> Implemented paragraph (Task 4.2).
- [ ] `docs/reference/01-lifecycle-state-machine.md` -> §3.4b (Task 4.2).
- [ ] `docs/reference/02-cli-commands-and-verbs.md` -> `plan commit` line (Task 4.2).
- [ ] `docs/reference/21-review-process.md` -> settling all returns (Task 4.2).
- [ ] `docs/reference/09-event-telemetry.md` -> trigger `commit` (Task 4.2).
- [ ] `docs/reference/04-plugin-and-hook-engine.md` -> trigger `commit` (Task 4.2).
- [ ] `.agents/CODEMAP.md` -> `Implemented.pm` readiness (Task 4.2).

### 🛑 Out of Bounds (Do Not Touch)
- [ ] `lib/AAPP/Hooks/WriteGuard.pm` -> `write_refusal` keeps refusing an Implemented plan; no change.
- [ ] `lib/AAPP/Hooks/PreCommit.pm` -> same.

---

## ❓ 5. Open Questions (Optional / Gate)
* [x] **Question 1:** Let an Implemented atomic plan make its one commit, or hold Implemented back until the commit is recorded? — **Decision:** hold it back; only that keeps the Implemented contract (work finished, no code written).

---

## 📦 6. Change Log & Refinement History
* **2026-12-27:** Plan frozen and activated into ⚡ In Development via freeze-start.
*Tracks how the plan evolved across sessions.*
* **2026-12-27:** Plan initialized from issue #333.
* **2026-12-27:** Design, tasks and Target Files written; test inventory from a prototype run of the full suite.
