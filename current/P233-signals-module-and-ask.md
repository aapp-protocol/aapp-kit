# 🗺️ Plan P-233: Signals Module And Ask
* **Created:** 2026-12-17 | **Last Refined:** 2026-12-17
* **Target Issue / Milestone:** #305
* **Plan ID:** P-233
* **Changelog:** Changed: a Perl warning prints and logs through print_msg in commands and hooks alike, hooks report crashes and interrupts as commands do, and every question the kit asks goes through one Logger::ask
* **Commit Mode:** microcommits
* **Changelog Mode:** plan
* **Status:** ⚡ In Development
* **Base:** `b527f92b` (develop)
* **Worktree:** .workspace/P233 (plan/P233-signals-module-and-ask)
* **Commits:** `15b7769c`, `db15d476`, `ca388dee`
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
Every line the kit prints to a person goes through `AAPP::Logger`. Two kinds of output still go around it:

- **Perl warnings (#305).** The `__WARN__` handler in `AAPP::Runner::init_signals` logs and prints its line by hand, without the command's name. Hooks start with `AAPP::Logger::hook_start` and never call `init_signals`, so a warning in a hook prints raw and is not logged; a crash or an interrupt in a hook is not handled either.
- **Questions to the person.** Six places print a summary and a question straight to STDOUT and read `<STDIN>`, each with its own terminal check, its own reading and its own y/N pattern; two carry an `$ASK_OUT` handle that is only ever STDOUT. The lines are not logged and, under `json`, land in the stdout that must hold one document.

The goal:
- Signal and crash handling gets its own module, `AAPP::Signals`, which commands, the test engine and every hook install with one call. Runner keeps reading arguments, dispatching, rendering and exiting.
- `AAPP::Logger` gets the one way to ask: `terminal`, `ask` and `confirm`. Every prompt site uses them.

---

## 2. Technical Blueprint

### 2.1 `AAPP::Signals` (new, `lib/AAPP/Signals.pm`)
Moves out of `lib/AAPP/Runner.pm` as it is, apart from the changes listed:

| Sub | From Runner | Change |
| :--- | :--- | :--- |
| `install()` | `init_signals` | renamed; sets HUP/TERM/INT, `__WARN__`, `__DIE__` |
| `add_cleanup($code)`, `clear_cleanups()` | `@cleanups` (`our`) | the list becomes the module's own (`my`); these are its one adder and one clearer |
| `cleanup` | `cleanup` | runs the cleanups in reverse, then exits through the module's own `crash_exit` |
| `crash_exit()` | `return_on_error` | exits with `$EXIT_FOR{RETURN_ERROR}`; Runner's `return_on_error` goes |
| `logger`, `print_error_msg`, `no_log_file`, `unopened_log_file` | same names | none: the FATAL path keeps printing with `printf STDERR`, as today |

- **The `__WARN__` handler (#305):** `chomp`, then `AAPP::Logger::print_msg(RETURN_WARN, "[Perl::Warning] $msg", 0)` under `local $SIG{__WARN__}` (default handling), so a warning raised while printing a warning cannot loop. Level 0: quiet never hides a Perl warning. The hand-written `log_output` and `printf STDERR` lines go.
- **Dependencies:** `AAPP::Constants` (`DEBUG_LEVEL`, `RETURN_WARN`, `RETURN_ERROR`, `%EXIT_FOR`) and `AAPP::Logger`. Nothing from Runner.
- **Callers of `install`:** `AAPP::Runner::run` and `AAPP::Tests::run_file` (where they call `init_signals` now), and the `run` of each hook module, right after `AAPP::Logger::hook_start`: `AAPP::Hooks::PreCommit`, `CommitMsg`, `PostCommit`, `PostRewrite`, `PreCommitDevelop`, `WriteGuard`. A hook thus gets the full set: a warning, a crash (`[FATAL ERROR]`, logged, exit code of `RETURN_ERROR`) and an interrupt are handled as in a command, and its lines carry the hook's name. A crashing hook exits 1 instead of Perl's 255; git refuses on any non-zero exit and the write guard blocks only on 2, so what a crash does is unchanged.
- **Cleanup list users:** `AAPP::Tests` changes `@AAPP::Runner::cleanups` in 4 places (lines 610, 916, 947, 1136); each becomes `add_cleanup`, or `clear_cleanups` then `add_cleanup`.
- **Stays where it is:** the child processes' own resets and timers in `AAPP::Tests` (`$SIG{…} = 'DEFAULT'`, `local $SIG{ALRM}`), `AAPP::HookDispatcher` and `AAPP::Git`'s `local $SIG{PIPE}`: process control of one call, not the kit's handler set.
- **Printer scan:** `t/core/runner.t`'s `%PRINTERS` lists `lib/AAPP/Signals.pm` (the FATAL path) and keeps `lib/AAPP/Runner.pm` (the renderer prints the view and the JSON document).

### 2.2 `AAPP::Logger::terminal`, `ask`, `confirm` (`lib/AAPP/Logger.pm`)
- `terminal()` → `1` when a person can answer on standard input (`-t STDIN`), else `0`. The one terminal check: `AAPP::Plan::ig_terminal`, every `-t STDIN` at a prompt site, and the `-t STDIN` tests of `AAPP::Runner::Note::Stage` and `AAPP::Hooks::WriteGuard` (piped input or not) call it. It is also the test seam: a test makes it answer `1`, as `t/core/integrate.t` does with `ig_terminal` today.
- `ask($question, @view)` → `(RETURN_OK, $answer)` with the line trimmed (`''` at end of input), or `(RETURN_FAIL, '')` without a terminal, nothing printed. It prints the view lines, then the question without a newline, untagged, flushes, and reads one line. They go to STDOUT, or to STDERR when `$to_stderr` is set (`json`), so stdout keeps its one document. They are printed at any verbosity (a person must see what they answer). `ask` logs nothing: a question supplies a parameter the command was not given, and the command logs its outcome with that parameter afterwards (its final message, its event).
- `confirm($question, $default, @view)` → `(RETURN_OK, 1 | 0)` from `ask`, or `(RETURN_FAIL, '')` without a terminal. `$default` is `1` (yes) or `0` (no). `confirm` appends the hint to the question, the default's letter capitalised: ` [Y/n] ` or ` [y/N] `; callers write no hint. The answer is one of the two letters, case ignored: `y`/`Y` is `1`, `n`/`N` is `0`; a bare Enter (`''`) takes the default; anything else is `0`, so unclear input is never consent.
- **Callers keep their refusal text.** Without a terminal each site still returns its own message, which names the token to pass (`yes`, `confirm`, a strategy word, a slug).

### 2.3 The prompt sites
| Site | Today | With the helpers |
| :--- | :--- | :--- |
| `AAPP::Runner::Release` (line 87) | prints `view`, asks *Proceed with release …? [y/N]* | `confirm`, default no, with the view |
| `AAPP::Runner::Release` (line 161) | *Enter initial release version [default: <v>]:*; empty takes the default | `ask`; the question keeps its `[default: <v>]` and the caller still takes it on an empty answer |
| `AAPP::Issue` (line 1371) | *Let the tracker keep the record? [y/N]* | `confirm`, default no |
| `AAPP::Runner::Install` (line 155) | *Add … to PATH in …? [y/N]* | `confirm`, default no |
| `AAPP::Runner::Plan::Abort` (line 162) | prints the summary, *Abort group …? [y/N]* | `confirm`, default no, with the summary; `$ASK_OUT` goes |
| `AAPP::Plan::ig_ask` (line 3151) | *Land P-x with: squash / ff / hook / none (archive only)?* | `ask`; `ig_terminal` and `$ASK_OUT` go, `AAPP::Runner::Plan::Done`'s `local $AAPP::Plan::ASK_OUT` goes |
| `AAPP::Runner::Plan::Draft` (`_ask`, `choose`, `editor`) | its own `_ask`; `-t STDIN` twice; *Open in $EDITOR (…)? [Y/n]* opens on anything but `n` | `ask` for the choices and `terminal`; the editor question is `confirm`, default yes; `_ask` goes; the offer list stays a `print_msg` step line before the question |

Today the release and PATH questions also take the word `yes`, and the editor question opens on any answer but `n`. All five yes/no questions now take the letters of their hint and a bare Enter, as in §2.2.

### 🔄 Migration & Compatibility Strategy
- **Compatibility Mode**: `Clean Break`
- **Fallback Inventory**: `None (Clean Break)`. `init_signals`, `return_on_error`, `@AAPP::Runner::cleanups`, `$AAPP::Plan::ASK_OUT`, `$AAPP::Runner::Plan::Abort::ASK_OUT`, `ig_terminal` and Draft's `_ask` leave the kit; nothing names them afterwards.

---

## 🔨 3. Implementation Steps & Execution Checklist

### Phase 1: `AAPP::Signals` (#305)
- [ ] Task 1.1: Write the failure-first tests in `t/core/signals.t` with their contract `lib/docs/core/signals.md`: `test_warn_through_print_msg`, `test_warn_handler_no_loop`, `test_hook_warning_names_hook`, `test_die_prints_fatal_line`, `test_interrupt_runs_cleanups`, `test_cleanups_add_and_clear`, `test_every_entry_installs`.
- [ ] Task 1.2: Create `lib/AAPP/Signals.pm` (§2.1) and remove the moved subs and `@cleanups` from `lib/AAPP/Runner.pm`; `run` calls `AAPP::Signals::install()`.
- [ ] Task 1.3: `AAPP::Tests::run_file` calls `install`; its four cleanup-list changes use `add_cleanup` / `clear_cleanups`.
- [ ] Task 1.4: Each of the six hook modules calls `AAPP::Signals::install()` after `hook_start`.
- [ ] Task 1.5: `t/core/runner.t`'s `%PRINTERS` adds `lib/AAPP/Signals.pm`; `test_one_printer_scan`'s line in `lib/docs/core/runner.md` names it.

### Phase 2: `terminal`, `ask`, `confirm`
- [ ] Task 2.1: Write the failure-first tests in `t/core/runner.t` with their lines in `lib/docs/core/runner.md` (Logger's contract): `test_ask_prints_view_and_question`, `test_ask_without_terminal`, `test_ask_under_json_to_stderr`, `test_ask_at_verbosity_zero`, `test_confirm_letters_and_default`, `test_one_terminal_check`.
- [ ] Task 2.2: Add `terminal`, `ask` and `confirm` to `lib/AAPP/Logger.pm` (§2.2).

### Phase 3: The prompt sites
- [ ] Task 3.1: `lib/AAPP/Runner/Release.pm` uses `confirm` for the release question and `ask` for the initial version; `lib/AAPP/Issue.pm` and `lib/AAPP/Runner/Install.pm` use `confirm` (§2.3).
- [ ] Task 3.2: `lib/AAPP/Runner/Plan/Abort.pm` uses `confirm`; its `$ASK_OUT` goes.
- [ ] Task 3.3: `lib/AAPP/Plan.pm`'s `ig_ask` uses `ask`; `ig_terminal` and `$ASK_OUT` go; `lib/AAPP/Runner/Plan/Done.pm` drops its `local $AAPP::Plan::ASK_OUT`; `t/core/integrate.t`'s `done_asked` makes `AAPP::Logger::terminal` answer `1`.
- [ ] Task 3.4: `lib/AAPP/Runner/Plan/Draft.pm` uses `ask` and `terminal`; `_ask` goes.
- [ ] Task 3.5: `lib/AAPP/Runner/Note/Stage.pm` and `lib/AAPP/Hooks/WriteGuard.pm` use `terminal` for their piped-input check.

### Phase 4: Verification & Documentation
- [ ] Task 4.1: Run `aapp test` (all suites) and the syntax checks; the checked tests in §3.6 pass unchanged.
- [ ] Task 4.2: `ARCHITECTURE.md`: the tree line for `Signals.pm`; `Runner.pm`'s line loses "signals, crash handling"; `Logger.pm`'s line names the questions.
- [ ] Task 4.3: `.agents/CODEMAP.md`: the `Logger.pm` & `Runner.pm` entry names `terminal`/`ask`/`confirm` and hands signal handling and crash reporting to a new `AAPP::Signals` entry (contract `lib/docs/core/signals.md`).
- [ ] Task 4.4: `.agents/PROJECT.MD` §4: the fatal-error rule names `AAPP::Signals`' `__DIE__` handler and its exit, not `AAPP::Runner` and `return_on_error()`.
- [ ] Task 4.5: Log every finding outside the Target Files as an issue (`aapp issue log`); none stays in chat only.

### 3.6 Test inventory
- **New** (`t/core/signals.t`, contract `lib/docs/core/signals.md`):
  - `test_warn_through_print_msg` -> after `install`, `warn "x\n"` prints `[ WARN ] [ <command> ] [Perl::Warning] x` on stderr and logs it once, at verbosity 0 too
  - `test_warn_handler_no_loop` -> a warning raised inside the handler's own print does not call the handler again
  - `test_hook_warning_names_hook` -> a warning in a hook run (`hook_start('pre-commit')`, then `install`) names `pre-commit` and is logged
  - `test_die_prints_fatal_line` -> an uncaught `die "AAPP: x\n"` prints `[ FATAL  ] [FATAL ERROR]:[AAPP] x (file: … line: …)`, logs it and exits with `RETURN_ERROR`'s code
  - `test_interrupt_runs_cleanups` -> TERM runs the cleanups last-added first, then exits with `RETURN_ERROR`'s code
  - `test_cleanups_add_and_clear` -> `add_cleanup` appends, `clear_cleanups` empties; nothing outside `AAPP::Signals` names the list
  - `test_every_entry_installs` -> `AAPP::Runner::run`, `AAPP::Tests::run_file` and the six hook modules' `run` call `AAPP::Signals::install`; no `$SIG{__WARN__}` or `$SIG{__DIE__}` is set in `lib/` or `aapp` outside `AAPP::Signals`
- **New** (`t/core/runner.t`, contract `lib/docs/core/runner.md`):
  - `test_ask_prints_view_and_question` -> on a terminal `ask` prints the view lines, then the question, untagged on stdout, logs none of them, and returns the trimmed answer
  - `test_ask_without_terminal` -> without a terminal `ask` and `confirm` return `RETURN_FAIL`, print nothing and read nothing
  - `test_ask_under_json_to_stderr` -> under `json` the view and the question go to stderr and stdout holds no prompt
  - `test_ask_at_verbosity_zero` -> at verbosity 0 the view and question still print
  - `test_confirm_letters_and_default` -> the question ends ` [y/N] ` for default no and ` [Y/n] ` for default yes; `y`, `Y` and ` y ` are yes, `n` and `N` are no; a bare Enter takes the default; `yes` and `x` are no
  - `test_one_terminal_check` -> no `-t STDIN` in `lib/` or `aapp` outside `AAPP::Logger`
- **Altered:** `t/core/runner.t::test_one_printer_scan` (Signals among the printers); `t/core/integrate.t` helper `done_asked` (the seam is `AAPP::Logger::terminal`).
- **Checked, unchanged:** `t/core/integrate.t::test_manual_asks_in_a_terminal`, `test_manual_default_archives_without_integrating`, `test_manual_refuses_without_a_strategy`; `t/verb/plan/abort.t::test_abort_group_needs_confirm`; `t/verb/issue.t::test_switch_untracks_ledgers`; `t/core/runner.t::test_print_msg_non_ascii_no_warning`; the draft actions in `t/actions/E1.pm` (no terminal); `t/core/release.t::test_phase_a_gates` (no terminal without `yes`); the write-guard and note-stage suites (piped input); the suites that run hook modules in process (`t/core/write-guard.t`, `t/core/pre-commit.t`, `t/verb/commit.t`, `t/verb/plan/rebase.t`, `t/verb/companion.t`), which now install the handlers (an `eval` still catches a `die`: the handler returns under `$^S`).

---

## 💥 4. Blast Radius & System Boundaries
*Defines exactly what files may be modified or created. Serves as a strict boundary wall for execution.*

### 📂 Target Files (Modifications & Additions)
> **Rule for Execution Agent:** You are strictly forbidden from modifying any files outside of this explicit list without prior human approval.
>
> **Authoring rule:** the **first** `backticked path` on a line is the target. Everything after it is prose — the pre-commit hook ignores it, so naming another file in a description does *not* grant access to it. To add a second file, give it its own line. (`NEW FILE` and similar markers are skipped, so the path after them is used.)
- [ ] `NEW FILE` -> `lib/AAPP/Signals.pm` -> signal and crash handling, the cleanup list (Task 1.2)
- [ ] `NEW FILE` -> `lib/docs/core/signals.md` -> its contract (Task 1.1)
- [ ] `NEW FILE` -> `t/core/signals.t` -> its tests (Task 1.1)
- [ ] `lib/AAPP/Runner.pm` -> handlers and cleanup list leave; `run` installs Signals (Task 1.2)
- [ ] `lib/AAPP/Tests.pm` -> installs Signals; cleanup list through its adder and clearer (Task 1.3)
- [ ] `lib/AAPP/Hooks/PreCommit.pm` -> installs Signals (Task 1.4)
- [ ] `lib/AAPP/Hooks/CommitMsg.pm` -> installs Signals (Task 1.4)
- [ ] `lib/AAPP/Hooks/PostCommit.pm` -> installs Signals (Task 1.4)
- [ ] `lib/AAPP/Hooks/PostRewrite.pm` -> installs Signals (Task 1.4)
- [ ] `lib/AAPP/Hooks/PreCommitDevelop.pm` -> installs Signals (Task 1.4)
- [ ] `lib/AAPP/Hooks/WriteGuard.pm` -> installs Signals; `terminal` for piped input (Tasks 1.4, 3.5)
- [ ] `t/core/runner.t` -> printer scan; ask tests (Tasks 1.5, 2.1)
- [ ] `lib/docs/core/runner.md` -> scan line; ask test lines (Tasks 1.5, 2.1)
- [ ] `lib/AAPP/Logger.pm` -> `terminal`, `ask`, `confirm` (Task 2.2)
- [ ] `lib/AAPP/Runner/Release.pm` -> `confirm`, `ask` (Task 3.1)
- [ ] `lib/AAPP/Issue.pm` -> `confirm` (Task 3.1)
- [ ] `lib/AAPP/Runner/Install.pm` -> `confirm` (Task 3.1)
- [ ] `lib/AAPP/Runner/Plan/Abort.pm` -> `confirm`; `$ASK_OUT` goes (Task 3.2)
- [ ] `lib/AAPP/Plan.pm` -> `ig_ask` through `ask`; `ig_terminal`, `$ASK_OUT` go (Task 3.3)
- [ ] `lib/AAPP/Runner/Plan/Done.pm` -> `local $AAPP::Plan::ASK_OUT` goes (Task 3.3)
- [ ] `t/core/integrate.t` -> `done_asked` seam (Task 3.3)
- [ ] `lib/AAPP/Runner/Plan/Draft.pm` -> `ask`, `terminal`; `_ask` goes (Task 3.4)
- [ ] `lib/AAPP/Runner/Note/Stage.pm` -> `terminal` (Task 3.5)
- [ ] `ARCHITECTURE.md` -> tree lines (Task 4.2)
- [ ] `.agents/CODEMAP.md` -> Logger/Runner entry, new Signals entry (Task 4.3)
- [ ] `.agents/PROJECT.MD` -> §4 fatal-error rule (Task 4.4)

### 🛑 Out of Bounds (Do Not Touch)
- [ ] `.githooks/` -> the hook scripts stay; the Perl hook modules install the handlers
- [ ] `lib/AAPP/HookDispatcher.pm` -> its child resets and timer stay (§2.1)
- [ ] `lib/AAPP/Git.pm` -> its `local $SIG{PIPE}` stays (§2.1)

### Amendments
- **DEV-1** 2026-12-18 · `lib/AAPP/Signals.pm` · No local SIG{__WARN__} guard in the warn handler: Perl turns a __WARN__ handler off while it runs, so a warning raised inside it cannot loop; test_warn_handler_no_loop checks that

---

## ❓ 5. Open Questions (Optional / Gate)
*(None — design is fully specified)*

---

## 📦 6. Change Log & Refinement History
* **2026-12-18:** Plan frozen and activated into ⚡ In Development via freeze-start.
*Tracks how the plan evolved across sessions.*
