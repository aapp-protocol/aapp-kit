# 🗺️ Plan P-240: Issue List Queue
* **Created:** 2026-12-25
* **Last Refined:** 2026-12-25
* **Target Issue:** none
* **Plan ID:** P-240
* **Changelog:** Added: `aapp issue list queue` lists the work queue: the plan blockers, then the queued issues by level
* **Commit Mode:** microcommits
* **Changelog Mode:** plan
* **Status:** ⚡ In Development
* **Base:** `7563195a` (develop)
* **Worktree:** .workspace/P240 (plan/P240-issue-list-queue)
* **Commits:** `33ef7094`, `219131c3`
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
The work queue (`issues_road_map.md`) holds the issues an agent may take: `## 🧱 Plan Blockers`, then `## 📋 Queued` in three levels (Urgent, Normal, Low). No command lists it:
- `aapp issue list` lists every active issue in the order `ISSUES.md` records them.
- `aapp status` shows the queued issues among its briefing, capped, with no levels as headings and no plan a blocker holds back.
- `aapp issue queue` with no number is refused as a missing `<num>`.

**Goal:** `aapp issue list queue` lists the work queue as the file orders it, in text and `json`, the pair of `aapp plan list queue` (`P-165`): listings live under `list` for issues and plans alike.

---

## 2. Technical Blueprint

### 2.1 The listing
`aapp issue list [ <n> | all | queue ] [ confirm ] [json]`: `queue` is a bare token in the place of `<n>` and `all`; given with either, it is refused (exit 1) naming the three.

```text
🗺️ Issue work queue
🧱 Plan Blockers
   #326  High  Planned  logged 2026-12-25  blocks P-238
        sub_blocks maps by memory address: an edited document loses its sub-blocks
🔺 Urgent
   (none)
Normal
   #310  Medium  Incubated  logged 2026-12-15  queued 2026-12-20 (Normal)  1 note
        done archives a plan with no §3 task ticked: only Required Tests boxes and
        review tasks are checked
Low
   (none)
```

- **Order:** the blockers in file order (an issue blocking two plans once per plan), then the levels top to bottom, each level's lines in their queue order: the order of work.
- **Each issue:** the issue layout `aapp issue list` and `aapp status` print (`AAPP::Output::issue_render_terminal`): facts line, symptom wrapped; a blocker's facts line adds `blocks P-n`. An empty section prints `(none)`.
- **No cap:** the queue is what is cleared for work; `<n>` does not apply.
- **Tracker:** as `aapp issue list`, a provider that lists issues brings the ledgers up to date first (`issue_sync`), `confirm` answering its question; under `json` the sync runs without input.

### 2.2 `json`
The kit's envelope (`command` `"issue list"`), then:
```json
{
  "blockers": [ { "plan": "P-238", "issue": { "id": "#326", "severity": "high", "...": "..." } } ],
  "levels": [
    { "level": "urgent", "issues": [] },
    { "level": "normal", "issues": [ { "id": "#310", "severity": "medium", "...": "..." } ] },
    { "level": "low", "issues": [] }
  ]
}
```
- `issue` and the `issues` entries are the `issue` objects of `aapp issue list json` (`AAPP::Output::issue_render_json`), unchanged; `plan` is the id the blocker line names.
- The fields go in `docs/reference/08-output-json.md`.

### 2.3 Readers
The runner reads through the modules that own the queue; it parses no line itself.
- **Blockers:** `AAPP::Ledger::IssueQueue::blockers` (id, text, plan) on `AAPP::Paths::issues_queue()`.
- **Queued:** `AAPP::Issue::queue_entries` (board order, each with its level and date).
- **Records:** `AAPP::Issue::issue_records(@ids)`, as `aapp status` builds its pillar.

### 🔄 Migration & Compatibility Strategy
- **Compatibility Mode**: `Clean Break` (Default)
- **Fallback Inventory**: `None (Clean Break)`. `aapp issue list` and `aapp issue list <n> | all` keep their output.

---

## 🔨 3. Implementation Steps & Execution Checklist
*Phased progression checklist. Mark tasks completed (`[x]`) as you progress so any interrupted or resumed session knows exactly where to pick up.*

### Test inventory
- **New**, `t/verb/issue.t`: `test_list_queue` (blockers first with their plan, levels in order, lines in queue order, `(none)` for an empty section), `test_list_queue_json` (`blockers`, `levels`, the `issue` objects of `issue list json`), `test_list_queue_with_cap_refused` (`queue` with `<n>` or `all`).
- **Unchanged, run:** `issue.t::test_list_default_cap_in_ledger_order`, `issue.t::test_list_layout`, `issue.t::test_list_facts_line`, `issue.t::test_list_shows_severity_dates_status`, `issue.t::test_status_empty_queue_lists_no_issue`.

### Phase 1: The listing
- [ ] Task 1.1: `aapp issue list queue` (§2.1, §2.3), text and `json` (§2.2); `test_list_queue`, `test_list_queue_json`, `test_list_queue_with_cap_refused`; contract lines in `issue.md`; the fields in `08-output-json.md`.

### Phase 2: Verification & Documentation
- [ ] Task 2.1: Full suite.
- [ ] Task 2.2: `CHEATSHEET.md` and `docs/reference/02-cli-commands-and-verbs.md`: `aapp issue list queue`. The work queue rule in `AGENTS.md` (`.agents/` and `templates/seeds/`) and the work queue seed's header: listed by `aapp issue list queue`.
- [ ] Task 2.3: Log every finding outside the Target Files as an issue (`aapp issue log`).

---

## 💥 4. Blast Radius & System Boundaries
*Defines exactly what files may be modified or created. Serves as a strict boundary wall for execution.*

### 📂 Target Files (Modifications & Additions)
> **Rule for Execution Agent:** You are strictly forbidden from modifying any files outside of this explicit list without prior human approval.
>
> **Authoring rule:** the **first** `backticked path` on a line is the target. Everything after it is prose — the pre-commit hook ignores it, so naming another file in a description does *not* grant access to it. To add a second file, give it its own line. (`NEW FILE` and similar markers are skipped, so the path after them is used.)
- [ ] `lib/AAPP/Runner/Issue/List.pm` -> The `queue` token (§2.1, §2.2).
- [ ] `lib/docs/verbs/issue.md` -> `list queue` usage and contract lines.
- [ ] `t/verb/issue.t` -> The listing's tests.
- [ ] `docs/reference/08-output-json.md` -> `issue list queue json`.
- [ ] `CHEATSHEET.md` -> The `issue list` row.
- [ ] `docs/reference/02-cli-commands-and-verbs.md` -> `aapp issue list queue`.
- [ ] `.agents/AGENTS.md` -> The work queue rule names `aapp issue list queue`.
- [ ] `templates/seeds/AGENTS.md` -> The same rule.
- [ ] `templates/seeds/issues_road_map.md` -> Header: listed by `aapp issue list queue`.

### 🛑 Out of Bounds (Do Not Touch)
- [ ] `lib/AAPP/Issue.pm` -> `queue_entries` and `issue_records` are read as they are.
- [ ] `lib/AAPP/Ledger/IssueQueue.pm` -> `blockers` is read as it is.
- [ ] `lib/AAPP/Output.pm` -> The issue layout and `issue` object are reused unchanged.
- [ ] `lib/AAPP/Runner/Issue/Queue.pm` -> `aapp issue queue` still places issues; listing is `issue list queue`.
- [ ] `lib/AAPP/Runner/Status.pm` -> `aapp status` keeps its Issues pillar.

### Amendments
- **DEV-1** 2026-12-26 · `lib/AAPP/Runner/Issue/List.pm` · Issues print at the renderer's 2 spaces, not the 3 of §2.1's sample; one _sync serves list, list json and list queue
- **DEV-2** 2026-12-26 · `docs/reference/08-output-json.md` · list queue json documented as a paragraph under issue list, not a table: a table needs a fixture object in t/core/output_json.t, outside the targets

---

## ❓ 5. Open Questions (Optional / Gate)
*Use this section ONLY for genuine, unresolved decisions requiring human input. If the design is fully determined, write `*(None — design is fully specified)*`.*
*Do NOT populate with already-decided choices or answer questions yourself.*
*(None — design is fully specified)*

---

## 📦 6. Change Log & Refinement History
* **2026-12-26:** Plan frozen and activated into ⚡ In Development via freeze-start.
*Tracks how the plan evolved across sessions.*
* **2026-12-25:** Drafted: `aapp issue list queue` lists the work queue, the pair of `aapp plan list queue` (`P-165`).
