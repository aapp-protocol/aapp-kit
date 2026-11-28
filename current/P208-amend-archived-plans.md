# 🗺️ Plan P-208: Amend Archived Plans
* **Created:** 2026-11-23 | **Last Refined:** 2026-11-23
* **Target Issue / Milestone:** none
* **Plan ID:** P-208
* **Changelog:** Added: aapp amend archived, a small correction to an archived plan, landed on the development branch and recorded in that plan
* **Commit Mode:** microcommits
* **Changelog Mode:** plan
* **Status:** ⚡ In Development
* **Base:** `1648df3e` (feature/cli-grammar-standardization)
* **Worktree:** .workspace/P208 (plan/P208-amend-archived-plans)
* **Group:** P-204
* **Commits:** `0f047911`, `ff655b57`, `56c66aee`, `700e702a`, `648e0e2f`, `3a5fd377`, `15cac2ab`, `e50bbcad`, `040ec9a3`, `bb143d0c`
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
A plan in `done/` or `release/*/plans/` is finished: nothing reopens it. When its shipped work needs a small correction (a path in the wrong place, a leftover the plan should have removed), the kit has no place for it: an issue row records an observed defect, and a new plan is too much for a correction of a decision already made. The correction belongs to the plan whose work it corrects, and its history should show it.

**Goal:** `aapp amend archived <pid> …`, an action of P-205's `aapp amend`: a request against an archived plan, approved as any request, worked in an amendment mini plan cut from the development branch, landed as one amendment commit, and recorded in the archived plan with the landed hash. Small corrections only: a change that meets a promotion criterion (new modules, a design change, a refactor) is a new plan.

---

## 2. Technical Blueprint

### 2.1 Command line
In the help notation of P-204 §2:
```text
aapp amend archived <pid> file <path> [ file <path> ]... "<reason>"
```
Then P-205's actions on the archived plan, by C number: `approve <pid> <n>`, `refuse <pid> <n> "<reason>"`, `withdraw <pid> <n> "<reason>"`, `status <pid>`; and the amendment commit in the correction's mini plan (`aapp commit "<msg>" amendment <n>` at this plan's turn; P-211 later moves the message last, hints included). A C number is `1`, `C1` or `c1`, as P-205 takes `73`, `R73` or `r73`; on an archived plan a number always means its C line. The form is read by P-205's `AAPP::Doc::Plan::ledger_number` with series `C` (`my @correction_numbers = AAPP::Doc::Plan::ledger_number($arg, 'C')`), one implementation for both series (P-156 §2.1). The `archived` action is built on P-156 (P-204 §2): its spec in `Amend.pm`'s, `args_read`, and its result (`data`: the archived plan, the C number, its files and state); `approve`, `refuse`, `withdraw` and `status` already read through it (P-205) and return the C line in their results. Run from a plan in development's own checkout (that plan is the requester, `AAPP::Plan::owner_check`) or ad hoc from the main checkout (requester `—`).

### 2.2 The correction line, `C<n>`, the one record
- `<pid>` is found by `AAPP::Plan::archived_file` (P-205): `done/`, then `release/*/plans/`; a file-name lookup, no archive scan. A plan in `current/` is refused, naming `aapp amend request`; an unknown id is refused.
- `AAPP::State::ledger_file` gives an archived plan its own file as its ledger (P-204's `## Architecture & Codemap`): today an archived member of a group gets its group's file in `current/` (or `undef` once the group is archived); a plan file in `done/` or `release/*/plans/` now returns itself, whatever its `* **Group:**` says. Plans in `current/` resolve as before.
- Corrections are their own series in the archived plan's `### Amendments`, beside the R lines (group numbers, kept as history), the `D<k>` and `DEV-<n>` lines: `ledger_next($file, 'C')` counts the C lines of that one file, under the lock `amend/<pid>`.
- The line, written in the archived file and changed there only; it is the whole record (no landing line, no Target Files line):
  ```
  - **C1** 2026-11-23 · P-210 · files 3 · `lib/AAPP/Paths.pm`, `t/core/paths.t`, `ARCHITECTURE.md` · <reason> — requested
  ```
  The fields: date · requester (`P-<n>` or `—`) · `files <N>` · exactly N backticked paths, `, `-separated · the reason; the state after the last ` — `: `requested`, `approved`, `committed`, `landed `<sha>``, `refused · <reason>`, `withdrawn · <reason>`. A count that does not match the paths fails the parse: the line is reported, never misread.
- `AAPP::Doc::Plan::correction_parse` / `correction_render` are the one parser and renderer; R lines and their readers are untouched (a request stays one file, P-205).

### 2.3 The live pointer: the Plans Queue
- An open correction has one line in `.plans/plans_road_map.md`, in a level-2 section of its own, `## 🔧 Corrections`, outside `## 📋 Queued`: `AAPP::Plan::queue_entries` reads only the Queued section, and `queue_set` rewrites it up to the next `## ` heading, so a correction line is never read as a queued plan nor dropped by a reorder. The line: `` - `P-152` C1 · by `P-210` ``. It holds no state: the C line does.
- `AAPP::Plan::corrections` (each: `plan_id`, `correction`, `by`) and `AAPP::Plan::correction_set` (rewrites the section only) are the section's one reader and writer, beside `queue_entries` / `queue_set`: `Amend.pm`, `Commit.pm` and `Status.pm` use only them, so the section can later move to a file of its own in that module alone.
- The section is added at the end of the file by the first correction when the queue lacks it (the seed is copied once and never synced). The seed `templates/seeds/plans_road_map.md` and its role note are the final member's (P-204 §2): this plan gives it the clean-up task (the `## 🔧 Corrections` section and the note). The note says the section's lines are written by `aapp amend archived` and its follow-ups, carry no order and are no person's queueing.
- Written in the commit that writes the C line, removed in the commit that closes it (landed, refused, withdrawn). Lines move by verbs only, as the queue's rule says.
- `aapp status` reads it, never the archive, and reads the whole file through these readers only: the plan order through `queue_entries`, the corrections through `corrections`; its own pattern over every line of the file goes, so a correction line never raises "Queued plan P-<n> is not in .plans/current/". A line with an open mini plan in `current/` is in work, one without waits for approval (`aapp amend approve <pid> <n>`). Its result gains `corrections` (`plan_id`, `correction`, `by`, `in_work`), a top-level field of `aapp status json`. `status` is moved to the result by the core member (step 4), before this plan.

### 2.4 Approve, work, land
- `approve <pid> <n>` passes the governance gate as any approval, sets the C line `approved` and opens the amendment mini plan `amend-P<n>-C<k>` with its worktree on a branch cut from the development branch (`AAPP::State::dev_branch`); its Target Files are the correction's paths, so claims and the write guard see them only from approval on.
- The mini plan's names: `AAPP::MiniPlan::amendment($ledger_id, $record)` takes the record as the ledger writes it, `R125` or `C1` (a bare number stays `R`: `amendment('P-111', 125)` names `amend-P111-R125` as before); `mini`'s key matcher reads `P<n>-R<n>` and `P<n>-C<n>`; label `C1 (P-152)`, retry hint `aapp commit "<msg>" amendment 1`. The kind stays `amendment`; its `what` (the word in its messages and the `pre-done` payload's `type`) is `correction` for a C key, `amendment` for an R key.
- The correction is committed once, `aapp commit "<msg>" amendment <n>` (trailer `Amendment: C<n>`), and lands on the development branch through `AAPP::MiniPlan::land` under the `integrate/<branch>` lock. The landing runs the project's `pre-done` gate with `type` `correction` and the changed `files` (#286); a veto lands nothing: the C line becomes `committed` (the commit is in the mini plan, not landed) and the mini plan stays for the fix-up. The fix-up is `aapp commit amend` in the mini plan: it folds the staged fix into the one commit and runs the landing again (the `pre-done` gate, the lock, the records), for a C and an R approved `land-now` alike, the two cases with a mini plan; the hint a veto prints names it. An R landing with its requester's `done` has no mini plan: its retry is `done` again. `type` gains the value `correction` (`plan`, `group`, `fix`, `amendment`, `correction`). The kit's sample gate (`examples/hooks/test-gate.sh.sample`) reads no `type`; the project's own gate runs its review check for `plan` and `group` only and its suite for every type; neither changes. Any adopter's gate that matches `amendment` must add `correction` (the hook reference page says so).
- The changelog: the correction commit writes its own line, as a direct fix does: `aapp commit … amendment <n>` in a C mini plan adds `- <reason>, correction C<k> (`P-<n>`)` under `## [Unreleased]` / `### Fixed` and stages it with the correction's paths (`CHANGELOG.md` is the one file allowed beside them). The archived plan's own entry stays in its release, untouched. The tag at the end is the plan's, so `aapp status`'s shipped list reads it as today. `archived` refuses a reason that would make the line longer than `aapp.changelogMaxLen`, before anything is written. The pre-commit hook needs no new path: the commit changes `CHANGELOG.md`, and the `AAPP_AMENDMENT` bypass stays for `R<n>` only, so a C commit without its line is refused.
- On landing: the C line becomes `landed `<sha>``, the queue line goes, the mini plan and worktree go; `post-amend` reports it with event `land` (§2.6).
- `refuse` and `withdraw` close the C line, remove the queue line and drop an open mini plan.
- Subjects follow P-205 §2.6 with the C number: `amend(archived): P-152 C1`, `amend(approve): P-152 C1`, `amend(refuse): P-152 C1`, `amend(withdraw): P-152 C1`; the landing is the amendment commit's own.

### 2.5 Writes into archived plans
The kit writes into a plan file in `done/` or `release/*/plans/` in two places: returning requests at a group's `done` (P-205) and this plan's C lines. P-204 §2 names both.

### 2.6 The amend payload: `record` and `record_id`
`post-amend` and the `amend` log event name the ledger line acted on by two fields, the same for every action: `record`, its kind (`request`, `decision`, `deviation`, `correction`), and `record_id`, its number as the ledger writes it (`R7`, `R7..R9` for a range approval, `D4`, `DEV-2`, `C1`). They replace `r_num` (P-205), which named R lines only and left deviations unnamed. A decision that answers a request names that request in `answers` (`R70`; `""` when none), the one extra field. `plan_id`, `ledger`, `by`, `reason`, `file` and `commit` (the plans commit of the step) stay; `file` carries a correction's paths `, `-separated. Scope: the amend payload only. The refine hooks' and `post-group`'s `r_num` (P-182, P-153) are other payloads and stay as they are.

A landing is a step of the amend lifecycle and reports through `post-amend` too, event `land`, for a C correction and for an R request's `land-now` alike: one reporter in `AAPP::Runner::Amend`, which `Commit.pm`'s landings call. Two fields are on `land` only: `branch`, where it landed (the development branch for a C, the ledger plan's parent for an R), and `landed`, the landed code commit; `commit` stays the plans commit that records it. `post-land` (P-104), whose only caller was the R landing, is removed: from `AAPP::Hook`'s catalog, `Commit.pm`, the `09-event-telemetry.md` page, the telemetry test's event list and `examples/hooks/doc-write-check.sample`.

```json
{ "command": "amend", "event": "land", "plan_id": "P-152", "ledger": "P-152",
  "record": "correction", "record_id": "C1", "by": "P-210", "reason": "<reason>",
  "file": "lib/AAPP/Paths.pm, t/core/paths.t", "branch": "develop", "landed": "5f3e9b1", "commit": "a07d4e2" }
```

### 🔄 Migration & Compatibility Strategy
- **Compatibility Mode**: `Clean Break`.
- **Fallback Inventory**: `None (Clean Break)`: a new line kind and a new queue section; R lines unchanged. The amend payload's `r_num` becomes `record` / `record_id` with no alias: it exists only on the group's feature branch (P-205) and has never been on the development branch. `post-land` goes with no alias and nothing names it: its one landing reports through `post-amend` event `land`.

---

## 🔨 3. Implementation Steps & Execution Checklist

### 🧪 Required Tests (Failure & Boundary Assertions)
> Test assertions that must fail before implementation and pass upon completion. Format: `path::test_name -> asserts <condition>`
Task 1.1, the C line:
- [x] `t/core/doc_plan.t::test_correction_line_round_trip` -> a line with `files 3` and three paths parses and renders back byte-identical: date, requester, count, paths, reason, state
- [x] `t/core/doc_plan.t::test_correction_count_mismatch_fails` -> `files 3` with two or four paths does not parse
- [x] `t/core/doc_plan.t::test_correction_states` -> `requested`, `approved`, `committed`, `landed `<sha>``, `refused · <reason>`, `withdrawn · <reason>` parse
- [x] `t/core/doc_plan.t::test_correction_backticks_in_reason` -> a backtick in the reason leaves the paths unchanged
- [x] `t/core/doc_plan.t::test_line_kinds_round_trip` -> gains a C line; the R line beside it parses as before

Task 1.2, the queue section:
- [x] `t/verb/plan/queue.t::test_queue_ignores_corrections_section` -> `queue_entries` never reads a correction line; a reorder keeps the `## 🔧 Corrections` lines
- [x] `t/verb/amend.t::test_archived_adds_queue_section_when_missing` -> a queue without `## 🔧 Corrections` gets it at the end
- [x] `t/verb/plan/queue.t::test_corrections_read_and_write` -> `corrections` returns each line's `plan_id`, `correction`, `by`; `correction_set` rewrites `## 🔧 Corrections` only, `## 📋 Queued` byte-identical

Task 2.1, `aapp amend archived`:
- [x] `t/verb/amend.t::test_archived_writes_c_line_and_queue_line` -> one commit `amend(archived): P-152 C1` writes the C line in the `done/` file and the line in `## 🔧 Corrections`
- [x] `t/verb/amend.t::test_archived_numbers_from_its_file` -> a file holding R4 and R5 landing records gets C1, then C2; R numbers are ignored
- [x] `t/verb/amend.t::test_archived_finds_released_plan` -> a plan in `release/*/plans/` is found and written there
- [x] `t/verb/amend.t::test_archived_refuses_current_plan` -> a plan in `current/`: exit 1, names `aapp amend request`
- [x] `t/verb/amend.t::test_archived_refuses_unknown_id` -> an unknown id: exit 1, nothing written
- [x] `t/verb/amend.t::test_archived_needs_file_and_reason_last` -> no `file`, no reason, or the reason before `file`: refused, nothing written
- [x] `t/verb/amend.t::test_archived_requester_dev_plan_or_ad_hoc` -> from P-210's worktree the requester is `P-210`; from the main checkout `—`
- [x] `t/verb/amend.t::test_archived_event_payload` -> `post-amend` carries event `archived`, `plan_id`, `record` `correction`, `record_id` `C1`, `file` (the paths), `by`, `reason`
- [x] `t/verb/amend.t::test_archived_ledger_is_its_own_file` -> an archived member of a group (its group in `current/`, or archived too) gets its C line in its own file, never in the group's
- [x] `t/verb/amend.t::test_archived_refuses_reason_too_long_for_changelog` -> a reason that makes the changelog line longer than `aapp.changelogMaxLen`: refused, nothing written
- [x] `t/verb/amend.t::test_payload_record_per_kind` -> `request` (`R1`), range `approve` (`R1..R3`), `decision` (`D1`, `answers` `R1`), `deviation` (`DEV-1`), and `approve`, `refuse`, `withdraw` of a correction (`C1`): `record` and `record_id` name each; no `r_num` in payload or event; `branch` and `landed` absent

Task 2.2, `aapp amend approve` on a C number:
- [x] `t/verb/amend.t::test_approve_correction_opens_mini_plan` -> the C line becomes `approved`; `amend-P152-C1` opens from the development branch, the paths its Target Files
- [x] `t/verb/amend.t::test_approve_number_forms` -> `1`, `C1` and `c1` approve the same correction
- [x] `t/core/miniplan.t::test_amendment_mini_plan_c_key` -> `amendment('P-152', 'C1')` names `amend-P152-C1`, label `C1 (P-152)`, `what` `correction`, its hint `aapp commit "<msg>" amendment 1`; `of_name` reads it back; `amendment('P-111', 125)` and `amendment('P-111', 'R125')` both name `amend-P111-R125`, `what` `amendment`

Task 2.3, `aapp amend refuse` on a C number:
- [x] `t/verb/amend.t::test_refuse_correction` -> the C line becomes `refused · <reason>`, the queue line goes, no mini plan is opened

Task 2.4, `aapp amend withdraw` on a C number:
- [x] `t/verb/amend.t::test_withdraw_correction_drops_mini_plan` -> after approval: `withdrawn · <reason>`, the queue line, mini plan and worktree go

Task 2.5, `aapp amend status` of an archived plan:
- [x] `t/verb/amend.t::test_amend_status_archived_plan` -> `amend status P-152` lists its C lines and states

Task 2.6, the amendment commit of a C mini plan:
- [x] `t/verb/amend.t::test_correction_subjects` -> `amend(approve|refuse|withdraw): P-152 C1`
- [x] `t/verb/commit.t::test_correction_commit_lands_on_dev_branch` -> `amendment 1` in the mini plan lands on the development branch; the C line becomes `landed `<sha>``, the queue line and mini plan go; no other line is added to the archived plan
- [x] `t/verb/commit.t::test_correction_commit_writes_its_changelog_line` -> the commit adds `- <reason>, correction C1 (`P-152`)` under `## [Unreleased]` / `### Fixed`; the archived plan's released entry is unchanged
- [x] `t/verb/commit.t::test_correction_commit_refuses_other_files` -> a staged file outside the correction's paths and `CHANGELOG.md` is refused
- [x] `t/verb/commit.t::test_correction_landing_vetoed_by_pre_done` -> a `pre-done` veto (payload `type` `correction`, `files`) lands nothing; the C line becomes `committed`, the mini plan stays (#286)
- [x] `t/verb/commit.t::test_vetoed_landing_retries_with_commit_amend` -> after a `pre-done` veto, a staged fix and `aapp commit amend` in the mini plan fold into the one commit and land it, for a C and for an R `land-now`: one commit on the branch, the line `landed`, the mini plan gone
- [x] `t/core/pre-commit.t::test_amendment_commit_names_r_number` -> altered: gains the case `AAPP_AMENDMENT=C1` without a `CHANGELOG.md` change, refused; the R cases as before
- [x] `t/verb/commit.t::test_correction_refused_when_file_moved` -> a path changed on the development branch meanwhile is refused
- [x] `t/verb/commit.t::test_correction_landing_reports_post_amend` -> `post-amend` event `land`: `record` `correction`, `record_id` `C1`, `branch` the development branch, `landed` the code commit, `commit` the plans commit recording it; no `post-land` hook runs
- [x] `t/verb/commit.t::test_land_now_reports_post_amend` -> an R request's `land-now`: `post-amend` event `land`, `record` `request`, `record_id` `R<n>`, `branch` the ledger plan's parent, `landed`, `commit`; no `post-land` hook runs

Task 2.7, `aapp status`:
- [x] `t/verb/status.t::test_status_lists_open_corrections` -> a queue line without a mini plan waits for approval (next action `aapp amend approve P-152 1`); with one it is in work
- [x] `t/core/output_json.t::test_json_open_corrections` -> `corrections` lists `plan_id`, `correction`, `by`, `in_work`
- [x] `t/verb/status.t::test_status_corrections_not_queued_plans` -> a correction line for an archived plan raises no "Queued plan … is not in .plans/current/" notice; a queued plan missing from `current/` still raises it; the board's order is `queue_entries`'

Order: step 6 of P-204, beside P-210, after P-217 (the `status` result).

### Phase 1: The record and the pointer
- [x] Task 1.1: `correction_parse` / `correction_render` in `AAPP::Doc::Plan`; `ledger_next(..., 'C')`; `AAPP::State` reads an archived plan's C lines and `ledger_file` returns an archived plan's own file (§2.2); the C number forms `1`, `C1`, `c1`. Tests: Required Tests, Task 1.1. Checked unchanged: `t/core/doc_plan.t::test_ledger_number_forms` (P-205; series `C` already there).
- [x] Task 1.2: The queue's `## 🔧 Corrections` section kept apart from `## 📋 Queued`; its one reader and writer, `AAPP::Plan::corrections` and `correction_set` (§2.3). Tests: Required Tests, Task 1.2. Checked unchanged: `t/verb/plan/queue.t::test_queue_refusals`, `t/verb/plan/queue.t::test_queue_seeds_places_moves_and_removes`.

### Phase 2: The commands, one task each
- [x] Task 2.1: `aapp amend archived` (§2.1): spec, `args_read`, result; requester, refusals (the changelog line's length included), the C line and the queue line in one commit `amend(archived): P-<n> C<k>`, `post-amend` with event `archived`; the amend payload's `record`, `record_id` and `answers` for every action, `r_num` gone (§2.6). Tests: Required Tests, Task 2.1. Altered: `t/verb/amend.t::test_subjects_and_event` (`record`, `record_id` in place of `r_num`) and the payload checks of the request and refuse tests at its side. Checked unchanged: `t/verb/amend.t::test_amend_refusals` and the other R tests P-205 moved into `t/verb/amend.t`; the refine and `post-group` payloads' `r_num` (`t/core/event_telemetry.t::test_refine_payload_shape`, `t/verb/group.t::test_add_payload`, `t/verb/group.t::test_strict_add_reports_r_num`).
- [x] Task 2.2: `aapp amend approve` on a C number: the mini plan from the development branch; `MiniPlan::amendment` takes the record, `mini` reads the C key, `what` `correction` (§2.4). Tests: Required Tests, Task 2.2. Checked unchanged: `t/core/miniplan.t::test_names_per_kind` (the R key still names `amend-P111-R125`), `test_matcher_knows_mini_plans_only`, `test_two_kinds_open_at_once`, `test_open_plan_writes_and_binds`, `test_discard_drops_worktree_branch_and_file`; `t/verb/amend.t::test_amend_land_now_worktree_and_lease`, `t/verb/amend.t::test_approve_by_member_or_group_id`.
- [x] Task 2.3: `aapp amend refuse` on a C number. Tests: Required Tests, Task 2.3.
- [x] Task 2.4: `aapp amend withdraw` on a C number. Tests: Required Tests, Task 2.4. Checked unchanged: `t/verb/amend.t::test_amend_withdraw_requests`.
- [x] Task 2.5: `aapp amend status` of an archived plan. Tests: Required Tests, Task 2.5. Checked unchanged: `t/verb/amend.t::test_status_any_plan_any_status`.
- [x] Task 2.6: The amendment commit of a C mini plan (`aapp commit … amendment <n>`): its own changelog line (§2.4), landing through the `pre-done` gate with `type` `correction` (#286), the C line `landed`, the queue line removed; after a veto the C line `committed`, and `aapp commit amend` in the mini plan folds the fix in and lands again, for a C and an R `land-now` (§2.4). Both landings, C and an R request's `land-now`, report through `post-amend` event `land` with `branch` and `landed`; `post-land` is removed from `AAPP::Hook`'s catalog, `Commit.pm`, `examples/hooks/doc-write-check.sample` and the event list of `t/core/event_telemetry.t` (§2.6). `PreCommit.pm` is not changed: its `R<n>` bypass already refuses a C commit without its line, which the altered pre-commit test proves. Tests: Required Tests, Task 2.6. Checked unchanged, an R request's commit as before: `t/verb/commit.t::test_amend_commit_for_itself`, `test_amend_commit_takes_its_file_once`, `test_amend_land_now_lands_through_its_mini_plan`, `test_amend_group_done_refuses_open_requests`, `test_land_now_runs_pre_done_gate` (`type` `amendment`).
- [x] Task 2.7: `aapp status`: the `## 🔧 Corrections` lines and their state; `corrections` in its result; the plans order read through `queue_entries` in place of its own pattern (§2.3). Tests: Required Tests, Task 2.7. Checked unchanged: `t/verb/status.t::test_status_shows_requests_waiting_for_approval`; `t/core/output_json.t::test_fields_match_reference` (the 08 page gains `corrections` with the key).

### Phase 3: Contracts and documentation
- [x] Task 3.1: Contract lines for every new or altered test (`lib/docs/core/doc_plan.md`, `lib/docs/core/miniplan.md` with the C row of its kinds table, `lib/docs/core/output_json.md`, `lib/docs/core/pre-commit.md`, `lib/docs/verbs/amend.md` with the payload's `record` / `record_id` / `answers`, `commit.md`, `status.md`, `plan.md`), each form in the help notation.
- [x] Task 3.2: `CHEATSHEET.md` and the user pages this plan's change touches (P-204 §2): `docs/reference/02-cli-commands-and-verbs.md`, `docs/reference/04-plugin-and-hook-engine.md` (`pre-done`'s `type` `correction`), `docs/reference/08-output-json.md`, `docs/reference/09-event-telemetry.md` (the amend payload's fields, event `land`, the `post-land` section removed), `docs/reference/16-group-amendments.md`, `MANUAL.md`: the action, C lines, the correction's changelog line, the small-correction rule; each re-checked against the code at refine.
- [x] Task 3.3: The final member of P-204 gets the clean-up task for `templates/seeds/plans_road_map.md`: the `## 🔧 Corrections` section and the queue's role note.
- [x] Task 3.4: Nothing in `ARCHITECTURE.md` or `.agents/CODEMAP.md`: P-204's `## Architecture & Codemap` holds the action and the second writer into archived plans.

### Phase 4: Verification
- [x] Task 4.1: Full suite (`aapp test strict quiet`); log every finding outside the Target Files as an issue (`aapp issue log`).
---

## 💥 4. Blast Radius & System Boundaries

### 📂 Target Files (Modifications & Additions)
> **Rule for Execution Agent:** You are strictly forbidden from modifying any files outside of this explicit list without prior human approval.
>
> **Authoring rule:** the **first** `backticked path` on a line is the target. Everything after it is prose.
- [ ] `lib/AAPP/Runner/Amend.pm` -> The `archived` action; approve, refuse and withdraw on C numbers.
- [ ] `lib/AAPP/Doc/Plan.pm` -> `correction_parse`, `correction_render`.
- [ ] `lib/docs/core/doc_plan.md` -> Their contract lines.
- [ ] `t/core/doc_plan.t` -> The C line: round trip, the count check.
- [ ] `lib/AAPP/State.pm` -> An archived plan's C lines; the queue's correction lines.
- [ ] `lib/AAPP/Plan.pm` -> `ledger_next` for C; C line writes in an archived plan file; the queue line.
- [ ] `lib/AAPP/MiniPlan.pm` -> The amendment mini plan of an archived plan, cut from the development branch.
- [ ] `lib/AAPP/Runner/Commit.pm` -> The amendment commit of an archived plan: landing, record, changelog entry.
- [ ] `lib/AAPP/Runner/Status.pm` -> The queue's correction lines and their state.
- [ ] `lib/docs/verbs/amend.md` -> The action and its contract lines.
- [ ] `lib/docs/verbs/commit.md` -> The amendment commit of an archived plan.
- [ ] `lib/docs/verbs/status.md` -> The correction lines.
- [ ] `t/verb/amend.t` -> The action, its refusals, approve, refuse, withdraw.
- [ ] `t/verb/commit.t` -> Landing and record in the archived plan.
- [ ] `t/verb/status.t` -> The correction lines.
- [ ] `t/core/miniplan.t` -> The C key.
- [ ] `lib/docs/core/miniplan.md` -> Its contract line.
- [ ] `t/verb/plan/queue.t` -> The queue keeps its section apart.
- [ ] `lib/docs/verbs/plan.md` -> The queue test's contract line.
- [ ] `t/core/output_json.t` -> The `corrections` key.
- [ ] `lib/docs/core/output_json.md` -> Its contract line.
- [ ] `docs/reference/08-output-json.md` -> The `corrections` key.
- [ ] `CHEATSHEET.md` -> The action.
- [ ] `docs/reference/16-group-amendments.md` -> The action and the small-correction rule.
- [ ] `docs/reference/02-cli-commands-and-verbs.md` -> `aapp amend archived`.
- [ ] `docs/reference/09-event-telemetry.md` -> `post-amend` with event `archived`.
- [ ] `MANUAL.md` -> Corrections to archived plans.
- [ ] `t/core/pre-commit.t` -> The C case of the amendment changelog test.
- [ ] `lib/docs/core/pre-commit.md` -> Its contract line.
- [ ] `docs/reference/04-plugin-and-hook-engine.md` -> `pre-done`'s `type` `correction`.
- [ ] `lib/AAPP/Hook.pm` -> `post-land` leaves the hook catalog.
- [ ] `t/core/event_telemetry.t` -> `post-land` leaves the sample logger's event list.
- [ ] `examples/hooks/doc-write-check.sample` -> `post-land` leaves its event loop.
- [x] `lib/AAPP/MiniPlan.pm` -> R37 (by P-210)
- [x] `lib/docs/core/miniplan.md` -> R38 (by P-210)

### 🧪 Required Test Files
> Test files that must prove this plan's failure cases. Frozen with the blast radius.
- [ ] `t/core/doc_plan.t` -> The C line.
- [ ] `t/core/miniplan.t` -> The C key.
- [ ] `t/verb/amend.t` -> The action and its follow-ups.
- [ ] `t/verb/commit.t` -> The landing.
- [ ] `t/verb/status.t` -> Open corrections in status.
- [ ] `t/core/output_json.t` -> The `corrections` key.
- [ ] `t/verb/plan/queue.t` -> The queue keeps its section apart.
- [ ] `t/core/pre-commit.t` -> A C amendment commit without its changelog line.

### 🛑 Out of Bounds (Do Not Touch)
- [ ] `lib/AAPP/Hooks/WriteGuard.pm` -> The mini plan's Target File already lets the correction through.
- [ ] `lib/AAPP/Hooks/PreCommit.pm` -> Its `R<n>` bypass already refuses a C commit without its changelog line.
- [ ] `templates/` -> The seed is the final member's (Task 3.3).

### Amendments
- R37 2026-11-28 · `lib/AAPP/MiniPlan.pm` · P-210: the entry comment names <path>\t<why>; why leaves the kit (P-204 §2), reason replaces it (by P-210, landed `1648df3e`)
- R38 2026-11-28 · `lib/docs/core/miniplan.md` · P-210: the write_file line names <path>\t<why>; reason replaces it (by P-210, landed `1648df3e`)
- **DEV-1** 2026-11-28 · `lib/AAPP/Runner/Amend.pm` · §2.2: ledger_file stays unchanged; amend archived and its C actions take the archived file (AAPP::Plan::archived_file) as their ledger, since a member's done reads its group ledger through ledger_file on its file in done/
- **DEV-2** 2026-11-28 · `t/verb/commit.t` · §3 Task 2.6 tests: 'no post-land hook runs' is not asserted; a clean break leaves no test naming the old hook, and its removal from AAPP::Hook's catalog is the proof

---

## ❓ 5. Open Questions (Optional / Gate)
* [x] **Question 1 (Files per request):** a correction names its files with `files <N>` and the paths (§2.2); a request (R) stays one file. Decided 2026-11-23.

---

## 📦 6. Change Log & Refinement History
* **2026-11-28:** Plan frozen and activated into ⚡ In Development via freeze-start.
* **2026-11-28:** A vetoed landing: the C line `committed`; `aapp commit amend` in the mini plan folds the fix in and lands again, for a C and an R `land-now`.
* **2026-11-28:** `status` reads the queue through `queue_entries`; `corrections` / `correction_set` own the Corrections section; landings (C and R `land-now`) report through `post-amend` event `land` with `branch` and `landed`, `post-land` removed; `Hook.pm`, the telemetry test and the doc-write sample join the Target Files.
* **2026-11-28:** Pre-freeze audit against the feature branch: a correction writes its own changelog line (`<reason>, correction C<k> (P-<n>)`, `### Fixed`); `pre-done` `type` `correction`; the amend payload names its line by `record` / `record_id` (`answers` for a decision), `r_num` gone (§2.6); `ledger_file` returns an archived plan's own file; `MiniPlan::amendment` takes the record; the pre-commit test gains the C case; `04-plugin-and-hook-engine.md`, `t/core/pre-commit.t` and its contract join the Target Files.
* **2026-11-25:** Test inventory: Required Tests grouped by task; each task names the R-request, mini plan, queue and status tests it keeps green.
* **2026-11-24:** `reason` replaces `why`: the placeholders, the C line's field and state, the payload field, two test names.
* **2026-11-24:** §2.1: P-205's `AAPP::Doc::Plan::ledger_number`, series `C`, reads the C forms.
* **2026-11-24:** Aligned with P-204 §2: `amend archived` built on P-156's reader and result, the help notation; one task per command with its tests; `status`'s `corrections` in its result; the queue seed goes to the final member.
* **2026-11-23:** The user documentation its change touches is this plan's own work: the pages join the Target Files, with a task (P-204 §2).
* **2026-11-23:** Failure tests declared (29 in 7 files); `status json` gains `corrections`; the mini plan, queue and JSON tests and their contracts join the Target Files.
* **2026-11-23:** Corrections are `C<n>` lines in the archived plan, one record, `files <N>` with their paths; the Plans Queue's `## 🔧 Corrections` (outside `## 📋 Queued`) is the live pointer; C numbers as `1`, `C1`, `c1`; subjects per P-205; the mini plan at approval; landing through the `pre-done` gate (#286); requester a plan in development or `—`.
* **2026-11-23:** Drafted from the chat on corrections to archived plans: `aapp amend archived`, a mini plan from the development branch, the record in the archived plan; a member of P-204 after P-205.
