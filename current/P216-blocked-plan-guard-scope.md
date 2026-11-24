# 🗺️ Plan P-216: Blocked Plan Guard Scope
* **Created:** 2026-11-23 | **Last Refined:** 2026-11-24
* **Target Issue / Milestone:** #288
* **Plan ID:** P-216
* **Changelog:** Changed: Align `BLOCKED` plan semantics across hooks, design locks, `inflight`, `check_collisions`, `freeze`, `freeze-start`, `join`, and `conflict-free`
* **Commit Mode:** microcommits
* **Changelog Mode:** plan
* **Status:** ⚡ In Development
* **Base:** `37c5a700` (develop)
* **Worktree:** .workspace/P216 (plan/P216-blocked-plan-guard-scope)
* **Commits:** `f44a7ed6`, `6afdc3d3`
<!-- AAPP-PROTOCOL:START v0.9.0 -->
<!-- AAPP-INVARIANTS v0.9.0 -->
> ### ⚡ Critical Execution Invariants (Read Before Writing Code)
> 1. **Blast Radius Lock**: You are strictly confined to the files listed under `### 📂 Target Files`. If write-guard refuses an edit, **do NOT bypass it** with shell scripts or sed — ask the user to add the file to Target Files first.
> 2. **Changelog Requirement**: Every commit touching source code **must** update `CHANGELOG.md` (or `.plans/CHANGELOG.md`). Run syntax checks and automated tests *before* updating the changelog.
> 3. **Attribution Trailer**: Respect configured repo attribution (`git config aapp.aiAttribution`: `none | lax | strict | notes`). When operating in `lax` or `strict` mode, AI commits must carry standard emailless semantic trailers (`AI-Agent:`, `AI-Vendor:`, `AI-Model:`). Synthetic emails are forbidden.
> 4. **Plan-Bound Commits**: Commit implementation with `aapp commit "<msg>" [agent <Agent> vendor <Vendor> model <Model>] [note "<text>"]` (or set `AAPP_AGENT_*`) so the plan records its commits. Never stage or commit the plan file yourself — the helper commits it alone. `aapp done` archives only recorded work.
> 5. **Mid-Execution Bugs**:
>    - *Non-blocking* (a bug, gap or stale text, including outside your Target Files): do not fix it; log it as an issue (`aapp issue log <sev> <type> "<symptom>" file <path>…`) and continue your plan.
>    - *Blocking and unrelated to this plan's change* (even in one of your own Target Files): run `aapp issue hotfix "<text>" file <path>…` (add `plan` when it clearly needs its own plan) and stop; it logs the issue, queues it and blocks this plan (in a single checkout it also stashes your uncommitted work in those files). The fix runs in the main checkout (`aapp issue fix next-blocker`).
>    - *Caused by this plan's change, or in code it must rewrite anyway*: that is plan work; fix it here.
> 6. **User Documentation Sync**: If your implementation introduces or alters user-facing behavior, CLI commands/options, configuration flags, or operational workflows, you **must** update documentation in accordance with the locations and conventions defined in `.agents/PROJECT.MD` (e.g. `MANUAL.md`, `README.md`, or `docs/`). End users and adopters must never be left guessing about new or changed system behavior. Documentation files and `.agents/PROJECT.MD` are always-allowed workspace invariants.
> 7. **Architecture & Codemap Sync**: If your implementation introduces new files, functions, CLI verbs, or alters architectural boundaries, you **must** update `ARCHITECTURE.md` and `.agents/CODEMAP.md` (or repo-root `CODEMAP.md`). Both files are always-allowed workspace invariants. A group member (`* **Group:**`) leaves both to its group plan's `## Architecture & Codemap` section, which the group's `done` applies.
> 8. **Fail-Closed Invariant**: Silent fallbacks (`|| true`, `|| pwd`, unchecked defaults, empty catch blocks) are strictly prohibited. Every operation must fail closed with a clear diagnostic unless a fallback is explicitly justified in code comments and registered under §2's Fallback Inventory.
> 9. **Execution Scratchpad (Optional Helper)**: Use `.plans/pickup/scratch/<plan-id>.md` as a shared working board when a task benefits from it—jotting notes, edge cases, or breaking a large §3 task into micro-tasks to resume across sessions or delegate to subagents (tick the §3 task only once its micro-tasks are verified). Check it when resuming if non-empty, and update its `Handoff State` before yielding. Out-of-scope findings still follow Invariant 5 at once, and anything that must last goes into the plan or a commit before done/abort removes the file; never cite the scratch file in a plan, a commit or the changelog.
> 10. **Project Rules**: Apply every rule in `.agents/PROJECT.MD` while implementing: its conventions, checks and documentation targets bind this plan as much as the invariants above.
<!-- AAPP-PROTOCOL:END -->

---

## 1. Context & Architectural Goal
`🟥 BLOCKED` currently has conflicting meanings across the kit: `WriteGuard.pm` and `PreCommit.pm` scan every `🟥 BLOCKED` plan in `.plans/current/` and refuse any write or commit touching its Target Files (blocking unrelated `⚡ In Development` plans and pre-start `🟣 Under Review` plans, and risking deadlocks), `Plan.pm::inflight` drops halted `⚡` plans from collision checks, `Join.pm` and `ConflictFree.pm` treat every blocked plan as already started, `refuse_unless_incubator` refuses to freeze a plan blocked before it started, and the design locks (`Plan::Commit` and `PreCommit`) ignore the status under the block.

Per RFC decisions `D1`–`D6`, this plan aligns the entire blocking mechanism around one rule: **a block only restricts execution from `⚡ In Development` onward, while the underlying status governs design locks, `freeze`, `join`, and `tdd`**.

---

## 2. Technical Blueprint

### 1. Underlying-Status & "In Flight" Accessors (`lib/AAPP/State.pm` & `lib/AAPP/Plan.pm`)
- **`AAPP::State::effective_status($plan_file)`:** For a `blocked` plan, returns `AAPP::Doc::Plan::blocked_on_parse`'s prior status slug (if present); otherwise returns `AAPP::Config::plan_status_slug($plan_file)`.
- **`AAPP::State::is_in_flight($plan_file)`:** Returns true iff `effective_status($plan_file) eq 'in-development'` (i.e. `⚡ In Development`, or `🟥 BLOCKED` with `(was ⚡ In Development)`).
- Every reader uses these single accessors:
  - `AAPP::Plan::inflight([$except])` (`Plan.pm:1962`) uses `is_in_flight($_)` so `start`, `conflict-free`, and `waves` see halted `⚡` plans without seeing pre-start blocked plans.
  - `AAPP::Issue::check_collisions` (`Issue.pm:2217`) uses `is_in_flight($pf)` and keeps **only** its `plan_blocked_ids` exemption (removing the blanket `blocked` skip so an unrelated issue fix does not silently collide with a halted plan, while the blocker's own fix remains exempt).
  - `AAPP::Runner::Plan::Join` (`Join.pm:56`) refuses `join` / `leave` when `is_in_flight($pf)` (or `effective_status($pf) eq 'frozen'` if applicable; a pre-start `was 🟣`/`was 📝` blocked plan can still join or leave a group).
  - `AAPP::Runner::Plan::ConflictFree` (`ConflictFree.pm:36`) skips `done` and `is_in_flight($p)` plans, keeps pre-start blocked plans (`D6`) as candidates, and marks blocked candidates as blocked in its report so developers can plan ahead while seeing why `start` would refuse them.

### 2. Design Locks Follow the Underlying Status (`Commit.pm` & `PreCommit.pm`)
- **`lib/AAPP/Runner/Plan/Commit.pm:57`:** Check `effective_status($pf)` instead of `plan_status_slug($pf)` so `(was 🔷 Frozen)` and `(was ⚡ In Development)` blocked plans keep §2 and §4 locked.
- **`lib/AAPP/Hooks/PreCommit.pm:743`:** Check `effective_status` of the HEAD plan version so the pre-commit design lock enforces §2/§4 immutability on `(was 🔷 Frozen)` and `(was ⚡ In Development)` blocked plans.

### 3. Hook Enforcement (`lib/AAPP/Hooks/WriteGuard.pm` & `lib/AAPP/Hooks/PreCommit.pm`)
- **Remove the global `blocked` path scans** (`WriteGuard.pm:456-470`, `PreCommit.pm:645-664`). No hook ever refuses a file because of another blocked plan when an active plan (or mini-plan) owns it.
- **Active-plan check (`WriteGuard.pm:531`, `PreCommit.pm:671`):** When the bound plan (or single `in-development` plan adopted implicitly) is `blocked`, all writes/commits in that context are refused with `reason => 'blocked'`.
- **Halted-plan protection in unbound checkouts (`D1`):** When nothing is bound and no other plan is `in-development`, a halted plan (`is_in_flight` + `blocked`, i.e. `was ⚡ In Development`) still protects its Target Files from unbound writes/commits (e.g. after `aapp active clear`), while a pre-start blocked plan restricts nothing. Halted plans do **not** count toward "multiple plans in development".

### 4. Freezing & Freeze-Start (`lib/AAPP/Plan.pm`, `Freeze.pm`, `FreezeStart.pm`)
- `AAPP::Plan::refuse_unless_incubator` (`Plan.pm:754`) checks `effective_status($pf)`, allowing `under-review` and `refining` (including when `blocked` before starting) while continuing to refuse `frozen`, `in-development`, and `was ⚡` / `was 🔷` blocked plans. (`tdd` shares this helper and therefore works on `was 🟣`/`was 📝` blocked plans and refuses `was 🔷`.)
- `Freeze.pm` freezes a pre-start blocked plan by keeping `Status: 🟥 BLOCKED` and updating `Blocked On:` to `(was 🔷 Frozen)` (`start` still refuses any `blocked` plan; `unblock` restores `🔷 Frozen`).
- `FreezeStart.pm:26` (`D5`) refuses a `blocked` plan **before** calling `freeze`, with an explanatory message naming its `Blocked On` blocker (`#<n>`), leaving the plan untouched.

### 🔄 Migration & Compatibility Strategy
- **Compatibility Mode**: `Clean Break` (Default)
- **Fallback Inventory**: `None (Clean Break)`

---

## 🔨 3. Implementation Steps & Execution Checklist

### Phase 1: Accessors, Design Locks & Plan/Issue Readers
- [ ] Task 1.1: Add `AAPP::State::effective_status($pf)` and `AAPP::State::is_in_flight($pf)`, and update `AAPP::Plan::inflight`, `AAPP::Issue::check_collisions`, `AAPP::Runner::Plan::Join`, and `AAPP::Runner::Plan::ConflictFree`.
  - `t/verb/plan/conflict-free.t::test_conflict_free_blocked_plans` -> halted (`was ⚡`) plan blocks overlapping candidates; pre-start blocked (`was 🟣`) plan stays a candidate and is marked as blocked in the report.
  - `t/verb/plan/join.t::test_join_pre_start_blocked_allowed` -> pre-start blocked plan can join/leave; halted (`was ⚡`) plan is refused.
  - `t/verb/issue.t::test_blocked_plan_is_no_collision` -> fix for the blocker issue `#X` is exempt via `plan_blocked_ids`, while an unrelated issue `#Y` collides with a halted (`was ⚡`) plan (and ignores pre-start blocked plans).
- [ ] Task 1.2: Update `AAPP::Runner::Plan::Commit` and `AAPP::Hooks::PreCommit` design locks to read `effective_status`.
  - `t/verb/plan/commit.t::test_commit_refuses_locked_section_edit` -> `(was 🔷 Frozen)` and `(was ⚡ In Development)` blocked plans refuse §2/§4 edits, while pre-start `(was 🟣)` blocked plans allow them.
  - `t/core/pre-commit.t::test_frozen_design_lock` -> pre-commit design lock enforces §2/§4 immutability on `(was 🔷 Frozen)` / `(was ⚡ In Development)` blocked plans.
- [ ] Task 1.3: Update `AAPP::Plan::refuse_unless_incubator`, `Freeze.pm`, and `FreezeStart.pm`.
  - `t/verb/plan/freeze.t::test_freeze_pre_start_blocked_plan` -> pre-start blocked plan freezes with `Status: 🟥 BLOCKED` and `Blocked On: #<n> (was 🔷 Frozen)`; `was ⚡` remains refused.
  - `t/verb/plan/freeze-start.t::test_freeze_start_refuses_blocked_plan` -> `freeze-start` on a blocked plan refuses before freezing, naming the blocker, leaving the plan untouched.

### Phase 2: Hook Enforcement Scope
- [ ] Task 2.1: Remove the global `blocked` scans in `lib/AAPP/Hooks/WriteGuard.pm` and `lib/AAPP/Hooks/PreCommit.pm`; enforce `blocked` on the active/bound plan and on unbound work targeting a halted (`is_in_flight` + `blocked`) plan.
  - `t/core/write-guard.t::test_blocked_plan_grants_nothing` & `t/core/pre-commit.t::test_blocked_plan_refused` -> work bound to a blocked plan (and unbound work targeting a halted `was ⚡` plan) is denied/refused with `reason => 'blocked'`.
  - `t/core/write-guard.t::test_blocked_plan_does_not_block_active_plan` & `t/core/pre-commit.t::test_blocked_plan_does_not_block_active_plan` -> an active `⚡` plan sharing a target with a `🟥 BLOCKED` plan (pre-start or halted) writes and commits freely.
  - `t/core/write-guard.t::test_pre_start_blocked_restricts_nothing` & `t/core/pre-commit.t::test_pre_start_blocked_restricts_nothing` -> unbound work on a pre-start blocked plan's targets is not refused as `blocked`.

### Phase 3: Contracts & Verification
- [ ] Task 3.1: Update `lib/docs/core/pre-commit.md`, `lib/docs/core/write-guard.md`, `lib/docs/verbs/plan.md`, and `lib/docs/verbs/issue.md`.
- [ ] Task 3.2: Run `aapp test core pre-commit`, `aapp test core write-guard`, `aapp test core verb_contracts`, `aapp test verb plan`, and `aapp test verb issue`.
- [ ] Task 3.3: Log every finding outside the Target Files as an issue (`aapp issue log`); none stays in chat only.

---

## 💥 4. Blast Radius & System Boundaries

### 📂 Target Files (Modifications & Additions)
- [ ] `lib/AAPP/State.pm` -> Add `effective_status($pf)` and `is_in_flight($pf)` accessors.
- [ ] `lib/AAPP/Plan.pm` -> Update `inflight` and `refuse_unless_incubator`.
- [ ] `lib/AAPP/Runner/Plan/Freeze.pm` -> Freeze pre-start blocked plans to `🟥 BLOCKED` with `(was 🔷 Frozen)`.
- [ ] `lib/AAPP/Runner/Plan/FreezeStart.pm` -> Refuse `blocked` plans before freezing, naming the blocker.
- [ ] `lib/AAPP/Runner/Plan/Commit.pm` -> Enforce design lock using `effective_status`.
- [ ] `lib/AAPP/Runner/Plan/Join.pm` -> Use `is_in_flight` instead of blanket `blocked`.
- [ ] `lib/AAPP/Runner/Plan/ConflictFree.pm` -> Use `is_in_flight`; keep pre-start blocked plans as candidates marked as blocked.
- [ ] `lib/AAPP/Issue.pm` -> Update `check_collisions` to use `is_in_flight` and keep only `plan_blocked_ids` exemption.
- [ ] `lib/AAPP/Hooks/PreCommit.pm` -> Remove global blocked scan; enforce own-plan, unbound halted-plan, and `effective_status` design-lock rules.
- [ ] `lib/AAPP/Hooks/WriteGuard.pm` -> Remove global blocked scan; enforce own-plan and unbound halted-plan rules.
- [ ] `lib/docs/core/pre-commit.md` -> Clarify blocked-plan contract and register new tests.
- [ ] `lib/docs/core/write-guard.md` -> Clarify blocked-plan contract and register new tests.
- [ ] `lib/docs/verbs/plan.md` -> Document `freeze`, `freeze-start`, `commit`, `join`, and `conflict-free` blocked-plan rules and tests.
- [ ] `lib/docs/verbs/issue.md` -> Update `check_collisions` blocked-plan contract if needed.
- [ ] `t/core/pre-commit.t` -> Update `test_blocked_plan_refused` / `test_frozen_design_lock` and add active/pre-start tests.
- [ ] `t/core/write-guard.t` -> Update `test_blocked_plan_grants_nothing` and add active/pre-start tests.
- [ ] `t/verb/plan/freeze.t` -> Add `test_freeze_pre_start_blocked_plan`.
- [ ] `t/verb/plan/freeze-start.t` -> Add `test_freeze_start_refuses_blocked_plan`.
- [ ] `t/verb/plan/commit.t` -> Verify design lock on `(was 🔷)` / `(was ⚡)` blocked plans.
- [ ] `t/verb/plan/join.t` -> Add `test_join_pre_start_blocked_allowed`.
- [ ] `t/verb/plan/conflict-free.t` -> Add `test_conflict_free_blocked_plans`.
- [ ] `t/verb/issue.t` -> Update `test_blocked_plan_is_no_collision`.

### 🛑 Out of Bounds (Do Not Touch)
- [ ] `.githooks/*` -> Self-protected; refreshed via `aapp init` after landing.

### Amendments
- **R1** 2026-11-24 · P-216 · `t/actions/E1.pm` · add freeze and conflict-free blocked-plan snapshot checks — approved (Lorand Veres)
- **R2** 2026-11-24 · P-216 · `t/actions/E2.pm` · add freeze-start blocked-plan snapshot check — approved (Lorand Veres)

---

## ❓ 5. Open Questions (Optional / Gate)
*(None — design is fully specified by RFC `p216-blocked-plan-guard-scope-rfc.md` decisions D1–D6)*

---

## 📦 6. Change Log & Refinement History
* **2026-11-24:** Plan activated into ⚡ In Development via start.
* **2026-11-24:** Plan locked and frozen into 🔷 Frozen via freeze.
* **2026-11-23:** Plan scaffolded from `#288` and initial blueprint authored.
* **2026-11-24:** Carried RFC decisions `D1`–`D3` into §1–§4 (`is_in_flight` accessor, hooks, `inflight`, `check_collisions`, `freeze`, `join`, `conflict-free`, contracts, and tests).
* **2026-11-24:** Carried RFC decisions `D4`–`D6` into §1–§4 (`effective_status` design locks in `Plan::Commit` & `PreCommit`, `freeze-start` refusal before freeze, and `conflict-free` blocked candidate marking).
