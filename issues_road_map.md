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
- [ ] #333 -> atomic commit mode: ticking the last task makes the plan Implemented before its one code commit, which is then refused (queued 2026-12-27)
- [ ] #310 -> done archives a plan with no §3 task ticked: only Required Tests boxes and review tasks are checked (queued 2026-12-20)
### Normal
- [ ] #129 -> `aapp init` has no guard for a repository rooted at the home directory: where `$HOME` is itself a git repository, `init` run from any folder under it that is not in another repository mounts `.plans`, `.agents` and `.githooks` in `$HOME`, writes `ARCHITECTURE.md` and `CHANGELOG.md` there and sets `core.hooksPath`. (queued 2026-12-27)
- [ ] #332 -> a plain aapp commit accepts an approved request's file with other files; the request stays approved, not committed (queued 2026-12-27)
- [ ] #210 -> Perl execute_with_watchdog writes a plugin's stdin payload raw, not UTF-8: non-ASCII text (é) reaches the plugin as a broken byte (queued 2026-12-27)
- [ ] #345 -> Signing docs omit that the unsigned-commit scan reaches branch names three levels deep only (queued 2026-12-27)
### Low
