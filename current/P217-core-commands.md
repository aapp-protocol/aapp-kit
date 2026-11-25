# 🗺️ Plan P-217: Core Commands
* **Created:** 2026-11-24 | **Last Refined:** 2026-11-24
* **Target Issue / Milestone:** none
* **Plan ID:** P-217
* **Changelog:** Changed: status, help, test, release and develop read the grammar and answer through the result renderer; aapp help shows how to read a command line; test streams its run
* **Commit Mode:** microcommits
* **Changelog Mode:** plan
* **Status:** 🟣 Under Review
* **Also Closes:** #233, #214
* **Base:** none
* **Group:** P-204
* **Commits:** none
<!-- AAPP-PROTOCOL:START v0.9.0 -->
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

### 2.2 `aapp help`
- With no verb, the catalog starts with the one-line legend of the notation (P-204 §2), the same line as `CHEATSHEET.md`'s, pointing to "How to read a command line" in `docs/reference/02-cli-commands-and-verbs.md`.
- With a verb, it prints the contract's first line, then the contract wrapped to the terminal width (`AAPP::Text::out_wrap`, `AAPP::Output::out_width`), with the backticks of code spans dropped and each form of the verb on its own line (#233). `full` adds the refusals and effects, as today.
- Its result: `data` holds the verb, its forms and the text; under `json` the document holds them unwrapped.

### 2.3 `aapp status`
- `short` and `plans` are tokens; `json` is the trailing flag, and the dead check (`Status.pm:38`) leaves.
- Its result is the briefing's records: `data` holds the document of `docs/reference/08-output-json.md`, unchanged (`t/core/output_json.t`).
- #214: the plan board and the Overview's Roadmap follow `plans_road_map.md` for members nested under their group too; the Roadmap names the first three plans of the queue, not of the file.
- `Status.pm` is changed in step 2 by P-205 first (its hints); this plan starts its `Status.pm` work after P-205's `done` and rebases onto it.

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
Order: step 2 of P-204, beside P-205; its `Status.pm` work after P-205's `done`. Each task moves one command to its spec, `args_read` and its result. The tests already in each command's test file (`lib/docs/verbs/status.md`, `help.md`, `test.md`, `lib/docs/core/release.md`, `lib/docs/core/install.md`) are listed at refine with `aapp tdd`; the new and changed tests are named here. `version_or_bump` is tested by a direct call on text (P-204 §2).

### 🧪 Required Tests (Failure & Boundary Assertions)
> Test assertions that must fail before implementation and pass upon completion. Format: `path::test_name -> asserts <condition>`

### Phase 1: The commands, one task each
- [ ] Task 1.1: `aapp help`, the legend, the readable contract (#233). Tests:
  - `t/verb/help.t::test_catalog_starts_with_legend` -> `aapp help` prints the notation legend above the verbs
  - `t/verb/help.t::test_verb_text_wrapped_one_form_per_line` -> `aapp help issue` prints each form on its own line, the text wrapped to the width, no backticks
  - `t/verb/help.t::test_unknown_verb_refused` -> `aapp help nosuch` is refused by the verb catalog check
- [ ] Task 1.2: `aapp status`, its `json` check leaves; #214. Tests:
  - `t/verb/status.t::test_board_follows_queue_for_members` -> queued members nested under their group appear in the queue's order
  - `t/verb/status.t::test_roadmap_first_three_of_queue` -> the Overview's Roadmap names the first three plans of `plans_road_map.md`
  - `t/core/output_json.t::test_status_json_parses` -> checked unchanged
- [ ] Task 1.3: `aapp test`, its spec in place of `AAPP::Tests::parse_args`, the declared stream. Tests:
  - `t/verb/test.t::test_file_names_one_plus` -> `test file a b` selects both; `test file` alone is refused
  - `t/verb/test.t::test_modifiers_after_names` -> `test file a strict bail` runs `a` with both modifiers
  - `t/verb/test.t::test_json_result_stream_to_stderr` -> under `json` stdout holds one object with the counts and failures; the TAP lines are on stderr
  - `t/verb/test.t::test_help_word_gone` -> `aapp test help` is refused as an unknown selector match
- [ ] Task 1.4: `aapp release`, `version_or_bump` split out. Tests:
  - `t/core/release.t::test_version_or_bump_forms` -> `1.0`, `1.0.0`, `v1.0.0-rc.1`, `patch`, `minor`, `major` pass; anything else fails, silent; a direct call
  - `t/core/release.t::test_release_json_last` -> `release patch check json` prints one object; `json` before an option is refused
- [ ] Task 1.5: `aapp develop`. Test: `t/core/install.t::test_develop_refuses_argument` -> any argument is refused; nothing is linked.

### Phase 2: Contracts and documentation
- [ ] Task 2.1: Contracts `lib/docs/verbs/status.md`, `help.md`, `test.md`, `lib/docs/core/release.md`, `lib/docs/core/install.md`, `lib/docs/core/test_engine.md`, each form in the help notation; `CHEATSHEET.md`.
- [ ] Task 2.2: The user pages this plan's change touches (P-204 §2): `docs/reference/02-cli-commands-and-verbs.md`, `docs/reference/08-output-json.md` (the `help`, `test`, `release` and `develop` documents); each re-checked against the code at refine.
- [ ] Task 2.3: Nothing in `ARCHITECTURE.md` or `.agents/CODEMAP.md`: P-204's `## Architecture & Codemap` holds the changes.

### Phase 3: Verification
- [ ] Task 3.1: Full suite (`aapp test strict quiet`); log every finding outside the Target Files as an issue (`aapp issue log`).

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
- [ ] `lib/docs/core/install.md` -> `develop`'s test.
- [ ] `lib/docs/core/test_engine.md` -> The stream and the result.
- [ ] `t/verb/status.t` -> #214.
- [ ] `t/verb/help.t` -> The legend, #233.
- [ ] `t/verb/test.t` -> The forms, the stream.
- [ ] `t/core/release.t` -> `version_or_bump`, `json` last.
- [ ] `t/core/install.t` -> `develop` refuses an argument.
- [ ] `t/core/output_json.t` -> Checked unchanged.
- [ ] `CHEATSHEET.md` -> The forms.
- [ ] `docs/reference/02-cli-commands-and-verbs.md` -> The core forms.
- [ ] `docs/reference/08-output-json.md` -> The core documents.

### 🧪 Required Test Files
> Test files that must prove this plan's failure cases. Frozen with the blast radius.

### 🛑 Out of Bounds (Do Not Touch)
- [ ] `lib/AAPP/Hooks/WriteGuard.pm` -> Unchanged.
- [ ] `templates/` -> The shared texts are the final member's.

---

## ❓ 5. Open Questions (Optional / Gate)
*(None — design is fully specified)*

---

## 📦 6. Change Log & Refinement History
* **2026-11-24:** Drafted for group P-204: `status`, `help`, `test`, `release` and `develop`, one task each, through `args_read` and the result renderer; `help` shows the notation legend and a readable contract (#233); `status` follows the queue for group members (#214); `test` is the declared stream, `file` and `verb` its words, `parse_args` and `test help` leave; `release`'s `version_or_bump`.
