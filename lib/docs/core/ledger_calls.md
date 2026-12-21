# ledger_calls

Ledger code lives in the ledger modules (P-166): `lib/AAPP/Ledger.pm`, `lib/AAPP/Ledger/*.pm` and
`AAPP::Paths`. These tests scan the source of every other module under `lib/AAPP/` for it
(`@LEDGER_CODE`): a row split on `|`, a table separator, a work-queue line (`- [ ] #<n> -> `), a queue
date (`(queued `), a plans-queue line (``- `P-<id>` ``). Comments are skipped, and so are the lines of
`@NOT_LEDGER`, which split on `|` but read no ledger. `@ALLOWED` names today's callers: `P-171` moves
them onto the ledger modules and empties it.

## Tests
Run: `aapp test ledger_calls`

- `t/core/ledger_calls.t::test_ledger_code_only_in_ledger_modules` -> no module outside the ledger modules and `@ALLOWED` splits a row on `|`, matches or writes a table separator, or builds or reads a queue line or a queue date
- `t/core/ledger_calls.t::test_allow_list_names_only_callers` -> every file `@ALLOWED` names still holds ledger code, so a file moved onto the ledger modules leaves the list
