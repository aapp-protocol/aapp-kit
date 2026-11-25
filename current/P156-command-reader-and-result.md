# 🗺️ Plan P-156: Command Reader And Result
* **Created:** 2026-11-12 | **Last Refined:** 2026-11-25
* **Target Issue / Milestone:** none
* **Plan ID:** P-156
* **Changelog:** Changed: one argument reader, trailing json and quiet flags, and one result renderer for every command
* **Commit Mode:** microcommits
* **Changelog Mode:** plan
* **Status:** ⚡ In Development
* **Also Closes:** #200, #280
* **Base:** `066fdcf0` (feature/cli-grammar-standardization)
* **Worktree:** .workspace/P156 (plan/P156-command-reader-and-result)
* **Group:** P-204
* **Commits:** `2be0b36b`
<!-- AAPP-PROTOCOL:START v0.9.0 -->
<!-- AAPP-INVARIANTS v0.9.0 -->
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
> 9. **Execution Scratchpad (Optional Helper)**: Use `.plans/pickup/scratch/<plan-id>.md` as a shared working board when a task benefits from it—jotting notes, edge cases, or breaking a large §3 task into micro-tasks to resume across sessions or delegate to subagents (tick the §3 task only once its micro-tasks are verified). Check it when resuming if non-empty, and update its `Handoff State` before yielding. Out-of-scope findings still follow Invariant 5 at once, and anything that must last goes into the plan or a commit before done/abort removes the file; never cite the scratch file in a plan, a commit or the changelog.
> 10. **Project Rules**: Apply every rule in `.agents/PROJECT.MD` while implementing: its conventions, checks and documentation targets bind this plan as much as the invariants above.
<!-- AAPP-PROTOCOL:END -->

---

## 1. Context & Architectural Goal
Every runner in `lib/AAPP/Runner/` reads its own arguments, prints its own output and refuses in its own words. `AAPP::Runner::run` removes `json` and `quiet` from any position, so a text or keyword value that is exactly `json` swallows itself, and the `json` checks in six runners never see the word. 27 runners keep a usage string of their own beside the verb contract's form. Only `status` and `issue list` can answer in JSON.

**Goal:** the foundations of group P-204, which every other member builds on:
- one argument reader against an allow-list spec;
- the trailing flags `json` and `quiet`;
- one result per command and one renderer, text or JSON;
- one word check (`snake_word`) and the issue-field constants;
- a temporary second path, so that commands not yet moved still run.

P-156 moves no command of its own: each member moves its commands to these foundations.

---

## 2. Technical Blueprint

### 2.1 The spec and the reader: `AAPP::Util::args_read($spec, @args)`
- **The spec**, declared at the top of each runner (P-204 §2, the allow-list):
  - `verb`: the command's words, as `aapp help` names them (`issue log`), for the refusal's pointer;
  - `targets`: in order, each with a `count` and a `check` (below);
  - `keywords`: each with a `count`;
  - `tokens`: the one-word tokens the command takes;
  - `texts`: the number of positional texts, 0, 1 or 2, each required and non-empty;
  - `quiet`: whether the command takes the `quiet` flag.
- **The counts**, one set for targets and keywords, each the form of the help notation (P-204 §2):

  | Count | Means | Notation |
  | :--- | :--- | :--- |
  | `one` | exactly one | `<id>` |
  | `optional` | zero or one | `[ <id> ]` |
  | `one-plus` | one or more | `<id> [ <id> ]...` |
  | `optional-plus` | zero, one or more | `[ <id> [ <id> ]... ]` |

  Only the last target may be `optional`, `one-plus` or `optional-plus`; the reader refuses a spec that breaks this, so no command can declare an ambiguous form.
- **The checks:** a target's `check` is a reference to the existing function of its kind, passed by the runner: `AAPP::Util::plan_number` (a plan id's form), `AAPP::State::issue_id_valid` (an issue id), `AAPP::Git::Refs::rev` (a commit), a request or correction number's form check (P-205, P-208), or `snake_word` with a list (a snake word from a list, such as an issue type). A kind whose names hold hyphens (verbs, test files) keeps its own lookup (`AAPP::Runner::Help`'s verb catalog, `AAPP::Tests::select_tests`). The reader knows no kinds; it calls the check, silent, and refuses naming the target when it fails. Whether the thing named exists stays the command's decision.
- **The reading**, after the dispatcher took the action:
  - the targets first, each read by its count and its check;
  - then keyword pairs and tokens in any order; a keyword takes the next argument as its value, whatever it says;
  - an argument equal to a keyword or token of the spec is that word;
  - the remaining arguments are the texts and come last.
- **Refusals**, each before any write, each a message ending `see 'aapp help <verb>'`:
  - an unknown argument (anything the spec does not name), even when every other argument is valid;
  - a target missing, or one its check refuses (the target named);
  - a keyword without its value, or with an empty value;
  - a keyword given more often than its count allows, or a required one missing;
  - a keyword or token after a text;
  - too many or too few texts, or an empty one;
  - `quiet` given to a command whose spec does not take it.
- **The answer:** `(RETURN_OK, \%parsed)`: targets in order (a list for a `-plus` one), keywords (a list for a `-plus` one), tokens set, texts in order. Or `(RETURN_FAIL, $message)`. It prints nothing.

### 2.2 The trailing flags in `AAPP::Runner::run`
- `json` and `quiet` are taken from the end of the arguments only, in either order, each at most once; a trailing `json` or `quiet` is always the flag.
- Anywhere else they are ordinary arguments, so the command's spec refuses them as unknown.
- `json` is accepted by every command and sets `$AAPP::Runner::global_json`; `quiet` sets `$AAPP::Runner::global_quiet`, and the reader refuses it when the spec does not take it.

### 2.3 One result and one renderer
- **The result:** every command's `run` returns `{ rc, message, data, notices }`:
  - `rc`: a return number of `AAPP::Constants`;
  - `message`: the one line a person reads;
  - `data`: the command's own fields, as `docs/reference/08-output-json.md` lists them;
  - `notices`: `[ level, section, text ]` items, as `AAPP::JSON::notices_json` takes them.

  A refusal is a result with its `rc` and `message`.
- **The renderer** in `AAPP::Runner`, after the command returns:
  - text: the message and the notices through `AAPP::Logger::print_msg`, the info lines left out under `quiet`;
  - JSON: the envelope (`AAPP::JSON::envelope_pairs`) with the command's `data` fields at the top level and `message` for a command without fields of its own; on failure the error document, with the message also on stderr. `status` and `issue list` keep their documents as they are; version `1.0` stays, since fields are only added.
- **The alias table:** `lib/aliases.tsv`, beside `lib/verbs.tsv`, one line per alias: `alias<TAB>canonical<TAB>reason`. One lookup, `AAPP::Runner::canonical_name($word)`, used by the dispatcher and the `aapp` entry: the canonical name first, then the table, which forwards; else the refusal. This plan writes the table with its header line only; P-218 moves today's aliases into it (`update`, `-v`, `--version`, `-h`, `--help`, each with its reason). The 02 reference page lists the table's aliases, read from it.
- **A trailing `help`:** at every layer, a last argument `help` (or its aliases `-h`, `--help`) after a noun or a word prints that command's help and runs nothing: `aapp plan draft help` is `aapp help plan`. A trailing `help full` (or `-h full`, `--help full`) prints the full help, as `aapp help <verb> full` does. It is read from the end with the flags, so `help` is never a value or a text, as `json` and `quiet` are not. The `aapp` entry's first-word-only rule (`@HELP_WORDS`, `aapp:56-62`) leaves for this one.
- **The dispatcher:** a noun given without a word prints its help, as `aapp help <noun>` does, and exits 0 (`aapp hooks`, `aapp pause`). An unknown word is refused; that refusal is a result too, so `aapp bogus json` prints the error document.
- **A declared stream:** a command may declare that it streams its own protocol while it runs (`aapp test`, TAP): the stream is printed as it comes (to stderr under `json`), and the command's result is rendered at the end. The core member builds `aapp test` on it.
- **The second path (temporary):** a command not yet moved returns a bare number and prints for itself; the renderer passes the number through as the exit code. The final member of P-204 removes this path.

### 2.4 One word check and the issue fields
- `AAPP::Util::snake_word($given, $allowed, $max_len)`:
  - accepts one snake word (`^[A-Za-z0-9_]+$`) of at most `$max_len` characters;
  - matches it regardless of case against `$allowed`, a list (array ref) or a single text;
  - returns `(RETURN_OK, $spelling)` with the allowed value's own spelling, or `(RETURN_FAIL, $message)`.
- `AAPP::Constants` gains `ISSUE_SEVERITIES` (`Critical High Medium Low`), `ISSUE_TYPE_MAX_LEN` (32) and `DEFAULT_ISSUE_TYPES` (`CORE`). P-210 and P-213 call `snake_word` with them; neither writes a check of its own.

### 2.5 Explicit returns and the issues in these files
- The code this plan writes or changes returns explicit values: no `return undef`; a failure travels as `(RETURN_FAIL, $message)`.
- #200: `AAPP::Util::plan_number` accepts a bare number (`128`); `AAPP::State::resolve_plan_path` reuses it instead of matching on its own.
- #280: `AAPP::Logger` prints to STDERR through a UTF-8 layer, so a message with non-ASCII text prints without the `Wide character` warning.

### 2.6 The contracts
- `lib/docs/core/util.md`: `args_read`, `snake_word`, `plan_number`, `plan_sort`.
- `lib/docs/core/runner.md`: the trailing flags, the result, the renderer, the dispatcher's refusal, the declared stream, the second path.
- `docs/reference/02-cli-commands-and-verbs.md` gains, before the commands, a section **How to read a command line**, for people:
  - the order of a command: noun, action, targets, keywords and tokens (in any order), texts, then `json` and `quiet`;
  - the notation, each with an example: no brackets = required; `[ … ]` = optional; `( a | b )` = one of; `[ x [ x ]... ]` = zero, one or more; `x [ x ]...` = one or more; the four counts by name;
  - texts: their number is fixed, each required; an optional text is a keyword value (`reason "<text>"`);
  - quotes: the shell removes them, so an argument equal to a word of the command is that word, and a trailing `json` or `quiet` is the flag;
  - refusals: an unknown word refuses the whole command before any write, and each refusal points to `aapp help <verb>`.

  The forms themselves are each member's.
- `CHEATSHEET.md` gains a one-line legend of the notation above its tables, and `MANUAL.md` a short section pointing to the 02 page.
- `docs/reference/08-output-json.md`: the JSON document of every command (`message`, the error document on any failure).

### 🔄 Migration & Compatibility Strategy
- **Compatibility Mode**: `Clean Break` for the flags and the reader.
- **Fallback Inventory**:
  - **The second path** (§2.3): `AAPP::Runner` accepts a bare return number from a command not yet moved. Why: the suite stays green on the feature branch while the members move their commands. Retired by the final member of P-204, before the group's `done`.

---

## 🔨 3. Implementation Steps & Execution Checklist

### 🧪 Required Tests (Failure & Boundary Assertions)
> Test assertions that must fail before implementation and pass upon completion. Format: `path::test_name -> asserts <condition>`

`t/core/util.t` calls `AAPP::Util` directly on arguments and text: no repository, no git, no sandbox (the text class of P-159), as `t/core/doc_plan.t` does. `t/core/runner.t` runs the run step and the renderer in process on arguments and result hashes; only the entry's refusal (`aapp bogus json`) and the help runs call `aapp`, in an empty directory.

Task 1.1, the reader:
- [ ] `t/core/util.t::test_args_read_keywords_and_tokens` -> keyword pairs of each count and tokens in any order, then 0, 1 or 2 texts
- [ ] `t/core/util.t::test_args_read_targets_by_count` -> `one`, `optional`, `one-plus` and `optional-plus` targets read before the keywords, a list for a `-plus` one
- [ ] `t/core/util.t::test_args_read_target_check_refused` -> a target its check refuses is named in the refusal; the check is called silent
- [ ] `t/core/util.t::test_args_read_spec_last_target_only` -> a spec with an `optional` or `-plus` target before another target is refused
- [ ] `t/core/util.t::test_args_read_keyword_takes_next` -> a keyword value equal to a token name (`note force`) stays the keyword's value
- [ ] `t/core/util.t::test_args_read_word_is_word` -> a lone argument equal to a token of the spec is the token, so a missing text is refused
- [ ] `t/core/util.t::test_args_read_unknown_refuses_all` -> one unknown argument refuses the whole command, with every other argument valid
- [ ] `t/core/util.t::test_args_read_refusals` -> keyword without value or with an empty one, a keyword more often than its count allows, missing required keyword, keyword or token after a text, too many or too few texts, an empty text; each message ends `see 'aapp help <verb>'`
- [ ] `t/core/util.t::test_args_read_prints_nothing` -> a refusal returns `(RETURN_FAIL, $message)` and prints nothing

Task 2.1, the flags:
- [ ] `t/core/runner.t::test_flags_from_the_end` -> `json`, `quiet`, `json quiet` and `quiet json` at the end set the flags
- [ ] `t/core/runner.t::test_flag_not_last_is_an_argument` -> `json` before another argument reaches the command as an argument
- [ ] `t/core/runner.t::test_flag_twice_refused` -> `json json` is refused
- [ ] `t/core/util.t::test_args_read_quiet_by_spec` -> `quiet` is refused unless the spec takes it

Task 3.1, the result and the renderer:
- [ ] `t/core/runner.t::test_render_text` -> a result prints its message and its notices; under `quiet` the info lines are left out
- [ ] `t/core/runner.t::test_render_json_fields_top_level` -> under `json` the envelope holds the command's fields at the top level, or `message`
- [ ] `t/core/runner.t::test_render_failure_error_document` -> a failed result prints the error document on stdout and its message on stderr

Task 3.2, the dispatcher and a trailing `help`:
- [ ] `t/core/runner.t::test_unknown_word_json_error_document` -> `aapp bogus json` prints the error document
- [ ] `t/core/runner.t::test_bare_noun_prints_its_help` -> a noun without a word prints the same text as `aapp help <noun>` and exits 0
- [ ] `t/core/runner.t::test_trailing_help_at_every_layer` -> `aapp plan draft help` and `aapp issue log help` print their help and write nothing; `-h` and `--help` do the same; a trailing `help full` prints the full help

Task 3.3, the alias table:
- [ ] `t/core/runner.t::test_alias_forwards_to_canonical` -> a fixture table line `old	new	renamed` makes `old` run `new`; a canonical name is found before the table
- [ ] `t/core/runner.t::test_alias_table_lines_need_reason` -> a line without a reason, or naming an unknown canonical name, fails the table check

Task 3.4, the declared stream:
- [ ] `t/core/runner.t::test_declared_stream_to_stderr_under_json` -> a command that declares a stream prints it to stderr under `json`, and stdout holds one object

Task 3.5, the second path:
- [ ] `t/core/runner.t::test_bare_number_passes_through` -> a command returning a bare number exits with its code, its own output unchanged

Task 4.1, the word check:
- [ ] `t/core/util.t::test_snake_word_list_and_text` -> a list and a single text are matched regardless of case; the allowed spelling is returned
- [ ] `t/core/util.t::test_snake_word_refusals` -> a hyphen, a space, an empty value and a value over `$max_len` are refused

Task 4.2, #200:
- [ ] `t/core/util.t::test_plan_number_bare` -> `128`, `P-128`, `P128`, `p128`, `P-0128` and `P128-slug.md` give 128; `#128`, `128x` and an empty value give none

Task 4.3, #280:
- [ ] `t/core/runner.t::test_print_msg_non_ascii_no_warning` -> an `[ ERROR ]` line with an emoji and accented letters prints without a warning

### Phase 1: The reader
- [ ] Task 1.1: `AAPP::Util::args_read` (§2.1). Tests: Required Tests, Task 1.1.

### Phase 2: The flags
- [ ] Task 2.1: `AAPP::Runner::run` takes `json` and `quiet` from the end only (§2.2); the reader refuses `quiet` where the spec does not take it. Tests: Required Tests, Task 2.1. Checked unchanged, as a runner not yet moved reads a mid-line word itself:
  - `t/core/release.t::test_json_contract` -> `release <version> json check`: the `json` reaches `release` as its own option
  - `t/verb/test.t::test_runs_kit_suites_never_the_repos`, `t/core/install.t::test_linked_kit_runs_as_real_path`, `t/core/install.t::test_test_verb_runs_a_named_suite` -> `test quiet …`: the `quiet` reaches `aapp test` as its own modifier
  - `t/core/output_json.t::test_error_codes` -> `issue list sideways json` and `status short json` stay usage errors

### Phase 3: The result and the renderer
- [ ] Task 3.1: The result and the renderer (§2.3). Tests: Required Tests, Task 3.1. Checked unchanged:
  - `t/core/output_json.t::test_status_json_parses`, `t/core/output_json.t::test_issue_list_json_parses`, `t/core/output_json.t::test_failure_is_error_document`, `t/core/output_json.t::test_notices_grouped_by_level` -> the `status` and `issue list` documents as before
- [ ] Task 3.2: The dispatcher: a bare noun prints its help; an unknown word's refusal is a result; a trailing `help` at every layer. Tests: Required Tests, Task 3.2. Checked unchanged:
  - `t/verb/help.t::test_help_after_verb`, `t/verb/help.t::test_help_flag_full`, `t/verb/help.t::test_help_unknown_verb`, `t/core/verb_contracts.t::test_help_unknown_verb_refuses` -> `aapp <verb> help`, `-h`, `--help`, `--help full`, and the unknown verb's refusal
  - `t/core/hooks.t::test_action_plugin_fallthrough` -> an unknown command is refused; a plugin answers its own `help`
- [ ] Task 3.3: The alias table and `canonical_name`. Tests: Required Tests, Task 3.3.
- [ ] Task 3.4: The declared stream. Tests: Required Tests, Task 3.4.
- [ ] Task 3.5: The second path. Tests: Required Tests, Task 3.5.

### Phase 4: The word check, the constants and the issues
- [ ] Task 4.1: `AAPP::Util::snake_word` and the issue-field constants (§2.4). Tests: Required Tests, Task 4.1.
- [ ] Task 4.2: #200, `plan_number` accepts a bare number and `resolve_plan_path` reuses it. Tests: Required Tests, Task 4.2. Checked unchanged:
  - `t/core/plan_resolver.t::test_resolve_numeric_id_forms` -> `P-13`, `p-13`, `P13`, `13` and zero-padded forms still resolve plan 13, now through `plan_number`
  - `t/core/plan_resolver.t::test_resolve_refuses_issue_reference` -> `#13` still refused
- [ ] Task 4.3: #280, the UTF-8 layer on STDERR. Tests: Required Tests, Task 4.3. Checked unchanged:
  - `t/verb/plan/amend.t::test_amend_decision_stamps_its_section`, `t/core/integrate.t::test_group_done_releases_buffer_and_writes_utf8` -> no `Wide character` warning

### Phase 5: Contracts and documentation
- [ ] Task 5.1: `lib/docs/core/util.md` and `lib/docs/core/runner.md` (§2.6), each naming every test of its file. Checked unchanged: `t/core/verb_contracts.t::test_core_contract_per_suite` and `t/core/verb_contracts.t::test_every_core_test_named_by_contract` pass with the two new files.
- [ ] Task 5.2: `docs/reference/02-cli-commands-and-verbs.md`: the section "How to read a command line" (§2.6); `CHEATSHEET.md`: the notation legend; `MANUAL.md`: its pointer to the 02 page.
- [ ] Task 5.3: `docs/reference/08-output-json.md`: every command's document, `message`, the error document.
- [ ] Task 5.4: Nothing in `ARCHITECTURE.md` or `.agents/CODEMAP.md`: P-204's `## Architecture & Codemap` holds them.

### Phase 6: Verification
- [ ] Task 6.1: Full suite (`aapp test strict quiet`); log every finding outside the Target Files as an issue.

---

## 💥 4. Blast Radius & System Boundaries

### 📂 Target Files (Modifications & Additions)
> **Rule for Execution Agent:** You are strictly forbidden from modifying any files outside of this explicit list without prior human approval.
>
> **Authoring rule:** the **first** `backticked path` on a line is the target. Everything after it is prose.
- [ ] `lib/AAPP/Util.pm` -> `args_read`, `snake_word`, `plan_number` (#200).
- [ ] `lib/AAPP/Constants.pm` -> The issue-field constants.
- [ ] `lib/AAPP/Runner.pm` -> The trailing flags, the renderer, the dispatcher (bare noun, refusal), the declared stream, the second path, `canonical_name`.
- [ ] `NEW FILE` -> `lib/aliases.tsv` -> The alias table: its header line.
- [ ] `aapp` -> The entry looks a command up through `canonical_name`.
- [ ] `lib/AAPP/Logger.pm` -> `quiet` in the renderer; the UTF-8 layer on STDERR (#280).
- [ ] `lib/AAPP/JSON.pm` -> The document with the command's fields and `message`.
- [ ] `lib/AAPP/Tests.pm` -> `%LIBRARIES` gains `runner => 'AAPP::Runner'`, so `t/core/runner.t` calls its functions directly (`lib_call`).
- [ ] `lib/AAPP/State.pm` -> `resolve_plan_path` reuses `plan_number` (#200).
- [ ] `NEW FILE` -> `lib/docs/core/util.md` -> Its contract.
- [ ] `NEW FILE` -> `lib/docs/core/runner.md` -> Its contract.
- [ ] `NEW FILE` -> `t/core/util.t` -> Its tests.
- [ ] `NEW FILE` -> `t/core/runner.t` -> Its tests.
- [ ] `docs/reference/02-cli-commands-and-verbs.md` -> "How to read a command line": the order, the notation, texts, quotes, refusals.
- [ ] `CHEATSHEET.md` -> The notation legend.
- [ ] `MANUAL.md` -> A short section pointing to "How to read a command line".
- [ ] `docs/reference/08-output-json.md` -> Every command's document.

### 🧪 Required Test Files
> Test files that must prove this plan's failure cases. Frozen with the blast radius.
- `t/core/util.t`
- `t/core/runner.t`

### 🛑 Out of Bounds (Do Not Touch)
- [ ] `lib/AAPP/Runner/` -> No runner moves here; each member moves its own commands.

### Amendments
- **DEV-1** 2026-11-25 · `lib/AAPP/Tests.pm` · verb_call runs a command through AAPP::Runner::call_module (flags taken, a result rendered) so the members' moved commands render in tests as through aapp
- **DEV-2** 2026-11-25 · `t/core/runner.t` · test_unknown_word_json_error_document runs aapp bogus json in an empty repository, not an empty directory: outside a repository an unknown word may be a project's plugin and keeps the repository diagnostic

---

## ❓ 5. Open Questions (Optional / Gate)
* [x] **Question 1 (Every command):** every command moves to the reader and the renderer inside group P-204, each in the member that owns it; none is left for a later plan. Decided 2026-11-24.

---

## 📦 6. Change Log & Refinement History
* **2026-11-25:** Plan activated into ⚡ In Development via start.
* **2026-11-25:** Plan locked and frozen into 🔷 Frozen via freeze.
* **2026-11-25:** `lib/AAPP/Tests.pm` joins the Target Files: `%LIBRARIES` gains `runner`, so `t/core/runner.t` tests the flags, the alias table check and the renderers by direct call (P-204 §2, text tested as text).
* **2026-11-25:** Test inventory: the new tests in §3 Required Tests by task, `t/core/util.t` and `t/core/runner.t` in §4; each task names the existing tests it keeps green; the bare-number resolver test dropped, as `test_resolve_numeric_id_forms` covers it.
* **2026-11-24:** §2.3: a noun given without a word prints its help (exit 0); an unknown word is refused; the alias table `lib/aliases.tsv` and its one lookup `canonical_name`; a trailing `help` at every layer prints that command's help.
* **2026-11-24:** §2.1: the spec gains `targets`, each with a count and a check (the existing function of its kind, passed by the runner); one set of counts for targets and keywords (`one`, `optional`, `one-plus`, `optional-plus`); only the last target may be optional or repeated; three tests. §2.6: "How to read a command line" in the 02 page, the CHEATSHEET legend and the MANUAL pointer. A kind whose names hold hyphens keeps its own lookup, never `snake_word`.
* **2026-11-24:** File renamed from P156-argument-order.md to P156-command-reader-and-result.md.
* **2026-11-24:** The foundations of P-204: the reader refuses any unknown argument and prints nothing; the trailing flags; one result and one renderer; `snake_word` and the issue-field constants; the second path; #200 and #280. Q1 reversed: every command moves inside the group.
* **2026-11-24:** Design review refinements: dropped `lib/AAPP/Tests.pm` (already in `%LIBRARIES`), specified `args_read` return/error contract and multi-word token matching, and added §3 test inventory.
* **2026-11-23:** The user documentation its change touches is this plan's own work: the pages join the Target Files, with a task (P-204 §2).
* **2026-11-23:** Q1: the commands no member changes move to the reader in a later plan.
* **2026-11-23:** Cut down for group P-204: the shared argument reader only, first in the group; the command changes went to P-210 (issue lane), P-211 (commit), P-212 (pause), P-213 (pickup), P-214 (plan and review arguments, subjects).
* **2026-11-22:** File renamed from P156-cli-grammar-standardization.md to P156-argument-order.md.
* **2026-11-19:** Aligned with P-153: group joining (`plan join`/`leave`, `draft … group`, `restore … group`) leaves `aapp plan`; `GroupDoc.pm` is `lib/AAPP/Doc/Group.pm`.
* **2026-11-18:** §2.4 and Phase 5: plans commit subjects name the event that wrote them.
* **2026-11-12:** Initial blueprint authoring: codified kit-wide unified command grammar (`aapp <noun> <action> <target> [<keyword> <value>]... ["free text"]`), disambiguated `issue abort` from `withdraw`, established `pause hold`, and constructed the comparative command matrix.
