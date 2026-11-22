# 🗺️ Plan P-196: Docs Ref Cli Verbs
* **Created:** 2026-11-22 | **Last Refined:** 2026-11-22
* **Target Issue / Milestone:** none
* **Plan ID:** P-196
* **Changelog:** Changed: verify and update docs/reference/02-cli-commands-and-verbs.md against all lib/docs/verbs/*.md and lib/AAPP/Runner/
* **Commit Mode:** microcommits
* **Changelog Mode:** plan
* **Status:** 🟣 Under Review
* **Base:** none
* **Group:** P-187
* **Commits:** none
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
  - Coordinate with pending CLI plans (`P-153` `aapp group`, `P-156` CLI grammar, `P-165` `plan status`): document current shipped `lib/AAPP/Runner/` behavior and note any pending deltas if those plans land later.

### 🔄 Migration & Compatibility Strategy
- **Compatibility Mode**: `Clean Break` (Default)
- **Fallback Inventory**: `None (Clean Break)`

---

## 🔨 3. Implementation Steps & Execution Checklist

### Phase 1: Check Against Code & Contracts
- [ ] Task 1.1: Diff every command, subcommand, flag, and exit code in `docs/reference/02-cli-commands-and-verbs.md` against `lib/verbs.tsv`, `lib/docs/verbs/*.md`, and `lib/AAPP/Runner/`.
- [ ] Task 1.2: Verify every example invocation in `02-cli-commands-and-verbs.md` against `aapp help <verb>`.
- [ ] Task 1.3: Run a completeness sweep across `lib/verbs.tsv` and `lib/AAPP/Runner/*/` to list every newly ported verb/word that had no prior documentation (`review`, `help`, `test`, `offline`, `pause status|resume`, `plan` words, `issue commit|branch|note`, `pickup commit`).

### Phase 2: Update Documentation
- [ ] Task 2.1: Rewrite outdated sections and add all newly ported verbs/words in `docs/reference/02-cli-commands-and-verbs.md`.

### Phase 3: Verification
- [ ] Task 3.1: Verify zero broken relative links, zero machine paths, and zero stale `.sh`/`aapp refine`/`aapp matrix` references.
- [ ] Task 3.2: Log any out-of-bounds code or `lib/docs/` discrepancies via `aapp issue log`.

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
* **2026-11-22:** Plan drafted as Wave 2 member of `P-187`.
