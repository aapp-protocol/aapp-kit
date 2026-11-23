# 🗺️ Plan P-200: Docs Concepts And Guides
* **Created:** 2026-11-22 | **Last Refined:** 2026-11-22
* **Target Issue / Milestone:** none
* **Plan ID:** P-200
* **Changelog:** Changed: verify and update docs/concepts/*.md and docs/guides/01-troubleshooting.md against verified reference docs and Perl code
* **Commit Mode:** microcommits
* **Changelog Mode:** plan
* **Status:** ✅ Done
* **Base:** `700c3902` (feature/post-port-docs-overhaul)
* **Worktree:** .workspace/P200 (plan/P200-docs-concepts-and-guides)
* **Group:** P-187
* **Commits:** `576528d8`
<!-- AAPP-PROTOCOL:START v0.9.0 -->
<!-- AAPP-PROTOCOL:END -->

---

## 1. Context & Architectural Goal
Wave 3 member of `P-187`. Verifies and updates all 4 `docs/concepts/*.md` files and `docs/guides/01-troubleshooting.md` against the Wave 1–2 verified `docs/reference/` specs, `lib/docs/`, and `lib/AAPP/`.

---

## 2. Technical Blueprint
- **Sources of truth to inspect:**
  - Verified `docs/reference/*.md` from Wave 1–2
  - `lib/docs/core/{pre-commit,write-guard,worktree_hooks,issue_ledger,plan_states}.md`
  - `lib/AAPP/Hooks/{PreCommit,WriteGuard}.pm`, `lib/AAPP/State.pm`, `lib/AAPP/Pause.pm`
- **Verification rules (per `P-187 §2`):**
  - Replace all `.sh`, `bash`, `python3`, `aapp refine`, and `state_matrix` references with Perl runtime and noun-first CLI behavior.
  - Ensure `01-troubleshooting.md` diagnostic steps and commands match current `aapp` verbs and hook messages.

### 🔄 Migration & Compatibility Strategy
- **Compatibility Mode**: `Clean Break` (Default)
- **Fallback Inventory**: `None (Clean Break)`

---

## 🔨 3. Implementation Steps & Execution Checklist

### Phase 1: Check Against Reference Docs & Code
- [x] Task 1.1: Audit `docs/concepts/01-worktree-architecture.md` and `02-blast-radius-engine.md` against `AAPP::Hooks::{PreCommit,WriteGuard}` and `docs/reference/`.
- [x] Task 1.2: Audit `docs/concepts/03-two-lane-governance.md` and `04-security-and-threat-model.md` against `AAPP::Governance`, `AAPP::Config`, and `docs/reference/`.
- [x] Task 1.3: Audit `docs/guides/01-troubleshooting.md` commands and error messages against `lib/AAPP/`.

### Phase 2: Update Documentation
- [x] Task 2.1: Update `docs/concepts/01-worktree-architecture.md` through `04-security-and-threat-model.md`.
- [x] Task 2.2: Update `docs/guides/01-troubleshooting.md`.

### Phase 3: Verification
- [x] Task 3.1: Verify zero broken relative links, zero machine paths, and zero stale `.sh`/`aapp refine`/`state_matrix` references.
- [x] Task 3.2: Log any out-of-bounds code or `lib/docs/` discrepancies via `aapp issue log`.

---

## 💥 4. Blast Radius & System Boundaries

### 📂 Target Files (Modifications & Additions)
- [ ] `docs/concepts/01-worktree-architecture.md` -> Verify and update worktree architecture concept doc.
- [ ] `docs/concepts/02-blast-radius-engine.md` -> Verify and update blast radius engine concept doc.
- [ ] `docs/concepts/03-two-lane-governance.md` -> Verify and update two-lane governance concept doc.
- [ ] `docs/concepts/04-security-and-threat-model.md` -> Verify and update security and threat model concept doc.
- [ ] `docs/guides/01-troubleshooting.md` -> Verify and update troubleshooting guide.

### 🛑 Out of Bounds (Do Not Touch)
- [ ] `lib/AAPP/` -> Read-only reference; log bugs via `aapp issue log`.
- [ ] `lib/docs/` -> Read-only reference; do not edit contracts.

---

## ❓ 5. Open Questions (Optional / Gate)
*(None — design is fully specified)*

---

## 📦 6. Change Log & Refinement History
* **2026-11-23:** Plan implementation completed and archived to done/.
* **2026-11-23:** Updated `01-worktree-architecture.md`, `03-two-lane-governance.md`, and `01-troubleshooting.md` (removed `state_matrix.md`, `aapp refine`, `aapp plan list`); `core/doc_links` passed (`4/4`).
* **2026-11-23:** Plan activated into ⚡ In Development via start.
* **2026-11-23:** Plan locked and frozen into 🔷 Frozen via freeze.
* **2026-11-22:** Plan drafted as Wave 3 member of `P-187`.
