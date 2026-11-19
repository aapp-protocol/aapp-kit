# 🗺️ Plan P-171: Ledger Switch
* **Created:** 2026-11-17 | **Last Refined:** 2026-11-17
* **Target Issue / Milestone:** P-166 (Ledger Documents)
* **Plan ID:** P-171
* **Changelog:** Changed: every plan and issue ledger is read and written through the ledger modules; the hand-written ledger code is removed
* **Commit Mode:** microcommits
* **Changelog Mode:** plan
* **Status:** 🟣 Under Review
* **Also Closes:** #251
* **Base:** none
* **Group:** P-166
* **Commits:** none
<!-- AAPP-PROTOCOL:START v0.9.0 -->
<!-- DO NOT EDIT THIS BLOCK DIRECTLY - IT IS MANAGED BY AAPP INIT. PLACE CUSTOMIZATIONS OUTSIDE. -->
<!-- Status must be exactly ONE of: 🟣 Under Review | 📝 Refining | 🔷 Frozen | ⚡ In Development | 🟥 BLOCKED | ✅ Done
     The pre-commit hook and write-guard read this line. A 🔷 Frozen plan is an approved backlog
     specification. A ⚡ In Development plan enforces the locked blast radius during implementation.
     A plan whose Status says BLOCKED grants no commit rights at all. A ✅ Done plan is archived in
     .plans/done/ and records terminal completion in the archive ledger. -->

> ### ⚡ Critical Execution Invariants (Read Before Writing Code)
> 1. **Blast Radius Lock**: You are strictly confined to the files listed under `### 📂 Target Files`. If write-guard refuses an edit, **do NOT bypass it** with shell scripts or sed — ask the user to add the file to Target Files first.
> 2. **Changelog Requirement**: Every commit touching source code **must** update `CHANGELOG.md` (or `.plans/CHANGELOG.md`). Run syntax checks and automated tests *before* updating the changelog.
> 3. **Attribution Trailer**: Respect configured repo attribution (`git config aapp.aiAttribution`: `none | lax | strict | notes`). When operating in `lax` or `strict` mode, AI commits must carry standard emailless semantic trailers (`AI-Agent:`, `AI-Vendor:`, `AI-Model:`). Synthetic emails are forbidden.
> 4. **Plan-Bound Commits**: Commit implementation with `aapp commit "<msg>" [agent <Agent> vendor <Vendor> model <Model>] [note "<text>"]` (or set `AAPP_AGENT_*`) so the plan records its commits. Never stage or commit the plan file yourself — the helper commits it alone. `aapp done` archives only recorded work.
> 5. **Mid-Execution Bugs**:
>    - *Non-blocking* (a bug, gap or stale text, including outside your Target Files): do not fix it; log it as an issue (`aapp issue log <sev> <type> "<symptom>" file <path>…`) and continue your plan.
>    - *Blocking and unrelated to this plan's change* (even in one of your own Target Files): run `aapp issue hotfix "<text>" file <path>…` (add `plan` when it clearly needs its own plan) and stop; it logs the issue, queues it and blocks this plan (in a single checkout it also stashes your uncommitted work in those files). The fix runs in the main checkout (`aapp issue fix next-blocker`).
>    - *Caused by this plan's change, or in code it must rewrite anyway*: that is plan work; fix it here.
> 6. **User Documentation Sync**: If your implementation introduces or alters user-facing behavior, CLI commands/options, configuration flags, or operational workflows, you **must** update documentation in accordance with the locations and conventions defined in `.agents/PROJECT.MD` (e.g. `MANUAL.md`, `README.md`, or `docs/`). End users and adopters must never be left guessing about new or changed system behavior. Documentation files and `.agents/PROJECT.MD` are always-allowed workspace invariants.
> 7. **Architecture & Codemap Sync**: If your implementation introduces new files, functions, CLI verbs, or alters architectural boundaries, you **must** update `ARCHITECTURE.md` and `.agents/CODEMAP.md` (or repo-root `CODEMAP.md`). Both files are always-allowed workspace invariants. A group member (`* **Group:**`) leaves both to its group plan's `## Architecture & Codemap` section, which the group's `done` applies.
> 8. **Fail-Closed Invariant**: Silent fallbacks (`|| true`, `|| pwd`, unchecked defaults, empty catch blocks) are strictly prohibited. Every operation must fail closed with a clear diagnostic unless a fallback is explicitly justified in code comments and registered under §2's Fallback Inventory.
<!-- AAPP-PROTOCOL:END -->

---

## 1. Context & Architectural Goal
Member 5 of group `P-166` (*Ledger Documents*), last, after `P-170`. Read the whole group plan first: §1 Goal, §2 Shared Decisions, `## Architecture & Codemap`.

`P-167`–`P-169` built the ledger modules beside today's code and proved them equal to it (equivalence tests). This member moves every caller onto them and removes the old code, so the kit has one way to read and write a ledger. The inventory of today's code is in `P-168` §1 (plan ledgers) and `P-169` §1 (issue ledgers); `t/core/ledger_calls.t`'s allow-list names every caller left.

---

## 2. Technical Blueprint

### 2.1 Plan ledgers
- `done`: its plan row through `::Archive::plan_add`; a squash's record correction (`AAPP::Plan::sq_correct_records`) through `plan_commit_swap`. `archive_ledger_add`, `archive_ledger_swap`, `archive_commit_cell` leave `AAPP::Plan`.
- `abort`: its row through `::Aborted::add`; `restore` drops it through `::Aborted::drop`; `_aborted_ledger_drop` leaves.
- `release`: `roll_ledgers` and the release's own ledger through `::Archive` (`release_add`, `unreleased_clear`, the release ledger written row by row).
- `init`: the next plan id from `::Archive::plan_ids`.
- `Health`: the archive ledger from `AAPP::Paths`.

### 2.2 Issue ledgers: the accessors keep their names
As in `P-163`: the public `AAPP::State` ledger readers (`ledger_row`, `ledger_rows`, `ledger_cell`, `ledger_ids`, `ledger_resolved_rows`, `ledger_branch`, `ledger_branch_map`, `ledger_locate`, …) and `AAPP::Issue` writers (`ledger_add_row`, `ledger_set_cell`, `ledger_replace_row`, `ledger_drop_row`, `ledger_archive_row`, `archive_add_row`, …) keep their names and signatures and go through `::Issues`, so their callers do not change. The private helpers (`split_row`, `_row_regex`, `ledger_table`, `ledger_column`, `_cell_count`, `_pad_row`, `_set_row_cell`, `_new_row`) leave. `AAPP::Plan::ledger_relink` goes through `::Issues`. The runners that split rows themselves (`issue` `abort`, `branch`, `close`, `fix`, `queue`; `offline`; `plan draft`) move onto the accessors. `Health`'s issue checks read rows through `::Issues`.

### 2.2a Queues: the accessors keep their names
- **Work queue:** `AAPP::State`'s public readers (`roadmap_blockers`, `roadmap_queued`, `roadmap_queue_entries`, `roadmap_queue_level`, `roadmap_queue_date`, `roadmap_sections`, `roadmap_entries`, `queue_line_done`) and `AAPP::Issue`'s writers (`roadmap_queue_set`, `roadmap_queue_add`, `roadmap_add_blocker`, `roadmap_prune`) keep their names and go through `::IssueQueue`; the private helpers (`_roadmap_heading`, `_queue_entry_of`, `_roadmap_section_ids`) leave. `AAPP::Hooks::PreCommit`'s prune and `Health::check_roadmap_sections` read through `::IssueQueue`; `AAPP::TestRepo::roadmap_text` seeds its lines through it.
- **Plans queue:** `AAPP::Plan`'s `queue_entries`, `queue_set`, `queue_prune` keep their names and go through `::PlanQueue`; `queue_file` becomes `AAPP::Paths::plans_queue`. `Runner/Status.pm`'s hand read of the board order goes through `queue_entries`.

### 2.3 Paths
Every hand-typed ledger and queue path (`State::ledger_path`, `Health`, `Init`, `Release`, `Done`, `Abort`, `Plan`, `Status`) becomes the `AAPP::Paths` accessor.

### 2.4 Row order
With the writers, the kit's own ledgers flip once to oldest first (group §2): `ISSUES.md`, the issues archive and its overflow, both tables of the archive ledger, the aborted ledger and each release's ledgers. Same rows, same text, reversed order; nothing detects or migrates an adopter's file (clean break). The §2.2 accessors that return rows newest first today keep that order by `reverse` in memory, so `status`, `queue`, `offline`, `release` and `Health` read them as before.

### 2.5 Closing
- `ledger_calls.t`'s allow-list is empty; the scan then refuses any new hand-written ledger code.
- The equivalence tests of `P-168` and `P-169` go with the old code; their fixture tests stay.
- Tests that read the ledgers by hand read them through the modules.
- A test that expects the old order, or calls a helper that leaves, is changed to the new code; no shim keeps the old behaviour for it.

### 🔄 Migration & Compatibility Strategy
- **Compatibility Mode**: `Clean Break` (Default)
- **Fallback Inventory**: `None (Clean Break)`. No old ledger function stays as a wrapper beyond the public accessors of §2.2, which keep their names on purpose.

---

## 🔨 3. Implementation Steps & Execution Checklist
*Phased progression checklist. Mark tasks completed (`[x]`) as you progress so any interrupted or resumed session knows exactly where to pick up.*

### Phase 1: Plan ledgers
- [ ] Task 1.1: `done` and the squash's commit swap onto `::Archive` (§2.1).
- [ ] Task 1.2: `abort` and `restore` onto `::Aborted`.
- [ ] Task 1.3: `release` onto `::Archive`.
- [ ] Task 1.4: `init`'s next plan id and `Health`'s archive ledger.

### Phase 2: Issue ledgers
- [ ] Task 2.1: `AAPP::State`'s readers through `::Issues`, names kept; the private helpers leave (§2.2).
- [ ] Task 2.2: `AAPP::Issue`'s writers and `AAPP::Plan::ledger_relink` through `::Issues`.
- [ ] Task 2.3: The runners that split rows themselves onto the accessors.
- [ ] Task 2.4: `Health`'s issue checks through `::Issues`.

### Phase 2a: Queues
- [ ] Task 2a.1: The work queue's accessors, the pre-commit prune, `Health` and the test seed through `::IssueQueue` (§2.2a).
- [ ] Task 2a.2: The plans queue's accessors and `status`'s board order through `::PlanQueue` (§2.2a).

### Phase 3: Paths and closing
- [ ] Task 3.1: Every ledger path from `AAPP::Paths` (§2.3).
- [ ] Task 3.2: The kit's ledgers flipped to oldest first; the accessors `reverse` where they list newest first (§2.4).
- [ ] Task 3.3: `ledger_calls.t`'s allow-list empty; the equivalence tests removed (§2.5).
- [ ] Task 3.4: Tests that read the ledgers by hand through the modules; tests that expect the old order changed (§2.5).

### Phase 4: Verification & Documentation
- [ ] Task 4.1: Run the full suite; `issue_ledger.t`, `aapp_lib.t`, `issue.t`, `offline.t`, `release.t`, `kit_release_hook.t`, `plan_restore.t`, `plan/done.t`, `plan/abort.t` pass, changed only where the row order or a removed helper changed.
- [ ] Task 4.2: Verify `CHANGELOG.md` updates and run syntax checks.
- [ ] Task 4.3: Log every finding outside the Target Files as an issue (`aapp issue log`); none stays in chat only.

---

## 💥 4. Blast Radius & System Boundaries
*Defines exactly what files may be modified or created. Serves as a strict boundary wall for execution.*

### 📂 Target Files (Modifications & Additions)
> **Rule for Execution Agent:** You are strictly forbidden from modifying any files outside of this explicit list without prior human approval.
>
> **Authoring rule:** the **first** `backticked path` on a line is the target. Everything after it is prose — the pre-commit hook ignores it, so naming another file in a description does *not* grant access to it. To add a second file, give it its own line. (`NEW FILE` and similar markers are skipped, so the path after them is used.)
- [ ] `lib/AAPP/Plan.pm` -> Archive and aborted ledger code leaves; `ledger_relink` through `::Issues`; paths.
- [ ] `lib/AAPP/State.pm` -> Issue ledger readers through `::Issues`; private helpers leave; paths.
- [ ] `lib/AAPP/Issue.pm` -> Issue ledger writers through `::Issues`.
- [ ] `lib/AAPP/Health.pm` -> Ledgers through the modules and `AAPP::Paths`.
- [ ] `lib/AAPP/Runner/Plan/Done.pm` -> Plan row through `::Archive`.
- [ ] `lib/AAPP/Runner/Plan/Abort.pm` -> Row through `::Aborted`.
- [ ] `lib/AAPP/Runner/Release.pm` -> Release rows through `::Archive`.
- [ ] `lib/AAPP/Runner/Init.pm` -> Next plan id from `::Archive`.
- [ ] `lib/AAPP/Runner/Issue/Abort.pm` -> Rows through the accessors.
- [ ] `lib/AAPP/Runner/Issue/Branch.pm` -> Rows through the accessors.
- [ ] `lib/AAPP/Runner/Issue/Close.pm` -> Rows through the accessors.
- [ ] `lib/AAPP/Runner/Issue/Fix.pm` -> Rows through the accessors.
- [ ] `lib/AAPP/Runner/Issue/Queue.pm` -> Rows through the accessors.
- [ ] `lib/AAPP/Runner/Offline.pm` -> Rows through the accessors.
- [ ] `lib/AAPP/Runner/Plan/Draft.pm` -> Rows through the accessors.
- [ ] `t/core/ledger_calls.t` -> The allow-list empties.
- [ ] `lib/docs/core/ledger_calls.md` -> Its test line says the list is empty.
- [ ] `t/core/ledger_archive.t` -> Equivalence tests leave.
- [ ] `t/core/ledger_aborted.t` -> Equivalence tests leave.
- [ ] `t/core/ledger_issues.t` -> Equivalence tests leave.
- [ ] `t/core/ledger_plan_queue.t` -> Equivalence tests leave.
- [ ] `t/core/ledger_issue_queue.t` -> Equivalence tests leave.
- [ ] `lib/docs/core/ledger_plan_queue.md` -> Their test lines leave.
- [ ] `lib/docs/core/ledger_issue_queue.md` -> Their test lines leave.
- [ ] `lib/AAPP/Runner/Status.pm` -> Board order through `queue_entries`.
- [ ] `lib/AAPP/Hooks/PreCommit.pm` -> Queue prune through `::IssueQueue`.
- [ ] `lib/AAPP/TestRepo.pm` -> Queue seed through `::IssueQueue`.
- [ ] `lib/docs/core/ledger_archive.md` -> Their test lines leave.
- [ ] `lib/docs/core/ledger_aborted.md` -> Their test lines leave.
- [ ] `lib/docs/core/ledger_issues.md` -> Their test lines leave.
- [ ] `t/core/release.t` -> Ledger reads through the modules.
- [ ] `t/core/kit_release_hook.t` -> Ledger reads through the modules.
- [ ] `t/verb/plan_restore.t` -> Ledger reads through the modules.
- [ ] `t/verb/plan/done.t` -> Ledger reads through the modules.
- [ ] `t/verb/plan/abort.t` -> Ledger reads through the modules.
- [ ] `t/core/issue_ledger.t` -> Follows the private helpers that leave.
- [ ] `t/core/aapp_lib.t` -> Follows the private helpers that leave.
- [ ] `lib/docs/core/issue_ledger.md` -> Its test lines.
- [ ] `lib/docs/core/aapp_lib.md` -> Its test lines.

### 🛑 Out of Bounds (Do Not Touch)
- [ ] `lib/AAPP/Ledger/` -> The modules are used as `P-168` and `P-169` left them; a gap is an amendment request.
- [ ] `examples/plugins/` -> The tracker providers' exchange is unchanged.
- [ ] `templates/` -> The ledger templates keep their text.

---

## ❓ 5. Open Questions (Optional / Gate)
*(None — design is fully specified)*

---

## 📦 6. Change Log & Refinement History
*Tracks how the plan evolved across sessions.*
* **2026-11-17:** Drafted as member 5 of `P-166`: the switch.
* **2026-11-19:** The two queues' callers onto `::PlanQueue` and `::IssueQueue` (group Q2).
<!-- An implementation review adds `## 🔍 7. Implementation Review` (findings, `aapp review flag`) and
     `## 🧩 8. Review Fixes` (the implementer's answers, `aapp review fix`) here, written on first use.
     Neither is written by hand; `aapp review check <id>` lists what is still open (exit 1), so a
     `pre-done` gate can refuse a plan with open findings or unticked fixes. -->

