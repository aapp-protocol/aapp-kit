---
name: aapp-start
description: Activate a frozen blueprint into active implementation (⚡ In Development) and bind the local worktree pointer buffer.
disable-model-invocation: false
argument-hint: "<plan-id or plan-name>"
---

# AAPP Start (Activate Execution Context)

Activate an approved, frozen blueprint from the backlog into active implementation (`⚡ In Development`) via the authoritative CLI engine.

Binding sets the local worktree pointer buffer (`.git/aapp_active_plan`), enforcing the declared Blast Radius for all subsequent tool writes and Git commits.

## Execution Procedure

### Step 1: Execute Authoritative CLI Verb
Invoke the deterministic activation verb:
```bash
aapp start <id>
```
If invoked without an ID, list frozen plans with `aapp plan list` and ask the user which plan to start. Never guess or pick one automatically.

### Step 2: Deterministic Failure Branch (Fail Closed)
If `aapp start` exits non-zero, **STOP immediately**.
**Do NOT attempt manual buffer file writes, header editing, or raw git commits on the plans worktree.**

Parse and explain the exact CLI diagnostic:
- **Worktree Collision**: If another worktree has already bound or activated the plan, report the collision.
- **Not Frozen**: A plan must be frozen in `🔷 Frozen` status before it can be started. Run `aapp freeze <plan>` first.
- **Target Files Collision**: If another plan currently in development shares overlapping Target Files, resolve the overlap or finish the in-development plan first.
- **Pending Fix** (`<file> has a pending fix (#<num>)`): a queued 🧱 Plan Blocker is about to change one of the plan's Target Files. Fix it first (`/aapp-fix #<num>`), or start another plan.

### Step 3: Begin Implementation Immediately (Continuous Execution)
On exit 0, `aapp start` has updated the plan status to `⚡ In Development`, recorded the base commit, and bound the local worktree buffer.

**Plan already in development?** `aapp start` on a `⚡ In Development` plan is a restart: it binds the buffer and writes the scratch file when it is missing; it does not touch the plan and commits nothing. Continue the plan's work where it stands: read its §3 ticks and its scratch file, then go on with the next open task.

**Plan worktree?** With `aapp.planWorktrees = on` (or `worktree <path>`), `aapp start` created the plan's own branch and worktree and bound the plan **there**, printing its path. Continue in that path (`cd <path>`); the primary checkout stays on the development branch, where issue fixes are started. `aapp issue fix` is refused inside a plan worktree.

**Group member?** A plan with `* **Group:** <id>` starts from that group's feature branch (the group must be started first: `aapp start <group>`). It never edits `ARCHITECTURE.md` or `.agents/CODEMAP.md`: read the group's specification with `aapp group spec <group-id>` (§1 Goal, §2 Shared Decisions, `## Architecture & Codemap` as the target architecture) at start and at every resume, and ask for changes there.

**Do NOT pause to ask for redundant confirmation.** Immediately proceed to execute Section 3 of the blueprint:
0. **Resuming a plan in a worktree?** Rebase first: `aapp plan rebase <plan-id>`. Fixes to its files may have landed; conflicts in its own lines are its to resolve: a conflict waits in the worktree, so resolve the files it names, `git add` them without committing, and run the command again (`aapp plan rebase <plan-id> abort` undoes the rebase). Take fixes by rebase only, never by merge (the hook refuses a merge's foreign files); the `post-rewrite` hook keeps the plan's recorded commits right.
1. Verify / author failure tests (confirming Red 🔴) if TDD sections are declared.
2. Begin Phase 1 implementation tasks within the declared `### 📂 Target Files`.
3. **Plan work vs issues:** A bug or fallout caused by your plan's change, or left undone by it (even outside Target Files), is plan work: stop, tell the human, and amend the plan with their OK. An unrelated blocking bug (even in one of your Target Files) is a hotfix: run `aapp issue hotfix file <path> [ file <path> ]... "<symptom>"` (`plan` after `hotfix` when it clearly needs its own plan) and stop: it logs and queues the issue and blocks this plan in one commit; the fix is made in its own worktree, `.workspace/fix-<num>`, and lands as one commit.
4. Use plan-bound commits (`aapp commit`) to record execution progress. In `aapp.commitMode = atomic` (default) the plan is one commit: after the first, fold changes in with `aapp commit amend`. The first one writes the plan's declared `**Changelog:**` entry into `CHANGELOG.md`; later commits need no changelog edit. Never edit `CHANGELOG.md` by hand for the plan: to change the wording, edit the plan's `**Changelog:**` line and commit it with `aapp plan commit`.
5. **The last tick comes last.** Commit every Target File first, your own changes in `.agents` (such as `CODEMAP.md`) in the `.agents` worktree, then tick the last §3 task (`aapp plan commit`). While a file of your checkout is uncommitted that tick is refused, naming it: untick the task, commit the files, tick it again. A file in `.agents` only gives a warning: that checkout is shared, so commit only changes you made, never another session's.

> ### 🛑 Post-Implementation Yield Invariant (HITL Governance)
> Once Section 3 implementation tasks and plan-bound commits (`aapp commit`) are complete:
> - **STOP and YIELD control to the user.** Present the verification test results and commit log.
> - **Strictly forbidden**: Unilaterally calling `aapp done` to archive the plan without explicit user confirmation.

---
*Canonical Specification: Refer to `.agents/AGENTS.md` for full protocol governance.*
