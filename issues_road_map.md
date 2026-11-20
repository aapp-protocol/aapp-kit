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
- [ ] #254 -> buffer save-to-.prev-then-clear is written three times: release_buffer, write_active_buffer (Plan.pm) and Active::clear; the last two should reuse release_buffer (queued 2026-11-20)
- [ ] #231 -> The development branch fallback (aapp.devBranch, origin HEAD, main, master) is written twice and differs: Plan's start accepts remote-tracking main/master, Issue::issue_dev_branch only local ones (queued 2026-11-20)
### Low
