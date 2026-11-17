# 🗺️ Plan P-168: Plan Ledgers
* **Created:** 2026-11-17 | **Last Refined:** 2026-11-17
* **Target Issue / Milestone:** P-166 (Ledger Documents)
* **Plan ID:** P-168
* **Changelog:** Changed: the archive, release and aborted ledgers are read and written through `AAPP::Doc::Ledger::Archive` and `::Aborted`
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
Member 2 of group `P-166` (*Ledger Documents*), after `P-167`. Read the whole group plan first: §1 Goal, §2 Shared Decisions, `## Architecture & Codemap`.

The plan ledgers are written and read by hand today:
- **Archive ledger** (`done/000-archive-ledger.md`): `done` adds a plan row (`AAPP::Plan::archive_ledger_add`, after the first separator: #240), a squash's record correction swaps its commit (`AAPP::Plan::sq_correct_records` through `archive_ledger_swap` and `archive_commit_cell`), `release` adds a release row and empties the unreleased table (`AAPP::Runner::Release::roll_ledgers`), `init` scans every row for the highest plan id (`Init.pm` next plan id), `Health` finds the file by hand.
- **Release ledgers** (`release/<v>/000-archive-ledger.md`): written by `release`, read by `init` and `Health`.
- **Aborted ledger** (`aborted/000-aborted-ledger.md`): `abort` adds a row (`Runner/Plan/Abort.pm`, through the same `archive_ledger_add`), `restore` drops it (`AAPP::Plan::_aborted_ledger_drop`).

---

## 2. Technical Blueprint

### 2.1 `AAPP::Doc::Ledger::Archive`
A kind of `AAPP::Doc::Ledger` for the archive ledger and each release's ledger.
- **Row kinds:** a plan row (date, `Plan ID`, plan file link, target issue, verification commit, summary) and a release row (tag, date, tag ledger link, plan count, issue count, commit, summary); `plan_row_parse` / `plan_row_render`, `release_row_parse` / `release_row_render`.
- **Tables:** Current Unreleased Cycle (plan rows) and Shipped Releases (release rows) by heading; a release's ledger has one table of plan rows.
- **Writes:** `plan_add` (top of Current Unreleased Cycle), `plan_commit_swap`, `release_add` (top of Shipped Releases) with `unreleased_clear`.
- **Lookups:** `find_by_id`, `find_by_slug` (the linked file's stem, exact, then part of it), `plan_ids` (for the next id), `releases` (from Shipped Releases, newest first).

### 2.2 `AAPP::Doc::Ledger::Aborted`
- **Row kind:** date, `Plan ID`, plan file link, target issue, reason, commits; `row_parse` / `row_render`.
- **Writes:** `add` (top), `drop` (by plan file link).
- **Lookups:** `find_by_id`, `find_by_slug`.

### 2.3 Paths
`AAPP::Paths`: `archive_ledger`, `aborted_ledger`, `release_ledger($tag)`, `release_ledgers` (newest first by version number).

### 2.4 Callers
`done`, `abort`, `restore`, `release`, `init` (next plan id), `Health` (where the archive ledger is) and the squash's commit swap go through §2.1–2.3. Their entries leave `ledger_calls.t`'s allow-list.

### 🔄 Migration & Compatibility Strategy
- **Compatibility Mode**: `Clean Break` (Default)
- **Fallback Inventory**: `None (Clean Break)`. Rows keep their text byte for byte; a plan row goes under Current Unreleased Cycle (#240, unless fixed before).

---

## 🔨 3. Implementation Steps & Execution Checklist
*Phased progression checklist. Mark tasks completed (`[x]`) as you progress so any interrupted or resumed session knows exactly where to pick up.*

### Phase 1: The type modules
- [ ] Task 1.1: `AAPP::Doc::Ledger::Archive` (§2.1), contract `lib/docs/core/doc_ledger_archive.md`, tests `t/core/doc_ledger_archive.t`.
- [ ] Task 1.2: `AAPP::Doc::Ledger::Aborted` (§2.2), contract `lib/docs/core/doc_ledger_aborted.md`, tests `t/core/doc_ledger_aborted.t`.
- [ ] Task 1.3: The ledger paths in `AAPP::Paths` (§2.3), with their `paths` tests.

### Phase 2: The callers
- [ ] Task 2.1: `done` and the squash's commit swap (`sq_correct_records`) onto `::Archive`; `archive_ledger_add`, `archive_ledger_swap`, `archive_commit_cell` leave `AAPP::Plan`.
- [ ] Task 2.2: `release` (`roll_ledgers` and the release ledger) onto `::Archive`.
- [ ] Task 2.3: `abort` and `restore` onto `::Aborted`; `_aborted_ledger_drop` leaves.
- [ ] Task 2.4: `init`'s next plan id and `Health`'s ledger lookup through the modules and `AAPP::Paths`.
- [ ] Task 2.5: Their entries leave `ledger_calls.t`'s allow-list.

### Phase 3: Verification & Documentation
- [ ] Task 3.1: Run the full suite; the tests that read the ledgers (`release.t`, `kit_release_hook.t`, `plan_restore.t`, `plan/done.t`, `plan/abort.t`, `install.t`, `template_sync.t`) read them through the modules.
- [ ] Task 3.2: Verify `CHANGELOG.md` updates and run syntax checks.
- [ ] Task 3.3: Log every finding outside the Target Files as an issue (`aapp issue log`); none stays in chat only.

---

## 💥 4. Blast Radius & System Boundaries
*Defines exactly what files may be modified or created. Serves as a strict boundary wall for execution.*

### 📂 Target Files (Modifications & Additions)
> **Rule for Execution Agent:** You are strictly forbidden from modifying any files outside of this explicit list without prior human approval.
>
> **Authoring rule:** the **first** `backticked path` on a line is the target. Everything after it is prose — the pre-commit hook ignores it, so naming another file in a description does *not* grant access to it. To add a second file, give it its own line. (`NEW FILE` and similar markers are skipped, so the path after them is used.)
- [ ] `NEW FILE` -> `lib/AAPP/Doc/Ledger/Archive.pm` -> §2.1.
- [ ] `NEW FILE` -> `lib/docs/core/doc_ledger_archive.md` -> Its contract.
- [ ] `NEW FILE` -> `t/core/doc_ledger_archive.t` -> Its tests.
- [ ] `NEW FILE` -> `lib/AAPP/Doc/Ledger/Aborted.pm` -> §2.2.
- [ ] `NEW FILE` -> `lib/docs/core/doc_ledger_aborted.md` -> Its contract.
- [ ] `NEW FILE` -> `t/core/doc_ledger_aborted.t` -> Its tests.
- [ ] `lib/AAPP/Paths.pm` -> The ledger paths (§2.3).
- [ ] `lib/docs/core/paths.md` -> Their contract lines.
- [ ] `t/core/paths.t` -> Their tests.
- [ ] `lib/AAPP/Plan.pm` -> The archive and aborted ledger code leaves.
- [ ] `lib/AAPP/Runner/Plan/Done.pm` -> Plan row through `::Archive`.
- [ ] `lib/AAPP/Runner/Plan/Abort.pm` -> Row through `::Aborted`.
- [ ] `lib/AAPP/Runner/Release.pm` -> Release row and unreleased table through `::Archive`.
- [ ] `lib/AAPP/Runner/Init.pm` -> Next plan id from `::Archive::plan_ids`.
- [ ] `lib/AAPP/Health.pm` -> The archive ledger from `AAPP::Paths`.
- [ ] `t/core/ledger_calls.t` -> Allow-list entries leave.
- [ ] `t/core/release.t` -> Ledger reads through the modules.
- [ ] `t/core/kit_release_hook.t` -> Ledger reads through the modules.
- [ ] `t/verb/plan_restore.t` -> Ledger reads through the modules.
- [ ] `t/verb/plan/done.t` -> Ledger reads through the modules.
- [ ] `t/verb/plan/abort.t` -> Ledger reads through the modules.
- [ ] `lib/AAPP/Tests.pm` -> `%LIBRARIES` registers the two modules.

### 🛑 Out of Bounds (Do Not Touch)
- [ ] `lib/AAPP/State.pm` -> The resolver moves in `P-170`; the issue ledgers in `P-169`.
- [ ] `templates/` -> The ledger templates keep their text.

---

## ❓ 5. Open Questions (Optional / Gate)
*(None — design is fully specified; #240's lane is the group's Question 1)*

---

## 📦 6. Change Log & Refinement History
*Tracks how the plan evolved across sessions.*
* **2026-11-17:** Drafted as member 2 of `P-166`.
<!-- An implementation review adds `## 🔍 7. Implementation Review` (findings, `aapp review flag`) and
     `## 🧩 8. Review Fixes` (the implementer's answers, `aapp review fix`) here, written on first use.
     Neither is written by hand; `aapp review check <id>` lists what is still open (exit 1), so a
     `pre-done` gate can refuse a plan with open findings or unticked fixes. -->

