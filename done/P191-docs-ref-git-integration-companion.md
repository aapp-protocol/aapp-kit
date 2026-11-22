# 🗺️ Plan P-191: Docs Ref Git Integration Companion
* **Created:** 2026-11-22 | **Last Refined:** 2026-11-22
* **Target Issue / Milestone:** none
* **Plan ID:** P-191
* **Changelog:** Changed: verify and update docs/reference/10-integration-and-rebase.md, 12-git-plumbing.md, and 17-companion-development.md (including F35)
* **Commit Mode:** microcommits
* **Changelog Mode:** plan
* **Status:** ✅ Done
* **Base:** `43bb9ba1` (feature/post-port-docs-overhaul)
* **Worktree:** .workspace/P191 (plan/P191-docs-ref-git-integration-companion)
* **Group:** P-187
* **Commits:** `adba8c2a`
<!-- AAPP-PROTOCOL:START v0.9.0 -->
<!-- DO NOT EDIT THIS BLOCK DIRECTLY - IT IS MANAGED BY AAPP INIT. PLACE CUSTOMIZATIONS OUTSIDE. -->
<!-- Status must be exactly ONE of: 🟣 Under Review | 📝 Refining | 🔷 Frozen | ⚡ In Development | 🟥 BLOCKED | ✅ Done
     The pre-commit hook and write-guard read this line. A 🔷 Frozen plan is an approved backlog
     specification. A ⚡ In Development plan enforces the locked blast radius during implementation.
     A plan whose Status says BLOCKED grants no commit rights at all. A ✅ Done plan is archived in
     .plans/done/ and records terminal completion in the archive ledger. -->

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
<!-- AAPP-PROTOCOL:END -->

---

## 1. Context & Architectural Goal
Wave 1 member of `P-187`. Verifies and updates `docs/reference/10-integration-and-rebase.md` (including port finding **F35**), `docs/reference/12-git-plumbing.md`, and `docs/reference/17-companion-development.md` against the Perl git/integration/rebase/companion modules and `lib/docs/`.

---

## 2. Technical Blueprint
- **Sources of truth to inspect:**
  - `lib/docs/core/{git,git_calls,integrate,rebase,worktree_hooks}.md`, `lib/docs/verbs/companion.md`
  - `lib/AAPP/Git.pm`, `lib/AAPP/Git/*.pm`, `lib/AAPP/Rebase.pm`, `lib/AAPP/Plan.pm`, `lib/AAPP/Runner/Companion.pm`
  - `.plans/pickup/perl-port-findings.md` row **F35** (`squash` vs `ff` recorded commits and `Amendment: R<n>` trailers).
- **Verification rules (per `P-187 §2`):**
  - Update `10-integration-and-rebase.md` for `squash` (`* **Commits:**` becomes the squash commit alone) vs `ff` (keeps recorded hashes) and `Amendment: R<n>` trailer landing (`F35`).
  - Verify `12-git-plumbing.md` and `17-companion-development.md` against `AAPP::Git::*` and `AAPP::Runner::Companion`, removing all `.sh`/bash references.

### 🔄 Migration & Compatibility Strategy
- **Compatibility Mode**: `Clean Break` (Default)
- **Fallback Inventory**: `None (Clean Break)`

---

## 🔨 3. Implementation Steps & Execution Checklist

### Phase 1: Check Against Code & Contracts
- [x] Task 1.1: Audit `docs/reference/10-integration-and-rebase.md` against `lib/docs/core/{integrate,rebase,worktree_hooks}.md`, `AAPP::Rebase`, `AAPP::Plan`, and F35.
- [x] Task 1.2: Audit `docs/reference/12-git-plumbing.md` against `AAPP::Git` / `AAPP::Git::*` and `lib/docs/core/{git,git_calls}.md`.
- [x] Task 1.3: Audit `docs/reference/17-companion-development.md` against `AAPP::Runner::Companion` and `lib/docs/verbs/companion.md`.

### Phase 2: Update Documentation
- [x] Task 2.1: Update `docs/reference/10-integration-and-rebase.md` (including F35).
- [x] Task 2.2: Update `docs/reference/12-git-plumbing.md`.
- [x] Task 2.3: Update `docs/reference/17-companion-development.md`.

### Phase 3: Verification
- [x] Task 3.1: Verify zero broken relative links, zero machine paths, and zero stale `.sh`/bash references.
- [x] Task 3.2: Log any out-of-bounds code or `lib/docs/` discrepancies via `aapp issue log`.

---

## 💥 4. Blast Radius & System Boundaries

### 📂 Target Files (Modifications & Additions)
- [ ] `docs/reference/10-integration-and-rebase.md` -> Verify and update integration/rebase behavior including F35.
- [ ] `docs/reference/12-git-plumbing.md` -> Verify and update git plumbing reference against `AAPP::Git`.
- [ ] `docs/reference/17-companion-development.md` -> Verify and update companion development reference.

### 🛑 Out of Bounds (Do Not Touch)
- [ ] `lib/AAPP/` -> Read-only reference; log bugs via `aapp issue log`.
- [ ] `lib/docs/` -> Read-only reference; do not edit contracts.

---

## ❓ 5. Open Questions (Optional / Gate)
*(None — design is fully specified)*

---

## 📦 6. Change Log & Refinement History
* **2026-11-22:** Plan implementation completed and archived to done/.
* **2026-11-22:** Plan frozen and activated into ⚡ In Development via freeze-start.
* **2026-11-22:** Plan drafted as Wave 1 member of `P-187`.
