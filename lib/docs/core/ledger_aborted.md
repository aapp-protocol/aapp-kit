# ledger_aborted

`AAPP::Ledger::Aborted`: the aborted ledger (`aborted/000-aborted-ledger.md`), a kind of `AAPP::Ledger`.
It owns the aborted row, one parser and one renderer, and its lookups. Its only table holds the rows
oldest first; a new row goes at the end.

- **Row:** `Date Aborted`, `Plan ID`, `Plan File` (a link to the file), `Target Issue`, `Reason`,
  `Commits` (backticked commits joined by `, `, or `none`). `row_parse` turns a row (a hash by header
  name) into `{ date, plan_id, file, link, target_issue, reason, commits }`, the commits a list;
  `row_render` gives the cells back by header name. An escaped `\|` is a `|` in the field. `table` gives
  a new table's header and separator lines. A table lacking a column is refused, naming it.
- **Writes, one row each, leased by the base:** `add` (at the end), `drop` (the row whose `Plan File`
  links the file named; refused when none does).
- **Lookups:** `plans` (parsed, in file order), `find_by_id`, `find_by_slug` (the slug rule of
  `AAPP::Ledger::Archive::slug_match`).
- **Fail closed:** the base's `System:` and `AAPP:` deaths.

## Tests
Run: `aapp test ledger_aborted`

- `t/core/ledger_aborted.t::test_rows` -> the rows parse into their fields in file order (commits as a list, `none` as no commit, an issue target); render gives back the cells of every row; a new table's lines; a table without `Target Issue` refused, naming it
- `t/core/ledger_aborted.t::test_lookups` -> `find_by_id` with and without a row; `find_by_slug` by the exact stem, else every stem holding it
- `t/core/ledger_aborted.t::test_writes` -> `add` puts one row at the end (the pipe escaped, the commits joined); `drop` takes out the row linking the file and refuses a file no row links; no lease is left
- `t/core/ledger_aborted.t::test_matches_todays_code` -> equivalence with today's code (`P-171` removes it): `add` writes the row `abort` wrote where `archive_ledger_add` puts it; `drop` drops the row `_aborted_ledger_drop` drops
