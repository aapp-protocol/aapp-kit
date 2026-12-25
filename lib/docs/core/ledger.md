# ledger

`AAPP::Ledger`: the ledger base. It reads the rows of a Markdown table under a heading and the list
lines of a section, and writes one row or one line per call. Plain Perl over the built-in `open`, no
`AAPP::Doc` layer. It knows no ledger type, no path, no column name and no line format: the type modules
(`AAPP::Ledger::*`) do.

- **Tables:** a table is a header line, a separator line and its rows, under a heading (`rows`,
  `each_row`, `find`; the file's only table when the heading is undef, refused when there are several).
  The table ends at its first line not starting with `|`; the section at the next heading of any level.
  A heading matches by name: a leading emoji, on the heading or in the name asked for, is decoration.
  A row is a hash by header name, in file order (a caller that lists newest first reverses them); a
  cell the row lacks is `''`; an escaped `\|` stays in its cell. `column` gives a column's position by
  header name, refused when the header lacks it.
- **Cells:** `cell_text` (a link's text in place of the link, backticks taken off; `find` compares by
  it), `cell_link` (the first link's target), `cell_render` (every bare `|` escaped).
- **Row writes, one per call:** `append` (at the table's end: one `print` when the table ends the file,
  else the file rewritten), `replace` (the first row whose cells equal the given row's; cells not given
  keep their text), `remove`. `column_add` adds a last column (its name in the header, `:---` in the
  separator, an empty cell in each row; refused when the table has it). A row is rendered `| a | b |`,
  its cells in header order, a missing one empty; a cell naming no column is refused.
- **List sections:** `lines` (the section's `- …` lines as text), `line_add` (before the first line the
  type's sub matches, else after the section's last list line, else under the heading), `line_replace`,
  `line_remove` (the first list line the sub matches). The base never splits a line into fields.
- **Leased writes:** every write leases the file in the `ledgers` domain (`AAPP::Lease`), reads it fresh,
  applies its one change, writes it in place (the identity the lease is keyed on kept) and stamps the
  lease; a file another command holds is waited for, then refused (`RETURN_FAIL`, the holder named). A
  command that ends without its commit has the file restored. Reads never lease.
- **Fail closed:** `die "System: ..."` on an I/O error; `die "AAPP: ..."` on a missing heading, table,
  column, row or line, or a malformed row.

## Tests
Run: `aapp test ledger`

- `t/core/ledger.t::test_reads_each_ledger` -> the archive ledger's two tables by heading, a release ledger, the aborted ledger, `ISSUES.md` (an escaped pipe kept, a missing `Branch` cell empty) and the issues archive read as hashes by header name in file order; `find` by cell text; `each_row` stops; `column` by name
- `t/core/ledger.t::test_read_refusals` -> several tables and no heading, a missing heading, no table, a missing column, a row wider than its header, a row not closed by `|` (`AAPP:`) and a missing file (`System:`) each die, saying which
- `t/core/ledger.t::test_cells` -> `cell_text` takes off a link and backticks, `cell_link` gives the target or undef, `cell_render` escapes a bare pipe and keeps an escaped one
- `t/core/ledger.t::test_one_row_writes` -> `append` to a table that ends the file adds one line and keeps the rest byte for byte; to a table in the middle, at its end with missing cells empty; `replace` keeps the cells not given; `remove` keeps the rest in order; a row gone or a cell naming no column is refused; no lease is left
- `t/core/ledger.t::test_column_add` -> a last column added to the header, the separator and every row of a table in the middle of the file, the other lines byte for byte; an append then fills it; a column the table has already is refused; no lease is left
- `t/core/ledger.t::test_list_sections` -> `lines` of a queue level in order and of an empty one; `line_add` at the end, before the matched line and under the heading of an empty section; `line_replace` and `line_remove` on the matched line; no match and a missing heading are refused
- `t/core/ledger.t::test_headings_match_by_name` -> a section or table is found by its heading's name: a name without the emoji finds a heading with one, another emoji or none on either side finds the same section; a write keeps the heading as the file has it; the name matches whole
- `t/core/ledger.t::test_write_reads_fresh` -> a write applies to the file as it is at the write; a second write in one command reads the first one's result
- `t/core/ledger.t::test_rewrite_whole_file` -> `rewrite` applies a whole-file change to the file as it is now, under its lease in `ledgers`; a change that returns nothing writes nothing; the lease is released after the call
- `t/core/ledger.t::test_command_without_commit_restores` -> a command dying after its write leaves the ledger as before and its lease released; a command that commits keeps its row and the commit releases the lease
- `t/core/ledger.t::test_held_ledger_refused_after_wait` -> a ledger another process holds is waited for, then the write is refused naming the holder, nothing written
