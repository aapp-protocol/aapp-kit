# issue_ledger

## Tests
Run: `aapp test issue_ledger`

- `t/core/issue_ledger.t::test_rows_keep_escaped_pipes` -> `AAPP::Issue::ledger_issues` gives each row's fields in file order, escaped pipes read as pipes; `issue_line` escapes them again
- `t/core/issue_ledger.t::test_locate_active_archive_unknown` -> `AAPP::Issue::issue_locate` names the ledger holding an id: `active`, `archive`, or nothing
- `t/core/issue_ledger.t::test_locate_finds_release_bundles` -> an id archived in a release bundle is located as `archive`
- `t/core/issue_ledger.t::test_set_cell_changes_lifecycle_only` -> `ledger_set_cell` rewrites the link and status cells of one row; observation cells and unknown ids are refused, the file unchanged
- `t/core/issue_ledger.t::test_archive_row_moves_and_prunes` -> `ledger_archive_row` moves a row to the end of the archive with its location and symptom, today's date, commit and summary, and prunes its road map line; an unknown id is refused
- `t/core/issue_ledger.t::test_archive_row_aborted` -> an aborted issue is archived with `aborted` as its commit
- `t/core/issue_ledger.t::test_archive_commit_corrected` -> the issue ledger module's `set_cell` rewrites an archived row's commit; the other rows keep theirs
- `t/core/issue_ledger.t::test_archive_overflow_bound` -> past `aapp.issueArchiveMax` rows the oldest move to the overflow archive, still located and listed as archived
- `t/core/issue_ledger.t::test_relink_ledger_and_roadmap` -> `ledger_relink` rewrites a plan link in the ledger and the road map and counts the lines, leaving other links alone
- `t/core/issue_ledger.t::test_queue_lookups` -> `AAPP::Issue`'s work-queue lookups through `::IssueQueue`: `queue_blocker_ids` the plan blockers, `queue_ids` the open queued issues in board order, `queue_level` an issue's level (none for a blocker); a queue the module cannot read gives none
- `t/core/issue_ledger.t::test_roadmap_prune` -> `roadmap_prune <id>` removes one line and `roadmap_prune resolved` the ticked ones
- `t/core/issue_ledger.t::test_issue_records_fields` -> `AAPP::Issue::issue_records` gives each issue's 18 fields: severity, status and queue slugs, plan, blocks, branch, offline flag, tracker and note count (none with a tracker provider)
- `t/core/issue_ledger.t::test_note_count_holds_no_text` -> the records carry a note count, never a description's or note's text
- `t/core/issue_ledger.t::test_status_by_name_and_queue_checkbox` -> `AAPP::Ledger::Issues::resolved` reads the Status cell by name (failing closed when the Status header is missing), and the work queue's `done_ids` (`::IssueQueue`) takes ticked checkboxes only (`x` or `X`): an unticked line whose title says resolved stays in `queue_ids`
- `t/core/issue_ledger.t::test_issue_counter_peek_and_allocate` -> `AAPP::Issue`'s issue counter peeks and allocates `#<n>` apart from the plan counter
- `t/core/issue_ledger.t::test_seed_issue_id` -> `AAPP::Issue::seed_issue_id` seeds past the highest numeric id in the active ledger and the archive, reports not found without ledgers, and gives 1 for the seeds (they hold no row)
