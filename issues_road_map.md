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
- [ ] #310 -> done archives a plan with no §3 task ticked: only Required Tests boxes and review tasks are checked (queued 2026-12-20)
- [ ] #337 -> CHEATSHEET.md plan status section says five words and omits 🏁 Implemented; the kit has six plan statuses (queued 2026-12-27)
- [ ] #338 -> Onboarding docs give no hint that OS ownership of .agents/hooks, the hook registry and .githooks keeps agents from editing them; the threat model names file permissions at Layer 0 only (queued 2026-12-27)
### Low
