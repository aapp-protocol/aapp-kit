# 🗺️ Plan P-230: Call With Message Removal
* **Created:** 2026-12-12 | **Last Refined:** 2026-12-12
* **Target Issue / Milestone:** none
* **Plan ID:** P-230
* **Changelog:** Changed: every function returns its message to its caller; one `print_msg` prints and logs it, its tag from the return code and the command named, by `aapp.verbosity`
* **Commit Mode:** microcommits
* **Changelog Mode:** plan
* **Status:** ✅ Done
* **Base:** `06743aa9` (feature/cli-grammar-standardization)
* **Worktree:** .workspace/P230 (plan/P230-call-with-message-removal)
* **Group:** P-204
* **Commits:** `be617d7c`
<!-- AAPP-PROTOCOL:START v0.9.0 -->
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
- [x] Task 5.1: Full suite (`aapp test strict quiet`), on the feature branch; log every finding outside the Target Files as an issue (`aapp issue log`).
- [x] Task 5.2: Nothing in `ARCHITECTURE.md` or `.agents/CODEMAP.md`: P-204's `## Architecture & Codemap` holds the changes (Task 0.1).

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
- [x] `t/core/doc.t` -> R55 (by P-230)
- [x] `lib/AAPP/Runner/Pickup/Add.pm` -> R56 (by P-230)
- [x] `lib/AAPP/Runner/Pickup/Commit.pm` -> R57 (by P-230)
- [x] `lib/AAPP/Runner/Pickup/Edit.pm` -> R58 (by P-230)
- [x] `t/core/output.t` -> R59 (by P-230)
- [x] `t/core/integrate.t` -> R60 (by P-230)
- [x] `lib/AAPP/Doc/Plan.pm` -> R61 (by P-230)
- [x] `lib/AAPP/Runner/Group/List.pm` -> R62 (by P-230)
- [x] `t/verb/plan_restore.t` -> R63 (by P-230)
- [x] `t/verb/group.t` -> R64 (by P-230)
- [x] `t/verb/plan/rename.t` -> R65 (by P-230)
- [x] `t/core/test_repo.t` -> R66 (by P-230)
- [x] `t/verb/review.t` -> R67 (by P-230)
- [x] `t/core/ai_attribution.t` -> R68 (by P-230)
- [x] `t/core/issue_id.t` -> R69 (by P-230)
- [x] `t/core/doc.t` -> R70 (by P-230)
- [x] `t/core/hooks.t` -> R71 (by P-230)
- [x] `t/core/miniplan.t` -> R72 (by P-230)
- [x] `t/core/doc.t` -> R73 (by P-230)
- [x] `t/core/hooks.t` -> R74 (by P-230)
- [x] `lib/AAPP/Runner/Group/List.pm` -> R75 (by P-230)
- [x] `lib/AAPP/Runner/Commit/Adopt.pm` -> R76 (by P-230)
- [x] `lib/AAPP/Runner/Commit/Record.pm` -> R77 (by P-230)
- [x] `t/verb/pause.t` -> R78 (by P-230)
- [x] `lib/docs/verbs/offline.md` -> R79 (by P-230)
- [x] `docs/recipes/troubleshooting/blast-radius-recovery.md` -> R80 (by P-230)
- [x] `docs/reference/15-configuration-hierarchy.md` -> R81 (by P-230)

### 🛑 Out of Bounds (Do Not Touch)
- [ ] `.agents/` -> The installed copies follow the templates through `aapp init`.
- [ ] `ARCHITECTURE.md` -> P-204's `## Architecture & Codemap` holds the changes.

### Amendments
- **DEV-1** 2026-12-12 · P-204 §2 'One result and one renderer': the result becomes { rc, message, data, view } and notices leave; step lines print as they return; the JSON document drops notices and gains state, version 2.0, where §2 says fields are only added
- **DEV-2** 2026-12-13 · Task 1.1's print_msg also reads a tag string until the last task removes it; each task converts its own files, and test_one_printer_scan lists the files not yet converted, the list emptied by the last task
- **DEV-3** 2026-12-13 · As DEV-2 for notices: until Task 3.8 the renderer still reads a result's notices, printing them as level 1 step lines (stderr under json); the JSON envelope drops notices and gains state in Task 1.1
- **DEV-4** 2026-12-13 · §2.2: an unreadable plan fails at the start. The plan resolver (AAPP::State::resolve_plan_path) reads the plan it found once into State's view and refuses with Doc's message when it cannot be read; later lookups read the view. Missing fields stay each caller's own case.
- R55 2026-12-14 · `t/core/doc.t` · AAPP::Logger::quiet leaves the kit (aapp.verbosity, P-230 Task 1.1): two tests set it locally; they set $AAPP::Logger::verbosity to 0 instead (by P-230, landed `be617d7c`)
- R56 2026-12-14 · `lib/AAPP/Runner/Pickup/Add.pm` · Calls AAPP::Pickup::pickup_title_max in scalar context; with get_int returning (rc, message) it must read the pair and refuse with the returned message (Task 2.1). (by P-230, landed `be617d7c`)
- R57 2026-12-14 · `lib/AAPP/Runner/Pickup/Commit.pm` · Calls AAPP::Pickup::pickup_title_max in scalar context; with get_int returning (rc, message) it must read the pair and refuse with the returned message (Task 2.1). (by P-230, landed `be617d7c`)
- R58 2026-12-14 · `lib/AAPP/Runner/Pickup/Edit.pm` · Calls AAPP::Pickup::pickup_title_max in scalar context; with get_int returning (rc, message) it must read the pair and refuse with the returned message (Task 2.1). (by P-230, landed `be617d7c`)
- R59 2026-12-14 · `t/core/output.t` · test_width_setting reads out_width's refusal on stderr; out_width now returns it as (RETURN_FAIL, message), so the check reads ret[1] (Task 2.1). (by P-230, landed `be617d7c`)
- R60 2026-12-14 · `t/core/integrate.t` · The named-lock tests compare lock_acquire's return in scalar context; it now returns (rc, message), so they read its first value (Task 2.1). (by P-230, landed `be617d7c`)
- R61 2026-12-14 · `lib/AAPP/Doc/Plan.pm` · AAPP::Doc->doc_read (and plan_read) now returns (RETURN_OK, $doc) or (RETURN_FAIL, message) instead of printing; this file reads its document from the pair (Task 2.1). (by P-230, landed `be617d7c`)
- R62 2026-12-14 · `lib/AAPP/Runner/Group/List.pm` · AAPP::Doc->doc_read (and plan_read) now returns (RETURN_OK, $doc) or (RETURN_FAIL, message) instead of printing; this file reads its document from the pair (Task 2.1). (by P-230, landed `be617d7c`)
- R63 2026-12-14 · `t/verb/plan_restore.t` · AAPP::Doc->doc_read (and plan_read) now returns (RETURN_OK, $doc) or (RETURN_FAIL, message) instead of printing; this file reads its document from the pair (Task 2.1). (by P-230, landed `be617d7c`)
- R64 2026-12-14 · `t/verb/group.t` · AAPP::Doc->doc_read (and plan_read) now returns (RETURN_OK, $doc) or (RETURN_FAIL, message) instead of printing; this file reads its document from the pair (Task 2.1). (by P-230, landed `be617d7c`)
- R65 2026-12-14 · `t/verb/plan/rename.t` · AAPP::Doc->doc_read (and plan_read) now returns (RETURN_OK, $doc) or (RETURN_FAIL, message) instead of printing; this file reads its document from the pair (Task 2.1). (by P-230, landed `be617d7c`)
- R66 2026-12-14 · `t/core/test_repo.t` · AAPP::Doc->doc_read (and plan_read) now returns (RETURN_OK, $doc) or (RETURN_FAIL, message) instead of printing; this file reads its document from the pair (Task 2.1). (by P-230, landed `be617d7c`)
- R67 2026-12-14 · `t/verb/review.t` · AAPP::Doc->doc_read (and plan_read) now returns (RETURN_OK, $doc) or (RETURN_FAIL, message) instead of printing; this file reads its document from the pair (Task 2.1). (by P-230, landed `be617d7c`)
- R68 2026-12-14 · `t/core/ai_attribution.t` · Task 2.1: attribution_decorate and attribution_note return (rc, message); the test's helper reads the rc pair and the message. (by P-230, landed `be617d7c`)
- R69 2026-12-14 · `t/core/issue_id.t` · Task 2.1: issue_id_body and issue_id_normalize return (rc, value or message); the test reads the pair and the returned message. (by P-230, landed `be617d7c`)
- R70 2026-12-14 · `t/core/doc.t` · Task 2.1: doc_read, save and move return (rc, message); the tests read the pair and the returned message. (by P-230, landed `be617d7c`)
- R71 2026-12-14 · `t/core/hooks.t` · Task 2.2: plans_commit returns (rc, message); the lease tests read its rc from the pair (by P-230, landed `be617d7c`)
- R72 2026-12-14 · `t/core/miniplan.t` · Task 2.2: MiniPlan's worktree and open_plan return (rc, path); the tests read the path from the pair (by P-230, landed `be617d7c`)
- R73 2026-12-14 · `t/core/doc.t` · plan_create and plan_move return (rc, message) (Task 2.3): test_hash_recorded_and_moved reads their rc (by P-230, landed `be617d7c`)
- R74 2026-12-14 · `t/core/hooks.t` · plan_edit returns (rc, message) (Task 2.3): the lent-lease and on-refine tests read its rc, and print its message where they check it (by P-230, landed `be617d7c`)
- R75 2026-12-14 · `lib/AAPP/Runner/Group/List.pm` · Task 3.4: 'group list' prints its rows itself; they become the result's view, and the file leaves %UNCONVERTED (by P-230, landed `be617d7c`)
- R76 2026-12-14 · `lib/AAPP/Runner/Commit/Adopt.pm` · kit and notice leave Runner::Commit (Task 3.5); adopt's warning prints as a step (by P-230, landed `be617d7c`)
- R77 2026-12-14 · `lib/AAPP/Runner/Commit/Record.pm` · kit leaves Runner::Commit (Task 3.5); record refuses when the Commits field is not written (by P-230, landed `be617d7c`)
- R78 2026-12-14 · `t/verb/pause.t` · pause resume's drift is a warning step on stderr (Task 3.7); the test reads both streams (by P-230, landed `be617d7c`)
- R79 2026-12-14 · `lib/docs/verbs/offline.md` · offline sync names an issue that stays staged in a warning step on stderr now, not on stdout (by P-230, landed `be617d7c`)
- R80 2026-12-14 · `docs/recipes/troubleshooting/blast-radius-recovery.md` · Its diagnostic table quotes the guard and pre-commit banners; they now print without the emoji, so quote them as printed (by P-230, landed `be617d7c`)
- R81 2026-12-14 · `docs/reference/15-configuration-hierarchy.md` · Its Config Refusal sample line now prints as an ERROR line without the emoji (by P-230, landed `be617d7c`)

---

## ❓ 5. Open Questions (Optional / Gate)
None open.

---

## 📦 6. Change Log & Refinement History
* **2026-12-14:** Plan implementation completed and archived to done/.
* **2026-12-12:** Plan activated into ⚡ In Development via start.
* **2026-12-12:** Plan locked and frozen into 🔷 Frozen via freeze.
* **2026-12-12:** Drafted as a P-204 member: `call_with_message` (P-220's Task 4.1) and `outcome` (P-220's Task 4.7) moved here from P-220; `AAPP::Runner::Issue::outcome` added.
* **2026-12-12:** Refined for freeze: one message path (every function returns its message; one `print_msg` derives the tag from the rc, names the command, prints and logs by `aapp.verbosity`); messages and views; every `ERROR` print a returned refusal; the hooks' banners; the Target Files and the test inventory.
* **2026-12-12:** The JSON envelope: `state` from the final rc in place of `notices`, version `2.0`; a warning returns `RETURN_WARN` up, exit 0.
