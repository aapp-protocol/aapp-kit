# 🐛 Issues: Active Technical Backlog

> **Rows are written by `aapp issue log`, never by hand:** `aapp issue log <sev> <type> [ file <path> [ file <path> ]... ] [ branch <name> ] [ note "<text>" ] "<symptom>"` takes the id and writes the row (queueing for work is a person's step with `aapp issue queue <num>`).
>
> **Active Backlog Only:** Every row below is an unresolved defect or gap. When resolved, issues are relocated to `.plans/done/000-issues-archive.md` and their line, if they were on the work queue (`issues_road_map.md`), goes.

### 📋 Schema & Metadata Specification

* **`#`**: The issue's id, prefixed with `#`: a number (`#1`, `#49`; unpadded positive integers), or a tracker's own key where one keeps the issues (`#PROJ-101`: a capital letter, then capitals or digits, a dash, digits).
* **`Sev` (Severity)**: Technical impact:
  - `Critical`: Breaks core runtime, causes data corruption, or bypasses security/write-guards.
  - `High`: Major functionality failure or unexpected crash.
  - `Medium`: Isolated feature failure, CLI ergonomics, portability issue.
  - `Low`: Formatting, cosmetic, or documentation drift.
* **`Type` (Extensible Domain Taxonomy)**: One word of the project's list, `aapp.issueTypes` (default `CORE`), written in the list's letters; `aapp issue log` refuses any other.
  - **Recommended Core Vocabulary** (for the list):
    - `CORE`: Core execution engine, runtime algorithms, language internals.
    - `CLI`: Command-line interface, argument parsing, terminal output, prompts.
    - `UI`: User interface, web views, components, layout, styling, UX.
    - `DB`: Database, ORM, schemas, migrations, persistent storage.
    - `NET`: Networking, API endpoints, HTTP/gRPC, socket protocols, remote sync.
    - `SEC`: Security, authentication, authorization, write guards, sandboxing.
    - `HOOK`: Git hooks, tool use interceptors, lifecycle plugins.
    - `DOCS`: Documentation, README, user manuals, starter templates.
    - `TEST`: Test suites, regression harnesses, CI/CD pipelines, assertions.
    - `PERF`: Performance, memory leaks, latency, caching, stream buffering.
  - **Your own types**: add them to `aapp.issueTypes` (e.g., `ML`, `AUDIO`, `3D`); `aapp issue log` refuses a type not on the list.
* **`Date`**: Date discovered (`YYYY-MM-DD`).
* **`Location`**: File path and line reference (`path/to/file.ext:123`).
* **`Symptom / Problem`**: What is wrong, in one line of at most 250 characters. **No real data**: nothing copied from a live system (record contents, log lines, identifiers, host names). Real data goes in the note (`aapp issue log … note "<text>"`, or later `aapp issue note <num> "<text>"`), which is kept outside Git and never in this file.
* **`Target Plan / Fix`**: Written by verbs only, never notes: empty until the issue is promoted (`aapp draft <slug> issue <num>` writes `[P-xx](current/…)`) or blocks a plan (`aapp issue hotfix` writes `blocks [P-xx](…)`). A direct fix writes its changelog entry at its first commit (`aapp commit changelog "<what the fix changed>" "<msg>"`), and `aapp issue commit` refuses any other text here.
* **`Status`**: `🟡 Incubated` (recorded, unscheduled) · `🔵 Planned` (promoted to a blueprint) · `🟠 In Progress` (active execution).
  *(Note: `✅ Resolved` does NOT exist in this table; resolved items are relocated to `.plans/done/000-issues-archive.md`).*
* **`Branch`**: The branch the issue's fix must land on. Empty means the development branch (`aapp.devBranch`). Optional, and written by verbs only: leave it empty when logging a row. `aapp issue branch <num> <name>` names a branch; `aapp issue hotfix` names the blocked plan's parent branch, or `<name>` with `branch <name>`. `aapp issue fix` opens on it, `aapp issue close` requires the fix commit in it, and a plan blocked on the issue resumes once that commit is in the plan's parent branch.

---

| # | Sev | Type | Date | Location | Symptom / Problem | Target Plan / Fix | Status | Branch |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| #49 | `Critical` | `CORE` | 2026-09-10 | `lib/cmd_upgrade.sh:19` | `aapp upgrade` clones default branch, but `main` trails `develop`; downgrades Layer 1. |  | 🟡 `Incubated` |  |
| #67 | `Low` | `CORE` | 2026-09-16 | `lib/cmd_ai.sh:287` | AI credits generator derives roster from commit trailers and cannot mechanically extract agents that contributed review without committing. |  | 🟡 `Incubated` |  |
| #127 | `Medium` | `CLI` | 2026-10-12 | `lib/cmd_install.sh` | `aapp install` copies `lib`, `templates`, `tests` and `examples` only: `MANUAL.md` and `CHEATSHEET.md` are not installed, so an installed kit has no manual to open or link to. |  | 🟡 `Incubated` |  |
| #128 | `Low` | `DOCS` | 2026-10-12 | `MANUAL.md` (§13 settings matrix) | The settings matrix omits keys the code reads: `aapp.protectedBranches`, `aapp.templateSync`, `aapp.testCommand`, `aapp.notesRemote`, `aapp.aiNotes`, `aapp.aiNotesGuard`, `aapp.aiAlias`, `aapp.noteTTL`. |  | 🟡 `Incubated` |  |
| #129 | `Medium` | `CLI` | 2026-10-12 | `lib/cmd_init.sh` | `aapp init` has no guard for a repository rooted at the home directory: where `$HOME` is itself a git repository, `init` run from any folder under it that is not in another repository mounts `.plans`, `.agents` and `.githooks` in `$HOME`, writes `ARCHITECTURE.md` and `CHANGELOG.md` there and sets `core.hooksPath`. |  | 🟡 `Incubated` |  |
| #130 | `Low` | `CORE` | 2026-10-12 | `lib/adoption.sh:333-341`, `lib/cmd_init.sh:358` | Two setup advisories read `.plans/ISSUES.md` directly to tell whether it still holds a table, outside the ledger functions of `lib/aapp-lib.sh`. |  | 🟡 `Incubated` |  |
| #143 | `Low` | `CORE` | 2026-10-13 | `templates/blast-radius-guard.sh`, `lib/planning_health.sh` | Guard self-protection covers `.agents/skills/aapp-*` only: the `aapp` start skill (P-87) in `.agents/skills/aapp/` and `.claude/skills/aapp/` is not protected. |  | 🟡 `Incubated` |  |
| #146 | `Low` | `CLI` | 2026-10-13 | `lib/cmd_init.sh` | `aapp init` deletes and recreates every skill directory and its `.claude/skills` link, even when unchanged: an open IDE drops the skills from its prompt until it is reloaded. |  | 🟡 `Incubated` |  |
| #159 | `Medium` | `HOOK` | 2026-10-16 | `templates/aapp-pre-commit` | The pre-commit hook blocks commits on an adopter's own files with language checks (`bash -n`, Python syntax, `php -l`, JSON under `schema/`); adopter checks belong in the local hook (`templates/pre-commit`). |  | 🟡 `Incubated` |  |
| #169 | `Medium` | `HOOK` | 2026-10-18 | `templates/blast-radius-guard.sh` | Tool writes via cross-repo symlinks can silently mutate target repository without physical symlink dereference validation |  | 🟡 `Incubated` |  |
| #174 | `Low` | `CLI` | 2026-10-19 | `lib/cmd_release.sh` | aapp release checks out the release branch for the parity merge and never returns, leaving the checkout on main after a successful release; it should switch back to the branch it started on. |  | 🟡 `Incubated` |  |
| #176 | `Medium` | `CLI` | 2026-10-19 | `lib/cmd_note.sh` | aapp note pull fetches nothing yet reports success when the remote holds only one of refs/notes/commits and refs/notes/ai: one fetch names both refspecs and its failure is hidden by \|\| true. |  | 🟡 `Incubated` |  |
| #189 | `Low` | `CLI` | 2026-10-22 | `lib/aapp-lib.sh` | Changelog entries repeat their own tag or section word when the plan field or fix text carries them: the renderer appends the tag without filtering the text |  | 🟡 `Incubated` |  |
| #192 | `Low` | `TEST` | 2026-10-24 | `lib/AAPP/Tests.pm` | t/test-run reads 'help' as its modifier, so 't/test-run verb help' and 'aapp test verb help' print the usage instead of running t/verb/help.t; select verb names before modifiers or reserve the modifier. |  | 🟡 `Incubated` |  |
| #193 | `Low` | `CLI` | 2026-10-24 | `templates/issues.md`, `templates/done-issues-archive.md` | In a fresh project the issue counter skips the template's example rows, so the first 'aapp issue log' writes a second #1 and 'aapp refine issues' then refuses the ledger as duplicated. |  | 🟡 `Incubated` |  |
| #194 | `Medium` | `CLI` | 2026-10-24 | `lib/cmd_plan.sh` | plan conflict-check (and the activation gate) compare Target Files as literal paths: a pattern such as tests/verbs/start*.sh or lib/docs/verbs/*.md is never matched against another plan's path, so real overlaps pass as disjoint. |  | 🟡 `Incubated` |  |
| #197 | `Low` | `CORE` | 2026-10-27 | `lib/cmd_init.sh` | aapp init mounts the planning worktrees only from origin; with aapp.remote naming another remote it creates new orphan branches instead |  | 🟡 `Incubated` |  |
| #198 | `Low` | `CLI` | 2026-10-27 | `lib/verbs.tsv` | aapp help prints only a one-line description for verbs without a contract (pause, resume, release, push, pull, sync, hooks, init); their tokens are not listed |  | 🟡 `Incubated` |  |
| #200 | `Medium` | `CORE` | 2026-10-28 | `lib/AAPP/Util.pm`, `lib/AAPP/State.pm` | AAPP::Util::plan_number refuses a bare number ('128') although plan IDs are accepted with or without 'P-'; AAPP::State::resolve_plan_path repeats the matching instead of reusing it |  | 🟡 `Incubated` |  |
| #204 | `Medium` | `HOOK` | 2026-10-31 | `lib/AAPP/Hooks/PreCommit.pm` | Perl pre-commit refuses at 20 points without a health.veto event; only Pair 1 and Pair 8 log one (spec: every Pair 1-8 refusal) |  | 🟡 `Incubated` |  |
| #205 | `Low` | `HOOK` | 2026-10-31 | `lib/AAPP/HookDispatcher.pm` | Perl plugin_step logs no hook.dispatch event when it refuses a plugin's newer protocol version (spec: every evaluation logs one) |  | 🟡 `Incubated` |  |
| #206 | `Low` | `HOOK` | 2026-10-31 | `lib/AAPP/HookDispatcher.pm` | Perl HookDispatcher pretty-prints the hook and plugin envelope; hooks need compact JSON, and pretty is slow on large payloads |  | 🟡 `Incubated` |  |
| #207 | `Low` | `HOOK` | 2026-10-31 | `lib/AAPP/Hooks/WriteGuard.pm` | Perl WriteGuard allows at seven exits without a guard.check event (spec: every check, allow or deny, logs one) |  | 🟡 `Incubated` |  |
| #208 | `Low` | `HOOK` | 2026-10-31 | `lib/AAPP/Hooks/CommitMsg.pm` | Perl commit-msg hook refuses a message without any event; the spec has no event for it and wrongly ties commits.decorate to its tests |  | 🟡 `Incubated` |  |
| #210 | `Medium` | `CORE` | 2026-10-31 | `lib/AAPP/HookDispatcher.pm` | Perl execute_with_watchdog writes a plugin's stdin payload raw, not UTF-8: non-ASCII text (é) reaches the plugin as a broken byte |  | 🟡 `Incubated` |  |
| #214 | `Medium` | `BUG` | 2026-11-04 | `lib/AAPP/Runner/Status.pm` | aapp status ignores queued group members: plans_road_map.md order is skipped for members nested under their group, and the Overview Roadmap shows the first three plans in file order |  | 🟡 `Incubated` |  |
| #220 | `Medium` | `BUG` | 2026-11-06 | `lib/AAPP/Runner/Plan/Commit.pm` | aapp plan commit refuses an edit of a group's Members & Order list while the group is in development; the order list has no gate (the bash refine allows it) |  | 🟡 `Incubated` |  |
| #225 | `Low` | `CORE` | 2026-11-12 | `lib/AAPP/Attribution.pm`, `lib/AAPP/Adoption.pm`, `lib/AAPP/Runner/Ai.pm` | aapp.aiAttribution, aapp.syncWorktrees and aapp.protectedBranches defaults are literals outside AAPP::Constants |  | 🟡 `Incubated` |  |
| #230 | `Low` | `BUG` | 2026-11-12 | `lib/AAPP/Config.pm` | AAPP::Config::unset runs git config --unset, which refuses a multi-valued key (aapp.allowPath): exit 5, the key stays; --unset-all removes every value |  | 🟡 `Incubated` |  |
| #233 | `Medium` | `CLI` | 2026-11-15 | `lib/AAPP/Runner/Help.pm` | aapp help <verb> prints the contract's markdown raw: every form of the verb on one line (957 characters for issue), paragraphs unwrapped and full of backticks |  | 🟡 `Incubated` |  |
| #234 | `Low` | `PERF` | 2026-11-15 | `lib/AAPP/Hook/PreCommit.pm` | PreCommit loads all 18 hook/kit modules unconditionally on every commit (~170ms compile cost); lazy-loading modules on first use would cut commit latency on low-resource VPS hosts |  | 🟡 `Incubated` |  |
| #242 | `Low` | `BUG` | 2026-11-18 | `lib/AAPP/Plan.pm` | plan commit on a group warns 'Wide character in print': group_stamp writes the decoded ARCHITECTURE.md blob to a temp file without a UTF-8 layer |  | 🟡 `Incubated` |  |
| #251 | `Medium` | `CORE` | 2026-11-19 | `lib/AAPP/CommitEngine.pm` | no lock serialises verbs writing in .plans: a draft during a long done can rewrite ISSUES.md, the archive ledger, plans_road_map.md or pickup.md from a stale read and lose the other's change | [P-178](aborted/P178-plans-write-lock.md) | 🟡 `Incubated` |  |
| #253 | `Low` | `DOCS` | 2026-11-20 | `docs/reference/16-group-amendments.md` | 16-group-amendments.md still uses 'aapp refine <amend-id>' and the removed amendments member; its commands and roles predate plan amend group |  | 🟡 `Incubated` |  |
| #260 | `Low` | `CLI` | 2026-11-21 | `lib/AAPP/Runner/Plan.pm` | plan rename refuses a long slug with its own generated commit subject over aapp.subjectMaxLen; the verb writes the subject, so it should fit it |  | 🟡 `Incubated` |  |
| #262 | `Low` | `DOCS` | 2026-11-21 | `CONTRIBUTING.md` | CONTRIBUTING.md says two suites run before every commit but its table lists one command |  | 🟡 `Incubated` |  |
| #263 | `Low` | `DOCS` | 2026-11-21 | `docs/recipes/plugins-and-hooks/02-custom-pre-gate-hooks.md` | recipe 02's compliance gate runs gitleaks protect --staged and counts untracked files at pre-done, where nothing is staged for the plan |  | 🟡 `Incubated` |  |
| #266 | `Low` | `CORE` | 2026-11-21 | `lib/AAPP/Runner/Note.pm` | notes.rewriteRef names refs/notes/ai before the ref exists, so git warns 'notes ref refs/notes/ai is invalid' on every amend and rebase |  | 🟡 `Incubated` |  |
| #270 | `Low` | `DOCS` | 2026-11-22 | `CHEATSHEET.md` | CHEATSHEET.md lists aapp refine <id> "<msg>" and other aapp refine forms; the verb is gone (Unknown command), the live form is aapp plan commit |  | 🟡 `Incubated` |  |
| #272 | `Low` | `GAP` | 2026-11-22 | `lib/AAPP/Runner/Plan/Start.pm` | aapp plan start refuses a 🟥 Blocked plan even when its Blocked On names only closed issues (line left after the issue closed); start could unblock it as a fallback |  | 🟡 `Incubated` |  |
| #273 | `Low` | `GAP` | 2026-11-22 | `lib/AAPP/Runner/Plan/Start.pm`, `templates/skills/aapp-start/SKILL.md` | aapp plan start on a plan already ⚡ In Development still adds a §6 Change Log line and a plans commit; a restart should only check its protocol block and scratch file, and the aapp-start skill should tell the agent to continue development |  | 🟡 `Incubated` |  |
| #274 | `Low` | `BUG` | 2026-11-22 | `lib/AAPP/Hooks/CommitMsg.pm` | a commit subject over the length limit warns 'Wide character in print' at CommitMsg.pm line 74: STDERR has no UTF-8 layer for the 👉 refusal lines |  | 🟡 `Incubated` |  |
| #275 | `Medium` | `BUG` | 2026-11-22 | `lib/AAPP/Runner/Init.pm` | aapp init commits the plans worktree with 'git add .': another session's uncommitted plan edits, and pickup/ files when .plans/.gitignore lacks pickup/*, go into its chore commit |  | 🟡 `Incubated` |  |
| #279 | `Low` | `CLEANUP` | 2026-11-22 | `lib/AAPP/Plan.pm`, `lib/AAPP/MiniPlan.pm`, `lib/AAPP/Runner/Plan/Closes.pm`, `lib/AAPP/Runner/Plan/Draft.pm` | 15 calls pass a fourth 'insert after' field name to AAPP::Plan::write_plan_field, which takes three and lets set_field place the field by %FIELDS; drop the stray argument |  | 🟡 `Incubated` |  |
| #280 | `Low` | `BUG` | 2026-11-23 | `lib/AAPP/Logger.pm` | print_msg warns 'Wide character in printf' (Logger.pm line 83) when a message holds non-ASCII text such as a heading with an emoji: STDERR has no UTF-8 layer |  | 🟡 `Incubated` |  |
| #287 | `Medium` | `BUG` | 2026-11-23 | `lib/AAPP/Plan.pm`, `lib/AAPP/Runner/Plan/Block.pm` | plan block on an incubator plan sets BLOCKED, so tdd and freeze refuse it (refuse_unless_incubator) and unblock refuses while the issue is open: its design work stops; the tdd refusal also says 'can be frozen' |  | 🟡 `Incubated` |  |
| #290 | `Low` | `DOCS` | 2026-11-25 | `docs/reference/04-plugin-and-hook-engine.md` | 04-plugin-and-hook-engine.md hook table omits 11 hooks the code fires (post-active, post-ai-mode, post-amend, post-commit, post-issue, post-land, post-pickup, post-release, post-restore, post-tdd, pre-release); post-ai-mode is in no doc |  | 🟡 `Incubated` |  |
| #291 | `Low` | `CORE` | 2026-11-25 | `lib/AAPP/Health.pm` | Health conflict check reads Plan ID with its own regex on raw lines (id_of) instead of AAPP::State::plan_id; a second header parser |  | 🟡 `Incubated` |  |
| #297 | `Low` | `TEST` | 2026-11-27 | `t/core/install.t` | test_skill_frontmatter asserts the retired skills aapp-freeze-start, aapp-active, aapp-hooks are gone: a test naming an old form breaks the clean break; drop the check |  | 🟡 `Incubated` |  |
| #298 | `Low` | `DOCS` | 2026-11-28 | `lib/verbs.tsv` | push, pull and sync have no verb contract in lib/verbs.tsv, so 'aapp help push' prints no form while their refusals point to it |  | 🟡 `Incubated` |  |
| #299 | `Low` | `CORE` | 2026-11-28 | `lib/AAPP/Git/Tree.pm`, `lib/AAPP/Plan.pm`, `lib/AAPP/Issue.pm` | group_merge_parent and group_done_prepare both call _merge_in -> Tree::merge without -m, producing identical 'Merge branch ... into ...' messages for two different lifecycle operations |  | 🟡 `Incubated` |  |
| #300 | `Low` | `CORE` | 2026-12-12 | `docs/reference/14-agent-skills-and-slash-commands.md` | The /aapp-pause row gives the old 'aapp pause [shared] [reason]' form; the command is 'aapp pause hold [ shared ] [ reason "<text>" ]'. |  | 🟡 `Incubated` |  |
| #301 | `Medium` | `CORE` | 2026-12-12 | `lib/AAPP/Runner/Amend.pm` | 'aapp amend request <pid> heading' records a heading that names no section of the group plan (one without its path suffix); only 'decision' refuses it, after approval. |  | 🟡 `Incubated` |  |
| #310 | `Medium` | `CORE` | 2026-12-15 | `lib/AAPP/Runner/Plan/Done.pm` | done archives a plan with no §3 task ticked: only Required Tests boxes and review tasks are checked |  | 🟡 `Incubated` |  |
| #312 | `Low` | `CORE` | 2026-12-19 | `lib/AAPP/Plan.pm` | ig_decide reports "has no plan worktree: its commits are on the development branch already" whenever a plan has no worktree and integrate is requested, even if the plan is still unstarted or unimplemented in current. |  | 🟡 `Incubated` |  |
| #314 | `Low` | `CORE` | 2026-12-22 | `lib/AAPP/Issue.pm`, `lib/AAPP/Plan.pm` | today's date as the ledgers write it has several copies (AAPP::Issue::today, AAPP::Plan::today, inline strftime in Review.pm and TestRepo.pm); no one accessor |  | 🟡 `Incubated` |  |
| #315 | `Low` | `CORE` | 2026-12-22 | `lib/AAPP/Plan.pm` | archived_file scans done/ and release/*/plans/ itself: a second matcher beside the resolver's done and release scopes (P-170) |  | 🟡 `Incubated` |  |
| #325 | `Low` | `CORE` | 2026-12-25 | `lib/AAPP/Plan.pm` | aapp done with an integration word on a plan without a plan worktree refuses (has no plan worktree); there is nothing to integrate, so done should archive the plan, skip integration and warn |  | 🟡 `Incubated` |  |
| #327 | `Medium` | `CORE` | 2026-12-25 | `lib/AAPP/Rebase.pm`, `lib/docs/verbs/plan.md` | aapp plan rebase on a conflicting commit names only the files and says the rebase was undone: no conflicting lines, no commit it clashed with, no way forward; its help says a conflicting rebase stops with the commands to finish |  | 🟡 `Incubated` |  |
| #332 | `Medium` | `CORE` | 2026-12-27 | `lib/AAPP/Hooks/PreCommit.pm` | a plain aapp commit accepts an approved request's file with other files; the request stays approved, not committed |  | 🟡 `Incubated` |  |
| #333 | `Medium` | `CORE` | 2026-12-27 | `lib/AAPP/Implemented.pm` | atomic commit mode: ticking the last task makes the plan Implemented before its one code commit, which is then refused |  | 🟡 `Incubated` |  |
| #339 | `Low` | `CORE` | 2026-12-27 | `lib/AAPP/Hook.pm` | The post-issue line in the hook events catalog names withdraw, which no action sends, and leaves out abort, unqueue, commit, branch and note | [P-247](current/P247-on-freeze-and-on-done-hooks.md) | 🔵 `Planned` |  |
