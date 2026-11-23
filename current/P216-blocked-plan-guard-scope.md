# 🗺️ Plan P-216: Blocked Plan Guard Scope
* **Created:** 2026-11-23 | **Last Refined:** 2026-11-23
* **Target Issue / Milestone:** #288
* **Plan ID:** P-216
* **Changelog:** Fixed: Scope `BLOCKED` plan checks in `WriteGuard` and `PreCommit` so a blocked plan never blocks another active plan
* **Commit Mode:** microcommits
* **Changelog Mode:** plan
* **Status:** 🟣 Under Review
* **Base:** none
* **Commits:** none
<!-- AAPP-PROTOCOL:START v0.9.0 -->
<!-- AAPP-PROTOCOL:END -->

---

## 1. Context & Architectural Goal
Both `WriteGuard.pm` (Layer 1) and `PreCommit.pm` (Layer 2) currently scan every `🟥 BLOCKED` plan in `.plans/current/` and reject any write or commit touching its Target Files. This blocks unrelated `⚡ In Development` plans (or `🟣 Under Review` plans that were never started) based on file paths, and can deadlock fixes when a blocked plan lists a hook or shared file.

A `🟥 BLOCKED` plan must only block work bound to **that blocked plan itself** (or unbound writes/commits to its targets when no other active plan is bound), never a different active `⚡ In Development` plan or issue mini-plan. Both core contracts (`pre-commit.md` and `write-guard.md`) must also be clarified so the wording is unambiguous.

---

## 2. Technical Blueprint

### 1. Scope Blocked-Plan Checks to Unbound / Own-Plan Contexts
- **`lib/AAPP/Hooks/PreCommit.pm`:**
  - Resolve the active/bound plan (`$active_plan_path`, `$mini_id`) *before* scanning `current/` for `🟥 BLOCKED` plans, or skip the global `@all_pfs` `blocked` scan when `$active_plan_path ne ''` (a different active plan is bound — if the bound plan itself is `blocked`, the active-plan check at lines 669–676 already refuses the commit with `reason => 'blocked'`) or when `$mini_id ne ''` and `@mini_targets` covers the file.
- **`lib/AAPP/Hooks/WriteGuard.pm`:**
  - Resolve the active/bound plan (`$active_plan_path`, `$mini_id`) *before* scanning `current/*.md` for `🟥 BLOCKED` plans, or skip the global `blocked` scan when `$active_plan_path ne ''` (if the bound plan itself is `blocked`, the active-plan check at line 531 already denies the write with `reason => 'blocked'`).

### 2. Clarify Core Contracts & Add Regression Tests
- **`lib/docs/core/pre-commit.md` & `lib/docs/core/write-guard.md`:**
  - Clarify `test_blocked_plan_refused` / `test_blocked_plan_grants_nothing` wording (work bound to a blocked plan, or unbound work targeting it when no active plan is bound, is refused/denied).
  - Add `test_blocked_plan_does_not_block_active_plan` to both contracts and suites.

### 🔄 Migration & Compatibility Strategy
- **Compatibility Mode**: `Clean Break` (Default)
- **Fallback Inventory**: `None (Clean Break)`

---

## 🔨 3. Implementation Steps & Execution Checklist

### Phase 1: Hook Enforcement Scope
- [ ] Task 1.1: Update `lib/AAPP/Hooks/PreCommit.pm` so a `🟥 BLOCKED` plan does not block commits bound to a different `⚡ In Development` plan.
  - `t/core/pre-commit.t::test_blocked_plan_refused` -> unbound commit to a blocked plan's target (and commit bound to the blocked plan itself) is refused with `reason => 'blocked'`.
  - `t/core/pre-commit.t::test_blocked_plan_does_not_block_active_plan` -> when `P-A` is `🟥 BLOCKED` (e.g. `was 🟣 Under Review`) and `P-B` is `⚡ In Development` sharing a target file, committing that file under `P-B` passes.
- [ ] Task 1.2: Update `lib/AAPP/Hooks/WriteGuard.pm` so a `🟥 BLOCKED` plan does not deny writes bound to a different `⚡ In Development` plan.
  - `t/core/write-guard.t::test_blocked_plan_grants_nothing` -> unbound write to a blocked plan's target (and write bound to the blocked plan itself) is denied with `reason => 'blocked'`.
  - `t/core/write-guard.t::test_blocked_plan_does_not_block_active_plan` -> when `P-A` is `🟥 BLOCKED` and `P-B` is `⚡ In Development` sharing a target file, writing that file under `P-B` is allowed.

### Phase 2: Contracts & Verification
- [ ] Task 2.1: Update `lib/docs/core/pre-commit.md`, `lib/docs/core/write-guard.md`, `t/core/pre-commit.t`, and `t/core/write-guard.t`.
- [ ] Task 2.2: Run `aapp test core pre-commit` and `aapp test core write-guard` (and `aapp test core verb_contracts`).
- [ ] Task 2.3: Log every finding outside the Target Files as an issue (`aapp issue log`); none stays in chat only.

---

## 💥 4. Blast Radius & System Boundaries

### 📂 Target Files (Modifications & Additions)
- [ ] `lib/AAPP/Hooks/PreCommit.pm` -> Skip global blocked-plan path scan when a different active plan is bound.
- [ ] `lib/AAPP/Hooks/WriteGuard.pm` -> Skip global blocked-plan path scan when a different active plan is bound.
- [ ] `lib/docs/core/pre-commit.md` -> Clarify blocked-plan contract and add `test_blocked_plan_does_not_block_active_plan`.
- [ ] `lib/docs/core/write-guard.md` -> Clarify blocked-plan contract and add `test_blocked_plan_does_not_block_active_plan`.
- [ ] `t/core/pre-commit.t` -> Add `test_blocked_plan_does_not_block_active_plan`.
- [ ] `t/core/write-guard.t` -> Add `test_blocked_plan_does_not_block_active_plan`.

### 🛑 Out of Bounds (Do Not Touch)
- [ ] `.githooks/*` -> Self-protected; refreshed via `aapp init` after landing.

---

## ❓ 5. Open Questions (Optional / Gate)
*(None — design is fully specified)*

---

## 📦 6. Change Log & Refinement History
* **2026-11-23:** Plan scaffolded from `#288` and initial blueprint authored.
