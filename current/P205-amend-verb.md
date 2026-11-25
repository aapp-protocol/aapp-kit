# 🗺️ Plan P-205: Amend Verb
* **Created:** 2026-11-22 | **Last Refined:** 2026-11-25
* **Target Issue / Milestone:** none
* **Plan ID:** P-205
* **Changelog:** Changed: one `aapp amend` verb for every plan's amendments, its ledger found from the plan named; a request belongs to the plan that makes it; requests return to their plans at a group's done
* **Commit Mode:** microcommits
* **Changelog Mode:** plan
* **Status:** ⚡ In Development
* **Also Closes:** #276
* **Base:** `37e10df4` (feature/cli-grammar-standardization)
* **Worktree:** .workspace/P205 (plan/P205-amend-verb)
* **Group:** P-204
* **Commits:** `da04520a`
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
Amendments are made today through `aapp plan amend`, in two scopes: `aapp plan amend <plan-id> …` for a plan in no group and `aapp plan amend group <group-id> …` for a group's ledger, where a member names the group, not itself, and `for <owner-id>` names whose change a request is. The caller has to know which ledger an entry belongs to, and a request can be filed under a plan that did not make it.

**Goal:** one verb, `aapp amend <action> <pid> …`, for every plan (P-204 §2). `<pid>` is the plan you work on; the kit finds the ledger from that plan. A request belongs to the plan that makes it: `for` and the `group` scope token leave the kit. At a group's `done` the file requests return to the plans that made them, so a plan's file holds its own history.

---

## 2. Technical Blueprint

### 2.1 Command line
The grammar, the help notation and the texts of P-204 §2: each action declares its spec, reads its arguments through `AAPP::Util::args_read` and returns its result (`{ rc, message, data, notices }`) to the renderer (P-156).
```text
aapp amend request   <pid> file <path> [ land-now ] "<reason>"
aapp amend request   <pid> heading "<heading>" "<reason>"
aapp amend approve   <pid> <n> [ <n> ]... [ land-now ]
aapp amend refuse    <pid> <n> "<reason>"
aapp amend withdraw  <pid> <n> "<reason>"
aapp amend decision  <pid> <n> "<reason>"
aapp amend decision  <pid> heading "<heading>" "<reason>"    # aapp.amendmentApprovalRequired false
aapp amend deviation <pid> [ file <path> ] "<reason>"
aapp amend status    <pid> [ json ]
```
A request number `<n>` is `73`, `R73`, `r73`, a range `73..75`, or `all`, as today. Its form is read by one silent function in the module that parses ledger lines, `AAPP::Doc::Plan::ledger_number($given, $series)`, split out of `_numbered`: series `R` here, `C` for P-208's corrections, one implementation for both. A call site names its intent (`my @request_numbers = AAPP::Doc::Plan::ledger_number($arg, 'R')`), and a spec's target check calls it (`sub { AAPP::Doc::Plan::ledger_number( $_[0], 'R' ) }`, P-156 §2.1); `_numbered` keeps the lookup of the requests the numbers name.

### 2.2 The ledger follows the plan named
`AAPP::State::ledger_file($plan_file)` is the one resolver, reused as it is: a group plan (`is_group_plan`, by its title) keeps its own `## 📋 Amendments Ledger`; a plan whose header names a group (`plan_field($file, 'Group')`) uses its group's; any other plan its own `### Amendments`. A member id and its group id therefore name the same ledger. A `deviation` is the exception: it departs from its plan's own §2, so it is always written to that plan's `### Amendments`, never to a group ledger. A plan whose group is not in `current/` is refused, naming the group.

### 2.3 Who acts
- **`request`, `deviation`:** `<pid>` is the requester, from its own checkout (`AAPP::Plan::owner_check`), in development. `heading` is refused for a plan in no group: heading requests are the only requests against a group plan, and they change its `## Architecture & Codemap` sections.
- **`approve`, `refuse`:** any plan whose ledger holds R<n>, member or group; a person's or managing agent's step, through the governance gate as today.
- **`withdraw`:** the requester, from its own checkout; a request whose requester is archived, by an approver through the governance gate (P-177, unchanged).
- **`decision`:** from a checkout bound to a plan of the group, as today.
- **`status`:** any plan, in any status.
- **`land-now`:** lands on the ledger plan's branch: a group ledger's `* **Feature Branch:**`, otherwise the parent in the plan's Base (`_parent` reads `ledger_file`, no scope).

### 2.4 A request belongs to the plan that makes it
- The owner is the requester. `for <owner-id>` leaves `request`; the request line loses its `· for P-<n>` part (`AAPP::Doc::Plan` request render and parse); the two refusals that asked for `for` go. A file that a plan outside the group in development declares is still refused.
- Every reader of a request's owner reads its requester: `AAPP::Runner::Commit` (an amendment commit carries the requester's changelog entry; a landing records in the requester's plan), `AAPP::Plan::close_requests` (records in the requester at its `done`), the amendment mini plan's head (`by <requester>`), `status`.
- `AAPP_AMENDMENT_OWNER` (set by the amendment commit for the pre-commit changelog check) becomes `AAPP_AMENDMENT`, holding `R<n>`.

### 2.5 Requests return to their plans at a group's done
- `AAPP::Runner::Amend::return_requests($group_file)`, called by the group's `done` once every member is archived and before the group is archived; its writes ride in the group's archive commit.
- Each file request line leaves the group's `### Scope Requests`. A landed request is already recorded in its plan (`AAPP::Plan::record_in_owner`, at landing); any other closed request (refused, withdrawn, unused) is appended to its requester's `### Amendments`, as its line reads.
- The requester's file is found in `done/` or `release/*/plans/` by one resolver, `AAPP::Plan::archived_file($id)`; `record_in_owner`'s callers reuse it for an archived requester. This is the one kit write into a plan file in `done/` or `release/*/plans/`.
- Heading requests, decisions and the `new member` lines (`AAPP::Plan::join_record`: requester the group, no file) stay on the group plan.

### 2.6 Commit subjects, hook and event
- Subjects `amend(<action>): <ledger-id> …` (P-204 §2): `amend(request): P-204 R7 from P-205`, `amend(approve): P-204 R7..R9 land-now`, `amend(refuse): P-204 R7`, `amend(withdraw): P-204 R7`, `amend(decision): P-204 D3 (R7)`, `amend(deviation): P-205 DEV-2`. They replace `plan(amend): …`.
- `post-amend` and the log event: command `amend`, event the action; payload `plan_id` (the plan named), `ledger` (the ledger's plan), `r_num`, `by` (the requester, or the approver), `reason`, `file`. `scope`, `subaction`, `target_id`, `owner` and `why` leave.

### 2.7 Module and catalog
`lib/AAPP/Runner/Amend.pm` is `AAPP::Runner::Plan::Amend` moved, one module; `amend` leaves `AAPP::Runner::Plan`'s words; `lib/verbs.tsv` gains the `amend` row and contract `lib/docs/verbs/amend.md`. The ledger lock stays `amend/<ledger plan>`.

### 2.8 Current groups
Every group plan in `.plans/current/` is brought to the new form once: its request lines lose `· for P-<n>`, by `aapp plan commit`; a group in development is edited by the session that owns it. Archived groups stay as they are.

### 🔄 Migration & Compatibility Strategy
- **Compatibility Mode**: `Clean Break`
- **Fallback Inventory**: `None (Clean Break)` — `aapp plan amend`, its `group <id>` scope, `for <owner-id>` and the `· for P-<n>` line part leave the kit; nothing detects or names them.

---

## 🔨 3. Implementation Steps & Execution Checklist
Order: step 2 of P-204, after P-156, beside P-213; before P-153 (it takes the ledger words P-153 drops; both change group `done`). `ARCHITECTURE.md` and `.agents/CODEMAP.md` changes are written in P-204's `## Architecture & Codemap`.

### 🧪 Required Tests (Failure & Boundary Assertions)
> Test assertions that must fail before implementation and pass upon completion. Format: `path::test_name -> asserts <condition>`
- [x] `t/verb/amend.t::test_amend_refusals` -> moved from `t/verb/plan/amend.t`, new call forms: the refusals list gains this plan's refusals and loses `group P-1 status`
- [x] `t/verb/amend.t::test_amend_deviation_and_solo_requests` -> moved, new call forms: a lone plan's deviation and requests
- [x] `t/verb/amend.t::test_amend_group_requests_decisions_and_waits_for` -> moved: requests through the member id (`P-2`), not `group P-10`; approvals, decisions and waits as before
- [x] `t/verb/amend.t::test_amend_decision_stamps_its_section` -> moved, new call forms
- [x] `t/verb/amend.t::test_amend_withdraw_requests` -> moved, new call forms
- [x] `t/verb/amend.t::test_amend_request_refuses_second_open_request` -> moved, new call forms
- [x] `t/verb/amend.t::test_amend_request_refuses_out_of_bounds_file` -> moved, new call forms
- [x] `t/verb/amend.t::test_amend_unchanged_decision_names_withdraw` -> moved, new call forms
- [x] `t/verb/amend.t::test_amend_land_now_worktree_and_lease` -> moved, new call forms
- [x] `t/verb/amend.t::test_amend_is_its_own_verb` -> `aapp amend` runs; `aapp plan amend` is refused as an unknown word; `aapp help amend` is known
- [x] `t/verb/amend.t::test_member_and_group_id_name_one_ledger` -> a request through `P-2` lands in P-10's ledger; `status` answers the same through either id
- [x] `t/verb/amend.t::test_lone_plan_uses_own_amendments` -> a plan in no group writes its own `### Amendments`
- [x] `t/verb/amend.t::test_group_not_in_current_refused` -> a member whose group is not in `current/` is refused, the group named
- [x] `t/verb/amend.t::test_deviation_stays_in_own_amendments` -> a member's deviation goes to its own `### Amendments`, never the group ledger
- [x] `t/verb/amend.t::test_heading_refused_for_lone_plan` -> a heading request from a plan in no group is refused
- [x] `t/verb/amend.t::test_requester_is_the_plan_named` -> the request line names the pid as requester and carries no `· for`
- [x] `t/verb/amend.t::test_request_from_another_checkout_refused` -> a request outside the requester's own checkout is refused
- [x] `t/verb/amend.t::test_for_and_group_tokens_refused` -> `for P-<n>` and the `group` token are unknown words: exit 1, nothing written
- [x] `t/verb/amend.t::test_free_text_last` -> the reason before `file` is refused
- [x] `t/verb/amend.t::test_approve_by_member_or_group_id` -> approve through a member id and through the group id act on the same ledger
- [x] `t/verb/amend.t::test_status_any_plan_any_status` -> `status` answers for a plan in any status
- [x] `t/verb/amend.t::test_number_forms` -> `73`, `R73` and `r73` act on the same request
- [x] `t/verb/amend.t::test_land_now_branch_from_ledger_plan` -> `land-now` on a group ledger lands on its feature branch; on a lone plan, on its Base's parent
- [x] `t/verb/amend.t::test_subjects_and_event` -> subjects `amend(<action>): <ledger-id> …`; `post-amend` and the log event carry `plan_id`, `ledger`, `r_num`, `by`, `reason`, `file`, and no `scope`, `subaction`, `target_id`, `owner` or `why`
- [x] `t/verb/commit.t::test_amend_commit_for_itself` -> new call forms
- [x] `t/verb/commit.t::test_amend_commit_takes_its_file_once` -> new call forms
- [x] `t/verb/commit.t::test_amend_land_now_lands_through_its_mini_plan` -> new call forms
- [x] `t/verb/commit.t::test_amend_group_done_refuses_open_requests` -> new call forms
- [x] `t/verb/plan/done.t::test_done_closes_the_requests` -> new call forms
- [x] `t/verb/plan/done.t::test_done_records_own_amendment_in_the_squash` -> new call forms
- [x] `t/verb/plan/done.t::test_group_done_returns_requests` -> landed lines leave the group; refused, withdrawn and unused ones are appended to the requester's `### Amendments`; heading requests, decisions and `new member` lines stay
- [x] `t/verb/plan/done.t::test_return_finds_released_requester` -> a requester in `release/*/plans/` receives its lines
- [x] `t/verb/plan/done.t::test_return_rides_in_archive_commit` -> the returned lines are in the group's one archive commit
- [x] `t/verb/plan/done.t::test_archived_file_order` -> `archived_file` looks in `done/`, then `release/*/plans/`; an unknown id is undef
- [x] `t/verb/status.t::test_status_shows_requests_waiting_for_approval` -> the hints name `aapp amend status <id>` and `aapp amend approve <pid> <n>`
- [x] `t/core/doc_plan.t::test_line_kinds_round_trip` -> the request line round-trips without `· for P-111`
- [x] `t/core/doc_plan.t::test_ledger_number_forms` -> `73`, `R73`, `r73`, `73..75`, `all` for series `R`; `1`, `C1`, `c1` for `C`; anything else refused, nothing printed; a direct call on text, no repository
- [x] `t/core/doc_plan.t::test_request_line_has_no_owner_part` -> `· for P-111` in a line is read as part of the summary; the request has no owner key
- [x] `t/core/pre-commit.t::test_amendment_commit_names_r_number` -> `AAPP_AMENDMENT` holds `R<n>`; the changelog check reads the requester's entry
- [x] `t/core/hooks.t::test_post_amend_in_catalog` -> `post-amend` is in the lifecycle events catalog; a handler for it registers
- [x] `t/core/group_docs.t::test_changed_section_refuses` -> altered: the refusal also names `aapp amend decision <group-id>`, never `aapp plan amend group`

Removed with their contract lines (a request has no owner but its requester): `t/verb/commit.t::test_amend_commit_for_another_plan_waits_for_done`, `t/verb/commit.t::test_amend_commit_for_an_archived_plan`. New call forms, no new test: `t/actions/E0.pm` (A218), `t/actions/E6.pm` (A106, A122; E6 drops `'for', $gid`).

Checked unchanged, on the actions whose calls change: `t/verb/status.t::test_status_member_rereads_group_guide` (A218); the group tests of `t/verb/plan/abort.t` on A122 (`test_abort_group_member_unlinked`, `test_abort_group_member_with_commits`, `test_abort_group_needs_confirm`, `test_abort_group_aborts_open_members`, `test_abort_group_lists_archived_members`, `test_abort_group_removes_feature_branch`, `test_abort_group_rfcs`); `t/core/test_engine.t::test_plan_words_are_files_of_the_noun`, with `amend.t` leaving `t/verb/plan/`.

### Phase 1: The verb, one task per action
Each action declares its spec, reads through `args_read` and returns its result (§2.1).
- [x] Task 1.1: The verb: move `lib/AAPP/Runner/Plan/Amend.pm` to `lib/AAPP/Runner/Amend.pm`, the ledger from `AAPP::State::ledger_file`, the §2.6 subjects, hook and event; remove `amend` from `AAPP::Runner::Plan`'s words; add the `amend` row to `lib/verbs.tsv`, tier `daily`, and its row to the CLI Reference table of `templates/seeds/AGENTS.md` (P-204 §2's exception; the rest of the seed stays P-220's); `post-amend` joins the events catalog in `lib/AAPP/Hook.pm`. Tests: `t/verb/amend.t::test_amend_is_its_own_verb`, `t/verb/amend.t::test_amend_refusals`, `t/verb/amend.t::test_for_and_group_tokens_refused`, `t/verb/amend.t::test_subjects_and_event`, `t/core/hooks.t::test_post_amend_in_catalog`. Checked unchanged: `t/core/verb_contracts.t::test_daily_verbs_in_agent_reference` (the seed names `aapp amend`).
- [x] Task 1.2: `amend request` (file and heading). Tests: `t/verb/amend.t::test_requester_is_the_plan_named`, `t/verb/amend.t::test_request_from_another_checkout_refused`, `t/verb/amend.t::test_free_text_last`, `t/verb/amend.t::test_heading_refused_for_lone_plan`, `t/verb/amend.t::test_member_and_group_id_name_one_ledger`, `t/verb/amend.t::test_lone_plan_uses_own_amendments`, `t/verb/amend.t::test_group_not_in_current_refused`, `t/verb/amend.t::test_amend_request_refuses_second_open_request`, `t/verb/amend.t::test_amend_request_refuses_out_of_bounds_file`.
- [x] Task 1.3: `amend approve`, with `land-now`; `AAPP::Doc::Plan::ledger_number` split out of `_numbered`, with `t/core/doc_plan.t::test_ledger_number_forms` (`73`, `R73`, `r73`, `73..75`, `all` for `R`; `1`, `C1`, `c1` for `C`; anything else refused, silent). Tests: `t/verb/amend.t::test_approve_by_member_or_group_id`, `t/verb/amend.t::test_number_forms`, `t/verb/amend.t::test_land_now_branch_from_ledger_plan`, `t/verb/amend.t::test_amend_land_now_worktree_and_lease`, `t/verb/amend.t::test_amend_group_requests_decisions_and_waits_for`.
- [x] Task 1.4: `amend refuse`. Tests: `t/verb/amend.t::test_amend_refusals` (its refusals), `t/verb/amend.t::test_amend_group_requests_decisions_and_waits_for` (a refused request).
- [x] Task 1.5: `amend withdraw`. Test: `t/verb/amend.t::test_amend_withdraw_requests`.
- [x] Task 1.6: `amend decision`; the drift refusals of `lib/AAPP/GroupDocs.pm` name `aapp amend decision <group-id>`. Tests: `t/verb/amend.t::test_amend_decision_stamps_its_section`, `t/verb/amend.t::test_amend_unchanged_decision_names_withdraw`, `t/core/group_docs.t::test_changed_section_refuses`.
- [x] Task 1.7: `amend deviation`. Tests: `t/verb/amend.t::test_amend_deviation_and_solo_requests`, `t/verb/amend.t::test_deviation_stays_in_own_amendments`.
- [x] Task 1.8: `amend status`, its JSON document. Test: `t/verb/amend.t::test_status_any_plan_any_status`.
- [x] Task 1.9: Owner = requester (§2.4) in `lib/AAPP/Doc/Plan.pm`, `lib/AAPP/Plan.pm` (`close_requests`, `freed_notice`'s hint), `lib/AAPP/Runner/Commit.pm` and `lib/AAPP/Hooks/PreCommit.pm` (`AAPP_AMENDMENT`). Tests: `t/core/doc_plan.t::test_line_kinds_round_trip`, `t/core/doc_plan.t::test_request_line_has_no_owner_part`, `t/core/pre-commit.t::test_amendment_commit_names_r_number`, `t/verb/commit.t::test_amend_commit_for_itself`, `t/verb/commit.t::test_amend_commit_takes_its_file_once`, `t/verb/commit.t::test_amend_land_now_lands_through_its_mini_plan`, `t/verb/commit.t::test_amend_group_done_refuses_open_requests`.
- [x] Task 1.10: `lib/AAPP/Runner/Status.pm` hints name `aapp amend status <id>` and `aapp amend approve <id> <n>`; the core member (step 4) moves `Status.pm` after it. Test: `t/verb/status.t::test_status_shows_requests_waiting_for_approval`.

### Phase 2: Requests return to their plans
- [x] Task 2.1: `AAPP::Plan::archived_file($id)` (`done/`, then `release/*/plans/`), reused by the callers of `record_in_owner`. Test: `t/verb/plan/done.t::test_archived_file_order`.
- [x] Task 2.2: `AAPP::Runner::Amend::return_requests($group_file)` (§2.5), called by the group's `done` in `lib/AAPP/Runner/Plan/Done.pm` before the archive. Tests: `t/verb/plan/done.t::test_group_done_returns_requests`, `t/verb/plan/done.t::test_return_finds_released_requester`, `t/verb/plan/done.t::test_return_rides_in_archive_commit`, `t/verb/plan/done.t::test_done_closes_the_requests`, `t/verb/plan/done.t::test_done_records_own_amendment_in_the_squash`.
- [ ] Task 2.3: Bring the group plans in `.plans/current/` to the new form (§2.8).

### Phase 3: Tests and contracts
- [x] Task 3.1: `t/verb/amend.t` from `t/verb/plan/amend.t` (deleted): both ledgers through one command, member id and group id naming one ledger, heading refused for a lone plan, no `for`, free text last, the subjects and the event payload.
- [x] Task 3.2: A group `done` returns its requests to archived members in `done/` and `release/*/plans/` and keeps heading requests (`t/verb/plan/done.t`); request lines without `for` (`t/core/doc_plan.t`); callers updated in `t/verb/commit.t`, `t/verb/status.t`, `t/actions/E0.pm`, `t/actions/E6.pm`.
- [x] Task 3.3: Contract `lib/docs/verbs/amend.md`; `lib/docs/verbs/plan.md` loses `amend`; `lib/docs/verbs/status.md` and `lib/docs/verbs/commit.md` follow, each form in the help notation; `CHEATSHEET.md` (with the `aapp commit` vs. `aapp plan commit` contrast), `templates/documents/group-template.md`; `templates/seeds/AGENTS.md` is the final member's (P-204 §2), which gets a clean-up task naming the amend commands, `land-now` and the commit contrast, as does `templates/skills/aapp-done/SKILL.md`; the always-allowed pages `MANUAL.md`, `docs/reference/16-group-amendments.md`, `docs/reference/09-event-telemetry.md`.
- [x] Task 3.4: `./aapp test strict quiet` passes.
- [x] Task 3.5: Log every finding outside the Target Files as an issue (`aapp issue log`); none stays in chat only.


### Phase 4: User documentation
- [x] Task 4.1: The user pages this plan's change touches, in its own Target Files (P-204 §2): `docs/reference/02-cli-commands-and-verbs.md`, `docs/reference/08-output-json.md`, `docs/reference/09-event-telemetry.md`, `docs/reference/14-agent-skills-and-slash-commands.md`, `docs/reference/16-group-amendments.md`, `MANUAL.md`, `docs/recipes/workflows/refining-a-plan-to-freeze.md`, `docs/guides/01-troubleshooting.md`; each re-checked against the code at refine.
---

## 💥 4. Blast Radius & System Boundaries

### 📂 Target Files (Modifications & Additions)
- [ ] `NEW FILE` -> `lib/AAPP/Runner/Amend.pm` -> The `amend` verb, moved from `Plan/Amend.pm`; `return_requests`.
- [ ] `lib/AAPP/Runner/Plan/Amend.pm` -> Deleted (moved to `Runner/Amend.pm`).
- [ ] `lib/AAPP/Runner/Plan.pm` -> `amend` leaves its words.
- [ ] `lib/verbs.tsv` -> The `amend` row.
- [ ] `templates/seeds/AGENTS.md` -> The `aapp amend` row of the CLI Reference table only.
- [ ] `NEW FILE` -> `lib/docs/verbs/amend.md` -> The `amend` contract.
- [ ] `lib/docs/verbs/plan.md` -> `amend` lines leave.
- [ ] `lib/docs/verbs/status.md` -> Hints name `aapp amend`.
- [ ] `lib/docs/verbs/commit.md` -> Amendment commit and landing record in the requester.
- [ ] `lib/AAPP/Doc/Plan.pm` -> Request line without `· for P-<n>`.
- [ ] `lib/AAPP/Plan.pm` -> `close_requests` records in the requester; `freed_notice` hint; `archived_file`.
- [ ] `lib/AAPP/Runner/Commit.pm` -> Owner reads requester; `AAPP_AMENDMENT`.
- [ ] `lib/AAPP/Hooks/PreCommit.pm` -> `AAPP_AMENDMENT` in the changelog check.
- [ ] `lib/AAPP/Runner/Status.pm` -> Hints name `aapp amend`.
- [ ] `lib/AAPP/Runner/Plan/Done.pm` -> The group's `done` calls `return_requests` before the archive.
- [ ] `NEW FILE` -> `t/verb/amend.t` -> The `amend` verb tests, moved from `t/verb/plan/amend.t`.
- [ ] `t/verb/plan/amend.t` -> Deleted (moved to `t/verb/amend.t`).
- [ ] `t/verb/plan/done.t` -> A group `done` returns its requests.
- [ ] `lib/docs/core/doc_plan.md` -> Contract lines of the request line tests.
- [ ] `t/core/pre-commit.t` -> `AAPP_AMENDMENT`.
- [ ] `lib/docs/core/pre-commit.md` -> Its contract line.
- [ ] `lib/AAPP/Hook.pm` -> `post-amend` in the lifecycle events catalog.
- [ ] `lib/AAPP/State.pm` -> Its comment names `land-now`.
- [ ] `lib/docs/core/miniplan.md` -> `land-now` amendments.
- [ ] `t/core/hooks.t` -> The catalog entry.
- [ ] `docs/reference/09-event-telemetry.md` -> The `post-amend` payload and the `amend` log event.
- [ ] `t/core/doc_plan.t` -> Request lines without `for`.
- [ ] `t/verb/commit.t` -> `aapp amend` calls; owner = requester.
- [ ] `t/verb/status.t` -> Hint assertions name `aapp amend`.
- [ ] `t/actions/E0.pm` -> `aapp amend` calls.
- [ ] `t/actions/E6.pm` -> `aapp amend` calls; no `for`.
- [ ] `CHEATSHEET.md` -> The `amend` rows.
- [ ] `templates/documents/group-template.md` -> Its comment names `aapp amend`.
- [ ] `docs/reference/02-cli-commands-and-verbs.md` -> `aapp amend` replaces `aapp plan amend`.
- [ ] `docs/reference/08-output-json.md` -> `amend status json`.
- [ ] `docs/reference/14-agent-skills-and-slash-commands.md` -> Skills naming the amendment commands.
- [ ] `docs/reference/16-group-amendments.md` -> One verb, the ledger from the plan, owner = requester, requests returning at done.
- [ ] `MANUAL.md` -> The amendment commands.
- [ ] `docs/recipes/workflows/refining-a-plan-to-freeze.md` -> Amendment commands in the recipe.
- [ ] `docs/guides/01-troubleshooting.md` -> The amendment commands.
- [ ] `lib/AAPP/GroupDocs.pm` -> The drift refusals name `aapp amend decision`.
- [ ] `t/core/group_docs.t` -> The refusal names the new form.
- [ ] `lib/docs/core/group_docs.md` -> Its contract line.

### 🧪 Required Test Files
> Test files that must prove this plan's failure cases. Frozen with the blast radius.
- [ ] `t/verb/amend.t` -> The verb, moved from `t/verb/plan/amend.t`.
- [ ] `t/verb/commit.t` -> Amendment commits.
- [ ] `t/verb/plan/done.t` -> Requests closed and returned.
- [ ] `t/verb/status.t` -> The hints.
- [ ] `t/core/doc_plan.t` -> The request line.
- [ ] `t/core/pre-commit.t` -> `AAPP_AMENDMENT`.
- [ ] `t/core/hooks.t` -> `post-amend` in the catalog.
- [ ] `t/core/group_docs.t` -> The drift refusal.

### 🛑 Out of Bounds (Do Not Touch)
- [ ] `lib/AAPP/Hooks/WriteGuard.pm` -> Grants of approved requests read the ledger as today.
- [ ] `lib/AAPP/MiniPlan.pm` -> The amendment mini plan stays as it is.

### Amendments
- **DEV-1** 2026-11-25 · Shared helpers that print their own refusal run through one AAPP::Util wrapper that turns their [ ERROR ] text into the result's message; P-220 removes it once helpers return their message
- **DEV-2** 2026-11-25 · Task 2.3 converts nothing: P-204's ledger is run by develop's aapp, in the old format, until the group lands; no other group in current/ has request lines

---

## ❓ 5. Open Questions (Optional / Gate)
* [x] **Question 1 (Deviations of a member):** A member's `deviation` stays in its own `### Amendments`: it departs from that plan's §2, not the group's. No `### Deviations` subsection in the group ledger (§2.2). Decided 2026-11-22.
* [x] **Question 2 (Landed requests at return):** §2.5's default stands: a landed request's group line leaves, since `record_in_owner` recorded it in its plan at landing; only refused, withdrawn and unused lines are appended to their plans. Decided 2026-11-22.

---

## 📦 6. Change Log & Refinement History
* **2026-11-25:** Plan frozen and activated into ⚡ In Development via freeze-start.
* **2026-11-25:** The `amend` row is tier `daily`; its row in `templates/seeds/AGENTS.md`'s CLI Reference table is this plan's (P-204 §2), so `test_daily_verbs_in_agent_reference` stays green.
* **2026-11-25:** Test inventory checked against the code: the GroupDocs drift refusals name `aapp amend decision` (`group_docs.t`, its contract, the module); the troubleshooting guide joins the pages; the tests kept green on the changed actions named.
* **2026-11-24:** `reason` replaces `why`: the texts' placeholders and the `post-amend` payload field.
* **2026-11-24:** §2.1: the ledger number's form is one function, `AAPP::Doc::Plan::ledger_number($given, $series)`, split out of `_numbered`, for R and C; the specs' target check calls it.
* **2026-11-24:** Aligned with P-204 §2: `land-now`, the help notation, each action through `args_read` and the result renderer, one task per action with its tests; `templates/seeds/AGENTS.md` goes to the final member.
* **2026-11-23:** The user documentation its change touches is this plan's own work: the pages join the Target Files, with a task (P-204 §2).
* **2026-11-23:** Task 3.3 includes the `aapp commit` (code) vs. `aapp plan commit` (plan files) contrast in `templates/seeds/AGENTS.md` and `CHEATSHEET.md`.
* **2026-11-23:** Failure tests declared (39 in 7 files, two removed); `post-amend` joins the events catalog; `pre-commit.t`, `hooks.t`, their contracts, `doc_plan.md` and the telemetry page join the Target Files.
* **2026-11-23:** The P-152 wait leaves (archived).
* **2026-11-22:** Q1: a member's deviation stays in its own `### Amendments`. Q2: landed lines leave the group at return; the rest are appended to their plans.
* **2026-11-22:** `land now` picks its branch from the ledger plan, not a scope; `new member` lines stay on the group at return.
* **2026-11-22:** Template paths as group P-173 declares them (`templates/seeds/AGENTS.md`, `templates/documents/group-template.md`); P-153 follows it for the ledger words and group `done`, not the amend module.
*Tracks how the plan evolved across sessions.*
* **2026-11-22:** Drafted from P-204 §2: one `aapp amend` verb, the ledger from `ledger_file`, owner = requester, requests return at a group's `done`.
<!-- An implementation review adds `## 🔍 7. Implementation Review` (findings, `aapp review flag`) and
     `## 🧩 8. Review Fixes` (the implementer's answers, `aapp review fix`) here, written on first use.
     Neither is written by hand; `aapp review check <id>` lists what is still open (exit 1), so a
     `pre-done` gate can refuse a plan with open findings or unticked fixes. -->

