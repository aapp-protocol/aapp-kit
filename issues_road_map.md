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
- [ ] #356 -> aapp amend withdraw <pid> DEV-<n> is refused by the pre-commit design lock (Section 4): _lock_amendments_only takes a deviation line's changed state for a removed line (queued 2026-12-29)
### Normal
- [ ] #354 -> aapp develop run through the installed link is refused: it looks for templates/ and lib/ beside the link, not in the kit the link leads to. (queued 2026-12-29)
- [ ] #355 -> The setup steps run develop before init, so on a fresh clone the develop-only pre-commit checks are not installed. (queued 2026-12-29)
### Low
