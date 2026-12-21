# 🗺️ Plan P-168: Plan Ledgers
* **Created:** 2026-11-17
* **Last Refined:** 2026-12-21
* **Target Issue:** none
* **Milestone:** P-166 (Ledger Documents)
* **Plan ID:** P-168
* **Changelog:** Added: `AAPP::Ledger::Archive` and `::Aborted`, the archive, release and aborted ledger row formats, defined once
* **Commit Mode:** microcommits
* **Changelog Mode:** plan
* **Status:** ⚡ In Development
* **Base:** `303f8008` (feature/ledger-documents)
* **Worktree:** .workspace/P168 (plan/P168-plan-ledgers)
* **Group:** P-166
* **Commits:** `049c196d`
<!-- AAPP-PROTOCOL:START v0.9.0 -->
<!-- AAPP-INVARIANTS v0.9.0 -->
> ### ⚡ Critical Execution Invariants (Read Before Writing Code)
> 1. **Blast Radius Lock**: You are strictly confined to the files listed under `### 📂 Target Files`. If write-guard refuses an edit, **do NOT bypass it** with shell scripts or sed — ask the user to add the file to Target Files first.
> 2. **Changelog Requirement**: Every commit touching source code **must** update `CHANGELOG.md` (or `.plans/CHANGELOG.md`). Run syntax checks and automated tests *before* updating the changelog.
> 3. **Attribution Trailer**: Respect configured repo attribution (`git config aapp.aiAttribution`: `none | lax | strict | notes`). When operating in `lax` or `strict` mode, AI commits must carry standard emailless semantic trailers (`AI-Agent:`, `AI-Vendor:`, `AI-Model:`). Synthetic emails are forbidden.
> 4. **Plan-Bound Commits**: Commit implementation with `aapp commit [ note "<text>" ] [ agent <Agent> vendor <Vendor> model <Model> ] "<msg>"` (or set `AAPP_AGENT_*`) so the plan records its commits. Never stage or commit the plan file yourself — the helper commits it alone. `aapp done` archives only recorded work.
> 5. **Mid-Execution Bugs**:
>    - *Non-blocking* (a bug, gap or stale text, including outside your Target Files): do not fix it; log it as an issue (`aapp issue log <sev> <type> file <path> [ file <path> ]... "<symptom>"`) and continue your plan.
>    - *Blocking and unrelated to this plan's change* (even in one of your own Target Files): run `aapp issue hotfix file <path> [ file <path> ]... "<symptom>"` (`plan` after `hotfix` when it clearly needs its own plan) and stop; it logs the issue, queues it and blocks this plan (in a single checkout it also stashes your uncommitted work in those files). The fix runs in the main checkout (`aapp issue fix next-blocker`).
>    - *Caused by this plan's change, or in code it must rewrite anyway*: that is plan work; fix it here.
> 6. **User Documentation Sync**: If your implementation introduces or alters user-facing behavior, CLI commands/options, configuration flags, or operational workflows, you **must** update documentation in accordance with the locations and conventions defined in `.agents/PROJECT.MD` (e.g. `MANUAL.md`, `README.md`, or `docs/`). End users and adopters must never be left guessing about new or changed system behavior. Documentation files and `.agents/PROJECT.MD` are always-allowed workspace invariants.
> 7. **Architecture & Codemap Sync**: If your implementation introduces new files, functions, CLI verbs, or alters architectural boundaries, you **must** update `ARCHITECTURE.md` and `.agents/CODEMAP.md` (or repo-root `CODEMAP.md`). Both files are always-allowed workspace invariants. A group member (`* **Group:**`) leaves both to its group plan's `## Architecture & Codemap` section, which the group's `done` applies.
> 8. **Fail-Closed Invariant**: Silent fallbacks (`|| true`, `|| pwd`, unchecked defaults, empty catch blocks) are strictly prohibited. Every operation must fail closed with a clear diagnostic unless a fallback is explicitly justified in code comments and registered under §2's Fallback Inventory.
> 9. **Execution Scratchpad (Optional Helper)**: Use `.plans/pickup/scratch/<plan-id>.md` as a shared working board when a task benefits from it—jotting notes, edge cases, or breaking a large §3 task into micro-tasks to resume across sessions or delegate to subagents (tick the §3 task only once its micro-tasks are verified). Check it when resuming if non-empty, and update its `Handoff State` before yielding. Out-of-scope findings still follow Invariant 5 at once, and anything that must last goes into the plan or a commit before done/abort removes the file; never cite the scratch file in a plan, a commit or the changelog.
> 10. **Project Rules**: Apply every rule in `.agents/PROJECT.MD` while implementing: its conventions, checks and documentation targets bind this plan as much as the invariants above.
<!-- AAPP-PROTOCOL:END -->

---

## 1. Context & Architectural Goal
Member 2 of group `P-166` (*Ledger Documents*), after `P-167`, in parallel with `P-169`. New code only: today's code stays as the reference. Read the whole group plan first: §1 Goal, §2 Shared Decisions, `## Architecture & Codemap`.

The plan ledgers are written and read by hand today:
- **Archive ledger** (`done/000-archive-ledger.md`): `done` adds a plan row (`AAPP::Plan::archive_ledger_add`, appended at the file's end, under Current Unreleased Cycle), a squash's record correction swaps its commit (`AAPP::Plan::sq_correct_records` through `archive_ledger_swap` and `archive_commit_cell`), `release` adds a release row and empties the unreleased table (`AAPP::Runner::Release::roll_ledgers`), `init` scans every row for the highest plan id (`Init.pm` next plan id), `Health` finds the file by hand.
- **Release ledgers** (`release/<v>/000-archive-ledger.md`): written by `release`, read by `init` and `Health`.
- **Aborted ledger** (`aborted/000-aborted-ledger.md`): `abort` adds a row (`Runner/Plan/Abort.pm`, through the same `archive_ledger_add`), `restore` drops it (`AAPP::Plan::_aborted_ledger_drop`).
- **Plans queue** (`plans_road_map.md`), a list: `AAPP::Plan::queue_file`, `queue_entries`, `queue_set`, `queue_prune` (used by `plan queue`, `done`, `abort`); `Runner/Status.pm` reads the file by hand for the board order; `Health` checks its sections.

---

## 2. Technical Blueprint

### 2.1 `AAPP::Ledger::Archive`
A kind of `AAPP::Ledger` for the archive ledger and each release's ledger.
- **Row kinds:** a plan row (date, `Plan ID`, plan file link, `Target Issue`, verification commit, summary) and a release row (tag, date, tag ledger link, plan count, issue count, commit, summary); `plan_row_parse` / `plan_row_render`, `release_row_parse` / `release_row_render`.
- **Tables:** Current Unreleased Cycle (plan rows) and Shipped Releases (release rows) by heading; a release's ledger has one table of plan rows.
- **Writes:** `plan_add` (end of Current Unreleased Cycle, the file's last table), `plan_commit_swap`, `release_add` (end of Shipped Releases) with `unreleased_clear`; a release's ledger is written oldest first.
- **Lookups:** `find_by_id`, `find_by_slug` (the linked file's stem, exact, then part of it), `plan_ids` (for the next id), `releases` (from Shipped Releases, newest first).

### 2.2 `AAPP::Ledger::Aborted`
- **Row kind:** date, `Plan ID`, plan file link, `Target Issue`, reason, commits; `row_parse` / `row_render`.

### 2.2a The `Target Issue` column
P-227 split the plan header's `Target Issue / Milestone`; the ledgers follow: the archive, release and aborted ledgers' column is `Target Issue`, a new row holding the plan's Target Issue (an issue id or `none`). The existing rows keep their cells as written (free text, history). The kit's ledgers get the new header line in `P-171`'s one-time rewrite; this member's fixtures carry it already.
- **Writes:** `add` (end of the file), `drop` (by plan file link).
- **Lookups:** `find_by_id`, `find_by_slug`.

### 2.3 `AAPP::Ledger::PlanQueue`
A kind of `AAPP::Ledger` over its list sections (`P-167`).
- **Line kind:** ``- `P-<id>` <title> (queued <date>)``; `line_parse` / `line_render`.
- **Levels:** the sections `🔺 Top`, `Normal`, `Low` under `📋 Queued`; inside a level the order of the lines is the person's.
- **Writes, one line each:** `set($id, $level | before => $id)` (a plan already queued keeps its line text and moves), `remove($id)`, `prune($id)` (`done`, `abort`).
- **Lookups:** `entries` (in board order, each with its level), `level_of($id)`.

### 2.4 New code only
The modules take their paths from `AAPP::Paths` (`P-167`). No caller moves here: `done`, `abort`, `restore`, `release`, `init`, `Health`, the squash's commit swap, `plan queue` and `status` move onto these modules in `P-171`.

### 2.5 Equivalence tests
While today's code exists, each row kind is checked against it on the same ledger text (fixtures copied from the real ledgers, a release's included, with the `Target Issue` header of §2.2a), on cells and row text, file order excepted:
- `plan_row_render` equals the row `Runner/Plan/Done.pm` builds; `release_row_render` the row `Runner/Release.pm::roll_ledgers` builds; `::Aborted::row_render` the row `Runner/Plan/Abort.pm` builds.
- `plan_commit_swap` changes the cell `AAPP::Plan::archive_ledger_swap` changes; `::Aborted::drop` drops the row `_aborted_ledger_drop` drops.
- `plan_ids` gives the ids `Init.pm`'s next-id scan finds.
- `::PlanQueue`'s `entries`, `set`, `prune` give and write what `AAPP::Plan::queue_entries`, `queue_set`, `queue_prune` give and write; `entries` gives the order `Runner/Status.pm` reads.
- Rows added go to the end of their table, not the top; `plan_add` goes under Current Unreleased Cycle, as `done` does today.
`P-171` removes these tests with the old code; the fixture tests stay.

### 🔄 Migration & Compatibility Strategy
- **Compatibility Mode**: `Clean Break` (Default)
- **Fallback Inventory**: `None (Clean Break)`. Rows keep their text byte for byte; tables hold them oldest first (group §2).

---

## 🔨 3. Implementation Steps & Execution Checklist
*Phased progression checklist. Mark tasks completed (`[x]`) as you progress so any interrupted or resumed session knows exactly where to pick up.*

### Phase 1: The type modules
- [x] Task 1.1: `AAPP::Ledger::Archive` (§2.1), contract `lib/docs/core/ledger_archive.md`, tests `t/core/ledger_archive.t`.
- [x] Task 1.2: `AAPP::Ledger::Aborted` (§2.2), contract `lib/docs/core/ledger_aborted.md`, tests `t/core/ledger_aborted.t`.
- [x] Task 1.3: `AAPP::Ledger::PlanQueue` (§2.3), contract `lib/docs/core/ledger_plan_queue.md`, tests `t/core/ledger_plan_queue.t`.

### Phase 2: Equivalence
- [x] Task 2.1: The equivalence tests of §2.5 in `t/core/ledger_archive.t`, `t/core/ledger_aborted.t` and `t/core/ledger_plan_queue.t`, on fixtures copied from the real ledgers and queue.

### Phase 3: Verification & Documentation
- [x] Task 3.1: Run the full suite.
- [x] Task 3.2: Verify `CHANGELOG.md` updates and run syntax checks.
- [x] Task 3.3: Log every finding outside the Target Files as an issue (`aapp issue log`); none stays in chat only.

---

## 💥 4. Blast Radius & System Boundaries
*Defines exactly what files may be modified or created. Serves as a strict boundary wall for execution.*

### 📂 Target Files (Modifications & Additions)
> **Rule for Execution Agent:** You are strictly forbidden from modifying any files outside of this explicit list without prior human approval.
>
> **Authoring rule:** the **first** `backticked path` on a line is the target. Everything after it is prose — the pre-commit hook ignores it, so naming another file in a description does *not* grant access to it. To add a second file, give it its own line. (`NEW FILE` and similar markers are skipped, so the path after them is used.)
- [ ] `NEW FILE` -> `lib/AAPP/Ledger/Archive.pm` -> §2.1.
- [ ] `NEW FILE` -> `lib/docs/core/ledger_archive.md` -> Its contract.
- [ ] `NEW FILE` -> `t/core/ledger_archive.t` -> Its tests.
- [ ] `NEW FILE` -> `lib/AAPP/Ledger/Aborted.pm` -> §2.2.
- [ ] `NEW FILE` -> `lib/docs/core/ledger_aborted.md` -> Its contract.
- [ ] `NEW FILE` -> `t/core/ledger_aborted.t` -> Its tests.
- [ ] `NEW FILE` -> `lib/AAPP/Ledger/PlanQueue.pm` -> §2.3.
- [ ] `NEW FILE` -> `lib/docs/core/ledger_plan_queue.md` -> Its contract.
- [ ] `NEW FILE` -> `t/core/ledger_plan_queue.t` -> Its tests.

### 🛑 Out of Bounds (Do Not Touch)
- [ ] `lib/AAPP/Plan.pm` -> Its ledger code is the reference; `P-171` moves it.
- [ ] `lib/AAPP/Runner/` -> No caller moves here (`P-171`).
- [ ] `lib/AAPP/Paths.pm` -> Its ledger paths come from `P-167`.
- [ ] `lib/AAPP/Tests.pm` -> `P-167` registers the modules.
- [ ] `templates/` -> The ledger templates keep their text.

### Amendments
- **DEV-1** 2026-12-21 · §2.1-§2.3: the row renderers (plan_row_render, release_row_render, ::Aborted::row_render) give the cells by header name, not the row text: columns are found by header name, so the base writes the cells in the file header's order. §2.5's row-text equivalence is checked on the written line.
- **DEV-2** 2026-12-21 · §2.5: done and abort build their rows inline, with no function to call, so equivalence for their row text is checked on the rows they wrote (copied from the kit's ledgers): plan_add and ::Aborted::add each write the same text as archive_ledger_add does for such a row.
- **DEV-3** 2026-12-21 · §2.3: set takes an entry { id, title, date } (a new line needs its title and date), as set($file, $entry, $level | before => $id); prune returns (rc, message, changed), with no write when the plan is not queued. A queue file not there yet reads as an empty queue, as queue_entries reads it.
- **DEV-4** 2026-12-21 · §2.1-§2.2 additions for P-171's writers: plan_table, release_table and ::Aborted::table give a new table's header and separator lines, so no caller types them; plans() lists the parsed rows; slug_match, row_check and cell_plain in ::Archive are shared with ::Aborted. Fail closed: plan_commit_swap refuses a row whose commit is not the old one, and ::Aborted::drop refuses a file no row links (today's code passes silently).

---

## ❓ 5. Open Questions (Optional / Gate)
* [x] **Target Issue column (gate, before freeze):** the column is `Target Issue` (§2.2a); existing rows keep their cells, the header lines change in `P-171`'s one-time rewrite. The caller scan is redone with the group's freeze.
---

## 📦 6. Change Log & Refinement History
* **2026-12-21:** Plan activated into ⚡ In Development via start.
* **2026-12-21:** Plan locked and frozen into 🔷 Frozen via freeze.
*Tracks how the plan evolved across sessions.*
* **2026-11-17:** Drafted as member 2 of `P-166`.
* **2026-11-19:** `AAPP::Ledger::PlanQueue` for the plans queue (group Q2).
<!-- An implementation review adds `## 🔍 7. Implementation Review` (findings, `aapp review flag`) and
     `## 🧩 8. Review Fixes` (the implementer's answers, `aapp review fix`) here, written on first use.
     Neither is written by hand; `aapp review check <id>` lists what is still open (exit 1), so a
     `pre-done` gate can refuse a plan with open findings or unticked fixes. -->

