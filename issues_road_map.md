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
- [ ] #305 -> Perl warnings bypass print_msg: Runner's __WARN__ handler prints and logs by hand (no command name), and hooks never install it, so a warning in a hook prints raw and unlogged. (queued 2026-12-14)
- [ ] #304 -> The designated-plan refusals point to 'aapp plan-clear' and 'aapp plan <id>'; the words are 'aapp plan active clear' and 'aapp plan active <id>'. (queued 2026-12-16)
- [ ] #308 -> amend: log tag lacks the step ([ amend ], not [ amend:approve ]); approve hints do not name the request's file and read 'P-231 makes it' (queued 2026-12-16)
### Low
