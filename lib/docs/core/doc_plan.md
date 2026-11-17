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
- `t/core/doc_plan.t::test_missing_section_placed_by_headers` -> a missing default section is placed by `@HEADERS`, before the custom block; the index equals a fresh read
- `t/core/doc_plan.t::test_sections_added_and_removed_keep_sub_blocks` -> `default_heading` names a default section's heading; a sub-block cut earlier stays found after a section is added or removed; the index and the custom block equal a fresh read
- `t/core/doc_plan.t::test_head_block_fields` -> fields in their order, Created / Last Refined and Aborted / Reason cut and joined at ` | `, a new field placed by the kind's order, a removed field gone; the protocol version read
- `t/core/doc_plan.t::test_kind_from_the_title` -> each of the four titles gives its kind; another title none; a mini plan's own field stays in its head block on save
- `t/core/doc_plan.t::test_custom_block` -> a field outside the definition moves to the custom block unchanged; the marker and `## Custom project additions` are added; a kit section goes before the block
- `t/core/doc_plan.t::test_order_check_rules` -> a standard plan passes; each rule refuses its fixture (title, stray line, protocol marker, field order, missing field, section order, twice, number, own numbered section, Target Files entry); a group plan and a mini plan are not checked
- `t/core/doc_plan.t::test_line_kinds_round_trip` -> every line kind renders and parses back unchanged; a decline reason with ` — ` and a quoted `` · `x` · `` read right
- `t/core/doc_plan.t::test_standard_plan_round_trip` -> a standard plan read and saved with no change is byte-identical
