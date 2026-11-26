# 🗺️ Issue Work Queue

> **Role:** The issues that may be worked on, and nothing else. Every issue is recorded in `ISSUES.md` and listed by `aapp issue list`; this file holds only the two kinds of work an agent may take.
>
> **Written by verbs only.** `aapp issue hotfix` adds a line to 🧱 Plan Blockers; `aapp issue queue <num> [urgent | low]` (a person's decision) adds one to a level of 📋 Queued, Normal by default, and `aapp issue queue <num> remove` takes it off. Inside a level the oldest comes first, so a waiting issue rises. `aapp issue close` and `aapp done` remove the line of an issue they close.
>
> **Rule for Agents:** `aapp issue fix` opens only an issue listed here. Never queue an issue yourself: queueing is the person's call.

---

## 🧱 Plan Blockers
- [ ] #294 -> Doc::Plan's fix kind lacks a Group head field: a group fix's mini plan Group line moves to the custom section, so the fix is not linked to its group (blocks P-206)

## 📋 Queued
### 🔺 Urgent
- [ ] #295 -> The test gate runs 'aapp review check' on every pre-done payload; an issue fix's landing sends plan_id '#<n>', the review check refuses it, so every issue close is vetoed (queued 2026-11-26)
### Normal
### Low
