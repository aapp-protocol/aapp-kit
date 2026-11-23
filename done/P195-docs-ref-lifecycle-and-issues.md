# 🗺️ Plan P-195: Docs Ref Lifecycle And Issues
* **Created:** 2026-11-22 | **Last Refined:** 2026-11-22
* **Target Issue / Milestone:** none
* **Plan ID:** P-195
* **Changelog:** Changed: verify and update docs/reference/01-lifecycle-state-machine.md and 07-issue-protocol.md against Perl plan and issue modules
* **Commit Mode:** microcommits
* **Changelog Mode:** plan
* **Status:** ✅ Done
* **Base:** `25c59852` (feature/post-port-docs-overhaul)
* **Worktree:** .workspace/P195 (plan/P195-docs-ref-lifecycle-and-issues)
* **Group:** P-187
* **Commits:** `f1d77530`
<!-- AAPP-PROTOCOL:START v0.9.0 -->
<!-- AAPP-PROTOCOL:END -->

---

## 1. Context & Architectural Goal
Wave 2 member of `P-187`. Deep-verifies and updates `docs/reference/01-lifecycle-state-machine.md` and `docs/reference/07-issue-protocol.md` against the Perl plan/issue state machines, noun-first CLI commands, and `lib/docs/` contracts.

---

## 2. Technical Blueprint
- **Sources of truth to inspect:**
  - `lib/docs/core/{plan_states,plan_resolver,issue_ledger,issue_id,miniplan}.md`
  - `lib/docs/verbs/{plan,issue,status,review}.md`
  - `lib/AAPP/Plan.pm`, `lib/AAPP/Issue.pm`, `lib/AAPP/MiniPlan.pm`, `lib/AAPP/Runner/{Plan,Issue,Status,Review}.pm`
- **Verification rules (per `P-187 §2`):**
  - Replace all `aapp refine`, `state_matrix.md`, `aapp matrix`, and `.sh` references with `aapp plan <word>`, `aapp issue <word>`, `aapp status plans`, and Perl behavior.
  - Verify `07-issue-protocol.md` covers `aapp issue log|list|queue|hotfix|fix|close|commit|branch|note`, fix size limits (`aapp.fixMaxFiles`, `aapp.fixMaxLines`), and non-Git issue notes/descriptions.
  - Note coordination: `P-166` (ledger documents) may refactor internal ledger helpers; keep docs focused on user-visible protocol and CLI.

### 🔄 Migration & Compatibility Strategy
- **Compatibility Mode**: `Clean Break` (Default)
- **Fallback Inventory**: `None (Clean Break)`

---

## 🔨 3. Implementation Steps & Execution Checklist

### Phase 1: Check Against Code & Contracts
- [x] Task 1.1: Audit every state transition, verb, and rule in `docs/reference/01-lifecycle-state-machine.md` against `AAPP::Plan`, `AAPP::Runner::Plan`, and `lib/docs/core/plan_states.md` + `lib/docs/verbs/plan.md`.
- [x] Task 1.2: Audit every issue command, ledger rule, and mini-plan constraint in `docs/reference/07-issue-protocol.md` against `AAPP::Issue`, `AAPP::MiniPlan`, `AAPP::Runner::Issue`, and `lib/docs/verbs/issue.md`.

### Phase 2: Update Documentation
- [x] Task 2.1: Update `docs/reference/01-lifecycle-state-machine.md` with verified Perl behavior and zero legacy references.
- [x] Task 2.2: Update `docs/reference/07-issue-protocol.md` with verified Perl behavior and zero legacy references.

### Phase 3: Verification
- [x] Task 3.1: Verify zero broken relative links, zero machine paths, and zero stale `.sh`/`aapp refine`/`state_matrix` references.
- [x] Task 3.2: Log any out-of-bounds code or `lib/docs/` discrepancies via `aapp issue log`.

---

## 💥 4. Blast Radius & System Boundaries

### 📂 Target Files (Modifications & Additions)
- [ ] `docs/reference/01-lifecycle-state-machine.md` -> Verify and update lifecycle state machine reference.
- [ ] `docs/reference/07-issue-protocol.md` -> Verify and update issue protocol reference.

### 🛑 Out of Bounds (Do Not Touch)
- [ ] `lib/AAPP/` -> Read-only reference; log bugs via `aapp issue log`.
- [ ] `lib/docs/` -> Read-only reference; do not edit contracts.

---

## ❓ 5. Open Questions (Optional / Gate)
*(None — design is fully specified)*

---

## 📦 6. Change Log & Refinement History
* **2026-11-23:** Plan implementation completed and archived to done/.
* **2026-11-23:** Verified and updated `01-lifecycle-state-machine.md` and `07-issue-protocol.md`; `core/doc_links` and `core/*` passed (44/44 files, 517 tests).
* **2026-11-23:** Plan activated into ⚡ In Development via start.
* **2026-11-23:** Plan locked and frozen into 🔷 Frozen via freeze.
* **2026-11-22:** Plan drafted as Wave 2 member of `P-187`.
