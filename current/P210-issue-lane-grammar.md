# 🗺️ Plan P-210: Issue Lane Grammar
* **Created:** 2026-11-23 | **Last Refined:** 2026-11-27
* **Target Issue / Milestone:** none
* **Plan ID:** P-210
* **Changelog:** Changed: every issue command reads the grammar and answers through the result renderer; issue type from the project's list, in its own letters; one abort ends an open fix or withdraws the issue
* **Commit Mode:** microcommits
* **Changelog Mode:** plan
* **Status:** ⚡ In Development
* **Base:** `5513cda5` (feature/cli-grammar-standardization)
* **Worktree:** .workspace/P210 (plan/P210-issue-lane-grammar)
* **Group:** P-204
* **Commits:** `774bd0bf`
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
The issue commands are the largest family of the kit. Today:
- `log` checks its type only against a regex;
- `hotfix` takes its text first;
- `fix` takes a why after each file;
- two commands abort: `issue fix <num> abort` ends an open fix, `issue abort <num>` withdraws the issue.

Each runner reads and prints for itself.

**Goal:** every issue command, and `aapp offline`, follows P-204 §2. Each declares its spec, reads through `AAPP::Util::args_read` and returns its result to the renderer (P-156). Issue types come from the project's list. One `abort` serves both cases, by the issue's state.

---

## 2. Technical Blueprint

### 2.1 Command forms
In the help notation of P-204 §2; `[ json ]` and `[ quiet ]` are the trailing flags.

| Today | After |
| :--- | :--- |
| `issue log <sev> <type> "<symptom>" [file <path>]… [branch <name>] [note "<text>"]` | `issue log <sev> <type> [ file <path> [ file <path> ]... ] [ branch <name> ] [ note "<text>" ] "<symptom>"` |
| `issue hotfix "<text>" [file <path>]… [branch <name>] [note "<text>"] [plan]` | `issue hotfix [ plan ] [ file <path> [ file <path> ]... ] [ branch <name> ] [ note "<text>" ] "<symptom>"` |
| `issue fix <num> [file <path> ["<why>"]]… [group <group>] [force]` | `issue fix ( <num> \| next-blocker ) [ file <path> [ file <path> ]... ] [ group <gid> ] [ force ] [ reason "<text>" ]` |
| `issue fix <num> abort` | `issue abort <num>`, an open fix (§2.3) |
| `issue abort <num> [reason "<text>"] [keep-branch] [force] [force-cleanup] [confirm]` | `issue abort <num> [ keep-branch ] [ force ] [ force-cleanup ] [ confirm ] [ reason "<text>" ]` |
| `issue queue <num> [urgent \| low \| remove]` | `issue queue <num> [ urgent \| low \| remove ]` |
| `issue close <id> [sha <sha>] [summary "<text>"]` | `issue close <id> [ sha <sha> ] [ summary "<text>" ]` |
| `issue list [<n> \| all] [confirm] [json]`, `list note <num>` | `issue list [ <n> \| all ] [ confirm ]`, `issue list note <num>` |
| `issue commit "<msg>"` | unchanged form |
| `issue branch <num> <name>` | unchanged form |
| `issue note <num> "<text>"` | unchanged form |
| `offline [mount \| unmount [force] \| on \| off \| status \| sync]` | `offline ( mount \| unmount [ force ] \| on \| off \| status \| sync )` |

- `fix` takes one `reason` for the files it declares, which is recorded in the mini plan and mirrored to the issue as a note, as the per-file why was.
- `list` loses its own `json` check: `json` is the trailing flag, and the document stays as `docs/reference/08-output-json.md` describes it.

### 2.2 Severity and type
- Both are positional and required in `issue log <sev> <type>`. One check reads both: `issue_fields`, moved from `lib/AAPP/Runner/Pickup/Draft.pm` into `AAPP::Issue`; `issue log`, `pickup draft … issue` and `AAPP::Health` call it.
- **Severity:** the kit's list, `ISSUE_SEVERITIES` (`Critical High Medium Low`), through `AAPP::Util::allow_list`: exact membership, in the kit's letters (`high` is refused).
- **Type:**
  - its form through `AAPP::Util::snake_word` (one snake word of at most `ISSUE_TYPE_MAX_LEN` characters), then its membership through `AAPP::Util::allow_list`;
  - checked against `aapp.issueTypes` (git config, a space-separated list, each word one snake word of at most `ISSUE_TYPE_MAX_LEN` (32) characters, checked through `AAPP::Util::snake_word` when the list is read; default `DEFAULT_ISSUE_TYPES`, `CORE`), read by `AAPP::Config::issue_types` (P-213);
  - the list's own letters only: stored and printed as the list writes it;
  - it says the area, the where, or what the issue is, as one short hint, never a description.
- `issue log` and `pickup draft … issue` refuse a severity or type off its list. `AAPP::Health` reads a row's severity and type through `issue_fields` and warns, never refuses, for a type not on the list: a row from a tracker, an old row, or a type removed from the list. Issue rows are historic and never change. `Health`'s own `@SEVERITIES` and `$TYPE_RE` leave; it uses the constants.
- Adoption gains `[SET-ISSUE-TYPES]` under "⚙️ Settings to Review": set `aapp.issueTypes`, the same on every clone of a team. `docs/reference/03-configuration-matrix.md` gains the key.

### 2.3 `issue abort` resolves by state
- An issue with an open fix (its mini plan `current/fix-<num>.md`): the fix ends, as `issue fix <num> abort` did. The mini plan, worktree and branch go, the issue stays queued, and the plugin step stays `issue.fix-abort`. The result's message names the second `abort` that withdraws the issue.
- An issue without an open fix: it is withdrawn, as today; the plugin step stays `issue.abort`.
- With an open fix, `abort` takes `force` only, as `issue fix <num> abort [force]` did (it drops a fix with recorded commits). `reason`, `keep-branch`, `force-cleanup` and `confirm` withdraw an issue: while a fix is open they are refused, the message naming the fix to end first.
- Withdrawing an issue with an open fix is two steps: each undoes one thing.
- A plugin's `do` line `issue abort <num>` (`lib/plugin_do.tsv`) resolves the same way, its reason as `reason "<text>"`, refused the same way while a fix is open; the offline replay follows.

### 2.4 The result of each command
Every command returns `{ rc, message, data, notices }`:
- `list` keeps its document (`shown`, `total`, `issues`);
- `log`, `hotfix`, `close`, `abort`, `queue`, `branch`, `note` and `commit` return the issue they touched as `data` (its id, and the cells they wrote);
- `fix` returns its mini plan and worktree.

The `docs/reference/08-output-json.md` page gains these documents.

### 🔄 Migration & Compatibility Strategy
- **Compatibility Mode**: `Clean Break`.
- **Fallback Inventory**: `None (Clean Break)`: `issue fix <num> abort`, the leading hotfix text and the per-file why leave the kit.

---

## 🔨 3. Implementation Steps & Execution Checklist
Order: step 6 of P-204, beside P-208, after P-206 (both change `Issue/Fix.pm`), P-212 (`event_telemetry.t`) and P-214 (`Plan/Abort.pm`). Each task moves one command to its spec, `args_read` and its result. The `sandbox` helpers of `t/verb/issue.t` and `t/verb/offline.t` set `aapp.issueTypes` to `CORE CLI DOCS BUG`, the types their calls use, as a project declares its list; the few calls elsewhere log `CORE`. An altered line names the tests of its file that change in the same way.

### 🧪 Required Tests (Failure & Boundary Assertions)
> Test assertions that must fail before implementation and pass upon completion. Format: `path::test_name -> asserts <condition>`

Task 1.1, severity and type:
- [ ] `t/verb/issue.t::test_log_default_type_core` -> with `aapp.issueTypes` unset, `CORE` is the one type
- [ ] `t/verb/issue.t::test_log_type_exact_letters` -> with the list `CORE Cli`, `CORE` and `Cli` are stored as written; `core` and `CLI` are refused before any write
- [ ] `t/verb/issue.t::test_log_type_not_on_list_refused` -> a type off the list, with a hyphen, or over 32 characters is refused before any write
- [ ] `t/verb/issue.t::test_log_severity_from_kit_list` -> `High` is stored as written; `high` and an unknown severity are refused before any write
- [ ] `t/verb/issue.t::test_health_warns_type_off_list` -> a row whose type is off the list makes `Health` warn and exit 0; the `[Issue Row]` hint names `issue log <sev> <type> … "<symptom>"`

Task 1.2, the adoption item:
- [ ] `t/core/adoption.t::test_issue_types_item` -> `aapp init` lists `[SET-ISSUE-TYPES]` under "⚙️ Settings to Review"

Task 2.1, `issue log`:
- [ ] `t/verb/issue.t::test_log_symptom_last` -> keywords in any order before the symptom; the symptom before a keyword is refused
- [ ] `t/verb/issue.t::test_log_writes_row_with_kit_id` -> altered, the symptom after its keywords; the same in `test_allocate_claims_and_advances`, `test_blocked_plan_is_no_collision`, `test_clone_first_allocate_continues_ledgers`, `test_close_relocates_prunes_and_commits`, `test_close_takes_kit_worktree_branch`, `test_declined_log_refuses_with_record`, `test_declined_log_uses_counter`, `test_declined_shows_note_unchanged`, `test_failing_provider_refuses_allocation`, `test_failure_withholds_note`, `test_filtered_text_is_shown`, `test_filter_runs_for_issue_list`, `test_fix_refuses_kit_worktree_files`, `test_handover_block`, `test_log_does_not_append_to_road_map`, `test_log_note_is_description`, `test_log_refuses_ok_without_id`, `test_log_sends_whole_issue_without_id`, `test_log_takes_provider_id`, `test_new_project_first_issue_is_1`, `test_no_ledger_in_commits_or_push`, `test_no_ledgers_without_provider_refuses`, `test_no_ledgers_with_provider_allocates`, `test_non_integer_counter_fails_closed`, `test_offline_sync_rewrites_queued_id`, `test_provider_allocate_ratchets_counter`, `test_sample_maps_paths`, `test_store_is_private`, `test_store_unreachable_carries_on`, `test_text_in_no_tracked_file`, `test_unhandled_text_stays_local`
- [ ] `t/verb/offline.t::test_offline_issue_in_every_view` -> altered, the symptom after its keywords; the same in `test_allocate_subsequent_increments_by_one`, `test_allocate_uses_offset`, `test_custom_offset_configuration`, `test_former_id_lookup_resolves_to_canonical`, `test_offline_disabled_fails_closed`, `test_offline_issue_abort_archives_row`, `test_offline_issue_local_archive`, `test_offline_only_skips_network`, `test_offline_sync_promotes_and_relinks`, `test_plugin_smart_fallback_on_timeout`, `test_status_reports_staged_offline_work`, `test_sync_commits_by_record`, `test_sync_keeps_failed_row_staged`, `test_sync_preserves_offline_commit_messages`, `test_sync_sends_description_and_notes`, `test_unmount_refuses_when_dirty`
- [ ] `t/core/event_telemetry.t::test_issue_lifecycle_events` -> altered: `issue log Medium CORE file src/issue1.txt "<symptom>"`; the withdrawn issue logged as `CORE`
- [ ] `t/verb/plan_restore.t::test_restore_relinks_issue` -> altered: the issue logged as `CORE`

Task 2.2, `issue hotfix`:
- [ ] `t/verb/issue.t::test_hotfix_text_last` -> `plan`, files, branch and note before the text
- [ ] `t/verb/issue.t::test_hotfix_logs_queues_records_and_blocks` -> altered, the text last; the same in `test_blocked_plan_is_no_collision`, `test_branch_token_adds_column`, `test_close_archives_and_unblocks`, `test_close_reapplies_stash_on_top_of_fix`, `test_concurrent_hotfixes_get_distinct_ids`, `test_done_of_promoted_plan_unblocks`, `test_fix_abort_keeps_hotfix_queued`, `test_fix_next_blocker_opens_mini_plan`, `test_hotfix_outside_plan_files_names_no_branch`, `test_hotfix_over_limit_blocks_permanently`, `test_hotfix_own_file_stashes_only_its_files`, `test_hotfix_plan_token_promotes`, `test_hotfix_refusals`, `test_hotfix_takes_plan_parent_branch`, `test_mini_plan_edits_file_listed_by_blocked_plan`, `test_permanent_block_survives_close`

Task 2.3, `issue fix`:
- [ ] `t/verb/issue.t::test_fix_one_reason_for_its_files` -> the reason is recorded in the mini plan and mirrored to the issue as a note
- [ ] `t/verb/issue.t::test_added_file_needs_a_reason` -> altered: `fix 10 file d.sh reason "Needed for test"`; a file without `reason` still refused; the same in `test_close_refuses_over_file_limit` (three files, one reason), `test_fix_adds_files_to_open_mini_plan`, `test_payload_carries_issue_and_files`, `test_protected_file_refused`

Task 2.4, `issue abort`:
- [ ] `t/verb/issue.t::test_abort_ends_open_fix` -> with an open fix, the fix ends and the issue stays queued; the message names the second `abort`
- [ ] `t/verb/issue.t::test_abort_withdraws_without_fix` -> without an open fix, the issue is withdrawn
- [ ] `t/verb/issue.t::test_abort_open_fix_takes_force_only` -> with an open fix, `force` drops a fix with recorded commits; `reason`, `keep-branch`, `force-cleanup` or `confirm` is refused before any change, naming the fix to end first
- [ ] `t/verb/issue.t::test_abort_do_line_resolves_by_state` -> a plugin's `do` line acts as the command does
- [ ] `t/verb/issue.t::test_abort_drops_mini_plan` -> altered: the first `abort` drops the mini plan and keeps the issue; a second `abort` withdraws it
- [ ] `t/verb/issue.t::test_fix_abort_keeps_issue` -> altered, `issue abort 10` for `issue fix 10 abort`; the same in `test_answer_recorded_once`, `test_blocked_plan_is_no_collision`, `test_failure_falls_back_and_warns`, `test_failure_withholds_note`, `test_fix_abort_keeps_hotfix_queued`, `test_fix_abort_sends_fix_abort`, `test_sample_maps_paths`; `fix next-blocker abort` becomes `abort <num>`
- [ ] `t/verb/plan/abort.t::test_abort_refuses_mini_plan` -> altered: the refusal of a mini plan names `aapp issue abort <num>`

### Phase 1: Severity and type
- [ ] Task 1.1: `issue_fields` into `AAPP::Issue` (severity through `allow_list`, type through `snake_word` then `allow_list`), called by `issue log`, `pickup draft … issue` and `Health`, which warns (§2.2); the `[Issue Row]` hint in `Health` names the new `issue log` form. Tests: Required Tests, Task 1.1. Checked unchanged: `t/core/plan_resolver.t::test_planning_health_overall`, `t/core/plan_resolver.t::test_pair8_issue_id_integrity` (rows off the list warn, never fail); `t/verb/pickup.t::test_draft_issue_fields_from_lists`.
- [ ] Task 1.2: The adoption item `[SET-ISSUE-TYPES]`. Tests: Required Tests, Task 1.2. Checked unchanged: the other tests of `t/core/adoption.t`.

### Phase 2: The commands, one task each
- [ ] Task 2.1: `issue log`; the `aapp help` example (`lib/AAPP/Runner/Help.pm`) shows the new form. Tests: Required Tests, Task 2.1. Checked unchanged: `t/verb/issue.t::test_log_refuses_long_symptom`, `t/verb/issue.t::test_refused_row_never_sent`; `t/verb/issue.t::test_do_issue_log_refused` (a `do` line still may not log); the actions on E6's `mk_issue` helper, whose call takes the new order (A107, A108, A110 to A113, A120), and their tests in `t/verb/plan/done.t` and `t/verb/plan/abort.t`.
- [ ] Task 2.2: `issue hotfix`. Tests: Required Tests, Task 2.2. E6's A120 hotfix call takes the new order; its tests in `t/verb/plan/abort.t` checked unchanged.
- [ ] Task 2.3: `issue fix` (`<num>` and `next-blocker`, `group`, `force`, `reason`). Tests: Required Tests, Task 2.3. Checked unchanged: the other `test_fix_*` tests of `issue.t` (no file declared).
- [ ] Task 2.4: `issue abort`, by state (§2.3), the `do` line and the offline replay; `lib/AAPP/Runner/Plan/Abort.pm`'s mini plan refusal names `aapp issue abort <num>`. Tests: Required Tests, Task 2.4. Checked unchanged: `t/verb/issue.t::test_abort_refuses_mini_plan_with_commits` (still points to `issue close`), the other `test_abort_*` tests, `test_do_abort_withdraws`, `test_issue_abort_sends_abort`; `t/core/plugin_protocol.t`'s `do` lines (`issue abort 13 reason "…"`).
- [ ] Task 2.5: `issue queue`. Checked unchanged: the `test_queue_*` tests of `issue.t`.
- [ ] Task 2.6: `issue close`. Checked unchanged: the `test_close_*` tests of `issue.t` not altered above.
- [ ] Task 2.7: `issue list` and `issue list note`; the `json` check leaves. Checked unchanged: the `test_list_*` tests of `issue.t`; `t/core/output_json.t::test_issue_list_json_parses`, `test_error_codes`, `test_notices_grouped_by_level`.
- [ ] Task 2.8: `issue commit`. Checked unchanged: `t/verb/issue.t::test_refine_refuses_added_row`, `t/verb/issue.t::test_no_counter_check`.
- [ ] Task 2.9: `issue branch`. Checked unchanged: `t/verb/issue.t::test_refine_sets_branch`, `test_named_branch_is_not_asked`, `test_gone_branch_falls_back_to_dev`.
- [ ] Task 2.10: `issue note`. Checked unchanged: `t/verb/issue.t::test_list_notes_hint`, `test_log_note_is_description`.
- [ ] Task 2.11: `aapp offline` (`mount`, `unmount`, `on`, `off`, `status`, `sync`); a bare `offline` prints its help (P-156). Checked unchanged: `t/verb/offline.t::test_mount_creates_orphan_worktree`, `test_offline_dir_excluded_locally`, `test_offline_draft_takes_temporary_plan_id`, `test_sync_gives_draft_real_plan_id`, `test_sync_writes_draft_checklist`, `test_outbox_sent_before_tracker_read`, `test_push_verbs_refuse_offline`.

### Phase 3: Contracts and documentation
- [ ] Task 3.1: Contracts `lib/docs/verbs/issue.md`, `lib/docs/verbs/offline.md`, `lib/docs/core/adoption.md`, each form in the help notation; `CHEATSHEET.md`.
- [ ] Task 3.2: The user pages this plan's change touches (P-204 §2): `docs/reference/02-cli-commands-and-verbs.md`, `docs/reference/01-lifecycle-state-machine.md`, `docs/reference/03-configuration-matrix.md`, `docs/reference/06-plugin-protocol.md`, `docs/reference/07-issue-protocol.md`, `docs/reference/08-output-json.md`, `docs/reference/13-planning-health-engine.md`, `docs/reference/14-agent-skills-and-slash-commands.md`, `docs/concepts/03-two-lane-governance.md`, `docs/guides/01-troubleshooting.md`, `docs/recipes/getting-started/solo-developer-workflow.md`, `docs/recipes/plugins-and-hooks/03-github-issues-tracker-plugin.md`, `docs/recipes/workflows/emergency-hotfixes.md`, `docs/recipes/workflows/refining-a-plan-to-freeze.md`, `MANUAL.md`; each re-checked against the code at refine. The type is described as the area, the where, or what the issue is, in one word.
- [ ] Task 3.3: The final member of P-204 gets the clean-up task for the shared texts that name issue commands: `templates/seeds/AGENTS.md`, `templates/seeds/issues.md`, `templates/checklists/execution-invariants.md`, `templates/skills/aapp-fix/SKILL.md`, `templates/skills/aapp-digest/SKILL.md`, `templates/skills/aapp-plan/SKILL.md`, `templates/skills/aapp-start/SKILL.md`.
- [ ] Task 3.4: Nothing in `ARCHITECTURE.md` or `.agents/CODEMAP.md`: P-204's `## Architecture & Codemap` holds the changes.

### Phase 4: Verification
- [ ] Task 4.1: Full suite (`aapp test strict quiet`); log every finding outside the Target Files as an issue (`aapp issue log`).

---

## 💥 4. Blast Radius & System Boundaries

### 📂 Target Files (Modifications & Additions)
> **Rule for Execution Agent:** You are strictly forbidden from modifying any files outside of this explicit list without prior human approval.
>
> **Authoring rule:** the **first** `backticked path` on a line is the target. Everything after it is prose.
- [ ] `lib/AAPP/Runner/Issue.pm` -> The issue words.
- [ ] `lib/AAPP/Runner/Issue/Log.pm` -> Severity and type positional, the symptom last; its `@SEVERITIES` leaves.
- [ ] `lib/AAPP/Runner/Issue/Hotfix.pm` -> Text last.
- [ ] `lib/AAPP/Runner/Issue/Fix.pm` -> One `reason`; the `abort` word leaves.
- [ ] `lib/AAPP/Runner/Issue/Abort.pm` -> Resolves by state.
- [ ] `lib/AAPP/Runner/Issue/Queue.pm` -> Spec and result.
- [ ] `lib/AAPP/Runner/Issue/Close.pm` -> Spec and result.
- [ ] `lib/AAPP/Runner/Issue/List.pm` -> Spec and result; its `json` check leaves.
- [ ] `lib/AAPP/Runner/Issue/Commit.pm` -> Spec and result.
- [ ] `lib/AAPP/Runner/Issue/Branch.pm` -> Spec and result.
- [ ] `lib/AAPP/Runner/Issue/Note.pm` -> Spec and result.
- [ ] `lib/AAPP/Runner/Offline.pm` -> Spec and result; the replay of `abort`.
- [ ] `lib/AAPP/Issue.pm` -> The fix abort shared by `abort`; `issue_fields`, the one severity and type check.
- [ ] `lib/AAPP/Health.pm` -> Severity and type through `issue_fields`, a warning only.
- [ ] `lib/AAPP/Runner/Pickup/Draft.pm` -> `issue_fields` leaves for `AAPP::Issue`; the draft calls it there.
- [ ] `lib/AAPP/Adoption.pm` -> `[SET-ISSUE-TYPES]`.
- [ ] `lib/AAPP/HookDispatcher.pm` -> The `do` line form.
- [ ] `lib/plugin_do.tsv` -> The `issue abort` line.
- [ ] `lib/docs/verbs/issue.md` -> The forms and tests.
- [ ] `lib/docs/verbs/offline.md` -> The forms and the replay.
- [ ] `lib/docs/core/adoption.md` -> The adoption item's test.
- [ ] `t/verb/issue.t` -> The commands' tests.
- [ ] `t/verb/offline.t` -> The offline tests.
- [ ] `t/core/adoption.t` -> The adoption item.
- [ ] `t/core/event_telemetry.t` -> The issue calls in the new order, type `CORE`.
- [ ] `lib/docs/core/event_telemetry.md` -> Its contract line.
- [ ] `t/verb/plan_restore.t` -> The issue logged as `CORE`.
- [ ] `t/actions/E6.pm` -> `mk_issue` and the A120 hotfix in the new order.
- [ ] `lib/AAPP/Runner/Plan/Abort.pm` -> The mini plan refusal names `aapp issue abort <num>`.
- [ ] `t/verb/plan/abort.t` -> The refusal's pointer.
- [ ] `lib/docs/verbs/plan.md` -> The refusal's line names `aapp issue abort <num>`.
- [ ] `lib/AAPP/Runner/Help.pm` -> The `issue log` example.
- [ ] `CHEATSHEET.md` -> The forms.
- [ ] `docs/reference/02-cli-commands-and-verbs.md` -> The issue and offline forms.
- [ ] `docs/reference/01-lifecycle-state-machine.md` -> `issue abort` by state.
- [ ] `docs/reference/03-configuration-matrix.md` -> `aapp.issueTypes`.
- [ ] `docs/reference/06-plugin-protocol.md` -> The `do` line `issue abort`.
- [ ] `docs/reference/07-issue-protocol.md` -> `issue.abort` and `issue.fix-abort` from one `abort`; the type.
- [ ] `docs/reference/08-output-json.md` -> The issue commands' documents.
- [ ] `docs/reference/13-planning-health-engine.md` -> The type warning; hints naming issue commands.
- [ ] `docs/reference/14-agent-skills-and-slash-commands.md` -> `aapp-fix` and the skills naming `log` and `hotfix`.
- [ ] `docs/concepts/03-two-lane-governance.md` -> Issue lane commands.
- [ ] `docs/guides/01-troubleshooting.md` -> Issue commands in the fixes.
- [ ] `docs/recipes/getting-started/solo-developer-workflow.md` -> `issue log`, `issue fix`.
- [ ] `docs/recipes/plugins-and-hooks/03-github-issues-tracker-plugin.md` -> `do` lines.
- [ ] `docs/recipes/workflows/emergency-hotfixes.md` -> `issue hotfix`, `issue abort`.
- [ ] `docs/recipes/workflows/refining-a-plan-to-freeze.md` -> `issue log`.
- [ ] `MANUAL.md` -> The issue commands.
- [x] `lib/AAPP/Runner/Issue/Hotfix.pm` -> R17 (by P-153)
- [x] `docs/reference/06-plugin-protocol.md` -> R20 (by P-153)
- [x] `lib/AAPP/Runner/Issue/Abort.pm` -> R34 (by P-214)

### 🧪 Required Test Files
> Test files that must prove this plan's failure cases. Frozen with the blast radius.
- `t/verb/issue.t`
- `t/verb/offline.t`
- `t/core/adoption.t`
- `t/core/event_telemetry.t`
- `t/verb/plan_restore.t`
- `t/verb/plan/abort.t`

### 🛑 Out of Bounds (Do Not Touch)
- [ ] `lib/AAPP/Hooks/WriteGuard.pm` -> Unchanged.
- [ ] `templates/` -> The shared texts are the final member's (Task 3.3).

### Amendments
- R17 2026-11-26 · `lib/AAPP/Runner/Issue/Hotfix.pm` · plan draft returns a result (P-153 §2.9): hotfix's plan draft renders it and takes its return number (by P-153, landed `3e560551`)
- R20 2026-11-26 · `docs/reference/06-plugin-protocol.md` · plan-status leaves (P-153 Task 3.3a): the plugin protocol's list of read-only verbs names plan status (by P-153, landed `3e560551`)
- R34 2026-11-27 · `lib/AAPP/Runner/Issue/Abort.pm` · plan abort returns a result (P-214): the in-process caller reads its rc (by P-214, landed `5513cda5`)

---

## ❓ 5. Open Questions (Optional / Gate)
*(None — design is fully specified)*

---

## 📦 6. Change Log & Refinement History
* **2026-11-27:** Plan frozen and activated into ⚡ In Development via freeze-start.
* **2026-11-27:** One severity and type check, `issue_fields` in `AAPP::Issue`, for `issue log`, `pickup draft` and `Health`: severity through `allow_list` in the kit's letters, type through `snake_word` then `allow_list`; `Pickup/Draft.pm` joins the targets; an open fix's `abort` takes `force` only.
* **2026-11-25:** Test inventory: the tests sandboxes declare `aapp.issueTypes`; the `log`, `hotfix`, `fix … file`, `fix … abort` callers altered by file and named; `test_abort_drops_mini_plan` altered to abort by state; `plan abort`'s mini plan refusal and the `aapp help` example name the new forms (`Plan/Abort.pm`, `Help.pm`, `plan_restore.t`, `event_telemetry.t`, `E6.pm` join the targets); the tests kept green named per task.
* **2026-11-24:** Aligned with P-204 §2: every issue command and `offline`, one task each, through `args_read` and the result renderer; severity and type positional through `snake_word`, the type list in `aapp.issueTypes`, uppercase, `Health` warns only, the adoption item; `fix` and `abort` take `reason "<text>"`; the shared texts go to the final member.
* **2026-11-23:** The user documentation its change touches is this plan's own work: the pages join the Target Files, with a task (P-204 §2).
* **2026-11-23:** Cut from P-156 (Argument Order) for group P-204; command forms agreed in chat; the test inventory follows at refine, once the members before it have landed.
