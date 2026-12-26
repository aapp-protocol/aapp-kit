# 🗺️ Plan P-242: Implemented Status
* **Created:** 2026-12-26
* **Last Refined:** 2026-12-26
* **Target Issue:** none
* **Plan ID:** P-242
* **Changelog:** Added: a plan whose tasks are all ticked and whose review items are settled turns Implemented
* **Commit Mode:** microcommits
* **Changelog Mode:** plan
* **Status:** 🟣 Under Review
* **Base:** none
* **Commits:** none
<!-- AAPP-PROTOCOL:START v0.9.0 -->
<!-- AAPP-PROTOCOL:END -->

---

## 1. Context & Architectural Goal
A plan whose work is finished stays ⚡ In Development until `done`, so nothing tells a person, an agent or a script that it only waits for a review or for landing. This plan adds the status `implemented`: an informal step between In Development and `done`, set and cleared by the kit from facts already in the plan, with no new verb and no new privilege.

- **A signal.** It shows in every status reader (`plan list`, `plan status`, the briefing, their `json`), and its switch is an event and a hook, so an orchestrator or a UI can react to it.
- **No privilege.** An implemented plan still holds its Target Files for every conflict check, so nothing takes them before it lands; it writes and commits no code. A review fix sends it back to In Development first.
- **One module.** The condition, the switch and the statuses that hold Target Files live in one module that reuses the readers already in the kit; the verbs only call it.

---

## 2. Technical Blueprint
1. **The status (`lib/AAPP/Config.pm`)**
   - A kit status in the registry: slug `implemented`, name `Implemented`, glyph `🏁`, heading `🏁 Implemented (Ready for Review or Done)`, rank 35 (after In Development, before Blocked). It gets its own lane in `plan list` and the briefing.
   - Matched by its name, like every status; the glyph is decoration.
2. **The module (`lib/AAPP/Implemented.pm`, NEW)**
   - **Condition** `implemented_ready($pf)`: every §3 task ticked (`AAPP::Doc::Plan::task_counts`) and no open review item (`AAPP::Review::findings` and `AAPP::Review::tasks`: no finding `open` or `planned`, no fix unticked; a fix `declined` is settled). A group plan has no §3 tasks: never ready.
   - **Switch** `implemented_sync($pf)`: for a plan In Development that is ready, sets `implemented`; for an implemented plan that is not, sets In Development; anything else is left alone. It writes the Status through `AAPP::Plan::set_status` (the caller's commit carries it), logs `plan.implemented` or `plan.reopened`, and returns what changed so the caller can name it and dispatch `post-implemented` / `post-reopened` after its commit.
   - **Holding** `holds_targets($pf_or_slug)`: true for `in-development` and `implemented`. Every check that keeps another plan off a plan's Target Files asks this, never a slug by name.
   - **Writing** `may_write($pf_or_slug)`: true for `in-development` only. The write guard, the pre-commit gate and `aapp commit` ask this.
3. **Where the switch runs**
   - `aapp plan commit` (`lib/AAPP/Runner/Plan/Commit.pm`): after the edit, before the commit: ticks, unticks and added tasks.
   - `aapp review flag` (`lib/AAPP/Runner/Review/Flag.pm`): a new open finding sends an implemented plan back.
   - `aapp review fix … done | declined` (`lib/AAPP/Runner/Review/Fix.pm`): the last open item settled turns it implemented.
   - Each in the same commit as the change that triggered it.
4. **Held, not writable**
   - Conflict checks count an implemented plan as holding its files: `start` / `freeze-start` refusals and the shared-target check (`lib/AAPP/Plan.pm`), `conflict-check` / `conflict-free`, `plan status` `shared_with`, amendment waits (`lib/AAPP/Amend.pm`, `lib/AAPP/Runner/Amend.pm`), the write guard's held-plan scan (`lib/AAPP/Hooks/WriteGuard.pm`), the pre-commit gate (`lib/AAPP/Hooks/PreCommit.pm`), the health engine (`lib/AAPP/Health.pm`), issue checks on plan files (`lib/AAPP/Issue.pm`).
   - Writes and code commits are refused for it: the write guard, the pre-commit gate, `aapp commit` (`lib/AAPP/Runner/Commit.pm`) and `aapp commit request` (`lib/AAPP/Runner/Commit/Request.pm`), naming the way back (a §3 task unticked or added, or a review finding).
   - Still allowed: `aapp plan rebase` (`lib/AAPP/Runner/Plan/Rebase.pm`), plan commits, `done` (`lib/AAPP/Runner/Plan/Done.pm`). `done` keeps accepting a plan In Development.
   - Readers that mean "in flight" count it: `in_flight` (`lib/AAPP/Doc/Head.pm`), the active-plan discovery (`lib/AAPP/Runner/Plan/Active.pm`, `lib/AAPP/Runner/Commit.pm`), the briefing (`lib/AAPP/Runner/Status.pm`), a group's started members (`lib/AAPP/Runner/Group.pm`) and the members `group merge` rebases (`lib/AAPP/Runner/Group/Merge.pm`). The review gate's implementing statuses (`lib/AAPP/Review.pm`) take it too.
   - Group-only checks (a group In Development) stay as they are: a group never turns implemented.
5. **Events and hooks (`lib/AAPP/Hook.pm`)**
   - Events `plan.implemented` and `plan.reopened` with the plan id and the trigger (`plan commit`, `review flag`, `review fix`).
   - Hooks `post-implemented` and `post-reopened` (observers) in the catalog.

### 🔄 Migration & Compatibility Strategy
- **Compatibility Mode**: `Clean Break` (Default)
- **Fallback Inventory**: `None (Clean Break)`

---

## 🔨 3. Implementation Steps & Execution Checklist
*Phased progression checklist. Mark tasks completed (`[x]`) as you progress so any interrupted or resumed session knows exactly where to pick up.*

### Phase 1: The status and the module
- [ ] Task 1.1: The registry row (§2.1); `plan_states.t` reads it and its lane; contract line.
- [ ] Task 1.2: `AAPP::Implemented` with `implemented_ready`, `implemented_sync`, `holds_targets`, `may_write` (§2.2); `t/core/implemented.t` (ready and not ready: an unticked task, an open finding, a planned finding, an unticked fix, a declined fix; a group plan; the switch both ways and its events); contract `lib/docs/core/implemented.md`.

### Phase 2: The switch in the verbs
- [ ] Task 2.1: `plan commit` runs the switch (§2.3); `plan/commit.t`: the last tick turns the plan implemented in the same commit, an untick or a new task sends it back; contract lines.
- [ ] Task 2.2: `review flag` and `review fix` run the switch (§2.3); `review.t`: a flag reopens, the last fix done or declined turns it implemented; contract lines.

### Phase 3: Held, not writable
- [ ] Task 3.1: Every slug match of §2.4 asks `holds_targets` or `may_write`; one task per command group, each with its tests: start and conflict checks (`plan/start.t`, `plan/conflict-check.t`, `plan/conflict-free.t`), amendments (`amend.t`), commits and amendment commits (`commit.t`), write guard and pre-commit (`write-guard.t`, `pre-commit.t`), rebase and done (`plan/rebase.t`, `plan/done.t`), readers (briefing, active plan, group, health, issue).
- [ ] Task 3.2: Hooks and events (§2.5); `hooks.t` lists them; `event_telemetry` contract.

### Phase 4: Documentation and verification
- [ ] Task 4.1: `01-lifecycle-state-machine.md` (the step and its rules), `21-review-process.md` (a finding reopens, settling all returns), `09-event-telemetry.md`, `04-plugin-and-hook-engine.md`, `02-cli-commands-and-verbs.md`, `08-output-json.md` (`implemented` among the status slugs).
- [ ] Task 4.2: Run the full suite.
- [ ] Task 4.3: Log every finding outside the Target Files as an issue (`aapp issue log`); none stays in chat only.

---

## 💥 4. Blast Radius & System Boundaries
*Defines exactly what files may be modified or created. Serves as a strict boundary wall for execution.*

### 📂 Target Files (Modifications & Additions)
> **Rule for Execution Agent:** You are strictly forbidden from modifying any files outside of this explicit list without prior human approval.
>
> **Authoring rule:** the **first** `backticked path` on a line is the target. Everything after it is prose — the pre-commit hook ignores it, so naming another file in a description does *not* grant access to it. To add a second file, give it its own line. (`NEW FILE` and similar markers are skipped, so the path after them is used.)
- [ ] `NEW FILE` -> `lib/AAPP/Implemented.pm` -> The condition, the switch, `holds_targets`, `may_write`.
- [ ] `NEW FILE` -> `t/core/implemented.t` -> The module's cases.
- [ ] `NEW FILE` -> `lib/docs/core/implemented.md` -> The module's contract.
- [ ] `lib/AAPP/Config.pm` -> The registry row.
- [ ] `lib/AAPP/Review.pm` -> Implementing statuses through the module.
- [ ] `lib/AAPP/Runner/Plan/Commit.pm` -> Runs the switch.
- [ ] `lib/AAPP/Runner/Review/Flag.pm` -> Runs the switch.
- [ ] `lib/AAPP/Runner/Review/Fix.pm` -> Runs the switch.
- [ ] `lib/AAPP/Plan.pm` -> Start refusals and conflict checks through `holds_targets`.
- [ ] `lib/AAPP/Amend.pm` -> Amendment waits through `holds_targets`.
- [ ] `lib/AAPP/Runner/Amend.pm` -> Requests refused on an implemented plan; waits through `holds_targets`.
- [ ] `lib/AAPP/Hooks/WriteGuard.pm` -> Held through `holds_targets`, writes through `may_write`.
- [ ] `lib/AAPP/Hooks/PreCommit.pm` -> Held through `holds_targets`, commits through `may_write`.
- [ ] `lib/AAPP/Runner/Commit.pm` -> Code commits refused on an implemented plan; active discovery.
- [ ] `lib/AAPP/Runner/Commit/Request.pm` -> Amendment commits refused on an implemented plan.
- [ ] `lib/AAPP/Runner/Plan/Rebase.pm` -> Accepts an implemented plan.
- [ ] `lib/AAPP/Runner/Plan/Done.pm` -> Accepts an implemented plan.
- [ ] `lib/AAPP/Runner/Plan/Active.pm` -> Active discovery counts it.
- [ ] `lib/AAPP/Doc/Head.pm` -> `in_flight` counts it.
- [ ] `lib/AAPP/Runner/Status.pm` -> The briefing counts it.
- [ ] `lib/AAPP/Runner/Group.pm` -> A started member includes an implemented one.
- [ ] `lib/AAPP/Runner/Group/Merge.pm` -> Members to rebase include implemented ones.
- [ ] `lib/AAPP/Health.pm` -> Counts it with the plans in flight.
- [ ] `lib/AAPP/Issue.pm` -> Issue checks on plan files count it as holding.
- [ ] `lib/AAPP/Hook.pm` -> `post-implemented`, `post-reopened` in the catalog.
- [ ] `t/core/plan_states.t` -> The registry row and its lane.
- [ ] `t/verb/plan/commit.t` -> The switch on ticks.
- [ ] `t/verb/review.t` -> The switch on findings and fixes.
- [ ] `t/verb/plan/start.t` -> Start refused on a target an implemented plan holds.
- [ ] `t/verb/plan/conflict-check.t` -> `conflict-check` counts it.
- [ ] `t/verb/plan/conflict-free.t` -> `conflict-free` counts it.
- [ ] `t/verb/amend.t` -> Requests refused; waits count it.
- [ ] `t/verb/commit.t` -> Code commits and amendment commits refused, naming the way back.
- [ ] `t/core/write-guard.t` -> Writes refused; held for other plans.
- [ ] `t/core/pre-commit.t` -> Commits refused; held for other plans.
- [ ] `t/verb/plan/rebase.t` -> Rebase accepted.
- [ ] `t/verb/plan/done.t` -> Done accepted.
- [ ] `t/verb/hooks.t` -> The two hooks listed.
- [ ] `lib/docs/core/plan_states.md` -> Contract line.
- [ ] `lib/docs/core/write-guard.md` -> Contract lines.
- [ ] `lib/docs/core/pre-commit.md` -> Contract lines.
- [ ] `lib/docs/core/event_telemetry.md` -> The two events.
- [ ] `lib/docs/verbs/plan.md` -> Contract lines and effects.
- [ ] `lib/docs/verbs/review.md` -> Contract lines and effects.
- [ ] `lib/docs/verbs/commit.md` -> Refusal and contract lines.
- [ ] `lib/docs/verbs/amend.md` -> Refusal and contract lines.
- [ ] `lib/docs/verbs/hooks.md` -> The two hooks.
- [ ] `docs/reference/01-lifecycle-state-machine.md` -> The step and its rules.
- [ ] `docs/reference/21-review-process.md` -> Reopen and return.
- [ ] `docs/reference/09-event-telemetry.md` -> The two events.
- [ ] `docs/reference/04-plugin-and-hook-engine.md` -> The two hooks.
- [ ] `docs/reference/02-cli-commands-and-verbs.md` -> The status in the verbs that read it.
- [ ] `docs/reference/08-output-json.md` -> `implemented` among the status slugs.

### 🛑 Out of Bounds (Do Not Touch)
- [ ] `lib/AAPP/Runner/Group/Check.pm` -> Group-only status checks: a group never turns implemented.
- [ ] `lib/AAPP/GroupDocs.pm` -> Group-only status checks.

---

## ❓ 5. Open Questions (Optional / Gate)
*Use this section ONLY for genuine, unresolved decisions requiring human input. If the design is fully determined, write `*(None — design is fully specified)*`.*
*Do NOT populate with already-decided choices or answer questions yourself.*
*(None — design is fully specified)*

---

## 📦 6. Change Log & Refinement History
*Tracks how the plan evolved across sessions.*
* **2026-12-26:** Drafted from the chat decisions: set by `plan commit`, `review flag` and `review fix` from ticks and review items; held, not writable; events and hooks; one module.
