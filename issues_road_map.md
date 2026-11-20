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
- [ ] #255 -> group done runs 'aapp commit' as a subprocess (system) for its docs commit instead of calling AAPP::Runner::Commit in-process (queued 2026-11-20)
- [ ] #256 -> issue hotfix ... plan runs 'aapp draft' as a subprocess (system) instead of calling AAPP::Runner::Plan::Draft in-process (queued 2026-11-20)
- [ ] #257 -> issue abort runs 'aapp plan abort' as a subprocess (system) instead of calling AAPP::Runner::Plan::Abort in-process (queued 2026-11-20)
- [ ] #258 -> plugin do list runs each allowed command as an 'aapp' subprocess (system) instead of calling its runner in-process (queued 2026-11-20)
### Low
