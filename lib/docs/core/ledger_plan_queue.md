# ledger_plan_queue

`AAPP::Ledger::PlanQueue`: the plans queue (`plans_road_map.md`), a kind of `AAPP::Ledger` over its list
sections. It owns the queue line, one parser and one renderer, and the levels. Inside a level the order
of the lines is the person's.

- **Line:** ``- `P-<id>` <title> (queued <date>)``. `line_parse` gives `{ id, title, date, line }` (the
  date the last `(queued …)`, `''` when the line has none; the line's text kept); a line naming no plan id
  is refused. `line_render` gives the text back.
- **Levels:** `top`, `normal`, `low`, the headings `🔺 Top`, `Normal` and `Low` under `## 📋 Queued`, in
  board order. Other sections (`## 🔧 Corrections`) are not the module's and stay as they are.
- **Lookups:** `entries` (the levels in turn, the lines of each in file order, each entry with its
  `level`), `level_of` (undef when not queued). A queue file that does not exist yet is an empty queue;
  a missing level heading is refused.
- **Writes, one line each, leased by the base:** `set($file, $entry, $level)` at the end of a level, or
  `set($file, $entry, before => $id)` just before a queued plan, at its level; a plan already queued
  keeps its line text and moves (its line taken out, then added). An unknown level, a plan before itself
  and a plan before one not queued are refused. `remove` (refused when not queued); `prune` (done and
  abort: no write when not queued, its third value says whether the queue changed).
- **Fail closed:** the base's `System:` and `AAPP:` deaths.

## Tests
Run: `aapp test ledger_plan_queue`

- `t/core/ledger_plan_queue.t::test_lines` -> a line parses into id, title and date and renders back; the date is the last `(queued …)`; a line without a date; a line naming no plan id, or an issue line, refused
- `t/core/ledger_plan_queue.t::test_entries` -> `entries` in board order with each line's text; `level_of` queued and not; a queue file not there yet is empty; a missing level heading refused
- `t/core/ledger_plan_queue.t::test_writes` -> `set` at a level, before a plan, moving a queued plan (its text kept) within and across levels; `remove`; `prune` changed and not; the Corrections section kept; an unknown level, before itself, before or removing a plan not queued refused; no lease is left
- `t/core/ledger_plan_queue.t::test_matches_todays_code` -> equivalence with today's code (`P-171` removes it): `entries` give what `queue_entries` gives, in the order `status` shows; `set` writes what `queue_set` writes for the orders `plan queue` builds (new and moved, at a level and before a plan); `prune` writes and answers what `queue_prune` does
