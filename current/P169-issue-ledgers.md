# 🗺️ Plan P-169: Issue Ledgers
* **Created:** 2026-11-17 | **Last Refined:** 2026-11-17
* **Target Issue / Milestone:** P-166 (Ledger Documents)
* **Plan ID:** P-169
* **Changelog:** Changed: the active issues and the issues archive are read and written through `AAPP::Doc::Ledger::Issues`
* **Commit Mode:** microcommits
* **Changelog Mode:** plan
* **Status:** 🟣 Under Review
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
<!-- * **Blocked On:** #<num>        <- written by verbs: 'aapp issue hotfix' or 'aapp refine <id> blocked <num>' adds it; 'aapp issue close' removes it -->
<!-- * **Emergency Hotfixes:** #<num> <- append-only, written by 'aapp issue hotfix'; more than aapp.maxEmergencyHotfixes blocks the plan for good -->
<!-- * **Also Closes:** #<n>, #<m>  <- written by 'aapp refine <id> closes <num> [remove]': further issues this plan sorts; 'aapp done' closes them with the plan's commit -->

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
Member 3 of group `P-166` (*Ledger Documents*), after `P-168`. Read the whole group plan first: §1 Goal, §2 Shared Decisions, `## Architecture & Codemap`.

The issue ledgers (`ISSUES.md`, `done/000-issues-archive.md`, a release's issues archive, the overflow) have the most hand-written table code in the kit:
- **Readers in `AAPP::State`:** `ledger_table`, `split_row`, `ledger_column`, `_row_regex`, `ledger_row`, `ledger_row_lines`, `ledger_rows`, `ledger_resolved_rows`, `ledger_ids`, `ledger_locate`, `ledger_cell`, `ledger_branch`, `ledger_branch_map`.
- **Writers in `AAPP::Issue`:** `_cell_count`, `_pad_row`, `_set_row_cell`, `ledger_add_row`, `ledger_set_cell`, `ledger_replace_row`, `ledger_drop_row`, `ledger_archive_row`, `archive_add_row`, `drop_matching_row`, `issue_log_row`, `_new_row`, `issue_branch_cell`, `offline_keep_closed_row`; `AAPP::Plan::ledger_relink`.
- **Runners that split rows themselves:** `issue` `abort`, `branch`, `close`, `fix`, `queue`; `offline`; `plan draft`.
- **Checks in `AAPP::Health`:** the issues table shape, Pair 1 and Pair 8.

---

## 2. Technical Blueprint

### 2.1 `AAPP::Doc::Ledger::Issues`
A kind of `AAPP::Doc::Ledger` for the active issues and the archives.
- **Row kinds:** an active row (`#`, severity, type, date, location, symptom, target plan / fix, status, branch) and an archive row (`#`, severity, type, opened, resolved, target commit / release, resolution, branch); `active_parse` / `active_render`, `archive_parse` / `archive_render`. The `Branch` column stays optional, added last by the first write that names a branch.
- **Writes, one row each:** `add`, `set_cell` (by column name), `replace`, `drop`, `archive` (drop from the active table, add to the archive, with the overflow as today).
- **Lookups:** `find($id)` (normalised through `AAPP::State::issue_id_normalize`), `ids`, `resolved`, `branch_of`, `branch_map`.

### 2.2 The accessors keep their names
As in `P-163`: the public `AAPP::State` and `AAPP::Issue` ledger functions keep their names and signatures and go through §2.1, so callers that use them do not change. The private helpers (`split_row`, `_row_regex`, `_cell_count`, `_pad_row`, `_set_row_cell`) leave. Runners that split rows themselves move onto the accessors.

### 2.3 Paths and providers
The issue ledger paths come from `AAPP::Paths` (`ledger_path` moves there or reads from it). A tracker provider that holds the issues keeps its exchange: §2.1 is the local ledger only.

### 🔄 Migration & Compatibility Strategy
- **Compatibility Mode**: `Clean Break` (Default)
- **Fallback Inventory**: `None (Clean Break)`. Rows keep their text byte for byte.

---

## 🔨 3. Implementation Steps & Execution Checklist
*Phased progression checklist. Mark tasks completed (`[x]`) as you progress so any interrupted or resumed session knows exactly where to pick up.*

### Phase 1: The type module
- [ ] Task 1.1: `AAPP::Doc::Ledger::Issues` (§2.1), contract `lib/docs/core/doc_ledger_issues.md`, tests `t/core/doc_ledger_issues.t` on fixture text of each ledger and of a table without `Branch`.

### Phase 2: The accessors and callers
- [ ] Task 2.1: `AAPP::State`'s ledger readers through §2.1, names kept (§2.2); the private helpers leave.
- [ ] Task 2.2: `AAPP::Issue`'s writers and `AAPP::Plan::ledger_relink` through §2.1.
- [ ] Task 2.3: The runners that split rows themselves onto the accessors.
- [ ] Task 2.4: `AAPP::Health`'s issue checks read rows through §2.1.
- [ ] Task 2.5: The issue paths from `AAPP::Paths` (§2.3).
- [ ] Task 2.6: Their entries leave `ledger_calls.t`'s allow-list; it is empty.

### Phase 3: Verification & Documentation
- [ ] Task 3.1: Run the full suite; `issue_ledger.t`, `aapp_lib.t`, `issue.t` and `offline.t` pass unchanged in what they check.
- [ ] Task 3.2: Verify `CHANGELOG.md` updates and run syntax checks.
- [ ] Task 3.3: Log every finding outside the Target Files as an issue (`aapp issue log`); none stays in chat only.

---

## 💥 4. Blast Radius & System Boundaries
*Defines exactly what files may be modified or created. Serves as a strict boundary wall for execution.*

### 📂 Target Files (Modifications & Additions)
> **Rule for Execution Agent:** You are strictly forbidden from modifying any files outside of this explicit list without prior human approval.
>
> **Authoring rule:** the **first** `backticked path` on a line is the target. Everything after it is prose — the pre-commit hook ignores it, so naming another file in a description does *not* grant access to it. To add a second file, give it its own line. (`NEW FILE` and similar markers are skipped, so the path after them is used.)
- [ ] `NEW FILE` -> `lib/AAPP/Doc/Ledger/Issues.pm` -> §2.1.
- [ ] `NEW FILE` -> `lib/docs/core/doc_ledger_issues.md` -> Its contract.
- [ ] `NEW FILE` -> `t/core/doc_ledger_issues.t` -> Its tests.
- [ ] `lib/AAPP/State.pm` -> Ledger readers through §2.1.
- [ ] `lib/AAPP/Issue.pm` -> Ledger writers through §2.1.
- [ ] `lib/AAPP/Plan.pm` -> `ledger_relink` through §2.1.
- [ ] `lib/AAPP/Health.pm` -> Issue checks through §2.1.
- [ ] `lib/AAPP/Paths.pm` -> The issue ledger paths.
- [ ] `lib/docs/core/paths.md` -> Their contract lines.
- [ ] `t/core/paths.t` -> Their tests.
- [ ] `lib/AAPP/Runner/Issue/Abort.pm` -> Rows through the accessors.
- [ ] `lib/AAPP/Runner/Issue/Branch.pm` -> Rows through the accessors.
- [ ] `lib/AAPP/Runner/Issue/Close.pm` -> Rows through the accessors.
- [ ] `lib/AAPP/Runner/Issue/Fix.pm` -> Rows through the accessors.
- [ ] `lib/AAPP/Runner/Issue/Queue.pm` -> Rows through the accessors.
- [ ] `lib/AAPP/Runner/Offline.pm` -> Rows through the accessors.
- [ ] `lib/AAPP/Runner/Plan/Draft.pm` -> Rows through the accessors.
- [ ] `t/core/ledger_calls.t` -> The allow-list empties.
- [ ] `lib/AAPP/Tests.pm` -> `%LIBRARIES` registers the module.

### 🛑 Out of Bounds (Do Not Touch)
- [ ] `examples/plugins/` -> The tracker providers' exchange is unchanged.
- [ ] `templates/` -> The ledger templates keep their text.

---

## ❓ 5. Open Questions (Optional / Gate)
*(None — design is fully specified)*

---

## 📦 6. Change Log & Refinement History
*Tracks how the plan evolved across sessions.*
* **2026-11-17:** Drafted as member 3 of `P-166`.
<!-- An implementation review adds `## 🔍 7. Implementation Review` (findings, `aapp review flag`) and
     `## 🧩 8. Review Fixes` (the implementer's answers, `aapp review fix`) here, written on first use.
     Neither is written by hand; `aapp review check <id>` lists what is still open (exit 1), so a
     `pre-done` gate can refuse a plan with open findings or unticked fixes. -->

