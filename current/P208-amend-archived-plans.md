# 🗺️ Plan P-208: Amend Archived Plans
* **Created:** 2026-11-23 | **Last Refined:** 2026-11-23
* **Target Issue / Milestone:** none
* **Plan ID:** P-208
* **Changelog:** Added: aapp amend archived, a small correction to an archived plan, landed on the development branch and recorded in that plan
* **Commit Mode:** microcommits
* **Changelog Mode:** plan
* **Status:** 🟣 Under Review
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
aapp amend archived <pid> file <path> "<why>"
```
Then the actions P-205 defines, on the archived plan: `approve <pid> <n>`, `refuse <pid> <n> "<reason>"`, `withdraw <pid> <n> "<why>"`, `status <pid>`. Free text last (P-204 §2).

### 2.2 The archived plan's ledger
- `<pid>` is found by `AAPP::Plan::archived_file` (P-205): `done/`, then `release/*/plans/`. A plan in `current/` is refused, naming `aapp amend request`; an unknown id is refused.
- An archived plan's ledger is its own `### Amendments`, whatever its `* **Group:**`: `AAPP::State::ledger_file` answers so for a file in `done/` or `release/*/plans/`, the one resolver.
- The request line is P-205's, the archived plan as requester: `- **R<n>** <date> · P-<n> · `<path>` · <why> — requested`.
- The ledger lock is `amend/<pid>`, as for any plan.

### 2.3 Approve, work, land
- `approve <pid> <n>` passes the governance gate as any approval, then opens the amendment mini plan (`AAPP::MiniPlan::amendment`, `amend-P<n>-R<k>`) in its worktree on a branch cut from the development branch (`AAPP::State::dev_branch`); its Target File is the request's path.
- The correction is made there and committed once, `aapp commit "<msg>" amendment <n>` (trailer `Amendment: R<n>`): the mini plan lands it on the development branch under the `integrate/<branch>` lock (`AAPP::MiniPlan::land`), refused when the file moved there.
- The landing records it in the archived plan (`AAPP::Plan::record_in_owner`): the file in its Target Files and the `### Amendments` line with the landed hash; the request line becomes `closed · landed`. The commit carries the archived plan's changelog entry, under the next release.
- `refuse` and `withdraw` close the line and drop an open mini plan, as for any request.

### 2.4 Status
- `aapp amend status <pid>` shows an archived plan's requests (P-205: any plan).
- `aapp status` lists the open requests of archived plans under a line of their own, with the next action (`aapp amend approve <pid> <n>`, or the mini plan's worktree).

### 2.5 Writes into archived plans
The kit writes into a plan file in `done/` or `release/*/plans/` in two places: returning requests at a group's `done` (P-205) and this action's request, approval and landing records. P-204 §2 names both.

### 🔄 Migration & Compatibility Strategy
- **Compatibility Mode**: `Clean Break`.
- **Fallback Inventory**: `None (Clean Break)`: a new action; nothing older to keep.

---

## 🔨 3. Implementation Steps & Execution Checklist

### Phase 1: Request and ledger
- [ ] Task 1.1: `ledger_file` gives an archived plan its own ledger (§2.2).
- [ ] Task 1.2: `aapp amend archived <pid> file <path> "<why>"` in `lib/AAPP/Runner/Amend.pm`: the refusals, the request line under the lock, the commit `amend(archived): P-<n> R<k>`, `post-amend` with event `archived`.

### Phase 2: Approve, work, land
- [ ] Task 2.1: `approve` on an archived plan opens the mini plan from the development branch (§2.3).
- [ ] Task 2.2: The amendment commit lands it through the mini plan and records it in the archived plan, with its changelog entry; `refuse` and `withdraw` drop an open mini plan.

### Phase 3: Status, verification & documentation
- [ ] Task 3.1: `aapp status` lists open requests of archived plans (§2.4).
- [ ] Task 3.2: Contract lines for every new test (`lib/docs/verbs/amend.md`, `commit.md`, `status.md`); full suite (`aapp test strict quiet`).
- [ ] Task 3.3: `CHEATSHEET.md` and `docs/reference/16-group-amendments.md`: the action and the rule for small corrections.
- [ ] Task 3.4: Nothing in `ARCHITECTURE.md` or `.agents/CODEMAP.md`: P-204's `## Architecture & Codemap` holds the action and the second writer into archived plans.
- [ ] Task 3.5: Log every finding outside the Target Files as an issue (`aapp issue log`).

---

## 💥 4. Blast Radius & System Boundaries

### 📂 Target Files (Modifications & Additions)
> **Rule for Execution Agent:** You are strictly forbidden from modifying any files outside of this explicit list without prior human approval.
>
> **Authoring rule:** the **first** `backticked path` on a line is the target. Everything after it is prose.
- [ ] `lib/AAPP/Runner/Amend.pm` -> The `archived` action; approve, refuse and withdraw on an archived plan.
- [ ] `lib/AAPP/State.pm` -> `ledger_file`: an archived plan's own ledger.
- [ ] `lib/AAPP/Plan.pm` -> Request writes and records in an archived plan file.
- [ ] `lib/AAPP/MiniPlan.pm` -> The amendment mini plan of an archived plan, cut from the development branch.
- [ ] `lib/AAPP/Runner/Commit.pm` -> The amendment commit of an archived plan: landing, record, changelog entry.
- [ ] `lib/AAPP/Runner/Status.pm` -> Open requests of archived plans.
- [ ] `lib/docs/verbs/amend.md` -> The action and its contract lines.
- [ ] `lib/docs/verbs/commit.md` -> The amendment commit of an archived plan.
- [ ] `lib/docs/verbs/status.md` -> The line of archived requests.
- [ ] `t/verb/amend.t` -> The action, its refusals, approve, refuse, withdraw.
- [ ] `t/verb/commit.t` -> Landing and record in the archived plan.
- [ ] `t/verb/status.t` -> The line of archived requests.
- [ ] `CHEATSHEET.md` -> The action.
- [ ] `docs/reference/16-group-amendments.md` -> The action and the small-correction rule.

### 🛑 Out of Bounds (Do Not Touch)
- [ ] `lib/AAPP/Hooks/WriteGuard.pm` -> The mini plan's Target File already lets the correction through.

---

## ❓ 5. Open Questions (Optional / Gate)
* [ ] **Question 1 (Files per request):** a request names one file and lands as one commit (P-205). A correction often spans a few files (a path change: the module, its contract, its test, the docs). Options: (a) one request per file, each its own commit; (b) `file <path>` repeatable on `archived`, one request and one commit for all, the request line listing the paths (a change to P-205's request line format and its parser).

---

## 📦 6. Change Log & Refinement History
* **2026-11-23:** Drafted from the chat on corrections to archived plans: `aapp amend archived`, a mini plan from the development branch, the record in the archived plan; a member of P-204 after P-205.
