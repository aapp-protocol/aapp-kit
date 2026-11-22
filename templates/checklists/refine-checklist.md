# Refine Checklist

A helper for refining, reviewing and freezing a plan: read it through before each of them, and write what it turns up into the plan.

## 1. Project rules (`.agents/PROJECT.MD`)
- The plan follows the conventions `.agents/PROJECT.MD` declares: CLI and API argument style, status and state matching, error handling.
- The user and developer documentation targets `PROJECT.MD` names are in `§4 Target Files`, each with its task.

## 2. Group shared decisions (when `* **Group:**` is set)
- The plan follows the group's `§2 Shared Decisions`: module and file layout, event and hook conventions, test registration.
- A conflict with a shared decision is raised as a heading request or a deviation.

## 3. Target Files: complete and safe
- Every symbol, command, event or file the plan changes or removes is searched for across source, tests, docs and templates (sibling entry points, catalogs, help and status hints included); the callers, contracts and tests found are in `§4`.
- The tests the change touches are in the plan as a test inventory: new, altered, checked and unchanged; each test with its task, each test file in `§4`.
- Which sibling commands and paths stay, and which move, is stated.
- No path the guard protects for itself is in `§4`.

## 4. Consistency and concrete decisions
- `§1`, `§2`, `§3` and `§4` agree; every `§4` file maps to a `§3` task.
- No undecided hedge is left ("if needed", "or keep if …"): it is decided in `§2`/`§4` or raised in `§5 Open Questions`.
- A group member has `§3` tasks for its group's `## Architecture & Codemap` changes, for any conflict with `§2 Shared Decisions`, and for any one-time migration of existing plans.

## 5. Clean break and gate readiness
- No fallback is left that `§2`'s Fallback Inventory does not list.
- Every `§5` Open Question is resolved before freeze.

## Audit Notes
*Grep hits and audit results (check 3's callers and tests) before they become `§4` lines and test inventory. Dating a note helps the next session; an older one is a lead to re-check against the plan and the code. Drop what the plan already holds, or what a change of direction left behind.*

*This file is local and goes at `start`: never cite it in the plan, a commit message or `CHANGELOG.md`; write what matters into the plan.*
