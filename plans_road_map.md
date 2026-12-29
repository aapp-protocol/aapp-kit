# 🗺️ Plans Queue

> **Role:** The order in which plans are taken up. `aapp status` shows the plan board in this order; a queued plan that left `.plans/current/` is named there.
>
> **Written by verbs only.** `aapp plan queue <id> [top | normal | low | before <id>]` (a person's decision) places a plan at a level, Normal by default, or just before another queued plan; `aapp plan queue <id> remove` takes it off. Inside a level the order is the order of the lines. `aapp plan done` and `aapp plan abort` remove the line of the plan they archive.
>
> **Rule for Agents:** Never queue a plan yourself: the order is the person's call. Read it with `aapp status`.

---

## 📋 Queued
### 🔺 Top
### Normal
- `P-263` Kit File Integrity (queued 2026-12-29)
- `P-264` Commit Record (queued 2026-12-29)
- `P-265` Hook Registry (queued 2026-12-29)
### Low
- `P-255` Help Terminal Formatting (queued 2026-12-27)
- `P-256` Upgrade Release Ref (queued 2026-12-27)
