# group_docs

`AAPP::GroupDocs` (functions): a group's `## Architecture & Codemap` against the files it changes. It reads the group plan only through `AAPP::Doc::Group` (`lib/docs/core/doc_group.md`).

- **Entries:** a section the group takes over (a fence) and a section it removes (a `### Remove` line). A taken-over section is found in the file by its whole heading line; a removal by that line, else by level and name (glyph and number left out), never a heading the plan takes over.
- **Base line:** `<!-- aapp-base: <commit> <checksum> -->` (the commit the section was read from) or `new`.
- **Stale:** the base no longer matches the file: the section changed, a `new` one is there now, a based one is gone, or a removal's name became ambiguous. A removal already gone is not stale.
- `group_docs_stamp($plan, $file, $text, $commit)`, `group_docs_check($doc, $file, $text)`, `group_docs_apply($plan, $file, $path)`: the base lines, the check, and the landing (removals first).
- `held_sections($doc)`, `stale_sections($doc, \%sources)`, `section_text($entry, $text)`: what a group holds, what is stale, and an entry's section in a text.
- `group_docs_refresh($committed, $doc, \%sources, $base_of)`: brings the stale sections of the plan on disk up to date; which ones is read from the committed plan.

## Tests
Run: `aapp test group_docs`

- `t/core/group_docs.t::test_base_lines_recorded_for_new_sections` -> `group_docs_stamp` records the commit and the target section's checksum above a replacing fence and `new` above an added one; stamping again changes nothing
- `t/core/group_docs.t::test_apply_replaces_adds_and_reports` -> `group_docs_apply` replaces a section by heading, whole, adds a new heading at the end and reports `replaced:` / `added:`; applying again reports `unchanged:` and leaves the file as it is
- `t/core/group_docs.t::test_no_changes_leaves_files_untouched` -> a file marked `No changes.` is left untouched, with nothing reported
- `t/core/group_docs.t::test_changed_section_refuses` -> a section changed in the file since its base line, or an added heading someone else wrote meanwhile, is refused and the file left as it was; the refusal names the command for the group's status
- `t/core/group_docs.t::test_base_line_records_commit` -> stamping records `<commit> <checksum>` above a taken-over section and `new` above an added one
- `t/core/group_docs.t::test_removal_stamped_and_applied` -> a removal is stamped, then deleted with its subsections at apply, reported `removed:`
- `t/core/group_docs.t::test_removal_refused_when_changed` -> a removal whose section changed since its base refuses, the file left as it was
- `t/core/group_docs.t::test_removal_absent_is_notice` -> a removal whose section is already gone is reported `already gone:`
- `t/core/group_docs.t::test_removal_of_missing_heading_refused` -> stamping a removal of a heading the file lacks, or holds twice, refuses
- `t/core/group_docs.t::test_removal_matched_by_name` -> a removal finds the exact heading line first, else the one of the same level and name; `## X` never finds `### X`
- `t/core/group_docs.t::test_unreadable_removal_refused` -> stamping refuses a `### Remove` line with an unknown file, naming the line
- `t/core/group_docs.t::test_rename_by_glyph_or_number` -> the old heading removed and the new one added in one plan apply in order, and applying again changes nothing: a heading the plan takes over is never a removal's match
- `t/core/group_docs.t::test_removals_only_file_applied` -> a file marked `No changes.` with a `### Remove` line is applied
- `t/core/group_docs.t::test_one_section_one_fate` -> stamping refuses the same heading line taken over and removed, a removal inside a taken-over section, a taken-over section inside a removed one, and one inside another
- `t/core/group_docs.t::test_unparsed_base_line_restamped` -> a base line that does not parse counts as none and is replaced at stamping
- `t/core/group_docs.t::test_held_headings` -> the held sections of a group are its sections and its removals, by file, level and name
- `t/core/group_docs.t::test_refusal_names_command_by_status` -> a stale section names `aapp group refresh <gid>` in development or implemented and `aapp plan commit` before start; a section without a base line gives one message
