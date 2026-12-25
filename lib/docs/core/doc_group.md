# doc_group

`AAPP::Doc::Group` (`use parent 'AAPP::Doc::Body'`): the group type's body. `AAPP::Doc::Head` reads a
group plan (`plan_read`, `from_text`) into this module and owns its doc header and protocol line
(`lib/docs/core/doc_head.md`); `AAPP::Doc::Body` its sections by name (`lib/docs/core/doc_body.md`);
decision lines come from `AAPP::Doc::Ledger`. This
module adds what a group plan holds. `AAPP::Doc::Group->group_doc($file)` gives the file's document
when it is a group, else an empty group document (landing `feature`, no landing branch, no members).

- **Sections:** `@SECTIONS`, the group's default sections in their order (Goal, Shared Decisions,
  Members & Order, Architecture & Codemap, Blast Radius, Open Questions, Amendments Ledger, Change Log),
  given as `section_table`; `checked_types` is `group`. `AAPP::Doc::Body`'s `section_key`,
  `default_heading`, `add_section` and section check read them. `chapter($name)` gives a chapter's lines (`header`, `goal`,
  `decisions`, `members_order`, `architecture_codemap`, `blast_radius`, `open_questions`, `ledger`,
  `change_log`).
- **Members:** a member line of `## 3. Members & Order` is `<n>. **P-<id>** (`<file>`): <text>`, read by
  `member_parse` and written by `member_render` on their separators (`index`/`substr`).
  `members_order` gives `{ order, n, id, number, file, slug, description }` in their order;
  `header_members` (`AAPP::Doc::Head`'s) the `* **Members:**` IDs; `sync_members` writes that item from §3;
  `add_member($pid, $file, $where, $anchor, $text)`, `reorder_member($pid, $where, $anchor)` and
  `remove_member($pid)` (`$where`: `top`, `last`, `before`, `after`) renumber the lines and sync the
  item, returning `(RETURN_OK, '')` or `(RETURN_FAIL, $message)` with the document unchanged.
- **Architecture & Codemap (P-175):** `docs_sections($file)` gives the fenced sections under `### <file>`,
  each `{ heading, lines, base }`; `docs_removals` the `### Remove` lines (`` - `<file>` · § <heading> ``), each
  `{ file, heading, base }`, and the lines there it cannot read. `base` is the base line's value (`new`, or
  `<commit> <checksum>`, read by `base_parse`), `''` without a readable one. `set_docs_base($file, $heading,
  $base)` and `set_docs_section($file, $heading, \@lines)` write one entry, the rest byte-identical.
  `docs_split` gives the entries keyed by file and heading (`{ type, file, heading, text, base }`) and
  the lines around them; `parts_beside_docs` the document's parts as text, that section reduced to those
  lines: the design lock and `aapp group refresh` compare two states of a plan entry by entry.
- **Specification:** everything above `<!-- AAPP-GROUP-SPEC:END -->`. `render_spec` gives it with
  `## Approved Decisions` and the ledger's decision lines (`decision_lines`) after it, never a request
  line or the change log; `spec_data` the same as `goal`, `shared_decisions`, `members`,
  `architecture_and_codemap`, `decisions`. Both refuse a plan without the delimiter.
- **Block order check:** `AAPP::Doc::Body::order_check` (group type only): the head check (a non-empty
  Landing value is one of `@AAPP::Doc::Head::LANDINGS`, `feature` or `parent`, matched exactly) and the
  body's section check; a group has no `lines_check` of its own. Each problem is `line <n>: <what>`.
  `landing` and `landing_branch` are `AAPP::Doc::Head`'s.

## Tests
Run: `aapp test doc_group`

- `t/core/doc_group.t::test_type_from_title` -> a title starting `Group Plan P-` gives the group type; `Plan P-` does not
- `t/core/doc_group.t::test_head_fields_in_definition_order` -> `Feature Branch`, `Landing` and `Members` read and render in the declared order, the protocol line last
- `t/core/doc_group.t::test_landing_field_parses_and_renders` -> `* **Landing:** parent` reads back as an item after `Base`; a round trip writes the same bytes
- `t/core/doc_group.t::test_landing_missing_written_empty` -> a group without the Landing line reads no value; save writes the mandatory item empty, and the block check passes it
- `t/core/doc_group.t::test_landing_unknown_value_refused` -> the group block check refuses a Landing value outside the allow-list, naming both values
- `t/core/doc_group.t::test_chapters_by_name` -> each chapter (goal, decisions, members & order, architecture & codemap, blast radius, open questions, ledger, change log) is found by name; `header` is the head block
- `t/core/doc_group.t::test_members_order_records` -> §3 entries parse to order, id, number, slug and description
- `t/core/doc_group.t::test_add_member_positions` -> `before`, `after`, `top`, `last` place the member, renumber and sync the header; an unknown anchor or a member added twice is refused, the document unchanged; a first member goes after the section's text
- `t/core/doc_group.t::test_reorder_renumbers` -> a moved member renumbers §3 and syncs the header; an unknown anchor keeps the order; a removed member leaves both
- `t/core/doc_group.t::test_sync_members_header` -> `* **Members:**` follows §3
- `t/core/doc_group.t::test_fixed_forms_without_regex` -> member lines, the Members field and decision lines parse on their separators; a member line renders back unchanged; other lines are no member line
- `t/core/doc_group.t::test_block_order_rules` -> a standard group passes; out of order, twice, a wrong number, a number on an unnumbered default section, a numbered own section and a missing section are refused; a heading inside a fence is text
- `t/core/doc_group.t::test_nested_fences` -> a four-backtick fence holding a three-backtick block stays one fence in a group's Architecture & Codemap
- `t/core/doc_group.t::test_docs_sections_by_file` -> `docs_sections` gives each fenced section under its file with its heading, text and base; `No changes.` gives none; a base line that does not parse counts as none
- `t/core/doc_group.t::test_docs_removals_parse` -> `docs_removals` reads each `### Remove` line with its file, its heading (backticks and ` · ` in it kept) and its base; an unknown file or a line without a heading is given as unreadable
- `t/core/doc_group.t::test_set_docs_base_writes_above` -> `set_docs_base` writes or replaces the base line above a section and above a removal line, the rest byte-identical; an entry not there answers 0
- `t/core/doc_group.t::test_set_docs_section_replaces_fence_body` -> `set_docs_section` writes the text inside the fence, the rest byte-identical; a text holding the fence's own marker stays one section
- `t/core/doc_group.t::test_render_spec_stops_at_delimiter` -> `render_spec` holds nothing after `<!-- AAPP-GROUP-SPEC:END -->`; a plan without it is refused, the delimiter named
- `t/core/doc_group.t::test_render_spec_appends_decisions` -> the D lines follow the spec; R lines and the change log never; `spec_data` gives the same
- `t/core/doc_group.t::test_group_landing_and_branch` -> `landing` gives the Landing value (`feature` when there is none); `landing_branch` the Feature Branch under `feature`, the branch Base records under `parent`, undef for a group not started
- `t/core/doc_group.t::test_plan_type` -> `AAPP::Doc::Head->plan_doc` gives the type its title names: `group`, `miniplan` (issue fix), `amendment`, `plan`; a direct call on fixture files
