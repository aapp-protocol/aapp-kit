# 🗺️ Plan P-167: Ledger Line Base
* **Created:** 2026-11-17
* **Last Refined:** 2026-11-17
* **Target Issue:** none
* **Milestone:** P-166 (Ledger Documents)
* **Plan ID:** P-167
* **Changelog:** Added: `AAPP::Ledger`, the one reader and one-row writer of the kit's ledger tables
* **Commit Mode:** microcommits
* **Changelog Mode:** plan
* **Status:** 🟣 Under Review
* **Base:** none
* **Group:** P-166
* **Commits:** none
<!-- AAPP-PROTOCOL:START v0.9.0 -->
<!-- AAPP-PROTOCOL:END -->

---

## 1. Context & Architectural Goal
First member of group `P-166` (*Ledger Documents*). Read the whole group plan first: §1 Goal, §2 Shared Decisions, `## Architecture & Codemap`.

Every ledger is a Markdown table, and every module that touches one splits rows, finds separators and counts cells itself (`AAPP::State::split_row`, `ledger_column`, `_row_regex`; `AAPP::Issue::_cell_count`, `_pad_row`, `_set_row_cell`; `AAPP::Plan::archive_ledger_add`, which picks the first separator: #240). This member adds the one base they all move onto; it moves no caller (`P-171` does).

---

## 2. Technical Blueprint

### 2.1 `AAPP::Ledger`
Plain Perl: a ledger file is read with the built-in `open` and `<$fh>`, line by line; no `AAPP::Doc` layer. Ledgers are outside the plan write check (`current/*.md` only), so no hash is recorded. A table is the header and separator under a heading, then its rows, oldest first.

- **Read:**
    - `rows($file, $heading)`: the rows of the table under a heading (the only table when no heading is given and there is one), each a hash by header name, in file order. A caller that lists newest first `reverse`s them.
    - `each_row($file, $heading, $sub)`: row by row, stopping when the sub says so.
    - `find($file, $heading, $column, $value)`: the rows whose cell equals the value (cell text with its backticks and link stripped through `cell_text`).
    - `column($header, $name)`: the column's position, refused when the header lacks it.
- **Write, one row per call:**
    - `append($file, $heading, \%cells)`: when the table ends the file, one `print` through `open '>>'`; otherwise the file is rewritten as below.
    - `replace($file, $heading, $row, \%cells)`, `remove($file, $heading, $row)`: the file rewritten through a temporary file renamed over it.
    - Cells are rendered in header order; `|` in a cell is escaped; a missing cell is empty.
- **Locked writes** (group §2): every row and line write takes the lock its type module names (`AAPP::Paths::lock_acquire`), reads the file fresh, applies its one change and releases the lock, also when it dies; a lock still held at the wait limit is refused with the lock's message. Reads never lock. The lock names `ledger/issues`, `ledger/plans` and `ledger/pickup` are constants in `AAPP::Constants`.
- **Fail closed:** `die "System: ..."` on an I/O error; `die "AAPP: ..."` on a missing table or column, or a malformed row.
- **Cells:** `cell_text` (backticks and a link's text removed), `cell_link` (a link's target), `cell_render` (escape).
- **List sections** (the queues): a section is the lines under a heading up to the next heading.
    - `lines($file, $heading)`: the list lines (`- …`) of the section, in file order, as text.
    - `line_add($file, $heading, $text, $before)`: at the end of the section, or just before the line `$before` matches (a sub the type gives).
    - `line_replace($file, $heading, $match, $text)`, `line_remove($file, $heading, $match)`: the line the sub matches; the file rewritten through a temporary file renamed over it.
    - A missing heading is refused (`die "AAPP: ..."`); the base never splits a line into fields.
- It knows no ledger type, no path, no column name, no line format.

### 2.2 The source scan
`t/core/ledger_calls.t`, like `P-163`'s `plan_calls.t`: no module outside `lib/AAPP/Ledger*.pm` splits a ledger row on `|`, matches a table separator, or builds or matches a queue line (`- [ ] #<n> -> `, ``- `P-<id>` ``). Its allow-list holds today's callers, all for `P-171`, which empties it.

### 2.3 Ledger paths
`AAPP::Paths` gains one accessor per ledger, for the type modules (`P-168`, `P-169`) to use from the start: `archive_ledger`, `aborted_ledger`, `release_ledger($tag)`, `release_ledgers` (newest first by version number), `issues_ledger`, `issues_archive`, `issues_overflow`, `plans_queue`, `issues_queue`. Today's hand-typed paths stay until `P-171`.

### 🔄 Migration & Compatibility Strategy
- **Compatibility Mode**: `Clean Break` (Default)
- **Fallback Inventory**: `None (Clean Break)`. No caller moves in this member; the allow-list is the inventory, emptied by `P-171`.

---

## 🔨 3. Implementation Steps & Execution Checklist
*Phased progression checklist. Mark tasks completed (`[x]`) as you progress so any interrupted or resumed session knows exactly where to pick up.*

### Phase 1: The base
- [ ] Task 1.1: `lib/AAPP/Ledger.pm`: rows, row by row, find, column (§2.1).
- [ ] Task 1.2: One-row writes (append at the end, replace, remove) and cell rendering; `|` escaping kept byte for byte with today's rows.
- [ ] Task 1.3: List sections: lines, one-line writes (§2.1).
- [ ] Task 1.3a: Locked writes (§2.1): the lock names in `AAPP::Constants`; tests that a write applies to a fresh read, releases its lock when it dies, and is refused while another process holds the lock.
- [ ] Task 1.4: Contract `lib/docs/core/ledger.md` and tests `t/core/ledger.t` on fixture text of each of the five ledgers and both queues.

### Phase 2: The source scan
- [ ] Task 2.1: `t/core/ledger_calls.t` and its contract `lib/docs/core/ledger_calls.md`, with today's callers allow-listed for `P-171`.

### Phase 3: Paths and registration
- [ ] Task 3.1: The ledger paths in `AAPP::Paths` (§2.3), with contract lines and tests in `paths`.
- [ ] Task 3.2: `lib/AAPP/Tests.pm` registers `AAPP::Ledger` and the five type modules (`::Archive`, `::Aborted`, `::PlanQueue`, `::Issues`, `::IssueQueue`) for `lib_call`, so `P-168` and `P-169` do not share the file.

### Phase 4: Verification & Documentation
- [ ] Task 4.1: Run the full suite.
- [ ] Task 4.2: Verify `CHANGELOG.md` updates and run syntax checks.
- [ ] Task 4.3: Log every finding outside the Target Files as an issue (`aapp issue log`); none stays in chat only.

---

## 💥 4. Blast Radius & System Boundaries
*Defines exactly what files may be modified or created. Serves as a strict boundary wall for execution.*

### 📂 Target Files (Modifications & Additions)
> **Rule for Execution Agent:** You are strictly forbidden from modifying any files outside of this explicit list without prior human approval.
>
> **Authoring rule:** the **first** `backticked path` on a line is the target. Everything after it is prose — the pre-commit hook ignores it, so naming another file in a description does *not* grant access to it. To add a second file, give it its own line. (`NEW FILE` and similar markers are skipped, so the path after them is used.)
- [ ] `NEW FILE` -> `lib/AAPP/Ledger.pm` -> The base (§2.1).
- [ ] `NEW FILE` -> `lib/docs/core/ledger.md` -> Its contract.
- [ ] `NEW FILE` -> `t/core/ledger.t` -> Its tests.
- [ ] `NEW FILE` -> `t/core/ledger_calls.t` -> The source scan (§2.2).
- [ ] `NEW FILE` -> `lib/docs/core/ledger_calls.md` -> Its contract.
- [ ] `lib/AAPP/Tests.pm` -> `%LIBRARIES` registers the base and the five type modules.
- [ ] `lib/AAPP/Constants.pm` -> The three ledger lock names.
- [ ] `lib/AAPP/Paths.pm` -> The ledger paths (§2.3).
- [ ] `lib/docs/core/paths.md` -> Their contract lines.
- [ ] `t/core/paths.t` -> Their tests.

### 🛑 Out of Bounds (Do Not Touch)
- [ ] `lib/AAPP/State.pm` -> Its ledger code moves in `P-171`.
- [ ] `lib/AAPP/Issue.pm` -> Moves in `P-171`.
- [ ] `lib/AAPP/Plan.pm` -> Its ledger code moves in `P-171`.

---

## ❓ 5. Open Questions (Optional / Gate)
*(None — design is fully specified)*

---

## 📦 6. Change Log & Refinement History
*Tracks how the plan evolved across sessions.*
* **2026-11-17:** Drafted as member 1 of `P-166`.
* **2026-11-19:** List sections for the two queues; their paths; five type modules registered.
<!-- An implementation review adds `## 🔍 7. Implementation Review` (findings, `aapp review flag`) and
     `## 🧩 8. Review Fixes` (the implementer's answers, `aapp review fix`) here, written on first use.
     Neither is written by hand; `aapp review check <id>` lists what is still open (exit 1), so a
     `pre-done` gate can refuse a plan with open findings or unticked fixes. -->

