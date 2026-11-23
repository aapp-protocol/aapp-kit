# 🗺️ Plan P-203: Docs Recipes Workflows Troubleshooting
* **Created:** 2026-11-22 | **Last Refined:** 2026-11-22
* **Target Issue / Milestone:** none
* **Plan ID:** P-203
* **Changelog:** Changed: verify and update workflow and troubleshooting recipes against noun-first Perl CLI
* **Commit Mode:** microcommits
* **Changelog Mode:** plan
* **Status:** ⚡ In Development
* **Base:** `c91793e0` (feature/post-port-docs-overhaul)
* **Worktree:** .workspace/P203 (plan/P203-docs-recipes-workflows-troubleshooting)
* **Group:** P-187
* **Commits:** `a724e4ba`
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
- [x] Task 1.1: Audit `docs/recipes/workflows/{emergency-hotfixes,multi-agent-worktrees,planning-a-plan-group,refining-a-plan-to-freeze,tdd-failure-assertions}.md` against `lib/docs/verbs/` and `docs/reference/`.
- [x] Task 1.2: Audit `docs/recipes/troubleshooting/{blast-radius-recovery,worktree-collision-recovery}.md` against `AAPP::Hooks::{PreCommit,WriteGuard}`, `AAPP::Plan`, and `docs/reference/`.

### Phase 2: Update Documentation
- [x] Task 2.1: Update all 5 files in `docs/recipes/workflows/`.
- [x] Task 2.2: Update both files in `docs/recipes/troubleshooting/`.

### Phase 3: Verification
- [x] Task 3.1: Verify zero broken relative links, zero machine paths, and zero stale `.sh`/`aapp refine`/`state_matrix` references.
- [x] Task 3.2: Log any out-of-bounds code or `lib/docs/` discrepancies via `aapp issue log`.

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
* **2026-11-23:** Updated `planning-a-plan-group.md`, `blast-radius-recovery.md`, and `worktree-collision-recovery.md` (removed `aapp refine`, `aapp matrix`, `state_matrix.md`, and amendments member); `core/doc_links` passed (`4/4`).
* **2026-11-23:** Plan activated into ⚡ In Development via start.
* **2026-11-23:** Plan locked and frozen into 🔷 Frozen via freeze.
* **2026-11-22:** Plan drafted as Wave 3 member of `P-187`.
