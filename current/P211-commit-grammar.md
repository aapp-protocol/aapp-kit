# 🗺️ Plan P-211: Commit Grammar
* **Created:** 2026-11-23 | **Last Refined:** 2026-11-25
* **Target Issue / Milestone:** none
* **Plan ID:** P-211
* **Changelog:** Changed: aapp commit takes its message last, after its options; a request commit is aapp commit request <n> "<msg>"; amend takes msg "<msg>"
* **Commit Mode:** microcommits
* **Changelog Mode:** plan
* **Status:** 🟣 Under Review
* **Base:** none
* **Group:** P-204
* **Commits:** none
<!-- AAPP-PROTOCOL:START v0.9.0 -->
<!-- AAPP-PROTOCOL:END -->

---

## 1. Context & Architectural Goal
`aapp commit` takes its message first (`aapp commit "<msg>" [agent …] [note "…"] [changelog "…"]`, `aapp commit "<msg>" amendment <n>`), and `aapp commit amend ["<msg>"]` takes an optional bare text. Both go against P-204 §2.

**Goal:** every `aapp commit` form follows P-204 §2: the message last, an optional message as a keyword value. Each form declares its spec, reads through `AAPP::Util::args_read` and returns its result to the renderer (P-156).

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

- `agent`, `vendor` and `model` are keywords that come together: the spec requires all three when one is given.
- `amend` without `msg` keeps the message of the commit it amends. Its message is optional, so it is the keyword `msg` (P-204 §2); in the other forms it is the required text, last.
- The forms show their options in one order: `changelog`, `note`, then the attribution, as a commit message ends with its trailers. The reader takes keywords in any order (P-156); the order is the one the help, contracts and docs write.
- `amendment` becomes `request`: `<n>` is the number the ledger gave the request (R<n>, or an archived plan's correction C<n>, P-208), named by its notices and `aapp amend status`; the word no longer reads like `amend`. The commit keeps its trailer `Amendment: R<n>` (or `C<n>`).

### 2.2 Who names the form
Every hint that names an amendment or fix commit follows:
- the mini plan's retry hint (`AAPP::MiniPlan`, R and C keys, P-208);
- the amend verb's messages (P-205);
- the pre-commit hook's reminders;
- the commit runner's own refusals and the fix's changelog hint (`AAPP::Runner::Commit`, `AAPP::Runner::Issue::Close`);
- the `note` hint of `aapp ai notes off` (`AAPP::Runner::Ai`).

P-205 and P-208 land before this plan with today's form; this plan changes them. The seeds, skills and checklists that name commit forms are the final member's (P-204 §2).

### 2.3 The result
Each form returns `{ rc, message, data, notices }`: `data` holds the commit's hash, its branch and the plan it recorded in (none for `adopt` of a commit outside a plan). `docs/reference/08-output-json.md` gains the document.

### 🔄 Migration & Compatibility Strategy
- **Compatibility Mode**: `Clean Break`.
- **Fallback Inventory**: `None (Clean Break)`: the leading message, the bare `amend` message and the word `amendment` leave the kit.

---

## 🔨 3. Implementation Steps & Execution Checklist
Order: step 8 of P-204, alone (it shares test files with P-218), after P-219 (`lib/AAPP/Runner/Ai.pm`), P-208 (the C mini plan's hint) and P-210 (the fix commit hints). A call that gives only a message (`commit "<msg>"`) keeps its form; a call with an option after its message changes.

### 🧪 Required Tests (Failure & Boundary Assertions)
> Test assertions that must fail before implementation and pass upon completion. Format: `path::test_name -> asserts <condition>`

Task 1.1, `aapp commit`:
- [ ] `t/verb/commit.t::test_commit_message_last` -> options in any order before the message; a message before an option is refused before any write
- [ ] `t/verb/commit.t::test_commit_attribution_keywords_together` -> `agent` without `vendor` and `model` is refused
- [ ] `t/verb/commit.t::test_strict_attributes_both_commits` -> altered: the attribution before the message
- [ ] `t/verb/commit.t::test_note_token_attached_in_notes_mode` -> altered: the attribution before the message
- [ ] `t/verb/commit.t::test_note_token_attached_in_none_mode` -> altered: `note` before the message
- [ ] `t/verb/commit.t::test_note_token_attached_in_strict_mode` -> altered: `note` and the attribution before the message
- [ ] `t/verb/commit.t::test_mini_plan_commit_writes_supplied_entry` -> altered: `changelog` before the message
- [ ] `t/verb/commit.t::test_mini_plan_commit_retry_after_refusal_takes_changelog` -> altered: `changelog` before the message
- [ ] `t/verb/commit.t::test_mini_plan_commit_refuses_changelog_after_first_commit` -> altered: `changelog` before the message
- [ ] `t/verb/issue.t`: altered, `changelog` (and the attribution) before the message in every fix commit: `test_abort_refuses_mini_plan_with_commits`, `test_attribution_is_the_last_commit`, `test_close_archives_and_unblocks`, `test_close_merges_group_parent_into_feature`, `test_close_reapplies_stash_on_top_of_fix`, `test_close_refuses_over_file_limit`, `test_close_refuses_over_line_limit`, `test_close_refuses_over_uncommitted_work`, `test_close_relocates_prunes_and_commits`, `test_close_resolution_is_changelog_entry`, `test_close_runs_pre_done_after_rebase`, `test_close_squashes_to_one_commit`, `test_fix_and_close_with_key_id`, `test_fix_group_opens_worktree_and_close_integrates`, `test_fix_opens_on_issue_branch`, `test_fix_strips_line_suffix_and_close_stays_quiet`, `test_fix_takes_location_paths_and_close_names_listing_plan`, `test_limits_are_configurable`, `test_main_checkout_left_alone`, `test_row_and_provider_name_the_commit`, `test_single_commit_fix_keeps_its_sha`, `test_text_in_no_tracked_file`
- [ ] `t/core/event_telemetry.t::test_plan_lifecycle_events` -> altered: the attribution before the message
- [ ] `t/core/event_telemetry.t::test_issue_lifecycle_events` -> altered: `changelog` before the message
- A109 in `t/actions/E6.pm` (`work` with tokens) gives the attribution and `note` before the message; its readers in `t/verb/plan/done.t` keep their assertions: `test_attribution_is_the_last_commit`, `test_notes_follow_the_squash`, `test_failed_squash_restores_branch`

Task 1.2, `aapp commit request`:
- [ ] `t/verb/commit.t::test_request_number_then_message` -> `request <n>` before the message; a message before it is refused; `amendment` is refused as an unknown word
- [ ] `t/verb/commit.t::test_amend_commit_for_itself` -> altered: `request 1`
- [ ] `t/verb/commit.t::test_amend_commit_takes_its_file_once` -> altered: `request 1`
- [ ] `t/verb/commit.t::test_amend_commit_for_another_plan_waits_for_done` -> altered: `request 1`
- [ ] `t/verb/commit.t::test_amend_land_now_lands_through_its_mini_plan` -> altered: `request 1`
- [ ] `t/verb/commit.t::test_amend_commit_for_an_archived_plan` -> altered: `request 3`, `request 5`
- [ ] `t/verb/commit.t::test_land_now_runs_pre_done_gate` -> altered: `request 1`
- [ ] `t/verb/amend.t::test_amend_withdraw_requests` -> altered: `request 4` (the file P-205 leaves)
- A106 in `t/actions/E6.pm` commits with `request <n>`; its readers in `t/verb/plan/done.t` keep their assertions: `test_done_closes_the_requests`, `test_done_records_own_amendment_in_the_squash`

Task 1.3, `aapp commit amend`:
- [ ] `t/verb/commit.t::test_amend_keeps_message` -> without `msg` the amended commit keeps its message
- [ ] `t/verb/commit.t::test_amend_msg_keyword` -> `msg "<msg>"` replaces it; a bare text is refused; `note` and the attribution are taken
- [ ] `t/verb/commit.t::test_amend_replaces_recorded_sha` -> altered: `amend msg …`
- [ ] `t/verb/commit.t::test_reworded_declaration_replaces_the_line` -> altered: `amend msg …`
- [ ] `t/verb/commit.t::test_atomic_amend_keeps_one_commit` -> altered: `amend msg …`

Task 1.4, `aapp commit adopt`:
- [ ] `t/verb/commit.t::test_adopt_one_or_more` -> one hash and several hashes are recorded; none is refused

Task 2.1, the hints:
- [ ] `t/verb/commit.t::test_hints_name_message_last` -> the mini plan's retry hint names `aapp commit request <n> "<msg>"`; the fix's changelog hint `aapp commit changelog "<what the fix changed>" "<msg>"`

### Phase 1: The forms, one task each
- [ ] Task 1.1: `aapp commit`, the message last. Tests: Required Tests, Task 1.1. Checked unchanged: the message-only calls of `t/verb/commit.t` (`test_records_sha`, `test_refuses_without_active_plan`, `test_preflight_fails_before_code_commit`, the changelog-mode and atomic-mode tests), `t/core/hooks.t`, `t/core/integrate.t`, `t/core/worktree_hooks.t`, the message-only calls of `t/actions/E6.pm`.
- [ ] Task 1.2: `aapp commit request <n>`. Tests: Required Tests, Task 1.2. Checked unchanged: `t/verb/commit.t::test_amend_group_done_refuses_open_requests`.
- [ ] Task 1.3: `aapp commit amend`. Tests: Required Tests, Task 1.3. Checked unchanged: the bare `commit amend` of `test_land_now_runs_pre_done_gate`.
- [ ] Task 1.4: `aapp commit adopt`. Tests: Required Tests, Task 1.4. Checked unchanged: `t/verb/commit.t::test_adopt_records_existing_commit`, `test_adopt_refuses_unknown_sha`, `test_adopt_skips_recorded_sha`; `t/core/worktree_hooks.t` (`commit adopt`); `t/core/pre-commit.t::test_reminder_outside_helper_is_warning_only`.
- [ ] Task 1.5: `aapp commit record`, form unchanged, through the reader and its result. Tests: checked unchanged: `t/verb/commit.t::test_record_replaces_commits`; `t/core/rebase.t`'s `aapp commit record <sha>` hint.

### Phase 2: Every hint
- [ ] Task 2.1: The hints and messages of §2.2. Tests: Required Tests, Task 2.1. Checked unchanged: `t/core/pre-commit.t::test_plan_declared_changelog_entry` (names `aapp commit`).
- [ ] Task 2.2: The final member of P-204 gets the clean-up task for the shared texts that name commit forms: `templates/seeds/AGENTS.md`, `templates/seeds/issues.md`, `templates/checklists/execution-invariants.md`, `templates/skills/aapp-fix/SKILL.md`, `templates/skills/aapp-pause/SKILL.md`.

### Phase 3: Contracts and documentation
- [ ] Task 3.1: Contracts `lib/docs/verbs/commit.md`, `issue.md`, `plan.md`, `amend.md`, each form in the help notation; `CHEATSHEET.md`.
- [ ] Task 3.2: The user pages this plan's change touches (P-204 §2): `docs/reference/02-cli-commands-and-verbs.md`, `docs/reference/05-ai-attribution-and-notes.md`, `docs/reference/08-output-json.md`, `docs/reference/13-planning-health-engine.md`, `docs/reference/16-group-amendments.md`, `docs/recipes/getting-started/solo-developer-workflow.md`, `docs/recipes/troubleshooting/worktree-collision-recovery.md`, `docs/recipes/workflows/emergency-hotfixes.md`, `docs/recipes/workflows/multi-agent-worktrees.md`, `docs/recipes/workflows/tdd-failure-assertions.md`, `README.md`, `MANUAL.md`; each re-checked against the code at refine.
- [ ] Task 3.3: Nothing in `ARCHITECTURE.md` or `.agents/CODEMAP.md`: P-204's `## Architecture & Codemap` holds the changes.

### Phase 4: Verification
- [ ] Task 4.1: Full suite (`aapp test strict quiet`); log every finding outside the Target Files as an issue (`aapp issue log`).

---

## 💥 4. Blast Radius & System Boundaries

### 📂 Target Files (Modifications & Additions)
> **Rule for Execution Agent:** You are strictly forbidden from modifying any files outside of this explicit list without prior human approval.
>
> **Authoring rule:** the **first** `backticked path` on a line is the target. Everything after it is prose.
- [ ] `lib/AAPP/Runner/Commit.pm` -> Spec, message last, `msg`, result.
- [ ] `lib/AAPP/MiniPlan.pm` -> Retry hint.
- [ ] `lib/AAPP/Runner/Amend.pm` -> Messages naming the request commit.
- [ ] `lib/AAPP/Hooks/PreCommit.pm` -> Reminders naming `aapp commit`.
- [ ] `lib/AAPP/Runner/Issue/Close.pm` -> The fix's changelog hint.
- [ ] `lib/AAPP/Runner/Ai.pm` -> The `note` hint.
- [ ] `lib/docs/verbs/commit.md` -> The forms.
- [ ] `lib/docs/verbs/issue.md` -> The fix commit form.
- [ ] `lib/docs/verbs/plan.md` -> The request commit form.
- [ ] `lib/docs/verbs/amend.md` -> The request commit form.
- [ ] `t/verb/commit.t` -> The forms.
- [ ] `t/verb/issue.t` -> The fix commits, `changelog` first.
- [ ] `t/verb/amend.t` -> `request <n>`.
- [ ] `t/core/event_telemetry.t` -> Options before the message.
- [ ] `t/actions/E6.pm` -> A106 and A109's commits.
- [ ] `CHEATSHEET.md` -> The forms.
- [ ] `docs/reference/02-cli-commands-and-verbs.md` -> `aapp commit` forms.
- [ ] `docs/reference/05-ai-attribution-and-notes.md` -> Attribution keywords before the message.
- [ ] `docs/reference/08-output-json.md` -> The commit document.
- [ ] `docs/reference/13-planning-health-engine.md` -> Hints naming `aapp commit`.
- [ ] `docs/reference/16-group-amendments.md` -> `aapp commit request <n> "<msg>"`.
- [ ] `docs/recipes/getting-started/solo-developer-workflow.md` -> `aapp commit`.
- [ ] `docs/recipes/troubleshooting/worktree-collision-recovery.md` -> `aapp commit`.
- [ ] `docs/recipes/workflows/emergency-hotfixes.md` -> The fix commit.
- [ ] `docs/recipes/workflows/multi-agent-worktrees.md` -> `aapp commit`.
- [ ] `docs/recipes/workflows/tdd-failure-assertions.md` -> `aapp commit`.
- [ ] `README.md` -> `aapp commit` in the quick start.
- [ ] `MANUAL.md` -> `aapp commit`.

### 🧪 Required Test Files
> Test files that must prove this plan's failure cases. Frozen with the blast radius.
- `t/verb/commit.t`
- `t/verb/issue.t`
- `t/verb/amend.t`
- `t/core/event_telemetry.t`

### 🛑 Out of Bounds (Do Not Touch)
- [ ] `lib/AAPP/Hooks/WriteGuard.pm` -> Unchanged.
- [ ] `templates/` -> The shared texts are the final member's (Task 2.2).

---

## ❓ 5. Open Questions (Optional / Gate)
*(None — design is fully specified)*

---

## 📦 6. Change Log & Refinement History
* **2026-11-25:** Test inventory: new and altered tests in §3 Required Tests by task, the tests kept green named per task; `amendment` becomes `request`; the options in one order (`changelog`, `note`, attribution), `amend` keeps them; `record` gets its row and task; the hint owners corrected (`Issue/Close.pm`, `Ai.pm`); the test files in §4.
* **2026-11-24:** Aligned with P-204 §2: one task per form (`commit`, `amendment`, `amend`, `adopt`) through `args_read` and the result renderer; `amend [ msg "<msg>" ]`; the help notation; the shared texts go to the final member.
* **2026-11-23:** The user documentation its change touches is this plan's own work: the pages join the Target Files, with a task (P-204 §2).
* **2026-11-23:** Cut from P-156 (Argument Order) for group P-204; command forms agreed in chat; the test inventory follows at refine, once the members before it have landed.
