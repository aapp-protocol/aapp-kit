---
name: aapp-done
description: Complete lifecycle and archive an implemented blueprint. Moves plan to done/, appends to archive ledger, and takes it off the plans queue.
disable-model-invocation: false
argument-hint: "<plan-id or plan-name>"
---

# AAPP Done (Plan Completion & Archival)

Complete the implementation lifecycle and archive a finished blueprint via the authoritative CLI engine.

## Execution Procedure

### Step 1: Execute Authoritative CLI Verb

> ### 🛑 Archival Delegation Invariant (HITL Governance)
> - Archiving requires explicit instruction from the user.
> - An agent must never unilaterally invoke `aapp done` after finishing commits without presenting verification results and receiving confirmation to archive.

**Plan in a worktree?** Rebase it onto its parent branch first (the branch in its `* **Base:**`; the development branch unless the plan is a group's member): `aapp plan rebase <plan-id>`. Fixes to its files may have landed since it started; a conflict waits in the worktree: resolve the files it names, `git add` them without committing, and run the command again until it finishes. Then re-run its tests and archive.

Invoke the deterministic archival verb:
```bash
aapp done <id>
```
*`aapp done` is the alias of `aapp plan done`; the kind switch sends a group to `aapp group done` and refuses a mini plan, naming the command that lands it.*

**Amendment landed now:** an approved request with `land-now` (`aapp amend approve <pid> <n> land-now`) lands on its own at `aapp commit request <n> "<msg>"` in its worktree; every other approved request lands with your `done`.

**Group plan:** `aapp done <group>` is the merge of the feature branch into its parent; never merge it by hand. It refuses while a member is open, when a refresh line is open or a section of its `## Architecture & Codemap` changed in the file since its base line (`aapp group refresh <group>` takes the change in), when `.agents/CODEMAP.md` has uncommitted changes, or when the parent does not merge cleanly (a group-caused fix on the feature branch). Then it applies the sections, runs the gate on the feature branch, and merges.

**Uncommitted files warning:** `aapp done` archives the plan but warns of Target Files left uncommitted in `.agents`, or in the checkout of a plan without its own worktree. Report the files it names to the user; a change in `.agents` may be another session's, so never commit it unless you made it.

**Plan with its own worktree:** `aapp done` refuses while that worktree has uncommitted changes.
- With `aapp.integrate` = `squash`, `ff` or `hook`, the same command also integrates the plan branch into its parent branch (the one in `* **Base:**`) after archiving, and removes the worktree and branch. Every integration check runs first: a refusal (branch not rebased, dirty main checkout, an open issue fix, too many emergency hotfixes) archives nothing. Fix the cause and run `aapp done` again; never merge by hand to get around it.
- With `aapp.integrate = manual` (the default), how to land is a person's call: without a terminal `aapp done <id>` refuses, naming `aapp done <id> ( squash | ff | hook )` and `aapp done <id> no-integrate`. Report it and ask the developer which; never pick a strategy yourself. After `no-integrate` it prints the landing words plus the manual commands (`git worktree remove <path>` also **deletes ignored files**; `git branch -D <branch>` after a squash). Report them; do not run them unless asked.
- `target <branch>` is for a plan in no group whose parent branch is gone; a group or a member refuses it.
- **Cleanup refused for ignored files** (`.env`, keys): the integration stands. Report the files; never pass `force-cleanup` on your own. The developer backs them up, sets `aapp.quarantineIgnored true`, or decides on `force-cleanup`.
- `override-hotfix-cap` is a human sign-off: never add it yourself.

```bash
aapp done <id> [ squash | ff | hook ] [ target <branch> ] [ no-cleanup ]   # land now; on an archived plan, land it (again)
aapp done <id> no-integrate                                               # archive only
```

### Step 2: Deterministic Failure Branch (Fail Closed)
If `aapp done` exits non-zero, **STOP immediately**.
**Do NOT attempt manual file moves, manual header regex substitutions, archive ledger edits, or raw git commits on the plans worktree.** Manual bypasses corrupt the ledger, skip TDD assertions, and bypass pre-done verification gates.

Parse and explain the exact CLI diagnostic:
- **Missing Recorded Commits**: If the plan has unrecorded commits, run `aapp commit adopt <sha>...` to associate the implementation commits with the plan.
- **Unticked TDD Assertions**: If TDD assertions remain unchecked, run the declared tests first; only if they pass, tick the boxes and commit with `aapp plan commit <id> "tick verified TDD assertions"` before retrying `aapp done`.
- **Worktree Collision**: If another worktree holds the plan, resolve the conflict before archiving.
- **Hook Veto**: If a `pre-done` hook vetoed completion, address the specific condition reported by the hook.
- **Test Gate Refusal** (`[Test Gate]`): the project's tests are red. Fix the failing tests within the plan's files; a failure outside them is an issue to log, then stop. Never edit the handler, its `TEST_CMD` or the hook registry to pass.
- **Dangling Target Issue**: `Target issue #N is in neither ISSUES.md nor done/000-issues-archive.md` means the plan header names an issue that does not exist. Report it to the user; do not invent a ledger row.

### Step 3: Success Confirmation
On exit 0, `aapp done` has moved the plan to `.plans/done/`, updated the plan header status, appended to `.plans/done/000-archive-ledger.md`, and removed the plan's line from the plans queue `.plans/plans_road_map.md`. If the plan's Target Issue was still open, the same commit moved its row to `.plans/done/000-issues-archive.md` and pruned `issues_road_map.md`: never relocate it again by hand.

Report the structured completion record (Plan ID, verification SHA, and archive summary) to the user.

---
*Canonical Specification: Refer to `.agents/AGENTS.md` for full protocol governance.*
