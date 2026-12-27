# doc_ledger

`AAPP::Doc::Ledger` (functions): the amendment lines of a plan's or group's Amendments Ledger, one
parser and one renderer each, by `index` / `substr`.

- `request_parse` / `request_render`: a request line (`- **R<n>** <date> · <requester> · <file or §
  heading> · <summary> [· land now] — <state>`).
- `decision_parse` / `decision_render`, `deviation_parse` / `deviation_render`, `correction_parse` /
  `correction_render` (P-208), `owner_record_parse` (an owner's landed record).
- `refresh_parse` / `refresh_render` (P-175): a section a landing changed under a group in development
  (`- **U<n>** <date> · <file> · § <heading> · changed | removed by P-<id> (<commit>) — <state>`); the
  heading may hold ` · ` and ` — `.
- `ledger_number($text)`: a request number from `73`, `R73` or `r73`; `%LEDGER_SERIES` the series' letters.
- A deviation's state (P-244): none while in force, `withdrawn: <reason>` after ` — ` once withdrawn;
  `deviation_number($text)` reads `DEV-<n>` in any case.

## Tests
Run: `aapp test doc_ledger`

- `t/core/doc_ledger.t::test_amendment_lines_round_trip` -> through `AAPP::Doc::Ledger`, request, decision, deviation and correction lines parse and render back unchanged, and an owner record line parses
- `t/core/doc_ledger.t::test_deviation_state` -> a deviation with no state is in force; `— withdrawn: <reason>` parses as its state, its why kept, and renders back unchanged; another ` — ` stays in the why; `DEV-<n>` in any case names a deviation, a bare number or `R<n>` does not (P-244)
- `t/core/doc_ledger.t::test_correction_line_round_trip` -> a correction line with `files 3` and three paths parses and renders back byte-identical: date, requester (`P-<n>` or `—`), count, paths, reason, state
- `t/core/doc_ledger.t::test_correction_count_mismatch_fails` -> `files 3` with two or four paths, `files 0`, no `files` part, no state or no reason: the line does not parse
- `t/core/doc_ledger.t::test_correction_states` -> `requested`, `approved`, `committed`, `landed `<sha>``, `refused · <reason>`, `withdrawn · <reason>` parse and render back
- `t/core/doc_ledger.t::test_correction_backticks_in_reason` -> a backtick in the reason leaves the paths unchanged
- `t/core/doc_ledger.t::test_refresh_line_round_trip` -> a `U<n>` line, open, refreshed, `changed by` and `removed by`, a heading holding backticks, ` · ` and ` — `, parses and renders back unchanged; the series takes no range
- `t/core/doc_ledger.t::test_ledger_number_forms` -> `73`, `R73`, `r73`, `73..75`, `all` for series `R`; `1`, `C1`, `c1` for `C`; anything else names nothing; nothing printed; a direct call on text
- `t/core/doc_ledger.t::test_request_line_has_no_owner_part` -> `· for P-111` in a line is read as part of the summary; the request has no owner key, and an owner given is never written; a request's requester and land now read right
