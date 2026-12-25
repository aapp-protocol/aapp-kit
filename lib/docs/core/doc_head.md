# doc_head

`AAPP::Doc::Head` (`use parent 'AAPP::Doc'`): the one reader of plan documents and their head. Line 1
(the title) gives the document's type and the module that reads it; the lines under the title are the
doc header; the protocol marker ends it. The body belongs to `AAPP::Doc::Body`
(`lib/docs/core/doc_body.md`) and the type's module.

- Types (`@TYPES`, `type_of_title`, `type`, `type_module`): a title starting `Plan P-` is a `plan`,
  `Group Plan P-` a `group`, `Issue Fix #` a `miniplan`, `Amendment ` an `amendment` (glyph removed).
  `plan`, `miniplan` and `amendment` are read by `AAPP::Doc::Plan`, `group` by `AAPP::Doc::Group`
  (each loaded only when read); any other title by the module called with no type, `AAPP::Doc::Body`
  when that is `AAPP::Doc::Head`.
- `plan_read($file)` / `from_text($text, $file)`: `(RETURN_OK, $doc)`, or `(RETURN_FAIL, $message)` for
  a file it cannot read, malformed UTF-8, or a typed document whose doc header is not followed by its
  protocol marker (a line starting `<!-- AAPP-PROTOCOL`: the plan's START/END pair, the other types'
  version line).
- The doc header (`@DOC_HEADER`, one ordered list for the four types: each item's name and, per type,
  whether it belongs to it and whether it is mandatory) is private to this module. `header($name)` gives
  a value; `header()` the names present, in declared order; `set_header($name, $value)` sets one (undef
  removes an optional one's value). `doc_header_lines` puts the lines for save: each item of the type in
  declared order, a mandatory one always (`* **<name>:**` when it has no value), an optional one only
  with a value, then the protocol lines. Save only writes them.
- Reading: a doc-header line of a known item gives its value; an unknown line, and any line between the
  doc header and the marker, go first into the custom section (made when missing), in order; empty lines
  there are dropped.
- The protocol block, from the first marker line to the last one before the first `## ` (a doubled or
  misordered pair stays inside it, refused by `marker_pair`): `protocol_lines`, `protocol_version`,
  `marker_pair`, `protocol_fill`, `protocol_filled`, `protocol_empty`; and the custom section live here.
- Value forms of the doc header: `blocked_on_parse` / `blocked_on_render`, `commits_parse` /
  `commits_render`, `base_parse` / `base_render`.
- Header facts, every one here: `plan_id`, `status_slug`, `effective_status`, `in_flight`, `base`,
  `base_branch`, `commits`, `worktree`, `also_closes`, `emergency_hotfixes`, `changelog_decl`, and a
  group's `header_members`, `landing`, `landing_branch` (`@LANDINGS`: `feature`, `parent`).
- `head_check()`: the head part of the block order check (`AAPP::Doc::Body::order_check`): the title
  opens the document; a plan's protocol block opens with its start marker; a group's Landing value is
  one of `@LANDINGS`. Each problem is `line <n>: <what>`.

## Tests
Run: `aapp test doc_head`

- `t/core/doc_head.t::test_reader_blesses_by_type` -> a plan, miniplan and amendment read as `AAPP::Doc::Plan`, a group as `AAPP::Doc::Group`, an unknown title as `AAPP::Doc::Body`
- `t/core/doc_head.t::test_group_read_loads_no_plan_body` -> after reading a group in a fresh process, `AAPP/Doc/Plan.pm` is not in `%INC`
- `t/core/doc_head.t::test_missing_marker_is_malformed` -> a document without a protocol marker after its doc header is refused with an `[ ERROR ]` line
- `t/core/doc_head.t::test_stray_lines_go_to_custom` -> unknown doc-header lines and lines before the marker go first into the custom section, in order; empty lines there are dropped
- `t/core/doc_head.t::test_header_facts` -> the header facts read from a document: `status_slug`, `effective_status` (a blocked plan: the status under `(was …)`), `in_flight`, `also_closes`, `changelog_decl`, `base`, `base_branch`, `plan_id`; `plan_doc` gives an empty document for a missing file, its plan id from the file name
- `t/core/doc_head.t::test_parse_plan_commits` -> `commits()` lists the backticked hashes of the Commits value; `none` and unbackticked entries give nothing
- `t/core/doc_head.t::test_header_getter_and_setter` -> `header($name)` gives a value, `header()` the names present in declared order, `set_header` sets a value
- `t/core/doc_head.t::test_doc_header_lines_write_rule` -> a mandatory item without a value is written empty, an optional one is left out, one line per item, in declared order
- `t/core/doc_head.t::test_save_writes_only` -> a standard plan, group, miniplan and amendment save byte-identical after a read
- `t/core/doc_head.t::test_head_block_fields` -> one line per item, new values in their declared place, a mandatory item taken away written empty, an item of another type refused; the protocol version read
- `t/core/doc_head.t::test_type_from_the_title` -> each of the four titles gives its type, another title none; an amendment's own item stays in its doc header on save
- `t/core/doc_head.t::test_header_values_round_trip` -> Commits, Base and Blocked On values parse and render back unchanged; a doc-header line reads back its value
- `t/core/doc_head.t::test_head_owns_no_body` -> `AAPP::Doc::Head` defines none of the body subs; `AAPP::Doc::Plan` and `AAPP::Doc::Group` are `AAPP::Doc::Body`s with no `section_key` or `order_check` of their own
- `t/core/doc_head.t::test_head_check` -> a missing title, a plan's protocol block without its start marker, and a group's unknown Landing value are each named; standard heads pass
- `t/core/doc_head.t::test_custom_block` -> an unknown doc-header line moves to the custom section unchanged; the marker and `## Custom project additions` are added; a kit section goes before it
- `t/core/doc_head.t::test_protocol_fill_replaces_exactly` -> `protocol_fill` makes everything between the plan's markers the lines between the template's markers; the template's markers are not injected, the plan's stay unchanged, one marker pair after the fill, nothing outside the block changes
- `t/core/doc_head.t::test_protocol_fill_writes_version_line` -> the first injected line is `<!-- AAPP-INVARIANTS <version> -->` with the template start marker's version; the plan's own marker keeps its version
- `t/core/doc_head.t::test_protocol_fill_is_idempotent` -> filling a filled plan gives a byte-identical plan
- `t/core/doc_head.t::test_protocol_refuses_missing_duplicate_or_misordered_markers` -> a missing, duplicated or misordered marker refuses `protocol_fill` and `protocol_empty`, the fault named and the plan unchanged; a template without its marker pair is refused
- `t/core/doc_head.t::test_protocol_empty_keeps_markers` -> `protocol_empty` leaves the two markers with nothing between them
