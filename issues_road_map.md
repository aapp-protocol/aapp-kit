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
- [ ] #313 -> the write guard crashes now and then on a tool payload with a non-ASCII character (Malformed UTF-8 in JSON decode) and so blocks an allowed edit (queued 2026-12-20)
- [ ] #310 -> done archives a plan with no §3 task ticked: only Required Tests boxes and review tasks are checked (queued 2026-12-20)
- [ ] #303 -> A failed plans commit rolls the file back but leaves it staged in .plans (queued 2026-12-20)
- [ ] #251 -> no lock serialises verbs writing in .plans: a draft during a long done can rewrite ISSUES.md, the archive ledger, plans_road_map.md or pickup.md from a stale read and lose the other's change (queued 2026-12-20)
### Low
