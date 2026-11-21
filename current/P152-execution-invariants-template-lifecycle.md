# 🗺️ Plan P-152: Execution Invariants Template Lifecycle
* **Created:** 2026-11-06 | **Last Refined:** 2026-11-15
* **Target Issue / Milestone:** none
* **Plan ID:** P-152
* **Changelog:** Added: execution invariants read from the kit's templates/checklists at start, filled into the plan, emptied at done; a scratchpad per plan
* **Commit Mode:** microcommits
* **Changelog Mode:** plan
* **Status:** 🟣 Under Review
* **Base:** none
* **Group:** P-173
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
1. **Clean Plan Template**: `templates/documents/plan-template.md` (P-182's template home) keeps the versioned `<!-- AAPP-PROTOCOL:START v<version> -->` / `<!-- AAPP-PROTOCOL:END -->` markers with nothing between them, so the kit's release version bump of the markers stays as it is.
2. **The Invariants Template in the Kit**: Execution invariants move to `templates/checklists/execution-invariants.md`, read in place through `AAPP::Paths::template_path` (P-182); never copied into a project.
3. **Project Rules in `.agents/PROJECT.MD`**: a project's own execution rules (a mandatory test runner, a build check, a linter) live in its `PROJECT.MD`; the invariants' last item points the agent there. No copy, so no drift: a kit upgrade changes the standard invariants for every project at once, and the project's rules stay its own.
4. **Just-In-Time (JIT) Injection at `start`**: When `aapp plan start <id>` moves a plan into `⚡ In Development`, it reads `checklists/execution-invariants.md` through the resolver and fills it in between the plan's protocol markers.
5. **Clean Archival at `done`**: When `aapp plan done <id>` archives the plan, it empties the protocol block (markers kept), leaving the final ADR in `.plans/done/` focused purely on design and history.

---

## 2. Technical Blueprint

### 2.1 Template Separation
1. **`templates/documents/plan-template.md`**:
   - The prose between `<!-- AAPP-PROTOCOL:START v<version> -->` and `<!-- AAPP-PROTOCOL:END -->` is removed; both markers stay, the version on the start marker included.
   - The trailing comment at the end of `## 📦 6.` (`<!-- An implementation review adds … -->`) is removed: the review verbs write §7/§8 on first use, and their contracts say so.
   - Newly scaffolded blueprints (`aapp draft <slug>`) start lean: Header metadata, an empty protocol block, Goal, Technical Blueprint, Tasks Checklist, Target Files, and Open Questions.
2. **`templates/checklists/execution-invariants.md`**:
   - Houses the canonical execution invariants prose, without markers (the plan's markers hold it).
   - Contains standard execution directives: Blast Radius Lock, Changelog Requirement, Attribution Trailer, Plan-Bound Commits, Mid-Execution Bugs, User Documentation Sync, Architecture Sync, Fail-Closed Invariant, and Execution Scratchpad:
     ```markdown
     > 9. **Execution Scratchpad**: Use `.plans/scratch/<plan-id>.md` as the working note board during implementation: notes, findings and edge cases within this plan's scope. A finding outside it follows invariant 5 at once, never the scratchpad. When a `§3` task spans multiple files, sub-suites or multi-clause checks, break it down into concrete micro-tasks there before editing, tick each only after verifying it, and do not tick the `§3` task until every micro-task is complete. Read it first when resuming an in-development plan, and update its `Handoff State` (current task, last verification run, next step) before yielding or stopping. The scratchpad is local and removed when the plan completes: never cite it in the plan, a commit message or `CHANGELOG.md`; anything that must outlive it goes into the plan or a commit.
     ```

### 2.2 The Template's Home and the Project's Rules
1. **Home**: `templates/checklists/execution-invariants.md` in the kit (P-182), read through `AAPP::Paths::template_path('checklists/execution-invariants.md')`. `aapp init` does not copy it; nothing writes `.new` for it; `Adoption.pm` has nothing to track for it.
2. **The project's own rules**: the invariants end with one item pointing to `.agents/PROJECT.MD`:
   ```markdown
   > 10. **Project Rules**: Apply every rule in `.agents/PROJECT.MD` while implementing: its conventions, checks and documentation targets bind this plan as much as the invariants above.
   ```
   A project customizes what agents follow by writing rules there, never by editing a template.

### 2.3 Just-In-Time (JIT) Injection in `aapp plan start`
When executing `aapp plan start <id>` (`lib/AAPP/Runner/Plan/Start.pm`):
1. The runner reads the invariants template:
   - `AAPP::Paths::template_path('checklists/execution-invariants.md')`, the one resolver (P-182); no other location, no fallback.
2. If found, reads the template content and fills it in between the plan's protocol markers, replacing whatever is there (a plan drafted before this plan carries a full block: it is replaced, never doubled). The fill goes through the protocol entry of P-163's `AAPP::Doc::Plan` head block (its lines between the markers replaced, the markers kept); no marker regex of its own.
3. A plan without the markers is refused, naming the missing block.
4. The plan file is committed with the filled invariants as it enters `⚡ In Development` in `.workspace/<id>`.
5. Execution agents opening the plan in `.workspace/<id>` immediately see their required project rules.

### 2.4 Archival in `aapp plan done`
When executing `aapp plan done <id>` (`lib/AAPP/Runner/Plan/Done.pm`):
1. Before committing the plan to `.plans/done/`, empties its protocol block: the lines between the markers go, the markers stay; through the same protocol entry of `AAPP::Doc::Plan` (P-163).
2. Writes the cleaned plan to `.plans/done/P<id>-<slug>.md`.
3. The permanently committed ADR in `.plans/done/` is clean, concise, and contains zero execution noise.
4. Deletes the plan's scratchpad if present.

### 2.5 The Scratchpad
- Path: `.plans/scratch/<plan-id>.md`, from one accessor in `lib/AAPP/Paths.pm`; every caller (draft, plan commit, start, done, abort, the invariant text's examples) reuses it. Local and git-ignored (`scratch/` in `.plans/.gitignore`).
- **One file, two phases, divided by `start`** (group P-173):
  | Moment | The scratch file | Owner |
  | :--- | :--- | :--- |
  | `aapp draft` | created with the refine checklist | P-174 |
  | a refine round (`aapp plan commit` changing a design section before `start`) | rewritten fresh with the refine checklist | P-174 |
  | `aapp start` (and `freeze-start`) | rewritten from `templates/checklists/execution-scratch.md` (the skeleton below): from here it is the execution note board of invariant 9 | this plan |
  | `aapp plan done`, `aapp plan abort` | removed | this plan |
- This plan never writes the checklist and never touches the file between draft and `start`; P-174 does.
- **The execution skeleton** (`templates/checklists/execution-scratch.md`, read through `AAPP::Paths::template_path`): three sections, kept this small on purpose (guides, not forms):
  ```markdown
  ## Handoff State
  <!-- Current task, last verification run, next step. -->

  ## Micro-Tasks

  ## Findings & Edge Cases
  ```
- Mini plans (`fix-<n>.md`) take no protocol block and no scratchpad: mini by name and design.

### 🔄 Migration & Compatibility Strategy
- **Compatibility Mode**: `Clean Break` (Default); no kit code detects or migrates old blocks.
- **Existing Plans**:
  - When this plan lands, every plan in `.plans/current/` not in `⚡ In Development` has its protocol block emptied, in one plan commit, so refining starts lean at once.
  - Plans in `⚡ In Development` keep their block until `aapp plan done` empties it.
  - Plans already in `.plans/done/` are historical immutable records and remain untouched.

---

## 🔨 3. Implementation Steps & Execution Checklist

### Phase 1: Templates & Wiring
- [ ] Task 1.1: Author `templates/checklists/execution-invariants.md` (invariant 9 with the resume, handoff and never-cite rules; ending with the Project Rules item, §2.2), empty the protocol block of `templates/documents/plan-template.md` (markers and version kept) and remove its trailing review comment (§2.1).
- [ ] Task 1.2: `lib/AAPP/Runner/Init.pm` adds `scratch/` to `.plans/.gitignore`.
- [ ] Task 1.3: The scratchpad path accessor in `lib/AAPP/Paths.pm` (§2.5).

### Phase 2: Start, Done & Abort Lifecycle Wiring
- [ ] Task 2.1: Author `templates/checklists/execution-scratch.md` (§2.5) and write it into the scratch file at `start`, replacing the refine checklist (it becomes the execution note board); fill the invariants between the protocol markers in `lib/AAPP/Runner/Plan/Start.pm`, reading `checklists/execution-invariants.md` through `AAPP::Paths::template_path`.
- [ ] Task 2.2: Empty the protocol block and remove the scratchpad in `lib/AAPP/Runner/Plan/Done.pm` prior to moving to `done/`.
- [ ] Task 2.3: Remove the scratchpad in `lib/AAPP/Runner/Plan/Abort.pm`.

### Phase 3: Verification & Documentation
- [ ] Task 3.1: Rewrite the tests to the new design: start, done and abort in `t/verb/plan/start.t`, `t/verb/plan/done.t`, `t/verb/plan/abort.t` with their lines in `lib/docs/verbs/plan.md`; the accessor in `t/core/paths.t` (`lib/docs/core/paths.md`); every test file Q4's scan finds.
- [ ] Task 3.2: Update `MANUAL.md`: the execution invariants come from the kit at `start`; a project's own execution rules go in `.agents/PROJECT.MD`.
- [ ] Task 3.3: Empty the protocol block of every `.plans/current/` plan not in `⚡ In Development` (§Migration), one plan commit.
- [ ] Task 3.4: Run full test suite (`aapp test`) confirming zero regressions across lifecycle verbs.

---

## 💥 4. Blast Radius & System Boundaries

### 📂 Target Files (Modifications & Additions)
> **Rule for Execution Agent:** You are strictly confined to the files listed under `### 📂 Target Files`.
- [ ] `NEW FILE` -> `templates/checklists/execution-scratch.md` -> The execution skeleton written into the scratch file at `start`.
- [ ] `NEW FILE` -> `templates/checklists/execution-invariants.md` -> Canonical template for execution invariants, in the kit's template home.
- [ ] `templates/documents/plan-template.md` -> Empty protocol block, markers and version kept; the trailing review comment removed.
- [ ] `lib/AAPP/Runner/Init.pm` -> Add `scratch/` to `.plans/.gitignore`.
- [ ] `lib/AAPP/Paths.pm` -> The scratchpad path accessor.
- [ ] `lib/AAPP/Runner/Plan/Start.pm` -> Writes the execution skeleton into the scratch file and fills the invariants between the protocol markers at plan start.
- [ ] `lib/AAPP/Runner/Plan/Done.pm` -> Empties the protocol block before archiving to done/; removes the scratchpad.
- [ ] `lib/AAPP/Runner/Plan/Abort.pm` -> Removes the scratchpad.
- [ ] `lib/docs/verbs/plan.md` -> Test lines of the fill and the clearing at `start`, the emptying and scratchpad removal at `done`, the removal at `abort`.
- [ ] `lib/docs/core/paths.md` -> Test line of the accessor.
- [ ] `t/verb/plan/start.t` -> The fill.
- [ ] `t/verb/plan/done.t` -> The emptying and scratchpad removal.
- [ ] `t/verb/plan/abort.t` -> The scratchpad removal.
- [ ] `t/core/paths.t` -> The accessor.
- [ ] `MANUAL.md` -> Invariants from the kit; a project's execution rules in `.agents/PROJECT.MD`.

### 🛑 Out of Bounds (Do Not Touch)
- [ ] `.plans/done/*` -> Historical archived plans remain immutable.
- [ ] `lib/AAPP/JSON.pm` -> Core JSON parsing is locked.
- [ ] `.githooks/blast-radius-guard` -> Interceptor mechanics remain untouched.

---

## ❓ 5. Open Questions (Optional / Gate)
* [x] **Question 1 (Location)**: `templates/checklists/execution-invariants.md` in the kit, read in place (group P-173 §2, P-182); a project's own rules in `.agents/PROJECT.MD`.
* [x] **Question 2 (Upgrade Safety)**: no project copy, so nothing to overwrite or merge: a kit upgrade changes the standard invariants for every project; the project's rules in `PROJECT.MD` stay its own.
* [x] **Question 3 (`.plans/scratch/` guard & gitignore)**: Decided with developer (2026-11-15): in `P-152` scope via `lib/AAPP/Runner/Init.pm` adding `scratch/` to `.plans/.gitignore` (`.plans/` is already always-allowed in `lib/AAPP/Hooks/WriteGuard.pm`, so `.githooks/blast-radius-guard` remains untouched).
* [ ] **Question 4 (Test inventory, before freeze)**: scan `t/` for every test reading the plan template, the protocol block, start's or done's plan text, the scratch file, or `.plans/.gitignore`, and record the result as a test inventory (new, altered, checked and unchanged; tests per task), each file in Target Files. The general rule is P-174's check 3; this is its run for this plan's own blast radius.

---

## 📦 6. Change Log & Refinement History
* **2026-11-06:** Initial blueprint drafted per developer directive: JIT injection of execution invariants at `start` from `.agents/templates/execution-invariants.md`, non-destructive `*.new` drift handling, and automatic ADR stripping at `done`.
* **2026-11-15:** Added Invariant #9 (`Execution Scratchpad` at `.plans/scratch/<plan-id>.md` for micro-task checklists and mid-execution notes/findings) to §2.1, scratchpad cleanup at `done` to §2.4/§3, and `lib/AAPP/Runner/Init.pm` (`scratch/` in `.plans/.gitignore`) to `Task 1.2` and Target Files (Q3 resolved).
* **2026-11-15:** Protocol markers stay in the plan template (start fills, done empties); `.plans/current/` plans emptied on landing; scratchpad accessor and `abort` removal (§2.5); verb contracts and tests in targets; Q4 test scan before freeze; mini plans out.
* **2026-11-22:** The execution skeleton at `start` (`templates/checklists/execution-scratch.md`); invariant 9: read on resume, update `Handoff State` before yielding, never cite the scratch file.
* **2026-11-22:** The scratch file's two phases (§2.5: refine checklist until `start`, owned by P-174; cleared at `start`, removed at `done`/`abort`); contract lines in `lib/docs/verbs/plan.md`; Q4 as a test inventory.
* **2026-11-22:** Aligned with the template home (P-182): the invariants in the kit's `templates/checklists/`, read through the resolver; no seeding, no `.new` drift; a project's rules in `.agents/PROJECT.MD`.
* **2026-11-16:** Start's fill and done's emptying go through the protocol entry of P-163's `AAPP::Doc::Plan`; the template's trailing review comment removed.
