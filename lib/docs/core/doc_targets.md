# doc_targets

`AAPP::Doc::Targets` (functions): the Blast Radius lines of every plan document, one parser and one
renderer each, by `index` / `substr`.

- `target_parse($line)` / `target_render(\%entry)`: a Target Files or Out of Bounds line
  (`- [ ] \`<path>\` -> <why>`, an optional marker of `@TARGET_MARKERS` first); `target_path($line)` its
  path alone.
- `owner_target_parse($line)`: a ticked Target Files line an owner wrote for a landed request
  (`- [x] \`<path>\` -> R<n> (by P-<id>)`).
- `$TARGETS_HEADING`, `$OOB_HEADING`: the two sub-block headings as the template and the mini plans write
  them.

## Tests
Run: `aapp test doc_targets`

- `t/core/doc_targets.t::test_target_lines_round_trip` -> through `AAPP::Doc::Targets`, Target Files and Out of Bounds lines parse and render back unchanged, and an owner's landed target line parses
- `t/core/doc_targets.t::test_blockquote_not_parsed` -> a path in a `>` line under Target Files is not a target
- `t/core/doc_targets.t::test_foreign_subsection_ends_region` -> any other heading, at any depth, ends the Target Files region
- `t/core/doc_targets.t::test_foreign_heading_after_oob` -> a heading after Out of Bounds ends both regions
- `t/core/doc_targets.t::test_required_test_files_is_parsed` -> paths under Required Test Files are targets, ticked or not
- `t/core/doc_targets.t::test_required_tests_checklist_not_parsed` -> the Required Tests checklist and a near-miss heading grant nothing
- `t/core/doc_targets.t::test_new_file_marker_skipped` -> a backticked marker (`NEW FILE`, `MODIFY`, `DELETE`, `ADD`, `REPLACE`) is skipped for the path after it
- `t/core/doc_targets.t::test_fenced_example_not_parsed` -> headings and paths inside a fenced block are not parsed
- `t/core/doc_targets.t::test_heading_outside_section4_not_parsed` -> target headings count only inside `## 4.`
- `t/core/doc_targets.t::test_oob_paths_parsed` -> `paths($doc, 'oob')` lists Out of Bounds paths and globs, never quoted prose or later sections
- `t/core/doc_targets.t::test_parse_required_test_files` -> `paths($doc, 'req_files')` lists the Required Test Files only
