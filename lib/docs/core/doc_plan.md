# doc_plan

`AAPP::Doc::Plan` (`use parent 'AAPP::Doc::Body'`): the plan body, read also for the `miniplan` and
`amendment` types. `AAPP::Doc::Head` reads the document, its doc header, protocol block and custom
section (`lib/docs/core/doc_head.md`); `AAPP::Doc::Body` its sections, blocks and sub-blocks
(`lib/docs/core/doc_body.md`); this module knows the plan's default sections.

- **Default sections:** `@HEADERS` (number, name, heading, optional), given as `section_table`;
  `checked_types` is `plan` and a document of no type read as a plan. `AAPP::Doc::Body`'s
  `section_key`, `default_heading`, `add_section` and section check read them.
- **Block order check:** `AAPP::Doc::Body::order_check` (head check, section check) with the plan's
  `lines_check`: Target Files entries, findings and fix tasks that parse. Each problem is
  `line <n>: <what>`.
- **§3 tasks:** `task_parse` / `task_render`, the one parser and renderer of a §3 checkbox line
  (`checkbox_parse`'s answer with the line, its `Task <n.m>` number, and a dropped box's `(DEV-<k>)`
  mark apart from its body); `task_boxes` (each checkbox read by `task_parse`, with `closed`: ticked,
  or dropped with its deviation in force in the plan's `### Amendments`, `AAPP::Amend::deviations`),
  through `AAPP::Doc::Body::body_lines`; `aapp amend deviation … task` and its withdraw find a box
  there and write it through `task_render`; `task_counts` (closed and total checkboxes),
  `open_tasks` (the texts of the boxes not closed) and `next_task` (the first open `Task` checkbox's
  text, undef when none) read through it. `done`, `implemented_ready`, `plan status` and `aapp status`
  share it.
- **Review lines:** `finding_parse` / `finding_render`, `fix_parse` / `fix_render`, `@FINDING_STATES`,
  by `index`/`substr` on their fixed separators. Target Files lines live in `AAPP::Doc::Targets`,
  amendment lines in `AAPP::Doc::Ledger`.

## Tests
Run: `aapp test doc_plan`

- `t/core/doc_plan.t::test_order_check_rules` -> a standard plan passes; each rule refuses its fixture (title, protocol start marker, section order, twice, number, own numbered section, Target Files entry); a group plan and a mini plan are not checked by the plan rules
- `t/core/doc_plan.t::test_line_kinds_round_trip` -> findings and fix tasks render and parse back unchanged; a decline reason with ` — ` and a quoted `` · `x` · `` read right
- `t/core/doc_plan.t::test_standard_plan_round_trip` -> a standard plan read and saved with no change is byte-identical
- `t/core/doc_plan.t::test_parse_required_tests` -> `required_tests` lists the files the §3 Required Tests name, backticked or not
- `t/core/doc_plan.t::test_next_task` -> `next_task` is the first unticked `Task` checkbox of §3 (a Required Tests box is no task); undef when every task is ticked
- `t/core/doc_plan.t::test_task_boxes_closed_by_deviation` -> a ticked box and a dropped one whose deviation is in force are closed; a dropped one whose deviation is withdrawn, missing or unnamed is open; `task_counts`, `open_tasks` and `next_task` follow; `task_parse` gives the task number and the mark apart from the body, and `task_render` drops a box with its mark or opens it without
- `t/core/doc_plan.t::test_validate_tdd_correspondence_matches` -> `tdd_correspondence`: §3 tests and §4 test files that match pass, and the plan declares test files
- `t/core/doc_plan.t::test_validate_tdd_correspondence_opted_out` -> a plan with neither section passes and declares no test files
- `t/core/doc_plan.t::test_save_outside_lease_dies` -> `AAPP::Doc::Plan` and `AAPP::Doc` save of a plan file without a lease die, the plan untouched; a file outside the plan folders saves
- `t/core/doc_plan.t::test_plan_edit_stale_precondition_writes_nothing` -> `plan_edit` hands the code the plan read fresh; the code returning false writes nothing and leaves no lock
- `t/core/doc_plan.t::test_hand_edit_commit_waits_for_holder` -> an approved plans commit of a hand edit waits while another command holds the file, then commits the edit as found
- `t/core/doc_plan.t::test_moved_plan_checked_at_origin` -> a plan edited by hand, then moved by the kit, is refused at the commit: its start is checked against the path it was committed at
- `t/core/doc_plan.t::test_hand_edit_during_command_refused` -> an edit after the kit's write, of the same size and mtime, refuses the commit (the lock compares content)
- `t/core/doc_plan.t::test_killed_holder_recovered_from_git` -> a killed holder's tracked plan is restored from its last commit by the next lock, which says so and then writes
- `t/core/doc_plan.t::test_killed_create_recovered_by_unlink` -> a killed holder's created, never committed plan is removed by the next lock, not restored from git
