# 🗺️ Plan P-170: Ledger Plan Resolver
* **Created:** 2026-11-17 | **Last Refined:** 2026-11-17
* **Target Issue / Milestone:** P-166 (Ledger Documents)
* **Plan ID:** P-170
* **Changelog:** Changed: archived plans are found through their ledgers, by id or by slug; the resolver gains the `aborted` and `release` scopes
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
For every scope but `current`, the query is matched against the ledger rows (`AAPP::Doc::Ledger::Archive` and `::Aborted`), never by scanning a folder:
- **By id:** `P-12`, `p12` or `12` against the `Plan ID` cell.
- **By slug:** a file name or stem against the linked file's stem: exact first, then part of it.
- The first matching row in scope order wins; the resolver returns the file the row links to. A row whose file is missing is refused, naming the row and the ledger.
- A query no row matches: `RETURN_NOT_FOUND` with the error line, as today.

### 2.3 `aborted_file` leaves
`plan restore` resolves through the `aborted` scope. `AAPP::Plan::aborted_file` is removed; its matching is the resolver's.

### 🔄 Migration & Compatibility Strategy
- **Compatibility Mode**: `Clean Break` (Default)
- **Fallback Inventory**: `None (Clean Break)`. A file in `done/`, `aborted/` or a release folder that no ledger row lists is no longer found; `Health` already reports a ledger out of step with its folder.

---

## 🔨 3. Implementation Steps & Execution Checklist
*Phased progression checklist. Mark tasks completed (`[x]`) as you progress so any interrupted or resumed session knows exactly where to pick up.*

### Phase 1: The resolver
- [ ] Task 1.1: The scopes of §2.1; `current` unchanged.
- [ ] Task 1.2: Ledger lookup by id and slug (§2.2) through the type modules' `find_by_id` / `find_by_slug`.
- [ ] Task 1.3: Contract lines in `lib/docs/core/plan_resolver.md` and tests in `t/core/plan_resolver.t`: each scope, id and slug, a release newest first, a row whose file is missing, a file no row lists.

### Phase 2: Restore
- [ ] Task 2.1: `plan restore` through the `aborted` scope; `aborted_file` removed (§2.3); `t/verb/plan_restore.t` passes unchanged in what it checks.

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
- [ ] `lib/AAPP/State.pm` -> `resolve_plan_path`'s scopes through the ledgers.
- [ ] `lib/docs/core/plan_resolver.md` -> Its contract lines.
- [ ] `t/core/plan_resolver.t` -> Its tests.
- [ ] `lib/AAPP/Plan.pm` -> `aborted_file` leaves; `plan_restore` resolves through the `aborted` scope.
- [ ] `lib/AAPP/Runner/Plan/Restore.pm` -> The lookup through the resolver, if it names `aborted_file`.
- [ ] `t/verb/plan_restore.t` -> Fixtures carry their aborted ledger row.

### 🛑 Out of Bounds (Do Not Touch)
- [ ] `lib/AAPP/Runner/Plan/Status.pm` -> `plan status` over archived plans is `P-165`, which waits for this group.
- [ ] `lib/AAPP/Doc/Ledger/` -> The type modules are used as `P-168` left them.

---

## ❓ 5. Open Questions (Optional / Gate)
*(None — design is fully specified)*

---

## 📦 6. Change Log & Refinement History
*Tracks how the plan evolved across sessions.*
* **2026-11-17:** Drafted as member 4 of `P-166`.
<!-- An implementation review adds `## 🔍 7. Implementation Review` (findings, `aapp review flag`) and
     `## 🧩 8. Review Fixes` (the implementer's answers, `aapp review fix`) here, written on first use.
     Neither is written by hand; `aapp review check <id>` lists what is still open (exit 1), so a
     `pre-done` gate can refuse a plan with open findings or unticked fixes. -->

