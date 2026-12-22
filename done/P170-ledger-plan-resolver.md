# 🗺️ Plan P-170: Ledger Plan Resolver
* **Created:** 2026-11-17
* **Last Refined:** 2026-12-21
* **Target Issue:** none
* **Milestone:** P-166 (Ledger Documents)
* **Plan ID:** P-170
* **Changelog:** Changed: archived plans are found through their ledgers, by id or by slug; the resolver gains the `aborted` and `release` scopes
* **Commit Mode:** microcommits
* **Changelog Mode:** plan
* **Status:** ✅ Done
* **Base:** `4d1ebafa` (feature/ledger-documents)
* **Worktree:** .workspace/P170 (plan/P170-ledger-plan-resolver)
* **Group:** P-166
* **Commits:** `3ce98644`
<!-- AAPP-PROTOCOL:START v0.9.0 -->
<!-- AAPP-PROTOCOL:END -->

---

## 1. Context & Architectural Goal
Member 4 of group `P-166` (*Ledger Documents*), after `P-168` and `P-169`, before the switch `P-171`. It changes the resolver only; the ledger writers of `restore` move in `P-171`. Read the whole group plan first: §1 Goal, §2 Shared Decisions, `## Architecture & Codemap`.

`AAPP::State::resolve_plan_path` scans folders: `current` (`current/`), `done` (`done/` and `release/*/plans/` in text order) and `all` (both). It never reaches `aborted/`; `plan restore` uses its own matcher, `AAPP::Plan::aborted_file`, a second copy of the matching. No caller uses `all` today; `done` uses the `done` scope to say a plan is already archived.

---

## 2. Technical Blueprint

### 2.1 Scopes
- **No scope (`current`):** `current/` by file name and `Plan ID`, as today. Every verb that changes a plan uses it; its cost is unchanged.
- **`done`:** the archive ledger's plan rows.
- **`aborted`:** the aborted ledger.
- **`release`:** each release's ledger, newest first (`AAPP::Paths::release_ledgers`).
- **`all`:** `current/`, then `done`, `aborted`, `release`, in that order.

### 2.2 Lookup in the ledgers
For every scope but `current`, the query is matched against the ledger rows (`AAPP::Ledger::Archive` and `::Aborted`), never by scanning a folder:
- **By id:** `P-12`, `p12` or `12` against the `Plan ID` cell.
- **By slug:** a file name or stem against the linked file's stem: exact first, then part of it.
- The first matching row in scope order wins; the resolver returns the file the row links to. A row whose file is missing is refused, naming the row and the ledger.
- A query no row matches: `RETURN_NOT_FOUND` with the error line, as today.

### 2.3 `aborted_file` leaves
`plan restore` resolves through the `aborted` scope. `AAPP::Plan::aborted_file` is removed; its matching is the resolver's.

### 2.4 `done` on an archived or released plan
`done` on a plan not in `current/` asks the `done` scope whether the plan is archived (`AAPP::Runner::Plan`, the switch, and `AAPP::Runner::Plan::Done::done_steps`); a plan found there is retried (`standalone`), as today. The `done` scope no longer holds the release folders (§2.1), so:
- **Archived:** found in the archive ledger, retried; `done_steps` is unchanged.
- **Released:** missed by `done`, found by the `release` scope: the switch refuses, exit 1, `Plan P-<n> has already shipped in <tag>; done has nothing left to do.`, the tag being the release folder the found path names.
- **Neither:** `No plan P-<n> in .plans/current/.`, as today.

### 🔄 Migration & Compatibility Strategy
- **Compatibility Mode**: `Clean Break` (Default)
- **Fallback Inventory**: `None (Clean Break)`. A file in `done/`, `aborted/` or a release folder that no ledger row lists is no longer found; `Health` already reports a ledger out of step with its folder.

---

## 🔨 3. Implementation Steps & Execution Checklist
*Phased progression checklist. Mark tasks completed (`[x]`) as you progress so any interrupted or resumed session knows exactly where to pick up.*

### Phase 1: The resolver
- [x] Task 1.1: The scopes of §2.1; `current` unchanged.
- [x] Task 1.2: Ledger lookup by id and slug (§2.2) through the type modules' `find_by_id` / `find_by_slug`.
- [x] Task 1.3: Contract lines in `lib/docs/core/plan_resolver.md` and tests in `t/core/plan_resolver.t`: each scope, id and slug, a release newest first, a row whose file is missing, a file no row lists.

### Phase 2: Restore
- [x] Task 2.1: `plan restore` through the `aborted` scope; `aborted_file` removed (§2.3); `t/verb/plan_restore.t` passes unchanged in what it checks.
- [x] Task 2.2: `done` on a released plan refused (§2.4) in the switch; a refusal line in `lib/docs/verbs/plan.md`; `t/verb/plan/done.t::test_done_refuses_released_plan` (a plan file in `release/<tag>/plans/` with its release ledger row) and `t/core/integrate.t::test_done_retries_archived_plan` passing unchanged.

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
- [ ] `lib/AAPP/State.pm` -> `resolve_plan_path`'s scopes through the ledgers.
- [ ] `lib/docs/core/plan_resolver.md` -> Its contract lines.
- [ ] `t/core/plan_resolver.t` -> Its tests.
- [ ] `lib/AAPP/Plan.pm` -> `aborted_file` leaves; `plan_restore` resolves through the `aborted` scope.
- [ ] `t/verb/plan_restore.t` -> Checked: its fixtures abort through the verb, so each plan has its aborted ledger row.
- [ ] `lib/AAPP/Runner/Plan.pm` -> The switch refuses `done` on a released plan (§2.4).
- [ ] `lib/docs/verbs/plan.md` -> The released-plan refusal of `done`, and its test line.
- [ ] `t/verb/plan/done.t` -> `test_done_refuses_released_plan` (§2.4).
- [ ] `t/core/integrate.t` -> Checked: `test_done_retries_archived_plan` archives through the verb, so the retry finds its archive ledger row.
- [x] `templates/seeds/000-archive-ledger.md` -> R4 (by P-170)
- [x] `lib/AAPP/Runner/Plan/Abort.pm` -> R5 (by P-170)
- [x] `lib/AAPP/Runner/Release.pm` -> R6 (by P-170)
- [x] `t/verb/plan/abort.t` -> R7 (by P-170)

### 🛑 Out of Bounds (Do Not Touch)
- [ ] `lib/AAPP/Runner/Plan/Status.pm` -> `plan status` over archived plans is `P-165`, which waits for this group.
- [ ] `lib/AAPP/Ledger/` -> The type modules are used as `P-168` left them.

### Amendments
- **DEV-1** 2026-12-22 · `lib/AAPP/State.pm` · a numeric query no Plan ID matches falls back to the slug match in a ledger scope, as current/ does; an empty query picks the only plan of a ledger scope; globs match file names in current/ only
- **DEV-2** 2026-12-22 · `lib/AAPP/Runner/Plan.pm` · done: a done or release scope refusal (a row whose file is missing, a ledger the module refuses) is shown as it is, not as 'No plan P-<n> in .plans/current/.'
- **DEV-3** 2026-12-22 · `lib/AAPP/Plan.pm` · restore: a resolver refusal is answered RETURN_FAIL (exit 1) with the resolver's message, 'not found. Plans in aborted/: ...' in place of 'not found in aborted/'
- R4 2026-12-22 · `templates/seeds/000-archive-ledger.md` · the resolver reads through ::Archive, which needs the Target Issue column and the Current Unreleased Cycle table: the seed gets the kit's layout and header (by P-170, landed `3ce98644`)
- R5 2026-12-22 · `lib/AAPP/Runner/Plan/Abort.pm` · a new aborted ledger gets the Target Issue header, so ::Aborted reads it for restore (by P-170, landed `3ce98644`)
- R6 2026-12-22 · `lib/AAPP/Runner/Release.pm` · the ledgers release writes get the Target Issue header, so the release scope reads them (by P-170, landed `3ce98644`)
- R7 2026-12-22 · `t/verb/plan/abort.t` · its header expectation follows the Target Issue header (by P-170, landed `3ce98644`)

---

## ❓ 5. Open Questions (Optional / Gate)
*(None — design is fully specified)*

---

## 📦 6. Change Log & Refinement History
* **2026-12-22:** Plan implementation completed and archived to done/.
* **2026-12-22:** Plan frozen and activated into ⚡ In Development via freeze-start.
*Tracks how the plan evolved across sessions.*
* **2026-11-17:** Drafted as member 4 of `P-166`.
* **2026-12-21:** `Restore.pm` leaves the Target Files (it never names `aborted_file`); `plan_restore.t` is checked, not changed. §2.4: `done` on a released plan names its release.
<!-- An implementation review adds `## 🔍 7. Implementation Review` (findings, `aapp review flag`) and
     `## 🧩 8. Review Fixes` (the implementer's answers, `aapp review fix`) here, written on first use.
     Neither is written by hand; `aapp review check <id>` lists what is still open (exit 1), so a
     `pre-done` gate can refuse a plan with open findings or unticked fixes. -->

