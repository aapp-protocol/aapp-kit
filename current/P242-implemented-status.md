# 🗺️ Plan P-242: Implemented Status
* **Created:** 2026-12-26
* **Last Refined:** 2026-12-26
* **Target Issue:** none
* **Plan ID:** P-242
* **Changelog:** Added: a plan whose tasks are all ticked and whose review items are settled turns Implemented
* **Commit Mode:** microcommits
* **Changelog Mode:** plan
* **Status:** ⚡ In Development
* **Base:** `cbd7c1aa` (develop)
* **Worktree:** .workspace/P242 (plan/P242-implemented-status)
* **Commits:** `dac5e101`, `4817e1c8`, `e44513fb`, `649c3b50`, `07c63f25`, `2c8c428f`, `469df205`, `fae0fc95`, `e8c2ba1b`, `013c1d4b`, `9378d5cd`, `7d0c76b3`, `43bfba88`, `80c21ff9`, `65d772a9`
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
   - **Condition** `implemented_ready($pf)`: no open review item (`AAPP::Review::findings` and `AAPP::Review::tasks`: no finding `open` or `planned`, no fix unticked; a fix `declined` is settled), and:
     - a plan or a member: at least one §3 task and every one ticked (`AAPP::Doc::Plan::task_counts`: `$total > 0 && $done == $total`);
     - a group plan: at least one member and every member archived, in `done/` or a release folder, none left in `current/` (`AAPP::Runner::Group::member_board` locations). A member only Implemented has not landed on the feature branch yet, so it keeps its group In Development;
     - a mini plan (`AAPP::MiniPlan::is_mini`) never: it lands through `aapp issue close`.
   - **Switch** `implemented_sync($pf)`: for a plan In Development that is ready, sets `implemented`; for an implemented plan that is not, sets In Development; anything else is left alone. It writes the Status through `AAPP::Plan::set_status` (the caller's commit carries it), logs `plan.implemented` or `plan.reopened`, and returns what changed so the caller can name it and dispatch `post-implemented` / `post-reopened` after its commit.
   - **Holding** `holds_targets($pf_or_slug)`: true for `in-development` and `implemented`. Every check that keeps another plan off a plan's Target Files asks this, never a slug by name.
   - **Writing** `may_write($pf_or_slug)`: true for `in-development` only. The write guard, the pre-commit gate and `aapp commit` ask this.
3. **Where the switch runs**
   - `aapp plan commit` (`lib/AAPP/Runner/Plan/Commit.pm`): after the edit, before the commit: a tick or an untick. The design lock stays as it is (a locked plan takes only ticks and Change Log lines; no §3 task is added), and it covers an implemented plan as it covers one In Development: `Plan/Commit.pm` and the pre-commit gate's §2/§4 lock (`lib/AAPP/Hooks/PreCommit.pm`) include `implemented`.
   - `aapp review flag` (`lib/AAPP/Runner/Review/Flag.pm`): a new open finding sends an implemented plan back.
   - `aapp review fix … done | declined` (`lib/AAPP/Runner/Review/Fix.pm`): the last open item settled turns it implemented.
   - For a group plan: a member's `done` (`lib/AAPP/Runner/Plan/Done.pm`) runs the switch on its group, so the last member archived turns the group implemented; `group add` (`lib/AAPP/Runner/Group/Add.pm`) sends it back (a restored plan comes back in no group and rejoins only through `group add`). `group remove` (`lib/AAPP/Runner/Group/Remove.pm`) runs the switch on its group, and `group add` also on the old group a member moves out of: either can leave a group with every remaining member archived. `review flag` and `review fix` on the group plan work as for any plan.
   - Each in the same commit as the change that triggered it.
4. **Held, not writable**
   - Conflict checks count an implemented plan as holding its files: `start` / `freeze-start` refusals and the shared-target check (`lib/AAPP/Plan.pm`), and in the same file `refuse_unless_incubator` (no `freeze` or `tdd` of an implemented plan), `owner_check` (only its owner's checkout commits it), `member_recorded` (under `strict`, a `group add` into an implemented group writes its ledger entry) and `waves` (no implemented member in a pending wave), `conflict-check` / `conflict-free`, `plan status` `shared_with`, amendment waits (`lib/AAPP/Amend.pm`, `lib/AAPP/Runner/Amend.pm`), the write guard's held-plan scan (`lib/AAPP/Hooks/WriteGuard.pm`), the pre-commit gate (`lib/AAPP/Hooks/PreCommit.pm`), the health engine (`lib/AAPP/Health.pm`), issue checks on plan files (`lib/AAPP/Issue.pm`).
   - Writes and code commits are refused for it: the write guard, the pre-commit gate, `aapp commit` (`lib/AAPP/Runner/Commit.pm`) and `aapp commit request` (`lib/AAPP/Runner/Commit/Request.pm`), naming the way back (a §3 task unticked, or a review finding). In the pre-commit gate the refusal covers code commits only, never a plans commit, and runs before its TDD and atomic-commit checks.
   - Still allowed: `aapp plan rebase` (`lib/AAPP/Runner/Plan/Rebase.pm`), plan commits, `done` (`lib/AAPP/Runner/Plan/Done.pm`). `done` keeps accepting a plan In Development.
   - Readers that mean "in flight" count it: `in_flight` (`lib/AAPP/Doc/Head.pm`), the active-plan discovery (`lib/AAPP/Runner/Plan/Active.pm`, `lib/AAPP/Runner/Commit.pm`), the briefing (`lib/AAPP/Runner/Status.pm`), a group's started members and a member's board tail, which shows its worktree for an implemented member as for one In Development (`lib/AAPP/Runner/Group.pm`) and the members `group merge` rebases (`lib/AAPP/Runner/Group/Merge.pm`). The review gate's implementing statuses (`lib/AAPP/Review.pm`) take it too.
   - An implemented group still holds its feature branch and its ledger: `group check` (`lib/AAPP/Runner/Group/Check.pm`), `group refresh` and its docs check (`lib/AAPP/GroupDocs.pm`), `group merge` (`lib/AAPP/Runner/Group/Merge.pm`) and `group done` (through `Plan/Done.pm`, which it delegates to) accept it as they accept a group In Development; a group's members still start from it only while it is In Development (`lib/AAPP/Plan.pm`, a group implemented has no member left to start).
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
- [x] Task 1.1: The registry row (§2.1); `plan_states.t` reads it and its lane; contract line.
- [x] Task 1.2: `AAPP::Implemented` with `implemented_ready`, `implemented_sync`, `holds_targets`, `may_write` (§2.2); `t/core/implemented.t` (ready and not ready: an unticked task, no §3 task, a mini plan, an open finding, a planned finding, an unticked fix, a declined fix; a group plan with no member, with a member in `current/`, an implemented member, every member archived; the switch both ways and its events); contract `lib/docs/core/implemented.md`.

### Phase 2: The switch in the verbs
- [x] Task 2.1: `plan commit` runs the switch (§2.3); `plan/commit.t`: the last tick turns the plan implemented in the same commit, an untick sends it back, a §2 or §4 change of an implemented plan is refused by the design lock; contract lines.
- [x] Task 2.2: `review flag` and `review fix` run the switch (§2.3); `review.t`: a flag reopens, the last fix done or declined turns it implemented; contract lines.
- [x] Task 2.3: The group switch (§2.3): a member's `done` runs it on the group (`plan/done.t`: the last member archived turns the group implemented in the archive commit); `group add` sends it back; `group remove` of the last open member, and `group add` moving it out of its old group, turn that group implemented (`group.t`); contract lines.

### Phase 3: Held, not writable
- [ ] Task 3.1: Every slug match of §2.4 asks `holds_targets` or `may_write`; one task per command group, each with its tests: start and conflict checks (`plan/start.t`, `plan/conflict-check.t`, `plan/conflict-free.t`), amendments (`amend.t`), commits and amendment commits (`commit.t`), write guard and pre-commit (`write-guard.t`, `pre-commit.t`), rebase and done (`plan/rebase.t`, `plan/done.t`), readers (briefing, active plan, group, health, issue); an implemented group accepted by `group check`, `refresh`, `merge` and `done` (`group.t`).
- [x] Task 3.2: Hooks and events (§2.5); `hooks.t` lists them; `event_telemetry` contract.

### Phase 4: Documentation and verification
- [x] Task 4.1: `MANUAL.md` (the status, and implementation review on an implemented plan), `.agents/CODEMAP.md` (the new module), `01-lifecycle-state-machine.md` (the step and its rules), `21-review-process.md` (a finding reopens, settling all returns), `09-event-telemetry.md`, `04-plugin-and-hook-engine.md`, `02-cli-commands-and-verbs.md`, `08-output-json.md` (`implemented` among the status slugs).
- [x] Task 4.2: Run the full suite.
- [x] Task 4.3: Log every finding outside the Target Files as an issue (`aapp issue log`); none stays in chat only.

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
- [ ] `lib/AAPP/Runner/Plan/Commit.pm` -> Runs the switch; the design lock covers `implemented`.
- [ ] `lib/AAPP/Runner/Review/Flag.pm` -> Runs the switch.
- [ ] `lib/AAPP/Runner/Review/Fix.pm` -> Runs the switch.
- [ ] `lib/AAPP/Plan.pm` -> Start refusals, conflict checks, `refuse_unless_incubator`, `owner_check`, `member_recorded`, `waves` through `holds_targets`.
- [ ] `lib/AAPP/Amend.pm` -> Amendment waits through `holds_targets`.
- [ ] `lib/AAPP/Runner/Amend.pm` -> Requests refused on an implemented plan; waits through `holds_targets`.
- [ ] `lib/AAPP/Hooks/WriteGuard.pm` -> Held through `holds_targets`, writes through `may_write`.
- [ ] `lib/AAPP/Hooks/PreCommit.pm` -> Held through `holds_targets`; code commits through `may_write`, before the TDD and atomic checks; the §2/§4 lock covers `implemented`.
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
- [ ] `lib/AAPP/Runner/Group/Add.pm` -> A new member sends an implemented group back; the switch also runs on the old group.
- [ ] `lib/AAPP/Runner/Group/Remove.pm` -> Runs the switch on its group.
- [ ] `lib/AAPP/Runner/Group/Check.pm` -> Accepts an implemented group.
- [ ] `lib/AAPP/GroupDocs.pm` -> Accepts an implemented group.
- [ ] `MANUAL.md` -> The status; implementation review on an implemented plan.
- [ ] `.agents/CODEMAP.md` -> The new module.
- [ ] `t/verb/group.t` -> Group switch on `group add`; an implemented group accepted by check, refresh, merge, done.
- [ ] `lib/docs/verbs/group.md` -> Contract lines and effects.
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
- [ ] `lib/AAPP/Runner/Issue/Fix.pm` -> `issue fix … group` retargets only to a group In Development; an implemented group takes no new fix.

### Amendments
- **DEV-1** 2026-12-26 · `lib/AAPP/Plan.pm` · group done's own docs commit passes the implemented refusal through AAPP_DONE_COMMIT, set only by group_done_docs (done stays allowed)
- **DEV-2** 2026-12-26 · `lib/docs/core/event_telemetry.md` · Unchanged: it names only event_telemetry.t tests, not a target; plan.implemented/reopened and their hooks are tested in implemented.t
- **R1** 2026-12-27 · P-242 · `t/core/event_telemetry.t` · plan.implemented and plan.reopened hook test beside the event_telemetry contract — committed
- **R2** 2026-12-27 · P-242 · `t/verb/status.t` · briefing shows an implemented plan's progress — approved (Lorand Veres)
- **R3** 2026-12-27 · P-242 · `lib/docs/verbs/status.md` · contract line for the implemented progress test — approved (Lorand Veres)
- **R4** 2026-12-27 · P-242 · `t/verb/plan/active.t` · auto-discovery finds an implemented plan — approved (Lorand Veres)
- **R5** 2026-12-27 · P-242 · `t/core/plan_resolver.t` · health pair7 counts implemented plans — approved (Lorand Veres)
- **R6** 2026-12-27 · P-242 · `lib/docs/core/plan_resolver.md` · contract line for the pair7 implemented test — approved (Lorand Veres)
- **R7** 2026-12-27 · P-242 · `t/verb/issue.t` · issue close names an implemented plan listing a fixed file — approved (Lorand Veres)
- **R8** 2026-12-27 · P-242 · `lib/docs/verbs/issue.md` · contract line for the implemented listing test — approved (Lorand Veres)
- **R9** 2026-12-27 · P-242 · `t/core/group_docs.t` · an implemented group's stale section names group refresh — approved (Lorand Veres)
- **R10** 2026-12-27 · P-242 · `lib/docs/core/group_docs.md` · contract line for the implemented refresh hint — approved (Lorand Veres)

---

## ❓ 5. Open Questions (Optional / Gate)
*Use this section ONLY for genuine, unresolved decisions requiring human input. If the design is fully determined, write `*(None — design is fully specified)*`.*
*Do NOT populate with already-decided choices or answer questions yourself.*
*(None — design is fully specified)*

---

## 📦 6. Change Log & Refinement History
* **2026-12-26:** Plan frozen and activated into ⚡ In Development via freeze-start.
*Tracks how the plan evolved across sessions.*
* **2026-12-26:** Design review: the design lock stays and covers `implemented` (no added §3 task); an empty §3, an empty group and a mini plan are never ready; four `Plan.pm` checks listed; `group remove` and the old group of `group add` run the switch; `group info` tail, pre-commit order, `MANUAL.md`, `.agents/CODEMAP.md`.
* **2026-12-26:** A group plan turns implemented when every member is archived; a member's `done` and `group add` run its switch.
* **2026-12-26:** Drafted from the chat decisions: set by `plan commit`, `review flag` and `review fix` from ticks and review items; held, not writable; events and hooks; one module.
