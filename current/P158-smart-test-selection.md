# 🗺️ Plan P-158: Smart Test Selection
* **Created:** 2026-11-13 | **Last Refined:** 2026-11-13
* **Target Issue / Milestone:** Post-`P-111` (Perl port of the kit)
* **Plan ID:** P-158
* **Changelog:** Added: Smart test selection (`staged`, `changed`, `plan`) using a pre-mapped file-to-test registry, `use` cross-check, and plan/git tracking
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

**Goal:** Build a smart test-selection engine in `AAPP::Tests` / `t/test-run` (and `aapp test`) using the kit's bareword CLI grammar (no `--` flags) that identifies the minimal set of `.t` files to run based on:
1. A **pre-mapped file-to-test registry** (`source_file -> [test_selectors]`) covering modules, contracts (`lib/docs/core`, `lib/docs/verbs`), templates, and hooks, paired with a `use AAPP::...` static cross-check to prevent drift.
2. **Plan & amendment tracking** from the active blueprint (`§4 Target Files` and approved amendment requests).
3. **Git worktree/branch tracking** (`staged` for per-task `microcommits`, `changed` for working tree + branch commits).

---

## 2. Technical Blueprint

### 2.1 Pre-Mapped File-to-Test Registry & `use` Cross-Check
- Maintain an explicit, versioned mapping (e.g. `t/test-map.json` or `lib/AAPP/TestMapData.pm`) from repository paths to `t/test-run` selectors (`core/<name>`, `verb/<name>`):
  - Direct test files (`t/<area>/<name>.t`) implicitly map to `<area>/<name>`.
  - Library modules (`lib/AAPP/*.pm`, `lib/AAPP/Runner/*.pm`, `lib/AAPP/Hooks/*.pm`) and `templates/*` map to the `.t` files that exercise them.
  - **Contract files (`lib/docs/core/*`, `lib/docs/verbs/*`)** map to all tests derived from that contract, so any contract change automatically pulls in downstream tests.
  - Special tag `@all` marks core hub files (e.g. `lib/AAPP/Constants.pm`, `lib/AAPP/Paths.pm`, `lib/AAPP/Tests.pm`) that trigger a full suite run.
- **`check-map` audit (`t/test-run check-map`):**
  - Verifies every `.pm`, contract, and template file has a map entry and every mapped selector points to an existing `.t` file.
  - Cross-checks `use AAPP::...` / `require AAPP::...` imports in `lib/AAPP/**/*.pm` and `t/**/*.t` against the registry to flag missing transitive mappings (drift detection).

### 2.2 Change-Set Collection Modes (Bareword Grammar)
Selectors follow `t/test-run`'s bareword modifier/selector style (no `--` flags):
1. **`staged`** (per-task `microcommits` inner loop):
   - Reads `git diff --cached --name-only` (including newly staged files).
   - Runs only the tests mapped to staged files—giving exact per-task scoping without extra `§3` task-tag syntax.
2. **`changed`** (working tree + branch):
   - Reads unstaged + staged changes (`git diff --name-only`, `git diff --cached --name-only`) plus plan-branch commits since `Base` (`git diff --name-only <base>..HEAD`).
3. **`plan [<id>]`** (full plan blast radius):
   - Parses `§4 ### 📂 Target Files` from `.plans/current/P<num>-<slug>.md`.
   - Parses approved **amendment requests** (`### Amendments` on standalone plans, or `## 📋 Amendments Ledger` for the plan's member ID in group plans) so newly approved files are included automatically.
   - Unions with `changed` git files in the plan's worktree.
4. **`explain <selector>`** (dry-run):
   - Prints each selected `.t` file and the exact modified/staged/plan file that triggered it.

### 2.3 Traditional vs. Smart Switch (Kit-Repo Local)
Because `t/test-run` tests the kit itself (not shipped to adopter repos), the mode switch is scoped to this repository:
- **Repo-local config (`git config aapp.testSelection`):** `traditional` (default) | `smart` (same local pattern as `aapp.testMode` and `aapp.testWorkers`).
  - `traditional`: `t/test-run` runs the full suite (or manual selectors with the existing "non-core runs all `core`" rule).
  - `smart`: `t/test-run` without manual selectors defaults to smart selection (`changed`), bypasses automatic `core` escalation, and enforces the fail-closed map check.
- **CLI bareword overrides:** `smart` (or `staged` / `changed` / `plan [<id>]`) runs smart mode regardless of config; `full` forces a traditional full run regardless of config (used by `aapp done`, CI, or manual verification).

### 2.4 Selection, Core Isolation & Fail-Closed Rules
- **No `core` escalation in smart mode:** Unlike manual selectors, `staged`, `changed`, and `plan` run **only** the mapped `.t` files (`core/` or `verb/`), bypassing the default "any non-core selection runs all `core` tests" rule.
- **Pool pruning:** `AAPP::Tests` builds only the `AAPP::TestRepo` epochs/pools required by the selected `.t` files.
- **Fail-closed on unmapped or missing tests:**
  - If any staged/modified `.pm`, contract, or code file has **no entry** in the registry—or if a mapped `.t` file does not exist on disk—`t/test-run` **exits with a failure** and names the exact unmapped/missing file(s) so drift and untested new modules are caught immediately.
  - Non-code docs outside `lib/docs/` (e.g. `README.md`, `CHANGELOG.md`, `.plans/*`) are ignored by the code-coverage requirement.
  - `aapp done` / release gates continue to require a full test run.

### 🔄 Migration & Compatibility Strategy
- **Compatibility Mode**: `Clean Break` (Default)
- **Fallback Inventory**: `None (Clean Break)`

---

## 🔨 3. Implementation Steps & Execution Checklist

### Phase 1: Pre-Mapped Registry & `use` Cross-Check
- [ ] Task 1.1: Define the pre-mapped file-to-test registry covering `lib/AAPP/**/*.pm`, `lib/docs/**`, `templates/**`, and `t/**/*.t`.
- [ ] Task 1.2: Implement `AAPP::TestMap` loader, path-to-selector resolver, and `check-map` audit (unmapped files, stale selectors, and `use AAPP::...` import cross-check).

### Phase 2: Plan, Amendment & Git Change Collectors
- [ ] Task 2.1: Implement Git collectors for `staged` (`git diff --cached --name-only`) and `changed` (unstaged, staged, and `<base>..HEAD` commits).
- [ ] Task 2.2: Implement Plan & Amendment collector for `plan [<id>]` (`§4 Target Files` + approved amendments).

### Phase 3: Runner Integration & Fail-Closed Enforcement
- [ ] Task 3.1: Add repo-local `aapp.testSelection` (`traditional` | `smart`) switch and bareword `smart`, `full`, `staged`, `changed`, `plan [<id>]`, `explain`, and `check-map` tokens to `t/test-run` / `AAPP::Tests`, bypassing automatic `core` escalation in smart mode.
- [ ] Task 3.2: Enforce fail-closed exit on unmapped code/contract files or missing `.t` targets, naming the offending file(s), and verify `AAPP::TestRepo` pool pruning on subset runs.

### Phase 4: Verification & Documentation
- [ ] Task 4.1: Add unit/integration tests in `t/core/test_map.t` and run full `t/test-run`.
- [ ] Task 4.2: Update `MANUAL.md`, `CHEATSHEET.md`, `ARCHITECTURE.md`, and `.agents/CODEMAP.md` with smart test selection barewords and registry ownership.
- [ ] Task 4.3: Verify `CHANGELOG.md` updates and log any out-of-scope findings as issues.

---

## 💥 4. Blast Radius & System Boundaries

### 📂 Target Files (Modifications & Additions)
- [ ] `NEW FILE` -> `t/test-map.json` -> Pre-mapped file-to-test registry mapping kit files and contracts to `t/` selectors.
- [ ] `NEW FILE` -> `lib/AAPP/TestMap.pm` -> Registry loader, `use AAPP::...` cross-check, `staged`/`changed`/`plan` collectors, and resolver.
- [ ] `lib/AAPP/Tests.pm` -> Integrate `staged`, `changed`, `plan`, `explain`, and `check-map` barewords and disable `core` escalation in smart mode.
- [ ] `lib/AAPP/Runner/Test.pm` -> Expose smart test selection barewords through `aapp test`.
- [ ] `t/test-run` -> Document and pass through new bareword selectors.
- [ ] `NEW FILE` -> `t/core/test_map.t` -> Tests for registry loading, `use` cross-check, `staged`/`changed`/`plan` collection, and fail-closed unmapped exits.

### 🛑 Out of Bounds (Do Not Touch)
- [ ] `.githooks/` -> Hook enforcement logic is out of scope (Pair 5 self-protection).
- [ ] `lib/AAPP/TestRepo.pm` -> Pool/epoch internals remain unchanged; pruning happens via existing selector filtering.

---

## ❓ 5. Open Questions (Optional / Gate)
* [ ] **Question 1 (Registry Format):** Prefer a standalone `t/test-map.json` file or a Perl module (`lib/AAPP/TestMapData.pm`)? (JSON is easy to inspect/edit; a Perl hash avoids JSON parsing overhead in `t/test-run`.)

---

## 📦 6. Change Log & Refinement History
*Tracks how the plan evolved across sessions.*
* **2026-11-13:** Plan initialized from `pickup.md`.
* **2026-11-13:** Refined blast radius and locked module boundaries.
<!-- An implementation review adds `## 🔍 7. Implementation Review` (findings, `aapp review flag`) and
     `## 🧩 8. Review Fixes` (the implementer's answers, `aapp review fix`) here, written on first use.
     Neither is written by hand; `aapp review check <id>` lists what is still open (exit 1), so a
     `pre-done` gate can refuse a plan with open findings or unticked fixes. -->

