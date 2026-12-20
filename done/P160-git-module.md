# 🗺️ Plan P-160: Git Module
* **Created:** 2026-11-14
* **Last Refined:** 2026-11-14
* **Target Issue:** none
* **Milestone:** Group `P-111` (Perl port of the kit); after `P-134`, before `P-125`
* **Plan ID:** P-160
* **Changelog:** Changed: Every git call of the kit goes through one module, `AAPP::Git`; the `aapp` entry is Perl; `aapp refine` and `aapp matrix` are gone (their successor words are in `aapp help`)
* **Commit Mode:** microcommits
* **Changelog Mode:** plan
* **Status:** ✅ Done
* **Base:** `c9bed988` (feature/perl-port-of-the-kit)
* **Worktree:** .workspace/P160 (plan/P160-git-module)
* **Group:** P-111
* **Commits:** `9d8f279c`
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
- **Today:** 42 modules call git: 183 raw `AAPP::Paths::git_capture(...)` calls in 35 files, helpers of their own (`Plan::git_ok`/`git_out`, `Pause::_git1`, `Note`/`Companion`/`Init` `git_config`, `CommitEngine::_git_with_output`), about 30 direct `system`/`exec` calls; P-155/P-157 accessors sit in `AAPP::Paths`, `AAPP::Config` and `AAPP::State`. Bash: the `aapp` entry script (5 git calls; sources `cmd_help.sh`, `cmd_plan.sh`, `cmd_matrix.sh`, `hook_dispatcher.sh`), 30 legacy `lib/*.sh` files serving only `refine`, `matrix` and `version`, the four hook wrappers, `scripts/scrub-attribution.sh` (23 git calls).
- **Why:** the kit's work is reading, changing and computing plan files. Git is a store it asks and writes to. With git behind one module:
  - the kit's logic takes text and paths and is tested in-process, with no repository (P-125);
  - git itself is tested once: each exported sub delivers what the kit expects;
  - a full test run aims at a couple of thousand processes, not 45.6k (P-134 §6).
- **Goal:** `AAPP::Git` is the only code that runs git. It exports one sub per git operation the kit needs; every module, the plan verbs and the hooks included, imports the subs it uses.

---

## 2. Technical Blueprint

### 2.1 `AAPP::Git`
- A module family split by git action. `AAPP::Git` holds the one runner, the caches, `last_error` and the repository paths; nothing else in `lib/` starts git (no `git_capture`, no `system`/`exec`/pipe to git).
- The submodules call its runner and export one sub per operation the kit needs; a caller imports from the submodule that answers:
  - `AAPP::Git`: paths (`toplevel`, `git_dir`, `common_dir`, `git_path`);
  - `AAPP::Git::Config`: the one config list and its answers (`config_get`, `config_all`), `config_set`/`config_unset`, remotes;
  - `AAPP::Git::Refs`: revisions, refs and branches (`rev`, `current_branch`, `ref_exists`, `refs_present`, `branch_create`/`branch_delete`), tags;
  - `AAPP::Git::History`: log and trailers, `show_many`, ancestry (`merge_base`, `is_ancestor`), counts, notes (`notes_add`);
  - `AAPP::Git::Index`: files (`status`, `staged_paths`, `changed_paths`), staging, `commit` (message, paths, hooks on or off), `commit_tree`;
  - `AAPP::Git::Tree`: checkout, reset, `merge`/`squash`/`rebase`, `stash_push`/`stash_apply`;
  - `AAPP::Git::Worktree`: `worktree_add`/`worktree_remove` (work worktrees), `mount_orphan`/`unmount_orphan` (kit mounts), `worktree_list`;
  - `AAPP::Git::Remote`: `fetch`, `pull`, `push`, `clone`.
- **Return convention:** every sub returns the list `($rc, $value)`:
  - `$rc` is `RETURN_OK` or `RETURN_FAIL`; `RETURN_FAIL` means git failed, its message from `last_error()`;
  - `$value` is always defined and of its documented type: a string (`''` when none), an array ref (`[]` when none), `1`/`0` for a yes/no question, what a write produced (`commit`: the SHA) or `''`;
  - called in scalar or void context a sub dies naming its caller: a failure must always be seen (a programming error, not a git failure).
- `status` returns parsed records (`xy`, `path`, `orig`), never porcelain text; callers keep to kit logic.
- The P-155/P-157 accessors move in from `AAPP::Paths`, `AAPP::Config` and `AAPP::State` (one accessor per question stays the rule); their caches move with them. `AAPP::Config` keeps `get`/`get_int` (defaults, levels, rules) over `AAPP::Git::Config`'s list; their callers do not change.
- **Two kinds of worktree, never mixed:**
  - **work worktrees** (`.workspace/P<n>`, `.workspace/fix-<n>`, amendment and companion worktrees): a code branch cut from a base; `worktree_add` creates branch and worktree, `worktree_remove` removes them when the work ends (refusing uncommitted work unless forced);
  - **kit mounts** (`.plans`, `.agents`, `.githooks`, `.offline`) on the kit's orphan branches: `mount_orphan` creates the orphan branch when missing (`--orphan` on git 2.42+, else one empty commit through `commit-tree`) and mounts it; only `unmount_orphan` (uninstall) takes one down.
  - `worktree_remove` refuses a kit mount; `mount_orphan` refuses a branch with a code history; `worktree_list` says which kind each entry is.
- Names and the final list come from Task 1.1's inventory of the call sites.

### 2.2 Logic apart from git
- Every function that decides from plan text takes that text and the paths as arguments; the git question is asked by its caller.
- In task order: the hooks (`PreCommit` decides from the staged paths and the plan text, `CommitMsg`/`Attribution` from the message), the plan verbs, the issue lane, pickup, the rest.
- This makes P-125's in-process tests possible; P-160 changes no behaviour.

### 2.3 Bash
- The hook wrappers (`templates/pre-commit`, `commit-msg`, `post-commit`, `post-rewrite`) run no git: each hands off to its Perl hook at once, and the Perl hook asks `AAPP::Git` for the common directory and the top level. A project's `.githooks/` copies follow through `aapp init`.
- **The `aapp` entry becomes Perl:** `#!/usr/bin/env perl`, `use v5.26`; it finds its `lib/` from its real path and the installed kit from `AAPP::Paths::kit_dir()`, runs every verb through `AAPP::Runner`, maps the short forms through `AAPP::Runner::Plan::short_form` (no second copy), and keeps the action-plugin fallthrough (`AAPP::HookDispatcher`, guarded by `AAPP_PLUGIN_STEP`) and the help for an unknown command. `aapp version` (`-v`, `--version`) moves to `lib/AAPP/Runner/Version.pm`.
- **Findings gate:** bash is removed only when no row of `.plans/pickup/perl-port-findings.md` marked *before removal* is open.
- **The bash kit leaves:** the 30 `lib/*.sh` files and the `templates/aapp-lib.sh` link are deleted; `refine` and `matrix` leave with their suites (`tests/verbs/refine.sh`, `matrix.sh`, `t/core/matrix.t`) and contracts; their `lib/verbs.tsv` rows go. `AAPP::Tests` loses `@BASH_VERBS`, `verb_call`'s bash path, `ported_events` (its callers run their checks plain), `$BASH_BASE_LIBRARY` and the bash `%LIBRARIES` lines; `t/core/test_engine.t`'s bash-verb checks leave with their `test_engine.md` lines; `t/core/hooks.t` and `t/core/event_telemetry.t` call the successor words where they call `refine`. The bash suites that call `aapp refine` (`issue.branch`, `issue.branchplugin`, `issue.provider`, `issue.tracker`, `offline`, `commit`, `issue.fixes`, `issue.keyid`, `issue.limits`, `issue.notefilter`, `issue.queue`) call the successor words, so they stay green until P-125. The Perl hints that name `aapp refine issues … branch` (`AAPP::Issue`, `Runner/Issue/Close.pm`; F22) name `aapp issue branch <n> <name>`. The protocol and skills that name `aapp refine` (`templates/AGENTS.md`, `templates/skills/{aapp-plan,aapp-digest,aapp-tdd,aapp-start,aapp-done,aapp-pause}/SKILL.md`) name the successor words; the installed `.agents/` copies follow through `aapp sync`.
- **Tests that called bash:** the bash lock and ledger-writer checks in `t/core/integrate.t` and `t/core/issue_ledger.t` leave (no bash writer remains); `t/core/install.t` stops expecting `.githooks/*.sh` libraries and `lib/cmd_init.sh`; the few bash-suite checks that source a bash library (`issue.queue.sh` health, `issue.branch.sh` `issue_branch_of`, `offline.sh` `lib`) are dropped and listed for P-125.
- After P-160 the only kit bash is the four hook wrappers (no git), `templates/blast-radius-guard.sh` and `scripts/kit-on-release.sh` (one `rev-parse --show-toplevel`, outside the scan), and the bash suites P-125 replaces.

### 2.4 Tests
- `t/core/git/<submodule>.t`, one file per module of the family (`repo.t` for `AAPP::Git`), named by the one contract `lib/docs/core/git.md`: each exported sub on a small repository delivers what the kit expects (commit lands with its paths and message, config round trip, worktree and branch create and delete, stash by id, squash, rebase, notes, push and fetch).
- `t/core/git_calls.t`: the source scan allows git only in `lib/AAPP/Git.pm` and `lib/AAPP/Git/*.pm` (replaces today's banned-form list).
- Tests that call a moved accessor (`t/core/paths.t`, `t/core/config.t`) follow it. Tests that run git themselves stay as they are: the scan covers kit code only; P-125 and P-159 reshape them.
- Existing suites stay green; they are the safety net.

### 🔄 Migration & Compatibility Strategy
- **Compatibility Mode**: `Clean Break` (Default)
- **Fallback Inventory**: `None (Clean Break)`

---

## 🔨 3. Implementation Steps & Execution Checklist
*Phased progression checklist. Mark tasks completed (`[x]`) as you progress so any interrupted or resumed session knows exactly where to pick up.*

### 🧪 Required Tests (Failure & Boundary Assertions)
> Test assertions that must fail before implementation and pass upon completion. Format: `path::test_name -> asserts <condition>`
- [x] `t/core/git/index.t::test_commit_lands_paths_and_message` -> a commit holds exactly the given paths and message, and returns its SHA
- [x] `t/core/git/index.t::test_commit_without_hooks` -> a commit with hooks off runs no hook
- [x] `t/core/git/config.t::test_config_round_trip` -> set, get, get all and unset of a key read back what was written; an unset key is no answer, not an error
- [x] `t/core/git/repo.t::test_paths_in_checkout_and_worktree` -> top level, git dir and common dir are right in the main checkout and in a linked worktree
- [x] `t/core/git/refs.t::test_refs_and_branches` -> current branch, ref exists, refs present, merge base and ancestry answer as git does
- [x] `t/core/git/index.t::test_staged_and_changed_paths` -> staged and changed paths are listed in one call each, renames and deletions included
- [x] `t/core/git/refs.t::test_branch_create_and_delete` -> a branch is created at the given base and deleted
- [x] `t/core/git/worktree.t::test_worktree_add_list_remove` -> a worktree is added on its branch, listed, and removed
- [x] `t/core/git/worktree.t::test_kit_mounts_apart` -> `mount_orphan` creates and mounts an orphan branch on both git paths; `worktree_remove` refuses a kit mount; `mount_orphan` refuses a code branch; `worktree_list` tells the two kinds apart
- [x] `t/core/git/tree.t::test_stash_by_id` -> a named stash is pushed and applied back by its id, not by position
- [x] `t/core/git/tree.t::test_squash_merge_rebase` -> squash, merge and rebase land the expected commits; a conflict returns failure and leaves no operation in progress
- [x] `t/core/git/history.t::test_notes_add` -> a note is written to the given ref and read back
- [x] `t/core/git/repo.t::test_failure_is_an_answer` -> outside a repository or on a missing ref the sub returns failure, never dies
- [x] `t/core/git/remote.t::test_push_and_fetch` -> a commit pushed to a bare remote is fetched back into a clone; a refused push returns failure
- [x] `t/core/git_calls.t::test_git_only_in_git_module` -> no file under `lib/` but `lib/AAPP/Git.pm` and `lib/AAPP/Git/*.pm` starts git (no `git_capture`, `system`, `exec` or pipe to git)
- [x] `t/core/git_calls.t::test_no_git_in_bash` -> `aapp` and the hook wrappers in `templates/` run no git
- [x] `t/core/pre-commit.t::test_decides_from_text` -> the pre-commit decision, given plan text and staged paths, refuses and grants with no repository

### Phase 1: The module
- [x] Task 1.1: Inventory every git call site in `lib/` (module, operation, arguments); settle the exported sub list.
- [x] Task 1.2: `AAPP::Git` and its submodules (§2.1) with the runner and exported subs; the P-155/P-157 accessors moved in; `lib/docs/core/git.md` contract.
- [x] Task 1.3: `t/core/git/*.t` contract tests, one file per module.

### Phase 2: Callers
- [x] Task 2.1: Hooks and attribution onto `AAPP::Git`; decisions take text and paths (§2.2).
- [x] Task 2.2: Plan verbs, `AAPP::Plan`, `AAPP::MiniPlan`, `AAPP::Rebase`, `AAPP::Review`.
- [x] Task 2.3: Issue lane, pickup, pause, commit, note, ai, offline.
- [x] Task 2.4: Setup verbs (init, install, develop, upgrade, uninstall, companion, sync, release); `AAPP::Tests` and `AAPP::TestRepo`.
- [x] Task 2.5: The hook wrappers hand off to Perl with no git (§2.3).
- [x] Task 2.6: The `aapp` entry in Perl (`version`, unknown-command help, action plugins).
- [x] Task 2.7: The bash kit deleted: `lib/*.sh`, `refine`, `matrix`, their suites and contracts; the tests that called bash adjusted; the protocol and skills name the successor words (§2.3).
- [x] Task 2.8: `t/core/git_calls.t` allows git only in the `AAPP::Git` family, Perl and bash alike (kit code: `lib/`, `aapp`, `templates/`).

### Phase 3: Verification & Documentation
- [x] Task 3.1: Full run green; measure (wall, CPU, processes) against P-134's baseline.
- [x] Task 3.2: Update user-facing documentation per `.agents/PROJECT.MD` (`MANUAL.md`, `README.md`, or `docs/`) if CLI verbs, configuration, or workflows were introduced or changed.
- [x] Task 3.3: Request P-111's `## Architecture & Codemap` lines (`aapp plan amend group P-111 request "<why>" heading "Architecture & Codemap"`): `AAPP::Git` and its subs, the accessors moved from `AAPP::Paths`/`Config`/`State`, the Perl `aapp` entry, `AAPP::Runner::Version`, the bash kit gone.
- [x] Task 3.4: Verify `CHANGELOG.md` updates and run syntax/build checks.
- [x] Task 3.5: Log every finding outside the Target Files as an issue (`aapp issue log`); none stays in chat only.

---

## 💥 4. Blast Radius & System Boundaries
*Defines exactly what files may be modified or created. Serves as a strict boundary wall for execution.*

### 📂 Target Files (Modifications & Additions)
> **Rule for Execution Agent:** You are strictly forbidden from modifying any files outside of this explicit list without prior human approval.
>
> **Authoring rule:** the **first** `backticked path` on a line is the target. Everything after it is prose — the pre-commit hook ignores it, so naming another file in a description does *not* grant access to it. To add a second file, give it its own line. (`NEW FILE` and similar markers are skipped, so the path after them is used.)
- [ ] `NEW FILE` -> `lib/AAPP/Git.pm` -> The one git runner, caches, `last_error`, repository paths.
- [ ] `NEW FILE` -> `lib/AAPP/Git/Config.pm` -> Config list and its answers, config writes, remotes.
- [ ] `NEW FILE` -> `lib/AAPP/Git/Refs.pm` -> Revisions, refs, branches, tags.
- [ ] `NEW FILE` -> `lib/AAPP/Git/History.pm` -> Log, trailers, show, ancestry, counts, notes.
- [ ] `NEW FILE` -> `lib/AAPP/Git/Index.pm` -> Status, staged and changed paths, staging, commits.
- [ ] `NEW FILE` -> `lib/AAPP/Git/Tree.pm` -> Checkout, reset, merge, rebase, stash.
- [ ] `NEW FILE` -> `lib/AAPP/Git/Worktree.pm` -> Work worktrees and kit mounts, kept apart.
- [ ] `NEW FILE` -> `lib/AAPP/Git/Remote.pm` -> Fetch, pull, push, clone.
- [ ] `NEW FILE` -> `lib/docs/core/git.md` -> Contract of the family, one section per module; names the `t/core/git/*.t` tests.
- [ ] `t/core/git_calls.t` -> Source scan: git only in `AAPP::Git`.
- [ ] `lib/docs/core/git_calls.md` -> Its test lines.
- [ ] `t/core/pre-commit.t` -> The decision tested from text.
- [ ] `lib/docs/core/pre-commit.md` -> Its test line.
- [ ] `lib/AAPP/Hooks/CommitMsg.pm` -> Decides from the message; git through `AAPP::Git`.
- [ ] `lib/AAPP/Adoption.pm` -> git calls through `AAPP::Git`
- [ ] `lib/AAPP/Attribution.pm` -> git calls through `AAPP::Git`
- [ ] `lib/AAPP/CommitEngine.pm` -> git calls through `AAPP::Git`
- [ ] `lib/AAPP/Config.pm` -> git calls through `AAPP::Git`
- [ ] `lib/AAPP/Health.pm` -> git calls through `AAPP::Git`
- [ ] `lib/AAPP/HookDispatcher.pm` -> git calls through `AAPP::Git`
- [ ] `lib/AAPP/Hook.pm` -> git calls through `AAPP::Git`
- [ ] `lib/AAPP/Hooks/PostCommit.pm` -> git calls through `AAPP::Git`
- [ ] `lib/AAPP/Hooks/PostRewrite.pm` -> git calls through `AAPP::Git`
- [ ] `lib/AAPP/Hooks/PreCommitDevelop.pm` -> git calls through `AAPP::Git`
- [ ] `lib/AAPP/Hooks/PreCommit.pm` -> git calls through `AAPP::Git`
- [ ] `lib/AAPP/Hooks/WriteGuard.pm` -> git calls through `AAPP::Git`
- [ ] `lib/AAPP/Issue.pm` -> git calls through `AAPP::Git`; the branch hint names `aapp issue branch` (F22)
- [ ] `lib/AAPP/JSON.pm` -> current branch and remote URL from `AAPP::Git`
- [ ] `lib/AAPP/MiniPlan.pm` -> git calls through `AAPP::Git`
- [ ] `lib/AAPP/Paths.pm` -> git calls through `AAPP::Git`
- [ ] `lib/AAPP/Pause.pm` -> git calls through `AAPP::Git`
- [ ] `lib/AAPP/Pickup.pm` -> git calls through `AAPP::Git`
- [ ] `lib/AAPP/Plan.pm` -> git calls through `AAPP::Git`
- [ ] `lib/AAPP/Rebase.pm` -> git calls through `AAPP::Git`
- [ ] `lib/AAPP/Review.pm` -> git calls through `AAPP::Git`
- [ ] `lib/AAPP/Runner/Ai.pm` -> git calls through `AAPP::Git`
- [ ] `lib/AAPP/Runner/Commit.pm` -> git calls through `AAPP::Git`
- [ ] `lib/AAPP/Runner/Companion.pm` -> git calls through `AAPP::Git`
- [ ] `lib/AAPP/Runner/Develop.pm` -> git calls through `AAPP::Git`
- [ ] `lib/AAPP/Runner/Init.pm` -> git calls through `AAPP::Git`
- [ ] `lib/AAPP/Runner/Install.pm` -> git calls through `AAPP::Git`
- [ ] `lib/AAPP/Runner/Issue/Close.pm` -> git calls through `AAPP::Git`; the branch hint names `aapp issue branch` (F22)
- [ ] `lib/AAPP/Runner/Issue/Fix.pm` -> git calls through `AAPP::Git`
- [ ] `lib/AAPP/Runner/Note.pm` -> git calls through `AAPP::Git`
- [ ] `lib/AAPP/Runner/Offline.pm` -> git calls through `AAPP::Git`
- [ ] `lib/AAPP/Runner/Pickup/Commit.pm` -> git calls through `AAPP::Git`
- [ ] `lib/AAPP/Runner/Pickup/List.pm` -> git calls through `AAPP::Git`
- [ ] `lib/AAPP/Runner/Plan/Abort.pm` -> git calls through `AAPP::Git`
- [ ] `lib/AAPP/Runner/Plan/Amend.pm` -> git calls through `AAPP::Git`
- [ ] `lib/AAPP/Runner/Plan/Commit.pm` -> git calls through `AAPP::Git`
- [ ] `lib/AAPP/Runner/Plan/Done.pm` -> git calls through `AAPP::Git`
- [ ] `lib/AAPP/Runner/Plan/Rename.pm` -> git calls through `AAPP::Git`
- [ ] `lib/AAPP/Runner/Plan/Start.pm` -> current branch from `AAPP::Git`
- [ ] `lib/AAPP/Runner/Status.pm` -> its `git log` through `AAPP::Git::History`
- [ ] `lib/AAPP/Runner/Release.pm` -> git calls through `AAPP::Git`
- [ ] `lib/AAPP/Runner/Uninstall.pm` -> git calls through `AAPP::Git`
- [ ] `lib/AAPP/Runner/Upgrade.pm` -> git calls through `AAPP::Git`
- [ ] `lib/AAPP/State.pm` -> git calls through `AAPP::Git`
- [ ] `lib/AAPP/Sync.pm` -> git calls through `AAPP::Git`
- [ ] `lib/AAPP/Tests.pm` -> git calls through `AAPP::Git`
- [ ] `lib/AAPP/TestRepo.pm` -> git calls through `AAPP::Git`
- [ ] `templates/pre-commit` -> Hands off to Perl; no git.
- [ ] `templates/commit-msg` -> Hands off to Perl; no git.
- [ ] `templates/post-commit` -> Hands off to Perl; no git.
- [ ] `templates/post-rewrite` -> Hands off to Perl; no git.
- [ ] `aapp` -> The entry in Perl.
- [ ] `DELETE` -> `lib/aapp-lib.sh` -> The bash kit leaves.
- [ ] `DELETE` -> `lib/adoption.sh` -> The bash kit leaves.
- [ ] `DELETE` -> `lib/attribution.sh` -> The bash kit leaves.
- [ ] `DELETE` -> `lib/cmd_ai.sh` -> The bash kit leaves.
- [ ] `DELETE` -> `lib/cmd_commit.sh` -> The bash kit leaves.
- [ ] `DELETE` -> `lib/cmd_companion.sh` -> The bash kit leaves.
- [ ] `DELETE` -> `lib/cmd_develop.sh` -> The bash kit leaves.
- [ ] `DELETE` -> `lib/cmd_help.sh` -> The bash kit leaves.
- [ ] `DELETE` -> `lib/cmd_hook.sh` -> The bash kit leaves.
- [ ] `DELETE` -> `lib/cmd_init.sh` -> The bash kit leaves.
- [ ] `DELETE` -> `lib/cmd_install.sh` -> The bash kit leaves.
- [ ] `DELETE` -> `lib/cmd_issue.sh` -> The bash kit leaves.
- [ ] `DELETE` -> `lib/cmd_matrix.sh` -> The bash kit leaves.
- [ ] `DELETE` -> `lib/cmd_note.sh` -> The bash kit leaves.
- [ ] `DELETE` -> `lib/cmd_offline.sh` -> The bash kit leaves.
- [ ] `DELETE` -> `lib/cmd_pause.sh` -> The bash kit leaves.
- [ ] `DELETE` -> `lib/cmd_plan.sh` -> The bash kit leaves.
- [ ] `DELETE` -> `lib/cmd_release.sh` -> The bash kit leaves.
- [ ] `DELETE` -> `lib/cmd_status.sh` -> The bash kit leaves.
- [ ] `DELETE` -> `lib/cmd_sync.sh` -> The bash kit leaves.
- [ ] `DELETE` -> `lib/cmd_test.sh` -> The bash kit leaves.
- [ ] `DELETE` -> `lib/cmd_uninstall.sh` -> The bash kit leaves.
- [ ] `DELETE` -> `lib/cmd_upgrade.sh` -> The bash kit leaves.
- [ ] `DELETE` -> `lib/commit_engine.sh` -> The bash kit leaves.
- [ ] `DELETE` -> `lib/group_docs.sh` -> The bash kit leaves.
- [ ] `DELETE` -> `lib/hook_dispatcher.sh` -> The bash kit leaves.
- [ ] `DELETE` -> `lib/output.sh` -> The bash kit leaves.
- [ ] `DELETE` -> `lib/planning_health.sh` -> The bash kit leaves.
- [ ] `DELETE` -> `lib/plan_resolver.sh` -> The bash kit leaves.
- [ ] `DELETE` -> `lib/plan_states.sh` -> The bash kit leaves.
- [ ] `DELETE` -> `templates/aapp-lib.sh` -> Link to a deleted file.
- [ ] `DELETE` -> `tests/verbs/refine.sh` -> `refine` leaves.
- [ ] `DELETE` -> `tests/verbs/matrix.sh` -> `matrix` leaves.
- [ ] `DELETE` -> `t/core/matrix.t` -> `matrix` leaves.
- [ ] `DELETE` -> `lib/docs/verbs/refine.md` -> `refine` leaves.
- [ ] `DELETE` -> `lib/docs/verbs/matrix.md` -> `matrix` leaves.
- [ ] `DELETE` -> `lib/docs/core/matrix.md` -> `matrix` leaves.
- [ ] `t/core/integrate.t` -> Bash lock checks leave; `ported_events` checks run plain.
- [ ] `t/core/issue_ledger.t` -> Bash writer checks leave.
- [ ] `t/core/install.t` -> No bash libraries expected.
- [ ] `tests/verbs/issue.queue.sh` -> Check sourcing bash dropped; `refine` calls become successor words.
- [ ] `tests/verbs/issue.branch.sh` -> Check sourcing bash dropped; `refine` calls become successor words.
- [ ] `tests/verbs/offline.sh` -> Checks sourcing bash dropped; `refine` calls become successor words.
- [ ] `tests/verbs/issue.branchplugin.sh` -> `refine` calls become successor words.
- [ ] `tests/verbs/issue.provider.sh` -> `refine` calls become successor words.
- [ ] `tests/verbs/issue.tracker.sh` -> `refine` calls become successor words.
- [ ] `tests/verbs/commit.sh` -> `refine` calls become successor words.
- [ ] `tests/verbs/issue.fixes.sh` -> `refine` calls become successor words.
- [ ] `tests/verbs/issue.keyid.sh` -> `refine` calls become successor words.
- [ ] `tests/verbs/issue.limits.sh` -> `refine` calls become successor words.
- [ ] `tests/verbs/issue.notefilter.sh` -> `refine` calls become successor words.
- [ ] `templates/AGENTS.md` -> `aapp refine` forms become successor words.
- [ ] `templates/skills/aapp-plan/SKILL.md` -> `aapp refine` forms become successor words.
- [ ] `templates/skills/aapp-digest/SKILL.md` -> `aapp refine` forms become successor words.
- [ ] `templates/skills/aapp-tdd/SKILL.md` -> `aapp refine` forms become successor words.
- [ ] `templates/skills/aapp-start/SKILL.md` -> `aapp refine` forms become successor words.
- [ ] `templates/skills/aapp-done/SKILL.md` -> `aapp refine` forms become successor words.
- [ ] `templates/skills/aapp-pause/SKILL.md` -> `aapp refine` forms become successor words.
- [ ] `NEW FILE` -> `lib/AAPP/Runner/Version.pm` -> `aapp version` (`-v`, `--version`).
- [ ] `lib/verbs.tsv` -> The `refine` and `matrix` rows go.
- [ ] `t/core/test_engine.t` -> Bash-verb checks leave.
- [ ] `lib/docs/core/test_engine.md` -> Their lines leave.
- [ ] `t/core/hooks.t` -> Successor words for `refine`; checks plain.
- [ ] `lib/docs/core/hooks.md` -> Its lines follow.
- [ ] `t/core/event_telemetry.t` -> Successor words for `refine`; checks plain.
- [ ] `lib/docs/core/event_telemetry.md` -> Its lines follow.
- [ ] `t/core/output_json.t` -> `ported_events` checks run plain.
- [ ] `t/core/kit_release_hook.t` -> `ported_events` checks run plain.
- [ ] `t/core/plugin_protocol.t` -> `ported_events` checks run plain.
- [ ] `t/verb/pause.t` -> `ported_events` checks run plain.
- [ ] `t/core/worktree_hooks.t` -> `ported_events` checks run plain.
- [ ] `t/core/sync.t` -> `ported_events` checks run plain.
- [ ] `t/core/notes.t` -> `ported_events` checks run plain.
- [ ] `t/core/release.t` -> `ported_events` checks run plain.
- [ ] `t/core/ai_attribution.t` -> `ported_events` checks run plain.
- [ ] `t/core/template_sync.t` -> `ported_events` checks run plain.
- [ ] `t/core/paths.t` -> Its accessor checks call `AAPP::Git` (or move to `t/core/git/repo.t`).
- [ ] `t/core/config.t` -> Its git-read checks call `AAPP::Git`.
- [ ] `lib/docs/core/paths.md` -> Accessor lines follow `AAPP::Git`.
- [ ] `lib/docs/core/config.md` -> Git-read lines follow `AAPP::Git`.
- [x] `t/core/install.t` -> R213 (by P-125)
- [x] `lib/AAPP/Hooks/PreCommitDevelop.pm` -> R215 (by P-125)
- [x] `lib/docs/core/config.md` -> R221 (by P-125)
- [x] `lib/docs/core/event_telemetry.md` -> R223 (by P-125)
- [x] `lib/docs/core/git_calls.md` -> R224 (by P-125)
- [x] `lib/docs/core/git.md` -> R225 (by P-125)
- [x] `lib/docs/core/hooks.md` -> R227 (by P-125)
- [x] `lib/docs/core/paths.md` -> R237 (by P-125)
- [x] `lib/docs/core/pre-commit.md` -> R242 (by P-125)
- [x] `t/core/worktree_hooks.t` -> R263 (by P-163)
- [x] `t/core/integrate.t` -> R264 (by P-163)
- [x] `t/core/worktree_hooks.t` -> R267 (by P-163)

### 🧪 Required Test Files
> Test files that must prove this plan's failure cases. Frozen with the blast radius.
- [ ] `t/core/git/repo.t` -> `AAPP::Git`: paths, failure as an answer.
- [ ] `t/core/git/config.t` -> `AAPP::Git::Config`.
- [ ] `t/core/git/refs.t` -> `AAPP::Git::Refs`.
- [ ] `t/core/git/history.t` -> `AAPP::Git::History`.
- [ ] `t/core/git/index.t` -> `AAPP::Git::Index`.
- [ ] `t/core/git/tree.t` -> `AAPP::Git::Tree`.
- [ ] `t/core/git/worktree.t` -> `AAPP::Git::Worktree`.
- [ ] `t/core/git/remote.t` -> `AAPP::Git::Remote`.
- [ ] `t/core/git_calls.t` -> Git only in `AAPP::Git`.
- [ ] `t/core/pre-commit.t` -> A decision from text.

### 🛑 Out of Bounds (Do Not Touch)
- [ ] `scripts/scrub-attribution.sh` -> Standalone script, no kit function calls it; outside the git scan.

### Amendments
- **DEV-1** 2026-11-14 · `lib/AAPP/Hooks/PreCommit.pm` · The pre-commit design lock matches plan files staged inside the .plans worktree (current/<plan>.md) again, as the bash hook did; the port kept only the .plans/current/ form, so the lock never fired for plans-worktree commits. Fixed in Task 2.1 with a pre-commit.t check
- **DEV-2** 2026-11-14 · `lib/AAPP/Hooks/PreCommit.pm` · While paused, a commit inside the .plans worktree may touch pickup*, ISSUES.md, issues* and current/* again, as P-21 decided and the bash hook did, and the shared PAUSED.md is found from inside .plans; the port kept only the .plans/ form, refusing every plans-worktree commit during a pause. Fixed in Task 2.1; the pre-commit.t pause check commits inside a real .plans worktree
- **DEV-3** 2026-11-14 · `lib/AAPP/Runner/Init.pm` · The line init wires into a project's own .githooks hook runs the engine beside it ("$(dirname "$0")/<engine>") and the line init prints for a hook elsewhere runs ./.githooks/aapp-pre-commit; both called git rev-parse --git-common-dir, bash running git (§2.3). Docs showing them follow (Task 3.2)
- **DEV-4** 2026-11-14 · `t/core/integrate.t` · Tests that sourced bash call the Perl functions instead of leaving: the suite checks (issue.queue health, issue.branch issue_branch_of, offline lib), integrate.t's lock checks (AAPP::Paths locks) and issue_ledger.t's writer checks (AAPP::Issue, AAPP::Plan); coverage and contract names stay
- **DEV-5** 2026-11-14 · `lib/AAPP/Paths.pm` · Accessors that start no git stay: Paths git_dir_of, branch_of, buffer_path, exclude_path, current_branch (read the .git files), State branch_ref and dev_branch (kit policy on Git::Refs), Config git_get and git_get_all (Config's view of Git::Config's list, carrying override and set/add/unset); what started git or duplicated the family moved
- **DEV-6** 2026-11-14 · `lib/AAPP/Tests.pm` · The Perl test engine puts the folder of the perl running the tests first on the sandbox PATH, so tests skip a version manager's shim (plenv: dozens of processes per perl start); shipped files keep #!/usr/bin/env perl; tests/test_helpers.sh is not a target, so the bash suites keep the shim until P-125
- R213 2026-11-16 · `t/core/install.t` · test_test_verb_runs_a_named_suite asserts bash test summary output after P-125 switches aapp test to Perl (by P-125, landed `8e6e9dc1`)
- R215 2026-11-16 · `lib/AAPP/Hooks/PreCommitDevelop.pm` · F2: point PreCommitDevelop from deleted tests/verb_contracts_test.sh and tests/verbs/ to t/core/verb_contracts.t and t/verb/ (by P-125, landed `8e6e9dc1`)
- R221 2026-11-16 · `lib/docs/core/config.md` · F3: replace deleted t/test-run Run: line with aapp test (by P-125, landed `8e6e9dc1`)
- R223 2026-11-16 · `lib/docs/core/event_telemetry.md` · F3: replace deleted t/test-run Run: line with aapp test (by P-125, landed `8e6e9dc1`)
- R224 2026-11-16 · `lib/docs/core/git_calls.md` · F3: replace deleted t/test-run Run: line with aapp test (by P-125, landed `8e6e9dc1`)
- R225 2026-11-16 · `lib/docs/core/git.md` · F3: replace deleted t/test-run Run: line with aapp test (by P-125, landed `8e6e9dc1`)
- R227 2026-11-16 · `lib/docs/core/hooks.md` · F3: replace deleted t/test-run Run: line with aapp test (by P-125, landed `8e6e9dc1`)
- R237 2026-11-16 · `lib/docs/core/paths.md` · F3: replace deleted t/test-run Run: line with aapp test (by P-125, landed `8e6e9dc1`)
- R242 2026-11-16 · `lib/docs/core/pre-commit.md` · F3: replace deleted t/test-run Run: line with aapp test (by P-125, landed `8e6e9dc1`)
- R263 2026-11-17 · `t/core/worktree_hooks.t` · reads the Commits field by regex; reads go through AAPP::Doc::Plan (Task 3.2) (by P-163, landed `18a3f59f`)
- R264 2026-11-17 · `t/core/integrate.t` · reads Emergency Hotfixes by regex; reads go through AAPP::Doc::Plan (Task 3.2) (by P-163, landed `5a102002`)
- R267 2026-11-17 · `t/core/worktree_hooks.t` · DEV-5: the worktree commit fixture expects the Commits entry as the hash alone, no branch (by P-163, landed `0e408bfb`)

---

## ❓ 5. Open Questions (Optional / Gate)
*Use this section ONLY for genuine, unresolved decisions requiring human input. If the design is fully determined, write `*(None — design is fully specified)*`.*
*Do NOT populate with already-decided choices or answer questions yourself.*
* [x] **Question 1 (Logic apart from git):** does P-160 separate every decision from its git question (§2.2), or only the hooks, leaving the rest to P-125 as it writes each test? **Answer:** every decision, in P-160.
* [x] **Question 2 (Accessor home):** do the P-155/P-157 accessors move into `AAPP::Git` (one roof), or do `AAPP::Paths`/`Config`/`State` keep them as thin callers of `AAPP::Git`? **Answer:** they move into `AAPP::Git`: all git under one roof, accessors included.
* [x] **Question 3 (Hook wrappers):** the bash `.githooks/` wrappers call git too; left to P-122, or ported here? **Answer:** ported here: bash runs no git of its own (§2.3).
* [x] **Question 4 (Scrub script):** `scripts/scrub-attribution.sh` is the one-off P-14 trailer migration. Delete it (no adopters yet), or port it onto `AAPP::Git`? **Answer:** left as it is: a standalone script no kit function calls.

---

## 📦 6. Change Log & Refinement History
* **2026-11-15:** Plan implementation completed and archived to done/.
* **2026-11-14 measured (Task 3.1; base `c9bed988` run again back to back on the same machine; processes = forks of the run's own tree, `strace -f`):** Perl run: base 651 tests, 266.9 s wall, 458.3 s CPU, 117.5k processes; P-160 (`966f3788`) 675 tests, 223.3 s, 393.1 s, 37.2k; after DEV-6 and the fork-free wrappers (`c0db7b53`) 30.6k processes, 225.9 s, 400.8 s. Bash suites: base 21 suites 332 tests, 75.3 s, 573.6 s, 72.4k; P-160 19 suites 289 tests, 53.0 s, 395.7 s, 17.8k. P-134's recorded 45.9k came from `/proc/stat`, which missed the plenv shim's processes. The remaining CPU is mostly module loading: about 170 ms per commit with hooks on (pre-commit 92 ms, commit-msg 33 ms, post-commit 44 ms), about 700 such commits per Perl run.
* **2026-11-14:** Plan frozen and activated into ⚡ In Development via freeze-start.
*Tracks how the plan evolved across sessions.*
* **2026-11-14:** Drafted: `AAPP::Git` the only git caller, logic apart from git, git contract tests.
* **2026-11-14:** Q2, Q3 answered: accessors and bash git calls under `AAPP::Git`.
* **2026-11-14:** Q1 answered (every decision); full scope: the `aapp` entry in Perl, the bash kit, `refine` and `matrix` leave here.
* **2026-11-14:** Q4 answered: the scrub script stays as it is.
* **2026-11-14:** Takes from P-122 the Perl entry, `version` and the `AAPP::Tests` bash paths; from P-147 `refine`, `matrix` and their test callers.
* **2026-11-14:** `ARCHITECTURE.md` and `CODEMAP.md` go through P-111's `## Architecture & Codemap` (Task 3.3).
* **2026-11-14:** `AAPP::Git` split into a module family by git action; tests one file per module in `t/core/git/`; return convention `($rc, $value)` with a scalar-context guard; `status` returns records.
* **2026-11-14:** Targets add `Status.pm`, `JSON.pm`, `Start.pm` and the bash suites calling `refine`; F22's hints here.
* **2026-11-14:** Targets add `templates/AGENTS.md` and six skills naming `aapp refine`.
* **2026-11-14:** Required tests: the git contract, the source scan, one pre-commit decision from text.
* **2026-11-14:** Work worktrees and kit mounts (orphan branches) are separate operations.
* **2026-11-14:** `paths.t` and `config.t` follow the moved accessors.
<!-- An implementation review adds `## 🔍 7. Implementation Review` (findings, `aapp review flag`) and
     `## 🧩 8. Review Fixes` (the implementer's answers, `aapp review fix`) here, written on first use.
     Neither is written by hand; `aapp review check <id>` lists what is still open (exit 1), so a
     `pre-done` gate can refuse a plan with open findings or unticked fixes. -->

