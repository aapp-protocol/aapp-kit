# 🗺️ Plan P-164: In Process Kit Hooks
* **Created:** 2026-11-16 | **Last Refined:** 2026-11-16
* **Target Issue / Milestone:** #[Issue ID or Milestone] *(`aapp draft <slug> issue <num>` writes the issue ID here and links this plan in the issue's `Target Plan / Fix` cell — the issue stays open until the fix ships)*
* **Plan ID:** P-164
* **Changelog:** Changed: the kit's own commits run its git hooks in-process, without starting a Perl process per hook
* **Commit Mode:** microcommits
* **Changelog Mode:** plan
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
Every commit the kit makes (`aapp commit`, `plan commit`, the lifecycle verbs, `issue`, `release`, the plans worktree's `plans_commit`) goes through `AAPP::Git::Index::commit` with hooks on. Git then starts each hook as a bash wrapper (`templates/pre-commit`, `commit-msg`, `post-commit`, `post-rewrite`) that starts a fresh Perl process (`aapp-pre-commit`, …), and each process compiles the kit again: about 0.12 s (PreCommit) + 0.05 s (CommitMsg) + 0.06 s (PostCommit) per commit, before any work.

Measured on `t/verb/plan/abort.t` (strace, 56 s wall): 3,596 processes, of them 93 commits × 3 hook chains (bash + Perl each) and 106 `git maintenance` runs. P-125 §2.1a (`commit_with_hooks`) removed this for commits a test makes directly; commits made inside a verb were never in scope, so the suite and every real `aapp` commit still pay it.

Goal: the kit's own commits run its hooks as Perl calls in a fork of the running process (no exec, no compile), with the same refusals, messages, output and events as git's run of the same hooks. A commit in a repository whose hooks are not the kit's unchanged wrappers keeps git's hooks exactly as today. Commits a person makes with `git commit` are untouched.

---

## 2. Technical Blueprint

### 2.1 One entry: `AAPP::HookCommit::commit`
- New module `lib/AAPP/HookCommit.pm`, kit layer (it knows the kit's hooks; `AAPP::Git` stays the git layer and learns nothing of them). `commit($message, $opt)` takes and returns what `AAPP::Git::Index::commit` does (`paths`, `amend`, `show`, `env`, `sign`, `nothing_ok`, `id`, `short`, `dir`; `($rc, $sha)`; refusals into `AAPP::Git::last_error`).
- Every kit caller that commits with hooks on calls it: `AAPP::CommitEngine::plans_commit`, `AAPP::Runner::Commit` (both commits), `AAPP::Runner::Release`, `AAPP::Plan` (codemap sections), `AAPP::Issue` (plans commit), `AAPP::Git::Tree` callers that pass hooks on (through their kit caller). Calls with `hooks => 0` stay on `AAPP::Git::Index::commit`.

### 2.2 When the hooks run in-process
- The repository's hook folder (`core.hooksPath`, else `<git-dir>/hooks`) holds the kit's wrappers unchanged: each of `pre-commit`, `commit-msg`, `post-commit` (and `post-rewrite` for an amend) equals the installed kit's template byte for byte (`AAPP_TEMPLATES`, through `AAPP::Paths`). Read once per process.
- Anything else (a wrapper with the adopter's own checks in its project section, another hook manager, no hooks) commits through `AAPP::Git::Index::commit` with hooks on: git runs them as today. This is the normal path for a repository the kit does not own, not a fallback.
- `aapp-pre-commit-develop` runs in-process too when the wrapper would run it (the file beside the AAPP hooks), as `AAPP::Hooks::PreCommitDevelop`.

### 2.3 The in-process sequence (mirrors git's order)
1. `paths` given: build the index git would commit (`git commit -- <paths>` uses a temporary index: HEAD plus those paths) in a temporary index file, and give it to the hooks as `GIT_INDEX_FILE`.
2. `PreCommit->run`, then `PreCommitDevelop->run` when present. A refusal stops: nothing committed, its output into `last_error` (or the terminal under `show`), `RETURN_FAIL`.
3. The message to a file with git's whitespace cleanup applied (as `git commit -F` does before `commit-msg`); `CommitMsg->run($file)`; a refusal stops as in 2; the file's text, as the hook left it, is the message.
4. `git commit --no-verify -F <file>` (`--amend`, `-- <paths>`, signing, `LC_ALL=C` for `nothing_ok` as `Index::commit` does).
5. `PostCommit->run`; for an amend, `PostRewrite->run('amend')` with `"<old> <new>\n"` on stdin.
- Each hook runs in a fork of the current process (no exec): fresh caches as `AAPP::Tests::perl_call` resets them, the environment git gives a hook (the commit's `env`, `GIT_INDEX_FILE`, `GIT_EDITOR=:`, cwd = the work tree's top level; Task 1.1 lists the exact set), output to the terminal under `show`, else captured. A hook's `exit` or `die` ends only its fork; its exit code is the hook's result.

### 2.4 Tests
- `AAPP::Tests::commit_with_hooks` becomes a thin call of `AAPP::HookCommit::commit` (its return shape kept); no second copy of the sequence.
- Equivalence: for each case (pass, pre-commit refusal, commit-msg refusal and rewrite, `paths`, amend with post-rewrite, `nothing_ok`, `show`), the same commit made in-process and through git's hooks gives the same exit, message, commit content, output lines and events.
- The sandbox gitconfig (`AAPP::Tests`) sets `maintenance.auto false` and `gc.auto 0`: git's auto-maintenance is no part of any test.

### 2.5 Measure
- Before and after, `t/verb/plan/abort.t` under strace (processes, wall, CPU) and the full suite back to back with the development branch. Target: no `aapp-pre-commit` / `aapp-commit-msg` / `aapp-post-commit` process started by a verb's commit.

### 🔄 Migration & Compatibility Strategy
- **Compatibility Mode**: `Clean Break`
- **Fallback Inventory**: `None (Clean Break)`

---

## 🔨 3. Implementation Steps & Execution Checklist

### Phase 1: Inventory
- [ ] Task 1.1: List what git hands each kit hook on a commit (environment, cwd, arguments, stdin, message cleanup, temporary index under `-- <paths>`, amend) and every kit commit site with hooks on; record both in §2.3 / §2.1 by amendment.

### Phase 2: Core
- [ ] Task 2.1: `lib/AAPP/HookCommit.pm` with `commit` (§2.2, §2.3); contract `lib/docs/core/hook_commit.md`; tests `t/core/hook_commit.t` incl. the equivalence cases (§2.4).
- [ ] Task 2.2: Switch the kit's commit sites (§2.1) to `AAPP::HookCommit::commit`.
- [ ] Task 2.3: `commit_with_hooks` over `AAPP::HookCommit::commit`; sandbox `maintenance.auto false`, `gc.auto 0`; `lib/docs/core/test_engine.md` lines follow.

### Phase 3: Verification & Documentation
- [ ] Task 3.1: Full suite green; the measurements of §2.5 in the Change Log.
- [ ] Task 3.2: `docs/reference/04-plugin-and-hook-engine.md`: the kit's own commits run its hooks in-process when the wrappers are the kit's unchanged; edited wrappers keep git's run.
- [ ] Task 3.3: `ARCHITECTURE.md` and `.agents/CODEMAP.md`: `AAPP::HookCommit`.
- [ ] Task 3.4: Verify `CHANGELOG.md` updates and run syntax/build checks.
- [ ] Task 3.5: Log every finding outside the Target Files as an issue (`aapp issue log`); none stays in chat only.

---

## 💥 4. Blast Radius & System Boundaries

### 📂 Target Files (Modifications & Additions)
- [ ] `NEW FILE` -> `lib/AAPP/HookCommit.pm` -> The kit's commit with its hooks in-process (§2.1–§2.3).
- [ ] `NEW FILE` -> `lib/docs/core/hook_commit.md` -> Its contract.
- [ ] `NEW FILE` -> `t/core/hook_commit.t` -> Its tests and the equivalence cases.
- [ ] `lib/AAPP/CommitEngine.pm` -> `plans_commit` through `AAPP::HookCommit`.
- [ ] `lib/AAPP/Runner/Commit.pm` -> Both commits through `AAPP::HookCommit`.
- [ ] `lib/AAPP/Runner/Release.pm` -> The version bump commit through `AAPP::HookCommit`.
- [ ] `lib/AAPP/Plan.pm` -> The codemap sections commit through `AAPP::HookCommit`.
- [ ] `lib/AAPP/Issue.pm` -> The plans commit through `AAPP::HookCommit`.
- [ ] `lib/AAPP/Paths.pm` -> Accessor for the installed kit's hook templates, if none exists.
- [ ] `lib/AAPP/Tests.pm` -> `commit_with_hooks` over `AAPP::HookCommit`; sandbox `maintenance.auto false`, `gc.auto 0`.
- [ ] `lib/docs/core/test_engine.md` -> Lines for the above.
- [ ] `t/core/test_engine.t` -> Its tests follow.
- [ ] `docs/reference/04-plugin-and-hook-engine.md` -> The in-process run and when git runs the hooks.
- [ ] `ARCHITECTURE.md` -> `AAPP::HookCommit`.
- [ ] `.agents/CODEMAP.md` -> `AAPP::HookCommit`.

### 🛑 Out of Bounds (Do Not Touch)
- [ ] `templates/pre-commit` -> The wrappers stay as they are; git still runs them for every commit not made by the kit.
- [ ] `lib/AAPP/Hooks/` -> The hook modules keep their `run` contracts; they are called, not changed.
- [ ] `lib/AAPP/Git/` -> The git layer learns nothing of kit hooks.

---

## ❓ 5. Open Questions (Optional / Gate)
* [ ] **Question 1 (Order):** P-163 holds `lib/AAPP/Tests.pm`, `lib/AAPP/Plan.pm` and `lib/AAPP/Issue.pm`. Start this plan after P-163's `done` (recommended), or join group P-111 as a member after it?
* [ ] **Question 2 (Test-side commits):** 59 test lines run `git commit` through `ok_cmd`/`run_cmd` in hooked repositories, each starting the hook chain. Move the ones that need the hooks onto `commit_with_hooks` (and the rest to hooks off) here, or leave them for a later plan?
* [ ] **Question 3 (Wrapper match):** In-process only when the wrappers equal the kit's templates byte for byte (§2.2). An adopter who adds one line to the project section of `pre-commit` loses the speed-up for all four hooks. Accept that, or match per hook (an edited `pre-commit` runs through git, the others in-process)?

---

## 📦 6. Change Log & Refinement History
*Tracks how the plan evolved across sessions.*
* **2026-11-16:** Drafted: the kit's own commits run its hooks in-process; measured baseline `t/verb/plan/abort.t` 56 s wall, 3,596 processes, 93 commits × 3 hook chains.
<!-- An implementation review adds `## 🔍 7. Implementation Review` (findings, `aapp review flag`) and
     `## 🧩 8. Review Fixes` (the implementer's answers, `aapp review fix`) here, written on first use.
     Neither is written by hand; `aapp review check <id>` lists what is still open (exit 1), so a
     `pre-done` gate can refuse a plan with open findings or unticked fixes. -->
