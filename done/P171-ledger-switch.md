# 🗺️ Plan P-171: Ledger Switch
* **Created:** 2026-11-17
* **Last Refined:** 2026-12-21
* **Target Issue:** none
* **Milestone:** P-166 (Ledger Documents)
* **Plan ID:** P-171
* **Changelog:** Changed: every plan and issue ledger is read and written through the ledger modules; the hand-written ledger code is removed
* **Commit Mode:** microcommits
* **Changelog Mode:** plan
* **Status:** ✅ Done
* **Also Closes:** #251, #130, #193
* **Base:** `3ce98644` (feature/ledger-documents)
* **Worktree:** .workspace/P171 (plan/P171-ledger-switch)
* **Group:** P-166
* **Commits:** `16f141e6`
<!-- AAPP-PROTOCOL:START v0.9.0 -->
<!-- AAPP-PROTOCOL:END -->

---

## 1. Context & Architectural Goal
Member 5 of group `P-166` (*Ledger Documents*), last, after `P-170`. Read the whole group plan first: §1 Goal, §2 Shared Decisions, `## Architecture & Codemap`.

`P-167`–`P-169` built the ledger modules beside today's code and proved them equal to it (equivalence tests). This member moves every caller onto them and removes the old code, so the kit has one way to read and write a ledger. The inventory of today's code is in `P-168` §1 (plan ledgers) and `P-169` §1 (issue ledgers); `t/core/ledger_calls.t`'s allow-list names every caller left.

---

## 2. Technical Blueprint

### 2.1 Plan ledgers
- `done`: its plan row through `::Archive::plan_add`; a squash's record correction (`AAPP::Plan::sq_correct_records`) through `plan_commit_swap`. `archive_ledger_add`, `archive_ledger_swap`, `archive_commit_cell` leave `AAPP::Plan`.
- `abort`: its row through `::Aborted::add`; `restore` drops it through `::Aborted::drop`; `_aborted_ledger_drop` leaves.
- `release`: `roll_ledgers` and the release's own ledger through `::Archive` (`release_add`, `unreleased_clear`, the release ledger written row by row).
- `init`: the next plan id from `::Archive::plan_ids`.
- `Health`: the archive ledger from `AAPP::Paths`.

### 2.2 Issue ledgers: the readers leave `AAPP::State`
The group's role is that only the ledger modules read a ledger, so `AAPP::State` keeps no issue ledger reader.
- **Readers that leave:** `ledger_row`, `ledger_row_lines`, `ledger_rows`, `ledger_cell`, `ledger_ids`, `ledger_resolved_rows`, `ledger_branch`, `ledger_branch_map`, `ledger_locate`, with the private helpers (`split_row`, `_row_regex`, `ledger_table`, `ledger_column`, `_first_match`, `row_status`). Callers read through `::Issues` (`find`, `issues`, `ids`, `resolved`, `branch_of`, `branch_map`) and take its fields; no caller splits a row or tests a raw line (`Health`'s `_taxonomy` and `_fix_cells`, the `](aborted/…)` and `Planned` checks read the parsed fields). `row_status`'s test in `t/core/issue_ledger.t` goes.
- **The issue lookup across ledgers:** finding an issue in the active ledger, then the offline staging, then under the id a former offline id now has (today `ledger_row`, `ledger_locate`, `ledger_in_offline`, `ledger_alias`) is the issue implementation's: it moves to `AAPP::Issue`, through `::Issues` (`find`; the archive's rows for the "logged offline as" summary), with no row patterns. The other readers over the ledgers go with it: the offline staging's rows and ids (`ledger_offline_rows`, `ledger_offline_ids`), the issue records (`issue_records`, `records_by_branch`), the ledger files a plans commit takes (`ledger_commit_paths`) and whether a tracker keeps the record (`ledger_record_external`).
- **Writers:** `AAPP::Issue`'s (`ledger_add_row`, `ledger_set_cell`, `ledger_replace_row`, `ledger_drop_row`, `ledger_archive_row`, `archive_add_row`, …) are the issue implementation's own; they keep their names and go through `::Issues`. Their private helpers (`_cell_count`, `_pad_row`, `_set_row_cell`, `_new_row`) leave. `AAPP::Plan::ledger_relink` goes through `::Issues`. The runners that split rows themselves (`issue` `abort`, `branch`, `close`, `fix`, `queue`; `offline`; `plan draft`) read through `::Issues`. `Health`'s issue checks read rows through `::Issues`. `AAPP::Adoption`'s issues-schema advisory (`_trig_issues_schema`, `_chk_issues_schema`) takes the path from `AAPP::Paths` and asks `::Issues` whether the table has its columns; its second header form (`Issue ID`) goes (#130).

### 2.2b Issue-id rules: `AAPP::IssueId`
What an issue id is (P-79) is an identifier rule, not a ledger format and not repository state: `issue_id_body`, `issue_id_normalize`, `issue_id_valid`, `issue_id_is_numeric`, `issue_id_refs`, `issue_id_at_start` and `issue_id_sort` move from `AAPP::State` to `AAPP::IssueId`, names and behaviour unchanged, with every caller (`State`, `Issue`, `Plan`, `Health`, `Runner::Issue` and its words, `Offline`, `Runner::Plan` and `Abort`, `Block`, `Closes`, `Draft`, `Unblock`, `Status`) and `::Issues`'s `find`. `issue_fix_name` and `issue_fix_id`, thin wrappers over `AAPP::MiniPlan::mini` and `of_name`, move to `AAPP::MiniPlan`. No alias stays in `AAPP::State`. The contract `lib/docs/core/issue_id.md` and `t/core/issue_id.t` become `AAPP::IssueId`'s.

### 2.2c Issue id counters: `AAPP::Issue`
- **Allocators:** allocating an issue id is the issue implementation's work, not a repository report: `seed_issue_id`, `_seed_issue_counter`, `next_issue_id` and `allocate_issue_id` move from `AAPP::State` to `AAPP::Issue`, names and behaviour unchanged (less §2.4b's example-row skip); `seed_issue_id` reads the ids through `::Issues::ids`. Their tests move with them, from `t/core/plan_resolver.t` to `t/core/issue_ledger.t`.
- **The counter:** one small counter in `AAPP::Util`, for every id: read the setting fresh, seed it when unset, refuse a value that is not a whole number, store the next one (today `_counter_setting`, `_counter` and the local claim of `_allocate_id`). Its tests in `t/core/util.t`.
- **Plan ids:** the provider step of `_allocate_id` serves plan ids only (`aapp-planid`); it stays with `allocate_plan_id`, which with `next_plan_id` and `normalize_plan_id` moves to `AAPP::Plan` in `P-229` (§2.5); here they only take the counter from `AAPP::Util`.

### 2.2a Queues
- **Work queue:** `AAPP::State`'s readers (`roadmap_blockers`, `roadmap_queued`, `roadmap_queue_entries`, `roadmap_queue_level`, `roadmap_queue_date`, `roadmap_sections`, `roadmap_entries`, `queue_line_done`) leave with their private helpers (`_roadmap_heading`, `_queue_entry_of`, `_roadmap_section_ids`); callers read through `::IssueQueue` (`blockers`, `queued`, `level_of`, `date_of`, `sections`, `done_ids`). `AAPP::Issue`'s writers (`roadmap_queue_set`, `roadmap_queue_add`, `roadmap_add_blocker`, `roadmap_prune`) keep their names and go through `::IssueQueue`. `AAPP::Hooks::PreCommit`'s prune and `Health::check_roadmap_sections` read through `::IssueQueue`; `AAPP::TestRepo::roadmap_text` seeds its lines through it.
- **Plans queue:** `AAPP::Plan`'s `queue_entries`, `queue_set`, `queue_prune` keep their names and go through `::PlanQueue`; `queue_file` becomes `AAPP::Paths::plans_queue`. `Runner/Status.pm`'s hand read of the board order goes through `queue_entries`.

### 2.3 Paths
Every hand-typed ledger and queue path (`State::ledger_path`, `Health`, `Init`, `Release`, `Done`, `Abort`, `Plan`, `Status`) becomes the `AAPP::Paths` accessor. Where a ledger file is lives in `AAPP::Paths` only: `ledger_rel`, `ledger_path` (with its `AAPP_LEDGER_*` overrides), `ledger_archive_files`, `offline_mounted`, `offline_ledger_path` and `ledger_use_offline` leave `AAPP::State`; `AAPP::Paths::ledger_file` and its accessors take the overrides and the offline worktree, and their tests are in `t/core/paths.t`.

### 2.4 Row order
With the writers, the kit's own ledgers are rewritten once to oldest first (group §2), same rows, same text:
- **Reversed** (newest first today): `ISSUES.md`, the issues archive, the aborted ledger, each release's issues archive.
- **Sorted by `Date Completed`** (stable): each release's archive ledger, in file-name order today (#241).
- **Unchanged:** the archive ledger's tables (`done` already appends under Current Unreleased Cycle; Shipped Releases holds one row per release, in release order).
- **The `Target Issue` header** (P-168 §2.2a) replaces `Target Issue / Milestone` in the archive, release and aborted ledgers in the same rewrite; the writers' header templates go with the old code.

The kit ships no migration: the kit's own ledgers are rewritten by an aapp-adm updater right after this member lands, before any other plan work, as P-227's plan headers were. Nothing detects or migrates an adopter's file (clean break). Where a list shows rows newest first today (`status`, `queue`, `offline`, `release`, `Health`), the caller reverses the module's rows in memory, so it shows them as before.

### 2.4a Leased writes (#251)
- With every writer on the ledger modules, every ledger and queue file is leased in the `ledgers` domain from its first write to its commit, each change applied to a fresh read (group §2, `P-167` §2.1).
- `pickup.md`'s writers (`AAPP::Pickup::write_pickup`, `AAPP::Runner::Pickup`'s `write_lines` and `remove_line`) lease it in `ledgers` through `AAPP::Lease` and apply their change to a fresh read, instead of writing the whole file from an earlier read.
- **The commit gate takes the ledgers in.** Once every writer leases, `AAPP::Lease::commit_leases` checks ledger files as it checks plan files (leased, unchanged since the last write, at their committed version when leased). `aapp issue commit` and `aapp pickup commit` become the approved channels for hand edits of their ledgers (`approved`), as `aapp plan commit` is for plans. Before this member the gate checks plan files only, so today's unleased ledger writers keep working until they move.
- Then no verb writes in `.plans` from a stale read, and #251 closes.

### 2.4b The seed ledgers (#193)
Every ledger `aapp init` seeds ends with its table, so every append is one write at the end of the file, and holds no example row:
- `templates/seeds/issues.md`: the head the kit's own `ISSUES.md` has (the rules block, then the schema, then `---`), then the table; no example rows (#193: the first `aapp issue log` wrote a second `#1`).
- `templates/seeds/done-issues-archive.md`: title, one line, the table; no example row.
- `templates/seeds/000-archive-ledger.md`: the kit's own layout: title, `## 🏷️ Shipped Releases` with its empty table, `## ⚡ Current Unreleased Cycle` with its empty table (`Target Issue` column, P-168 §2.2a); no example row. `release`'s conversion of a flat archive ledger (the `else` branch of `roll_ledgers`) goes with the old code.
- `seed_issue_id`'s skip of `YYYY-MM-DD` example rows goes (clean break: no seed holds one).

### 2.5 Closing
- `ledger_calls.t`'s allow-list is empty; the scan then refuses any new hand-written ledger code.
- The equivalence tests of `P-168` and `P-169` go with the old code; their fixture tests stay.
- Tests that take a ledger row apart by cell position (`t/actions/E6.pm`'s `ledger_sha` and `row_sha`) read it through the modules; tests that only check a row is present keep their pattern, which the row text keeps matching.
- A test that expects the old order, or calls a helper that leaves, is changed to the new code; no shim keeps the old behaviour for it.

### 🔄 Migration & Compatibility Strategy
- **Compatibility Mode**: `Clean Break` (Default)
- **Fallback Inventory**: `None (Clean Break)`. No ledger reader stays in `AAPP::State`; `AAPP::Issue`'s writers keep their names on purpose (§2.2).

---

## 🔨 3. Implementation Steps & Execution Checklist
*Phased progression checklist. Mark tasks completed (`[x]`) as you progress so any interrupted or resumed session knows exactly where to pick up.*

### Phase 1: Plan ledgers
- [x] Task 1.1: `done` and the squash's commit swap onto `::Archive` (§2.1).
- [x] Task 1.2: `abort` and `restore` onto `::Aborted`.
- [x] Task 1.3: `release` onto `::Archive`.
- [x] Task 1.4: `init`'s next plan id and `Health`'s archive ledger.

### Phase 2: Issue ledgers
- [x] Task 2.1: `AAPP::State`'s issue ledger readers and their helpers leave; every caller reads `::Issues`' fields, none splits a row or tests a raw line; the lookup across the active ledger, offline staging and a former offline id moves to `AAPP::Issue` (§2.2).
- [x] Task 2.1a: The issue id allocators move to `AAPP::Issue`, `seed_issue_id` through `::Issues::ids`; the counter goes to `AAPP::Util`, the plan id allocators take it from there; tests in `t/core/issue_ledger.t` and `t/core/util.t` (§2.2c).
- [x] Task 2.2: `AAPP::Issue`'s writers and `AAPP::Plan::ledger_relink` through `::Issues`.
- [x] Task 2.3: The runners that split rows themselves read through `::Issues`.
- [x] Task 2.3a: `AAPP::IssueId` (§2.2b): the seven id subs moved with every caller; `issue_fix_name` and `issue_fix_id` into `AAPP::MiniPlan`; `issue_id.md` and `issue_id.t` follow; `AAPP::Tests` registers the module.
- [x] Task 2.4: `Health`'s issue checks and `AAPP::Adoption`'s issues-schema advisory through `::Issues` (#130).

### Phase 2a: Queues
- [x] Task 2a.1: `AAPP::State`'s work queue readers leave, callers read `::IssueQueue`; `AAPP::Issue`'s queue writers, the pre-commit prune, `Health` and the test seed through `::IssueQueue` (§2.2a).
- [x] Task 2a.2: The plans queue's accessors and `status`'s board order through `::PlanQueue` (§2.2a).

### Phase 3: Paths and closing
- [x] Task 3.1: Every ledger path from `AAPP::Paths`; State's path and offline-location subs move there, tests in `t/core/paths.t` (§2.3).
- [x] Task 3.2: The kit's ledgers rewritten once: oldest first and the `Target Issue` header (§2.4); callers that list newest first reverse in memory.
- [x] Task 3.2a: `pickup.md`'s writers leased in `ledgers` on a fresh read (§2.4a); tests in `t/core/pickup.t` that a pickup write keeps a line another writer added meanwhile.
- [x] Task 3.2b: The commit gate checks ledger files (§2.4a); `issue commit` and `pickup commit` commit `approved`; tests that a hand-edited ledger is refused by any other commit and passes through its own commit verb.
- [x] Task 3.2c: The seed ledgers of §2.4b; `seed_issue_id`'s example-row skip and `release`'s flat-ledger conversion removed; tests that a fresh `init` gives each ledger its table at the end, no example row, and that the first `aapp issue log` writes `#1` (#193).
- [x] Task 3.3: `ledger_calls.t`'s allow-list empty; the equivalence tests removed (§2.5).
- [x] Task 3.4: Tests that read the ledgers by hand through the modules; tests that expect the old order changed (§2.5).

### Phase 4: Verification & Documentation
- [x] Task 4.1: Run the full suite; `issue_ledger.t`, `aapp_lib.t`, `issue.t`, `offline.t`, `release.t`, `kit_release_hook.t`, `plan_restore.t`, `plan/done.t`, `plan/abort.t` pass, changed only where the row order or a removed helper changed.
- [x] Task 4.2: Verify `CHANGELOG.md` updates and run syntax checks.
- [x] Task 4.3: Log every finding outside the Target Files as an issue (`aapp issue log`); none stays in chat only.

---

## 💥 4. Blast Radius & System Boundaries
*Defines exactly what files may be modified or created. Serves as a strict boundary wall for execution.*

### 📂 Target Files (Modifications & Additions)
> **Rule for Execution Agent:** You are strictly forbidden from modifying any files outside of this explicit list without prior human approval.
>
> **Authoring rule:** the **first** `backticked path` on a line is the target. Everything after it is prose — the pre-commit hook ignores it, so naming another file in a description does *not* grant access to it. To add a second file, give it its own line. (`NEW FILE` and similar markers are skipped, so the path after them is used.)
- [ ] `lib/AAPP/Plan.pm` -> Archive and aborted ledger code leaves; `ledger_relink` through `::Issues`; paths.
- [ ] `lib/AAPP/State.pm` -> Issue ledger and work queue readers, their helpers and the issue id counters leave; paths.
- [ ] `lib/AAPP/Issue.pm` -> Issue ledger writers through `::Issues`; the issue lookup across ledgers and the issue id counters (§2.2, §2.2c).
- [ ] `lib/AAPP/Health.pm` -> Ledgers through the modules and `AAPP::Paths`.
- [ ] `lib/AAPP/Runner/Plan/Done.pm` -> Plan row through `::Archive`.
- [ ] `lib/AAPP/Runner/Plan/Abort.pm` -> Row through `::Aborted`.
- [ ] `lib/AAPP/Runner/Release.pm` -> Release rows through `::Archive`.
- [ ] `lib/AAPP/Runner/Init.pm` -> Next plan id from `::Archive`.
- [ ] `lib/AAPP/Runner/Issue/Abort.pm` -> Rows through `::Issues`.
- [ ] `lib/AAPP/Runner/Issue/Branch.pm` -> Rows through `::Issues`.
- [ ] `lib/AAPP/Runner/Issue/Close.pm` -> Rows through `::Issues`.
- [ ] `lib/AAPP/Runner/Issue/Fix.pm` -> Rows through `::Issues`.
- [ ] `lib/AAPP/Runner/Issue/Queue.pm` -> Rows through `::Issues`.
- [ ] `lib/AAPP/Runner/Offline.pm` -> Rows through `::Issues`.
- [ ] `lib/AAPP/Runner/Plan/Draft.pm` -> Rows through `::Issues`.
- [ ] `t/core/ledger_calls.t` -> The allow-list empties.
- [ ] `lib/docs/core/ledger_calls.md` -> Its test line says the list is empty.
- [ ] `t/core/ledger_archive.t` -> Equivalence tests leave.
- [ ] `t/core/ledger_aborted.t` -> Equivalence tests leave.
- [ ] `t/core/ledger_issues.t` -> Equivalence tests leave.
- [ ] `t/core/ledger_plan_queue.t` -> Equivalence tests leave.
- [ ] `t/core/ledger_issue_queue.t` -> Equivalence tests leave.
- [ ] `lib/docs/core/ledger_plan_queue.md` -> Their test lines leave.
- [ ] `lib/docs/core/ledger_issue_queue.md` -> Their test lines leave.
- [ ] `lib/AAPP/Runner/Status.pm` -> Board order through `queue_entries`.
- [ ] `lib/AAPP/Hooks/PreCommit.pm` -> Queue prune through `::IssueQueue`.
- [ ] `lib/AAPP/TestRepo.pm` -> Queue seed through `::IssueQueue`.
- [ ] `lib/docs/core/ledger_archive.md` -> Their test lines leave.
- [ ] `lib/docs/core/ledger_aborted.md` -> Their test lines leave.
- [ ] `lib/docs/core/ledger_issues.md` -> Their test lines leave.
- [ ] `t/core/release.t` -> Ledger reads through the modules.
- [ ] `t/core/kit_release_hook.t` -> Ledger reads through the modules.
- [ ] `t/verb/plan_restore.t` -> Ledger reads through the modules.
- [ ] `t/verb/plan/done.t` -> Ledger reads through the modules.
- [ ] `t/verb/plan/abort.t` -> Ledger reads through the modules.
- [ ] `t/core/issue_ledger.t` -> The tests of `AAPP::State`'s readers call their new homes (§2.2, §2.2a, §2.3): `test_rows_keep_escaped_pipes` through `::Issues`; `test_status_by_name_and_queue_checkbox` without `row_status`, the queue checkbox through `::IssueQueue::done_ids`; `test_roadmap_entries_and_blockers` through `::IssueQueue`; `test_locate_active_archive_unknown`, `test_locate_finds_release_bundles` and `test_issue_records_fields` through `AAPP::Issue`; `test_path_resolves_in_each_place` moves to `t/core/paths.t`; `test_archive_commit_corrected` through `::Issues::set_cell` (`archive_commit_cell` leaves, §2.1). The writers' tests (`test_set_cell_changes_lifecycle_only`, `test_archive_row_moves_and_prunes`, `test_archive_row_aborted`, `test_archive_overflow_bound`, `test_roadmap_prune`, `test_relink_ledger_and_roadmap`) keep their calls. Gains the issue id counters' tests (§2.2c).
- [ ] `lib/docs/core/issue_ledger.md` -> Its test lines.
- [ ] `lib/AAPP/Pickup.pm` -> `write_pickup` leased in `ledgers` on a fresh read (§2.4a).
- [ ] `lib/AAPP/Runner/Pickup.pm` -> `write_lines` and `remove_line` leased in `ledgers` on a fresh read.
- [ ] `t/core/pickup.t` -> The pickup lock tests.
- [ ] `lib/docs/core/pickup.md` -> Their contract lines.
- [ ] `lib/AAPP/Lease.pm` -> `commit_leases` checks ledger files too (§2.4a).
- [ ] `lib/docs/core/lease.md` -> Its contract lines for ledger files.
- [ ] `t/core/lease.t` -> The ledger gate tests.
- [ ] `lib/AAPP/Runner/Issue/Commit.pm` -> Commits `approved`.
- [ ] `lib/AAPP/Runner/Pickup/Commit.pm` -> Commits `approved`.
- [ ] `templates/seeds/issues.md` -> The kit's head, the table last, no example rows (§2.4b).
- [ ] `templates/seeds/done-issues-archive.md` -> No example row.
- [ ] `templates/seeds/000-archive-ledger.md` -> No example row (its headings, tables and `Target Issue` header are there already).
- [ ] `t/core/install.t` -> `test_template_shapes` and `test_init_issue_ledgers` follow the seeds; the fresh project's first issue is `#1`.
- [ ] `lib/docs/core/install.md` -> Their contract lines.
- [ ] `t/core/plan_resolver.t` -> `test_seed_issue_id` and `test_issue_counter_peek_and_allocate` leave for `t/core/issue_ledger.t`; `test_release_bundles_resolved_and_seeded` calls `AAPP::Issue::seed_issue_id` (§2.2c). The plan counter tests stay until `P-229`.
- [ ] `lib/AAPP/Runner/Plan/Start.pm` -> Issue rows through `::Issues`.
- [ ] `lib/AAPP/Paths.pm` -> State's ledger path and offline-location subs (§2.3).
- [ ] `t/core/paths.t` -> Their tests.
- [ ] `lib/docs/core/paths.md` -> Their contract lines.
- [ ] `lib/AAPP/Util.pm` -> The id counter (§2.2c).
- [ ] `t/core/util.t` -> The counter's tests.
- [ ] `lib/docs/core/util.md` -> Its contract lines.
- [ ] `lib/AAPP/Runner/Issue/Hotfix.pm` -> Commit paths from `AAPP::Issue`.
- [ ] `lib/AAPP/Runner/Issue/Log.pm` -> The issue id and commit paths from `AAPP::Issue`.
- [ ] `lib/AAPP/Runner/Pickup/Draft.pm` -> Commit paths from `AAPP::Issue`.
- [ ] `lib/AAPP/Runner/Plan/Rename.pm` -> Commit paths from `AAPP::Issue`.
- [ ] `lib/docs/verbs/issue.md` -> `issue_records` named in `AAPP::Issue`.
- [ ] `.agents/CODEMAP.md` -> The moved subs under their modules.
- [ ] `ARCHITECTURE.md` -> State's line: no ledger reading.
- [ ] `t/verb/offline.t` -> `test_former_id_lookup_resolves_to_canonical` calls the issue lookup in `AAPP::Issue` (§2.2).
- [ ] `lib/docs/core/plan_resolver.md` -> Its contract line.
- [ ] `NEW FILE` -> `lib/AAPP/IssueId.pm` -> The issue-id rules (§2.2b).
- [ ] `lib/AAPP/MiniPlan.pm` -> `issue_fix_name` and `issue_fix_id` (§2.2b).
- [ ] `lib/AAPP/Ledger/Issues.pm` -> `find` normalises through `AAPP::IssueId` (§2.2b); nothing else changes.
- [ ] `lib/docs/core/issue_id.md` -> Names `AAPP::IssueId`.
- [ ] `t/core/issue_id.t` -> Calls `AAPP::IssueId`; `test_counter_ignores_key_ids` takes `ledger_ids` from `::Issues::ids` and `seed_issue_id` from `AAPP::Issue`; `issue_fix_name` / `issue_fix_id` from `AAPP::MiniPlan`.
- [ ] `lib/AAPP/Tests.pm` -> Registers `AAPP::IssueId`.
- [ ] `lib/AAPP/Runner/Issue.pm` -> Ids through `AAPP::IssueId`.
- [ ] `lib/AAPP/Runner/Issue/List.pm` -> Ids through `AAPP::IssueId`.
- [ ] `lib/AAPP/Runner/Issue/Note.pm` -> Ids through `AAPP::IssueId`.
- [ ] `lib/AAPP/Runner/Plan.pm` -> Ids through `AAPP::IssueId`.
- [ ] `lib/AAPP/Runner/Plan/Block.pm` -> Ids through `AAPP::IssueId`.
- [ ] `lib/AAPP/Runner/Plan/Closes.pm` -> Ids through `AAPP::IssueId`.
- [ ] `lib/AAPP/Runner/Plan/Unblock.pm` -> Ids through `AAPP::IssueId`.
- [ ] `lib/AAPP/Adoption.pm` -> The issues-schema advisory through `AAPP::Paths` and `::Issues` (§2.2).
- [ ] `t/core/adoption.t` -> Its advisory tests pass, changed only where the `Issue ID` header form went.
- [ ] `t/actions/E6.pm` -> `ledger_sha` and `row_sha` through the modules (§2.5).
- [x] `lib/docs/verbs/offline.md` -> R8 (by P-171)
- [x] `t/verb/issue.t` -> R9 (by P-171)
- [x] `lib/AAPP/Runner/Amend.pm` -> R10 (by P-171)
- [x] `lib/AAPP/Runner/Plan/Queue.pm` -> R11 (by P-171)
- [x] `t/verb/plan/queue.t` -> R12 (by P-171)
- [x] `lib/AAPP/Runner/Pickup/Add.pm` -> R13 (by P-171)
- [x] `lib/AAPP/Runner/Pickup/Edit.pm` -> R14 (by P-171)
- [x] `lib/AAPP/Ledger.pm` -> R15 (by P-171)
- [x] `t/core/ledger.t` -> R16 (by P-171)
- [x] `lib/docs/core/ledger.md` -> R17 (by P-171)
- [x] `t/core/test_repo.t` -> R18 (by P-171)
- [x] `t/core/pre-commit.t` -> R19 (by P-171)
- [x] `t/verb/issue.t` -> R20 (by P-171)
- [x] `t/core/plugin_protocol.t` -> R21 (by P-171)
- [x] `lib/AAPP/Ledger.pm` -> R22 (by P-171)
- [x] `t/core/ledger.t` -> R23 (by P-171)
- [x] `lib/docs/core/ledger.md` -> R24 (by P-171)
- [x] `t/verb/pickup.t` -> R25 (by P-171)
- [x] `t/verb/plan/queue.t` -> R26 (by P-171)
- [x] `t/verb/issue.t` -> R27 (by P-171)

### 🛑 Out of Bounds (Do Not Touch)
- [ ] `lib/AAPP/Ledger/Archive.pm` -> Used as `P-168` left it; a gap is an amendment request.
- [ ] `lib/AAPP/Ledger/Aborted.pm` -> Used as `P-168` left it; a gap is an amendment request.
- [ ] `lib/AAPP/Ledger/PlanQueue.pm` -> Used as `P-168` left it; a gap is an amendment request.
- [ ] `lib/AAPP/Ledger/IssueQueue.pm` -> Used as `P-169` left it; a gap is an amendment request.
- [ ] `examples/plugins/` -> The tracker providers' exchange is unchanged.
- [ ] `templates/documents/` -> The plan templates keep their text.

### Amendments
- **DEV-1** 2026-12-22 · `lib/AAPP/State.pm` · §2.2b: AAPP::State keeps issue_id_body, a one-line call of AAPP::IssueId's, for AAPP::Ledger::IssueQueue: that file is Out of Bounds and 'amend request' refuses an Out of Bounds file.
- **DEV-2** 2026-12-22 · `lib/AAPP/Paths.pm` · §2.3: ledger_file gives the AAPP_LEDGER_* override, else the plans worktree given, else this repository's; ledger_path's flat fallbacks (<checkout>/.plans when unresolved, <root>/<file>) go. Health keeps its own <root> candidate, as for its other files.
- **DEV-3** 2026-12-24 · 2.4: the kit-ledger rewrite runs right after the group's done, when the new code reaches develop; until then develop's writers keep the old order
- **DEV-4** 2026-12-25 · 3.2: the kit-ledger rewrite belongs to aapp-adm P-4 (ledger update), run right after the group's done; this plan's share, the in-memory reversals, is done
- R8 2026-12-25 · `lib/docs/verbs/offline.md` · test_former_id_lookup_resolves_to_canonical's contract line names ledger_locate and ledger_row, which leave AAPP::State; it names AAPP::Issue's lookup (by P-171, landed `16f141e6`)
- R9 2026-12-25 · `t/verb/issue.t` · the sandbox seeds plan P-1 by hand; init's plan counter got 2 only from the archive seed's example row, which goes (#193); the sandbox sets aapp.planId 2 as it sets aapp.issueId (by P-171, landed `16f141e6`)
- R10 2026-12-25 · `lib/AAPP/Runner/Amend.pm` · queue_file leaves AAPP::Plan (2a.2); _queue_keep reads AAPP::Paths::plans_queue (by P-171, landed `16f141e6`)
- R11 2026-12-25 · `lib/AAPP/Runner/Plan/Queue.pm` · plan queue writes through AAPP::Plan::queue_set; entries are hashes (2a.2) (by P-171, landed `16f141e6`)
- R12 2026-12-25 · `t/verb/plan/queue.t` · queue_entries gives hashes (2a.2) (by P-171, landed `16f141e6`)
- R13 2026-12-25 · `lib/AAPP/Runner/Pickup/Add.pm` · pickup add appends through the leased write_lines (3.2a) (by P-171, landed `16f141e6`)
- R14 2026-12-25 · `lib/AAPP/Runner/Pickup/Edit.pm` · pickup edit replaces its line on a fresh read through write_lines (3.2a) (by P-171, landed `16f141e6`)
- R15 2026-12-25 · `lib/AAPP/Ledger.pm` · headings match by name, a leading emoji decorative (user rule; IssueQueue and PlanQueue matched emoji exactly) (by P-171, landed `16f141e6`)
- R16 2026-12-25 · `t/core/ledger.t` · test: a section found by name whatever its emoji (by P-171, landed `16f141e6`)
- R17 2026-12-25 · `lib/docs/core/ledger.md` · contract line of the heading-by-name test (by P-171, landed `16f141e6`)
- R18 2026-12-25 · `t/core/test_repo.t` · TestRepo seeds its rows through AAPP::Ledger::Issues: the branch cell is the module's, backticked (3.3) (by P-171, landed `16f141e6`)
- R19 2026-12-25 · `t/core/pre-commit.t` · the road-map prune fixture in the kit's layout: the work queue reads through AAPP::Ledger::IssueQueue (2a.1) (by P-171, landed `16f141e6`)
- R20 2026-12-25 · `t/verb/issue.t` · board fixtures in the kit's layout (levels under Queued): the work queue reads through AAPP::Ledger::IssueQueue (2a.1) (by P-171, landed `16f141e6`)
- R21 2026-12-25 · `t/core/plugin_protocol.t` · board fixture in the kit's layout (Plan Blockers, levels under Queued): the work queue reads through AAPP::Ledger::IssueQueue (2a.1) (by P-171, landed `16f141e6`)
- R22 2026-12-25 · `lib/AAPP/Ledger.pm` · rewrite: the leased whole-file change for the writers whose change is no row or line (relink, offline id rename, the plans queue's Corrections, the archive reset), so the commit gate can take ledgers in (3.2b) (by P-171, landed `16f141e6`)
- R23 2026-12-25 · `t/core/ledger.t` · test of rewrite on a fresh read under the lease (3.2b) (by P-171, landed `16f141e6`)
- R24 2026-12-25 · `lib/docs/core/ledger.md` · contract line of rewrite (3.2b) (by P-171, landed `16f141e6`)
- R25 2026-12-25 · `t/verb/pickup.t` · test_fingerprint_guard puts its hand edit of pickup.md back: the ledger gate (3.2b) refuses later commits over it (by P-171, landed `16f141e6`)
- R26 2026-12-25 · `t/verb/plan/queue.t` · test_queue_ignores_corrections_section commits its hand-written Corrections fixture: the ledger gate (3.2b) refuses it uncommitted (by P-171, landed `16f141e6`)
- R27 2026-12-25 · `t/verb/issue.t` · test_no_ledgers_with_provider_allocates commits its hand-written ISSUES.md: the ledger gate (3.2b) refuses it uncommitted (by P-171, landed `16f141e6`)

---

## ❓ 5. Open Questions (Optional / Gate)
*(None — design is fully specified)*

---

## 📦 6. Change Log & Refinement History
* **2026-12-25:** Plan implementation completed and archived to done/.
* **2026-12-22:** Plan frozen and activated into ⚡ In Development via freeze-start.
*Tracks how the plan evolved across sessions.*
* **2026-11-17:** Drafted as member 5 of `P-166`: the switch.
* **2026-11-19:** The two queues' callers onto `::PlanQueue` and `::IssueQueue` (group Q2).
<!-- An implementation review adds `## 🔍 7. Implementation Review` (findings, `aapp review flag`) and
     `## 🧩 8. Review Fixes` (the implementer's answers, `aapp review fix`) here, written on first use.
     Neither is written by hand; `aapp review check <id>` lists what is still open (exit 1), so a
     `pre-done` gate can refuse a plan with open findings or unticked fixes. -->

