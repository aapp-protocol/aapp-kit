# 🗺️ Plan P-196: Docs Ref Cli Verbs
* **Created:** 2026-11-22 | **Last Refined:** 2026-11-22
* **Target Issue / Milestone:** none
* **Plan ID:** P-196
* **Changelog:** Changed: verify and update docs/reference/02-cli-commands-and-verbs.md against all lib/docs/verbs/*.md and lib/AAPP/Runner/
* **Commit Mode:** microcommits
* **Changelog Mode:** plan
* **Status:** ✅ Done
* **Base:** `f1d77530` (feature/post-port-docs-overhaul)
* **Worktree:** .workspace/P196 (plan/P196-docs-ref-cli-verbs)
* **Group:** P-187
* **Commits:** `58c3cd88`
<!-- AAPP-PROTOCOL:START v0.9.0 -->
<!-- AAPP-PROTOCOL:END -->

---

## 1. Context & Architectural Goal
Wave 2 standalone member of `P-187`. Deep-verifies and updates `docs/reference/02-cli-commands-and-verbs.md` against all 13 `lib/docs/verbs/*.md` contracts, `lib/verbs.tsv`, and `lib/AAPP/Runner/*.pm` (including `aapp help <verb> full`).

---

## 2. Technical Blueprint
- **Sources of truth to inspect:**
  - `lib/verbs.tsv`
  - All 13 `lib/docs/verbs/*.md` (`ai`, `commit`, `companion`, `help`, `issue`, `note`, `offline`, `pause`, `pickup`, `plan`, `review`, `status`, `test`)
  - `lib/AAPP/Runner.pm` and `lib/AAPP/Runner/*.pm`
- **Verification rules (per `P-187 §2`):**
  - Remove all retired `aapp refine`, `aapp matrix`, and legacy top-level verb forms.
  - Document the noun-first CLI hierarchy (`plan`, `issue`, `pickup`, `review`) and every active top-level verb/alias.
  - Coordinate with group `P-204` (`P-205` `aapp amend`, `P-208` `amend archived`, `P-153` `aapp group`, `P-206` `group landing`, `P-156` argument-order splits) and `P-165` (`plan status`): document current shipped `lib/AAPP/Runner/` behavior and note any pending deltas if those plans land later.

### 🔄 Migration & Compatibility Strategy
- **Compatibility Mode**: `Clean Break` (Default)
- **Fallback Inventory**: `None (Clean Break)`

---

## 🔨 3. Implementation Steps & Execution Checklist

### Phase 1: Check Against Code & Contracts
- [x] Task 1.1: Diff every command, subcommand, flag, and exit code in `docs/reference/02-cli-commands-and-verbs.md` against `lib/verbs.tsv`, `lib/docs/verbs/*.md`, and `lib/AAPP/Runner/`.
- [x] Task 1.2: Verify every example invocation in `02-cli-commands-and-verbs.md` against `aapp help <verb>`.
- [x] Task 1.3: Run a completeness sweep across `lib/verbs.tsv` and `lib/AAPP/Runner/*/` to list every newly ported verb/word that had no prior documentation (`review`, `help`, `test`, `offline`, `pause status|resume`, `plan` words, `issue commit|branch|note`, `pickup commit`).

### Phase 2: Update Documentation
- [x] Task 2.1: Rewrite outdated sections and add all newly ported verbs/words in `docs/reference/02-cli-commands-and-verbs.md`, including an explicit contrast between `aapp commit` (staged code) and `aapp plan commit` (blueprint edits in `.plans/`).

### Phase 3: Verification
- [x] Task 3.1: Verify zero broken relative links, zero machine paths, and zero stale `.sh`/`aapp refine`/`aapp matrix` references.
- [x] Task 3.2: Log any out-of-bounds code or `lib/docs/` discrepancies via `aapp issue log`.

---

## 💥 4. Blast Radius & System Boundaries

### 📂 Target Files (Modifications & Additions)
- [ ] `docs/reference/02-cli-commands-and-verbs.md` -> Verify and update full CLI command and verb reference.

### 🛑 Out of Bounds (Do Not Touch)
- [ ] `lib/AAPP/` -> Read-only reference; log bugs via `aapp issue log`.
- [ ] `lib/docs/` -> Read-only reference; do not edit contracts.

---

## ❓ 5. Open Questions (Optional / Gate)
*(None — design is fully specified)*

---

## 📦 6. Change Log & Refinement History
* **2026-11-23:** Plan implementation completed and archived to done/.
* **2026-11-23:** Updated `02-cli-commands-and-verbs.md` (`aapp plan`, `aapp pickup`, `aapp issue`, `aapp commit` vs `aapp plan commit`, removed `aapp refine` / `aapp matrix`); `core/doc_links` and `core/*` verified.
* **2026-11-23:** Plan activated into ⚡ In Development via start.
* **2026-11-23:** Plan locked and frozen into 🔷 Frozen via freeze.
* **2026-11-23:** Task 2.1 notes the `aapp commit` (code) vs. `aapp plan commit` (plan files) contrast.
* **2026-11-23:** Updated coordination references to group `P-204` (`P-205`, `P-208`, `P-153`, `P-206`, `P-156` splits).
* **2026-11-22:** Plan drafted as Wave 2 member of `P-187`.
