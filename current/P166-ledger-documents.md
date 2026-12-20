# 🧩 Group Plan P-166: Ledger Documents
* **Created:** 2026-11-17
* **Last Refined:** 2026-11-17
* **Plan ID:** P-166
* **Changelog:** Changed: the plan and issue ledgers are read and written through one ledger base and one module per ledger type; archived plans are found through their ledgers
* **Commit Mode:** microcommits
* **Changelog Mode:** plan
* **Status:** 🟣 Under Review
* **Base:** none
* **Feature Branch:** none
* **Landing:**
* **Members:** P-167, P-168, P-169, P-170, P-171, P-172
* **Commits:** none
<!-- AAPP-PROTOCOL v0.9.0 -->
<!-- A group plan writes no code. `aapp start <group> [base <branch>]` cuts `feature/<slug>` from the parent
     branch; members are planned with `aapp draft <slug> group P-166` (or `aapp plan join <id> P-166`) and
     start from the feature branch. `aapp done <group>` refuses while a member is open, applies the sections
     below, runs the pre-done gate on the feature branch and merges it into the parent. -->

> **Read this whole plan before starting or resuming any member.** §1 says why the group exists and how its success is measured; §2 holds the decisions every member keeps; `## Architecture & Codemap` is the target architecture. A member's own plan is read against them.

---

## 1. Goal
The kit keeps five ledgers as Markdown tables: the archive ledger (`done/000-archive-ledger.md`, with its Shipped Releases and Current Unreleased Cycle tables), each release's archive ledger (`release/<v>/000-archive-ledger.md`), the aborted ledger (`aborted/000-aborted-ledger.md`), the active issues (`ISSUES.md`) and the issues archive (`done/000-issues-archive.md`, a release's own, and its overflow). Two queues are Markdown lists of the same kind, one record per line under level headings: the plans queue (`plans_road_map.md`) and the issue work queue (`issues_road_map.md`). Their rows and lines are read and written by hand in about fifteen modules (`State`, `Issue`, `Plan`, `Health`, `Release`, `Init`, the issue and plan runners), each with its own row regex, cell split and table position. A wrong position already shipped: #240.

The group gives the ledgers what `P-163` gave plans:
- **One base** that knows rows and list lines and nothing of any ledger: reads them, writes one per call.
- **One module per ledger type**, the two queues included, with the row and line formats, defined once.
- **Archived plans found through their ledgers**, by id or by slug, not by scanning folders.

It starts after `P-180` (`AAPP::Paths::with_lock`, used by every ledger write) is done. **Merge criterion:** every member archived, the pre-done gate green on the feature branch, and the source scan (§2) passing: no ledger row or queue line is read or written outside the ledger modules.

**Waits for this group, outside it:** `P-165` (plan status: whole plan, archived plans).

## 2. Shared Decisions
- **The base, `AAPP::Ledger`** (`P-167`): plain Perl over the built-in `open`, no `AAPP::Doc` layer (ledgers are outside the plan write check, which hashes `current/*.md` only). It reads every row of a table, or row by row; finds a table by its heading, a column by its header name, a row by a column's value; writes exactly one row per call (append, replace, remove), escaping `|`. It reads the list lines of a section by its heading, and writes one line per call (add at the end or before a line, replace, remove). It knows no ledger type, no path and no line format.
- **One module per type**, each a kind of the base, owning its row formats (one parser and one renderer per row kind) and its lookups:
    - `AAPP::Ledger::Archive`: plan rows and release rows of the archive ledger and of each release's ledger (`P-168`).
    - `AAPP::Ledger::Aborted`: the aborted ledger (`P-168`).
    - `AAPP::Ledger::Issues`: active issue rows, archive rows, the overflow (`P-169`).
    - `AAPP::Ledger::PlanQueue`: the plans queue's lines and levels (`P-168`).
    - `AAPP::Ledger::IssueQueue`: the work queue's blocker and queued lines and levels (`P-169`).
- **Columns by header name**, never by position. A table whose header lacks a column the type needs is refused with the column named.
- **Queues stay lists**: a queue line's fields are the type module's line format (one parser, one renderer per line kind); a level is a heading. Their order is kept as it is: the order of the lines inside a level is the person's (plans) or oldest first (issues).
- **Paths from `AAPP::Paths`**: one accessor per ledger (`P-167`), and the release ledgers newest first by version number. After `P-171` no ledger path is typed in another module.
- **Row text unchanged**: rows keep their text, byte for byte. Only their order changes: every ledger table holds its rows oldest first, new rows appended at the end; readers that list newest first `reverse` in memory. The existing rows stay as they are, their order flipped once in `P-171`, with the writers.
- **Fast parsing, O(1) append, & fail-closed I/O** (`P-167`–`P-169`, `P-172`):
    - Fixed-format ledger rows are parsed with `substr`/`index`/`rindex` and heading-gated line scans (`if ($heading < N) { ... } elsif ($parse_line < $.) { ... }`), avoiding regex overhead.
    - Pipe-table rows with one free-text middle column (`Symptom / Problem`, `Impact Summary`) slice fixed left cells forward with `index` and fixed right cells backward with `rindex`, taking the middle slice verbatim without `\x01` masking or regex `split`.
    - Single-table ledgers (`ISSUES.md`, `done/000-issues-archive.md`) and trailing-table ledgers (`done/000-archive-ledger.md` under `## ⚡ Current Unreleased Cycle`) append new rows in O(1) at the end of the file instead of reading and rewriting the whole file to prepend; callers that display newest-first `reverse` the rows in memory.
    - Every ledger read/write fails closed (`die "System: ..."` on I/O errors, `die "AAPP: ..."` on malformed rows/dates or missing entries); silent `// ''` fallbacks are forbidden (reference pattern: `P-172` §2).
- **New code first, the switch last:** `P-167`–`P-169` add new code and touch no caller of today's ledger code; `P-170` changes the resolver only (new scopes, `restore`'s lookup); `P-171` moves every caller and removes the old code. Until then the old code is the reference: each type module is tested against today's function on the same ledger text (equivalence tests): the same cells and row text, file order excepted. `P-171` drops those tests with the old code.
- **Tests follow the code**: a test whose expectation changes (row order, a removed helper) is changed; no shim or monkey patch keeps an old behaviour alive for a test.
- **The source scan** `t/core/ledger_calls.t` (`P-167`): ledger row text, table separators, queue line text and ledger paths only in the ledger modules and `AAPP::Paths`. Its allow-list holds today's callers, all for `P-171`, which empties it.
- **Tracker providers**: when a provider holds the issues, `AAPP::Ledger::Issues` stays the local ledger's module; the exchange with the provider is unchanged.
- **Ledger writes under a lock** (P-180's `AAPP::Paths::lock_acquire` / `lock_release`): every write of a ledger is one change applied to a fresh read while its family's lock is held; reads never lock. The base takes and releases the lock (`P-167`); each type module names its family: `ledger/issues` (`ISSUES.md`, `000-issues-archive.md`, `issues_road_map.md`), `ledger/plans` (`000-archive-ledger.md`, the release ledgers, `000-aborted-ledger.md`, `plans_road_map.md`). The names live in `AAPP::Constants`, apart from the `issue` lock an open fix holds. `P-171` puts `pickup.md`'s writers under `ledger/pickup` too and, with every caller on the ledger modules, closes #251.
- **Lookup** (`P-170`): `resolve_plan_path` with no scope reads `current/` by file name, as today. The scopes `done`, `aborted`, `release` and `all` look the plan up in the ledgers, by id (`Plan ID` cell) or by slug (the linked file's stem, exact, then part of it), and open the file the row links to. A file no ledger row lists is not found.

## 3. Members & Order
1. **P-167** (`P167-ledger-line-base.md`): `AAPP::Ledger`, the base (tables and list sections); its contract and tests; the source scan; `AAPP::Tests` registers all six ledger modules.
2. **P-168** (`P168-plan-ledgers.md`): `AAPP::Ledger::Archive`, `::Aborted` and `::PlanQueue`; new code only, with equivalence tests.
3. **P-169** (`P169-issue-ledgers.md`): `AAPP::Ledger::Issues` and `::IssueQueue`; new code only, with equivalence tests.
4. **P-170** (`P170-ledger-plan-resolver.md`): the resolver's scopes through the ledgers; `plan restore` through the `aborted` scope, `aborted_file` leaves.
5. **P-171** (`P171-ledger-switch.md`): every caller onto the ledger modules, the old ledger code removed, the source scan's allow-list empty.
6. **P-172** (`P172-release-ledger-order-and-dates.md`): fixes `#241` in `Release.pm` (numeric completion-date ordering, `Date Completed` column, fail-closed `plan_read`) and holds the reference `substr`/`index` + fail-closed pattern.

**Order:** `P-167` first. `P-168` and `P-169` run in parallel after it (their Target Files are disjoint new files). `P-170` after both. `P-171` last, after `P-170`. `P-172` touches `Release.pm` only: any time before `P-171`.

## Architecture & Codemap
*Every changed section of `ARCHITECTURE.md` and `.agents/CODEMAP.md`, written out whole in a ```` fence, under the exact heading it has (or will have) in the file. Members do not edit these files; read the sections here as the target architecture. At the group's `done` a section replaces the file's section with the same heading, or is added at the end. `aapp plan commit` records a base line above each fence: `done` refuses a section the file changed meanwhile. Write `No changes.` under a file that keeps its content.*

Written before freeze, once `P-111`'s `done` has applied its own sections, so each base line names that text:
- `ARCHITECTURE.md` `### Issues` and `## Milestone Release Bundling, Tag Ledgers & Hook Versioning (P-38)`: ledgers through `AAPP::Ledger` and its type modules; archived plans found through their ledgers.
- `.agents/CODEMAP.md` modules section: `lib/AAPP/Ledger.pm`, `lib/AAPP/Ledger/Archive.pm`, `lib/AAPP/Ledger/Aborted.pm`, `lib/AAPP/Ledger/Issues.pm`, `lib/AAPP/Ledger/PlanQueue.pm`, `lib/AAPP/Ledger/IssueQueue.pm`; the `State`, `Issue` and `Plan` entries name the ledger modules (`P-171`).

### ARCHITECTURE.md
No changes.

### .agents/CODEMAP.md
No changes.

<!-- AAPP-GROUP-SPEC:END -->

---

## 💥 4. Blast Radius & System Boundaries

### 📂 Target Files (Modifications & Additions)
- [ ] `ARCHITECTURE.md` -> Sections from `## Architecture & Codemap`, applied at the group's `done`.
- [ ] `.agents/CODEMAP.md` -> Sections from `## Architecture & Codemap`, applied after the merge.

### 🛑 Out of Bounds (Do Not Touch)

---

## ❓ 5. Open Questions (Optional / Gate)
* [x] **Question 1:** #240 (archive rows under Shipped Releases) breaks the next `release`. Fix it now in the issue lane, with the misplaced rows moved, or leave it to `P-168`? Fixed in the issue lane: `done` appends at the end of Current Unreleased Cycle, and the misplaced rows were moved.
* [x] **Question 2:** The queues stay lists and come into the group: one reader and writer for them too (`::PlanQueue` in `P-168`, `::IssueQueue` in `P-169`). Decided 2026-11-19.
* [ ] **Modern state (gate, before freeze):** bring this group plan to the forms of P-228, P-227 and P-175: its doc header as `AAPP::Doc::Head` declares it (one line per item, Landing), its Architecture & Codemap sections stamped with `<commit> <checksum>` base lines (`### Remove` where a section goes), refresh lines `U<n>` in its ledger; redo the caller scan of every member on the code as it then is.

---

## 📋 Amendments Ledger

### Scope Requests

### Decisions

---

## 📦 6. Change Log & Refinement History
* **2026-11-17:** Group drafted.
* **2026-11-19:** Q2: the two queues join the group as list ledgers; starts after `P-180`.
