# 🗺️ Plan P-203: Docs Recipes Workflows Troubleshooting
* **Created:** 2026-11-22 | **Last Refined:** 2026-11-22
* **Target Issue / Milestone:** none
* **Plan ID:** P-203
* **Changelog:** Changed: verify and update workflow and troubleshooting recipes against noun-first Perl CLI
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
Wave 3 member of `P-187`. Verifies and updates the 5 workflow recipes (`docs/recipes/workflows/*.md`) and 2 troubleshooting recipes (`docs/recipes/troubleshooting/*.md`, 34 legacy hits combined) against Wave 1–2 verified `docs/reference/` specs and `lib/docs/verbs/*.md`.

---

## 2. Technical Blueprint
- **Sources of truth to inspect:**
  - Verified `docs/reference/01`, `02`, `07`, `10`, `16`
  - `lib/docs/verbs/{plan,issue,review,commit,test}.md`
  - `lib/AAPP/Plan.pm`, `lib/AAPP/Issue.pm`, `lib/AAPP/Rebase.pm`, `lib/AAPP/Runner/{Plan,Issue}.pm`
- **Verification rules (per `P-187 §2`):**
  - Replace all `aapp refine`, `state_matrix`, and bash `.sh` commands with `aapp plan <word>`, `aapp issue <word>`, `aapp status plans`, and `aapp test`.
  - Ensure `planning-a-plan-group.md` matches `aapp plan amend group <id>` and `P-198` (`16-group-amendments.md`).

### 🔄 Migration & Compatibility Strategy
- **Compatibility Mode**: `Clean Break` (Default)
- **Fallback Inventory**: `None (Clean Break)`

---

## 🔨 3. Implementation Steps & Execution Checklist

### Phase 1: Check Against Reference Docs & Contracts
- [ ] Task 1.1: Audit `docs/recipes/workflows/{emergency-hotfixes,multi-agent-worktrees,planning-a-plan-group,refining-a-plan-to-freeze,tdd-failure-assertions}.md` against `lib/docs/verbs/` and `docs/reference/`.
- [ ] Task 1.2: Audit `docs/recipes/troubleshooting/{blast-radius-recovery,worktree-collision-recovery}.md` against `AAPP::Hooks::{PreCommit,WriteGuard}`, `AAPP::Plan`, and `docs/reference/`.

### Phase 2: Update Documentation
- [ ] Task 2.1: Update all 5 files in `docs/recipes/workflows/`.
- [ ] Task 2.2: Update both files in `docs/recipes/troubleshooting/`.

### Phase 3: Verification
- [ ] Task 3.1: Verify zero broken relative links, zero machine paths, and zero stale `.sh`/`aapp refine`/`state_matrix` references.
- [ ] Task 3.2: Log any out-of-bounds code or `lib/docs/` discrepancies via `aapp issue log`.

---

## 💥 4. Blast Radius & System Boundaries

### 📂 Target Files (Modifications & Additions)
- [ ] `docs/recipes/workflows/emergency-hotfixes.md` -> Verify and update emergency hotfixes recipe.
- [ ] `docs/recipes/workflows/multi-agent-worktrees.md` -> Verify and update multi-agent worktrees recipe.
- [ ] `docs/recipes/workflows/planning-a-plan-group.md` -> Verify and update plan group workflow recipe.
- [ ] `docs/recipes/workflows/refining-a-plan-to-freeze.md` -> Verify and update plan refinement recipe.
- [ ] `docs/recipes/workflows/tdd-failure-assertions.md` -> Verify and update TDD assertions recipe.
- [ ] `docs/recipes/troubleshooting/blast-radius-recovery.md` -> Verify and update blast-radius recovery recipe.
- [ ] `docs/recipes/troubleshooting/worktree-collision-recovery.md` -> Verify and update worktree collision recovery recipe.

### 🛑 Out of Bounds (Do Not Touch)
- [ ] `lib/AAPP/` -> Read-only reference; log bugs via `aapp issue log`.
- [ ] `lib/docs/` -> Read-only reference; do not edit contracts.

---

## ❓ 5. Open Questions (Optional / Gate)
*(None — design is fully specified)*

---

## 📦 6. Change Log & Refinement History
* **2026-11-23:** Plan locked and frozen into 🔷 Frozen via freeze.
* **2026-11-22:** Plan drafted as Wave 3 member of `P-187`.
