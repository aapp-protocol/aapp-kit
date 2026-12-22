# ledger_issue_queue

`AAPP::Ledger::IssueQueue`: the issue work queue (`issues_road_map.md`), a kind of `AAPP::Ledger` over
its list sections. It owns the blocker line and the queued line, one parser and one renderer each, and
the sections. Inside a level the oldest line comes first.

- **Lines:** a blocker ``- [ ] #<n> -> <text> (blocks P-<id>)`` and a queued line
  ``- [ ] #<n> -> <symptom> (queued <date>)``. `blocker_parse` gives `{ id, text, plan, done, line }`,
  `queued_parse` `{ id, text, date, done, line }` (the id its body; the plan or date the last
  `(blocks …)` or `(queued …)`, `''` when the line has none; `done` for a ticked `- [x]`; the line's text
  kept). A line that is no checkbox line of an issue is refused. `blocker_render` and `queued_render` give
  an open line's text.
- **Sections:** `🧱 Plan Blockers`; `📋 Queued` with its levels `urgent`, `normal`, `low`, the headings
  `🔺 Urgent`, `Normal` and `Low`, in board order. Other sections are not the module's.
- **Lookups:** `blockers` (open, in file order), `queued` (open, the levels in turn, each entry with its
  `level`), `level_of` and `date_of` (undef when not queued, or the line has no date), `sections` (the
  queue's own headings the file has, in board order), `done_ids` (the issues whose line is ticked). A
  queue file that does not exist yet is an empty queue; a missing section heading is refused.
- **Writes, one line each, leased by the base:** `blocker_add` (at the end of Plan Blockers; an issue may
  block several plans); `queue_add($file, $entry, $level)` (at the end of a level; refused for an issue
  queued already); `queue_set($file, $id, $level)` (a queued issue moves to the end of a level with its
  line text: taken out, then added; refused when not queued); `prune($file, $id)` (every line of the
  issue, open or ticked, blockers and levels; no write when it has none, its third value says whether
  the queue changed). An unknown level is refused.
- **Fail closed:** the base's `System:` and `AAPP:` deaths; a malformed id dies.

## Tests
Run: `aapp test ledger_issue_queue`

- `t/core/ledger_issue_queue.t::test_lines` -> a blocker and a queued line parse into their fields and render back; a ticked line is done; the plan or date is the last mark; a line without one; a line that is no checkbox line of an issue refused
- `t/core/ledger_issue_queue.t::test_lookups` -> `blockers` and `queued` open lines in board order; `level_of` and `date_of` queued and not; `sections`; `done_ids`; a queue file not there yet is empty; a missing level heading refused
- `t/core/ledger_issue_queue.t::test_writes` -> `blocker_add` to an empty and a filled section; `queue_add` at the end of a level; `queue_set` within and across levels with the line kept; `prune` of a blocker, of a queued and of a ticked line, changed and not; an unknown level, an issue queued already and one not queued refused; other sections kept; no lease is left
- `t/core/ledger_issue_queue.t::test_matches_todays_code` -> equivalence with today's code (`P-171` removes it) on the kit's queue: `blockers`, `queued`, `level_of`, `date_of`, `sections` and `done` give what `roadmap_blockers`, `roadmap_queued`, `roadmap_queue_level`, `roadmap_queue_date`, `roadmap_sections` and `queue_line_done` give; `blocker_add`, `queue_add`, `queue_set` and `prune` write what `roadmap_add_blocker`, `roadmap_queue_add` and `roadmap_prune` write
