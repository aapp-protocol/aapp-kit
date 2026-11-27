# 🗺️ Plan P-217: Core Commands
* **Created:** 2026-11-24 | **Last Refined:** 2026-11-24
* **Target Issue / Milestone:** none
* **Plan ID:** P-217
* **Changelog:** Changed: status, help, test, release and develop read the grammar and answer through the result renderer; aapp help shows how to read a command line; test streams its run
* **Commit Mode:** microcommits
* **Changelog Mode:** plan
* **Status:** ⚡ In Development
* **Also Closes:** #233, #214
* **Base:** `e722637f` (feature/cli-grammar-standardization)
* **Worktree:** .workspace/P217 (plan/P217-core-commands)
* **Group:** P-204
* **Commits:** `22d9f718`, `0644b402`, `1e22eccb`, `52b5d8bb`, `76e7281b`, `d396a86b`, `32430e57`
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
The kit's core commands (`status`, `help`, `test`, `release`, `develop`) read and print each in their own way:
- `status` has a dead `json` check;
- `test` has its own parser (`AAPP::Tests::parse_args`) and a `help` word of its own;
- `release` checks `json` among its options;
- `help` prints a contract's markdown raw (#233);
- `status` ignores the order of queued group members (#214).

**Goal:** these five commands follow P-204 §2. Each declares its spec, reads through `AAPP::Util::args_read` and returns its result to the renderer (P-156). `aapp help` shows how to read a command line, and `test` runs as the declared stream P-156 provides.

---

## 2. Technical Blueprint

### 2.1 Command forms
In the help notation of P-204 §2; `[ json ]` and `[ quiet ]` are the trailing flags.

| Today | After |
| :--- | :--- |
| `status [short \| plans \| json]` | `status [ short \| plans ]` |
| `help [<verb> [full]]` | `help [ <verb> [ full ] ]` |
| `test [modifier…] [verb [name] \| file <name>… \| suite…]` | `test [ <selector> [ <selector> ]... ] [ list ] [ strict ] [ bail ] [ jobs <n> ]` |
| | `test verb [ <name> [ <name> ]... ] [ list ] [ strict ] [ bail ] [ jobs <n> ]` |
| | `test file <name> [ <name> ]... [ list ] [ strict ] [ bail ] [ jobs <n> ]` |
| `release <version-or-bump> [check] [yes] [push] [json] [unverified] [no-archive] [no-changelog]` | `release <version-or-bump> [ check ] [ yes ] [ push ] [ unverified ] [ no-archive ] [ no-changelog ]` |
| `develop` | `develop` |

The targets, by count and check (P-156 §2.1):
- `help`'s `<verb>`: `optional`, checked by the verb catalog lookup (`Help.pm::_find_verb_entry`, `lib/verbs.tsv`);
- `test`'s selectors and names: `optional-plus` (`one-plus` after `file`); the check refuses only an empty argument, and `AAPP::Tests::select_tests` decides what matches, as today (a selector matches a test file, a name or a description);
- `release`'s `<version-or-bump>`: `one`, checked by one silent function split out of `Release.pm`'s inline check, `AAPP::Runner::Release::version_or_bump($given)` (`$VERSION_RE`, `@BUMPS`).

Other rules:
- `test` takes `quiet`; `AAPP::Runner::Test` stops putting `quiet` back into the arguments, since the engine reads `$AAPP::Runner::global_quiet`. `file` and `verb` are its words, the names their last target (P-204 §2).
- `aapp test help` leaves with `help` in `@MODIFIERS` and `AAPP::Tests::print_help`: `aapp help test` is the one help.
- `AAPP::Tests::parse_args` leaves: the spec and `args_read` replace it (P-204 §2, one reader).
- The repository's docs-only test gate (`.agents/hooks/test-gate.sh`) already runs `AAPP_TEST_SANDBOX_STRICT=1 ./aapp test file doc_links quiet`, a form both readers accept; its full gate, `./aapp test strict quiet`, stays valid.

### 2.2 `aapp help`
- With no verb, the catalog starts with the one-line legend of the notation (P-204 §2), the same line as `CHEATSHEET.md`'s, pointing to "How to read a command line" in `docs/reference/02-cli-commands-and-verbs.md`.
- With a verb, it prints the contract's first line, then the contract wrapped to the terminal width (`AAPP::Text::out_wrap`, `AAPP::Output::out_width`), with the backticks of code spans dropped and each form of the verb on its own line (#233). `full` adds the refusals and effects, as today.
- Its result: `data` holds the verb, its forms and the text; under `json` the document holds them unwrapped.

### 2.3 `aapp status`
- `short` and `plans` are tokens; `json` is the trailing flag, and the dead check (`Status.pm:38`) leaves.
- Its result is the briefing's records: `data` holds the document of `docs/reference/08-output-json.md`, unchanged (`t/core/output_json.t`).
- #214: the plan board and the Overview's Roadmap follow `plans_road_map.md` for members nested under their group too; the Roadmap names the first three plans of the queue, not of the file.
- `Status.pm` is changed by P-205 (step 2, its hints) and P-153 (step 3, a frozen group's next action) before this plan, which moves it to the result.

### 2.4 `aapp test`, the declared stream
- The run declares its stream (P-156 §2.3): each module's TAP results print as the module ends, and to stderr under `json`.
- Its result comes at the end: `rc`, a message with the counts, and `data` with the counts, the failed tests (file, name, message) and the skipped ones.
- The pre-done gate keeps reading the summary line (`Tests.pm`'s `$SUMMARY_TITLE`).

### 2.5 `aapp release` and `aapp develop`
- `release` returns the tag, the version, the bump, and what it published or simulated (`check`); `json` is the trailing flag, so it leaves `@OPTIONS`.
- `develop` takes no argument; its result names the links it made.

### 2.6 The issues in these runners
- #233 (§2.2) and #214 (§2.3), closed by this plan.

### 🔄 Migration & Compatibility Strategy
- **Compatibility Mode**: `Clean Break`.
- **Fallback Inventory**: `None (Clean Break)`: `AAPP::Tests::parse_args`, `aapp test help`, `json` among `release`'s options and `status`'s own `json` check leave the kit.

---

## 🔨 3. Implementation Steps & Execution Checklist
Order: step 4 of P-204, beside P-214, after P-205 and P-153 (both change `Status.pm`); before P-208 (the `status` result) and P-210 (`Help.pm`). Each task moves one command to its spec, `args_read` and its result. `version_or_bump` is tested by a direct call on text (P-204 §2).

### 🧪 Required Tests (Failure & Boundary Assertions)
> Test assertions that must fail before implementation and pass upon completion. Format: `path::test_name -> asserts <condition>`

Task 1.1, `aapp help`:
- [x] `t/verb/help.t::test_catalog_starts_with_legend` -> `aapp help` prints the notation legend above the verbs, the same line as `CHEATSHEET.md`'s
- [x] `t/verb/help.t::test_verb_text_wrapped_one_form_per_line` -> `aapp help issue` prints each form on its own line, the text wrapped to the width, no backticks
- [x] `t/verb/help.t::test_help_json_document` -> `aapp help commit json` prints one object with the verb, its forms and the text unwrapped
- [x] `t/verb/help.t::test_help_verb_is_short` -> altered: the synopsis and each Ingress line as `aapp help` renders them (wrapped, no backticks), not the contract's raw lines
- [x] `t/verb/help.t::test_help_verb_full` -> altered: `full` prints the whole contract rendered the same way
- [x] `t/verb/help.t::test_help_flag_full` -> altered: `aapp commit --help full` prints the same text as `aapp help commit full`
- [x] `t/verb/help.t::test_help_unknown_verb` -> altered: `aapp help nosuch` is refused by the verb catalog check, its message ending `see 'aapp help'`

Task 1.2, `aapp status`:
- [x] `t/verb/status.t::test_board_follows_queue_for_members` -> queued members nested under their group appear in the queue's order
- [x] `t/verb/status.t::test_roadmap_first_three_of_queue` -> the Overview's Roadmap names the first three plans of `plans_road_map.md`
- [x] `t/verb/status.t::test_unknown_token_refused` -> `aapp status sideways` is refused before any output, pointing to `aapp help status`

Task 1.3, `aapp test`:
- [x] `t/verb/test.t::test_modifiers_after_names` -> `test file a strict bail` runs `a` with both modifiers; `test strict file a` is refused
- [x] `t/verb/test.t::test_json_result_stream_to_stderr` -> under `json` stdout holds one object with the counts, the failed and the skipped tests; the TAP lines are on stderr
- [x] `t/verb/test.t::test_help_is_the_one_help` -> `aapp test help` prints the same text as `aapp help test` (P-156's trailing `help`); the engine's own usage is gone
- [x] `t/verb/test.t::test_file_runs_named_files_only` -> altered: `test file note list`, `test file doc_plan list`; a bare `test file` is refused by the `one-plus` count
- [x] `t/verb/test.t::test_verb_token_selects_one_suite` -> altered: `test verb note list`
- [x] `t/verb/test.t::test_parts_listed_under_their_verb` -> altered: `test verb plan list`
- [x] `t/verb/test.t::test_runs_kit_suites_never_the_repos` -> altered: `test mini quiet`
- [x] `t/verb/test.t::test_interrupt_cleans_up` -> altered: `test m1 jobs 1`
- [x] `t/core/install.t::test_linked_kit_runs_as_real_path` -> altered: `test file test_engine quiet`
- [x] `t/core/install.t::test_test_verb_runs_a_named_suite` -> altered: `test verb_contracts quiet`

Task 1.4, `aapp release`:
- [x] `t/core/release.t::test_version_or_bump_forms` -> `1.0`, `1.0.0`, `v1.0.0-rc.1`, `patch`, `minor`, `major` pass; anything else fails, silent; a direct call
- [x] `t/core/release.t::test_json_contract` -> altered: `release 1.0.0 check json` prints one object, the tag and the version at the top level; `release 1.0.0 json check` is refused, `json` not being last; the `json_field` helper calls `check json`

Task 1.5, `aapp develop`:
- [x] `t/core/install.t::test_develop_refuses_argument` -> any argument is refused; nothing is linked

### Phase 1: The commands, one task each
- [x] Task 1.1: `aapp help`, the legend, the readable contract (#233). Tests: Required Tests, Task 1.1. Checked unchanged: `t/verb/help.t::test_help_names_full`, `t/verb/help.t::test_help_after_verb`, `t/verb/help.t::test_help_after_verb_without_contract`, `t/core/verb_contracts.t::test_help_unknown_verb_refuses`.
- [x] Task 1.2: `aapp status`, its `json` check leaves; #214. Tests: Required Tests, Task 1.2. Checked unchanged:
  - the other tests of `t/verb/status.t`: the briefing's text is the result's message, as before; `test_short_json_refused` keeps `status short json` a usage error, `short` being the one-line terminal briefing
  - `t/core/output_json.t::test_status_json_parses`, `test_fields_match_reference`, `test_failure_is_error_document`, `test_error_codes`: the status document as before
- [x] Task 1.3: `aapp test`, its spec in place of `AAPP::Tests::parse_args`, the declared stream. Tests: Required Tests, Task 1.3. Checked unchanged: the other tests of `t/verb/test.t` (`test list`, a selector, `jobs <n>` before a trailing `quiet`, `test_jobs_refuses_non_number`); `t/core/test_engine.t`.
- [x] Task 1.4: `aapp release`, `version_or_bump` split out. Tests: Required Tests, Task 1.4. Checked unchanged: `t/core/release.t::test_version_forms`, `test_bump_tokens_from_last_tag` (through the altered helper), `test_phase_a_gates`, `test_reachability_and_bundling`, `test_rollback_on_hook_failure`.
- [x] Task 1.5: `aapp develop`. Tests: Required Tests, Task 1.5. Checked unchanged: `t/core/install.t::test_develop_links_live_clone`, `test_develop_hook_seeding`, `test_install_after_develop`.

### Phase 2: Contracts and documentation
- [x] Task 2.1: Contracts `lib/docs/verbs/status.md`, `help.md`, `test.md`, `lib/docs/core/release.md`, `lib/docs/core/install.md`, `lib/docs/core/test_engine.md`, each form in the help notation; `CHEATSHEET.md`.
- [x] Task 2.2: The user pages this plan's change touches (P-204 §2): `docs/reference/02-cli-commands-and-verbs.md`, `docs/reference/08-output-json.md` (the `help`, `test`, `release` and `develop` documents); each re-checked against the code at refine.
- [x] Task 2.3: Nothing in `ARCHITECTURE.md` or `.agents/CODEMAP.md`: P-204's `## Architecture & Codemap` holds the changes.

### Phase 3: Verification
- [x] Task 3.1: Full suite (`aapp test strict quiet`); log every finding outside the Target Files as an issue (`aapp issue log`).

---

## 💥 4. Blast Radius & System Boundaries

### 📂 Target Files (Modifications & Additions)
> **Rule for Execution Agent:** You are strictly forbidden from modifying any files outside of this explicit list without prior human approval.
>
> **Authoring rule:** the **first** `backticked path` on a line is the target. Everything after it is prose.
- [ ] `lib/AAPP/Runner/Status.pm` -> Spec and result; its `json` check leaves; #214.
- [ ] `lib/AAPP/Runner/Help.pm` -> Spec and result; the legend; the readable contract (#233).
- [ ] `lib/AAPP/Runner/Test.pm` -> Spec and result; `quiet` from the flag.
- [ ] `lib/AAPP/Tests.pm` -> `parse_args` leaves; the declared stream; the result.
- [ ] `lib/AAPP/Runner/Release.pm` -> Spec and result; `version_or_bump`; `json` leaves `@OPTIONS`.
- [ ] `lib/AAPP/Runner/Develop.pm` -> Spec and result.
- [ ] `lib/docs/verbs/status.md` -> The form and tests.
- [ ] `lib/docs/verbs/help.md` -> The form and tests.
- [ ] `lib/docs/verbs/test.md` -> The forms and tests.
- [ ] `lib/docs/core/release.md` -> The form and tests.
- [ ] `lib/docs/core/install.md` -> `develop`'s test; the two `aapp test` lines in the new order.
- [ ] `lib/docs/core/test_engine.md` -> The stream and the result.
- [ ] `t/verb/status.t` -> #214.
- [ ] `t/verb/help.t` -> The legend, #233.
- [ ] `t/verb/test.t` -> The forms, the stream.
- [ ] `t/core/release.t` -> `version_or_bump`, `json` last.
- [ ] `t/core/install.t` -> `develop` refuses an argument; the `aapp test` calls in the new order.
- [ ] `CHEATSHEET.md` -> The forms.
- [ ] `docs/reference/02-cli-commands-and-verbs.md` -> The core forms.
- [ ] `docs/reference/08-output-json.md` -> The core documents.
- [x] `lib/AAPP/Runner/Help.pm` -> R19 (by P-153)

### 🧪 Required Test Files
> Test files that must prove this plan's failure cases. Frozen with the blast radius.
- `t/verb/help.t`
- `t/verb/status.t`
- `t/verb/test.t`
- `t/core/release.t`
- `t/core/install.t`

### 🛑 Out of Bounds (Do Not Touch)
- [ ] `lib/AAPP/Hooks/WriteGuard.pm` -> Unchanged.
- [ ] `templates/` -> The shared texts are the final member's.

### Amendments
- R19 2026-11-26 · `lib/AAPP/Runner/Help.pm` · The short forms become lib/aliases.tsv lines (P-153 Task 3.3a): help resolves a topic through AAPP::Runner::canonical_name, not short_form (by P-153, landed `3e560551`)
- **DEV-1** 2026-11-27 · `lib/AAPP/Tests.pm` · The trailing help is taken out of this plan (P-220 Task 4.4 removes it): test_help_is_the_one_help is not written, and test's own help word leaves with no claim on what 'aapp test help' prints
- **DEV-2** 2026-11-27 · `lib/docs/core/test_engine.md` · test_engine.md is left unchanged: a core contract lists its tests only, and the stream and the result are described in lib/docs/verbs/test.md (Task 1.3)

---

## ❓ 5. Open Questions (Optional / Gate)
*(None — design is fully specified)*

---

## 📦 6. Change Log & Refinement History
* **2026-11-26:** Plan frozen and activated into ⚡ In Development via freeze-start.
* **2026-11-25:** Test inventory: new and altered tests in §3 Required Tests by task (the `aapp test` callers with modifiers before names, `release`'s `json` before `check`, the help tests on the rendered contract); the planned `file` and `json last` tests folded into the existing ones; `aapp test help` prints `aapp help test` (P-156); the tests kept green named per task; five test files in §4.
* **2026-11-24:** Drafted for group P-204: `status`, `help`, `test`, `release` and `develop`, one task each, through `args_read` and the result renderer; `help` shows the notation legend and a readable contract (#233); `status` follows the queue for group members (#214); `test` is the declared stream, `file` and `verb` its words, `parse_args` and `test help` leave; `release`'s `version_or_bump`.
