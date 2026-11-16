# 🗺️ Plan P-149: Ledger Status By Name
* **Created:** 2026-11-05 | **Last Refined:** 2026-11-05
* **Target Issue / Milestone:** #218
* **Plan ID:** P-149
* **Changelog:** Fixed: an issue row's status is read from its Status cell by name, and a queue line counts as done only when ticked
* **Commit Mode:** microcommits
* **Changelog Mode:** plan
<!-- The plan's single CHANGELOG.md entry: `<Added|Changed|Fixed>: <one line>`. `aapp draft` pre-fills it
     from the title; reword it and pick the section while refining. `aapp commit` writes it into
     CHANGELOG.md on the plan's first code commit; `aapp freeze` refuses a missing or malformed field. -->
* **Status:** 🟣 Under Review
* **Base:** none
* **Group:** P-111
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

### Problem (#218)
- A row of the active `ISSUES.md` counts as resolved when `✅` or the word `resolved` appears anywhere in it, the Symptom and notes included. A symptom that names either refuses the commit with the Relocation Invariant.
- A work-queue line counts as done the same way, and the pre-commit auto-prune deletes it: an issue queued with such a title silently leaves the queue.
- The match is copied seven times: `$RESOLVED_ROW` and the `roadmap_entries` filter in `AAPP::State`, `$RESOLVED_QL` in `AAPP::Issue`, two regexes of their own in `AAPP::Hooks::PreCommit`, and the bash `LEDGER_RESOLVED_ROW_RE`/`LEDGER_ROADMAP_RESOLVED_RE` with their `.githooks` copy.

### Goal
- A row's status is its Status cell, resolved by name through `AAPP::Config::issue_state_for_cell` (the glyph is decoration). A row whose Status cell names no active issue status belongs in the archive.
- A work-queue line is done only when its checkbox is ticked (`- [x]`); its title never counts.
- One accessor each in `AAPP::State`; `AAPP::Issue`, `AAPP::Hooks::PreCommit` and `AAPP::Health` call it.
- The bash copies keep their behaviour and leave with P-122.

**Port Findings:** `.plans/pickup/perl-port-findings.md`. Check it for rows this plan owns, before start and before done.

---

## 2. Technical Blueprint

### 2.1 Active ledger rows
- `AAPP::State::row_status($line, $file)` — the issue status slug of an active row: the cell under the `Status` header (`ledger_column`, header-first) of `split_row($line)`, given to `AAPP::Config::issue_state_for_cell`. Returns undef when the cell names no active status.
- `ledger_resolved_rows()` — the rows (`$ROW_RE`) whose `row_status` is undef. `$RESOLVED_ROW` is deleted.
- A ledger without a `Status` header has no readable status: `ledger_resolved_rows` names the file and the missing column (fail closed), never guesses a column number.

### 2.2 Work-queue lines
- `AAPP::State::queue_line_done($line)` — true for a queue line whose checkbox is ticked (`[x]` or `[X]`); numbered and `*` lines have no checkbox and are never done.
- `roadmap_entries` keeps `$ROADMAP_OPEN` (an unticked checkbox already) and drops its `✅|resolved|DONE` filter.
- `AAPP::Issue::roadmap_prune('resolved')` removes the lines `queue_line_done` accepts; `$RESOLVED_QL` is deleted. Its contract already says "the ticked ones".

### 2.3 Pre-commit
- `AAPP::Hooks::PreCommit` deletes `$ROADMAP_RESOLVED_RE` and `$ISSUES_RESOLVED_ROW_RE`: the auto-prune calls `roadmap_prune('resolved')`, the relocation check calls `ledger_resolved_rows`. The refusal text and the `health.veto` event stay as they are.

### 🔄 Migration & Compatibility Strategy
- **Compatibility Mode**: `Clean Break` (Default)
- **Fallback Inventory**: `None (Clean Break)` — a ledger row or queue line marked by glyph or word alone is no longer read as resolved or done.

---

## 🔨 3. Implementation Steps & Execution Checklist

### Phase 1: Tests First
- [ ] Task 1.1: `t/core/issue_ledger.t`: a symptom holding `✅` and `resolved` is not a resolved row; a Status cell naming no active status is; a queue line whose title holds either word is not done, a ticked one is; a ledger without a `Status` header fails closed.
- [ ] Task 1.2: `t/core/pre-commit.t`: a commit with such a symptom passes; a queue line with such a title survives the auto-prune.

### Phase 2: One Accessor Each
- [ ] Task 2.1: `row_status` and `ledger_resolved_rows` by the Status cell (§2.1); delete `$RESOLVED_ROW`.
- [ ] Task 2.2: `queue_line_done`, `roadmap_entries` and `roadmap_prune('resolved')` by the checkbox (§2.2); delete `$RESOLVED_QL`.
- [ ] Task 2.3: `AAPP::Hooks::PreCommit` calls the accessors (§2.3); delete its two regexes.

### Phase 3: Verification & Documentation
- [ ] Task 3.1: Run automated test suites and verify edge cases.
- [ ] Task 3.2: Contract lines in `lib/docs/core/issue_ledger.md` and `lib/docs/core/pre-commit.md`.
- [ ] Task 3.3: Architecture & Codemap lines go to P-111's `## Architecture & Codemap` section (group member).
- [ ] Task 3.4: Verify `CHANGELOG.md` updates and run syntax/build checks.
- [ ] Task 3.5: Log every finding outside the Target Files as an issue (`aapp issue log`); none stays in chat only.

---

## 💥 4. Blast Radius & System Boundaries
*Defines exactly what files may be modified or created. Serves as a strict boundary wall for execution.*

### 📂 Target Files (Modifications & Additions)
> **Rule for Execution Agent:** You are strictly forbidden from modifying any files outside of this explicit list without prior human approval.
>
> **Authoring rule:** the **first** `backticked path` on a line is the target. Everything after it is prose — the pre-commit hook ignores it, so naming another file in a description does *not* grant access to it. To add a second file, give it its own line. (`NEW FILE` and similar markers are skipped, so the path after them is used.)
- [ ] `lib/AAPP/State.pm` -> `row_status`, `ledger_resolved_rows` by the Status cell, `queue_line_done`, `roadmap_entries` filter.
- [ ] `lib/AAPP/Issue.pm` -> `roadmap_prune('resolved')` by the checkbox.
- [ ] `lib/AAPP/Hooks/PreCommit.pm` -> Ledger hygiene through the `AAPP::State` and `AAPP::Issue` accessors.
- [ ] `t/core/issue_ledger.t` -> Status-cell and checkbox tests.
- [ ] `t/core/pre-commit.t` -> Commit and auto-prune tests with the words in free text.
- [ ] `lib/docs/core/issue_ledger.md` -> Contract lines.
- [ ] `lib/docs/core/pre-commit.md` -> Contract lines.
- [x] `lib/docs/core/issue_ledger.md` -> R231 (by P-125)

### 🛑 Out of Bounds (Do Not Touch)
- [ ] `lib/aapp-lib.sh` -> The bash matchers leave with P-122.
- [ ] `.githooks/aapp-lib.sh` -> Protected; leaves with P-122.
- [ ] `.plans/current/P111-perl-port-of-the-kit.md` -> Group architecture applied at group done.

### Amendments
- R231 2026-11-16 · `lib/docs/core/issue_ledger.md` · F3: replace deleted t/test-run Run: line with aapp test (by P-125, landed `8e6e9dc1`)

---

## ❓ 5. Open Questions (Optional / Gate)
*(None — design is fully specified)*

---

## 📦 6. Change Log & Refinement History
* **2026-11-05:** Drafted from #218: status by the Status cell's name, queue done by the ticked checkbox, one accessor each.
<!-- An implementation review adds `## 🔍 7. Implementation Review` (findings, `aapp review flag`) and
     `## 🧩 8. Review Fixes` (the implementer's answers, `aapp review fix`) here, written on first use.
     Neither is written by hand; `aapp review check <id>` lists what is still open (exit 1), so a
     `pre-done` gate can refuse a plan with open findings or unticked fixes. -->

