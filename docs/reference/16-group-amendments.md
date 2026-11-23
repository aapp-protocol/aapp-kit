---
title: Group Amendments Reference
description: How a member of a plan group asks for a file or a correction outside its own plan, who approves it, and how the change is made and recorded.
---

# 🧩 Group Amendments Reference

A plan group (`aapp draft <slug> group`) splits one feature into member plans. Once a member starts, its plan is never amended: its Target Files are locked. Development still finds things the planning missed: a test outside the member that asserts the behaviour it changes, a file of a member already archived, or a wrong sentence in the group's shared decisions.

Those needs go into the group plan's own **`## 📋 Amendments Ledger`** (`### Scope Requests` and `### Decisions`). The group is started by `aapp start <group> [base <branch>]` and archived by `aapp done <group>` once every member is done.

---

## 1. Roles

| Role | Who | Does |
| :--- | :--- | :--- |
| **Requester** | A member in development, from its own checkout | Asks for a file or a correction (`request`); withdraws its own unused request (`withdraw`) |
| **Approver** | A person or a managing agent, from any checkout | Approves or refuses (`approve`, `refuse`); withdraws an archived requester's request (`withdraw`) |
| **Owner** | The plan the change belongs to: the requester itself (default), another member (in `current/` or archived), or the group plan | Records the landed file in its `§4` |
| **Group ledger** | The group plan's `## 📋 Amendments Ledger` | Holds the request lines (`### Scope Requests`, `R<n>`) and the corrections of the group's text (`### Decisions`, `D<k>`) |

---

## 2. A file request, step by step

1. **Request** (requester's checkout):
   ```bash
   aapp plan amend group <group-id> request "<summary>" file <path> [for <owner-id>] [land now]
   ```
   Adds `R<n>` as `pending` (or `approved (auto)` when `aapp.amendmentApprovalRequired` is `false`). `for` names the owner when the file belongs to another plan of the group (or when several members declare it); without it, the single declaring member or the requester owns it. Until `R<n>` is approved, do not touch the file: continue with your own Target Files, or stop.
2. **Approve or refuse** (any checkout):
   ```bash
   aapp plan amend group <group-id> approve <n>… [land now]
   aapp plan amend group <group-id> refuse <n> "<reason>"
   ```
   `<n>` accepts `73`, `R73`, ranges (`73..78`), or `all`. `approve` is refused when another plan in development lists the file, or another open request holds it. Approval adds the file to no plan; it lets the requester write that one file until its commit.
3. **Make the change in one commit**:
   ```bash
   aapp commit "<msg>" amendment <n>
   ```
   The commit carries `Amendment: R<n>` and is not listed in the requester's `Commits`.
   - **Normal (requester's worktree):** the commit stays on the requester's branch; `R<n>` becomes `committed`, and the requester's `done` records it in the owner's plan and marks `R<n>` `closed · landed <sha>`.
   - **Immediate (`land now`):** `request ... land now` or `approve ... land now` opens a temporary mini plan (`current/amend-<owner>-R<n>.md`) so the change lands at once on the group's feature branch as `landed <sha>`, updating the owner's plan (`Target Files` and `### Amendments`) immediately.
4. **Close** (requester's `done` or `abort`): every request of the member, file or heading, is closed in its archive commit.

A later change to the same file is a new request. A requester has one open request per file (`pending`, `approved`, or `committed`): a second one is refused until the first is closed. A request for a file the requester's own Out of Bounds covers is refused, naming the entry: the write guard would refuse that file even when granted. A request no longer needed (`pending` or `approved`, not yet committed) is withdrawn:
```bash
aapp plan amend group <group-id> withdraw <n> "<why>"
```
The requester withdraws its own from its checkout; an approver withdraws one whose requester is archived. A `land now` request's mini plan goes with it.

---

## 3. A correction of the group's text

The group plan's `## Architecture & Codemap` and shared decisions are every member's guide. To correct them:

1. The member asks (from its checkout):
   ```bash
   aapp plan amend group <group-id> request "<summary>" heading "<heading>"
   ```
2. The approver approves it (`aapp plan amend group <group-id> approve <n>`).
3. From a checkout bound to a plan of the group, the corrected section is written into the group plan, then:
   ```bash
   aapp plan amend group <group-id> decision <n> "<reason>"
   ```
   One plans commit holds the group plan and a `D<k>` line under `### Decisions`; `R<n>` becomes `applied`. A change outside the named section is refused, and so is a decision with the group plan unchanged: a request an earlier decision already satisfied is withdrawn.

Members re-read the group plan at start and at every session start or resume.

---

## 4. Request states

| State | Meaning |
| :--- | :--- |
| `pending` | Waiting for the approver |
| `approved (<approver>)` / `approved (auto)` | The requester may write the file until its amendment commit |
| `refused: <reason>` | Not granted |
| `committed` | Committed on the requester's branch; recorded in owner at requester's `done` |
| `landed <sha>` | Landed immediately on the group's feature branch via `land now` |
| `applied` | A heading correction written into the group plan |
| `closed · landed <sha>` | Closed by the requester's `done`, with its commit |
| `closed · unused` | Approved, never committed |
| `closed · withdrawn` | Still pending at `done`, or the requester was aborted (`aapp plan abort`) |
| `closed · withdrawn: <why>` | Withdrawn with `withdraw`, pending or approved and never committed |

States move by verbs only; never edit the request lines by hand.

---

## 5. Seeing requests

- `aapp status`: under the group, `<k> request(s) wait for approval`; waiting approvals come first in Next Action. JSON: `requests`, `must_rebase` ([08. JSON Output Schemas](08-output-json.md)).
- `aapp plan status <group-id>` (or `aapp plan amend group <group-id> status [json]`): every `R<n>` with its state, and the `Decisions`.

---

## 6. Settings and rules

- `aapp.amendmentApprovalRequired` (`true` by default): with `false`, a file request is `approved (auto)` when made, and a heading correction is recorded with `decision "<heading>" "<reason>"`.
- A group's `done` is refused while any member is still in `current/`, or while any request is `pending`, `approved`, or `committed`.
- The write guard and the pre-commit hook enforce the approval: before it, the file is outside the requester's plan; after the amendment commit, it is again.

**Settings on this page:** [Groups & Amendments](03-configuration-matrix.md#groups--amendments)

---

## 🧭 Continuous Navigation
- 📖 [Technical Manual](../../MANUAL.md)
- 🍳 [Planning a Plan Group](../recipes/workflows/planning-a-plan-group.md)
- 💻 [CLI Verb Reference](02-cli-commands-and-verbs.md)
