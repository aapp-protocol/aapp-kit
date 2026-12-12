# 🗺️ Plan P-220: CLI Grammar Cleanup
* **Created:** 2026-11-24 | **Last Refined:** 2026-11-25
* **Target Issue / Milestone:** none
* **Plan ID:** P-220
* **Changelog:** Changed: every command answers through the result renderer, the temporary second path removed; the seeds, skills and checklists name the new command forms; every help form follows the notation
* **Commit Mode:** microcommits
* **Changelog Mode:** plan
* **Status:** 📝 Refining
* **Base:** none
* **Group:** P-204
* **Commits:** none
<!-- AAPP-PROTOCOL:START v0.9.0 -->
<!-- AAPP-PROTOCOL:END -->

---

## 1. Context & Architectural Goal
Group P-204 moves every command to one reader and one result renderer, member by member. While it does, a command not yet moved still prints and returns a bare number: P-156's second path keeps the suite green on the feature branch. The kit's shared texts (the seeds, skills and checklists every adopter receives) name the command forms of many members at once, so no single member owns them.

**Goal:** the group's last member:
- removes the second path, so every command answers through the renderer;
- brings the shared texts to the new forms in one pass;
- checks that every help form follows the notation;
- holds the clean-up the other members find.

It stays 📝 Refining until its turn (P-204 §2): any member adds a clean-up task to §3, with a line in §2.4 saying what is removed and why.

---

## 2. Technical Blueprint

### 2.1 The second path leaves
- `AAPP::Runner`'s renderer accepts only a result hash (`{ rc, message, data, notices }`). A command returning a bare number is a defect, refused with an `[ ERROR ]` naming the command, exit 1.
- Every runner has been moved by then (P-204 §3, members 1–13); the full suite proves it, since a runner left behind fails its own tests.
- P-156's Fallback Inventory entry for the second path is closed by this plan.

### 2.2 The shared texts, one pass
The texts the members handed to this plan, each brought to the forms their plans set:
- `templates/seeds/AGENTS.md`:
  - the amend commands, `land-now`, and the `aapp commit` (code) vs `aapp plan commit` (plan files) contrast (P-205);
  - section "Plan groups": the target architecture read with `aapp group spec <group-id>`, or up to `<!-- AAPP-GROUP-SPEC:END -->`; the pipeline with `aapp group <group-id>`; the group commands under `aapp group` (P-153 §2.8);
  - the issue commands (P-210), the commit forms (P-211), `pause hold` (P-212);
  - the plan and review commands and the lifecycle prefix table (P-214).
- `templates/seeds/issues.md`: the ledger role note, the `Type` taxonomy (one word of `aapp.issueTypes`, the list's letters) and the fix commit form (P-210, P-211).
- `templates/seeds/plans_road_map.md`: the `## 🔧 Corrections` section and the queue's role note, which says that section's lines are written by `aapp amend archived` and its follow-ups, carry no order and are no person's queueing (P-208).
- `templates/checklists/execution-invariants.md`: the `hotfix` and commit forms (P-210, P-211).
- `templates/skills/aapp-fix/SKILL.md`: `issue fix`, `issue abort`, the commit form (P-210, P-211).
- `templates/skills/aapp-digest/SKILL.md` and `templates/skills/aapp-plan/SKILL.md`: the `issue log` form (P-210).
- `templates/skills/aapp-start/SKILL.md`: `issue hotfix` (P-210); member agents run `aapp group spec <group-id>` on start and resume (P-153).
- `templates/skills/aapp-done/SKILL.md`: `aapp done` as the alias of `aapp plan done`, through the kind switch; `land-now` (P-153, P-205).
- `templates/skills/aapp-pause/SKILL.md`: `pause hold`, the `issue log` form, the commit form (P-210, P-211, P-212).
- `templates/skills/aapp-review/SKILL.md`: `review flag` with its finding last (P-214).
- `templates/skills/aapp-hooks/registry.tsv`: its comment names `aapp hooks list` and `aapp hooks hash` (P-218).

At its turn this plan also searches every file under `templates/` for each old form the members' Fallback Inventories list (`hook-hash`, `hook-test`, `hook-run`, `hook-status`, `plugin-status`, `plan-status`, `plan amend`, `plan join`, `plan leave`, `land now`, `why "`, the leading `commit` message, `issue fix <n> abort`, the bare `pause <reason>`); a hit outside the list above joins it, with a §2.4 line. The installed copies under `.agents/` follow the templates through the kit's template sync (`aapp init`); this plan never edits `.agents/` itself.

### 2.3 The notation, checked
A test in `t/core/verb_contracts.t`, the file that checks the contracts, reads every verb contract's first line (`lib/docs/verbs/*.md`) and every form in `docs/reference/02-cli-commands-and-verbs.md`, and fails on:
- unbalanced `[ ]` or `( )`;
- a bracket without a space inside (`[x]`, `( a|b )`);
- `…` anywhere in a form;
- `...` not right after a `]`.

The same one-line legend stands in `aapp help` (P-217) and `CHEATSHEET.md` (P-156); P-217's `t/verb/help.t::test_catalog_starts_with_legend` checks they are equal.

### 2.4 The clean-up log
*Each task a member adds to §3 gets a line here: what is removed, why, and the member that found it.*

- `AAPP::Util::call_with_message` leaves (P-205, DEV-1): it turns the `[ ERROR ]` text of a shared helper that prints its own refusal into a result's message. The helpers still wrapped return `(RETURN_FAIL, $message)` instead, and their callers take it; the modules they live in join the Target Files at this plan's turn.
- `AAPP::Runner::Commit::changelog_sync` stops printing (P-211): it prints its `[Commit]` lines (the entry written or updated, no declaration, no `CHANGELOG.md`) and returns `(rc, written)`. P-211 wraps it in `call_with_message`, because a group's `done` also calls it (`lib/AAPP/Plan.pm`, the `changelog_sync( $gf, $gid, $wt )` call) and `lib/AAPP/Plan.pm` is out of P-211's bounds. It returns its lines as notices instead; both callers, `AAPP::Runner::Commit` and `AAPP::Plan`, take them. `lib/AAPP/Runner/Commit.pm` and `lib/AAPP/Plan.pm` join the Target Files at this plan's turn.
- The pickup documents join `docs/reference/08-output-json.md` (P-213): the fields after the envelope of `pickup list` (`total`, `shown`, `fingerprint`, `items`), `pickup categories` (`total`, `categories`), `pickup add` (`commit`, `ideas`), `pickup edit` and `pickup delete` (`commit`, `idea`), `pickup draft` (`commit`, `idea`, `plan`, `issue`) and `pickup commit` (`commit`, `paths`), each a `` ### `pickup <command>` `` table; `t/core/output_json.t`'s fixture gains a document of each, so `test_fields_match_reference` checks them. P-213 could not take that test file: the amend verb before P-205 lets no member request a file other members declare for its own change.
- `AAPP::Runner::Status`'s own pause reader (`_collect_pause`) leaves (P-212): it reads the snapshot and `.plans/PAUSED.md` a second time; the briefing takes `AAPP::Pause::pause_state`, the one reader `pause status` uses, and `status.pause` keeps its fields. `lib/AAPP/Runner/Status.pm` joins the Target Files at this plan's turn.
- The trailing `help` leaves (P-217): `aapp <command> … help` (`-h`, `--help`, `help full`) prints the help in place of the command, so a name or text ending in `help` cannot be given (`aapp test file help`). Only `aapp help <command>`, `aapp -h` and `aapp --help` stay; a stray `help` is an argument like any other, refused by a fixed grammar with its `see 'aapp help <noun>'`. What leaves:
    - `lib/AAPP/Runner.pm`: `read_flags`'s `help` and `full` (and their lines in its Purpose comment), `is_help_word`, the `help` rewrite in `call`, the "trailing help" words of `call`'s comment;
    - `aapp`: the trailing-help branch of the entry (`$flags->{help}` → `run_perl('help', …)`) and `known_topic` (R22); `@HELP_WORDS` stays for `aapp help`, `-h`, `--help` as the command;
    - `lib/AAPP/Runner/Help.pm`: "a last `help` prints the command's help" in `$LEGEND`, with `CHEATSHEET.md` line 8 (the same line), `MANUAL.md` line 79 where it says so;
    - tests: `t/core/runner.t::test_trailing_help_at_every_layer`; `t/verb/help.t::test_help_after_verb`, `test_help_after_verb_without_contract`, `test_help_flag_full`; `t/verb/test.t::test_help_is_the_one_help` (P-217's placeholder) with its line in `lib/docs/verbs/test.md`; A004's `flag_full`, `pause_help` and `<verb>_<help word>` runs (`t/actions/E0.pm`); the `aapp <plugin> help` check of `t/core/hooks.t::test_action_plugin_fallthrough`;
    - docs: `lib/docs/core/runner.md` (lines 8, 12, the test line 54), `lib/docs/verbs/help.md` (the `aapp <verb> help` Ingress and Effects lines, the three test lines), `lib/docs/verbs/pause.md` ("a trailing `help` prints it too"), `lib/docs/core/hooks.md` (`aapp <plugin> help`), `docs/reference/02-cli-commands-and-verbs.md` (the **Help.** paragraph, line 46; "`aapp <verb> help`, `-h` and `--help` work too", line 319), `CHEATSHEET.md` line 110, `templates/seeds/AGENTS.md` line 224 ("the same as `aapp <verb> help`");
    - `aapp plan draft help` drafts a plan named `help` and then points to `aapp help draft` and to renaming the plan (`aapp plan rename`).
  These files join the Target Files at this plan's turn.
- The release skill's form (P-217): `templates/skills/aapp-release/SKILL.md` line 37 shows `aapp release <version-or-bump> json yes`; `json` is the trailing flag, so it reads `aapp release <version-or-bump> yes json`. P-217 has `templates/` out of bounds.
- The checks that name a removed form leave (P-214): a clean break leaves nothing that names the old form, a test included. `t/verb/plan.t::test_plan_status_short_form_gone` drops its `aapp plan-status` check (P-153) and is named for what it keeps; `t/verb/amend.t::test_amend_is_its_own_verb` drops its `aapp plan amend` check (P-205); `t/core/group_docs.t`'s "no old form" check of the amend refusal leaves (P-205); their test lines in `lib/docs/verbs/plan.md` and `lib/docs/verbs/amend.md` follow. These files join the Target Files at this plan's turn.
- A bare noun answers the same short advisory kit-wide (P-214): `aapp <noun> <word>: <its words>; see 'aapp help <noun>'`, exit 0, in place of printing the noun's whole help (P-204 §2) or a noun's own answer. `aapp review` answers so since P-214; today `group`, `pause` and `amend` print their forms through `AAPP::Runner::delegate`, `issue` prints an `[ ERROR ]` advisory, and `pickup` and `hooks` run a default word. The one advisory lives in `AAPP::Runner::delegate`, and `review`'s own leaves; the bare-noun tests and their contract lines follow. These files join the Target Files at this plan's turn.
- `AAPP::Runner::Plan::outcome` leaves with `call_with_message` (P-214): the `plan` and `review` runners wrap the engine functions that print their own lines (`start`, `freeze`, `done_steps`, `abort_plan`, `rename_plan` and the others) and take the first caught line as the message. Those functions return `(rc, message, data)` instead and the runners build the result from it; `outcome` and its wrapping leave. Tests unchanged: the `t/verb/plan/` and `t/verb/review.t` checks of each command's message and data. These files join the Target Files at this plan's turn.
- The Amend verb line of P-204's `## Architecture & Codemap` is corrected (P-208, DEV-1): under `🎯 Plan Lifecycle & Integration Engine`, "`ledger_file` gives an archived plan its own ledger (P-208)" becomes "`amend archived` and its C actions take an archived plan's own file as their ledger (`AAPP::Plan::archived_file`, P-208); `ledger_file` is unchanged". `ledger_file` keeps returning a member's group ledger for its file in `done/`, which the member's `done` reads; P-208's heading request was withdrawn at its `done`.

### 🔄 Migration & Compatibility Strategy
- **Compatibility Mode**: `Clean Break`.
- **Fallback Inventory**: `None (Clean Break)`: P-156's second path leaves the kit here, the last fallback of the group.

---

## 🔨 3. Implementation Steps & Execution Checklist
Order: step 10 of P-204, alone and last; the group's `done` follows.

### 🧪 Required Tests (Failure & Boundary Assertions)
> Test assertions that must fail before implementation and pass upon completion. Format: `path::test_name -> asserts <condition>`

**Provisional (2026-11-25):** written before any member landed. Redo this inventory at this plan's turn, before freeze (§5): the members' clean-up tasks (Phase 4) bring their own tests, and the test files the members leave may differ from today's.

Task 1.1, the second path:
- [ ] `t/core/runner.t::test_bare_number_refused` -> a command returning a bare number is refused naming it, exit 1
- [ ] `t/core/runner.t::test_bare_number_passes_through` -> removed with the second path (P-156's)

Task 2.4, the skills:
- [ ] `t/core/install.t::test_skill_frontmatter` -> altered: `aapp-fix` names `aapp issue abort <num>` in place of `aapp issue fix <num> abort` (P-210)

Task 3.1, the notation:
- [ ] `t/core/verb_contracts.t::test_forms_follow_notation` -> every contract's first line and every 02 form: balanced brackets, a space inside each, no `…`, `...` only after `]`; a direct read of the files, no repository

Task 4.2, the pickup documents:
- [ ] `t/core/output_json.t::test_fields_match_reference` -> altered: the fixture holds a document of each pickup command, and each matches its `` ### `pickup <command>` `` table

### Phase 1: The second path
- [ ] Task 1.1: The renderer accepts only a result hash (§2.1); P-156's Fallback Inventory entry closed. Tests: Required Tests, Task 1.1. Checked unchanged: every other test of `t/core/runner.t`; the full suite (a runner left behind fails its own tests).

### Phase 2: The shared texts
- [ ] Task 2.1: `templates/seeds/AGENTS.md` (§2.2). Tests: checked unchanged: `t/core/verb_contracts.t::test_daily_verbs_in_agent_reference` and its other `templates/seeds/AGENTS.md` tests; `t/core/template_sync.t::test_agents_sync_keeps_project_rules`.
- [ ] Task 2.2: `templates/seeds/issues.md` and `templates/seeds/plans_road_map.md`.
- [ ] Task 2.3: `templates/checklists/execution-invariants.md`.
- [ ] Task 2.4: The skills: `aapp-fix`, `aapp-digest`, `aapp-plan`, `aapp-start`, `aapp-done`, `aapp-pause`, `aapp-review`. Tests: Required Tests, Task 2.4. Checked unchanged: `t/core/install.t::test_skills_drive_the_verbs`, `test_skills_installed_and_bridged`; `t/core/template_sync.t::test_start_skill_text`.
- [ ] Task 2.5: `templates/skills/aapp-hooks/registry.tsv`.
- [ ] Task 2.6: The search for old forms under `templates/` (§2.2); each hit outside the list joins it with a §2.4 line. No test: a clean break leaves no list of old forms behind.

### Phase 3: The notation
- [ ] Task 3.1: The notation check (§2.3). Tests: Required Tests, Task 3.1. Checked unchanged: `t/verb/help.t::test_catalog_starts_with_legend` (P-217, the legend).

### Phase 4: The clean-up log
*Tasks added by the members land here, each with its §2.4 line.*
- [ ] Task 4.1: No caller of `AAPP::Util::call_with_message` remains; the wrapped helpers return their message, `changelog_sync` among them for both its callers, and the wrapper, its test and its contract line leave (§2.4, P-205, P-211).
- [ ] Task 4.2: The pickup documents in `docs/reference/08-output-json.md`, one table per command, and in `t/core/output_json.t`'s fixture (§2.4, P-213). Tests: Required Tests, Task 4.2.
- [ ] Task 4.3: `aapp status` reads the pause through `AAPP::Pause::pause_state`; `_collect_pause` leaves (§2.4, P-212). Checked unchanged: the `status.pause` fields in `docs/reference/08-output-json.md` and their tests.
- [ ] Task 4.4: The trailing `help` leaves the kit; `aapp plan draft help` drafts and points to `aapp help draft` and `aapp plan rename` (§2.4, P-217). Tests: the trailing-help tests listed in §2.4 leave; a new `t/verb/plan` draft test for the pointer.
- [ ] Task 4.5: The release skill's form puts `json` last (§2.4, P-217). Checked unchanged: `t/core/template_sync.t`.
- [ ] Task 4.5: The checks that name a removed form leave (§2.4, P-214): `plan-status` in `t/verb/plan.t`, `aapp plan amend` in `t/verb/amend.t` and `t/core/group_docs.t`, with their contract lines. Checked unchanged: the other checks of those tests.
- [ ] Task 4.6: A bare noun answers the one short advisory, kit-wide, from `AAPP::Runner::delegate` (§2.4, P-214). Tests: the bare-noun test of each noun, with its contract line.
- [ ] Task 4.7: The `plan` and `review` engine functions return `(rc, message, data)`; `AAPP::Runner::Plan::outcome` leaves, with Task 4.1 (§2.4, P-214). Checked unchanged: the message and data checks of `t/verb/plan/` and `t/verb/review.t`.
- [ ] Task 4.8: The Amend verb line of P-204's Codemap section (§2.4, P-208): a heading request on `🎯 Plan Lifecycle & Integration Engine`, then its decision with the corrected sentence. No test: a group plan's text.

### Phase 5: Verification
- [ ] Task 5.1: Full suite (`aapp test strict quiet`), on the feature branch with every member landed; log every finding outside the Target Files as an issue (`aapp issue log`).
- [ ] Task 5.2: Nothing in `ARCHITECTURE.md` or `.agents/CODEMAP.md`: P-204's `## Architecture & Codemap` holds the changes.

---

## 💥 4. Blast Radius & System Boundaries

### 📂 Target Files (Modifications & Additions)
> **Rule for Execution Agent:** You are strictly forbidden from modifying any files outside of this explicit list without prior human approval.
>
> **Authoring rule:** the **first** `backticked path` on a line is the target. Everything after it is prose.
- [ ] `lib/AAPP/Runner.pm` -> The renderer accepts only a result hash.
- [ ] `lib/docs/core/runner.md` -> The second path's lines leave; the refusal.
- [ ] `t/core/runner.t` -> The bare number refused.
- [ ] `templates/seeds/AGENTS.md` -> The new command forms.
- [ ] `templates/seeds/issues.md` -> The role note, the fix commit form.
- [ ] `templates/seeds/plans_road_map.md` -> The `## 🔧 Corrections` section, the role note.
- [ ] `templates/checklists/execution-invariants.md` -> The `hotfix` and commit forms.
- [ ] `templates/skills/aapp-fix/SKILL.md` -> `issue fix`, `issue abort`, the commit form.
- [ ] `templates/skills/aapp-digest/SKILL.md` -> `issue log`.
- [ ] `templates/skills/aapp-plan/SKILL.md` -> `issue log`.
- [ ] `templates/skills/aapp-start/SKILL.md` -> `issue hotfix`; `aapp group spec`.
- [ ] `templates/skills/aapp-done/SKILL.md` -> `aapp done` through the kind switch; `land-now`.
- [ ] `templates/skills/aapp-pause/SKILL.md` -> `pause hold`; the commit form.
- [ ] `templates/skills/aapp-review/SKILL.md` -> `review flag`.
- [ ] `templates/skills/aapp-hooks/registry.tsv` -> Its comment.
- [ ] `t/core/verb_contracts.t` -> The notation check.
- [ ] `lib/docs/core/verb_contracts.md` -> Its contract line.
- [ ] `t/core/install.t` -> `aapp-fix`'s abort form.
- [ ] `lib/AAPP/Util.pm` -> `call_with_message` leaves (Task 4.1).
- [ ] `t/core/util.t` -> Its test leaves.
- [ ] `lib/docs/core/util.md` -> Its contract line leaves.
- [ ] `docs/reference/08-output-json.md` -> The pickup documents (Task 4.2).
- [ ] `t/core/output_json.t` -> The pickup documents in the fixture (Task 4.2).
- [ ] `templates/skills/aapp-release/SKILL.md` -> `json` last (Task 4.5).
- [x] `t/core/template_sync.t` -> R14 (by P-153)
- [x] `lib/docs/core/template_sync.md` -> R15 (by P-153)
- [x] `t/core/runner.t` -> R26 (by P-217)
- [x] `lib/AAPP/Runner.pm` -> R27 (by P-217)
- [x] `lib/docs/core/runner.md` -> R31 (by P-217)
- [x] `lib/AAPP/Runner.pm` -> R32 (by P-217)
- [x] `t/core/runner.t` -> R33 (by P-217)

### 🧪 Required Test Files
> Test files that must prove this plan's failure cases. Frozen with the blast radius.
- `t/core/runner.t`
- `t/core/install.t`
- `t/core/verb_contracts.t`

### 🛑 Out of Bounds (Do Not Touch)
- [ ] `.agents/` -> The installed copies follow the templates through `aapp init`.
- [ ] `lib/AAPP/Runner/` -> Every runner is its member's; a defect found here is logged, or added to Phase 4 with the user's OK.

### Amendments
- R14 2026-11-26 · `t/core/template_sync.t` · The group template's spec delimiter line (P-153 §2.1) is an allowed HTML comment, beside its version line (by P-153, landed `3e560551`)
- R15 2026-11-26 · `lib/docs/core/template_sync.md` · Its test line names the group template's spec delimiter as allowed (by P-153, landed `3e560551`)
- R26 2026-11-27 · `t/core/runner.t` · P-217 help returns a result: test_bare_noun_prints_its_help checks the result's rc, not a bare RETURN_OK (by P-217, landed `22596726`)
- R27 2026-11-27 · `lib/AAPP/Runner.pm` · P-217 help returns a result: delegate's Returns comment names help's result in place of RETURN_OK (by P-217, landed `22596726`)
- R31 2026-11-27 · `lib/docs/core/runner.md` · P-217 a failed result with fields: the error document adds them after error (aapp test json keeps its counts and failed tests) (by P-217, landed `22596726`)
- R32 2026-11-27 · `lib/AAPP/Runner.pm` · P-217 a failed result with fields: render passes the result's data to the error document (R30) (by P-217, landed `22596726`)
- R33 2026-11-27 · `t/core/runner.t` · P-217 a failed result with fields: test_render_failure_error_document checks the fields after error (by P-217, landed `22596726`)

---

## ❓ 5. Open Questions (Optional / Gate)
*(Design fully specified; the clean-up log grows until this plan's turn)*
* [ ] Redo the test inventory at this plan's turn, after every other member has landed: the §3 Required Tests and the §4 test files, against the clean-up tasks and the test files the members leave.

---

## 📦 6. Change Log & Refinement History
* **2026-11-27:** Task 2.6 has no test: `test_templates_name_no_removed_form` and its `template_sync` targets leave.
* **2026-11-27:** §2.4 and Task 4.5: the checks that name a removed form (`plan-status`, `aapp plan amend`) leave (P-214).
* **2026-11-27:** §2.4 and Task 4.5: the release skill's form puts `json` last (P-217).
* **2026-11-27:** §2.4 and Task 4.4: the trailing `help` leaves (P-217).
* **2026-11-26:** §2.4 and Task 4.3: the status briefing takes the one pause reader (P-212).
* **2026-11-25:** Provisional test inventory in §3 Required Tests by task, the tests kept green named per task; the notation test moves to `t/core/verb_contracts.t`, the legend check stays P-217's in `t/verb/help.t`; `t/core/install.t` joins for `aapp-fix`'s abort form; §5 holds the redo before freeze.
* **2026-11-24:** Drafted as group P-204's final member: the second path leaves; the shared texts the members handed over (seeds, skills, checklists, the hooks registry template), with a search for old forms; the notation check and the legend; the clean-up log, kept 📝 Refining until its turn.
