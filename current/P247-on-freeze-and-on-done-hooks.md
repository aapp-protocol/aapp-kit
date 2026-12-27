# 🗺️ Plan P-247: On Freeze And On Done Hooks
* **Created:** 2026-12-27
* **Last Refined:** 2026-12-27
* **Target Issue:** #339
* **Plan ID:** P-247
* **Changelog:** Added: on-freeze, on-done and on-pickup action delegates; every hook run, its exit code and a failure's output in aapp.logFile, set on the first run
* **Commit Mode:** microcommits
* **Changelog Mode:** plan
* **Status:** ⚡ In Development
* **Base:** `61c6b923` (develop)
* **Worktree:** .workspace/P247 (plan/P247-on-freeze-and-on-done-hooks)
* **Commits:** `b1243c01`, `186ef2d4`, `05d8ef5a`, `31495ce6`, `399a49bf`, `b0d5d324`, `5747016c`, `1ecfc925`
<!-- AAPP-PROTOCOL:START v0.9.0 -->
<!-- AAPP-INVARIANTS v0.9.0 -->
> ### ⚡ Critical Execution Invariants (Read Before Writing Code)
> 1. **Blast Radius Lock**: You are strictly confined to the files listed under `### 📂 Target Files`. If write-guard refuses an edit, **do NOT bypass it** with shell scripts or sed — ask the user to add the file to Target Files first.
> 2. **Changelog Requirement**: Every commit touching source code **must** update `CHANGELOG.md` (or `.plans/CHANGELOG.md`). Run syntax checks and automated tests *before* updating the changelog.
> 3. **Attribution Trailer**: Respect configured repo attribution (`git config aapp.aiAttribution`: `none | lax | strict | notes`). When operating in `lax` or `strict` mode, AI commits must carry standard emailless semantic trailers (`AI-Agent:`, `AI-Vendor:`, `AI-Model:`). Synthetic emails are forbidden.
> 4. **Plan-Bound Commits**: Commit implementation with `aapp commit [ note "<text>" ] [ agent <Agent> vendor <Vendor> model <Model> ] "<msg>"` (or set `AAPP_AGENT_*`) so the plan records its commits. Never stage or commit the plan file yourself — the helper commits it alone. `aapp done` archives only recorded work.
> 5. **Mid-Execution Bugs**:
>    - *Non-blocking* (a bug, gap or stale text, including outside your Target Files): do not fix it; log it as an issue (`aapp issue log <sev> <type> file <path> [ file <path> ]... "<symptom>"`) and continue your plan.
>    - *Blocking and unrelated to this plan's change* (even in one of your own Target Files): run `aapp issue hotfix file <path> [ file <path> ]... "<symptom>"` (`plan` after `hotfix` when it clearly needs its own plan) and stop; it logs the issue, queues it and blocks this plan (in a single checkout it also stashes your uncommitted work in those files). The fix runs in the main checkout (`aapp issue fix next-blocker`).
>    - *Caused by this plan's change, or in code it must rewrite anyway*: that is plan work; fix it here.
> 6. **User Documentation Sync**: If your implementation introduces or alters user-facing behavior, CLI commands/options, configuration flags, or operational workflows, you **must** update documentation in accordance with the locations and conventions defined in `.agents/PROJECT.MD` (e.g. `MANUAL.md`, `README.md`, or `docs/`). End users and adopters must never be left guessing about new or changed system behavior. Documentation files and `.agents/PROJECT.MD` are always-allowed workspace invariants.
> 7. **Architecture & Codemap Sync**: If your implementation introduces new files, functions, CLI verbs, or alters architectural boundaries, you **must** update `ARCHITECTURE.md` and `.agents/CODEMAP.md` (or repo-root `CODEMAP.md`). Both files are always-allowed workspace invariants. A group member (`* **Group:**`) leaves both to its group plan's `## Architecture & Codemap` section, which the group's `done` applies.
> 8. **Fail-Closed Invariant**: Silent fallbacks (`|| true`, `|| pwd`, unchecked defaults, empty catch blocks) are strictly prohibited. Every operation must fail closed with a clear diagnostic unless a fallback is explicitly justified in code comments and registered under §2's Fallback Inventory.
> 9. **Execution Scratchpad (Optional Helper)**: Use `.plans/pickup/scratch/<plan-id>.md` as a shared working board when a task benefits from it—jotting notes, edge cases, or breaking a large §3 task into micro-tasks to resume across sessions or delegate to subagents (tick the §3 task only once its micro-tasks are verified). Check it when resuming if non-empty, and update its `Handoff State` before yielding. Out-of-scope findings still follow Invariant 5 at once, and anything that must last goes into the plan or a commit before done/abort removes the file; never cite the scratch file in a plan, a commit or the changelog.
> 10. **Project Rules**: Apply every rule in `.agents/PROJECT.MD` while implementing: its conventions, checks and documentation targets bind this plan as much as the invariants above.
<!-- AAPP-PROTOCOL:END -->

---

## 1. Context & Architectural Goal
`start`, `refine`, `sync`, `release` and the landing have an `on-*` action delegate: a handler that runs inside the transaction, after the kit's writes and before their commit, and whose refusal rolls everything back. `freeze` and `done` have only `pre-*` and `post-*`: a team cannot add a file to the freeze commit, or refuse a done once the archive is written (the last point where a refusal still costs nothing).

Goal:
1. **`on-freeze`**: after the lock is written, before the freeze commit; a refusal restores the plan file.
2. **`on-done`**: before the archive and ledger writes, after the landing; the handler may do any of the work itself, and a refusal runs the archive's own undo (files back, landing undone).
3. **`on-pickup`**: ideas come in from wherever a handler takes them (a web form, a tracker, private material in `.plans/pickup/`), on `pickup list` and inside every pickup command that commits; the kit checks the lines as `pickup commit` does, and a failing handler never blocks a local idea.
4. **Hook failures are logged**: every handler run, with its exit code and, on a failure, its error output, lands in `aapp.logFile`, which the kit sets on the first handler run when no level sets it.
5. **Hooks honing (#339)**: the event lists say what the kit sends: the `post-issue` catalog line and its payload table name the actions issue really sends; the registry template, CHEATSHEET.md and the hook reference list every `on-*` event, none that does not exist.

`post-issue` stays one event for every issue action: its `data.event` names the action, and a handler switches on it.

---

## 2. Technical Blueprint

### 2.1 `on-freeze`
- `AAPP::Runner::Plan::Freeze`: after `set_status` (or the Blocked On rewrite) and `change_log_add`, before `plans_commit`, `hook('on-freeze', gate_data($pf, $pid))`. Non-zero: the plan file is restored from a snapshot taken before the writes, nothing is committed, and the refusal is `on-freeze action delegate failed for '<pid>'.` (as `on-start`'s).
- `freeze-start`: the lock and the start are one commit (`plan(start): freeze and activate …`). `on-freeze` runs there before `on-start`, in `AAPP::Runner::Plan::Start::in_place` (single checkout) and `AAPP::Plan::start_in_worktree` (worktree), only when `$freeze` is set; its refusal takes the same way back as `on-start`'s (`rollback` / `wt_fail`).
- `data`: `gate_data` (plan id, plan file, Target Files), as `pre-freeze`.

### 2.2 `on-done`
- `AAPP::Runner::Plan::Done::archive`: after the landing and the snapshot of the files the archive changes (`%snap`, `$undo`), before `plan_move` and every archive, ledger, issue and queue write, `hook('on-done', $data)`. Non-zero: `$undo->("on-done action delegate failed for '<pid>'; the plan and ledgers are restored.")`, the path every later failure there already takes (files restored, the landing's ref rolled back); the snapshot is taken first, so a handler's own writes to those files go back too.
- The handler may do any of the work itself (its own ledger, a release note, a copy of the plan); the kit's writes follow it.
- It runs wherever `archive` runs: plan and group done. The archived-plan retry (`done <id>` on an archived plan, integration only) writes no archive and fires no `on-done`. A mini plan's close (`aapp issue close`) keeps its own path: no `on-done`.
- `data`: the `pre-done` data, with the landed commit (`commit_sha`) and the integration mode.

### 2.3 `on-pickup`
- One helper, `AAPP::Runner::Pickup::pull($event)`: snapshots `pickup.md`, runs `hook('on-pickup', {command: "pickup", event: <command>})`, then checks the file with `AAPP::Runner::Pickup::Commit::check_lines`. A handler that fails, or lines that fail the check, put the snapshot back with one warning naming the handler or the line; the command goes on.
- Inside the commands: `AAPP::Runner::Pickup::commit` calls `pull` before its `plans_commit`, so the pulled lines land in the command's own commit (`pickup(add): …`).
- On `pickup list`: `pull('list')` runs first; when it changed `pickup.md`, the kit commits it alone as `pickup(pull): <n> ideas`, then lists.
- `AAPP::Hook::default_mode`: `on-pickup` defaults to `notify` (the other `on-*` stay `gate`).

### 2.4 Hook runs in the log
- Every handler run already writes one `[EVENT]` JSON line to `aapp.logFile`: the `hook dispatch` event (`AAPP::Logger::log_event`). That line gains `exit` (the handler's exit code) and, on a failure, a veto or a timeout, `stderr`: the handler's error output as one JSON string (newlines escaped), cut to its last 500 characters. One run, one line; no second format.
- The first handler run with `aapp.logFile` absent at every level sets it in the repository's config to `aapp.log` (in the common Git directory) and prints one notice naming the file. A value set to empty stays off: the person chose no log.
- `examples/hooks/event-logger.sample` writes where the kit logs: a relative `aapp.logFile` is taken from the common Git directory (`git rev-parse --git-common-dir`), as the kit takes it, not from the current directory; with the key set on the first run, its JSON lines land in the one log.

### 2.5 Catalog and lists (#339)
- `AAPP::Hook` catalog: `on-freeze` and `on-done` under Action Delegates; the `post-issue` line names `log, queue, unqueue, fix, close, hotfix, abort, commit, branch, note`.
- `docs/reference/09-event-telemetry.md` §`post-issue`: the Withdraw row becomes Abort (`"abort"`, `issue_id`, `reason`); rows for Commit (`issue_ids`, `commit_sha`), Branch (`issue_id`, `branch`, `commit_sha`) and Note (`issue_id`, `author`, `date`).
- `templates/skills/aapp-hooks/registry.tsv` event comment: `on-freeze`, `on-done`, and the missing `on-release`.
- CHEATSHEET.md hook tiers: the `on-*` row names `on-start`, `on-freeze`, `on-done`, `on-refine`, `on-sync`, `on-integrate`, `on-release`, `on-pickup` (drops `on-digest`, which does not exist).
- `docs/reference/04-plugin-and-hook-engine.md`: the event table and the diagram gain both events.

### 🔄 Migration & Compatibility Strategy
- **Compatibility Mode**: `Clean Break` (Default)
- **Fallback Inventory**: `None (Clean Break)`: new events only; no event is renamed.

---

## 🔨 3. Implementation Steps & Execution Checklist
*Phased progression checklist. Mark tasks completed (`[x]`) as you progress so any interrupted or resumed session knows exactly where to pick up.*

### Phase 1: Tests first
- [ ] Task 1.1: `t/verb/plan/freeze.t`: `test_on_freeze_refusal_restores_plan` (a refusing `on-freeze` leaves the plan unfrozen and no commit) and `test_on_freeze_runs_before_commit` (the handler's plan edit is in the freeze commit).
- [ ] Task 1.2: `t/verb/plan/freeze-start.t`: `test_on_freeze_refusal_starts_nothing` (no lock, no worktree, no commit; `on-start` not run).
- [ ] Task 1.3: `t/verb/plan/done.t`: `test_on_done_refusal_restores_archive` (plan back in current/, ledgers unchanged, branch not landed) and `test_on_done_runs_before_archive` (the handler sees the plan still in current/ and the branch landed; its edit to a plans-worktree file is in the done commit).
- [ ] Task 1.4: `t/verb/pickup.t`: `test_on_pickup_lines_join_the_commit` (a handler's idea is in the `pickup(add)` commit), `test_on_pickup_on_list_commits_pull` (`pickup(pull)` before the list), `test_on_pickup_bad_line_restored` (a line failing the check is put back; the local idea still commits), `test_on_pickup_failure_never_blocks` (a failing handler: warning, idea committed).
- [ ] Task 1.5: `t/core/hooks.t`: `test_hook_run_logged` (one JSON line per run: status and exit code; a failure's error output as one escaped string) and `test_log_file_set_on_first_run` (absent key set to `aapp.log`; an empty value left off); `test_event_logger_sample` follows: with the key unset, the first run sets it and the sample's line lands in the common directory's `aapp.log`.

### Phase 2: Core Implementation
- [ ] Task 2.1: §2.1 in `lib/AAPP/Runner/Plan/Freeze.pm`, `lib/AAPP/Runner/Plan/Start.pm` and `lib/AAPP/Plan.pm`.
- [ ] Task 2.2: §2.2 in `lib/AAPP/Runner/Plan/Done.pm`.
- [ ] Task 2.3: §2.3 in `lib/AAPP/Runner/Pickup.pm` and `lib/AAPP/Runner/Pickup/List.pm`; `on-pickup`'s default mode in `lib/AAPP/Hook.pm`.
- [ ] Task 2.4: §2.4 in `lib/AAPP/HookDispatcher.pm`.
- [ ] Task 2.5: §2.5 catalog in `lib/AAPP/Hook.pm`.

### Phase 3: Verification & Documentation
- [ ] Task 3.1: Contracts: `lib/docs/verbs/plan.md` (effects, refusals, the Phase 1 test lines), `lib/docs/verbs/group.md` (done's events), `lib/docs/verbs/pickup.md` (`on-pickup`, the pull commit), `lib/docs/core/hooks.md` (the log lines).
- [ ] Task 3.2: `docs/reference/03-configuration-matrix.md`: `aapp.logFile` is set on the first hook run; empty keeps it off. `docs/reference/02-cli-commands-and-verbs.md` (pickup): `on-pickup` feeds ideas, private material in `.plans/pickup/` included.
- [ ] Task 3.3: §2.5 lists: `docs/reference/09-event-telemetry.md`, `docs/reference/04-plugin-and-hook-engine.md`, `templates/skills/aapp-hooks/registry.tsv`, `CHEATSHEET.md`.
- [ ] Task 3.4: `ARCHITECTURE.md`: the lifecycle hooks name both delegates.
- [ ] Task 3.5: Run `./aapp test strict quiet`; verify the `CHANGELOG.md` entry.
- [ ] Task 3.6: Log every finding outside the Target Files as an issue (`aapp issue log`); none stays in chat only.

---

## 💥 4. Blast Radius & System Boundaries
*Defines exactly what files may be modified or created. Serves as a strict boundary wall for execution.*

### 📂 Target Files (Modifications & Additions)
> **Rule for Execution Agent:** You are strictly forbidden from modifying any files outside of this explicit list without prior human approval.
>
> **Authoring rule:** the **first** `backticked path` on a line is the target. Everything after it is prose — the pre-commit hook ignores it, so naming another file in a description does *not* grant access to it. To add a second file, give it its own line. (`NEW FILE` and similar markers are skipped, so the path after them is used.)
- [ ] `lib/AAPP/Runner/Plan/Freeze.pm` -> `on-freeze` before the freeze commit.
- [ ] `lib/AAPP/Runner/Plan/Start.pm` -> `on-freeze` in a single-checkout freeze-start.
- [ ] `lib/AAPP/Plan.pm` -> `on-freeze` in a worktree freeze-start.
- [ ] `lib/AAPP/Runner/Plan/Done.pm` -> `on-done` before the done commit.
- [ ] `lib/AAPP/Hook.pm` -> catalog: the new delegates, the `post-issue` actions; `on-pickup`'s default mode.
- [ ] `lib/AAPP/Runner/Pickup.pm` -> `pull`, called from `commit`.
- [ ] `lib/AAPP/Runner/Pickup/List.pm` -> `pull('list')` and the `pickup(pull)` commit.
- [ ] `lib/AAPP/HookDispatcher.pm` -> hook runs in the log; `aapp.logFile` set on the first run.
- [ ] `t/verb/pickup.t` -> `on-pickup` cases.
- [ ] `t/core/hooks.t` -> log cases.
- [ ] `examples/hooks/event-logger.sample` -> a relative `aapp.logFile` from the common Git directory.
- [ ] `lib/docs/verbs/pickup.md` -> `on-pickup`, the pull commit.
- [ ] `lib/docs/core/hooks.md` -> the log lines.
- [ ] `docs/reference/03-configuration-matrix.md` -> `aapp.logFile`.
- [ ] `docs/reference/02-cli-commands-and-verbs.md` -> pickup: `on-pickup`.
- [ ] `t/verb/plan/freeze.t` -> `on-freeze` cases.
- [ ] `t/verb/plan/freeze-start.t` -> `on-freeze` refusal case.
- [ ] `t/verb/plan/done.t` -> `on-done` cases.
- [ ] `lib/docs/verbs/plan.md` -> effects, refusals, test lines.
- [ ] `lib/docs/verbs/group.md` -> done's events.
- [ ] `docs/reference/09-event-telemetry.md` -> `post-issue` actions and payloads.
- [ ] `docs/reference/04-plugin-and-hook-engine.md` -> event table and diagram.
- [ ] `templates/skills/aapp-hooks/registry.tsv` -> event comment.
- [ ] `CHEATSHEET.md` -> hook tiers.
- [ ] `ARCHITECTURE.md` -> lifecycle hooks.

### 🛑 Out of Bounds (Do Not Touch)
- [ ] `lib/AAPP/Runner/Pickup/Commit.pm` -> its line check is called as it is (P-248 and #340 own its staging).
- [ ] `.agents/skills/aapp-hooks/registry.tsv` -> the project's own registry; the template is the source.

### Amendments
- **R1** 2026-12-27 · P-247 · `lib/AAPP/Tests.pm` · one test helper registers a shell hook handler, for the on-freeze, on-done and on-pickup tests — committed
- **DEV-1** 2026-12-27 · on-done data carries the existing commit_hash key (not commit_sha) plus integrate, reusing pre_done_data's shape
- **R2** 2026-12-27 · P-247 · `lib/AAPP/Constants.pm` · DEFAULT_LOG_FILE: the aapp.logFile value set on the first handler run — committed

---

## ❓ 5. Open Questions (Optional / Gate)
*Use this section ONLY for genuine, unresolved decisions requiring human input. If the design is fully determined, write `*(None — design is fully specified)*`.*
*Do NOT populate with already-decided choices or answer questions yourself.*
* [x] **Question 1 (`pre-issue` gate):** left out: the issue tracker plugin is asked before each issue action writes anything, and its refusal changes nothing; it already gates, imports and exports issues. Decided 2026-12-27.
* [x] **Question 2 (`on-freeze` in freeze-start):** it runs, before `on-start`, in the one freeze-start transaction. Decided 2026-12-27.
* [x] **Question 3 (an `on-done` handler's own changes):** tracked files it changes in the plans worktree go into the done commit, as an `on-refine` handler's edit lands in the draft's commit. Decided 2026-12-27.

---

## 📦 6. Change Log & Refinement History
* **2026-12-27:** Plan frozen and activated into ⚡ In Development via freeze-start.
*Tracks how the plan evolved across sessions.*
* **2026-12-27:** Drafted: `on-freeze`, `on-done`, #339.
