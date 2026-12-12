# 🗺️ Plan P-220: CLI Grammar Cleanup
* **Created:** 2026-11-24 | **Last Refined:** 2026-12-12
* **Target Issue / Milestone:** none
* **Plan ID:** P-220
* **Changelog:** Changed: every command answers through the result renderer; a bare noun answers a short advisory and a last `help` is an argument like any other; the seeds, skills and checklists name the new command forms; every help form follows the notation
* **Commit Mode:** microcommits
* **Changelog Mode:** plan
* **Status:** ⚡ In Development
* **Base:** `59945ae9` (feature/cli-grammar-standardization)
* **Worktree:** .workspace/P220 (plan/P220-cli-grammar-cleanup)
* **Group:** P-204
* **Commits:** `432cadf8`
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
Group P-204 moves every command to one reader and one result renderer, member by member. While it does, a command not yet moved still prints and returns a bare number: P-156's second path keeps the suite green on the feature branch. The kit's shared texts (the seeds, skills and checklists every adopter receives) name the command forms of many members at once, so no single member owns them.

**Goal:** the group's clean-up member, before P-230:
- removes the second path, so every command answers through the renderer;
- brings the shared texts to the new forms in one pass;
- checks that every help form follows the notation;
- holds the clean-up the other members found.

---

## 2. Technical Blueprint

### 2.1 The second path leaves
- `AAPP::Runner::finish` accepts only a result hash (`{ rc, message, data, notices }`). A command returning a bare number is a defect, refused with an `[ ERROR ]` naming the command, exit 1. The comments of `finish` and `delegate` lose the bare number.
- Every runner has been moved (P-204 §3, members 1–13); the full suite proves it, since a runner left behind fails its own tests.
- This retires the second path of P-156's Fallback Inventory; the archived P-156 is not edited.

### 2.2 The shared texts, one pass
The texts the members handed to this plan, each brought to the forms their plans set:
- `templates/seeds/AGENTS.md`:
  - the amend commands, `land-now`, and the `aapp commit` (code) vs `aapp plan commit` (plan files) contrast (P-205);
  - section "Plan groups": the target architecture read with `aapp group spec <group-id>`, or up to `<!-- AAPP-GROUP-SPEC:END -->`; the pipeline with `aapp group <group-id>`; the group commands under `aapp group` (P-153 §2.8);
  - the issue commands (P-210), the commit forms (P-211), `pause hold` (P-212);
  - the plan and review commands and the lifecycle prefix table (P-214).
- `templates/seeds/issues.md`: the ledger role note, the `Type` taxonomy (one word of `aapp.issueTypes`, the list's letters) and the fix commit form (P-210, P-211).
- `templates/seeds/plans_road_map.md`: the `## 🔧 Corrections` section and the queue's role note, which says that section's lines are written by `aapp amend archived` and its follow-ups, carry no order and are no person's queueing (P-208).
- `templates/seeds/release_checklist.md`: `aapp ai-credits` becomes `aapp ai credits` (P-219).
- `templates/checklists/execution-invariants.md`: the `hotfix` and commit forms (P-210, P-211).
- `templates/skills/aapp-fix/SKILL.md`: `issue fix`, `issue abort`, the commit form (P-210, P-211).
- `templates/skills/aapp-digest/SKILL.md` and `templates/skills/aapp-plan/SKILL.md`: the `issue log` form (P-210).
- `templates/skills/aapp-start/SKILL.md`: `issue hotfix` (P-210); member agents run `aapp group spec <group-id>` on start and resume (P-153).
- `templates/skills/aapp-done/SKILL.md`: `aapp done` as the alias of `aapp plan done`, through the kind switch; `land-now` (P-153, P-205).
- `templates/skills/aapp-pause/SKILL.md`: `pause hold`, the `issue log` form, the commit form (P-210, P-211, P-212).
- `templates/skills/aapp-review/SKILL.md`: `review flag` with its finding last (P-214).
- `templates/skills/aapp-hooks/registry.tsv`: its comment names `aapp hooks list` and `aapp hooks hash` (P-218).

The search for each old form the members' Fallback Inventories list (`hook-hash`, `hook-test`, `hook-run`, `hook-status`, `plugin-status`, `plan-status`, `plan amend`, `plan join`, `plan leave`, `land now`, `why "`, the leading `commit` message, `issue fix <n> abort`, the bare `pause <reason>`), and for each `aapp <noun> <word>` under `templates/` against the verb contracts, found nothing outside the list above. The installed copies under `.agents/` follow the templates through the kit's template sync (`aapp init`); this plan never edits `.agents/` itself.

### 2.3 The notation, checked
A test in `t/core/verb_contracts.t`, the file that checks the contracts, reads every verb contract's first line (`lib/docs/verbs/*.md`, split into forms at each `|` outside brackets) and every line starting `aapp ` in a ```` ```text ```` block of `docs/reference/02-cli-commands-and-verbs.md`, and fails on:
- unbalanced `[ ]` or `( )`;
- a bracket without a space inside (`[x]`, `( a|b )`);
- `…` anywhere in a form;
- `...` not right after a `]`.

Two forms fail today and are corrected:
- `lib/docs/verbs/plan.md`: `plan <word> ... (draft, tdd, …)` becomes `plan ( draft | tdd | status | … | rebase ) ...`, the words in the same order;
- `docs/reference/02-cli-commands-and-verbs.md`, `### aapp draft`: `aapp draft [slug] [issue <num> | group [<id>] [why "<text>"]]` becomes `aapp draft [ <slug> ] [ issue <num> ]`, the alias of `plan draft` (a group is `aapp group draft`).

The same one-line legend stands in `aapp help` (P-217) and `CHEATSHEET.md` (P-156); P-217's `t/verb/help.t::test_catalog_starts_with_legend` checks they are equal.

### 2.4 The clean-up log
*Each task a member added to §3 has a line here: what is removed, why, and the member that found it.*

- The pickup documents join `docs/reference/08-output-json.md` (P-213): the fields after the envelope of `pickup list` (`total`, `shown`, `fingerprint`, `items`), `pickup categories` (`total`, `categories`), `pickup add` (`commit`, `ideas`), `pickup edit` and `pickup delete` (`commit`, `idea`), `pickup draft` (`commit`, `idea`, `plan`, `issue`) and `pickup commit` (`commit`, `paths`), each a `` ### `pickup <command>` `` table; `t/core/output_json.t`'s fixture gains a document of each, so `test_fields_match_reference` checks them, and its contract line in `lib/docs/core/output_json.md` names them.
- `AAPP::Runner::Status`'s own pause reader (`_collect_pause`) leaves (P-212): it reads the snapshot and `.plans/PAUSED.md` a second time; the briefing takes `AAPP::Pause::pause_state`, the one reader `pause status` uses, and `status.pause` keeps its fields.
- The trailing `help` leaves (P-217): `aapp <command> … help` (`-h`, `--help`, `help full`) prints the help in place of the command, so a name or text ending in `help` cannot be given (`aapp test file help`). Only `aapp help <command>`, `aapp -h` and `aapp --help` stay; a stray `help` is an argument like any other, refused by a fixed grammar with its `see 'aapp help <noun>'`. What leaves:
    - `lib/AAPP/Runner.pm`: `read_flags`'s `help` and `full` (and their lines in its Purpose comment), `is_help_word`, the `help` rewrite in `call`, the trailing help in `call`'s comment;
    - `aapp`: the trailing-help branch of the entry (`$flags->{help}` → `run_perl('help', …)`) and `known_topic`; `@HELP_WORDS` stays for `aapp help`, `-h`, `--help` as the command;
    - `lib/AAPP/Runner/Help.pm`: "a last `help` prints the command's help" in `$LEGEND`, with the same words in `CHEATSHEET.md`'s legend line and `MANUAL.md`'s notation paragraph;
    - tests: `t/core/runner.t::test_trailing_help_at_every_layer`; `t/verb/help.t::test_help_after_verb`, `test_help_after_verb_without_contract`, `test_help_flag_full`; `t/verb/test.t::test_help_is_the_one_help` (P-217's placeholder) with its line in `lib/docs/verbs/test.md`; A004's `flag_full`, `pause_help` and `<verb>_<help word>` runs (`t/actions/E0.pm`);
    - docs: `lib/docs/core/runner.md` (the flags line, the **A trailing `help`** line, its test line), `lib/docs/verbs/help.md` (the `aapp <verb> help` Ingress and Effects lines, the three test lines), `lib/docs/verbs/pause.md` ("a trailing `help` prints it too"), `docs/reference/02-cli-commands-and-verbs.md` (the **Help.** paragraph), `CHEATSHEET.md` (the `aapp help <verb>` row: "`aapp <verb> help` is the same"), `templates/seeds/AGENTS.md` ("the same as `aapp <verb> help`");
- The release skill's form (P-217): `templates/skills/aapp-release/SKILL.md` shows `aapp release <version-or-bump> json yes`; `json` is the trailing flag, so it reads `aapp release <version-or-bump> yes json`.
- The checks that name a removed form leave (P-214): a clean break leaves nothing that names the old form, a test included. `t/verb/plan.t::test_plan_status_short_form_gone` drops its `aapp plan-status` check (P-153) and becomes `test_plan_status_and_draft_alias`, named for what it keeps; `t/verb/amend.t::test_amend_is_its_own_verb` drops its `aapp plan amend` check (P-205); `t/core/group_docs.t::test_changed_section_refuses` drops its "no old form" check (P-205); `t/verb/group.t::test_plan_words_lose_join_and_leave` leaves (P-153); their test lines in `lib/docs/verbs/plan.md`, `lib/docs/verbs/amend.md` and `lib/docs/verbs/group.md` follow.
- A bare noun answers the same short advisory kit-wide (P-214): `aapp <noun> <word>: <its words>; see 'aapp help <noun>'`, exit 0, in place of printing the noun's whole help (P-204 §2) or a noun's own answer. The one advisory lives in `AAPP::Runner::delegate`; `review`'s own leaves, `offline` stops calling help itself, and `pickup` stops running `list`: its contract's first form becomes `pickup list [ … ]` and `pickup` alone answers the advisory. Today:
    - through `delegate`, printing the whole help: `issue`, `hooks`, `plugins`, `pause`, `group`, `amend`, `note`, `ai`, `companion`, `commit`;
    - their own answer: `review` (the advisory), `offline` (help), `pickup` (`list`);
    - `aapp plan` alone stays the switchboard: `plan [ <id> ]` is a form of its own.
  Each noun's comment ("a bare noun prints its help"), test and contract line follow, and the docs that say so: `docs/reference/02-cli-commands-and-verbs.md`, `docs/reference/04-plugin-and-hook-engine.md`, `docs/reference/17-companion-development.md`.
- The Amend verb line of P-204's `## Architecture & Codemap` is corrected (P-208, DEV-1): under `🎯 Plan Lifecycle & Integration Engine`, "`ledger_file` gives an archived plan its own ledger (P-208)" becomes "`amend archived` and its C actions take an archived plan's own file as their ledger (`AAPP::Plan::archived_file`, P-208); `ledger_file` is unchanged". `ledger_file` keeps returning a member's group ledger for its file in `done/`, which the member's `done` reads; P-208's heading request was withdrawn at its `done`.

### 2.5 The group's text follows
Two changes above depart from P-204 §2's Shared Decisions "A trailing `help` prints help at every layer" and "A bare noun prints its help", decided before P-214 and P-217 found the cost. They are logged as deviations of this plan (`aapp amend deviation 220 …`), one each. The Codemap section `📊 Read-Only, Review, Pickup, Commit, Note, AI, Setup & Release Modules` says "A bare noun prints its help" three times and gives `aapp pickup [list | add | …]` and `aapp status [short | json]`; a heading request corrects it: a bare noun answers the advisory, `aapp pickup ( list | add | … )`, `aapp status [ short | plans ]`. No other `ARCHITECTURE.md` or `.agents/CODEMAP.md` section of the group names what this plan changes.

### 🔄 Migration & Compatibility Strategy
- **Compatibility Mode**: `Clean Break`.
- **Fallback Inventory**: `None (Clean Break)`: P-156's second path leaves the kit here, the last fallback of the group.

---

## 🔨 3. Implementation Steps & Execution Checklist
Order: step 10 of P-204, alone; P-230 follows, then the group's `done`.

### 🧪 Required Tests (Failure & Boundary Assertions)
> Test assertions that must fail before implementation and pass upon completion. Format: `path::test_name -> asserts <condition>`

Task 1.1, the second path:
- [x] `t/core/runner.t::test_bare_number_refused` -> a command returning a bare number is refused naming it, exit 1
- [x] `t/core/runner.t::test_bare_number_passes_through` -> removed with the second path

Task 2.4, the skills:
- [x] `t/core/install.t::test_skill_frontmatter` -> altered: `aapp-fix` names `aapp issue abort <num>` in place of `aapp issue fix <num> abort` (P-210)

Task 3.1, the notation:
- [x] `t/core/verb_contracts.t::test_forms_follow_notation` -> every contract's first-line form and every 02 form: balanced brackets, a space inside each, no `…`, `...` only after `]`; a direct read of the files, no repository

Task 4.1, the pickup documents:
- [x] `t/core/output_json.t::test_fields_match_reference` -> altered: the fixture holds a document of each pickup command, and each matches its `` ### `pickup <command>` `` table

Task 4.3, the trailing `help`:
- [x] `t/core/runner.t::test_last_help_is_an_argument` -> `aapp hooks list help` is refused naming `help`, ending `see 'aapp help hooks'`, nothing run; `aapp -h` and `aapp --help` print the catalog
- [x] `t/core/runner.t::test_trailing_help_at_every_layer` -> removed
- [x] `t/verb/help.t::test_help_after_verb`, `test_help_after_verb_without_contract`, `test_help_flag_full` -> removed, with their A004 runs
- [x] `t/verb/test.t::test_help_is_the_one_help` -> removed

Task 4.5, the checks that name a removed form:
- [x] `t/verb/plan.t::test_plan_status_short_form_gone` -> becomes `test_plan_status_and_draft_alias`, without the `plan-status` check
- [x] `t/verb/amend.t::test_amend_is_its_own_verb` -> altered: no `aapp plan amend` check
- [x] `t/core/group_docs.t::test_changed_section_refuses` -> altered: no "no old form" check
- [x] `t/verb/group.t::test_plan_words_lose_join_and_leave` -> removed

Task 4.6, the bare noun:
- [x] `t/core/runner.t::test_bare_noun_prints_its_help` -> becomes `test_bare_noun_answers_advisory`: `delegate` with no word returns `aapp issue <word>: <words>; see 'aapp help issue'`, rc OK, nothing else printed
- [x] `t/verb/hooks.t::test_hooks_bare_prints_help` -> becomes `test_hooks_bare_advisory`
- [x] `t/verb/plugins.t::test_plugins_bare_prints_help` -> becomes `test_plugins_bare_advisory`
- [x] `t/verb/pause.t::test_bare_noun_prints_help` -> becomes `test_bare_noun_advisory`
- [x] `t/verb/note.t::test_note_bare_prints_help` -> becomes `test_note_bare_advisory`
- [x] `t/verb/ai.t::test_ai_bare_prints_help` -> becomes `test_ai_bare_advisory`
- [x] `t/verb/companion.t::test_companion_list_and_bare_help` -> becomes `test_companion_list_and_bare_advisory`
- [x] `t/verb/group.t::test_bare_group_runs_info` -> altered: `aapp group` alone answers the advisory
- [x] `t/verb/amend.t::test_amend_is_its_own_verb` -> altered: `aapp amend` alone answers the advisory
- [x] `t/verb/commit.t::test_commit_message_last` -> altered: `aapp commit` alone answers the advisory
- [x] `t/verb/offline.t::test_bare_offline_advisory` -> `aapp offline` alone answers the advisory, exit 0
- [x] `t/verb/pickup.t::test_bare_pickup_advisory` -> `aapp pickup` alone answers the advisory and lists nothing; `aapp pickup list` lists

### Phase 1: The second path
- [x] Task 1.1: `finish` accepts only a result hash (§2.1). Tests: Required Tests, Task 1.1. Checked unchanged: every other test of `t/core/runner.t`; the full suite (a runner left behind fails its own tests).

### Phase 2: The shared texts
- [x] Task 2.1: `templates/seeds/AGENTS.md` (§2.2). Tests: checked unchanged: `t/core/verb_contracts.t::test_daily_verbs_in_agent_reference` and its other `templates/seeds/AGENTS.md` tests; `t/core/template_sync.t::test_agents_sync_keeps_project_rules`.
- [x] Task 2.2: `templates/seeds/issues.md`, `templates/seeds/plans_road_map.md` and `templates/seeds/release_checklist.md`.
- [x] Task 2.3: `templates/checklists/execution-invariants.md`.
- [x] Task 2.4: The skills: `aapp-fix`, `aapp-digest`, `aapp-plan`, `aapp-start`, `aapp-done`, `aapp-pause`, `aapp-review`. Tests: Required Tests, Task 2.4. Checked unchanged: `t/core/install.t::test_skills_drive_the_verbs`, `test_skills_installed_and_bridged`; `t/core/template_sync.t::test_start_skill_text`.
- [x] Task 2.5: `templates/skills/aapp-hooks/registry.tsv`.

### Phase 3: The notation
- [x] Task 3.1: The notation check and the two forms it finds (§2.3). Tests: Required Tests, Task 3.1. Checked unchanged: `t/verb/help.t::test_catalog_starts_with_legend` (P-217, the legend); `t/verb/help.t` (`aapp help plan` prints the new form).

### Phase 4: The clean-up log
- [x] Task 4.1: The pickup documents in `docs/reference/08-output-json.md`, one table per command, and in `t/core/output_json.t`'s fixture (§2.4, P-213). Tests: Required Tests, Task 4.1.
- [x] Task 4.2: `aapp status` reads the pause through `AAPP::Pause::pause_state`; `_collect_pause` leaves (§2.4, P-212). Checked unchanged: the `status.pause` fields in `docs/reference/08-output-json.md`, `t/core/output_json.t`, `t/verb/status.t`.
- [x] Task 4.3: The trailing `help` leaves the kit; `aapp plan draft help` drafts a plan named `help`, like any other slug (§2.4, P-217). Tests: Required Tests, Task 4.3.
- [x] Task 4.4: The release skill's form puts `json` last (§2.4, P-217). Checked unchanged: `t/core/template_sync.t`.
- [x] Task 4.5: The checks that name a removed form leave (§2.4, P-214), with their contract lines. Tests: Required Tests, Task 4.5. Checked unchanged: the other checks of those tests.
- [x] Task 4.6: A bare noun answers the one short advisory, kit-wide, from `AAPP::Runner::delegate`; `review`, `offline` and `pickup` lose their own answer; each noun's comment, contract line and doc line follow (§2.4, P-214). Tests: Required Tests, Task 4.6. Checked unchanged: `t/verb/review.t::test_bare_lists_words`.
- [x] Task 4.7: The Amend verb line of P-204's Codemap section (§2.4, P-208): a heading request on `🎯 Plan Lifecycle & Integration Engine`, then its decision with the corrected sentence. No test: a group plan's text.
- [x] Task 4.8: The group's text follows (§2.5): a deviation for each of the two Shared Decisions; a heading request on `📊 Read-Only, Review, Pickup, Commit, Note, AI, Setup & Release Modules`, then its decision with the corrected lines. No test: a group plan's text.

### Phase 5: Verification
- [x] Task 5.1: Full suite (`aapp test strict quiet`), on the feature branch; log every finding outside the Target Files as an issue (`aapp issue log`).
- [x] Task 5.2: Nothing in `ARCHITECTURE.md` or `.agents/CODEMAP.md`: P-204's `## Architecture & Codemap` holds the changes (Tasks 4.7, 4.8).

---

## 💥 4. Blast Radius & System Boundaries

### 📂 Target Files (Modifications & Additions)
> **Rule for Execution Agent:** You are strictly forbidden from modifying any files outside of this explicit list without prior human approval.
>
> **Authoring rule:** the **first** `backticked path` on a line is the target. Everything after it is prose.
- [ ] `lib/AAPP/Runner.pm` -> `finish` refuses a bare number; the trailing help leaves; the one advisory in `delegate` (Tasks 1.1, 4.3, 4.6).
- [ ] `lib/docs/core/runner.md` -> The second path, the trailing help and the bare noun lines (Tasks 1.1, 4.3, 4.6).
- [ ] `t/core/runner.t` -> The bare number refused; the last `help` an argument; the advisory (Tasks 1.1, 4.3, 4.6).
- [ ] `templates/seeds/AGENTS.md` -> The new command forms (Tasks 2.1, 4.3).
- [ ] `templates/seeds/issues.md` -> The role note, the fix commit form (Task 2.2).
- [ ] `templates/seeds/plans_road_map.md` -> The `## 🔧 Corrections` section, the role note (Task 2.2).
- [ ] `templates/seeds/release_checklist.md` -> `aapp ai credits` (Task 2.2).
- [ ] `templates/checklists/execution-invariants.md` -> The `hotfix` and commit forms (Task 2.3).
- [ ] `templates/skills/aapp-fix/SKILL.md` -> `issue fix`, `issue abort`, the commit form (Task 2.4).
- [ ] `templates/skills/aapp-digest/SKILL.md` -> `issue log` (Task 2.4).
- [ ] `templates/skills/aapp-plan/SKILL.md` -> `issue log` (Task 2.4).
- [ ] `templates/skills/aapp-start/SKILL.md` -> `issue hotfix`; `aapp group spec` (Task 2.4).
- [ ] `templates/skills/aapp-done/SKILL.md` -> `aapp done` through the kind switch; `land-now` (Task 2.4).
- [ ] `templates/skills/aapp-pause/SKILL.md` -> `pause hold`; the commit form (Task 2.4).
- [ ] `templates/skills/aapp-review/SKILL.md` -> `review flag` (Task 2.4).
- [ ] `templates/skills/aapp-hooks/registry.tsv` -> Its comment (Task 2.5).
- [ ] `t/core/install.t` -> `aapp-fix`'s abort form (Task 2.4).
- [ ] `t/core/verb_contracts.t` -> The notation check (Task 3.1).
- [ ] `lib/docs/core/verb_contracts.md` -> Its contract line (Task 3.1).
- [ ] `lib/docs/verbs/plan.md` -> The plan words form; the removed-form test line (Tasks 3.1, 4.5).
- [ ] `docs/reference/02-cli-commands-and-verbs.md` -> The draft form; the **Help.** paragraph; the bare noun lines (Tasks 3.1, 4.3, 4.6).
- [ ] `docs/reference/08-output-json.md` -> The pickup documents (Task 4.1).
- [ ] `t/core/output_json.t` -> The pickup documents in the fixture (Task 4.1).
- [ ] `lib/docs/core/output_json.md` -> Its test line names the pickup documents (Task 4.1).
- [ ] `lib/AAPP/Runner/Status.pm` -> `_collect_pause` leaves (Task 4.2).
- [ ] `aapp` -> The trailing-help branch and `known_topic` leave (Task 4.3).
- [ ] `lib/AAPP/Runner/Help.pm` -> The legend loses the last `help` (Task 4.3).
- [ ] `CHEATSHEET.md` -> The legend line; the `aapp help <verb>` row (Task 4.3).
- [ ] `MANUAL.md` -> The notation paragraph (Task 4.3).
- [ ] `t/verb/help.t` -> The trailing-help tests leave (Task 4.3).
- [ ] `lib/docs/verbs/help.md` -> The `aapp <verb> help` lines and test lines leave (Task 4.3).
- [ ] `t/verb/test.t` -> The placeholder leaves (Task 4.3).
- [ ] `lib/docs/verbs/test.md` -> Its line leaves (Task 4.3).
- [ ] `t/actions/E0.pm` -> A004's help-word runs leave (Task 4.3).
- [ ] `templates/skills/aapp-release/SKILL.md` -> `json` last (Task 4.4).
- [ ] `t/verb/plan.t` -> `plan-status` check leaves (Task 4.5).
- [ ] `t/verb/amend.t` -> `aapp plan amend` check leaves; the advisory (Tasks 4.5, 4.6).
- [ ] `lib/docs/verbs/amend.md` -> Its test line; the bare `aapp amend` lines (Tasks 4.5, 4.6).
- [ ] `t/core/group_docs.t` -> The "no old form" check leaves (Task 4.5).
- [ ] `t/verb/group.t` -> `plan join`/`leave` test leaves; the advisory (Tasks 4.5, 4.6).
- [ ] `lib/docs/verbs/group.md` -> Its test lines (Tasks 4.5, 4.6).
- [ ] `lib/AAPP/Runner/Review.pm` -> Its own advisory leaves (Task 4.6).
- [ ] `lib/AAPP/Runner/Offline.pm` -> Its own help call leaves (Task 4.6).
- [ ] `lib/AAPP/Runner/Pickup.pm` -> No default `list` (Task 4.6).
- [ ] `lib/AAPP/Runner/Issue.pm` -> Its bare-noun comment (Task 4.6).
- [ ] `lib/AAPP/Runner/Hooks.pm` -> Its bare-noun comment (Task 4.6).
- [ ] `lib/AAPP/Runner/Plugins.pm` -> Its bare-noun comment (Task 4.6).
- [ ] `lib/AAPP/Runner/Pause.pm` -> Its bare-noun comment (Task 4.6).
- [ ] `lib/AAPP/Runner/Group.pm` -> Its bare-noun comment (Task 4.6).
- [ ] `lib/AAPP/Runner/Amend.pm` -> Its bare-action comment (Task 4.6).
- [ ] `lib/AAPP/Runner/Note.pm` -> Its bare-noun comment (Task 4.6).
- [ ] `lib/AAPP/Runner/Ai.pm` -> Its bare-noun comment (Task 4.6).
- [ ] `lib/AAPP/Runner/Companion.pm` -> Its bare-noun comment (Task 4.6).
- [ ] `lib/AAPP/Runner/Commit.pm` -> Its bare-noun comment (Task 4.6).
- [ ] `t/verb/hooks.t` -> The advisory (Task 4.6).
- [ ] `t/verb/plugins.t` -> The advisory (Task 4.6).
- [ ] `t/verb/pause.t` -> The advisory (Task 4.6).
- [ ] `t/verb/note.t` -> The advisory (Task 4.6).
- [ ] `t/verb/ai.t` -> The advisory (Task 4.6).
- [ ] `t/verb/companion.t` -> The advisory (Task 4.6).
- [ ] `t/verb/commit.t` -> The advisory (Task 4.6).
- [ ] `t/verb/offline.t` -> The advisory (Task 4.6).
- [ ] `t/verb/pickup.t` -> The advisory (Task 4.6).
- [ ] `lib/docs/verbs/hooks.md` -> The bare noun and test lines (Task 4.6).
- [ ] `lib/docs/verbs/plugins.md` -> The bare noun and test lines (Task 4.6).
- [ ] `lib/docs/verbs/pause.md` -> The bare noun, trailing help and test lines (Tasks 4.3, 4.6).
- [ ] `lib/docs/verbs/note.md` -> The bare noun and test lines (Task 4.6).
- [ ] `lib/docs/verbs/ai.md` -> The bare noun and test lines (Task 4.6).
- [ ] `lib/docs/verbs/companion.md` -> The bare noun and test lines (Task 4.6).
- [ ] `lib/docs/verbs/commit.md` -> The bare noun and test lines (Task 4.6).
- [ ] `lib/docs/verbs/offline.md` -> The bare noun and test lines (Task 4.6).
- [ ] `lib/docs/verbs/pickup.md` -> `pickup list` as its first form; the bare noun and test lines (Task 4.6).
- [ ] `docs/reference/04-plugin-and-hook-engine.md` -> `aapp hooks` or `aapp plugins` alone (Task 4.6).
- [ ] `docs/reference/17-companion-development.md` -> A bare `aapp companion` (Task 4.6).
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
- `t/core/output_json.t`
- `t/verb/offline.t`
- `t/verb/pickup.t`
- `t/core/group_docs.t`
- `t/verb/ai.t`
- `t/verb/amend.t`
- `t/verb/commit.t`
- `t/verb/companion.t`
- `t/verb/group.t`
- `t/verb/help.t`
- `t/verb/hooks.t`
- `t/verb/note.t`
- `t/verb/pause.t`
- `t/verb/plan.t`
- `t/verb/plugins.t`
- `t/verb/test.t`

### 🛑 Out of Bounds (Do Not Touch)
- [ ] `.agents/` -> The installed copies follow the templates through `aapp init`.
- [ ] `lib/AAPP/Plan.pm` -> P-230's: its engine functions return their message there.
- [ ] `lib/AAPP/Util.pm` -> P-230's: `call_with_message` leaves there.

### Amendments
- R14 2026-11-26 · `t/core/template_sync.t` · The group template's spec delimiter line (P-153 §2.1) is an allowed HTML comment, beside its version line (by P-153, landed `3e560551`)
- R15 2026-11-26 · `lib/docs/core/template_sync.md` · Its test line names the group template's spec delimiter as allowed (by P-153, landed `3e560551`)
- R26 2026-11-27 · `t/core/runner.t` · P-217 help returns a result: test_bare_noun_prints_its_help checks the result's rc, not a bare RETURN_OK (by P-217, landed `22596726`)
- R27 2026-11-27 · `lib/AAPP/Runner.pm` · P-217 help returns a result: delegate's Returns comment names help's result in place of RETURN_OK (by P-217, landed `22596726`)
- R31 2026-11-27 · `lib/docs/core/runner.md` · P-217 a failed result with fields: the error document adds them after error (aapp test json keeps its counts and failed tests) (by P-217, landed `22596726`)
- R32 2026-11-27 · `lib/AAPP/Runner.pm` · P-217 a failed result with fields: render passes the result's data to the error document (R30) (by P-217, landed `22596726`)
- R33 2026-11-27 · `t/core/runner.t` · P-217 a failed result with fields: test_render_failure_error_document checks the fields after error (by P-217, landed `22596726`)
- **DEV-1** 2026-12-12 · `lib/docs/verbs/plan.md` · §2.3's form ends in a bare '...', against the notation rule; the words are followed by '[ <argument> ]...' instead (the user's choice)
- **DEV-2** 2026-12-12 · P-204 §2 'A trailing help prints help at every layer' no longer holds: help is only 'aapp help <command>', -h and --help; a last 'help' is an argument (§2.4, P-217)
- **DEV-3** 2026-12-12 · P-204 §2 'A bare noun prints its help' no longer holds: a bare noun answers one advisory line, its words and 'see aapp help <noun>' (§2.4, P-214)

---

## ❓ 5. Open Questions (Optional / Gate)
*(None — design is fully specified)*

---

## 📦 6. Change Log & Refinement History
* **2026-12-12:** Plan activated into ⚡ In Development via start.
* **2026-12-12:** Plan locked and frozen into 🔷 Frozen via freeze.
* **2026-12-12:** `aapp plan draft help` drafts a plan named `help` with no pointer: the clean break names no old form.
* **2026-12-12:** Refined against the code after every member before it landed: the test inventory redone; the files each §2.4 line named "at this plan's turn" in §4; the template search done (`release_checklist.md` joins); two forms fail the notation check (`plan.md`, 02's `aapp draft`); `t/verb/group.t`'s `plan join`/`leave` check joins the removed forms; the bare-noun list as it stands (`offline`, `pickup`, every `delegate` noun); §2.5 the group's text: two deviations and a heading request on 📊; Phase 4 renumbered.
* **2026-12-12:** `call_with_message` and `outcome` moved to P-230.
* **2026-11-27:** Task 2.6 has no test: `test_templates_name_no_removed_form` and its `template_sync` targets leave.
* **2026-11-27:** §2.4: the checks that name a removed form (`plan-status`, `aapp plan amend`) leave (P-214).
* **2026-11-27:** §2.4: the release skill's form puts `json` last (P-217).
* **2026-11-27:** §2.4: the trailing `help` leaves (P-217).
* **2026-11-26:** §2.4: the status briefing takes the one pause reader (P-212).
* **2026-11-25:** Provisional test inventory in §3 Required Tests by task, the tests kept green named per task; the notation test moves to `t/core/verb_contracts.t`, the legend check stays P-217's in `t/verb/help.t`; `t/core/install.t` joins for `aapp-fix`'s abort form; §5 holds the redo before freeze.
* **2026-11-24:** Drafted as group P-204's final member: the second path leaves; the shared texts the members handed over (seeds, skills, checklists, the hooks registry template), with a search for old forms; the notation check and the legend; the clean-up log, kept 📝 Refining until its turn.
