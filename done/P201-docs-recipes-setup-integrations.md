# 🗺️ Plan P-201: Docs Recipes Setup Integrations
* **Created:** 2026-11-22 | **Last Refined:** 2026-11-22
* **Target Issue / Milestone:** none
* **Plan ID:** P-201
* **Changelog:** Changed: verify and update getting-started and integrations recipes against Perl install, init, and hook setup
* **Commit Mode:** microcommits
* **Changelog Mode:** plan
* **Status:** ✅ Done
* **Base:** `576528d8` (feature/post-port-docs-overhaul)
* **Worktree:** .workspace/P201 (plan/P201-docs-recipes-setup-integrations)
* **Group:** P-187
* **Commits:** `111bfb5a`
<!-- AAPP-PROTOCOL:START v0.9.0 -->
<!-- AAPP-PROTOCOL:END -->

---

## 1. Context & Architectural Goal
Wave 3 member of `P-187`. Verifies and updates the getting-started and CI/hook-integration recipes (`docs/recipes/getting-started/*.md`, `docs/recipes/integrations/*.md`) against the Perl `init`, `install`, `hooks`, and `test` runners.

---

## 2. Technical Blueprint
- **Sources of truth to inspect:**
  - Verified `docs/reference/` specs (Wave 1–2)
  - `lib/docs/core/{install,adoption,pre-commit}.md`, `lib/docs/verbs/{test,plan,issue}.md`
  - `lib/AAPP/Runner/{Init,Install,Hooks,Test}.pm`, `lib/AAPP/Adoption.pm`
- **Verification rules (per `P-187 §2`):**
  - Replace all bash prerequisites, `.sh` hook invocations, and `aapp refine` examples with Perl 5.26+, `aapp hook-run`, and noun-first CLI commands.

### 🔄 Migration & Compatibility Strategy
- **Compatibility Mode**: `Clean Break` (Default)
- **Fallback Inventory**: `None (Clean Break)`

---

## 🔨 3. Implementation Steps & Execution Checklist

### Phase 1: Check Against Code & Reference Docs
- [x] Task 1.1: Audit `docs/recipes/getting-started/adopt-existing-repo.md` and `solo-developer-workflow.md` against `AAPP::Runner::{Init,Install}`, `AAPP::Adoption`, and `docs/reference/`.
- [x] Task 1.2: Audit `docs/recipes/integrations/{github-actions-ci,husky-git-hooks,lefthook-git-hooks}.md` against `AAPP::Runner::{Hooks,HookRun,Test}` and Perl 5.26+ prerequisites.

### Phase 2: Update Documentation
- [x] Task 2.1: Update `docs/recipes/getting-started/adopt-existing-repo.md` and `solo-developer-workflow.md`.
- [x] Task 2.2: Update `docs/recipes/integrations/{github-actions-ci,husky-git-hooks,lefthook-git-hooks}.md`.

### Phase 3: Verification
- [x] Task 3.1: Verify zero broken relative links, zero machine paths, and zero stale `.sh`/`aapp refine` references.
- [x] Task 3.2: Log any out-of-bounds code or `lib/docs/` discrepancies via `aapp issue log`.

---

## 💥 4. Blast Radius & System Boundaries

### 📂 Target Files (Modifications & Additions)
- [ ] `docs/recipes/getting-started/adopt-existing-repo.md` -> Verify and update existing-repo adoption recipe.
- [ ] `docs/recipes/getting-started/solo-developer-workflow.md` -> Verify and update solo developer workflow recipe.
- [ ] `docs/recipes/integrations/github-actions-ci.md` -> Verify and update GitHub Actions CI recipe.
- [ ] `docs/recipes/integrations/husky-git-hooks.md` -> Verify and update Husky hooks integration recipe.
- [ ] `docs/recipes/integrations/lefthook-git-hooks.md` -> Verify and update Lefthook hooks integration recipe.

### 🛑 Out of Bounds (Do Not Touch)
- [ ] `lib/AAPP/` -> Read-only reference; log bugs via `aapp issue log`.
- [ ] `lib/docs/` -> Read-only reference; do not edit contracts.

---

## ❓ 5. Open Questions (Optional / Gate)
*(None — design is fully specified)*

---

## 📦 6. Change Log & Refinement History
* **2026-11-23:** Plan implementation completed and archived to done/.
* **2026-11-23:** Updated `solo-developer-workflow.md`, `adopt-existing-repo.md`, and `github-actions-ci.md`; `core/doc_links` passed (`4/4`).
* **2026-11-23:** Plan activated into ⚡ In Development via start.
* **2026-11-23:** Plan locked and frozen into 🔷 Frozen via freeze.
* **2026-11-22:** Plan drafted as Wave 3 member of `P-187`.
