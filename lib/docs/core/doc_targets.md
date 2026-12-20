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
