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
- `P-229` State Reports Never Parses (queued 2026-12-25)
- `P-165` Plan Status Shows The Whole Plan (queued 2026-12-25)
- `P-236` Json Output Conformance (queued 2026-12-25)
- `P-237` Issue Archive Keeps The Observation (queued 2026-12-25)
### Low
