# 🗺️ Plan P-152: Execution Invariants Template Lifecycle
* **Created:** 2026-11-06 | **Last Refined:** 2026-11-15
* **Target Issue / Milestone:** none
* **Plan ID:** P-152
* **Changelog:** Added: just-in-time execution invariants template in .agents/templates, injection at start, and ADR stripping at done
* **Commit Mode:** microcommits
* **Changelog Mode:** plan
<!-- The plan's single CHANGELOG.md entry: `<Added|Changed|Fixed>: <one line>`. `aapp draft` pre-fills it
     from the title; reword it and pick the section while refining. `aapp commit` writes it into
     CHANGELOG.md on the plan's first code commit; `aapp freeze` refuses a missing or malformed field. -->
* **Status:** 🟣 Under Review
* **Base:** none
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

### 📜 Background & Problem Statement
Currently, `templates/plan-template.md` contains an embedded 25-line block:
`> ### ⚡ Critical Execution Invariants (Read Before Writing Code)`
wrapped in `<!-- AAPP-PROTOCOL:START --> ... <!-- AAPP-PROTOCOL:END -->`.

This creates three architectural drawbacks:
1. **Refinement Phase Token & Attention Waste**: While a plan is drafted and refined (`🟣 Under Review` / `📝 Refining`), human reviewers and agents discuss requirements, architecture, and open questions. Having 25 lines of execution instructions (*"If write-guard refuses an edit..."*, *"Changelog requirement..."*) is irrelevant noise that consumes context tokens on every turn.
2. **Archived ADR Bloat**: Once a plan is completed and archived to `.plans/done/`, it becomes an immutable Architectural Decision Record (ADR). Retaining ephemeral execution reminders inside permanent ADRs serves no historical purpose and clutters the archive.
3. **Lack of Per-Project Customization**: Different projects require project-specific execution rules (e.g. mandatory test runners, Bazel build verification, specific linter checks, or custom safety policies). Embedding a static block in `plan-template.md` makes it impossible for adopters to customize execution rules without creating template drift against upstream AAPP updates.

### 🎯 Architectural Goal
This plan modernizes the execution invariants lifecycle into a **Just-In-Time (JIT) Template System**:
1. **Clean Plan Template**: `templates/plan-template.md` contains only the architectural blueprint structure, free of execution noise.
2. **Project-Customizable Template in `.agents/templates/`**: Execution invariants move to `templates/execution-invariants.md`, seeded to `.agents/templates/execution-invariants.md` on `aapp init`. Projects can freely edit their execution invariants.
3. **Safe, Non-Destructive Upgrades (`*.new` & `[TEMPLATE-DRIFT]`)**: `aapp init` and `upgrade` never overwrite an existing `.agents/templates/execution-invariants.md`. If an upstream kit version introduces changes, it writes `<file>.new` and triggers the existing `[TEMPLATE-DRIFT]` check in `.plans/adoption.md`.
4. **Just-In-Time (JIT) Injection at `start`**: When `aapp plan start <id>` moves a plan into `⚡ In Development`, it reads `.agents/templates/execution-invariants.md` (or kit fallback) and injects the protocol block directly below the plan header in the working plan.
5. **Clean Archival Stripping at `done`**: When `aapp plan done <id>` finishes and archives the plan, it strips the `<!-- AAPP-PROTOCOL:START --> ... <!-- AAPP-PROTOCOL:END -->` block, leaving the final ADR in `.plans/done/` pristine and focused purely on design and history.

---

## 2. Technical Blueprint

### 2.1 Template Separation
1. **`templates/plan-template.md`**:
   - The entire `<!-- AAPP-PROTOCOL:START --> ... <!-- AAPP-PROTOCOL:END -->` block and its contained prose are removed.
   - Newly scaffolded blueprints (`aapp draft <slug>`) start lean: Header metadata, Goal, Technical Blueprint, Tasks Checklist, Target Files, and Open Questions.
2. **`templates/execution-invariants.md`**:
   - Houses the canonical execution invariants block with the `<!-- AAPP-PROTOCOL:START v<version> -->` and `<!-- AAPP-PROTOCOL:END -->` delimiters.
   - Contains standard execution directives: Blast Radius Lock, Changelog Requirement, Attribution Trailer, Plan-Bound Commits, Mid-Execution Bugs, User Documentation Sync, Architecture Sync, Fail-Closed Invariant, and Execution Scratchpad:
     ```markdown
     > 9. **Execution Scratchpad**: Use `.plans/scratch/<plan-id>.md` as the working note board during implementation for arbitrary notes, findings, and edge cases discovered along the way. When a `§3` task spans multiple files, sub-suites, or multi-clause checks, break it down into concrete micro-tasks there before editing, check each off only after verifying it, and do not tick the `§3` task until every micro-task is complete (`aapp done` removes the scratchpad on completion).
     ```

### 2.2 Project Seeding & Adoption Drift Protection
1. **Location**: `.agents/templates/execution-invariants.md`.
2. **`aapp init` Behavior**:
   - If `.agents/templates/execution-invariants.md` does not exist, `aapp init` seeds it from `templates/execution-invariants.md`.
   - If it already exists, `aapp init` does **not** touch or overwrite it.
3. **Upgrade & Drift Detection (`lib/AAPP/Adoption.pm`)**:
   - If the upstream kit version of `execution-invariants.md` differs from the local file:
     - Writes `.agents/templates/execution-invariants.md.new`.
     - `Adoption.pm`'s `_trig_template_drift` detects the `.new` file and flags `[TEMPLATE-DRIFT]` in `.plans/adoption.md`:
       `"Merge each *.new file into its original and delete it."`
   - The user/team decides whether to merge new upstream guidelines without risking silent overwrites of local project rules.

### 2.3 Just-In-Time (JIT) Injection in `aapp plan start`
When executing `aapp plan start <id>` (`lib/AAPP/Runner/Plan/Start.pm`):
1. The runner resolves the invariants template in priority order:
   - Primary: `.agents/templates/execution-invariants.md` (project-customized).
   - Fallback: Installed kit template `$AAPP_TEMPLATES/execution-invariants.md`.
2. If found, reads the template content and injects it immediately after the plan header metadata block (after `* **Commits:** none` and before Section 1).
3. The plan file is committed with the injected invariants as it enters `⚡ In Development` in `.workspace/<id>`.
4. Execution agents opening the plan in `.workspace/<id>` immediately see their required project rules.

### 2.4 Automatic Archival Stripping in `aapp plan done`
When executing `aapp plan done <id>` (`lib/AAPP/Runner/Plan/Done.pm`):
1. Before committing the plan to `.plans/done/`:
   - Scans the plan content for the protocol delimiter pattern:
     ```perl
     $content =~ s/^[ \t]*<!-- AAPP-PROTOCOL:START.*?<!-- AAPP-PROTOCOL:END -->\n*//ms;
     ```
   - Normalizes any resulting extra blank lines.
2. Writes the cleaned plan to `.plans/done/P<id>-<slug>.md`.
3. The permanently committed ADR in `.plans/done/` is clean, concise, and contains zero execution noise.
4. Deletes `.plans/scratch/<plan-id>.md` if present (removing the ephemeral execution note board on completion).

### 🔄 Migration & Compatibility Strategy
- **Compatibility Mode**: `Clean Break` (Default).
- **Existing Plans**:
  - Plans already in `⚡ In Development` retain their existing blocks until `aapp plan done` archives and strips them.
  - Plans already in `.plans/done/` are historical immutable records and remain untouched.

---

## 🔨 3. Implementation Steps & Execution Checklist

### Phase 1: Templates & Adoption Wiring
- [ ] Task 1.1: Author `templates/execution-invariants.md` and clean `templates/plan-template.md`.
- [ ] Task 1.2: Update `lib/AAPP/Runner/Init.pm` to seed `.agents/templates/execution-invariants.md` without overwriting existing files, and add `scratch/` to `.plans/.gitignore`.
- [ ] Task 1.3: Update `lib/AAPP/Adoption.pm` to include `.agents/templates/*.new` in `[TEMPLATE-DRIFT]` tracking.

### Phase 2: Start & Done Lifecycle Wiring
- [ ] Task 2.1: Implement JIT invariants injection in `lib/AAPP/Runner/Plan/Start.pm` reading `.agents/templates/execution-invariants.md` with kit fallback.
- [ ] Task 2.2: Implement archival block stripping and `.plans/scratch/<plan-id>.md` cleanup in `lib/AAPP/Runner/Plan/Done.pm` prior to moving to `done/`.

### Phase 3: Verification & Documentation
- [ ] Task 3.1: Author test suite in `t/core/template_invariants.t` verifying:
  - Fresh draft has no invariants block.
  - Start injects `.agents/templates/execution-invariants.md`.
  - Custom project rules in `.agents/templates/` are respected.
  - Init/upgrade writes `.new` on drift and triggers adoption ledger.
  - Done strips the block cleanly before moving to `done/` and deletes `.plans/scratch/<plan-id>.md`.
- [ ] Task 3.2: Author documentation contract in `lib/docs/core/template_invariants.md`.
- [ ] Task 3.3: Update `MANUAL.md` documenting per-project execution invariants in `.agents/templates/`.
- [ ] Task 3.4: Run full test suite (`aapp test`) confirming zero regressions across lifecycle verbs.

---

## 💥 4. Blast Radius & System Boundaries

### 📂 Target Files (Modifications & Additions)
> **Rule for Execution Agent:** You are strictly confined to the files listed under `### 📂 Target Files`.
- [ ] `NEW FILE` -> `templates/execution-invariants.md` -> Canonical template for execution invariants.
- [ ] `NEW FILE` -> `lib/docs/core/template_invariants.md` -> Core test contract for template invariants lifecycle.
- [ ] `NEW FILE` -> `t/core/template_invariants.t` -> Unit and integration tests for JIT injection, drift, and stripping.
- [ ] `templates/plan-template.md` -> Remove static execution invariants block.
- [ ] `lib/AAPP/Runner/Init.pm` -> Seed `.agents/templates/execution-invariants.md` without overwriting and add `scratch/` to `.plans/.gitignore`.
- [ ] `lib/AAPP/Runner/Plan/Start.pm` -> JIT injection of execution invariants at plan start.
- [ ] `lib/AAPP/Runner/Plan/Done.pm` -> Clean stripping of protocol block before archiving to done/.
- [ ] `lib/AAPP/Adoption.pm` -> Ensure `.agents/templates/` drift triggers `[TEMPLATE-DRIFT]`.
- [ ] `MANUAL.md` -> Document project-level execution invariant customization in `.agents/templates/`.

### 🛑 Out of Bounds (Do Not Touch)
- [ ] `.plans/done/*` -> Historical archived plans remain immutable.
- [ ] `lib/AAPP/JSON.pm` -> Core JSON parsing is locked.
- [ ] `.githooks/blast-radius-guard` -> Interceptor mechanics remain untouched.

---

## ❓ 5. Open Questions (Optional / Gate)
* [x] **Question 1 (Location)**: Decided with developer (2026-11-06): Located in `.agents/templates/execution-invariants.md`, keeping `.plans/` strictly reserved for planning deliverables while `.agents/` owns agent behavioral rules and templates.
* [x] **Question 2 (Upgrade Safety)**: Decided with developer (2026-11-06): Non-destructive update writing `<file>.new` on drift and triggering `[TEMPLATE-DRIFT]` in `.plans/adoption.md`.
* [x] **Question 3 (`.plans/scratch/` guard & gitignore)**: Decided with developer (2026-11-15): in `P-152` scope via `lib/AAPP/Runner/Init.pm` adding `scratch/` to `.plans/.gitignore` (`.plans/` is already always-allowed in `lib/AAPP/Hooks/WriteGuard.pm`, so `.githooks/blast-radius-guard` remains untouched).

---

## 📦 6. Change Log & Refinement History
* **2026-11-06:** Initial blueprint drafted per developer directive: JIT injection of execution invariants at `start` from `.agents/templates/execution-invariants.md`, non-destructive `*.new` drift handling, and automatic ADR stripping at `done`.
* **2026-11-15:** Added Invariant #9 (`Execution Scratchpad` at `.plans/scratch/<plan-id>.md` for micro-task checklists and mid-execution notes/findings) to §2.1, scratchpad cleanup at `done` to §2.4/§3, and `lib/AAPP/Runner/Init.pm` (`scratch/` in `.plans/.gitignore`) to `Task 1.2` and Target Files (Q3 resolved).
