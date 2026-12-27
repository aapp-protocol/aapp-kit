# ledger_issues

`AAPP::Ledger::Issues`: the issue ledgers (`ISSUES.md`, `done/000-issues-archive.md`, a release's issues
archive, the archive's overflow), a kind of `AAPP::Ledger`. It owns the active row and the archive row,
one parser and one renderer each, the writes and the lookups. Each file is one table. Rows are held
oldest first; a new row goes at the end.

- **Active row:** `#`, `Sev`, `Type`, `Date`, `Location`, `Symptom / Problem`, `Target Plan / Fix`,
  `Status`, `Branch`. `active_parse` gives `{ id, sev, type, date, location, symptom, link, status,
  branch }` (the id its body, `312`; severity, type and branch without backticks; location, link and
  status as written; the symptom with its escaped pipes back to `|`). `active_render` gives the cells by
  header name.
- **Archive row:** the observation, then the resolution: `#`, `Sev`, `Type`, `Date Opened`, `Location`,
  `Symptom / Problem`, `Date Resolved`, `Target Commit / Release`, `Plan / Resolution Summary`, `Branch`.
  `archive_parse` gives `{ id, sev, type, opened, location, symptom, resolved, commit, summary, branch }`;
  `archive_render` the cells (the commit backticked). Location and symptom take the active row's cell
  form, one parser and one renderer for both tables. `parse` picks the kind by the table (an active row
  has a `Status` cell). A row whose table lacks a column of its kind is refused, naming it.
- **Branch:** the column is optional. The first write that names a branch adds it, last
  (`AAPP::Ledger::column_add`); an empty branch adds nothing.
- **New tables:** `active_table` and `archive_table` give the header and separator lines.
- **Lookups:** `issues` (parsed, in file order), `find($file, $id)` (the id as written, `312`, `#312`,
  `` `#312` ``, normalised through `AAPP::IssueId::issue_id_normalize`; undef when there is no row), `ids`
  (bodies, in file order), `has_schema` (1 when the table has every active column but the optional
  `Branch`, else 0, a file without a table included), `resolved` (active rows whose `Status` names no active status), `branch_of`
  (undef when the row names none), `branch_map` (`[id, branch]` of the rows that name one). Each reads
  one file; a caller that looks in several (the archive, its overflow, the releases') asks each.
- **Writes, one row each, leased by the base:** `add($file, $cells)` (at the end); `set_cell($file, $id,
  $column, $value)` (only the cells that change over a row's life: `Target Plan / Fix`, `Status`,
  `Branch`, `Target Commit / Release`); `replace($file, $id, $cells)` (the row becomes the cells given);
  `drop($file, $id)`; `archive($active, $archive, $id, { date, commit, summary })` (the row added at the
  end of the archive with its observation and branch, then taken out of the active table; the summary
  `Direct fix (no plan)` with a commit, `Closed (no commit)` without; past `aapp.issueArchiveMax` rows the oldest move,
  one by one, to the end of the overflow, created with the archive's head). A write never touches the
  work queue (`AAPP::Ledger::IssueQueue`). An id with no row, or a cell that does not change, is refused.
- **Fail closed:** the base's `System:` and `AAPP:` deaths; a malformed id dies.

## Tests
Run: `aapp test ledger_issues`

- `t/core/ledger_issues.t::test_rows` -> an active row with an escaped pipe and an archive row (its observation with an escaped pipe) parse into their fields and render back; a table without `Branch`; `parse` picks the kind; a row missing a column refused, an archive row without the observation too; the new-table lines
- `t/core/ledger_issues.t::test_lookups` -> `issues` in file order; `find` by each written form and undef for none; `ids` of the active ledger and a release archive; `resolved`; `branch_of` and `branch_map`; a malformed id refused
- `t/core/ledger_issues.t::test_has_schema` -> `has_schema`: a ledger with every active column, and one without `Branch`, give 1; a table missing `Location`, and a file without a table, give 0
- `t/core/ledger_issues.t::test_writes` -> `add` at the end, an archive row's symptom pipe escaped; a branch added to a table without `Branch` adds the column, an empty one does not; `set_cell` of `Status`, of `Branch` on a table without it, empty `Branch` there writing nothing; `replace`; `drop`; an observation cell and an id with no row refused; no lease is left
- `t/core/ledger_issues.t::test_archive_and_overflow` -> `archive` adds the row at the end of the archive with its observation and branch (the column added) and the default summaries, takes it out of the active table and leaves the work queue; past `aapp.issueArchiveMax` the oldest rows move to the end of a new overflow with the archive's head, observation kept, then of the existing one
