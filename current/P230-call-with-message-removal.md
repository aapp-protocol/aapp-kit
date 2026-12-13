# 🗺️ Plan P-230: Call With Message Removal
* **Created:** 2026-12-12 | **Last Refined:** 2026-12-12
* **Target Issue / Milestone:** none
* **Plan ID:** P-230
* **Changelog:** Changed: every function returns its message to its caller; one `print_msg` prints and logs it, its tag from the return code and the command named, by `aapp.verbosity`
* **Commit Mode:** microcommits
* **Changelog Mode:** plan
* **Status:** ⚡ In Development
* **Base:** `06743aa9` (feature/cli-grammar-standardization)
* **Worktree:** .workspace/P230 (plan/P230-call-with-message-removal)
* **Group:** P-204
* **Commits:** `038823a2`, `681a5fc3`, `75c051fa`, `24abdc08`, `84a74130`, `2f334c06`, `b98ede0e`, `d148929c`, `12b82d0e`, `3b5becfc`, `fe6f2986`, `d6d3acb6`, `0394abc8`, `88a44533`, `02963abd`, `10b5f611`, `2705c2ff`, `ca5178c6`, `1cdda5ed`, `b04cf330`, `782a3013`, `fa63e914`, `ab94c900`, `b2b02b47`, `72168418`, `501323b2`, `b870f671`, `29b1546d`, `da7b4362`, `a3e73821`, `b4d44075`, `0fb207a0`, `6122a88a`, `bb0ea684`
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
While group P-204 moved each command to the result renderer, the kit kept two output paths. Engine functions print their own lines (about 580 `print_msg` calls with a hand-picked tag, and about 550 direct `print STDERR` / `print STDOUT` lines, the hooks' banners among them); `AAPP::Util::call_with_message` catches that text and rebuilds a message and notices from the `[ ERROR ]` and `[ <LEVEL> ]` tags, and `AAPP::Runner::Plan::outcome` (with `AAPP::Runner::Issue::outcome`) builds a result from it. A result built from parsed log text breaks silently when the line format changes, and a message has no trace of the command that made it.

**Goal:** one message path. Every function returns its rc and its message to its caller and never prints; the caller prints what it receives through the one `AAPP::Logger::print_msg`, which derives the tag from the rc, names the command, and prints and logs by a verbosity level. Views (the status board, help, list tables, the JSON document, the test stream) are data the renderer prints. `call_with_message`, both `outcome`s and the result's notice helpers leave the kit.

---

## 2. Technical Blueprint

### 2.1 The one message line
- **`print_msg($rc, $message, $level)`** in `AAPP::Logger` is the only function that prints a message and the only one that logs it. `$message` may hold several lines (continuations indented by three spaces, as today); `''` prints nothing.
- **The tag comes from the rc**, never from the caller: `RETURN_FAIL`, `RETURN_ERROR`, `RETURN_DENY`, `RETURN_NOT_FOUND` give `ERROR`; `RETURN_WARN` (new in `AAPP::Constants`, in `%EXIT_FOR` with exit 0: the step went on, with a warning) gives `WARN`; `RETURN_OK` gives `NOTICE` at level 0 and `INFO` at level 1. The rc is also what tells the caller to go on to its next step or to return.
- **The line:** `[ TAG ] [ <command>:<word> ] <message>`: the command as the dispatcher read it (`plan:freeze`, `issue:log`, `status` for a command without a word), set once by `AAPP::Runner` before the command runs; a hook sets its own name (`pre-commit`, `commit-msg`, `write-guard`). `ERROR` and `WARN` lines go to stderr, `NOTICE` and `INFO` to stdout, as today.
- **The log line** is the time, then the printed line: `<YYYY-mm-dd HH:MM:SS> [ TAG ] [ <command>:<word> ] <message>`, written once by `print_msg`; no emoji, as today.
- **The levels:** level 0 is the command's final message, level 1 every step's message on the way. `aapp.verbosity` (`0` or `1`; its default `DEFAULT_VERBOSITY` = 1 in `AAPP::Constants`) decides what is printed and logged: at 0 only level 0, at 1 both. The trailing `quiet` flag is verbosity 0 for that run; there is no second flag. Under `quiet` the final message is printed (today `quiet` also hides it).
- **Under `json`** the step lines go to stderr, warnings among them, so stdout holds the one document (P-204 §2, A declared stream). The envelope's `notices` object leaves; it gains `state`, the final rc's tag in lowercase: `notice` (a clean success), `warning` (`RETURN_WARN`: a step warned and the command went on; exit 0) or `error` (the error document). The document's `message` is the command's own final message; a reader checks `state` every time. Removing `notices` raises the document's `version` to `2.0`, by `docs/reference/08-output-json.md`'s own rule.
- **A warning travels up like a refusal:** a command that went on after a step's `RETURN_WARN` returns `RETURN_WARN` as its final rc.

### 2.2 Every function returns its message
- **Actions** (a step that changes something or checks something) return `(rc, $message)`: `''` when the step has nothing to say. **Queries** (a step that answers a value) return `(RETURN_OK, $value)`, or `(rc, $message)` when they fail (P-204 §2, a failure travels as `(RETURN_FAIL, $message)` up to the result). A query that would warn and go on returns `(RETURN_WARN, $message)`; its caller prints the message and takes the default.
- **A caller prints what it receives, never what it makes itself:** as each step returns, the caller prints its message with `print_msg($rc, $message, 1)` and goes on or returns by the rc; or, where its own caller must decide, it passes the message up unprinted. A command's final message is its result's `message`, printed at level 0 by the renderer.
- **Every `print_msg('ERROR', …)` becomes a returned refusal** (each is a failure path already); no tag string stays in the code. A scan test keeps it so (§2.4).

### 2.3 Messages and views
- **Messages** go through `print_msg`: every step's line, the progress of `init`, `install`, `uninstall`, `upgrade`, `develop`, `release`, `sync`, `offline` and `pause`, and the hooks' banners (`PreCommit`, `PreCommitDevelop`, `CommitMsg`, `PostCommit`, `PostRewrite`, `WriteGuard`, `HookDispatcher`, the `aapp` entry's guard lines).
- **Views** are data the renderer prints: the status board, the help pages, the list tables (issue, pickup, plugins, hooks, group info and list, companion list), the JSON document, and the TAP stream of `aapp test` (a declared stream, P-204 §2). The result is `{ rc, message, data, view }`: `view` the lines of the command's view, printed by the renderer in text mode as they are (no tag), left out under `json`; a command without a view has none.
- **The crash report** (`AAPP::Runner`'s die handler, `FATAL`) stays the renderer's own: it runs when the code that would return a message has died.

### 2.4 What leaves, and what keeps it out
- **Leave:** `AAPP::Util::call_with_message` (its export, its test, its contract line), `AAPP::Runner::Plan::outcome`, `AAPP::Runner::Issue::outcome`, `AAPP::Runner::Commit::kit` and `notice`, the `@notices` argument of the runners' `result` helpers, the result's `notices` field with the renderer's notice loop, and the JSON envelope's `notices` object (`state` takes its place, §2.1).
- **The scan** (`t/core/runner.t::test_one_printer_scan`): in `lib/` and the `aapp` entry, no `print` or `printf` to STDOUT or STDERR and no tag string in a `print_msg` call, outside `AAPP::Logger` (`print_msg`), `AAPP::Runner` (the renderer and the crash report) and `AAPP::Tests` (the TAP stream). Writes to files are not output.

### 🔄 Migration & Compatibility Strategy
- **Compatibility Mode**: `Clean Break`.
- **Fallback Inventory**: `None (Clean Break)`.

---

## 🔨 3. Implementation Steps & Execution Checklist
Order: P-204 §3, the last member; the group's `done` follows. Each task takes along the callers of what it changes, so the suite is green after each commit; the engine (Phase 2) comes before the commands (Phase 3).

### 🧪 Required Tests (Failure & Boundary Assertions)
> Test assertions that must fail before implementation and pass upon completion. Format: `path::test_name -> asserts <condition>`

Task 1.1
- [x] `t/core/runner.t::test_tag_from_rc` -> `print_msg` prints `ERROR` for `RETURN_FAIL`, `RETURN_ERROR`, `RETURN_DENY` and `RETURN_NOT_FOUND`, `WARN` for `RETURN_WARN`, `NOTICE` for `RETURN_OK` at level 0 and `INFO` at level 1; `RETURN_WARN` exits 0
- [x] `t/core/runner.t::test_line_names_command` -> a line reads `[ NOTICE ] [ plan:freeze ] <text>` while `plan freeze` runs; a hook's line names the hook
- [x] `t/core/runner.t::test_log_line_time_then_line` -> with `aapp.logFile` set the log line is the time, then the printed line; a message is logged once
- [x] `t/core/runner.t::test_verbosity_levels` -> at `aapp.verbosity` 0 only level 0 is printed and logged, at 1 both levels; unset is 1
- [x] `t/core/runner.t::test_quiet_is_verbosity_zero` -> a trailing `quiet` prints the final message and no step line, whatever `aapp.verbosity` says
- [x] `t/core/runner.t::test_json_step_lines_to_stderr` -> under `json` the step lines, a warning among them, are on stderr and stdout holds one document
- [x] `t/core/output_json.t::test_state_from_rc` -> the envelope's `state` is `notice` for `RETURN_OK`, `warning` for `RETURN_WARN` (exit 0), `error` in the error document; the envelope has no `notices`; `version` is `2.0`
- [x] `t/core/runner.t::test_render_prints_view` -> a result's `view` is printed as it is in text mode and left out under `json`
- [x] `t/core/runner.t::test_one_printer_scan` -> no print to STDOUT or STDERR and no tag string in a `print_msg` call in `lib/` or `aapp` outside `AAPP::Logger`, `AAPP::Runner` and `AAPP::Tests`
- [x] `t/core/runner.t::test_render_text` -> (altered) a result prints its message at level 0 and its view; it has no notices
- [x] `t/core/runner.t::test_print_msg_non_ascii_no_warning` -> (altered) the call takes `($rc, $message, $level)`
- [x] `t/core/output_json.t` -> (altered) its checks of `notices` read `state` instead

Task 3.8
- [ ] `t/core/util.t::test_call_with_message` -> (removed) with the function

Checked, altered where they read a function's printed text (they read its returned message instead) or a notice (a printed step line instead):
- Task 2.1: `t/core/aapp_lib.t` (`plan_tdd_correspondence`), `t/core/plan_resolver.t` (the resolvers), `t/core/paths.t`, `t/core/config.t`, `t/core/plan_states.t`, `t/core/doc_plan.t`, `t/core/lock_broker.t`.
- Task 2.2: `t/core/plan_resolver.t` (the Health pairs), `t/core/rebase.t`, `t/core/group_docs.t`, `t/core/sync.t`, `t/verb/issue.t` (Health's checks), `t/verb/commit.t` (`MiniPlan::land`).
- Tasks 3.1–3.7: `t/verb/plan/abort.t`, `t/verb/issue.t`, `t/verb/commit.t`, `t/verb/hooks.t`, `t/verb/status.t`, `t/core/test_engine.t`.
- Task 4.1: `t/core/pre-commit.t`, `t/core/write-guard.t`, `t/core/notes.t`.

Checked unchanged: the message and data checks of `t/verb/` (each command's final message and its data stay).

### Phase 0: Group text
- [x] Task 0.1: At start, a deviation against P-204 §2 "One result and one renderer" (the result becomes `{ rc, message, data, view }`; `notices` leave; step lines print as they return; the JSON document drops `notices`, gains `state`, version `2.0`, where §2 says fields are only added) and a heading request on P-204's "🧱 Core State, Config, Paths, Text & JSON" section for the `Logger.pm & Runner.pm` line (`print_msg($rc, $message, $level)`, the tag from the rc, the command named, `aapp.verbosity`, the view), and one adding `ARCHITECTURE.md`'s "Output: Records, Terminal, JSON (P-91)" section to P-204's `## Architecture & Codemap` (its JSON line: `state` in place of `notices`; a run's lines on stderr).

### Phase 1: The message line
- [x] Task 1.1: `print_msg($rc, $message, $level)`, `RETURN_WARN`, `DEFAULT_VERBOSITY`, the command name, the log line, `quiet` as verbosity 0, step lines to stderr under `json`; the renderer prints the final message at level 0 and the view; the result's `notices` and the notice loop leave; the scan test (§2.1, §2.3, §2.4). Tests: Required Tests, Task 1.1. Docs: `runner.md`, `output_json.md`, the `quiet` flag in `02-cli-commands-and-verbs.md`, `aapp.verbosity` and the log line in `03-configuration-matrix.md`, `state` in place of `notices` and version `2.0` in `08-output-json.md`. The envelope in `AAPP::JSON`.

### Phase 2: The engine returns its messages
- [x] Task 2.1: The foundation modules return their messages: `Config`, `Paths`, `Doc`, `JSON`, `State`, `Text`, `Output`, `LockBroker`, `Pickup`, `Attribution`, `Adoption` (§2.2). Checked: Task 2.1's files above.
- [x] Task 2.2: `Health`, `Governance`, `GroupDocs`, `Review`, `CommitEngine`, `Rebase`, `MiniPlan`, `Pause`, `Sync` return their messages; `Sync`'s progress through `print_msg` (§2.2, §2.3). Checked: Task 2.2's files above.
- [x] Task 2.3: `AAPP::Plan` returns its messages; its multi-step functions print their steps' messages at level 1 (§2.2).
- [x] Task 2.4: `AAPP::Issue` returns its messages; its multi-step functions print their steps' messages at level 1 (§2.2).

### Phase 3: The commands
- [x] Task 3.1: The plan words (`Runner/Plan.pm` and `Runner/Plan/*`): steps printed as they return, the final message returned; `AAPP::Runner::Plan::outcome` leaves (§2.2, §2.4). Docs: `plan.md`, the sample refusal lines of `10-integration-and-rebase.md`.
- [x] Task 3.2: The review words (`Runner/Review/*`), the same (§2.2).
- [x] Task 3.3: The issue words (`Runner/Issue.pm` and `Runner/Issue/*`), the same; `AAPP::Runner::Issue::outcome` leaves (§2.4). Docs: `issue.md`.
- [x] Task 3.4: The group words (`Runner/Group.pm` and `Runner/Group/*`), the same. Docs: `group.md`.
- [x] Task 3.5: `commit` and `amend` (`Runner/Commit.pm`, `Runner/Commit/Request.pm`, `Runner/Amend.pm`); `kit` and `notice` leave (§2.4). Docs: `commit.md`.
- [x] Task 3.6: The setup commands (`init`, `install`, `uninstall`, `upgrade`, `develop`, `version`, `help`, `hooks`, `plugins`): progress through `print_msg`, views through the renderer (§2.3). Docs: `install.md`, `hooks.md` (verb).
- [x] Task 3.7: The other commands (`note`, `companion`, `ai`, `offline`, `pause`, `pickup`, `status`, `release`, `test`) and the test engine's summary line (`AAPP::Tests`, `AAPP::TestRepo`), the same (§2.3). Docs: `pause.md`, `status.md`, `test.md`, `test_engine.md`.
- [x] Task 3.8: `AAPP::Util::call_with_message` leaves with its export, its test and its contract line, no caller being left (§2.4).

### Phase 4: The hooks
- [x] Task 4.1: The hooks and the `aapp` entry print their banners through `print_msg` under their own names, and print the messages of the helpers they call (§2.3). Docs: `hooks.md` (core).

### Phase 5: Verification
- [ ] Task 5.1: Full suite (`aapp test strict quiet`), on the feature branch; log every finding outside the Target Files as an issue (`aapp issue log`).
- [ ] Task 5.2: Nothing in `ARCHITECTURE.md` or `.agents/CODEMAP.md`: P-204's `## Architecture & Codemap` holds the changes (Task 0.1).

---

## 💥 4. Blast Radius & System Boundaries

### 📂 Target Files (Modifications & Additions)
> **Rule for Execution Agent:** You are strictly forbidden from modifying any files outside of this explicit list without prior human approval.
>
> **Authoring rule:** the **first** `backticked path` on a line is the target. Everything after it is prose.
- [ ] `lib/AAPP/Constants.pm` -> The one message line (Task 1.1).
- [ ] `lib/AAPP/Logger.pm` -> The one message line (Task 1.1).
- [ ] `lib/AAPP/Runner.pm` -> The one message line (Task 1.1).
- [ ] `lib/AAPP/Adoption.pm` -> Returns its messages; takes its callees' messages (Task 2.1).
- [ ] `lib/AAPP/Attribution.pm` -> Returns its messages; takes its callees' messages (Task 2.1).
- [ ] `lib/AAPP/Config.pm` -> Returns its messages; takes its callees' messages (Task 2.1).
- [ ] `lib/AAPP/Doc.pm` -> Returns its messages; takes its callees' messages (Task 2.1).
- [ ] `lib/AAPP/JSON.pm` -> The envelope's `state` (Task 1.1); returns its messages (Task 2.1).
- [ ] `lib/AAPP/LockBroker.pm` -> Returns its messages; takes its callees' messages (Task 2.1).
- [ ] `lib/AAPP/Output.pm` -> Returns its messages; takes its callees' messages (Task 2.1).
- [ ] `lib/AAPP/Paths.pm` -> Returns its messages; takes its callees' messages (Task 2.1).
- [ ] `lib/AAPP/Pickup.pm` -> Returns its messages; takes its callees' messages (Task 2.1).
- [ ] `lib/AAPP/State.pm` -> Returns its messages; takes its callees' messages (Task 2.1).
- [ ] `lib/AAPP/Text.pm` -> Returns its messages; takes its callees' messages (Task 2.1).
- [ ] `lib/AAPP/CommitEngine.pm` -> Returns its messages; takes its callees' messages (Task 2.2).
- [ ] `lib/AAPP/Governance.pm` -> Returns its messages; takes its callees' messages (Task 2.2).
- [ ] `lib/AAPP/GroupDocs.pm` -> Returns its messages; takes its callees' messages (Task 2.2).
- [ ] `lib/AAPP/Health.pm` -> Returns its messages; takes its callees' messages (Task 2.2).
- [ ] `lib/AAPP/MiniPlan.pm` -> Returns its messages; takes its callees' messages (Task 2.2).
- [ ] `lib/AAPP/Pause.pm` -> Returns its messages; takes its callees' messages (Task 2.2).
- [ ] `lib/AAPP/Rebase.pm` -> Returns its messages; takes its callees' messages (Task 2.2).
- [ ] `lib/AAPP/Review.pm` -> Returns its messages; takes its callees' messages (Task 2.2).
- [ ] `lib/AAPP/Sync.pm` -> Returns its messages; takes its callees' messages (Task 2.2).
- [ ] `lib/AAPP/Plan.pm` -> Returns its messages; prints its steps' messages (Task 2.3).
- [ ] `lib/AAPP/Issue.pm` -> Returns its messages; prints its steps' messages (Task 2.4).
- [ ] `lib/AAPP/Runner/Plan/Abort.pm` -> Plan word: steps printed as they return, final message returned (Task 3.1).
- [ ] `lib/AAPP/Runner/Plan/Active.pm` -> Plan word: steps printed as they return, final message returned (Task 3.1).
- [ ] `lib/AAPP/Runner/Plan/Block.pm` -> Plan word: steps printed as they return, final message returned (Task 3.1).
- [ ] `lib/AAPP/Runner/Plan/Closes.pm` -> Plan word: steps printed as they return, final message returned (Task 3.1).
- [ ] `lib/AAPP/Runner/Plan/Commit.pm` -> Plan word: steps printed as they return, final message returned (Task 3.1).
- [ ] `lib/AAPP/Runner/Plan/ConflictCheck.pm` -> Plan word: steps printed as they return, final message returned (Task 3.1).
- [ ] `lib/AAPP/Runner/Plan/ConflictFree.pm` -> Plan word: steps printed as they return, final message returned (Task 3.1).
- [ ] `lib/AAPP/Runner/Plan/Done.pm` -> Plan word: steps printed as they return, final message returned (Task 3.1).
- [ ] `lib/AAPP/Runner/Plan/Draft.pm` -> Plan word: steps printed as they return, final message returned (Task 3.1).
- [ ] `lib/AAPP/Runner/Plan/Freeze.pm` -> Plan word: steps printed as they return, final message returned (Task 3.1).
- [ ] `lib/AAPP/Runner/Plan/FreezeStart.pm` -> Plan word: steps printed as they return, final message returned (Task 3.1).
- [ ] `lib/AAPP/Runner/Plan.pm` -> Plan word: steps printed as they return, final message returned (Task 3.1).
- [ ] `lib/AAPP/Runner/Plan/Queue.pm` -> Plan word: steps printed as they return, final message returned (Task 3.1).
- [ ] `lib/AAPP/Runner/Plan/Rebase.pm` -> Plan word: steps printed as they return, final message returned (Task 3.1).
- [ ] `lib/AAPP/Runner/Plan/Rename.pm` -> Plan word: steps printed as they return, final message returned (Task 3.1).
- [ ] `lib/AAPP/Runner/Plan/Restore.pm` -> Plan word: steps printed as they return, final message returned (Task 3.1).
- [ ] `lib/AAPP/Runner/Plan/Start.pm` -> Plan word: steps printed as they return, final message returned (Task 3.1).
- [ ] `lib/AAPP/Runner/Plan/Status.pm` -> Plan word: steps printed as they return, final message returned (Task 3.1).
- [ ] `lib/AAPP/Runner/Plan/Tdd.pm` -> Plan word: steps printed as they return, final message returned (Task 3.1).
- [ ] `lib/AAPP/Runner/Plan/Unblock.pm` -> Plan word: steps printed as they return, final message returned (Task 3.1).
- [ ] `lib/AAPP/Runner/Review/Check.pm` -> Review word: steps printed as they return, final message returned (Task 3.2).
- [ ] `lib/AAPP/Runner/Review/Draft.pm` -> Review word: steps printed as they return, final message returned (Task 3.2).
- [ ] `lib/AAPP/Runner/Review/Fix.pm` -> Review word: steps printed as they return, final message returned (Task 3.2).
- [ ] `lib/AAPP/Runner/Review/Flag.pm` -> Review word: steps printed as they return, final message returned (Task 3.2).
- [ ] `lib/AAPP/Runner/Issue/Abort.pm` -> Issue word: steps printed as they return, final message returned (Task 3.3).
- [ ] `lib/AAPP/Runner/Issue/Branch.pm` -> Issue word: steps printed as they return, final message returned (Task 3.3).
- [ ] `lib/AAPP/Runner/Issue/Close.pm` -> Issue word: steps printed as they return, final message returned (Task 3.3).
- [ ] `lib/AAPP/Runner/Issue/Commit.pm` -> Issue word: steps printed as they return, final message returned (Task 3.3).
- [ ] `lib/AAPP/Runner/Issue/Fix.pm` -> Issue word: steps printed as they return, final message returned (Task 3.3).
- [ ] `lib/AAPP/Runner/Issue/Hotfix.pm` -> Issue word: steps printed as they return, final message returned (Task 3.3).
- [ ] `lib/AAPP/Runner/Issue/List.pm` -> Issue word: steps printed as they return, final message returned (Task 3.3).
- [ ] `lib/AAPP/Runner/Issue/Log.pm` -> Issue word: steps printed as they return, final message returned (Task 3.3).
- [ ] `lib/AAPP/Runner/Issue/Note.pm` -> Issue word: steps printed as they return, final message returned (Task 3.3).
- [ ] `lib/AAPP/Runner/Issue.pm` -> Issue word: steps printed as they return, final message returned (Task 3.3).
- [ ] `lib/AAPP/Runner/Issue/Queue.pm` -> Issue word: steps printed as they return, final message returned (Task 3.3).
- [ ] `lib/AAPP/Runner/Group/Add.pm` -> Group word: steps printed as they return, final message returned (Task 3.4).
- [ ] `lib/AAPP/Runner/Group/Check.pm` -> Group word: steps printed as they return, final message returned (Task 3.4).
- [ ] `lib/AAPP/Runner/Group/Done.pm` -> Group word: steps printed as they return, final message returned (Task 3.4).
- [ ] `lib/AAPP/Runner/Group/Info.pm` -> Group word: steps printed as they return, final message returned (Task 3.4).
- [ ] `lib/AAPP/Runner/Group/Landing.pm` -> Group word: steps printed as they return, final message returned (Task 3.4).
- [ ] `lib/AAPP/Runner/Group/Order.pm` -> Group word: steps printed as they return, final message returned (Task 3.4).
- [ ] `lib/AAPP/Runner/Group.pm` -> Group word: steps printed as they return, final message returned (Task 3.4).
- [ ] `lib/AAPP/Runner/Group/Remove.pm` -> Group word: steps printed as they return, final message returned (Task 3.4).
- [ ] `lib/AAPP/Runner/Group/Spec.pm` -> Group word: steps printed as they return, final message returned (Task 3.4).
- [ ] `lib/AAPP/Runner/Group/Start.pm` -> Group word: steps printed as they return, final message returned (Task 3.4).
- [ ] `lib/AAPP/Runner/Amend.pm` -> Commit and amend: steps printed as they return (Task 3.5).
- [ ] `lib/AAPP/Runner/Commit.pm` -> Commit and amend: steps printed as they return (Task 3.5).
- [ ] `lib/AAPP/Runner/Commit/Request.pm` -> Commit and amend: steps printed as they return (Task 3.5).
- [ ] `lib/AAPP/Runner/Develop.pm` -> Setup command: progress through print_msg, view through the renderer (Task 3.6).
- [ ] `lib/AAPP/Runner/Help.pm` -> Setup command: progress through print_msg, view through the renderer (Task 3.6).
- [ ] `lib/AAPP/Runner/Hooks/Events.pm` -> Setup command: progress through print_msg, view through the renderer (Task 3.6).
- [ ] `lib/AAPP/Runner/Hooks/Hash.pm` -> Setup command: progress through print_msg, view through the renderer (Task 3.6).
- [ ] `lib/AAPP/Runner/Hooks/List.pm` -> Setup command: progress through print_msg, view through the renderer (Task 3.6).
- [ ] `lib/AAPP/Runner/Hooks.pm` -> Setup command: progress through print_msg, view through the renderer (Task 3.6).
- [ ] `lib/AAPP/Runner/Hooks/Test.pm` -> Setup command: progress through print_msg, view through the renderer (Task 3.6).
- [ ] `lib/AAPP/Runner/Init.pm` -> Setup command: progress through print_msg, view through the renderer (Task 3.6).
- [ ] `lib/AAPP/Runner/Install.pm` -> Setup command: progress through print_msg, view through the renderer (Task 3.6).
- [ ] `lib/AAPP/Runner/Plugins/List.pm` -> Setup command: progress through print_msg, view through the renderer (Task 3.6).
- [ ] `lib/AAPP/Runner/Uninstall.pm` -> Setup command: progress through print_msg, view through the renderer (Task 3.6).
- [ ] `lib/AAPP/Runner/Upgrade.pm` -> Setup command: progress through print_msg, view through the renderer (Task 3.6).
- [ ] `lib/AAPP/Runner/Version.pm` -> Setup command: progress through print_msg, view through the renderer (Task 3.6).
- [ ] `lib/AAPP/Runner/Ai/Credits.pm` -> Command: messages through print_msg, view through the renderer (Task 3.7).
- [ ] `lib/AAPP/Runner/Ai.pm` -> Command: messages through print_msg, view through the renderer (Task 3.7).
- [ ] `lib/AAPP/Runner/Ai/Status.pm` -> Command: messages through print_msg, view through the renderer (Task 3.7).
- [ ] `lib/AAPP/Runner/Companion/Add.pm` -> Command: messages through print_msg, view through the renderer (Task 3.7).
- [ ] `lib/AAPP/Runner/Companion/List.pm` -> Command: messages through print_msg, view through the renderer (Task 3.7).
- [ ] `lib/AAPP/Runner/Companion.pm` -> Command: messages through print_msg, view through the renderer (Task 3.7).
- [ ] `lib/AAPP/Runner/Companion/Push.pm` -> Command: messages through print_msg, view through the renderer (Task 3.7).
- [ ] `lib/AAPP/Runner/Companion/Remove.pm` -> Command: messages through print_msg, view through the renderer (Task 3.7).
- [ ] `lib/AAPP/Runner/Companion/Status.pm` -> Command: messages through print_msg, view through the renderer (Task 3.7).
- [ ] `lib/AAPP/Runner/Note.pm` -> Command: messages through print_msg, view through the renderer (Task 3.7).
- [ ] `lib/AAPP/Runner/Note/Stage.pm` -> Command: messages through print_msg, view through the renderer (Task 3.7).
- [ ] `lib/AAPP/Runner/Note/Status.pm` -> Command: messages through print_msg, view through the renderer (Task 3.7).
- [ ] `lib/AAPP/Runner/Offline.pm` -> Command: messages through print_msg, view through the renderer (Task 3.7).
- [ ] `lib/AAPP/Runner/Pause/Hold.pm` -> Command: messages through print_msg, view through the renderer (Task 3.7).
- [ ] `lib/AAPP/Runner/Pause/Resume.pm` -> Command: messages through print_msg, view through the renderer (Task 3.7).
- [ ] `lib/AAPP/Runner/Pause/Status.pm` -> Command: messages through print_msg, view through the renderer (Task 3.7).
- [ ] `lib/AAPP/Runner/Pickup/Categories.pm` -> Command: messages through print_msg, view through the renderer (Task 3.7).
- [ ] `lib/AAPP/Runner/Pickup/Draft.pm` -> Command: messages through print_msg, view through the renderer (Task 3.7).
- [ ] `lib/AAPP/Runner/Pickup/List.pm` -> Command: messages through print_msg, view through the renderer (Task 3.7).
- [ ] `lib/AAPP/Runner/Pickup.pm` -> Command: messages through print_msg, view through the renderer (Task 3.7).
- [ ] `lib/AAPP/Runner/Release.pm` -> Command: messages through print_msg, view through the renderer (Task 3.7).
- [ ] `lib/AAPP/Runner/Status.pm` -> Command: messages through print_msg, view through the renderer (Task 3.7).
- [ ] `lib/AAPP/Runner/Test.pm` -> Command: messages through print_msg, view through the renderer (Task 3.7).
- [ ] `lib/AAPP/TestRepo.pm` -> Command: messages through print_msg, view through the renderer (Task 3.7).
- [ ] `lib/AAPP/Tests.pm` -> Command: messages through print_msg, view through the renderer (Task 3.7).
- [ ] `lib/AAPP/Util.pm` -> call_with_message leaves (Task 3.8).
- [ ] `aapp` -> Hook: its banners through print_msg under its hook name (Task 4.1).
- [ ] `lib/AAPP/HookDispatcher.pm` -> Hook: its banners through print_msg under its hook name (Task 4.1).
- [ ] `lib/AAPP/Hooks/CommitMsg.pm` -> Hook: its banners through print_msg under its hook name (Task 4.1).
- [ ] `lib/AAPP/Hooks/PostCommit.pm` -> Hook: its banners through print_msg under its hook name (Task 4.1).
- [ ] `lib/AAPP/Hooks/PostRewrite.pm` -> Hook: its banners through print_msg under its hook name (Task 4.1).
- [ ] `lib/AAPP/Hooks/PreCommitDevelop.pm` -> Hook: its banners through print_msg under its hook name (Task 4.1).
- [ ] `lib/AAPP/Hooks/PreCommit.pm` -> Hook: its banners through print_msg under its hook name (Task 4.1).
- [ ] `lib/AAPP/Hooks/WriteGuard.pm` -> Hook: its banners through print_msg under its hook name (Task 4.1).
- [ ] `t/core/runner.t` -> The message line's tests (Task 1.1).
- [ ] `t/core/output_json.t` -> The envelope's `state` (Task 1.1).
- [ ] `t/core/aapp_lib.t` -> `plan_tdd_correspondence` returns its message (Task 2.1).
- [ ] `t/core/plan_resolver.t` -> The resolvers and the Health pairs return their messages (Tasks 2.1, 2.2).
- [ ] `t/core/paths.t` -> Paths returns its messages (Task 2.1).
- [ ] `t/core/config.t` -> Config returns its messages (Task 2.1).
- [ ] `t/core/plan_states.t` -> `plan_set_status` returns its message (Task 2.1).
- [ ] `t/core/doc_plan.t` -> Doc returns its messages (Task 2.1).
- [ ] `t/core/lock_broker.t` -> LockBroker returns its messages (Task 2.1).
- [ ] `t/core/rebase.t` -> Rebase returns its messages (Task 2.2).
- [ ] `t/core/group_docs.t` -> GroupDocs returns its messages (Task 2.2).
- [ ] `t/core/sync.t` -> Sync's progress through print_msg (Task 2.2).
- [ ] `t/verb/issue.t` -> Health's checks and the issue words (Tasks 2.2, 3.3).
- [ ] `t/verb/commit.t` -> `MiniPlan::land` and the commit words (Tasks 2.2, 3.5).
- [ ] `t/verb/plan/abort.t` -> The abort word's lines (Task 3.1).
- [ ] `t/verb/hooks.t` -> The hooks words' lines (Task 3.6).
- [ ] `t/verb/status.t` -> The board as a view (Task 3.7).
- [ ] `t/core/test_engine.t` -> The test summary through print_msg (Task 3.7).
- [ ] `t/core/util.t` -> `test_call_with_message` leaves (Task 3.8).
- [ ] `t/core/pre-commit.t` -> The hook's banners (Task 4.1).
- [ ] `t/core/write-guard.t` -> The guard's banners (Task 4.1).
- [ ] `t/core/notes.t` -> The note hooks' lines (Task 4.1).
- [ ] `lib/docs/core/runner.md` -> The message line, verbosity, the view, the result (Task 1.1).
- [ ] `lib/docs/core/output_json.md` -> The envelope's `state` (Task 1.1).
- [ ] `lib/docs/core/doc.md` -> Returned messages (Task 2.1).
- [ ] `lib/docs/core/plan_resolver.md` -> Returned messages (Task 2.1).
- [ ] `lib/docs/core/lock_broker.md` -> Returned messages (Task 2.1).
- [ ] `lib/docs/core/integrate.md` -> Returned messages (Task 2.2).
- [ ] `lib/docs/verbs/plan.md` -> The plan words' lines (Task 3.1).
- [ ] `lib/docs/verbs/issue.md` -> The issue words' lines (Task 3.3).
- [ ] `lib/docs/verbs/group.md` -> The group words' lines (Task 3.4).
- [ ] `lib/docs/verbs/commit.md` -> The commit words' lines (Task 3.5).
- [ ] `lib/docs/core/install.md` -> Setup progress lines (Task 3.6).
- [ ] `lib/docs/verbs/hooks.md` -> The hooks words' lines (Task 3.6).
- [ ] `lib/docs/verbs/pause.md` -> The pause words' lines (Task 3.7).
- [ ] `lib/docs/verbs/status.md` -> The board as a view (Task 3.7).
- [ ] `lib/docs/verbs/test.md` -> The summary line (Task 3.7).
- [ ] `lib/docs/core/test_engine.md` -> The summary line (Task 3.7).
- [ ] `lib/docs/core/util.md` -> `call_with_message`'s line leaves (Task 3.8).
- [ ] `lib/docs/core/hooks.md` -> The hooks' banners (Task 4.1).
- [ ] `docs/reference/02-cli-commands-and-verbs.md` -> `quiet` is verbosity 0 for the run (Task 1.1).
- [ ] `docs/reference/03-configuration-matrix.md` -> `aapp.verbosity`; the log line (Task 1.1).
- [ ] `docs/reference/08-output-json.md` -> `state` in place of `notices`, version `2.0` (Task 1.1).
- [ ] `docs/reference/10-integration-and-rebase.md` -> Its sample refusal lines name the command (Task 3.1).

### 🛑 Out of Bounds (Do Not Touch)
- [ ] `.agents/` -> The installed copies follow the templates through `aapp init`.
- [ ] `ARCHITECTURE.md` -> P-204's `## Architecture & Codemap` holds the changes.

### Amendments
- **DEV-1** 2026-12-12 · P-204 §2 'One result and one renderer': the result becomes { rc, message, data, view } and notices leave; step lines print as they return; the JSON document drops notices and gains state, version 2.0, where §2 says fields are only added
- **DEV-2** 2026-12-13 · Task 1.1's print_msg also reads a tag string until the last task removes it; each task converts its own files, and test_one_printer_scan lists the files not yet converted, the list emptied by the last task
- **DEV-3** 2026-12-13 · As DEV-2 for notices: until Task 3.8 the renderer still reads a result's notices, printing them as level 1 step lines (stderr under json); the JSON envelope drops notices and gains state in Task 1.1
- **DEV-4** 2026-12-13 · §2.2: an unreadable plan fails at the start. The plan resolver (AAPP::State::resolve_plan_path) reads the plan it found once into State's view and refuses with Doc's message when it cannot be read; later lookups read the view. Missing fields stay each caller's own case.

---

## ❓ 5. Open Questions (Optional / Gate)
None open.

---

## 📦 6. Change Log & Refinement History
* **2026-12-12:** Plan activated into ⚡ In Development via start.
* **2026-12-12:** Plan locked and frozen into 🔷 Frozen via freeze.
* **2026-12-12:** Drafted as a P-204 member: `call_with_message` (P-220's Task 4.1) and `outcome` (P-220's Task 4.7) moved here from P-220; `AAPP::Runner::Issue::outcome` added.
* **2026-12-12:** Refined for freeze: one message path (every function returns its message; one `print_msg` derives the tag from the rc, names the command, prints and logs by `aapp.verbosity`); messages and views; every `ERROR` print a returned refusal; the hooks' banners; the Target Files and the test inventory.
* **2026-12-12:** The JSON envelope: `state` from the final rc in place of `notices`, version `2.0`; a warning returns `RETURN_WARN` up, exit 0.
