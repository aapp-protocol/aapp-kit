# doc_body

`AAPP::Doc::Body` (`use parent 'AAPP::Doc::Head'`): the document body, below the head. `AAPP::Doc::Head`
reads the document and its head (`lib/docs/core/doc_head.md`); this module reads and edits the body's
sections, blocks and sub-blocks. `AAPP::Doc::Plan` and `AAPP::Doc::Group` are its children; a document
of no type is read into it.

- **The section table:** a type's module gives `section_table()` (rows of number or undef, name,
  heading, optional) and `checked_types()` (the types its order check applies to, `''` for a document
  of no type); here both are empty. Written once over the table: `section_key($line)` (a default
  section's name when the heading's name is it or starts with it, else the heading's own name),
  `default_heading($key)` (a class method: `AAPP::Doc::Plan->default_heading('Blast Radius')`),
  `add_section($key)` (placed by its row, before the custom block), and `sections_check()`: each default
  section once, in table order, its number as the table says, the type's own sections without a number
  (the wording names the type), every mandatory section present; each problem `line <n>: <what>`.
- **The block order check:** `order_check()`: nothing for a type outside `checked_types()`; else
  `head_check` (`AAPP::Doc::Head`), `sections_check`, and the type's `lines_check()` (none here).
- **Sections by name:** `section`, `sections`, `section_of_line`, `section_lines`, `section_list`,
  `section_text` (heading included, lines bare), `sub_lines`, `remove_section`, `add_section_before`.
  A section is found by its name, its number and glyph left out.
- **Sub-blocks:** `sub_blocks($name)` reads a section's sub-blocks from its list each call, no memo:
  the items before the first `### `, then one list per level-3 heading; a fence item stays in the
  sub-block it sits in. A sub-block already cut stands as it is; a `### ` line still in the list is cut,
  and a line after a sub-block joins it, as a fresh read nests it. `sub_block`,
  `sub_append`, `add_sub` find and edit one by the start of its name.
- **The one walk:** `AAPP::Doc::Body::body_lines($list)`: a list's lines in order, descending its
  sub-blocks, skipping fence items and other hashes, each as it stands. `sub_lines`, `open_questions`,
  `AAPP::Doc::Targets::has_required_test_files`, `AAPP::Doc::Plan::task_counts` and the `AAPP::Amend`
  claims read through it; readers by position keep their own walks.
- **Checkbox lines:** `AAPP::Doc::Body::checkbox_parse($line)`: a `- [ ]` or `* [ ]` line after any
  indent, ticked by `x` or `X`, dropped by `-`: `{ ticked, dropped, text }`, or undef. A dropped
  box is not ticked; whether it closes a task is `AAPP::Doc::Plan::task_boxes`'s answer.
- **Line edits:** `replace_line`, `remove_line`.
- **Sections every type has:** `open_questions` (unchecked questions, fences skipped), `change_log_add`.

## Tests
Run: `aapp test doc_body`

- `t/core/doc_body.t::test_headings_by_name` -> a section is found by name whatever its number; a plan's own `## 7.` stays apart from `Implementation Review`
- `t/core/doc_body.t::test_level3_inside_their_section` -> level-3 names are found inside their section; the same name in two sections is two sub-blocks
- `t/core/doc_body.t::test_sections_added_and_removed_keep_sub_blocks` -> `default_heading` names a default section's heading; a sub-block cut earlier stays found after a section is added or removed; the index and the custom block equal a fresh read
- `t/core/doc_body.t::test_sub_blocks_keep_fence_items` -> a fence item stays inside its sub-block; a heading in it opens none
- `t/core/doc_body.t::test_open_questions_skip_fences` -> an unchecked question inside a fence is not listed
- `t/core/doc_body.t::test_missing_section_placed_by_headers` -> a missing default section is placed by `@HEADERS`, before the custom block; the index equals a fresh read
- `t/core/doc_body.t::test_extract_plan_section` -> `section_text` finds a section by name and gives it up to the next `## ` heading; a heading inside a fenced block neither starts nor ends a section
- `t/core/doc_body.t::test_sub_blocks_survive_a_copy` -> after `sub_blocks` and `add_sub`, a deep copy finds the same sub-blocks by name, `sub_append` into one succeeds and the copy saves what a fresh read gives
- `t/core/doc_body.t::test_sub_blocks_index_from_the_list` -> `sub_blocks` twice gives the same index; a section already nested is not nested again; no memo is kept
- `t/core/doc_body.t::test_nested_section_reads_as_parsed` -> after `add_sub` and `sub_append` on a group plan, `sub_lines`, `open_questions`, `AAPP::Amend::requests`, `AAPP::Doc::Plan::task_counts` and `AAPP::Doc::Targets::has_required_test_files` give what they give on `text()` read fresh
- `t/core/doc_body.t::test_body_lines_walk` -> `body_lines` descends sub-blocks and skips fence items, lines as they stand
- `t/core/doc_body.t::test_checkbox_parse` -> `- [ ]`, `- [x]`, `- [X]` (indented) and `* [ ]` lines parse; other lines give undef
- `t/core/doc_body.t::test_checkbox_dropped` -> `- [-]` parses dropped and not ticked, its text whole; `- [x]` and `- [ ]` are not dropped
- `t/core/doc_body.t::test_section_table_drives_both_types` -> `section_key`, `default_heading` and `add_section` answer from each type's own table, for a plan and a group; a document of no type has none
