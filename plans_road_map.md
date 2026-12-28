# 🗺️ Plans Queue

> **Role:** The order in which plans are taken up. `aapp status` shows the plan board in this order; a queued plan that left `.plans/current/` is named there.
>
> **Written by verbs only.** `aapp plan queue <id> [top | normal | low | before <id>]` (a person's decision) places a plan at a level, Normal by default, or just before another queued plan; `aapp plan queue <id> remove` takes it off. Inside a level the order is the order of the lines. `aapp plan done` and `aapp plan abort` remove the line of the plan they archive.
>
> **Rule for Agents:** Never queue a plan yourself: the order is the person's call. Read it with `aapp status`.

---

## 📋 Queued
### 🔺 Top
- `P-258` Issue Auto Close (queued 2026-12-28)
- `P-260` Companion Redesign (Hosted AAPP Worktrees & Two-Way Visibility) (queued 2026-12-28)
- `P-251` Guard And Blast Radius Hardening (queued 2026-12-27)
- `P-252` Rebase Conflict Recovery (queued 2026-12-27)
### Normal
- `P-253` Adopter Precommit Language Checks (queued 2026-12-27)
### Low
- `P-254` Plans Write Lock (queued 2026-12-27)
- `P-255` Help Terminal Formatting (queued 2026-12-27)
- `P-256` Upgrade Release Ref (queued 2026-12-27)
