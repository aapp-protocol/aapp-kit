# 🗺️ Plan P-211: Commit Grammar
* **Created:** 2026-11-23 | **Last Refined:** 2026-12-12
* **Target Issue / Milestone:** none
* **Plan ID:** P-211
* **Changelog:** Changed: aapp commit takes its message last, after its options; a request commit is aapp commit request <n> "<msg>"; amend takes msg "<msg>"
* **Commit Mode:** microcommits
* **Changelog Mode:** plan
* **Status:** ⚡ In Development
* **Base:** `5bbf8e8a` (feature/cli-grammar-standardization)
* **Worktree:** .workspace/P211 (plan/P211-commit-grammar)
* **Group:** P-204
* **Commits:** `ee3721eb`, `c907a27f`, `b90d2be3`, `22ed6086`, `52d73f26`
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
`aapp commit` takes its message first (`aapp commit "<msg>" [agent …] [note "…"] [changelog "…"]`, `aapp commit "<msg>" amendment <n>`), and `aapp commit amend ["<msg>"]` takes an optional bare text. Both go against P-204 §2. `AAPP::Runner::Commit` reads its arguments by hand and prints its own refusals.

**Goal:** every `aapp commit` form follows P-204 §2: the message last, an optional message as a keyword value. Each form has its own word module, declares its spec, reads through `AAPP::Util::args_read` and returns its result to the renderer (P-156).

---

## 2. Technical Blueprint

### 2.1 Command forms
In the help notation of P-204 §2.

| Today | After |
| :--- | :--- |
| `commit "<msg>" [agent <A> vendor <V> model <M>] [note "<text>"] [changelog "<text>"]` | `commit [ changelog "<text>" ] [ note "<text>" ] [ agent <A> vendor <V> model <M> ] "<msg>"` |
| `commit "<msg>" amendment <n>` | `commit request <n> [ note "<text>" ] [ agent <A> vendor <V> model <M> ] "<msg>"` |
| `commit amend ["<msg>"]` | `commit amend [ msg "<msg>" ] [ changelog "<text>" ] [ note "<text>" ] [ agent <A> vendor <V> model <M> ]` |
| `commit adopt <sha>…` | `commit adopt <sha> [ <sha> ]...` |
| `commit record (<sha>… \| none)` | `commit record ( <sha> [ <sha> ]... \| none )` |

- `agent`, `vendor` and `model` are keywords that come together: all three or none, checked by `AAPP::Attribution::identity_keywords` (§2.4).
- `amend` without `msg` keeps the message of the commit it amends. Its message is optional, so it is the keyword `msg` (P-204 §2); in the other forms it is the required text, last. In an amendment's mini plan `amend` folds the staged fix into the one commit and lands it: it takes no `msg` and no `changelog` there, as today.
- The forms show their options in one order: `changelog`, `note`, then the attribution, as a commit message ends with its trailers. The reader takes keywords in any order (P-156); the order is the one the help, contracts and docs write.
- `amendment` becomes `request`: `<n>` is the number the ledger gave the request (R<n>, or an archived plan's correction C<n>, P-208), named by its notices and `aapp amend status`; the word no longer reads like `amend`. `request` takes no `changelog`, as today. The commit keeps its trailer `Amendment: R<n>` (or `C<n>`).
- A bare `aapp commit` prints its help (P-204 §2).

### 2.2 Word modules
`AAPP::Runner::Commit` keeps the form without a word, `commit [ options ] "<msg>"`, and the helpers the forms share (the bound plan, the identity, the changelog sync and writer, the plan record, the event). A first argument that is a word, `request`, `amend`, `adopt` or `record`, goes to its module: `AAPP::Runner::Commit::Request`, `::Amend`, `::Adopt`, `::Record`, each with its spec at its top. Any other first argument is the form without a word. A message equal to a word is that word (P-204 §2).

### 2.3 The result
Each form returns `{ rc, message, data, notices }`. The runner's own code returns its messages and notices instead of printing them. The printing engine functions it calls (`AAPP::MiniPlan::land`, `AAPP::Runner::Amend::report`, `AAPP::Rebase::rebase_onto`, `AAPP::Plan::refuse_uncommitted`, `AAPP::Plan::write_plan_field`, `AAPP::Plan::freed_notice`) and `changelog_sync`, which a group's `done` also calls (`AAPP::Plan`), go through `AAPP::Util::call_with_message`, as in the runners moved before; P-220 Task 4.1 removes that wrapper with its other callers. Git's own lines go to standard error, so stdout holds one document under `json`.

`data`: for `commit` and `amend`, `plan_id`, `sha` and `branch`; for `request`, also `record` (`R<n>` or `C<n>`) and `landed_on` (the branch it landed on, `""` when it lands with the requester's `done`); for `adopt` and `record`, `plan_id` and `commits` (the plan's `* **Commits:**` afterwards). `docs/reference/08-output-json.md` gains the paragraph.

### 2.4 One identity check
The rule that `agent`, `vendor` and `model` come together is written once, in `AAPP::Attribution::identity_keywords(\%keywords)`: `RETURN_OK` for none or all three, else `(RETURN_FAIL, "agent, vendor and model come together")`. `AAPP::Runner::Note::Stage` calls it in place of its own lines; every commit form calls it.

### 2.5 Who names the form
Every hint that names a request or fix commit follows:
- the mini plan's retry hint (`AAPP::MiniPlan`, R and C keys, P-208) and its contract;
- the amend verb's messages (`AAPP::Runner::Amend`, P-205, P-208);
- the commit runner's own refusals and the fix's changelog hint (`AAPP::Runner::Commit`, `AAPP::Runner::Issue::Close`);
- the `note` hint of `aapp ai notes off` (`AAPP::Runner::Ai::Notes`);
- the pre-commit hook's comment naming the request commit (`AAPP::Hooks::PreCommit`); its reminders name forms that stay.

The seeds, skills and checklists that name commit forms are the final member's: P-220 §2 lists them for P-211.

### 2.6 The group's sections
P-204's `## Architecture & Codemap` names `aapp commit amendment <n> "<msg>"` (`## Group Lifecycle: Ownership, Amendments, Done (P-103)`) and lists the commit forms on the Commit line (`### 📊 Read-Only, Review, Pickup, Commit, Note, AI, Setup & Release Modules (`lib/AAPP/Runner/*.pm`)`). This plan requests both headings at start: `request <n> "<msg>"`, and the word modules with their forms, as P-219's R41.

### 🔄 Migration & Compatibility Strategy
- **Compatibility Mode**: `Clean Break`.
- **Fallback Inventory**: `None (Clean Break)`: the leading message, the bare `amend` message and the word `amendment` leave the kit.

---

## 🔨 3. Implementation Steps & Execution Checklist
Order: step 8 of P-204, alone (it shares test files with P-218), after P-219 (`lib/AAPP/Runner/Ai/Notes.pm`, `Note/Stage.pm`), P-208 (the C mini plan's hint) and P-210 (the fix commit hints). A call that gives only a message (`commit "<msg>"`) keeps its form; a call with an option after its message changes.

### 🧪 Required Tests (Failure & Boundary Assertions)
> Test assertions that must fail before implementation and pass upon completion. Format: `path::test_name -> asserts <condition>`

Task 1.1, `AAPP::Attribution::identity_keywords`:
- [ ] `t/core/ai_attribution.t::test_identity_keywords_together` -> a direct call: none or all three pass; one or two of `agent`, `vendor`, `model` fail naming the rule

Task 1.2, `aapp commit`:
- [ ] `t/verb/commit.t::test_commit_message_last` -> options in any order before the message; a message before an option is refused before any write; a bare `aapp commit` prints its help
- [ ] `t/verb/commit.t::test_commit_attribution_keywords_together` -> `agent` without `vendor` and `model` is refused before any write
- [ ] `t/verb/commit.t::test_commit_json_document` -> `aapp commit "<msg>" json` prints one object with `plan_id`, `sha` and `branch`; git's lines on stderr
- [ ] `t/verb/commit.t::test_strict_attributes_both_commits` -> altered: the attribution before the message
- [ ] `t/verb/commit.t::test_note_token_attached_in_notes_mode` -> altered: the attribution before the message
- [ ] `t/verb/commit.t::test_note_token_attached_in_none_mode` -> altered: `note` before the message
- [ ] `t/verb/commit.t::test_note_token_attached_in_strict_mode` -> altered: `note` and the attribution before the message
- [ ] `t/verb/commit.t::test_mini_plan_commit_writes_supplied_entry` -> altered: `changelog` before the message
- [ ] `t/verb/commit.t::test_mini_plan_commit_retry_after_refusal_takes_changelog` -> altered: `changelog` before the message
- [ ] `t/verb/commit.t::test_mini_plan_commit_refuses_changelog_after_first_commit` -> altered: `changelog` before the message
- [ ] `t/verb/issue.t`: altered, `changelog` (and the attribution) before the message in every fix commit: `test_abort_open_fix_takes_force_only`, `test_abort_refuses_mini_plan_with_commits`, `test_attribution_is_the_last_commit`, `test_close_archives_and_unblocks`, `test_close_merges_group_parent_into_feature`, `test_close_reapplies_stash_on_top_of_fix`, `test_close_refuses_over_file_limit`, `test_close_refuses_over_line_limit`, `test_close_refuses_over_uncommitted_work`, `test_close_relocates_prunes_and_commits`, `test_close_resolution_is_changelog_entry`, `test_close_runs_pre_done_after_rebase`, `test_close_squashes_to_one_commit`, `test_fix_and_close_with_key_id`, `test_fix_group_opens_worktree_and_close_integrates`, `test_fix_opens_on_issue_branch`, `test_fix_strips_line_suffix_and_close_stays_quiet`, `test_fix_takes_location_paths_and_close_names_listing_plan`, `test_limits_are_configurable`, `test_main_checkout_left_alone`, `test_row_and_provider_name_the_commit`, `test_single_commit_fix_keeps_its_sha`, `test_text_in_no_tracked_file`; through the `fix_commit` helper: `test_fix_group_parent_close_lands_on_parent`, `test_parent_member_blocker_as_lone_plan`, `test_close_merges_nothing_for_parent_group`
- [ ] `t/core/event_telemetry.t::test_plan_lifecycle_events` -> altered: the attribution before the message
- [ ] `t/core/event_telemetry.t::test_issue_lifecycle_events` -> altered: `changelog` before the message
- A109 in `t/actions/E6.pm` (`work` with tokens) gives the attribution and `note` before the message; its readers in `t/verb/plan/done.t` keep their assertions: `test_attribution_is_the_last_commit`, `test_notes_follow_the_squash`, `test_failed_squash_restores_branch`

Task 1.3, `aapp commit request`:
- [ ] `t/verb/commit.t::test_request_number_then_message` -> `request <n>` before the message; a message before it is refused; `amendment` is refused as an unknown word; `changelog` is refused
- [ ] `t/verb/commit.t::test_amend_commit_for_itself` -> altered: `request 1`
- [ ] `t/verb/commit.t::test_amend_commit_takes_its_file_once` -> altered: `request 1`
- [ ] `t/verb/commit.t::test_amend_land_now_lands_through_its_mini_plan` -> altered: `request 1`
- [ ] `t/verb/commit.t::test_land_now_runs_pre_done_gate` -> altered: `request 1`
- [ ] `t/verb/commit.t`, through the `commit_in` helper, altered: `request 1`: `test_correction_commit_lands_on_dev_branch`, `test_correction_commit_writes_its_changelog_line`, `test_correction_commit_refuses_other_files`, `test_correction_landing_vetoed_by_pre_done`, `test_correction_refused_when_file_moved`, `test_correction_landing_reports_post_amend`, `test_land_now_reports_post_amend`, `test_vetoed_landing_retries_with_commit_amend`
- [ ] `t/verb/amend.t::test_amend_withdraw_requests` -> altered: `request 4`
- [ ] `t/verb/amend.t::test_approve_correction_opens_mini_plan` -> altered: the message names `aapp commit request 1 "<msg>"`
- [ ] `t/core/miniplan.t::test_amendment_mini_plan_c_key` -> altered: the retry hint is `aapp commit request 1 "<msg>"`
- A106 in `t/actions/E6.pm` commits with `request <n>`; its readers in `t/verb/plan/done.t` keep their assertions: `test_done_closes_the_requests`, `test_done_records_own_amendment_in_the_squash`, `test_group_done_returns_requests`, `test_return_finds_released_requester`, `test_return_rides_in_archive_commit`, `test_archived_file_order`

Task 1.4, `aapp commit amend`:
- [ ] `t/verb/commit.t::test_amend_keeps_message` -> without `msg` the amended commit keeps its message
- [ ] `t/verb/commit.t::test_amend_msg_keyword` -> `msg "<msg>"` replaces it; a bare text is refused; `note` and the attribution are taken
- [ ] `t/verb/commit.t::test_amend_replaces_recorded_sha` -> altered: `amend msg …`
- [ ] `t/verb/commit.t::test_reworded_declaration_replaces_the_line` -> altered: `amend msg …`
- [ ] `t/verb/commit.t::test_atomic_amend_keeps_one_commit` -> altered: `amend msg …`

Task 1.5, `aapp commit adopt`:
- [ ] `t/verb/commit.t::test_adopt_one_or_more` -> one hash and several hashes are recorded, `commits` in the json document; none is refused

Task 2.1, the hints:
- [ ] `t/verb/commit.t::test_hints_name_message_last` -> a land retry without a waiting commit names `aapp commit request <n> "<msg>"`; the fix's changelog refusal names `aapp commit changelog "<what the fix changed>" "<msg>"`

### Phase 1: The forms, one task each
- [ ] Task 1.1: `AAPP::Attribution::identity_keywords` (§2.4); `AAPP::Runner::Note::Stage` calls it. Tests: Required Tests, Task 1.1. Checked unchanged: `t/verb/note.t::test_stage_text_keyword`.
- [ ] Task 1.2: `aapp commit`, the message last, in `AAPP::Runner::Commit`, which hands the words to their modules (§2.2) and returns its result (§2.3). Tests: Required Tests, Task 1.2. Checked unchanged: the message-only calls of `t/verb/commit.t` (`test_records_sha`, `test_refuses_without_active_plan`, `test_preflight_fails_before_code_commit`, the changelog-mode and atomic-mode tests), `t/verb/help.t::test_help_flag_full`, `t/verb/help.t::test_help_after_verb`, `t/core/hooks.t`, `t/core/integrate.t`, `t/core/worktree_hooks.t`, the message-only calls of `t/actions/E6.pm`.
- [ ] Task 1.3: `aapp commit request <n>`, `AAPP::Runner::Commit::Request`. Tests: Required Tests, Task 1.3. Checked unchanged: `t/verb/commit.t::test_amend_group_done_refuses_open_requests`.
- [ ] Task 1.4: `aapp commit amend`, `AAPP::Runner::Commit::Amend`. Tests: Required Tests, Task 1.4. Checked unchanged: the bare `commit amend` of `test_land_now_runs_pre_done_gate` and `test_vetoed_landing_retries_with_commit_amend`.
- [ ] Task 1.5: `aapp commit adopt`, `AAPP::Runner::Commit::Adopt`. Tests: Required Tests, Task 1.5. Checked unchanged: `t/verb/commit.t::test_adopt_records_existing_commit`, `test_adopt_refuses_unknown_sha`, `test_adopt_skips_recorded_sha`; `t/core/worktree_hooks.t` (`commit adopt`); `t/core/pre-commit.t::test_reminder_outside_helper_is_warning_only`.
- [ ] Task 1.6: `aapp commit record`, `AAPP::Runner::Commit::Record`, form unchanged, through the reader and its result. Tests: checked unchanged: `t/verb/commit.t::test_record_replaces_commits`; `t/core/rebase.t::test_post_rewrite_refusal_names_commit_record`.

### Phase 2: Every hint
- [ ] Task 2.1: The hints and messages of §2.5. Tests: Required Tests, Task 2.1, and Task 1.3's `amend.t` and `miniplan.t` lines. Checked unchanged: `t/core/pre-commit.t::test_plan_declared_changelog_entry` (names `aapp commit`); `t/verb/ai.t::test_ai_notes_toggle`.
- [ ] Task 2.2: At start, the two heading requests of §2.6 on P-204 (`aapp amend request P-211 heading "<heading>" "<reason>"`). No test: a group plan's text.

### Phase 3: Contracts and documentation
- [ ] Task 3.1: Contracts `lib/docs/verbs/commit.md`, `issue.md`, `amend.md`, each form in the help notation; `lib/docs/core/miniplan.md` (the retry hint) and `lib/docs/core/ai_attribution.md` (`identity_keywords` and its test); `CHEATSHEET.md`.
- [ ] Task 3.2: The user pages this plan's change touches (P-204 §2): `docs/reference/02-cli-commands-and-verbs.md`, `docs/reference/03-configuration-matrix.md` (`agent`/`vendor`/`model` keywords), `docs/reference/08-output-json.md`, `docs/reference/16-group-amendments.md`, `docs/recipes/workflows/emergency-hotfixes.md`, `MANUAL.md`. Checked unchanged (message-only `aapp commit "<msg>"`, or no commit form): `README.md`, `docs/reference/05-ai-attribution-and-notes.md`, `docs/reference/13-planning-health-engine.md`, `lib/docs/verbs/plan.md`, `docs/recipes/getting-started/solo-developer-workflow.md`, `docs/recipes/troubleshooting/worktree-collision-recovery.md`, `docs/recipes/workflows/multi-agent-worktrees.md`, `docs/recipes/workflows/tdd-failure-assertions.md`.
- [ ] Task 3.3: Nothing in `ARCHITECTURE.md` or `.agents/CODEMAP.md`: P-204's `## Architecture & Codemap` takes the changes through Task 2.2.

### Phase 4: Verification
- [ ] Task 4.1: Full suite (`aapp test strict quiet`); log every finding outside the Target Files as an issue (`aapp issue log`).

---

## 💥 4. Blast Radius & System Boundaries

### 📂 Target Files (Modifications & Additions)
> **Rule for Execution Agent:** You are strictly forbidden from modifying any files outside of this explicit list without prior human approval.
>
> **Authoring rule:** the **first** `backticked path` on a line is the target. Everything after it is prose.
- [ ] `lib/AAPP/Runner/Commit.pm` -> The form without a word, the word hand-off, the shared helpers, the result.
- [ ] `lib/AAPP/Runner/Commit/Request.pm` -> New: `commit request <n>`.
- [ ] `lib/AAPP/Runner/Commit/Amend.pm` -> New: `commit amend`, `msg`.
- [ ] `lib/AAPP/Runner/Commit/Adopt.pm` -> New: `commit adopt`.
- [ ] `lib/AAPP/Runner/Commit/Record.pm` -> New: `commit record`.
- [ ] `lib/AAPP/Attribution.pm` -> `identity_keywords`.
- [ ] `lib/AAPP/Runner/Note/Stage.pm` -> Calls `identity_keywords`.
- [ ] `lib/AAPP/MiniPlan.pm` -> Retry hint.
- [ ] `lib/AAPP/Runner/Amend.pm` -> Messages naming the request commit.
- [ ] `lib/AAPP/Hooks/PreCommit.pm` -> The comment naming the request commit.
- [ ] `lib/AAPP/Runner/Issue/Close.pm` -> The fix's changelog hint.
- [ ] `lib/AAPP/Runner/Ai/Notes.pm` -> The `note` hint.
- [ ] `lib/docs/verbs/commit.md` -> The forms.
- [ ] `lib/docs/verbs/issue.md` -> The fix commit form.
- [ ] `lib/docs/verbs/amend.md` -> The request commit form.
- [ ] `lib/docs/core/miniplan.md` -> The retry hint.
- [ ] `lib/docs/core/ai_attribution.md` -> `identity_keywords` and its test.
- [ ] `t/verb/commit.t` -> The forms.
- [ ] `t/verb/issue.t` -> The fix commits, `changelog` first.
- [ ] `t/verb/amend.t` -> `request <n>`.
- [ ] `t/core/miniplan.t` -> The retry hint.
- [ ] `t/core/ai_attribution.t` -> `identity_keywords`.
- [ ] `t/core/event_telemetry.t` -> Options before the message.
- [ ] `t/actions/E6.pm` -> A106 and A109's commits.
- [ ] `CHEATSHEET.md` -> The forms.
- [ ] `docs/reference/02-cli-commands-and-verbs.md` -> `aapp commit` forms.
- [ ] `docs/reference/03-configuration-matrix.md` -> `agent`/`vendor`/`model` are keywords.
- [ ] `docs/reference/08-output-json.md` -> The commit document.
- [ ] `docs/reference/16-group-amendments.md` -> `aapp commit request <n> "<msg>"`.
- [ ] `docs/recipes/workflows/emergency-hotfixes.md` -> The fix commit.
- [ ] `MANUAL.md` -> `aapp commit request <k> "<msg>"`.

### 🧪 Required Test Files
> Test files that must prove this plan's failure cases. Frozen with the blast radius.
- `t/verb/commit.t`
- `t/verb/issue.t`
- `t/verb/amend.t`
- `t/core/miniplan.t`
- `t/core/ai_attribution.t`
- `t/core/event_telemetry.t`

### 🛑 Out of Bounds (Do Not Touch)
- [ ] `lib/AAPP/Hooks/WriteGuard.pm` -> Unchanged.
- [ ] `lib/AAPP/Plan.pm` -> Calls `changelog_sync` as today (§2.3); P-220 §2.4 makes it return its lines for both callers.
- [ ] `templates/` -> The shared texts are the final member's (P-220).

### Amendments
- **DEV-1** 2026-12-12 · lib/AAPP/Plan.pm (Out of Bounds by mistake; only changelog_sync was meant): group done (group_done_docs) compared AAPP::Runner::Commit->run with a number; it now reads the result rc and prints its message and notices; committed by the developer by hand

---

## ❓ 5. Open Questions (Optional / Gate)
*(None — design is fully specified)*

---

## 📦 6. Change Log & Refinement History
* **2026-12-12:** Plan frozen and activated into ⚡ In Development via freeze-start.
* **2026-12-12:** Refined for freeze against the feature branch: word modules for `request`, `amend`, `adopt`, `record`; the runner's own code returns its result, outside printers wrapped until P-220; one identity check in `AAPP::Attribution`; the group's two headings requested at start; the test inventory, hint owners and documentation targets corrected to the code.
* **2026-11-25:** Test inventory: new and altered tests in §3 Required Tests by task, the tests kept green named per task; `amendment` becomes `request`; the options in one order (`changelog`, `note`, attribution), `amend` keeps them; `record` gets its row and task; the hint owners corrected (`Issue/Close.pm`, `Ai.pm`); the test files in §4.
* **2026-11-24:** Aligned with P-204 §2: one task per form (`commit`, `amendment`, `amend`, `adopt`) through `args_read` and the result renderer; `amend [ msg "<msg>" ]`; the help notation; the shared texts go to the final member.
* **2026-11-23:** The user documentation its change touches is this plan's own work: the pages join the Target Files, with a task (P-204 §2).
* **2026-11-23:** Cut from P-156 (Argument Order) for group P-204; command forms agreed in chat; the test inventory follows at refine, once the members before it have landed.
