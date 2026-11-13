# 🗺️ Plan P-158: Smart Test Selection
* **Created:** 2026-11-13 | **Last Refined:** 2026-11-13
* **Target Issue / Milestone:** Post-`P-111` (Perl port of the kit)
* **Plan ID:** P-158
* **Changelog:** Added: Smart test selection engine (`--plan`, `--changed`, `--task`) using a pre-mapped file-to-test registry and plan/git change tracking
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
<!-- * **Blocked On:** #<num>        <- written by verbs: 'aapp issue hotfix' or 'aapp refine <id> blocked <num>' adds it; 'aapp issue close' removes it -->
<!-- * **Emergency Hotfixes:** #<num> <- append-only, written by 'aapp issue hotfix'; more than aapp.maxEmergencyHotfixes blocks the plan for good -->
<!-- * **Also Closes:** #<n>, #<m>  <- written by 'aapp refine <id> closes <num> [remove]': further issues this plan sorts; 'aapp done' closes them with the plan's commit -->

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
**Dependency:** Scheduled **after Group `P-111`** (`P111-perl-port-of-the-kit.md`) completes, so the kit and test suite (`t/core/*.t`, `t/verb/*.t`) are pure Perl without legacy bash-verb split paths.

A full `t/test-run` execution spawns a large number of child processes (Perl workers, `git`, `verb_call`/`lib_call` forks, and `AAPP::TestRepo` pool setup), making inner-loop verification slow during plan execution.

**Goal:** Build a smart test-selection engine in `AAPP::Tests` / `t/test-run` (and `aapp test`) that identifies the minimal set of `.t` files to run based on:
1. A **pre-mapped file-to-test registry** (`source_file -> [test_selectors]`) as the initial deterministic source of truth.
2. **Plan-level & task-level file tracking** from the active blueprint (`§4 Target Files`, approved amendments, and task-level new-file declarations).
3. **Git worktree/branch tracking** (staged, unstaged, and plan-branch commits).

---

## 2. Technical Blueprint

### 2.1 Pre-Mapped File-to-Test Registry
- Maintain an explicit, versioned mapping (e.g. `t/test-map.json` or `lib/AAPP/TestMap.pm`) from repository paths to `t/test-run` selectors (`core/<name>`, `verb/<name>`):
  - Direct test files (`t/<area>/<name>.t`) implicitly map to `<area>/<name>`.
  - Library modules (`lib/AAPP/*.pm`, `lib/AAPP/Runner/*.pm`), templates (`templates/*`), and hook modules (`lib/AAPP/Hooks/*.pm`) map to the `.t` files that exercise them.
  - Special tag `@all` (or `hub: true`) marks core hub files (e.g. `lib/AAPP/Constants.pm`, `lib/AAPP/Paths.pm`, `lib/AAPP/Tests.pm`) that trigger a full suite run.
- Provide a validation/audit subcommand (`t/test-run --check-map` or `aapp test check-map`) to detect unmapped source files or stale test selectors.

### 2.2 Change-Set Collection Modes
The engine resolves a deduplicated list of modified/added files from two complementary sources:
1. **Working Tree & Branch (`--changed`)**:
   - Unstaged + staged changes in the active checkout (`git diff --name-only`, `git diff --cached --name-only`).
   - Plan-branch commits since `Base` (`git diff --name-only <base>..HEAD` when in a plan worktree/branch).
2. **Plan & Amendment Tracking (`--plan <id>`)**:
   - Parse `§4 ### 📂 Target Files` from `.plans/current/P<num>-<slug>.md`.
   - Parse approved **amendment requests** (`### Amendments` on standalone plans, or `## 📋 Amendments Ledger` for the plan's member ID in group plans) so newly approved files are included automatically.
   - Union with `--changed` git files in the plan's worktree.
3. **Task-Level Selection (`--task <task-id>` or `--task`)**:
   - Tasks in `§3` that introduce **new files** pre-declare them at the task level (e.g. `[files: path/a, path/b]` or task-scoped target bullets) and register their test mappings in the pre-mapped list before implementation begins.
   - Running `t/test-run --task <id>` (or `t/test-run --changed` on the task's uncommitted diff) runs only the tests mapped to that task's files, enabling fast per-task verification.

### 2.3 Selection, Pool Pruning & Safety Rules
- **Resolution:** Map each collected file path through the pre-mapped registry, deduplicate `<area>/<name>` selectors, and pass only those selectors to `AAPP::Tests`—which naturally prunes `AAPP::TestRepo` pool/epoch setup to the union required by the selected tests.
- **Transparency (`--explain` / `--dry-run`):** Print each selected `.t` file and the exact source file / plan rule that triggered it.
- **Fail-Closed Fallbacks:**
  - If any modified file has **no entry** in the pre-mapped registry (and isn't docs-only), warn clearly and either include a configured fallback or require `--allow-unmapped` / fall back to `@all` (configurable).
  - `aapp done` / release gates continue to require a full test run.

### 🔄 Migration & Compatibility Strategy
- **Compatibility Mode**: `Clean Break` (Default)
- **Fallback Inventory**: `None (Clean Break)`

---

## 🔨 3. Implementation Steps & Execution Checklist

### Phase 1: Pre-Mapped Registry & Validation
- [ ] Task 1.1: Define the pre-mapped file-to-test schema (`t/test-map.json`) covering `lib/AAPP/**/*.pm`, `templates/**`, and `t/**/*.t`.
- [ ] Task 1.2: Implement `AAPP::TestMap` loader, path-to-selector resolver, and `--check-map` audit (detecting unmapped source files or missing `.t` selectors).

### Phase 2: Plan, Amendment & Git Change Collectors
- [ ] Task 2.1: Implement Git collector (`git diff` staged, unstaged, and `<base>..HEAD` commits).
- [ ] Task 2.2: Implement Plan & Amendment collector (parse `§4 Target Files`, approved amendments, and `§3` task-level new-file declarations).

### Phase 3: Runner Integration & Per-Task Workflow
- [ ] Task 3.1: Add `--changed`, `--plan <id>`, `--task <id>`, and `--explain` flags to `t/test-run` / `AAPP::Tests` and `AAPP::Runner::Test`.
- [ ] Task 3.2: Enforce unmapped-file / hub-file fallback behavior and verify `AAPP::TestRepo` pool pruning on subset runs.

### Phase 4: Verification & Documentation
- [ ] Task 4.1: Add unit/integration tests in `t/core/test_map.t` and run full `t/test-run`.
- [ ] Task 4.2: Update `MANUAL.md`, `CHEATSHEET.md`, `ARCHITECTURE.md`, and `.agents/CODEMAP.md` with smart test selection flags and `t/test-map.json` ownership.
- [ ] Task 4.3: Verify `CHANGELOG.md` updates and log any out-of-scope findings as issues.

---

## 💥 4. Blast Radius & System Boundaries

### 📂 Target Files (Modifications & Additions)
- [ ] `NEW FILE` -> `t/test-map.json` -> Pre-mapped file-to-test registry mapping kit files to `t/` selectors.
- [ ] `NEW FILE` -> `lib/AAPP/TestMap.pm` -> Registry loader, plan/amendment/git file collectors, and selector resolver.
- [ ] `lib/AAPP/Tests.pm` -> Integrate `--changed`, `--plan`, `--task`, `--explain`, and `--check-map` selectors.
- [ ] `lib/AAPP/Runner/Test.pm` -> Expose smart test selection options through `aapp test`.
- [ ] `t/test-run` -> Document and pass through new smart selection flags.
- [ ] `NEW FILE` -> `t/core/test_map.t` -> Tests for registry loading, amendment/task/git collection, and fallback rules.

### 🛑 Out of Bounds (Do Not Touch)
- [ ] `.githooks/` -> Hook enforcement logic is out of scope (Pair 5 self-protection).
- [ ] `lib/AAPP/TestRepo.pm` -> Pool/epoch internals remain unchanged; pruning happens via existing selector filtering.

---

## ❓ 5. Open Questions (Optional / Gate)
* [ ] **Question 1 (Unmapped File Policy):** When a modified code file is missing from `t/test-map.json`, should smart mode fall back to a full run by default, or fail closed and prompt to add it to `t/test-map.json`?
* [ ] **Question 2 (Task-Level Declaration Syntax):** Should task-level new files in `§3` use an inline tag (e.g. `[files: path/a, path/b]`) or a structured sub-bullet under the task?
* [ ] **Question 3 (Registry Format):** Prefer a standalone `t/test-map.json` file or a Perl module (`lib/AAPP/TestMapData.pm`)? (JSON is easy to inspect/edit; a Perl hash avoids JSON parsing overhead in `t/test-run`.)

---

## 📦 6. Change Log & Refinement History
*Tracks how the plan evolved across sessions.*
* **2026-11-13:** Plan initialized from `pickup.md`.
* **2026-11-13:** Refined blast radius and locked module boundaries.
<!-- An implementation review adds `## 🔍 7. Implementation Review` (findings, `aapp review flag`) and
     `## 🧩 8. Review Fixes` (the implementer's answers, `aapp review fix`) here, written on first use.
     Neither is written by hand; `aapp review check <id>` lists what is still open (exit 1), so a
     `pre-done` gate can refuse a plan with open findings or unticked fixes. -->

