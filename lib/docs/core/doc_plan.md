# doc_plan

`AAPP::Doc::Plan` (`use parent 'AAPP::Doc'`): the only place that knows what a plan document holds.
`plan_read($file)` cuts a plan, group plan or mini plan into its head block and one block per level-2
heading; the title's name decides the kind (`Plan P-`, `Group Plan P-`, `Issue Fix #`, `Amendment `).

- **Head block:** the title, then every line with `*` at index 0 as a field hash
  (`{ name, value, type }`, parsed with `index`/`substr`), then the protocol entry from the first other
  line to the first level-2 heading. Created / Last Refined and Aborted / Reason share a line, cut and
  joined at ` | `. `field`, `set_field` (a new field goes after the last field before it in the kind's
  order; an empty value removes it), `field_names`, `protocol_lines`, `protocol_version`.
- **Sections:** found by name (glyph and number removed; a default section also by the start of its
  name): `section`, `sections`, `section_lines`, `section_list`, `add_section` (placed by `@HEADERS`,
  before the custom block), `remove_section`, `default_heading`, `sub_blocks` / `sub_block` (level-3
  sub-blocks of a section).
- **Custom block:** `<!-- AAPP-CUSTOM -->` to the end; `save` moves a field the kind does not define
  there as its raw line, adding the marker and `## Custom project additions` when missing.
- **Block order check:** `order_check` (plan kind only) lists each problem as `line <n>: <what>`.
- **Line kinds:** `field`, `target`, `finding`, `fix`, `request`, `decision`, `deviation` (`_parse` and
  `_render` each), `commits` (the Commits field: hashes only) and `base` (the Base field: the hash and
  the branch it was taken from), all by `index`/`substr` on their fixed separators.

## Tests
Run: `aapp test doc_plan`

- `t/core/doc_plan.t::test_headings_by_name` -> a section is found by name whatever its number; a plan's own `## 7.` stays apart from `Implementation Review`
- `t/core/doc_plan.t::test_level3_inside_their_section` -> level-3 names are found inside their section; the same name in two sections is two sub-blocks
- `t/core/doc_plan.t::test_sub_blocks_keep_fence_items` -> a fence item stays inside its sub-block; a heading in it opens none
- `t/core/doc_plan.t::test_open_questions_skip_fences` -> an unchecked question inside a fence is not listed
- `t/core/doc_plan.t::test_missing_section_placed_by_headers` -> a missing default section is placed by `@HEADERS`, before the custom block; the index equals a fresh read
- `t/core/doc_plan.t::test_sections_added_and_removed_keep_sub_blocks` -> `default_heading` names a default section's heading; a sub-block cut earlier stays found after a section is added or removed; the index and the custom block equal a fresh read
- `t/core/doc_plan.t::test_head_block_fields` -> fields in their order, Created / Last Refined and Aborted / Reason cut and joined at ` | `, a new field placed by the kind's order, a removed field gone; the protocol version read
- `t/core/doc_plan.t::test_kind_from_the_title` -> each of the four titles gives its kind; another title none; a mini plan's own field stays in its head block on save
- `t/core/doc_plan.t::test_custom_block` -> a field outside the definition moves to the custom block unchanged; the marker and `## Custom project additions` are added; a kit section goes before the block
- `t/core/doc_plan.t::test_order_check_rules` -> a standard plan passes; each rule refuses its fixture (title, stray line, protocol marker, field order, missing field, section order, twice, number, own numbered section, Target Files entry); a group plan and a mini plan are not checked
- `t/core/doc_plan.t::test_protocol_fill_replaces_exactly` -> `protocol_fill` makes everything between the plan's markers the lines between the template's markers; the template's markers are not injected, the plan's stay unchanged, one marker pair after the fill, nothing outside the block changes
- `t/core/doc_plan.t::test_protocol_fill_writes_version_line` -> the first injected line is `<!-- AAPP-INVARIANTS <version> -->` with the template start marker's version; the plan's own marker keeps its version
- `t/core/doc_plan.t::test_protocol_fill_is_idempotent` -> filling a filled plan gives a byte-identical plan
- `t/core/doc_plan.t::test_protocol_refuses_missing_duplicate_or_misordered_markers` -> a missing, duplicated or misordered marker refuses `protocol_fill` and `protocol_empty`, the fault named and the plan unchanged; a template without its marker pair is refused
- `t/core/doc_plan.t::test_protocol_empty_keeps_markers` -> `protocol_empty` leaves the two markers with nothing between them
- `t/core/doc_plan.t::test_line_kinds_round_trip` -> every line kind (a correction included) renders and parses back unchanged; a correction line is no request and a request line no correction; a decline reason with ` — ` and a quoted `` · `x` · `` read right; a request line has no `· for P-<n>` part
- `t/core/doc_plan.t::test_correction_line_round_trip` -> a correction line with `files 3` and three paths parses and renders back byte-identical: date, requester (`P-<n>` or `—`), count, paths, reason, state
- `t/core/doc_plan.t::test_correction_count_mismatch_fails` -> `files 3` with two or four paths, `files 0`, no `files` part, no state or no reason: the line does not parse
- `t/core/doc_plan.t::test_correction_states` -> `requested`, `approved`, `committed`, `landed `<sha>``, `refused · <reason>`, `withdrawn · <reason>` parse and render back
- `t/core/doc_plan.t::test_correction_backticks_in_reason` -> a backtick in the reason leaves the paths unchanged
- `t/core/doc_plan.t::test_ledger_number_forms` -> `73`, `R73`, `r73`, `73..75`, `all` for series `R`; `1`, `C1`, `c1` for `C`; anything else names nothing; nothing printed; a direct call on text
- `t/core/doc_plan.t::test_request_line_has_no_owner_part` -> `· for P-111` in a line is read as part of the summary; the request has no owner key, and an owner given is never written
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
