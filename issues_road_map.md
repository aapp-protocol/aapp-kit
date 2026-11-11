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
- [ ] #218 -> LEDGER_RESOLVED_ROW_RE matches the check-mark glyph or the status word anywhere in an issue row, so a symptom or note naming them refuses the commit; the status should match by the Status cell's name only (queued 2026-11-05)
- [ ] #223 -> aapp.amendmentApprovalRequired default lives in Runner/Plan/Amend.pm, not AAPP::Constants (queued 2026-11-11)
- [ ] #222 -> Fix.pm opens its fix mini plan inline instead of AAPP::MiniPlan::open_plan (queued 2026-11-11)
### Low
