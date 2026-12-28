---
title: Group Amendments Reference
description: How a plan asks for a file or a correction outside its own plan, who approves it, and how the change is made and recorded.
---

# 🧩 Group Amendments Reference

A plan in development is never amended: its Target Files are locked. Development still finds things the planning missed: a test outside the plan that asserts the behaviour it changes, a file of a plan already archived, or a wrong sentence in a group's shared decisions.

Every plan's amendments go through one verb, `aapp amend <action> <pid> …`. `<pid>` is the plan you work on; the kit finds the ledger from it:

| The plan named | Its ledger |
| :--- | :--- |
| A member of a group | The group plan's **`## 📋 Amendments Ledger`** (`### Scope Requests`, `R<n>`; `### Decisions`, `D<k>`), where every member sees it |
| The group plan itself | The same ledger: a member id and its group id name one ledger |
| A plan in no group | Its own **`### Amendments`**, at the end of its §4 |

A deviation (`aapp amend deviation`) is the exception: it departs from the plan's own §2, so it always goes to the plan's own `### Amendments`. So is a correction to an archived plan (`aapp amend archived`, [7](#7-a-correction-to-an-archived-plan)): it is recorded in that plan's own `### Amendments`, whatever group it belonged to.

A group is drafted by `aapp group draft <slug>`, started by `aapp group start <gid> [ base <branch> ]` and archived by `aapp group done <gid>` once every member is done (`aapp start` and `aapp done` on a group run the same). A plan joins it with `aapp group add <gid> <pid> <position> "<text>"`, the text its line in `## 3. Members & Order`; `aapp group order` moves a member, `aapp group remove` takes one not started out. The group's specification ends at `<!-- AAPP-GROUP-SPEC:END -->`: a member reads it with `aapp group spec <gid>` at start and at every resume, and `aapp group <gid>` shows the member pipeline ([02. CLI](02-cli-commands-and-verbs.md#aapp-group)).

Before freeze, `aapp group landing <gid> ( feature | parent )` sets the group's `* **Landing:**`, where its members start and land: `feature` (the default) its own feature branch, merged into the parent by the group's `done`; `parent` the group's parent itself, no feature branch, each member landing there with its own `done` ([10. Integration](10-integration-and-rebase.md)). The ledger works the same under both; only the branch a `land-now` change lands on follows the landing.

---

## 1. Roles

| Role | Who | Does |
| :--- | :--- | :--- |
| **Requester** | The plan named in `request`, in development, from its own checkout | Asks for a file or a correction (`request`); withdraws its own unused request (`withdraw`) |
| **Approver** | A person or a managing agent, from any checkout | Approves or refuses (`approve`, `refuse`); withdraws an archived requester's request (`withdraw`) |
| **Owner** | Always the requester: a request belongs to the plan that makes it | Records the landed file in its `§4` |
| **Ledger** | The group plan's `## 📋 Amendments Ledger`, or a lone plan's `### Amendments` | Holds the request lines and the corrections of the group's text |

---

## 2. A file request, step by step

1. **Request** (the requester's checkout):
   ```bash
   aapp amend request <pid> file <path> [ land-now ] "<reason>"
   ```
   Adds `R<n>`, naming `<pid>` as its requester, as `pending` (or `approved (auto)` when `aapp.amendmentApprovalRequired` is `false`). A group plan writes no code, so a file request comes from the member that needs the file. Until `R<n>` is approved, do not touch the file: continue with your own Target Files, or stop.
2. **Approve or refuse** (any checkout; `<pid>` is the group or any of its members):
   ```bash
   aapp amend approve <pid> <n> [ <n> ]... [ land-now ]
   aapp amend refuse <pid> <n> "<reason>"
   ```
   `<n>` accepts `73`, `R73`, `r73`, ranges (`73..78`), or `all`. `approve` is refused when another plan in development lists the file, or another open request holds it. Approval adds the file to no plan; it lets the requester write that one file until its commit.
3. **Make the change in one commit**:
   ```bash
   aapp commit request <n> "<msg>"
   ```
   The commit carries `Amendment: R<n>` and is not listed in the requester's `Commits`.
   - **Normal (requester's worktree):** the commit stays on the requester's branch; `R<n>` becomes `committed`, and the requester's `done` records it in its own plan and marks `R<n>` `closed · landed <sha>`.
   - **Immediate (`land-now`):** `request … land-now` or `approve … land-now` opens a temporary mini plan (`current/amend-<ledger>-R<n>.md`) so the change lands at once on the ledger plan's branch (a group's landing branch: its feature branch, or its parent under `* **Landing:** parent`; a lone plan's Base branch), recording it in the requester's plan (`Target Files` and `### Amendments`) immediately.
   - **The record:** the requester's plan gets the file in its Target Files, `- [x] `<path>` -> R<n> (by <requester>)`. A group member also gets a record line in its own `### Amendments`, `- R<n> <date> · `<path>` · <reason> (by <requester>, landed `<sha>`)`, since its request line is in the group plan. A plan in no group gets no second line: its own request line, `closed · landed <sha>`, is the record.
4. **Close** (requester's `done` or `abort`): every request of the plan, file or heading, is closed in its archive commit.

A later change to the same file is a new request. A requester has one open request per file (`pending`, `approved`, or `committed`): a second one is refused until the first is closed. A request for a file the requester's own Out of Bounds covers is refused, naming the entry: the write guard would refuse that file even when granted. A request no longer needed (`pending` or `approved`, not yet committed) is withdrawn:
```bash
aapp amend withdraw <pid> R<n> "<reason>"
```
The request is named with its `R` (`R7` or `r7`): `withdraw` refuses a bare number, so a request and a deviation of one number cannot be confused. The requester withdraws its own from its checkout; an approver withdraws one whose requester is archived. A `land-now` request's mini plan goes with it.

---

## 3. A correction of the group's text

The group plan's `## Architecture & Codemap` and shared decisions are every member's guide. To correct them:

1. The member asks (from its checkout):
   ```bash
   aapp amend request <pid> heading "<heading>" "<reason>"
   ```
   A heading request is the only request against a group plan; a plan in no group has none.
2. The approver approves it (`aapp amend approve <pid> <n>`).
3. From a checkout bound to a plan of the group, the corrected section is written into the group plan, then:
   ```bash
   aapp amend decision <pid> <n> "<reason>"
   ```
   One plans commit holds the group plan and a `D<k>` line under `### Decisions`; `R<n>` becomes `applied`. A change outside the named section is refused, and so is a decision with the group plan unchanged: a request an earlier decision already satisfied is withdrawn by its requester.

Members re-read the group plan at start and at every session start or resume.

### Removed sections
A group deletes a section of `ARCHITECTURE.md` or `.agents/CODEMAP.md` by naming it under `### Remove`, the last subsection of `## Architecture & Codemap`, one line each:
```markdown
### Remove
- `ARCHITECTURE.md` · § ## Plan State: Derived, Not Maintained
```
- The heading is written with its `#` marks; the file's heading line equal to it is matched, else the one of the same level and name (glyph and number left out). Two such headings, or none, are refused.
- `aapp plan commit` writes a base line above each removal, as above each section; a line it cannot read is refused, naming it.
- The group's `done` deletes the section with its subsections. A section already gone is a notice; one changed since its base line is refused.
- A rename is the old heading under `### Remove` and the new section under its file.
- A heading is taken over or removed, never both, and never inside another entry of the group.

### Sections changed elsewhere
From its start to its `done`, a group holds every section it takes over or removes. Each base line records the commit it was read from: `ARCHITECTURE.md` at the group's parent branch, `.agents/CODEMAP.md` at the tip of the `agents` branch.
- A section is **stale** when the file at the parent no longer matches its base line. `aapp group check <gid>` reports it (`drift`), and the group's `done` refuses it.
- When another group's `done` changes a held section, the kit writes a refresh line into this group's ledger, under `### Refreshes`:
  ```markdown
  - **U1** 2026-12-01 · `ARCHITECTURE.md` · § ## Plan Groups · changed by P-210 (`1a2b3c4`) — open
  ```
  `removed by` when the section is gone. A section with an open line gets no second one.
- `aapp group refresh <gid>`, from a checkout bound to the group or a member, takes the changes in:
  - each stale section is merged three-way (its base text, the parent's, the group's) and gets a new base line;
  - a conflict leaves its markers in the group plan and nothing is committed: resolve them and run `refresh` again;
  - a section the file lost, a `new` heading the file now has, an unreachable base or a changed section of a `### Remove` line is named for the person: update the section and delete its base line, or delete the entry (for a removal, deleting its base line confirms it);
  - once all are settled, one plans commit holds the texts, their base lines, a Decisions line per entry changed and the closed `U<n>` lines (`— refreshed`).
- `refresh` refuses any other edit of the group plan, before anything is written: a design change goes through `aapp amend decision`. Before start, delete the base line and run `aapp plan commit` instead.
- The design lock compares each section and each `### Remove` line by file and heading: one changes, appears or goes only with a Decisions line naming its heading.

---

## 4. A deviation

When the work departs from the plan's own §2, log when and why without rewriting it:
```bash
aapp amend deviation <pid> [ file <path> ] [ task <n.m> ] "<reason>"
```
The line `DEV-<n>` goes to the plan's own `### Amendments`, a member's too; a file named is one of its Target Files.

A task given up is closed by its deviation: `task <n.m>` names an open §3 line `Task <n.m>:`, which becomes `- [-] Task <n.m>: … (DEV-<n>)` in the deviation's commit. `aapp done` refuses a plan with an open task, so this is how a dropped task stops blocking it; closing the last open task can turn the plan `🏁 Implemented`, and is refused while a Target File is uncommitted. A hand edit to `[-]` is refused by the design lock.

A deviation logged by mistake, or made obsolete by later work, is withdrawn from the plan's own checkout while the plan is `⚡ In Development` or `🏁 Implemented`:
```bash
aapp amend withdraw <pid> DEV-<n> "<reason>"
```
The line stays, ending ` — withdrawn: <reason>`, so the ledger keeps the record; `plan status` counts only the deviations in force. A task the deviation closed goes back to `- [ ]` in the same commit (an Implemented plan goes back `⚡ In Development`). A done plan's deviations are never changed: after `done` squashes its commits, nothing else would show the deviation held.

**Leftovers of a group (best practice).** A member sometimes cannot finish what the group set out to do, because the rest lies in a file outside its bounds (for example a forwarder kept in a module another member owns). It logs that leftover as a deviation naming it, and it becomes a task of the group's clean-up member: the group's last member, whose `### Clean-up` lists one task per leftover (`P-<n>` DEV-<k>), with room for those files in its Target Files. A large group ends with a dedicated clean-up member instead. A leftover is never left as an issue for the group's own work. Work that can run only after the group lands (a one-off rewrite of the project's own files once the new code is live) goes to a plan outside the group, run right after the group's `done`; a member's task is never left unticked for it. This is advice: no verb, gate or health check enforces it.

---

## 5. Request states

| State | Meaning |
| :--- | :--- |
| `pending` | Waiting for the approver |
| `approved (<approver>)` / `approved (auto)` | The requester may write the file until its amendment commit |
| `refused: <reason>` | Not granted |
| `committed` | Committed on the requester's branch; recorded in the requester at its `done` |
| `applied` | A heading correction written into the group plan |
| `closed · landed <sha>` | Landed: at the requester's `done` with its commit, or at once via `land-now` |
| `closed · unused` | Approved, never committed |
| `closed · withdrawn` | Still pending at `done`, or the requester was aborted (`aapp plan abort`) |
| `closed · withdrawn: <reason>` | Withdrawn with `withdraw`, pending or approved and never committed |

States move by verbs only; never edit the request lines by hand.

---

## 6. Requests return to their plans

At a group's `done`, before the group is archived, its file requests return to the plans that made them, so a plan's file holds its own history:

- a landed request's line leaves the group: its requester already records it;
- a refused, withdrawn or unused request's line is appended, as it reads, to its requester's `### Amendments`, in `done/` or in `release/*/plans/`;
- heading requests, decisions and `new member` lines stay on the group plan.

The writes ride in the group's archive commit.

---

## 7. A correction to an archived plan

A plan in `done/` or `release/*/plans/` is finished: nothing reopens it. A small correction to its shipped work, such as a path in the wrong place or a leftover the plan should have removed, belongs to that plan, so its history shows it. A change that meets a promotion criterion (new modules, a design change, a refactor) is a new plan instead.

1. **Request.** `aapp amend archived <pid> file <path> [ file <path> ]... "<reason>"`, from the checkout of a plan in development (it becomes the requester) or from a checkout bound to none (requester `—`). One commit writes `- **C<k>** <date> · <requester> · files <N> · <paths> · <reason> — requested` in the archived plan's own `### Amendments`, whatever group it belonged to, and `` - `<pid>` C<k> · by `<requester>` `` in the plans queue's `## 🔧 Corrections`. That line points to the C line only: it has no order and is not a person's queueing.
2. **Approve or refuse.** `aapp amend approve <pid> <k>` (a person or a managing agent, through the governance gate) opens the correction's mini plan, `.workspace/amend-P<n>-C<k>`, cut from the development branch, its paths its Target Files. `aapp amend refuse <pid> <k> "<reason>"` closes it.
3. **Make it.** In the mini plan, `aapp commit request <k> "<msg>"`: one commit of the paths, with its own changelog line, `- <reason>, correction C<k> (`P-<n>`)` under `### Fixed`; the archived plan's own entry is left alone.
4. **Land.** The commit lands on the development branch through the `pre-done` gate (`type` `correction`). The C line becomes `landed `<sha>``; the queue line and the mini plan go. If the gate refuses, the line is `committed` and the mini plan stays: fix what it names, stage it, and `aapp commit amend` there folds the fix in and lands again.

`aapp amend withdraw <pid> C<k> "<reason>"` closes a correction not yet landed (its requester, from its own checkout while it is in development; otherwise through the governance gate), its mini plan with it. `aapp amend status <pid>` lists an archived plan's corrections.

| State | Meaning |
| :--- | :--- |
| `requested` | Waiting for the approver |
| `approved` | Its mini plan is open |
| `committed` | Its commit is made, but the landing was refused; `aapp commit amend` retries |
| `landed `<sha>`` | On the development branch |
| `refused · <reason>` / `withdrawn · <reason>` | Closed without landing |

---

## 8. Seeing requests

- `aapp status`: under the plan, `<k> request(s) wait for approval: aapp amend status <id>`; waiting approvals come first in Next Action. JSON: `requests`, `must_rebase` ([08. JSON Output Schemas](08-output-json.md)).
- `aapp status`: under a group, `<k> section(s) to refresh (U<n>, …): aapp group refresh <id>`. JSON: `refreshes`.
- `aapp amend status <pid> [ json ]` (any plan, in any status): every `R<n>` with its state, a group's `Decisions`, and the plan's own deviations, a withdrawn one with its state; for an archived plan, its corrections.
- `aapp plan status <id>`: the plan's requests counted by state (a member's, from its group's ledger), with its deviations in force; `aapp plan status <id> amendments` lists them, a withdrawn one with its state.
- `aapp status`: under the board, `🔧 Corrections to archived plans:`, each one waiting for approval (`aapp amend approve <pid> <k>`, also a Next Action) or in work in its mini plan. JSON: `corrections`.

---

## 9. Settings and rules

- `aapp.amendmentApprovalRequired` (`true` by default): with `false`, a file request is `approved (auto)` when made, and a heading correction is recorded with `aapp amend decision <pid> heading "<heading>" "<reason>"`.
- A group's `done` is refused while any member is still in `current/`, while any request is `pending`, `approved`, or `committed`, while a refresh line is open or a section stale, or while `.agents/CODEMAP.md` has uncommitted changes.
- The write guard and the pre-commit hook enforce the approval: before it, the file is outside the requester's plan; after the amendment commit, it is again.

**Settings on this page:** [Groups & Amendments](03-configuration-matrix.md#groups--amendments)

---

## 🧭 Continuous Navigation
- 📖 [Technical Manual](../../MANUAL.md)
- 🍳 [Planning a Plan Group](../recipes/workflows/planning-a-plan-group.md)
- 💻 [CLI Verb Reference](02-cli-commands-and-verbs.md)
