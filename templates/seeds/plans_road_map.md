# 🗺️ Plans Queue

> **Role:** The order in which plans are taken up. `aapp status` shows the plan board in this order; a queued plan that left `.plans/current/` is named there.
>
> **Written by verbs only.** `aapp plan queue <id> [ top | normal | low | before <id> ]` (a person's decision) places a plan at a level, Normal by default, or just before another queued plan; `aapp plan queue <id> remove` takes it off. Inside a level the order is the order of the lines. `aapp plan done` and `aapp plan abort` remove the line of the plan they archive.
>
> **Corrections.** The lines of `## 🔧 Corrections` are written by `aapp amend archived` and its follow-ups (`approve`, `refuse`, `withdraw`, the correction's landing): each points to an open correction of an archived plan. They carry no order and are no person's queueing.
>
> **Rule for Agents:** Never queue a plan yourself: the order is the person's call. Read it with `aapp plan list queue`.

---

## 📋 Queued
### 🔺 Top
### Normal
### Low

## 🔧 Corrections
