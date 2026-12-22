# 🗺️ Plan P-169: Issue Ledgers
* **Created:** 2026-11-17
* **Last Refined:** 2026-11-17
* **Target Issue:** none
* **Milestone:** P-166 (Ledger Documents)
* **Plan ID:** P-169
* **Changelog:** Added: `AAPP::Ledger::Issues`, the active issue and issue archive row formats, defined once
* **Commit Mode:** microcommits
* **Changelog Mode:** plan
* **Status:** ⚡ In Development
* **Base:** `31a2bede` (feature/ledger-documents)
* **Worktree:** .workspace/P169 (plan/P169-issue-ledgers)
* **Group:** P-166
* **Commits:** `333f0cc5`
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
Member 3 of group `P-166` (*Ledger Documents*), after `P-167`, in parallel with `P-168`. New code only: today's code, listed below, stays as the reference and moves in `P-171`. Read the whole group plan first: §1 Goal, §2 Shared Decisions, `## Architecture & Codemap`.

The issue ledgers (`ISSUES.md`, `done/000-issues-archive.md`, a release's issues archive, the overflow) have the most hand-written table code in the kit:
- **Readers in `AAPP::State`:** `ledger_table`, `split_row`, `ledger_column`, `_row_regex`, `ledger_row`, `ledger_row_lines`, `ledger_rows`, `ledger_resolved_rows`, `ledger_ids`, `ledger_locate`, `ledger_cell`, `ledger_branch`, `ledger_branch_map`.
- **Writers in `AAPP::Issue`:** `_cell_count`, `_pad_row`, `_set_row_cell`, `ledger_add_row`, `ledger_set_cell`, `ledger_replace_row`, `ledger_drop_row`, `ledger_archive_row`, `archive_add_row`, `drop_matching_row`, `issue_log_row`, `_new_row`, `issue_branch_cell`, `offline_keep_closed_row`; `AAPP::Plan::ledger_relink`.
- **Runners that split rows themselves:** `issue` `abort`, `branch`, `close`, `fix`, `queue`; `offline`; `plan draft`.
- **Checks in `AAPP::Health`:** the issues table shape, Pair 1 and Pair 8.
- **The work queue** (`issues_road_map.md`), a list: readers in `AAPP::State` (`queue_line_done`, `roadmap_entries`, `_roadmap_heading`, `roadmap_queue_entries`, `_queue_entry_of`, `roadmap_queue_level`, `roadmap_queue_date`, `_roadmap_section_ids`, `roadmap_blockers`, `roadmap_queued`, `roadmap_sections`); writers in `AAPP::Issue` (`roadmap_queue_set`, `roadmap_queue_add`, `roadmap_add_blocker`, `roadmap_prune`); `AAPP::Hooks::PreCommit`'s prune; `Health::check_roadmap_sections`; `AAPP::TestRepo::roadmap_text` seeds it.

---

## 2. Technical Blueprint

### 2.1 `AAPP::Ledger::Issues`
A kind of `AAPP::Ledger` for the active issues and the archives.
- **Row kinds:** an active row (`#`, severity, type, date, location, symptom, target plan / fix, status, branch) and an archive row (`#`, severity, type, opened, resolved, target commit / release, resolution, branch); `active_parse` / `archive_parse`, `active_render` / `archive_render`. The `Branch` column stays optional, added last by the first write that names a branch. `active_parse` slices fixed left cells (`#`..`Location`) forward with `index` and fixed right cells (`Target Plan / Fix`, `Status`, optional `Branch`) backward with `rindex`, taking `Symptom / Problem` verbatim between them with no `\x01` masking or regex `split`.
- **Writes, one row each:** `add` (end of the file: `ISSUES.md` and the archives are single tables), `set_cell` (by column name), `replace`, `drop`, `archive` (drop from the active table, add to the archive, with the overflow as today).
- **Lookups:** `find($id)` (normalised through `AAPP::State::issue_id_normalize`), `ids`, `resolved`, `branch_of`, `branch_map`; lists in file order, a caller that shows newest first `reverse`s.

### 2.2 `AAPP::Ledger::IssueQueue`
A kind of `AAPP::Ledger` over its list sections (`P-167`).
- **Line kinds:** a blocker line `- [ ] #<n> -> <text> (blocks P-<id>)` and a queued line `- [ ] #<n> -> <symptom> (queued <date>)`; a ticked line (`- [x]`) is done; `blocker_parse` / `blocker_render`, `queued_parse` / `queued_render`.
- **Sections:** `🧱 Plan Blockers`; the levels `🔺 Urgent`, `Normal`, `Low` under `📋 Queued`, oldest first inside a level.
- **Writes, one line each:** `blocker_add`, `queue_add($id, $level)`, `queue_set($id, $level)` (moves a queued line), `prune($id)`.
- **Lookups:** `blockers`, `queued` (in order), `level_of($id)`, `date_of($id)`, `sections`.

### 2.3 New code only
The modules take their paths from `AAPP::Paths` (`P-167`). No caller moves here: `AAPP::State`, `AAPP::Issue`, `AAPP::Plan::ledger_relink`, `AAPP::Hooks::PreCommit`, `AAPP::TestRepo`, `Health` and the runners move onto them in `P-171`. A tracker provider that holds the issues keeps its exchange: §2.1 is the local ledger only.

### 2.4 Equivalence tests
While today's code exists, each row kind and write is checked against it on the same ledger text (fixtures copied from `ISSUES.md`, the issues archive and a release's, one without a `Branch` column), on cells and row text, file order excepted:
- `active_parse` and `archive_parse` give the cells `AAPP::State::split_row` / `ledger_cell` give; `find`, `ids`, `resolved`, `branch_of`, `branch_map` give what `ledger_row`, `ledger_ids`, `ledger_resolved_rows`, `ledger_branch`, `ledger_branch_map` give.
- `add`, `set_cell`, `replace`, `drop` and `archive` write the row text `AAPP::Issue`'s `ledger_add_row`, `ledger_set_cell`, `ledger_replace_row`, `ledger_drop_row` and `ledger_archive_row` write, the overflow included; added rows go to the end, not the top.
- `::IssueQueue`'s lookups give what `roadmap_blockers`, `roadmap_queued`, `roadmap_queue_level`, `roadmap_queue_date`, `roadmap_sections` and `queue_line_done` give; its writes write the lines `roadmap_add_blocker`, `roadmap_queue_add`, `roadmap_queue_set` and `roadmap_prune` write.
`P-171` removes these tests with the old code; the fixture tests stay.

### 🔄 Migration & Compatibility Strategy
- **Compatibility Mode**: `Clean Break` (Default)
- **Fallback Inventory**: `None (Clean Break)`. Rows keep their text byte for byte; tables hold them oldest first (group §2).

---

## 🔨 3. Implementation Steps & Execution Checklist
*Phased progression checklist. Mark tasks completed (`[x]`) as you progress so any interrupted or resumed session knows exactly where to pick up.*

### Phase 1: The type modules
- [ ] Task 1.1: `AAPP::Ledger::Issues` (§2.1), contract `lib/docs/core/ledger_issues.md`, tests `t/core/ledger_issues.t` on fixture text of each ledger and of a table without `Branch`.
- [ ] Task 1.2: `AAPP::Ledger::IssueQueue` (§2.2), contract `lib/docs/core/ledger_issue_queue.md`, tests `t/core/ledger_issue_queue.t`.

### Phase 2: Equivalence
- [ ] Task 2.1: The equivalence tests of §2.4 in `t/core/ledger_issues.t` and `t/core/ledger_issue_queue.t`, on fixtures copied from the real ledgers and queue.

### Phase 3: Verification & Documentation
- [ ] Task 3.1: Run the full suite.
- [ ] Task 3.2: Verify `CHANGELOG.md` updates and run syntax checks.
- [ ] Task 3.3: Log every finding outside the Target Files as an issue (`aapp issue log`); none stays in chat only.

---

## 💥 4. Blast Radius & System Boundaries
*Defines exactly what files may be modified or created. Serves as a strict boundary wall for execution.*

### 📂 Target Files (Modifications & Additions)
> **Rule for Execution Agent:** You are strictly forbidden from modifying any files outside of this explicit list without prior human approval.
>
> **Authoring rule:** the **first** `backticked path` on a line is the target. Everything after it is prose — the pre-commit hook ignores it, so naming another file in a description does *not* grant access to it. To add a second file, give it its own line. (`NEW FILE` and similar markers are skipped, so the path after them is used.)
- [ ] `NEW FILE` -> `lib/AAPP/Ledger/Issues.pm` -> §2.1.
- [ ] `NEW FILE` -> `lib/docs/core/ledger_issues.md` -> Its contract.
- [ ] `NEW FILE` -> `t/core/ledger_issues.t` -> Its tests.
- [ ] `NEW FILE` -> `lib/AAPP/Ledger/IssueQueue.pm` -> §2.2.
- [ ] `NEW FILE` -> `lib/docs/core/ledger_issue_queue.md` -> Its contract.
- [ ] `NEW FILE` -> `t/core/ledger_issue_queue.t` -> Its tests.

### 🛑 Out of Bounds (Do Not Touch)
- [ ] `lib/AAPP/State.pm` -> Its ledger code is the reference; `P-171` moves it.
- [ ] `lib/AAPP/Issue.pm` -> The reference; `P-171` moves it.
- [ ] `lib/AAPP/Runner/` -> No caller moves here (`P-171`).
- [ ] `lib/AAPP/Paths.pm` -> Its ledger paths come from `P-167`.
- [ ] `lib/AAPP/Tests.pm` -> `P-167` registers the module.
- [ ] `examples/plugins/` -> The tracker providers' exchange is unchanged.
- [ ] `templates/` -> The ledger templates keep their text.

### Amendments
- **DEV-1** 2026-12-22 · `lib/AAPP/Ledger/Issues.pm` · active_parse and archive_parse take the row hash AAPP::Ledger gives, not the raw line sliced with index/rindex: the base already splits each row keeping escaped pipes and offers no raw-row read; a row with a bare pipe fails closed in the base (as P-168's Impact Summary)
- **DEV-2** 2026-12-22 · `lib/AAPP/Ledger/Issues.pm` · renderers give cells by header name and add/replace take those cells (as P-168's DEV-1); the id field is the body (312); archive takes its date from the caller and leaves the work queue to IssueQueue::prune; set_cell also takes the archive's Target Commit / Release (archive_commit_cell)
- **DEV-3** 2026-12-22 · writes refuse where today's pass: set_cell of an observation cell, drop of an id with no row, queue_add of an issue queued already (queue_set moves it), blocker_add with no Plan Blockers section (today creates it)
- **DEV-4** 2026-12-22 · extras for P-171: parse, issues, active_table/archive_table, IssueQueue::done_ids (PreCommit's prune of ticked lines), prune's third value; the overflow is created with O_EXCL from the archive's head (the base creates no file), its rows then appended under the lease

---

## ❓ 5. Open Questions (Optional / Gate)
*(None — design is fully specified)*

---

## 📦 6. Change Log & Refinement History
* **2026-12-22:** Plan activated into ⚡ In Development via start.
* **2026-12-22:** Plan locked and frozen into 🔷 Frozen via freeze.
*Tracks how the plan evolved across sessions.*
* **2026-11-17:** Drafted as member 3 of `P-166`.
* **2026-11-19:** `AAPP::Ledger::IssueQueue` for the work queue (group Q2).
<!-- An implementation review adds `## 🔍 7. Implementation Review` (findings, `aapp review flag`) and
     `## 🧩 8. Review Fixes` (the implementer's answers, `aapp review fix`) here, written on first use.
     Neither is written by hand; `aapp review check <id>` lists what is still open (exit 1), so a
     `pre-done` gate can refuse a plan with open findings or unticked fixes. -->

