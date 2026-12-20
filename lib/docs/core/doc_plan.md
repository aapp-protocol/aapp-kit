# doc_plan

`AAPP::Doc::Plan` (`use parent 'AAPP::Doc::Head'`): the plan body, read also for the `miniplan` and
`amendment` types. `AAPP::Doc::Head` reads the document, its doc header, protocol block, custom section
and sections by name (`lib/docs/core/doc_head.md`); this module knows the plan's default sections.

- **Default sections:** `@HEADERS` (number, name, heading, optional), `section_key`, `default_heading`,
  `add_section` (placed by `@HEADERS`, before the custom section).
- **Block order check:** `order_check` (the `plan` type, or a document of no type read as a plan) lists
  each problem as `line <n>: <what>`: the title first, the protocol block opening with its start marker,
  default sections once each in order, numbers only on default sections, structured lines that parse.
- **Review lines:** `finding_parse` / `finding_render`, `fix_parse` / `fix_render`, `@FINDING_STATES`,
  by `index`/`substr` on their fixed separators. Target Files lines live in `AAPP::Doc::Targets`,
  amendment lines in `AAPP::Doc::Ledger`.

## Tests
Run: `aapp test doc_plan`

- `t/core/doc_plan.t::test_sub_blocks_keep_fence_items` -> a fence item stays inside its sub-block; a heading in it opens none
- `t/core/doc_plan.t::test_open_questions_skip_fences` -> an unchecked question inside a fence is not listed
- `t/core/doc_plan.t::test_missing_section_placed_by_headers` -> a missing default section is placed by `@HEADERS`, before the custom block; the index equals a fresh read
- `t/core/doc_plan.t::test_order_check_rules` -> a standard plan passes; each rule refuses its fixture (title, protocol start marker, section order, twice, number, own numbered section, Target Files entry); a group plan and a mini plan are not checked by the plan rules
- `t/core/doc_plan.t::test_line_kinds_round_trip` -> findings and fix tasks render and parse back unchanged; a decline reason with ` — ` and a quoted `` · `x` · `` read right
- `t/core/doc_plan.t::test_standard_plan_round_trip` -> a standard plan read and saved with no change is byte-identical
- `t/core/doc_plan.t::test_save_outside_lease_dies` -> `AAPP::Doc::Plan` and `AAPP::Doc` save of a plan file without a lease die, the plan untouched; a file outside the plan folders saves
- `t/core/doc_plan.t::test_plan_edit_stale_precondition_writes_nothing` -> `plan_edit` hands the code the plan read fresh; the code returning false writes nothing and leaves no lock
- `t/core/doc_plan.t::test_two_writers_land_in_separate_commits` -> a second writer waits for the first's commit; each commit holds only its own change, and both locks are released
- `t/core/doc_plan.t::test_hand_edit_commit_waits_for_holder` -> an approved plans commit of a hand edit waits while another command holds the file, then commits the edit as found
- `t/core/doc_plan.t::test_kit_commit_refuses_hand_edit` -> a kit commit of a plan that held an uncommitted hand edit when its lease was taken refuses, naming the file and `aapp plan commit`; nothing staged or committed
- `t/core/doc_plan.t::test_moved_plan_checked_at_origin` -> a plan edited by hand, then moved by the kit, is refused at the commit: its start is checked against the path it was committed at
- `t/core/doc_plan.t::test_hand_edit_during_command_refused` -> an edit after the kit's write, of the same size and mtime, refuses the commit (the lock compares content)
- `t/core/doc_plan.t::test_foreign_write_inside_lease_refused` -> a write by anything else during the lease refuses the holder's next write, naming the file
- `t/core/doc_plan.t::test_end_restores_and_releases` -> a command dying after its write leaves the plan as before and its lock released
- `t/core/doc_plan.t::test_forked_child_leaves_parent_leases` -> a forked child that exits normally leaves its parent's write and lease standing
- `t/core/doc_plan.t::test_killed_holder_recovered_from_git` -> a killed holder's tracked plan is restored from its last commit by the next lock, which says so and then writes
- `t/core/doc_plan.t::test_killed_create_recovered_by_unlink` -> a killed holder's created, never committed plan is removed by the next lock, not restored from git
