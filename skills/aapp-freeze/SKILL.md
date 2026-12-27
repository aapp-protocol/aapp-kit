---
name: aapp-freeze
description: Lock and greenlight a blueprint for code execution. Verifies open questions, marks blast radius locked, and moves plan to Greenlight Zone.
disable-model-invocation: false
argument-hint: "<plan-id or plan-name>"
---

# AAPP Freeze (Greenlight & Blast Radius Lock)

Lock and greenlight an incubator blueprint for code execution via the authoritative CLI engine. Freezing transitions a plan from design into the approved backlog.

## Execution Procedure

### Step 0: Read the Refine Checklist
Read `.plans/pickup/scratch/<plan-id>.md`, the refine checklist, through before freezing. If it holds unresolved findings or missing targets, **STOP** and update the plan now (`aapp plan commit <plan-id> "<what changed>"`) before freezing, because `start` overwrites the file.

### Step 1: Execute Authoritative CLI Verb
Invoke the deterministic freeze verb:
```bash
aapp freeze <id>
```
If invoked without an ID, list incubator plans with `aapp plan list` and ask the user which plan to freeze. Never guess or pick one automatically.

### Step 2: Deterministic Failure Branch (Fail Closed)
If `aapp freeze` exits non-zero, **STOP immediately**.
**Do NOT attempt manual header editing or raw git commits on the plans worktree.**

Parse and explain the exact CLI diagnostic:
- **Unresolved Open Questions**: If `## ❓ 5. Open Questions` contains unresolved (`- [ ]`) questions, review and resolve them with the user before freezing. Once answered, mark each question `[x]` with the decision taken — never delete answered questions from §5.
- **TDD Discrepancy**: If §3 failure assertions and §4 test files do not match bidirectionally, synchronize them before freezing.
- **Non-Incubator Status**: A plan must be in `🟣 Under Review` or `📝 Refining` to be frozen.
- **Invalid Blast Radius**: Ensure `### 📂 Target Files` conforms to the protocol syntax.

### Step 3: Success Confirmation
On exit 0, `aapp freeze` has locked the blast radius and technical blueprint, and updated the plan header status to `🔷 Frozen`; `aapp status` shows it in the Greenlight Zone.

> ### 🛑 Delegation Invariant (HITL Governance)
> - Freezing requires explicit instruction from the immediate user turn.
> - **Chaining Prohibited**: Freezing a plan does NOT grant permission to automatically invoke `aapp start` or write code. Yield control to the user after freezing.

Confirm the freeze with the user and offer:
- Begin implementation immediately via `aapp start <id>`.

---
*Canonical Specification: Refer to `.agents/AGENTS.md` for full protocol governance.*
