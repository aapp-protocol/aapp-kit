# ledger_archive

`AAPP::Ledger::Archive`: the archive ledger (`done/000-archive-ledger.md`) and each release's ledger
(`release/<tag>/000-archive-ledger.md`), a kind of `AAPP::Ledger`. It owns the plan row and the release
row, one parser and one renderer each, the tables they live in and the lookups. Rows are held oldest
first; a new row goes at the end of its table.

- **Plan row:** `Date Completed`, `Plan ID`, `Plan File` (a link to the file: the file name, or
  `plans/<file>` in a release's ledger), `Target Issue`, `Verification Commit`, `Impact Summary
  (Repo-Relative)`. `plan_row_parse` turns a row (a hash by header name, as the base reads it) into
  `{ date, plan_id, file, link, target_issue, commit, summary }`; `plan_row_render` gives the cells
  back by header name, the base writing them in the header's order. An escaped `\|` is a `|` in the
  field; the base escapes it again on write.
- **Release row:** `Release`, `Release Date`, `Tag Ledger` (the link `AAPP::Paths::release_ledger`
  gives, relative to the archive ledger), `Plans`, `Issues`, `Verification Commit`, `Impact Summary`
  (`Release milestone <tag>` unless given); `release_row_parse`, `release_row_render`.
- **Tables:** plan rows under `⚡ Current Unreleased Cycle` in the archive ledger (the file
  `AAPP::Paths::archive_ledger` names for the file's plans root), the only table of a release's ledger;
  release rows under `🏷️ Shipped Releases`. `plan_table` and `release_table` give a new table's header
  and separator lines. A table lacking a column the row kind needs is refused, naming the column.
- **Writes, one row each, leased by the base:** `plan_add`, `plan_commit_swap` (the row of a plan id
  names a new commit; refused when no row has the id or its commit is not the old one), `release_add`,
  `unreleased_clear` (one row per write).
- **Lookups:** `plans` (parsed, in file order), `find_by_id`, `find_by_slug` (the linked file's stem,
  a `.md` ignored: exact, else every stem holding it, in file order; `slug_match` is the rule, used by
  `AAPP::Ledger::Aborted` too), `plan_ids`, `releases` (newest first).
- **Fail closed:** the base's `System:` and `AAPP:` deaths.

## Tests
Run: `aapp test ledger_archive`

- `t/core/ledger_archive.t::test_plan_rows` -> the plan rows of the archive and a release ledger parse into their fields (a target with text, a summary with its badge, a link into `plans/`); render gives back the cells of every row; an escaped pipe is a pipe in the field; the link defaults to the file name
- `t/core/ledger_archive.t::test_release_rows` -> a release row parses into its fields and renders back, the ledger link from `AAPP::Paths`, the summary by default
- `t/core/ledger_archive.t::test_tables_and_refusals` -> the header and separator of a new plan table and of a new Shipped Releases table; a table without `Target Issue` refused, naming it; a missing ledger dies with `System:`
- `t/core/ledger_archive.t::test_lookups` -> `find_by_id` with and without a row; `find_by_slug` exact before part, by file name, every stem holding it, none; `plan_ids` of the archive and of a release ledger; `releases` newest first
- `t/core/ledger_archive.t::test_writes` -> `plan_add` adds one row at the end of Current Unreleased Cycle (the pipe escaped) and to a release ledger's only table; `plan_commit_swap` names the new commit and refuses another old commit or an unknown id; `release_add` at the end of Shipped Releases; `unreleased_clear` empties the table and keeps it; no lease is left
- `t/core/ledger_archive.t::test_matches_todays_code` -> equivalence with today's code (`P-171` removes it): `plan_add` writes the row `done` wrote where `archive_ledger_add` puts it; `plan_commit_swap` changes the cell `archive_ledger_swap` changes; `release_add` with `unreleased_clear` gives the ledger `roll_ledgers` gives, file order excepted; `plan_ids` give the ids `init`'s next-id scan finds
