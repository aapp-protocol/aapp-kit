# 🗺️ Plan P-198: Docs Ref Group Amendments
* **Created:** 2026-11-22 | **Last Refined:** 2026-11-22
* **Target Issue / Milestone:** none
* **Plan ID:** P-198
* **Changelog:** Changed: verify and update docs/reference/16-group-amendments.md against aapp plan amend and AAPP::GroupDocs (including F34)
* **Commit Mode:** microcommits
* **Changelog Mode:** plan
* **Status:** ⚡ In Development
* **Base:** `24201a1a` (feature/post-port-docs-overhaul)
* **Worktree:** .workspace/P198 (plan/P198-docs-ref-group-amendments)
* **Group:** P-187
* **Commits:** `35e468bd`
<!-- AAPP-PROTOCOL:START v0.9.0 -->
<!-- AAPP-INVARIANTS v0.9.0 -->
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
> 9. **Execution Scratchpad (Optional Helper)**: Use `.plans/pickup/scratch/<plan-id>.md` as a shared working board when a task benefits from it—jotting notes, edge cases, or breaking a large §3 task into micro-tasks to resume across sessions or delegate to subagents (tick the §3 task only once its micro-tasks are verified). Check it when resuming if non-empty, and update its `Handoff State` before yielding. Out-of-scope findings still follow Invariant 5 at once, and anything that must last goes into the plan or a commit before done/abort removes the file; never cite the scratch file in a plan, a commit or the changelog.
> 10. **Project Rules**: Apply every rule in `.agents/PROJECT.MD` while implementing: its conventions, checks and documentation targets bind this plan as much as the invariants above.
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
- [x] Task 1.1: Audit `docs/reference/16-group-amendments.md` against `lib/docs/verbs/plan.md`, `AAPP::Plan`, `AAPP::GroupDocs`, `AAPP::Hooks::PreCommit`, and F34.

### Phase 2: Update Documentation
- [x] Task 2.1: Rewrite `docs/reference/16-group-amendments.md` to reflect `aapp plan amend` and resolve F34.

### Phase 3: Verification
- [x] Task 3.1: Verify zero broken relative links, zero machine paths, and zero stale `aapp refine` references.
- [x] Task 3.2: Log any out-of-bounds code or `lib/docs/` discrepancies via `aapp issue log`.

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
* **2026-11-23:** Rewrote `16-group-amendments.md` for `aapp plan amend group` and F34 (`land now` vs `committed`); `core/doc_links` verified.
* **2026-11-23:** Plan activated into ⚡ In Development via start.
* **2026-11-23:** Plan locked and frozen into 🔷 Frozen via freeze.
* **2026-11-23:** Added coordination reference to group `P-204` (`P-205`, `P-208`, `P-153`, `P-206`).
* **2026-11-22:** Plan drafted as Wave 2 member of `P-187`.
