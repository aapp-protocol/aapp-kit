# 🗺️ Plan P-216: Blocked Plan Guard Scope
* **Created:** 2026-11-23 | **Last Refined:** 2026-11-24
* **Target Issue / Milestone:** #288
* **Plan ID:** P-216
* **Changelog:** Changed: Align `BLOCKED` plan semantics across hooks, `inflight`, `check_collisions`, `freeze`, `join`, and `conflict-free`
* **Commit Mode:** microcommits
* **Changelog Mode:** plan
* **Status:** 🟣 Under Review
* **Base:** none
* **Commits:** none
<!-- AAPP-PROTOCOL:START v0.9.0 -->
<!-- AAPP-PROTOCOL:END -->

---

## 1. Context & Architectural Goal
`🟥 BLOCKED` currently has two conflicting meanings: both `WriteGuard.pm` and `PreCommit.pm` scan every `🟥 BLOCKED` plan in `.plans/current/` and refuse any write or commit touching its Target Files (blocking unrelated `⚡ In Development` plans and pre-start `🟣 Under Review` plans, and risking deadlocks), while `Plan.pm::inflight` drops halted `⚡` plans from collision checks, `Join.pm` and `ConflictFree.pm` treat every blocked plan as already started, and `refuse_unless_incubator` refuses to freeze a plan blocked before it started.

Per RFC decisions `D1`–`D3`, this plan aligns the entire blocking mechanism around one rule: **a block only restricts work from `⚡ In Development` onward; a plan blocked before starting restricts nothing outside its own `start`**.

---

## 2. Technical Blueprint

### 1. Single "In Flight" Accessor (`lib/AAPP/State.pm` / `lib/AAPP/Plan.pm`)
- Add a single canonical helper (e.g. `AAPP::State::is_in_flight($plan_file)`): returns true iff the plan's status is `in-development`, OR its status is `blocked` **and** `AAPP::Doc::Plan::blocked_on_parse` reports a prior status of `in-development` (`(was ⚡ In Development)`).
- Every reader of in-flight / halted plans uses this single accessor:
  - `AAPP::Plan::inflight([$except])` (`Plan.pm:1962`) uses `is_in_flight($_)` so `start`, `conflict-free`, and `waves` see halted `⚡` plans without seeing pre-start blocked plans.
  - `AAPP::Issue::check_collisions` (`Issue.pm:2217`) uses `is_in_flight($pf)` and keeps **only** its `plan_blocked_ids` exemption (removing the blanket `blocked` skip so an unrelated issue fix does not silently collide with a halted plan, while the blocker's own fix remains exempt).
  - `AAPP::Runner::Plan::Join` (`Join.pm:56`) refuses `join` / `leave` only when `is_in_flight($pf)` (a pre-start blocked plan can still join or leave a group).
  - `AAPP::Runner::Plan::ConflictFree` (`ConflictFree.pm:36`) skips `done` and `is_in_flight($p)` plans, while still checking pre-start blocked plans as candidates.

### 2. Hook Enforcement (`lib/AAPP/Hooks/WriteGuard.pm` & `lib/AAPP/Hooks/PreCommit.pm`)
- **Remove the global `blocked` path scans** (`WriteGuard.pm:456-470`, `PreCommit.pm:645-664`). No hook ever refuses a file because of another blocked plan when an active plan (or mini-plan) owns it.
- **Active-plan check (`WriteGuard.pm:531`, `PreCommit.pm:671`):** When the bound plan (or single `in-development` plan adopted implicitly) is `blocked`, all writes/commits in that context are refused with `reason => 'blocked'`.
- **Halted-plan protection in unbound checkouts (`D1`):** When nothing is bound and no other plan is `in-development`, a halted plan (`is_in_flight` + `blocked`, i.e. `was ⚡ In Development`) still protects its Target Files from unbound writes/commits (e.g. after `aapp active clear`), while a pre-start blocked plan restricts nothing. Halted plans do **not** count toward "multiple plans in development".

### 3. Freezing a Pre-Start Blocked Plan (`lib/AAPP/Plan.pm` & `lib/AAPP/Runner/Plan/Freeze.pm`)
- `AAPP::Plan::refuse_unless_incubator` (`Plan.pm:754`) allows a `blocked` plan whose `blocked_on_parse` prior status is `under-review` or `refining`, while continuing to refuse a plan blocked in development (`was ⚡ In Development`) or already `(was 🔷 Frozen)`.
- `Freeze.pm` freezes a pre-start blocked plan by keeping `Status: 🟥 BLOCKED` and updating `Blocked On:` to `(was 🔷 Frozen)` (locking §2/§4 while waiting on its blocker; `start` still refuses any `blocked` plan, and `unblock` restores `🔷 Frozen`).

### 4. Contracts & Tests
- Update `lib/docs/core/pre-commit.md` and `lib/docs/core/write-guard.md` to state the exact rules unambiguously and rename `test_blocked_plan_grants_nothing` (if appropriate) / update `test_blocked_plan_refused` so bound blocked-plan tests bind `aapp_active_plan`.
- Update `lib/docs/verbs/plan.md`, `lib/docs/verbs/issue.md`, `t/core/pre-commit.t`, `t/core/write-guard.t`, `t/verb/plan/freeze.t`, `t/verb/plan/join.t`, `t/verb/plan/conflict-free.t`, and `t/verb/issue.t`.

### 🔄 Migration & Compatibility Strategy
- **Compatibility Mode**: `Clean Break` (Default)
- **Fallback Inventory**: `None (Clean Break)`

---

## 🔨 3. Implementation Steps & Execution Checklist

### Phase 1: Single "In Flight" Accessor & Plan/Issue Readers
- [ ] Task 1.1: Add `AAPP::State::is_in_flight($pf)` and update `AAPP::Plan::inflight`, `AAPP::Issue::check_collisions`, `AAPP::Runner::Plan::Join`, and `AAPP::Runner::Plan::ConflictFree` to use it.
  - `t/verb/plan/conflict-free.t::test_conflict_free_blocked_plans` -> halted (`was ⚡`) plan blocks overlapping candidates; pre-start blocked (`was 🟣`) plan is still checked as a candidate.
  - `t/verb/plan/join.t::test_join_pre_start_blocked_allowed` -> pre-start blocked plan can join/leave; halted (`was ⚡`) plan is refused.
  - `t/verb/issue.t::test_blocked_plan_is_no_collision` -> fix for the blocker issue `#X` is exempt via `plan_blocked_ids`, while an unrelated issue `#Y` collides with a halted (`was ⚡`) plan (and ignores pre-start blocked plans).
- [ ] Task 1.2: Update `AAPP::Plan::refuse_unless_incubator` and `AAPP::Runner::Plan::Freeze` so pre-start blocked plans can freeze to `(was 🔷 Frozen)` while staying `🟥 BLOCKED`.
  - `t/verb/plan/freeze.t::test_freeze_pre_start_blocked_plan` -> pre-start blocked plan freezes with `Status: 🟥 BLOCKED` and `Blocked On: #<n> (was 🔷 Frozen)`; `was ⚡` remains refused.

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
- [ ] `lib/AAPP/State.pm` -> Add `is_in_flight($pf)` accessor.
- [ ] `lib/AAPP/Plan.pm` -> Update `inflight` and `refuse_unless_incubator`.
- [ ] `lib/AAPP/Runner/Plan/Freeze.pm` -> Freeze pre-start blocked plans to `🟥 BLOCKED` with `(was 🔷 Frozen)`.
- [ ] `lib/AAPP/Runner/Plan/Join.pm` -> Use `is_in_flight` instead of blanket `blocked`.
- [ ] `lib/AAPP/Runner/Plan/ConflictFree.pm` -> Use `is_in_flight` instead of blanket `blocked`.
- [ ] `lib/AAPP/Issue.pm` -> Update `check_collisions` to use `is_in_flight` and keep only `plan_blocked_ids` exemption.
- [ ] `lib/AAPP/Hooks/PreCommit.pm` -> Remove global blocked scan; enforce own-plan and unbound halted-plan rules.
- [ ] `lib/AAPP/Hooks/WriteGuard.pm` -> Remove global blocked scan; enforce own-plan and unbound halted-plan rules.
- [ ] `lib/docs/core/pre-commit.md` -> Clarify blocked-plan contract and register new tests.
- [ ] `lib/docs/core/write-guard.md` -> Clarify blocked-plan contract and register new tests.
- [ ] `lib/docs/verbs/plan.md` -> Document `freeze`/`join`/`conflict-free` blocked-plan rules and tests.
- [ ] `lib/docs/verbs/issue.md` -> Update `check_collisions` blocked-plan contract if needed.
- [ ] `t/core/pre-commit.t` -> Update `test_blocked_plan_refused` and add active/pre-start tests.
- [ ] `t/core/write-guard.t` -> Update `test_blocked_plan_grants_nothing` and add active/pre-start tests.
- [ ] `t/verb/plan/freeze.t` -> Add `test_freeze_pre_start_blocked_plan`.
- [ ] `t/verb/plan/join.t` -> Add `test_join_pre_start_blocked_allowed`.
- [ ] `t/verb/plan/conflict-free.t` -> Add `test_conflict_free_blocked_plans`.
- [ ] `t/verb/issue.t` -> Update `test_blocked_plan_is_no_collision`.

### 🛑 Out of Bounds (Do Not Touch)
- [ ] `.githooks/*` -> Self-protected; refreshed via `aapp init` after landing.

---

## ❓ 5. Open Questions (Optional / Gate)
*(None — design is fully specified by RFC `p216-blocked-plan-guard-scope-rfc.md` decisions D1–D3)*

---

## 📦 6. Change Log & Refinement History
* **2026-11-23:** Plan scaffolded from `#288` and initial blueprint authored.
* **2026-11-24:** Carried RFC decisions `D1`–`D3` into §1–§4 (`is_in_flight` accessor, hooks, `inflight`, `check_collisions`, `freeze`, `join`, `conflict-free`, contracts, and tests).
