# 🗺️ Plan P-198: Docs Ref Group Amendments
* **Created:** 2026-11-22 | **Last Refined:** 2026-11-22
* **Target Issue / Milestone:** none
* **Plan ID:** P-198
* **Changelog:** Changed: verify and update docs/reference/16-group-amendments.md against aapp plan amend and AAPP::GroupDocs (including F34)
* **Commit Mode:** microcommits
* **Changelog Mode:** plan
* **Status:** 🔷 Frozen
* **Base:** none
* **Group:** P-187
* **Commits:** none
<!-- AAPP-PROTOCOL:START v0.9.0 -->
<!-- AAPP-PROTOCOL:END -->

---

## 1. Context & Architectural Goal
Wave 2 standalone member of `P-187`. Deep-verifies and rewrites `docs/reference/16-group-amendments.md` to match the ported `aapp plan amend` flow and resolve port finding **F34**.

---

## 2. Technical Blueprint
- **Sources of truth to inspect:**
  - `lib/docs/verbs/plan.md`, `lib/docs/core/group_docs.md`, `lib/docs/core/pre-commit.md`
  - `lib/AAPP/Plan.pm`, `lib/AAPP/GroupDocs.pm`, `lib/AAPP/Hooks/PreCommit.pm`, `lib/AAPP/Runner/Plan.pm`
  - `.plans/pickup/perl-port-findings.md` row **F34**.
- **Verification rules (per `P-187 §2`):**
  - Replace the retired `aapp refine <amend-id>` / separate amendments member model with `aapp plan amend group <id>` and the ledger inside the group plan (`## 📋 Amendments Ledger`).
  - Fix the `for <owner>` and `land now` semantics (`committed` until requester's `done` vs immediate landing on `land now`), and member archival order (`F34`).
  - Note coordination with `P-175` (group docs removals & overlap) and group `P-204` (`P-205` `aapp amend` & `return_requests`, `P-208` `amend archived`, `P-153` `aapp group` & spec delimiter, `P-206` `group landing`).

### 🔄 Migration & Compatibility Strategy
- **Compatibility Mode**: `Clean Break` (Default)
- **Fallback Inventory**: `None (Clean Break)`

---

## 🔨 3. Implementation Steps & Execution Checklist

### Phase 1: Check Against Code & Contracts
- [ ] Task 1.1: Audit `docs/reference/16-group-amendments.md` against `lib/docs/verbs/plan.md`, `AAPP::Plan`, `AAPP::GroupDocs`, `AAPP::Hooks::PreCommit`, and F34.

### Phase 2: Update Documentation
- [ ] Task 2.1: Rewrite `docs/reference/16-group-amendments.md` to reflect `aapp plan amend` and resolve F34.

### Phase 3: Verification
- [ ] Task 3.1: Verify zero broken relative links, zero machine paths, and zero stale `aapp refine` references.
- [ ] Task 3.2: Log any out-of-bounds code or `lib/docs/` discrepancies via `aapp issue log`.

---

## 💥 4. Blast Radius & System Boundaries

### 📂 Target Files (Modifications & Additions)
- [ ] `docs/reference/16-group-amendments.md` -> Verify and update group amendments flow (resolving F34).

### 🛑 Out of Bounds (Do Not Touch)
- [ ] `lib/AAPP/` -> Read-only reference; log bugs via `aapp issue log`.
- [ ] `lib/docs/` -> Read-only reference; do not edit contracts.

---

## ❓ 5. Open Questions (Optional / Gate)
*(None — design is fully specified)*

---

## 📦 6. Change Log & Refinement History
* **2026-11-23:** Plan locked and frozen into 🔷 Frozen via freeze.
* **2026-11-23:** Added coordination reference to group `P-204` (`P-205`, `P-208`, `P-153`, `P-206`).
* **2026-11-22:** Plan drafted as Wave 2 member of `P-187`.
