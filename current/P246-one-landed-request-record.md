# 🗺️ Plan P-246: One Landed Request Record
* **Created:** 2026-12-27
* **Last Refined:** 2026-12-27
* **Target Issue:** #335
* **Plan ID:** P-246
* **Changelog:** Fixed: a plan in no group records each landed request once, on its own request line
* **Commit Mode:** microcommits
* **Changelog Mode:** plan
* **Status:** ⚡ In Development
* **Base:** `c18dc03a` (develop)
* **Worktree:** .workspace/P246 (plan/P246-one-landed-request-record)
* **Commits:** `2e95934b`, `f474abf7`, `9c4aa3fb`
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
A plan in no group is its own ledger: its requests are written in its own `### Amendments`. When one lands (at `done`, or at once with `land-now`), `AAPP::Plan::record_in_owner` writes the owner's record: a Target Files line `- [x] `<path>` -> R<n> (by <requester>)` and a record line `- R<n> <date> · `<path>` · <summary> (by <requester>, landed `<sha>`)`. In the plan's own ledger the request line already ends `closed · landed `<sha>``, so each landed request is written twice (#335). The record line exists for a group member, whose request line lives in the group plan. This plan writes it only there: a plan that is its own ledger keeps one line per request.

---

## 2. Technical Blueprint
1. **Writer** (`AAPP::Plan::record_in_owner`): it gets the ledger file too; when the owner file is the ledger file (`same_file`), it writes the Target Files line only. Both callers pass it: `AAPP::Plan`'s close at `done` and `AAPP::Runner::Commit::Request::land_request` (`land-now`).
2. **Design lock** (`AAPP::Hooks::PreCommit::_lock_amendments_only`): a Target Files line added by an owner (`owner_target_parse`) is accepted when the index's `### Amendments` holds its owner record, or the plan's own request line for the same `R<n>`, path and requester ending `closed · landed `<sha>``. One reader for both: the request through `AAPP::Amend::parse_request`.
3. **Group members:** unchanged; the record line stays, since their request line is in the group plan.
4. **Archived plans:** their records stay as written; a done plan is never changed.

### 🔄 Migration & Compatibility Strategy
- **Compatibility Mode**: `Clean Break`
- **Fallback Inventory**: `None (Clean Break)`

---

## 🔨 3. Implementation Steps & Execution Checklist

### Phase 1: Writer and lock
- [ ] Task 1.1: `record_in_owner` skips the record line when the owner is its own ledger; both callers pass the ledger file. `t/verb/plan/done.t`: a plan in no group lands its request at `done` with one `### Amendments` line (`closed · landed`) and its Target Files line, no record line; a member still gets its record line.
- [ ] Task 1.2: `_lock_amendments_only` accepts an owner Target Files line beside its own `closed · landed` request line. `t/core/pre-commit.t`: accepted beside the closed request line; refused beside a request line not landed, or with another path.

### Phase 2: Verification & Documentation
- [ ] Task 2.1: `lib/docs/verbs/plan.md` and `lib/docs/core/pre-commit.md` test lines; `ARCHITECTURE.md` (the landed request's record), `docs/reference/16-group-amendments.md` (where a landed request is recorded).
- [ ] Task 2.2: Run the full suite.
- [ ] Task 2.3: Log every finding outside the Target Files as an issue (`aapp issue log`).

---

## 💥 4. Blast Radius & System Boundaries

### 📂 Target Files (Modifications & Additions)
> **Rule for Execution Agent:** You are strictly forbidden from modifying any files outside of this explicit list without prior human approval.
>
> **Authoring rule:** the **first** `backticked path` on a line is the target. Everything after it is prose — the pre-commit hook ignores it, so naming another file in a description does *not* grant access to it. To add a second file, give it its own line. (`NEW FILE` and similar markers are skipped, so the path after them is used.)
- [ ] `lib/AAPP/Plan.pm` -> `record_in_owner` and its call at `done` (Task 1.1).
- [ ] `lib/AAPP/Runner/Commit/Request.pm` -> `land_request` passes the ledger file (Task 1.1).
- [ ] `lib/AAPP/Hooks/PreCommit.pm` -> `_lock_amendments_only` (Task 1.2).
- [ ] `t/verb/plan/done.t` -> one line per landed request in a plan in no group (Task 1.1).
- [ ] `t/core/pre-commit.t` -> the lock accepts the closed request line (Task 1.2).
- [ ] `lib/docs/verbs/plan.md` -> the done test line (Task 2.1).
- [ ] `lib/docs/core/pre-commit.md` -> the lock test line (Task 2.1).
- [ ] `ARCHITECTURE.md` -> where a landed request is recorded (Task 2.1).
- [ ] `docs/reference/16-group-amendments.md` -> where a landed request is recorded (Task 2.1).
- [ ] `CHANGELOG.md` -> the plan's entry.

### 🛑 Out of Bounds (Do Not Touch)
- [ ] `.plans/done/` -> archived plans keep their records as written.

### Amendments
- **R1** 2026-12-27 · P-246 · `t/verb/commit.t` · land-now in a plan in no group records R1 once: closed · landed line and Target Files line, no record line — approved (Lorand Veres)
- **R2** 2026-12-27 · P-246 · `lib/docs/verbs/commit.md` · contract line for the land-now test in a plan in no group — approved (Lorand Veres)

---

## ❓ 5. Open Questions (Optional / Gate)
*(None — design is fully specified)*

---

## 📦 6. Change Log & Refinement History
* **2026-12-27:** Plan frozen and activated into ⚡ In Development via freeze-start.
*Tracks how the plan evolved across sessions.*
* **2026-12-27:** Promoted from #335; blueprint, tasks and targets written.

