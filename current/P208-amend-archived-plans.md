# 🗺️ Plan P-208: Amend Archived Plans
* **Created:** 2026-11-23 | **Last Refined:** 2026-11-23
* **Target Issue / Milestone:** none
* **Plan ID:** P-208
* **Changelog:** Added: aapp amend archived, a small correction to an archived plan, landed on the development branch and recorded in that plan
* **Commit Mode:** microcommits
* **Changelog Mode:** plan
* **Status:** 🟥 BLOCKED
* **Blocked On:** #286 (was 🟣 Under Review)
* **Base:** none
* **Group:** P-204
* **Commits:** none
<!-- AAPP-PROTOCOL:START v0.9.0 -->
<!-- AAPP-PROTOCOL:END -->

---
## 1. Context & Architectural Goal
A plan in `done/` or `release/*/plans/` is finished: nothing reopens it. When its shipped work needs a small correction (a path in the wrong place, a leftover the plan should have removed), the kit has no place for it: an issue row records an observed defect, and a new plan is too much for a correction of a decision already made. The correction belongs to the plan whose work it corrects, and its history should show it.

**Goal:** `aapp amend archived <pid> …`, an action of P-205's `aapp amend`: a request against an archived plan, approved as any request, worked in an amendment mini plan cut from the development branch, landed as one amendment commit, and recorded in the archived plan with the landed hash. Small corrections only: a change that meets a promotion criterion (new modules, a design change, a refactor) is a new plan.

---

## 2. Technical Blueprint

### 2.1 Command line
```text
aapp amend archived <pid> file <path> [file <path>]… "<why>"
```
Then P-205's actions on the archived plan, by C number: `approve <pid> <n>`, `refuse <pid> <n> "<reason>"`, `withdraw <pid> <n> "<why>"`, `status <pid>`; and `aapp commit "<msg>" amendment <n>` in the correction's mini plan. A C number is `1`, `C1` or `c1`, as P-205 takes `73`, `R73` or `r73`; on an archived plan a number always means its C line. Free text last (P-204 §2). Run from a plan in development's own checkout (that plan is the requester, `AAPP::Plan::owner_check`) or ad hoc from the main checkout (requester `—`).

### 2.2 The correction line, `C<n>`, the one record
- `<pid>` is found by `AAPP::Plan::archived_file` (P-205): `done/`, then `release/*/plans/`; a file-name lookup, no archive scan. A plan in `current/` is refused, naming `aapp amend request`; an unknown id is refused.
- Corrections are their own series in the archived plan's `### Amendments`, beside the R lines (group numbers, kept as history), the `D<k>` and `DEV-<n>` lines: `ledger_next($file, 'C')` counts the C lines of that one file, under the lock `amend/<pid>`.
- The line, written in the archived file and changed there only; it is the whole record (no landing line, no Target Files line):
  ```
  - **C1** 2026-11-23 · P-210 · files 3 · `lib/AAPP/Paths.pm`, `t/core/paths.t`, `ARCHITECTURE.md` · <why> — requested
  ```
  The fields: date · requester (`P-<n>` or `—`) · `files <N>` · exactly N backticked paths, `, `-separated · the why; the state after the last ` — `: `requested`, `approved`, `committed`, `landed `<sha>``, `refused · <reason>`, `withdrawn · <why>`. A count that does not match the paths fails the parse: the line is reported, never misread.
- `AAPP::Doc::Plan::correction_parse` / `correction_render` are the one parser and renderer; R lines and their readers are untouched (a request stays one file, P-205).

### 2.3 The live pointer: the Plans Queue
- An open correction has one line in `.plans/plans_road_map.md`, in a level-2 section of its own, `## 🔧 Corrections`, outside `## 📋 Queued`: `AAPP::Plan::queue_entries` reads only the Queued section, and `queue_set` rewrites it up to the next `## ` heading, so a correction line is never read as a queued plan nor dropped by a reorder. The line: `` - `P-152` C1 · by `P-210` ``. It holds no state: the C line does.
- The section is added at the end of the file by the first correction when the queue lacks it (the seed is copied once and never synced).
- Written in the commit that writes the C line, removed in the commit that closes it (landed, refused, withdrawn). Lines move by verbs only, as the queue's rule says.
- `aapp status` reads it, never the archive: a line with an open mini plan in `current/` is in work, one without waits for approval (`aapp amend approve <pid> <n>`).

### 2.4 Approve, work, land
- `approve <pid> <n>` passes the governance gate as any approval, sets the C line `approved` and opens the amendment mini plan `amend-P<n>-C<k>` (`AAPP::MiniPlan::amendment`, the C key) with its worktree on a branch cut from the development branch (`AAPP::State::dev_branch`); its Target Files are the correction's paths, so claims and the write guard see them only from approval on.
- The correction is committed once, `aapp commit "<msg>" amendment <n>` (trailer `Amendment: C<n>`), and lands on the development branch through `AAPP::MiniPlan::land` under the `integrate/<branch>` lock. The landing runs the project's `pre-done` gate with `kind` `correction` and the changed `files` (#286); a veto lands nothing and keeps the mini plan for the fix-up.
- On landing: the C line becomes `landed `<sha>``, the queue line goes, the mini plan and worktree go; the commit carries the archived plan's changelog entry, under the next release.
- `refuse` and `withdraw` close the C line, remove the queue line and drop an open mini plan.
- Subjects follow P-205 §2.6 with the C number: `amend(archived): P-152 C1`, `amend(approve): P-152 C1`, `amend(refuse): P-152 C1`, `amend(withdraw): P-152 C1`; the landing is the amendment commit's own.

### 2.5 Writes into archived plans
The kit writes into a plan file in `done/` or `release/*/plans/` in two places: returning requests at a group's `done` (P-205) and this plan's C lines. P-204 §2 names both.

### 🔄 Migration & Compatibility Strategy
- **Compatibility Mode**: `Clean Break`.
- **Fallback Inventory**: `None (Clean Break)`: a new line kind and a new queue section; R lines unchanged.

---

## 🔨 3. Implementation Steps & Execution Checklist

### Phase 1: The record and the pointer
- [ ] Task 1.1: `correction_parse` / `correction_render` in `AAPP::Doc::Plan`; `ledger_next(..., 'C')`; `AAPP::State` reads an archived plan's C lines (§2.2); the C number forms `1`, `C1`, `c1`.
- [ ] Task 1.2: `aapp amend archived` in `lib/AAPP/Runner/Amend.pm`: requester, refusals, the C line and the queue line in one commit `amend(archived): P-<n> C<k>`, `post-amend` with event `archived`.

### Phase 2: Approve, work, land
- [ ] Task 2.1: `approve` on an archived plan: the mini plan from the development branch (§2.4).
- [ ] Task 2.2: The amendment commit of a C mini plan: landing through the `pre-done` gate (#286), the C line `landed`, the queue line removed, the changelog entry; `refuse` and `withdraw` close and clean up.

### Phase 3: Status, verification & documentation
- [ ] Task 3.1: `aapp status` shows the `## 🔧 Corrections` lines and their state (§2.3).
- [ ] Task 3.2: Contract lines for every new test (`lib/docs/core/doc_plan.md`, `lib/docs/verbs/amend.md`, `commit.md`, `status.md`); full suite (`aapp test strict quiet`).
- [ ] Task 3.3: The queue's role note and the seed (`templates/seeds/plans_road_map.md`), `CHEATSHEET.md`, `docs/reference/16-group-amendments.md`: the action, C lines, the small-correction rule.
- [ ] Task 3.4: Nothing in `ARCHITECTURE.md` or `.agents/CODEMAP.md`: P-204's `## Architecture & Codemap` holds the action and the second writer into archived plans.
- [ ] Task 3.5: Log every finding outside the Target Files as an issue (`aapp issue log`).

---

## 💥 4. Blast Radius & System Boundaries

### 📂 Target Files (Modifications & Additions)
> **Rule for Execution Agent:** You are strictly forbidden from modifying any files outside of this explicit list without prior human approval.
>
> **Authoring rule:** the **first** `backticked path` on a line is the target. Everything after it is prose.
- [ ] `lib/AAPP/Runner/Amend.pm` -> The `archived` action; approve, refuse and withdraw on C numbers.
- [ ] `lib/AAPP/Doc/Plan.pm` -> `correction_parse`, `correction_render`.
- [ ] `lib/docs/core/doc_plan.md` -> Their contract lines.
- [ ] `t/core/doc_plan.t` -> The C line: round trip, the count check.
- [ ] `lib/AAPP/State.pm` -> An archived plan's C lines; the queue's correction lines.
- [ ] `lib/AAPP/Plan.pm` -> `ledger_next` for C; C line writes in an archived plan file; the queue line.
- [ ] `templates/seeds/plans_road_map.md` -> The `## 🔧 Corrections` section and the queue's role note.
- [ ] `lib/AAPP/MiniPlan.pm` -> The amendment mini plan of an archived plan, cut from the development branch.
- [ ] `lib/AAPP/Runner/Commit.pm` -> The amendment commit of an archived plan: landing, record, changelog entry.
- [ ] `lib/AAPP/Runner/Status.pm` -> The queue's correction lines and their state.
- [ ] `lib/docs/verbs/amend.md` -> The action and its contract lines.
- [ ] `lib/docs/verbs/commit.md` -> The amendment commit of an archived plan.
- [ ] `lib/docs/verbs/status.md` -> The correction lines.
- [ ] `t/verb/amend.t` -> The action, its refusals, approve, refuse, withdraw.
- [ ] `t/verb/commit.t` -> Landing and record in the archived plan.
- [ ] `t/verb/status.t` -> The correction lines.
- [ ] `CHEATSHEET.md` -> The action.
- [ ] `docs/reference/16-group-amendments.md` -> The action and the small-correction rule.

### 🛑 Out of Bounds (Do Not Touch)
- [ ] `lib/AAPP/Hooks/WriteGuard.pm` -> The mini plan's Target File already lets the correction through.

---

## ❓ 5. Open Questions (Optional / Gate)
* [x] **Question 1 (Files per request):** a correction names its files with `files <N>` and the paths (§2.2); a request (R) stays one file. Decided 2026-11-23.

---

## 📦 6. Change Log & Refinement History
* **2026-11-23:** Corrections are `C<n>` lines in the archived plan, one record, `files <N>` with their paths; the Plans Queue's `## 🔧 Corrections` (outside `## 📋 Queued`) is the live pointer; C numbers as `1`, `C1`, `c1`; subjects per P-205; the mini plan at approval; landing through the `pre-done` gate (#286); requester a plan in development or `—`.
* **2026-11-23:** Drafted from the chat on corrections to archived plans: `aapp amend archived`, a mini plan from the development branch, the record in the archived plan; a member of P-204 after P-205.
