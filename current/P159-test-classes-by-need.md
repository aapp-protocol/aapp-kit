# 🗺️ Plan P-159: Test Classes By Need
* **Created:** 2026-11-13 | **Last Refined:** 2026-11-13
* **Target Issue / Milestone:** After `P-134` (Group `P-111`, Perl port of the kit); before `P-158`
* **Plan ID:** P-159
* **Changelog:** Changed: Kit tests sorted by what they need (text, git state, commit, git, plugin), each class run in its own environment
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
- **Cost:** a full Perl run takes 214 s wall, 379 s CPU, 45.6k processes (P-134 §6). Most of it is commits: each runs three hook wrappers, three Perl hooks and several git questions.
- **Need:** `.plans/pickup/test-condensing/git-vs-text.md` classes all 983 contract tests by what the behaviour needs:

  | Class | Tests |
  | :--- | ---: |
  | TEXT: files, output, exit, config | 512 |
  | TEXT + git state: one prepared state, no commit | 82 |
  | COMMIT: commit incidental, its event says enough | 66 |
  | GIT: git machinery is the subject | 214 |
  | PLUGIN: handler or child process | 109 |

- **Goal:** every test runs in the cheapest environment its behaviour needs. Its path shows its class; the engine enforces it.
- **Order:** P-134 finishes the port first (every test in Perl), then this plan sorts. `P-158` (smart selection) maps source files to these test files, so it comes after.

---

## 2. Technical Blueprint

### 2.1 Layout: main file and class folders
```
t/verb/plan/done.t           main file: declares the tests and where each lives
t/verb/plan/text/done.t      TEXT
t/verb/plan/state/done.t     TEXT + git state
t/verb/plan/commit/done.t    COMMIT
t/verb/plan/git/done.t       GIT
t/verb/plan/plugin/done.t    PLUGIN
```
- The same for `t/core/`. A file has only the class folders it needs.

### 2.2 The main file decides
```perl
our %TESTS = (
    refuses_unfrozen => 'text',
    branch_reachable => 'state',
    archive_commit   => 'commit',
    squash_lands     => 'git',
    gate_runs        => 'plugin',
);
```
- It declares every test by name and its class folder; it runs nothing itself.
- The engine reads it, loads each class file in its own process with that class's environment, in parallel, and calls only declared names.
- Fails closed: a declared name missing from its class file, or a test in a class file the main file does not declare.
- Contracts (`lib/docs/verbs/*.md`, `lib/docs/core/*.md`) keep pointing at the main file and the test name. Moving a test to another class changes the main file, not the contract.

### 2.3 Class environments
- **text:** a plain directory with fixture files; no repository, and a git call fails the test.
- **state:** one prepared repository built once, read-only; a commit fails the test.
- **commit:** a prepared repository with hooks off; the check reads the `commits` event (subject, paths, SHA).
- **git:** the full cycle with hooks; checks share a few parallel lifecycle chains instead of one action per case.
- **plugin:** the handler environment (gates, providers, trackers, the test runner).

### 2.4 Moves
- The report is the move list; it is refreshed against the finished port first.
- Core TEXT checks tested through real commits today (pre-commit and write-guard decisions, `ai_attribution` message rules) call the decision function with a staged-path list or a message.

### 2.5 Cross-check with P-158
- P-158's registry maps source files to test selectors; selectors name main files (and maybe a class).
- P-158's pool pruning follows from the classes: only `state`, `commit` and `git` need `AAPP::TestRepo` pools.
- One map, reused: the main files' `%TESTS` and P-158's registry must not duplicate each other.

### 🔄 Migration & Compatibility Strategy
- **Compatibility Mode**: `Clean Break` (Default)
- **Fallback Inventory**: `None (Clean Break)`

---

## 🔨 3. Implementation Steps & Execution Checklist
*Phased progression checklist. Mark tasks completed (`[x]`) as you progress so any interrupted or resumed session knows exactly where to pick up.*

### Phase 0: Cross-check
- [ ] Task 0.1: Refresh `git-vs-text.md` against the finished P-134 port (every test line, its class).
- [ ] Task 0.2: Cross-check this plan against `P-158` (map ownership, selector syntax, pool pruning); settle the order.

### Phase 1: Engine
- [ ] Task 1.1: Main-file `%TESTS` reading, class-file loading, the fail-closed name checks.
- [ ] Task 1.2: The five class environments and their enforcement (no git in `text`, no commit in `state`, hooks off in `commit`).
- [ ] Task 1.3: `lib/docs/core/test_engine.md` contract and `t/core/test_engine.t` checks.

### Phase 2: Moves
- [ ] Task 2.1: Core tests.
- [ ] Task 2.2: Verbs ported before P-134 (status, help, pause, pickup, review, restore).
- [ ] Task 2.3: P-134's lifecycle verbs; the `git` class keeps only the shared chains.

### Phase 3: Verification & Documentation
- [ ] Task 3.1: Full run; measure against P-134's baseline (wall, CPU, processes) and record per class.
- [ ] Task 3.2: Update user-facing documentation per `.agents/PROJECT.MD` (`MANUAL.md`, `README.md`, or `docs/`) if CLI verbs, configuration, or workflows were introduced or changed.
- [ ] Task 3.3: Update `ARCHITECTURE.md` and `.agents/CODEMAP.md` if new modules, commands, or interface contracts were introduced.
- [ ] Task 3.4: Verify `CHANGELOG.md` updates and run syntax/build checks.
- [ ] Task 3.5: Log every finding outside the Target Files as an issue (`aapp issue log`); none stays in chat only.

---

## 💥 4. Blast Radius & System Boundaries
*Defines exactly what files may be modified or created. Serves as a strict boundary wall for execution.*

### 📂 Target Files (Modifications & Additions)
> **Rule for Execution Agent:** You are strictly forbidden from modifying any files outside of this explicit list without prior human approval.
>
> **Authoring rule:** the **first** `backticked path` on a line is the target. Everything after it is prose — the pre-commit hook ignores it, so naming another file in a description does *not* grant access to it. To add a second file, give it its own line. (`NEW FILE` and similar markers are skipped, so the path after them is used.)
- [ ] `lib/AAPP/Tests.pm` -> Main-file reading, class environments, enforcement.
- [ ] `lib/AAPP/TestRepo.pm` -> One prepared state for `state` and `commit`; pools only for classes that need them.
- [ ] `lib/docs/core/test_engine.md` -> Class layout and main-file contract.
- [ ] `t/core/test_engine.t` -> Engine checks for the above.
- [ ] `t/core/` -> Core tests split into main files and class files (per-file list settled in Task 0.1).
- [ ] `t/verb/` -> Verb tests split the same way; `t/actions/` trimmed to the shared chains.
- [ ] `lib/docs/core/` -> Contract test lines repointed where a test is renamed.
- [ ] `lib/docs/verbs/` -> The same.
- [ ] `ARCHITECTURE.md` -> Test layout.
- [ ] `.agents/CODEMAP.md` -> Test layout.

### 🛑 Out of Bounds (Do Not Touch)
- [ ] `.githooks/` -> Hook cost is a separate concern; this plan only stops running hooks where they are not under test.

---

## ❓ 5. Open Questions (Optional / Gate)
*Use this section ONLY for genuine, unresolved decisions requiring human input. If the design is fully determined, write `*(None — design is fully specified)*`.*
*Do NOT populate with already-decided choices or answer questions yourself.*
* [ ] **Question 1 (Commit class):** its own `commit/` folder, or `git/` with a hooks-off switch? (Leaning: own folder; its environment differs.)
* [ ] **Question 2 (Folder names):** `text`, `state`, `commit`, `git`, `plugin`?
* [ ] **Question 3 (Map ownership):** do the main files' `%TESTS` and P-158's registry stay separate, or does one feed the other?
* [ ] **Question 4 (No-git enforcement in `text`):** a `PATH` without git, an invalid `GIT_DIR`, or a guard in the engine's git helpers?

---

## 📦 6. Change Log & Refinement History
*Tracks how the plan evolved across sessions.*
* **2026-11-13:** Drafted: test classes, main file, class environments, cross-check with P-158.
<!-- An implementation review adds `## 🔍 7. Implementation Review` (findings, `aapp review flag`) and
     `## 🧩 8. Review Fixes` (the implementer's answers, `aapp review fix`) here, written on first use.
     Neither is written by hand; `aapp review check <id>` lists what is still open (exit 1), so a
     `pre-done` gate can refuse a plan with open findings or unticked fixes. -->

