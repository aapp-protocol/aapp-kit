# doc

`AAPP::Doc`: the parent of the document types. It reads a file into blocks (each its own list), edits
them with the forms (insert, append, replace, remove) on one list and its index hash, moves an index
with `index_move`, writes back atomically with `save`, moves a document with `move`, and offers the
markdown selectors (heading, list line). It knows nothing of what the lines say.

- The fence rule: an opener is up to three spaces, then three or more backticks or tildes; only the same
  character, at least as many, then spaces, closes it; an unclosed fence runs to the end. No public
  function exposes it: fences are seen as items.
- `cut_sections(\@raw, $stop)`: moves the raw list's lines into the head lines (up to the first `## `
  outside a fence), one block per `## ` outside a fence, and from the stop line (outside a fence) to the
  end one block, uncut; it returns that block's order, or undef. In a `## ` block each fence is one item,
  `{ kind => 'fence', lines }`, which `render_item` renders as read. Keys come from `section_key`, the
  heading's name by default; a type overrides it.
- `line_number($order, $i, ...)`: the file line an item starts on; a fence item or a sub-block counts all
  its lines, and a further index descends into a sub-block.
- `heading_section(\@lines, $heading)` / `heading_replace(\@lines, $heading, \@body)`: the section of any
  markdown file under that exact heading, on the fence rule, up to the next heading of the same or a
  higher level (heading line included): the lines, or undef; the first such section replaced, 1, or 0
  when the heading is absent.

- `doc_read($file)`: the raw list lives in `doc_read` only; lines keep their endings. It reads the file
  every time and reuses the document `AAPP::Cache` kept for the same text, when of the module its reader
  gives; else it parses and keeps the result. It prints nothing: `(RETURN_OK, $doc)`, or
  `(RETURN_FAIL, $message)` for a file it cannot read or malformed UTF-8.
- `index_move(\%index, $at, $delta)`: every value `>= $at` moves by `$delta`; a form that removes items
  first drops the keys pointing into the removed range.
- `save`: writes into the file itself (read-write, cut to length: the inode stays); dies for a plan
  file (`is_plan_file`: directly in `current/`, `done/` or `aborted/` of a plans root, not a `000-`
  ledger) unless this process holds its lease. `AAPP::Cache` drops the file's lines and keeps the
  document as written, so the next read needs no parse; a failed write drops both. It returns
  `(RETURN_OK, '')`, or `(RETURN_ERROR, $message)` when the file cannot be written.
- `move($from, $to)`: renames (the same inode); `AAPP::Cache` drops both paths. A move across file
  systems is refused, never copied. It returns `(rc, $message)`, as `save` does.

## Tests
Run: `aapp test doc`

- `t/core/doc.t::test_forms_move_the_index` -> insert, replace, remove and append splice one list; `index_move` moves only values at or above its point; keys of a removed range leave the index; a sub-list takes the same forms
- `t/core/doc.t::test_index_equals_fresh_scan` -> after every form the index hash equals a fresh scan of the list, and the other lists are untouched
- `t/core/doc.t::test_read_keeps_no_raw_list` -> a read document holds its file, line ending and blocks only; its lines are the file's lines
- `t/core/doc.t::test_round_trip_byte_identical` -> a document read and saved with no change is byte-identical: a final newline, none, CRLF endings
- `t/core/doc.t::test_save_writes_in_place` -> save writes into the file itself, cutting the old tail away: the file keeps its inode and no temporary file is made
- `t/core/doc.t::test_move_keeps_inode` -> `move` renames: the moved file keeps its inode and leaves its old path
- `t/core/doc.t::test_move_across_filesystems_refused` -> a move to another file system is refused, nothing copied, the file left where it was
- `t/core/doc.t::test_malformed_utf8_refused` -> a file that is not valid UTF-8 is refused with its message, never read with replacements
- `t/core/doc.t::test_selectors_skip_fences` -> heading level and name (glyph and number removed), heading number, list line; a fence is one item, so a line inside it matches no selector
- `t/core/doc.t::test_fence_closes_only_on_its_own_marker` -> a four-backtick fence holding a three-backtick block, a tilde fence holding backticks and a backtick fence holding tildes each stay one fence; up to three spaces before a marker, four open nothing
- `t/core/doc.t::test_heading_inside_inner_block_cuts_nothing` -> a `## ` and a `### ` line inside an inner block of a longer fence start no block and no sub-block
- `t/core/doc.t::test_unclosed_fence_runs_to_end` -> no heading after an unclosed opener is read
- `t/core/doc.t::test_fence_is_one_item_round_trip` -> each fence is one item of its block; read and save is byte-identical
- `t/core/doc.t::test_cut_stops_at_stop_line` -> from the stop line (outside a fence) to the end is one block; a `## ` after it cuts nothing; a stop line inside a fence stops nothing
- `t/core/doc.t::test_default_section_key` -> without a type's override, a block's key is the heading's own name
- `t/core/doc.t::test_line_number_counts_items` -> a line after a fence item and inside a sub-block gets its file line number
- `t/core/doc.t::test_title_getter_and_setter` -> `title()` gives line 1's text, `set_title` rewrites it
- `t/core/doc.t::test_heading_section_any_level` -> a `###` and a `####` section end at the next heading of the same or a higher level; an absent heading gives undef
- `t/core/doc.t::test_heading_section_skips_fences` -> a heading line inside a fence (a four-backtick fence holding a three-backtick block included) neither starts nor ends a section
- `t/core/doc.t::test_heading_replace_in_place` -> the first section under the heading is replaced, the lines around it unchanged; an absent heading changes nothing and gives 0
