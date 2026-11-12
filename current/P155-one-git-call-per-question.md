# 🗺️ Plan P-155: One Git Call Per Question
* **Created:** 2026-11-12 | **Last Refined:** 2026-11-12
* **Target Issue / Milestone:** none
* **Also Closes:** #209
* **Plan ID:** P-155
* **Changelog:** Changed: the kit's commands and hooks ask git once per question: settings from the config cache, paths derived from the repository's directories, branches, staged files and file states in one call each; plans commits decorate in Perl
* **Commit Mode:** microcommits
* **Changelog Mode:** plan
<!-- The plan's single CHANGELOG.md entry: `<Added|Changed|Fixed>: <one line>`. `aapp draft` pre-fills it
     from the title; reword it and pick the section while refining. `aapp commit` writes it into
     CHANGELOG.md on the plan's first code commit; `aapp freeze` refuses a missing or malformed field. -->
* **Status:** ⚡ In Development
* **Base:** `e73cb7d` (feature/perl-port-of-the-kit)
* **Worktree:** .workspace/P155 (plan/P155-one-git-call-per-question)
* **Group:** P-111
* **Commits:** `b7c74c6` (plan/P155-one-git-call-per-question), `8ac3454` (plan/P155-one-git-call-per-question), `5c2630e` (plan/P155-one-git-call-per-question), `623ebd9` (plan/P155-one-git-call-per-question), `142c7b7` (plan/P155-one-git-call-per-question), `4199c8e` (plan/P155-one-git-call-per-question), `881f6a5` (plan/P155-one-git-call-per-question)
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
A member of group P-111. The group exists to cut process starts (P-111 §1). The ports copied bash's logic closely, and with it bash's habit of asking git for each fact where it is needed: one `git config --get` per key, one `show-ref` per ref name, one `rev-parse` per path. A traced core test run (2026-11-12, 387 tests) started 30.1k processes; 19.4k were git, 15.1k of those from kit Perl code, and about 9k of these asked something already known in the process or answerable in one call. This plan removes them, in the kit's code, so every `aapp` command and every commit gets cheaper, not only the tests.

The findings are rows F23–F33 of `.plans/pickup/perl-port-findings.md` (owner P-155), with their call sites and counts. It runs before P-134, so P-134's measurements start from the lean kit.

---

## 2. Technical Blueprint
1. **Rules (one per kind of fact):**
   - **Fixed for the process** (top level, git dir, common dir, primary root): `AAPP::Paths::resolve`, once per process, as today.
   - **Settings:** `AAPP::Config` (`get`, `get_all`, `keys_with_prefix`), loaded once from one `git config --list`; `Config::set` keeps the cache current. No module runs `git config --get` itself. The id counters (`aapp.issueId`, `aapp.planId`) keep reading fresh under their lock (F20).
   - **Paths git can be asked for but need not be:** derived from `resolve`: a worktree's active-plan buffer is `<git_dir>/aapp_active_plan`; another worktree's git dir is read from its `.git` file; `info/exclude` is `<common_dir>/info/exclude`. One accessor each, in `AAPP::Paths`.
   - **Facts that can change in a process** (branches, refs, worktrees, file states): asked when needed, but once per question with every name in one call: `for-each-ref` over all candidate refs, `rev-parse` with all its arguments, `status --porcelain -- <all files>`, one `diff --cached` naming all paths, staged contents through one `git cat-file --batch`. A command that changes them asks again after the change; nothing caches them across it.
2. **One accessor per question (one implementation, reused):**
   - `AAPP::Paths`: `buffer_path([$worktree])`, `git_dir_of($worktree)`, `exclude_path()`, and `current_branch()` (the branch read by `resolve`'s one `rev-parse`, which adds `--abbrev-ref HEAD`; `current_branch(fresh)` asks again after a checkout).
   - `AAPP::State::branch_ref` and a `refs_present(@refs)` beside it: one `for-each-ref` answers which of several refs exist. Every `show-ref --verify` site uses them.
   - `AAPP::Config`: `remote_url($name)` and `remotes()` from the cached `remote.<name>.url` keys, replacing `git remote` and `git remote get-url`.
   - `worktree list --porcelain`: one reader (`AAPP::State`), which `AAPP::Plan` reuses.
3. **Sites (F23–F33):**
   - **F23 settings:** `Init.pm` (`_git_config`, its double read per seeded key, `sync_mode`, `core.hooksPath`, `aapp.allowPath`), `HookDispatcher.pm` (`aapp.hook.<event>`), `Note.pm`, `Attribution.pm` (its three `--worktree` keys in one `config --worktree --get-regexp`, since `Config` merges the levels), `Adoption.pm`, `Release.pm` (`tag.gpgSign`), `State.pm:2306`.
   - **F24 ref existence:** `PreCommit.pm` dev-branch search (3 names × 3 refs → one call), `Init.pm` (dual-branch report, kit branch mount), `State.pm`, `Release.pm::_ref_exists`, `Plan.pm`'s helper.
   - **F25 pre-commit content:** staged files through one `cat-file --batch`; the changelog diffs (`CHANGELOG.md`, `.plans/CHANGELOG.md`, the `.plans` fallback) in one call per worktree.
   - **F26 buffer path:** `PreCommit.pm`, `State.pm::_buffer_path`, `WriteGuard.pm`, `Plan.pm::buffer_of` → `Paths::buffer_path`.
   - **F27 current branch:** `PreCommit.pm`, `HookDispatcher.pm::build_event_envelope`, `Init.pm`, `Adoption.pm`, `Release.pm`, `Sync.pm` → `Paths::current_branch`.
   - **F28 remotes:** `HookDispatcher.pm::_envelope_remote` (once per event), `Adoption.pm`, `Init.pm` → `Config::remote_url`/`remotes`.
   - **F29 init plumbing:** `_commit_worktree` in two calls (`add`, `commit`; "nothing to commit" is an answer); the `--orphan` probe once per process; git dir, common dir and `info/exclude` from `resolve`.
   - **F30 write guard:** a target inside the current repository needs no git; otherwise one `rev-parse --git-common-dir --show-toplevel`.
   - **F31 worktree list:** `State.pm::held_plans`, `Plan.pm` (two readers) → the one reader.
   - **F32 adoption:** `status --porcelain` once for the four files.
   - **F33 plans commit:** `CommitEngine::decorate_message` uses `AAPP::Attribution`, not `bash -c` with `attribution.sh`.
   - **#209:** `CommitMsg.pm` strips comments in Perl (`core.commentChar` from `Config`), no `git stripspace` through `sh`.
4. **Budget tests:** `t/core/git_calls.t` runs each hook and `init` with a `git` shim first on `PATH` that counts its starts, and checks a ceiling per run: `pre-commit`, `commit-msg`, `post-commit`, the write guard, `init`. A ceiling is the measured count after this plan, so a new needless call fails a test. Contract: `lib/docs/core/git_calls.md`.
5. **Measured:** the core run and each file, wall, CPU, processes and git starts, before and after, in §6, against P-134's baseline (§6 there).
6. **Settings in tests without git:**
   - `AAPP::Config::override(%pairs)` sets values in the loaded cache only: no `git config`, no write. The one entry point for this; tests never touch `%config`.
   - `perl_call` (so `lib_call` and `verb_call`) takes `config => { key => value, … }` beside `env`, and applies it with `override` in the forked child before the function runs. The change ends with the child: the test process and `.git/config` never see it, so nothing is reset.
   - Only the in-process call sees it. A setting a hook or a child `git`/`aapp` process must read, or one a later action keeps, is still written with `git config`. The id counters cannot be overridden (they read fresh, F20).
   - Tests written from now on use it; existing `git config` writes in tests are not swept here.
7. **Not in scope:** the bash hook wrappers (`.githooks/pre-commit`, `commit-msg`, `post-commit`) and `lib/*.sh` (P-122); `init`'s seeded `git config` writes (one per absent key; writing `.git/config` directly is not the kit's job); the rest of the test code (`TestRepo.pm`, the fixtures and `enable_log`).

### 🔄 Migration & Compatibility Strategy
- **Compatibility Mode**: `Clean Break` (Default)
- **Fallback Inventory**: `None (Clean Break)`

---

## 🔨 3. Implementation Steps & Execution Checklist
*Phased progression checklist. Mark tasks completed (`[x]`) as you progress so any interrupted or resumed session knows exactly where to pick up.*

### Phase 0: Baseline
- [x] Task 0.1: Trace a core run (git starts per call site, as F23–F33 were found) and measure wall, CPU and processes; record in §6.

### Phase 1: Accessors
- [x] Task 1.1: `AAPP::Paths` (`buffer_path`, `git_dir_of`, `exclude_path`, `current_branch`), `AAPP::Config` (`remote_url`, `remotes`, `override`), `perl_call`'s `config` option (§2.6), `AAPP::State` (`refs_present`, the one worktree reader), with their contract lines and tests (§2.2).

### Phase 2: Sites
- [x] Task 2.1: The hooks: F24–F27, F30 and #209 in `PreCommit.pm`, `WriteGuard.pm`, `CommitMsg.pm`, `HookDispatcher.pm`.
- [x] Task 2.2: `init` and settings: F23, F29 in `Init.pm`, `Note.pm`, `Attribution.pm`, `Release.pm`, `State.pm`.
- [x] Task 2.3: The rest: F28, F31–F33 in `Adoption.pm`, `Plan.pm`, `Sync.pm`, `CommitEngine.pm`.

### Phase 3: Verification
- [x] Task 3.1: `t/core/git_calls.t` with its ceilings and `lib/docs/core/git_calls.md` (§2.4).
- [x] Task 3.2: `t/test-run strict quiet` and `./aapp test strict quiet` green; the trace and measurements repeated and compared in §6; F23–F33 marked done in the findings list.
- [x] Task 3.3: Section request for P-111's `## Architecture & Codemap` naming the new accessors (§2.2).
- [x] Task 3.4: Log every finding outside the Target Files as an issue (`aapp issue log`); none stays in chat only.

---

## 💥 4. Blast Radius & System Boundaries
*Defines exactly what files may be modified or created. Serves as a strict boundary wall for execution.*

### 📂 Target Files (Modifications & Additions)
> **Rule for Execution Agent:** You are strictly forbidden from modifying any files outside of this explicit list without prior human approval.
>
> **Authoring rule:** the **first** `backticked path` on a line is the target. Everything after it is prose — the pre-commit hook ignores it, so naming another file in a description does *not* grant access to it. To add a second file, give it its own line. (`NEW FILE` and similar markers are skipped, so the path after them is used.)
*Every file is named on its own line, no patterns (#194).*
- [ ] `lib/AAPP/Paths.pm` -> `buffer_path`, `git_dir_of`, `exclude_path`, `current_branch`; `resolve` reads the branch in its one `rev-parse`.
- [ ] `lib/AAPP/Config.pm` -> `remote_url`, `remotes`, `override`.
- [ ] `lib/AAPP/Tests.pm` -> `perl_call`'s `config` option (§2.6).
- [ ] `lib/docs/core/test_engine.md` -> Its line.
- [ ] `t/core/test_engine.t` -> Its test.
- [ ] `lib/AAPP/State.pm` -> `refs_present`, the one worktree reader; its own sites (F23, F24, F26, F31).
- [ ] `lib/AAPP/Plan.pm` -> F24, F26, F31.
- [ ] `lib/AAPP/Hooks/PreCommit.pm` -> F24–F27.
- [ ] `lib/AAPP/Hooks/WriteGuard.pm` -> F26, F30.
- [ ] `lib/AAPP/Hooks/CommitMsg.pm` -> #209.
- [ ] `lib/AAPP/HookDispatcher.pm` -> F23, F27, F28.
- [ ] `lib/AAPP/Runner/Init.pm` -> F23, F24, F27–F29.
- [ ] `lib/AAPP/Adoption.pm` -> F23, F27, F28, F32.
- [ ] `lib/AAPP/Runner/Note.pm` -> F23.
- [ ] `lib/AAPP/Attribution.pm` -> F23.
- [ ] `lib/AAPP/Runner/Release.pm` -> F23, F24, F27.
- [ ] `lib/AAPP/Sync.pm` -> F27.
- [ ] `lib/AAPP/CommitEngine.pm` -> F33.
- [ ] `NEW FILE` -> `t/core/git_calls.t` -> The ceilings per hook and `init` (§2.4).
- [ ] `NEW FILE` -> `lib/docs/core/git_calls.md` -> Their contract lines.
- [ ] `lib/docs/core/config.md` -> Lines for `remote_url`, `remotes`, `override`.
- [ ] `t/core/config.t` -> Their tests.
- [ ] `NEW FILE` -> `lib/docs/core/paths.md` -> Contract lines for the `AAPP::Paths` and `AAPP::State` accessors (§2.2).
- [ ] `NEW FILE` -> `t/core/paths.t` -> Their tests.

### 🛑 Out of Bounds (Do Not Touch)
- [ ] `.githooks/pre-commit` -> Bash wrapper; goes with P-122.
- [ ] `.githooks/commit-msg` -> Bash wrapper; goes with P-122.
- [ ] `.githooks/post-commit` -> Bash wrapper; goes with P-122.
- [ ] `lib/AAPP/TestRepo.pm` -> Test repository builder: not changed here.

### Amendments
- **DEV-1** 2026-11-12 · `lib/AAPP/Paths.pm` · §2.2 current_branch: read from the worktree's HEAD file (branch_of for any worktree), not added to resolve's rev-parse: --abbrev-ref HEAD fails on an unborn branch and would empty resolve; always current, so no 'fresh'
- **DEV-2** 2026-11-12 · `lib/AAPP/Config.pm` · §2.1/§2.2 settings: AAPP::Config also gets git_get/git_get_all (git's layer, no main.conf) for init's seeding, notes.*, core.* and aapp.hook.*, and add (git config --add keeping the cache current)
- **DEV-3** 2026-11-12 · `lib/AAPP/Runner/Note.pm` · #209: one Perl stripspace (AAPP::Runner::Note::stripspace_bytes, strip_hash_bytes), byte-identical to git's; the commit-msg hook and ai note's strip_hash use it, so ai note's own git stripspace goes too
- **DEV-4** 2026-11-12 · `lib/AAPP/State.pm` · §2.2/§2.3: State::ref_exists (refs_present for one ref) for single show-ref sites; Paths::git_show_many is the one cat-file --batch reader; .plans' changelog check reads git diff HEAD (staged and unstaged) in one call
- **DEV-5** 2026-11-12 · `t/core/git_calls.t` · §2.4: git_calls.t checks how a run asks git, not a ceiling: no question an accessor answers, no read-only question twice, no call per file; a new feature may add calls (user's choice); it caught adoption's repeated init-files status, now asked once per sync

---

## ❓ 5. Open Questions (Optional / Gate)
* [x] **Question 1:** The contracts of the new accessors: `plan_resolver.md`/`.t` (the core file closest to paths and refs), or a contract of their own (`paths.md`, `t/core/paths.t`)?
  * **Answer:** Their own: `lib/docs/core/paths.md` and `t/core/paths.t`; `plan_resolver` stays about plan ids.

---

## 📦 6. Change Log & Refinement History
* **2026-11-12:** Plan frozen and activated into ⚡ In Development via freeze-start.
*Tracks how the plan evolved across sessions.*
* **2026-11-12:** Drafted from a traced core run: F23–F33 and #209, one accessor per question, ceilings per hook.
* **2026-11-12:** Settings in tests without git: `Config::override` and `perl_call`'s `config` option (§2.6).
* **2026-11-12:** Question 1 answered: the accessors' contract in `paths.md` and `t/core/paths.t`.
* **Baseline (before, `e73cb7d`):** core run 387 tests, 24.3 s wall, 137.3 s CPU, 30.2k processes; git starts 15.9k (shim on `PATH`): `config` 5.4k (775 `--list`, the rest one key each), `rev-parse` 3.7k, `show-ref` 1.7k, `add` 722, `worktree` 600, `remote` 593, `commit` 541, `diff` 499, `status` 296. Slowest files: `integrate` 23.5 s, `install` 20.6 s, `pre-commit` 15.7 s, `event_telemetry` 11.1 s, `hooks` 10.2 s.
* **After (`git_calls.t` included):** core run 401 tests, 22.5 s wall, 119.6 s CPU, 21.6k processes (−29%); git starts 9.0k (−43%): `config` 2.4k (792 `--list`, the rest `init`'s seeded writes and the tests' own), `rev-parse` 2.1k, `add` 731, `commit` 636, `for-each-ref` 596, `worktree` 520, `diff` 343, `status` 292, `show-ref` none. Per run: pre-commit 5 git starts (about 15 before), commit-msg 2, post-commit 1, write guard 1, `init` 42 (19 of them seeded writes). Slowest files: `integrate` 21.6 s, `install` 16.6 s, `pre-commit` 12.2 s, `event_telemetry` 9.9 s, `hooks` 9.4 s. Sites outside the Target Files: #229.
<!-- An implementation review adds `## 🔍 7. Implementation Review` (findings, `aapp review flag`) and
     `## 🧩 8. Review Fixes` (the implementer's answers, `aapp review fix`) here, written on first use.
     Neither is written by hand; `aapp review check <id>` lists what is still open (exit 1), so a
     `pre-done` gate can refuse a plan with open findings or unticked fixes. -->

