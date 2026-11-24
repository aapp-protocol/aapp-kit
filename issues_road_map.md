# 🗺️ Issue Work Queue

> **Role:** The issues that may be worked on, and nothing else. Every issue is recorded in `ISSUES.md` and listed by `aapp issue list`; this file holds only the two kinds of work an agent may take.
>
> **Written by verbs only.** `aapp issue hotfix` adds a line to 🧱 Plan Blockers; `aapp issue queue <num> [urgent | low]` (a person's decision) adds one to a level of 📋 Queued, Normal by default, and `aapp issue queue <num> remove` takes it off. Inside a level the oldest comes first, so a waiting issue rises. `aapp issue close` and `aapp done` remove the line of an issue they close.
>
> **Rule for Agents:** `aapp issue fix` opens only an issue listed here. Never queue an issue yourself: queueing is the person's call.

---

## 🧱 Plan Blockers

## 📋 Queued
### 🔺 Urgent
### Normal
- [ ] #281 -> group done refuses a section the file changed meanwhile, but once every member is archived no channel can update it: requests need a member checkout (queued 2026-11-24)
- [ ] #282 -> group done merges the parent into the feature branch, releases buffers and writes Worktree before its tdd, commits, governance and preflight checks; a later refusal or gate veto leaves the merge (queued 2026-11-24)
- [ ] #283 -> after a refused post-rewrite record no verb re-records a plan's Commits; the old hint (set Commits by hand, aapp plan commit) is refused, as an in-development plan's header is locked (queued 2026-11-24)
- [ ] #286 -> mini plan landings (issue close of a fix, a land now amendment commit) fire no pre-done hook, so the project's test gate never runs before they land; the payload names no kind and no changed files (queued 2026-11-24)
### Low
