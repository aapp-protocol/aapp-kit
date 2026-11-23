# 🗺️ Plan P-202: Docs Recipes Plugins And Hooks
* **Created:** 2026-11-22 | **Last Refined:** 2026-11-22
* **Target Issue / Milestone:** none
* **Plan ID:** P-202
* **Changelog:** Changed: verify and update docs/recipes/plugins-and-hooks/*.md against Perl HookDispatcher and plugin protocol
* **Commit Mode:** microcommits
* **Changelog Mode:** plan
* **Status:** ✅ Done
* **Base:** `111bfb5a` (feature/post-port-docs-overhaul)
* **Worktree:** .workspace/P202 (plan/P202-docs-recipes-plugins-and-hooks)
* **Group:** P-187
* **Commits:** `c91793e0`
<!-- AAPP-PROTOCOL:START v0.9.0 -->
<!-- AAPP-PROTOCOL:END -->

---

## 1. Context & Architectural Goal
Wave 3 member of `P-187`. Deep-verifies and updates all 4 recipes under `docs/recipes/plugins-and-hooks/` (32 legacy hits) against `P-197`'s verified hook/plugin specs, `AAPP::HookDispatcher`, and `lib/docs/core/plugin_protocol.md`.

---

## 2. Technical Blueprint
- **Sources of truth to inspect:**
  - Verified `docs/reference/04-plugin-and-hook-engine.md` and `06-plugin-protocol.md` (`P-197`)
  - `lib/docs/core/{hooks,plugin_protocol}.md`
  - `lib/AAPP/HookDispatcher.pm`, `lib/AAPP/Hook.pm`, `lib/AAPP/Runner/{Hooks,Plugins,HookTest,PluginStatus}.pm`
- **Verification rules (per `P-187 §2`):**
  - Verify every JSON stdin payload field, POSIX env var, exit code, and `do`-list behavior against `AAPP::HookDispatcher`.
  - Replace all stale kit `.sh` / `aapp refine` references with current Perl CLI commands (`aapp hook-test`, `aapp plugins`, etc.).

### 🔄 Migration & Compatibility Strategy
- **Compatibility Mode**: `Clean Break` (Default)
- **Fallback Inventory**: `None (Clean Break)`

---

## 🔨 3. Implementation Steps & Execution Checklist

### Phase 1: Check Against Code & Reference Docs
- [x] Task 1.1: Audit `docs/recipes/plugins-and-hooks/01-deploy-on-done-hook.md` and `02-custom-pre-gate-hooks.md` against `AAPP::HookDispatcher` and `docs/reference/04` + `06`.
- [x] Task 1.2: Audit `docs/recipes/plugins-and-hooks/03-github-issues-tracker-plugin.md` and `04-authoring-custom-action-plugins.md` against `AAPP::HookDispatcher` and `lib/docs/core/plugin_protocol.md`.

### Phase 2: Update Documentation
- [x] Task 2.1: Update `01-deploy-on-done-hook.md` and `02-custom-pre-gate-hooks.md`.
- [x] Task 2.2: Update `03-github-issues-tracker-plugin.md` and `04-authoring-custom-action-plugins.md`.

### Phase 3: Verification
- [x] Task 3.1: Verify zero broken relative links, zero machine paths, and zero stale `.sh`/`aapp refine` references.
- [x] Task 3.2: Log any out-of-bounds code or `lib/docs/` discrepancies via `aapp issue log`.

---

## 💥 4. Blast Radius & System Boundaries

### 📂 Target Files (Modifications & Additions)
- [ ] `docs/recipes/plugins-and-hooks/01-deploy-on-done-hook.md` -> Verify and update deploy-on-done hook recipe.
- [ ] `docs/recipes/plugins-and-hooks/02-custom-pre-gate-hooks.md` -> Verify and update custom pre-gate hook recipe.
- [ ] `docs/recipes/plugins-and-hooks/03-github-issues-tracker-plugin.md` -> Verify and update tracker plugin recipe.
- [ ] `docs/recipes/plugins-and-hooks/04-authoring-custom-action-plugins.md` -> Verify and update custom action plugin recipe.

### 🛑 Out of Bounds (Do Not Touch)
- [ ] `lib/AAPP/` -> Read-only reference; log bugs via `aapp issue log`.
- [ ] `lib/docs/` -> Read-only reference; do not edit contracts.

---

## ❓ 5. Open Questions (Optional / Gate)
*(None — design is fully specified)*

---

## 📦 6. Change Log & Refinement History
* **2026-11-23:** Plan implementation completed and archived to done/.
* **2026-11-23:** Audited all 4 `plugins-and-hooks` recipes and removed retired `$AAPP_LIB/aapp-lib.sh` from `04-authoring-custom-action-plugins.md`; `core/doc_links` passed (`4/4`).
* **2026-11-23:** Plan activated into ⚡ In Development via start.
* **2026-11-23:** Plan locked and frozen into 🔷 Frozen via freeze.
* **2026-11-22:** Plan drafted as Wave 3 member of `P-187`.
