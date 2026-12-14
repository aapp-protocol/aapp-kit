# doc

`AAPP::Doc`: the parent of the document kinds. It reads a file into blocks (each its own list), edits
them with the forms (insert, append, replace, remove) on one list and its index hash, moves an index
with `index_move`, writes back atomically with `save`, moves a document with `move`, and offers the
markdown selectors (heading, list line, code fence). It knows nothing of what the lines say.

- `doc_read($file)`: the raw list lives in `doc_read` only; lines keep their endings. It prints
  nothing: `(RETURN_OK, $doc)`, or `(RETURN_FAIL, $message)` for a file it cannot read or malformed UTF-8.
- `index_move(\%index, $at, $delta)`: every value `>= $at` moves by `$delta`; a form that removes items
  first drops the keys pointing into the removed range.
- `save`: writes into the file itself (read-write, cut to length: the inode stays); dies for a plan
  file (`is_plan_file`: directly in `current/`, `done/` or `aborted/` of a plans root, not a `000-`
  ledger) unless this process holds its lease; for a file under the plans root it records the hash of
  what it wrote under `AAPP::Paths::doc_hash_dir`, and tells `AAPP::State` to forget the file. It
  returns `(RETURN_OK, '')`, or `(RETURN_ERROR, $message)` when the file cannot be written.
- `move($from, $to)`: renames (the same inode) and carries the recorded hash; a move across file
  systems is refused, never copied. It returns `(rc, $message)`, as `save` does.
- `write_check($plans_dir)`: the plans in `current/` whose text differs from their recorded hash (a
  write outside `save`); a plan with no record is not judged.
- `write_check_report($plans_dir, \%o)`: the one report, for the local hook handler
  `examples/hooks/doc-write-check.sample` (notify mode, on the observers, registered with
  `git config --add aapp.hook.<event> <script>`) and the test sandbox's teardown: a warning per stray
  plan, a line appended to `AAPP_DOC_GATE_LOG` or `doc_gate_log`, the hash warned about kept apart
  (`<store>.warned`) so the same stray write warns once; the recorded hash keeps meaning the last kit
  write or plans commit (`AAPP::CommitEngine::plans_commit` records the committed text). Never refuses.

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
- `t/core/doc.t::test_selectors_skip_fences` -> heading level and name (glyph and number removed), heading number, list line; a line inside a code fence matches no selector
- `t/core/doc.t::test_hash_recorded_and_moved` -> a plan written through `plan_create` has its hash recorded, a file outside the plans root none; `plan_move` keeps the plan's inode and carries the record
- `t/core/doc.t::test_write_check_names_outside_writes` -> a plan written outside save is named; a plan saved, or with no record, is not
- `t/core/doc.t::test_write_check_report_warns_once` -> the report names the event, the plan and the test, appends to the log, and keeps the warned hash so a stray write warns once
- `t/core/doc.t::test_write_check_report_keeps_recorded_hash` -> a reported stray write leaves the recorded hash as it was (the plan is still named as written outside save); another stray write warns again
- `t/core/doc.t::test_handler_warns_never_refuses` -> `examples/hooks/doc-write-check.sample` exits 0 always: silent for a plan with no record, a loud warning naming the verb for a plan written outside save
