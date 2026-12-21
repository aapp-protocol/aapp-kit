# 🗺️ Plan P-167: Ledger Line Base
* **Created:** 2026-11-17
* **Last Refined:** 2026-12-21
* **Target Issue:** none
* **Milestone:** P-166 (Ledger Documents)
* **Plan ID:** P-167
* **Changelog:** Added: `AAPP::Ledger`, the one reader and one-row writer of the kit's ledger tables
* **Commit Mode:** microcommits
* **Changelog Mode:** plan
* **Status:** ✅ Done
* **Base:** `7b798d74` (feature/ledger-documents)
* **Worktree:** .workspace/P167 (plan/P167-ledger-line-base)
* **Group:** P-166
* **Commits:** `303f8008`
<!-- AAPP-PROTOCOL:START v0.9.0 -->
<!-- AAPP-PROTOCOL:END -->

---

## 1. Context & Architectural Goal
First member of group `P-166` (*Ledger Documents*). Read the whole group plan first: §1 Goal, §2 Shared Decisions, `## Architecture & Codemap`.

Every ledger is a Markdown table, and every module that touches one splits rows, finds separators and counts cells itself (`AAPP::State::split_row`, `ledger_column`, `_row_regex`; `AAPP::Issue::_cell_count`, `_pad_row`, `_set_row_cell`; `AAPP::Plan::archive_ledger_add`). This member adds the one base they all move onto; it moves no ledger caller (`P-171` does). Ledger files get leases as plan files have them, so first the lease table leaves `AAPP::Plan` for `AAPP::Lease`, shared by both (§2.4).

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
- **Leased writes** (group §2, §2.4): every row and line write leases the file in the `ledgers` domain (`AAPP::Lease`, held until the commit), reads it fresh, applies its one change and stamps the lease. A file another command holds is waited for, then refused with the holder named. Reads never lease.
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

### 2.4 `AAPP::Lease`: one lease table for plans and ledgers
P-180's lease table moves out of `AAPP::Plan` into `AAPP::Lease`, unchanged in behaviour, with the domain as its one new argument (allow-list `plans`, `ledgers` at the module's top; each a lock list `<git common dir>/aapp-locker/<domain>`):
- **Moves:** `%LEASES`, `lease_list`, `lease_of`, `lease_held`, `lease`, `lent_alive`, `lease_command`, `lease_recover`, `lease_check`, `lease_checked`, `lease_stamp`, `lease_release`, `lease_files`, `commit_leases`, `started_clean`, `lease_records`, `lease_records_json`, `lease_records_parse`, `adopt_lent`, `leases_lend`, `leases_back`, `leases_end` (and its `END` block).
- **Stays in `AAPP::Plan`:** the five plan operations (`plan_edit`, `plan_create`, `plan_move`, `plan_remove`, `plan_rollback`), `is_plan_path`, `refuse_uncommitted`; they lease in the `plans` domain through `AAPP::Lease`.
- **Callers follow:** `AAPP::CommitEngine` (`commit_leases`, `lease_release`: plan and ledger files alike), `AAPP::Doc` (`lease_held`), `AAPP::HookDispatcher` (`leases_lend`, `leases_back`), `AAPP::Tests`, `AAPP::Runner::Amend`, `AAPP::Runner::Group::Refresh`. No wrapper stays in `AAPP::Plan`.
- **The commit gate stays on plan files:** `commit_leases` checks plan files as today and releases every lease among the committed paths; `P-171` takes ledger files into the check once every ledger writer leases.
- **Tests follow the module:** the lease tests of `t/core/doc_plan.t` (`test_two_writers_land_in_separate_commits`, `test_kit_commit_refuses_hand_edit`, `test_foreign_write_inside_lease_refused`, `test_end_restores_and_releases`, `test_forked_child_leaves_parent_leases`) move to `t/core/lease.t` with their contract lines; `test_save_outside_lease_dies` stays (it tests `AAPP::Doc::Plan`'s save). `t/core/hooks.t` and `t/core/doc.t` call `AAPP::Lease`. New: a ledger file leased in `ledgers` while a plan file is leased in `plans`, both released by one commit.

### 🔄 Migration & Compatibility Strategy
- **Compatibility Mode**: `Clean Break` (Default)
- **Fallback Inventory**: `None (Clean Break)`. No ledger caller moves in this member; the allow-list is the inventory, emptied by `P-171`. The lease table's callers move with it (§2.4); no alias stays in `AAPP::Plan`.

---

## 🔨 3. Implementation Steps & Execution Checklist
*Phased progression checklist. Mark tasks completed (`[x]`) as you progress so any interrupted or resumed session knows exactly where to pick up.*

### Phase 0: One lease table
- [x] Task 0.1: `lib/AAPP/Lease.pm` with the moved lease table and the domain argument (§2.4); `AAPP::Plan`'s operations lease in `plans` through it.
- [x] Task 0.2: The callers onto `AAPP::Lease`: `CommitEngine`, `Doc`, `HookDispatcher`, `Tests`, `Runner::Amend`, `Runner::Group::Refresh`.
- [x] Task 0.3: Contract `lib/docs/core/lease.md` and `t/core/lease.t`: the lease tests moved from `t/core/doc_plan.t` (their lines leave `lib/docs/core/doc_plan.md`), the two-domain test new; `t/core/hooks.t` and `t/core/doc.t` call `AAPP::Lease`.

### Phase 1: The base
- [x] Task 1.1: `lib/AAPP/Ledger.pm`: rows, row by row, find, column (§2.1).
- [x] Task 1.2: One-row writes (append at the end, replace, remove) and cell rendering; `|` escaping kept byte for byte with today's rows.
- [x] Task 1.3: List sections: lines, one-line writes (§2.1).
- [x] Task 1.3a: Leased writes (§2.1): tests that a write applies to a fresh read, that a command ending without a commit has the file restored, and that a file another process holds is refused after the wait.
- [x] Task 1.4: Contract `lib/docs/core/ledger.md` and tests `t/core/ledger.t` on fixture text of each of the five ledgers and both queues.

### Phase 2: The source scan
- [x] Task 2.1: `t/core/ledger_calls.t` and its contract `lib/docs/core/ledger_calls.md`, with today's callers allow-listed for `P-171`.

### Phase 3: Paths and registration
- [x] Task 3.1: The ledger paths in `AAPP::Paths` (§2.3), with contract lines and tests in `paths`.
- [x] Task 3.2: `lib/AAPP/Tests.pm` registers `AAPP::Ledger` and the five type modules (`::Archive`, `::Aborted`, `::PlanQueue`, `::Issues`, `::IssueQueue`) for `lib_call`, so `P-168` and `P-169` do not share the file.

### Phase 4: Verification & Documentation
- [x] Task 4.1: Run the full suite.
- [x] Task 4.2: Verify `CHANGELOG.md` updates and run syntax checks.
- [x] Task 4.3: Log every finding outside the Target Files as an issue (`aapp issue log`); none stays in chat only.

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
- [ ] `lib/AAPP/Tests.pm` -> `%LIBRARIES` registers the base, the five type modules and `AAPP::Lease`; its lease releases call `AAPP::Lease`.
- [ ] `NEW FILE` -> `lib/AAPP/Lease.pm` -> The lease table, domains `plans` and `ledgers` (§2.4).
- [ ] `NEW FILE` -> `lib/docs/core/lease.md` -> Its contract.
- [ ] `NEW FILE` -> `t/core/lease.t` -> Its tests, the lease tests moved from `doc_plan.t`.
- [ ] `lib/AAPP/Plan.pm` -> The lease table leaves; the plan operations lease through `AAPP::Lease`.
- [ ] `lib/AAPP/CommitEngine.pm` -> `commit_leases` and `lease_release` from `AAPP::Lease`.
- [ ] `lib/AAPP/Doc.pm` -> `lease_held` from `AAPP::Lease`.
- [ ] `lib/AAPP/HookDispatcher.pm` -> `leases_lend` and `leases_back` from `AAPP::Lease`.
- [ ] `lib/AAPP/Runner/Amend.pm` -> `lease_of` from `AAPP::Lease`.
- [ ] `lib/AAPP/Runner/Group/Refresh.pm` -> `lease_release` from `AAPP::Lease`.
- [ ] `t/core/doc_plan.t` -> The lease tests leave for `lease.t`.
- [ ] `lib/docs/core/doc_plan.md` -> Their contract lines leave.
- [ ] `t/core/hooks.t` -> Calls `AAPP::Lease`.
- [ ] `t/core/doc.t` -> Calls `AAPP::Lease`.
- [ ] `lib/AAPP/Paths.pm` -> The ledger paths (§2.3).
- [ ] `lib/docs/core/paths.md` -> Their contract lines.
- [ ] `t/core/paths.t` -> Their tests.

### 🛑 Out of Bounds (Do Not Touch)
- [ ] `lib/AAPP/State.pm` -> Its ledger code moves in `P-171`.
- [ ] `lib/AAPP/Issue.pm` -> Moves in `P-171`.

### Amendments
- **DEV-1** 2026-12-21 · `lib/AAPP/Ledger.pm` · §2.1: a whole-file write is in place (inode kept), not a temporary file renamed over it: AAPP::LockBroker keys a lease on the file's identity (dev:ino), so a rename would leave the ledgers lease on a file it no longer holds; the lease's snapshot covers a failed write

---

## ❓ 5. Open Questions (Optional / Gate)
*(None — design is fully specified)*

---

## 📦 6. Change Log & Refinement History
* **2026-12-21:** Plan implementation completed and archived to done/.
* **2026-12-21:** Plan activated into ⚡ In Development via start.
* **2026-12-21:** Plan locked and frozen into 🔷 Frozen via freeze.
*Tracks how the plan evolved across sessions.*
* **2026-11-17:** Drafted as member 1 of `P-166`.
* **2026-11-19:** List sections for the two queues; their paths; five type modules registered.
<!-- An implementation review adds `## 🔍 7. Implementation Review` (findings, `aapp review flag`) and
     `## 🧩 8. Review Fixes` (the implementer's answers, `aapp review fix`) here, written on first use.
     Neither is written by hand; `aapp review check <id>` lists what is still open (exit 1), so a
     `pre-done` gate can refuse a plan with open findings or unticked fixes. -->

