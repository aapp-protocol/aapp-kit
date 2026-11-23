# 🗺️ Plan P-213: Pickup Grammar
* **Created:** 2026-11-23 | **Last Refined:** 2026-11-23
* **Target Issue / Milestone:** none
* **Plan ID:** P-213
* **Changelog:** Changed: pickup add, edit and draft take the grammar: the file a keyword, title and description last; draft issue with sev and type keywords; pickup commit subjects name their event
* **Commit Mode:** microcommits
* **Changelog Mode:** plan
* **Status:** 🟣 Under Review
* **Base:** none
* **Group:** P-204
* **Commits:** none
<!-- AAPP-PROTOCOL:START v0.9.0 -->
<!-- AAPP-PROTOCOL:END -->

---

## 1. Context & Architectural Goal
`pickup add "<title>" "<file>" "<description>"` and `pickup edit "<key>" "<new title>" "<file>" "<description>"` hold the optional file between two texts; `pickup draft "<key>" issue <sev> <type>` takes positional severity and type where `issue log` will take keywords (P-210); pickup commits are subjected `plan(refine): pickup …`.

**Goal:** the pickup commands follow P-204 §2's grammar through P-156's argument reader, and their commits name their event.

---

## 2. Technical Blueprint

### 2.1 Command forms
| Today | After |
| :--- | :--- |
| `pickup add "<title>" "<file>" "<description>"` | `pickup add [file <path>] "<title>" "<description>"` |
| `pickup edit "<key>" "<new title>" "<file>" "<description>"` | `pickup edit <key> [file <path>] "<title>" "<description>"` |
| `pickup draft "<key>" [plan <slug> \| issue <sev> <type>]` | `pickup draft <key> [plan <slug> \| issue sev <sev> type <type>]` |

The file is optional, as today. The two trailing texts are title, then description. `list`, `categories`, `add stdin`, `delete` and `commit` stay.

### 2.2 Commit subjects
`pickup(add): …`, `pickup(edit): …`, `pickup(delete): …`, `pickup(commit): …` replace `plan(refine): pickup …` (P-156 §2.4's rule, `<noun>(<event>):`).

### 2.3 Arguments
`AAPP::Util::args_read` (P-156), with two trailing texts.

### 🔄 Migration & Compatibility Strategy
- **Compatibility Mode**: `Clean Break`.
- **Fallback Inventory**: `None (Clean Break)`: the positional file and the positional severity and type leave the kit.

---

## 🔨 3. Implementation Steps & Execution Checklist

### Phase 1: Commands and subjects
- [ ] Task 1.1: `add`, `edit`, `draft` (§2.1) through the reader.
- [ ] Task 1.2: The `pickup(<event>):` subjects (§2.2).

### Phase 2: Docs
- [ ] Task 2.1: Contract `lib/docs/verbs/pickup.md`; `CHEATSHEET.md`.

### Phase 3: Verification
- [ ] Task 3.1: Test inventory at refine (`aapp tdd`), against the test files as the members before it leave them; full suite (`aapp test strict quiet`).
- [ ] Task 3.2: Nothing in `ARCHITECTURE.md` or `.agents/CODEMAP.md`: P-204's `## Architecture & Codemap` holds the changes.
- [ ] Task 3.3: Log every finding outside the Target Files as an issue (`aapp issue log`).


### Phase 4: User documentation
- [ ] Task 4.1: The user pages this plan's change touches, in its own Target Files (P-204 §2): `docs/reference/02-cli-commands-and-verbs.md`; each re-checked against the code at refine.
---

## 💥 4. Blast Radius & System Boundaries

### 📂 Target Files (Modifications & Additions)
> **Rule for Execution Agent:** You are strictly forbidden from modifying any files outside of this explicit list without prior human approval.
>
> **Authoring rule:** the **first** `backticked path` on a line is the target. Everything after it is prose.
- [ ] `lib/AAPP/Runner/Pickup/Add.pm` -> Form, subject.
- [ ] `lib/AAPP/Runner/Pickup/Edit.pm` -> Form, subject.
- [ ] `lib/AAPP/Runner/Pickup/Draft.pm` -> `issue sev <sev> type <type>`.
- [ ] `lib/AAPP/Runner/Pickup/Delete.pm` -> Subject.
- [ ] `lib/AAPP/Runner/Pickup/Commit.pm` -> Subject.
- [ ] `lib/docs/verbs/pickup.md` -> The forms and subjects.
- [ ] `t/verb/pickup.t` -> The forms and subjects.
- [ ] `CHEATSHEET.md` -> The forms.
- [ ] `docs/reference/02-cli-commands-and-verbs.md` -> The pickup forms (none named today; the page gains them with the grammar).

### 🛑 Out of Bounds (Do Not Touch)
- [ ] `lib/AAPP/Hooks/WriteGuard.pm` -> Unchanged.

---

## ❓ 5. Open Questions (Optional / Gate)
*(None — design is fully specified)*

---

## 📦 6. Change Log & Refinement History
* **2026-11-23:** The user documentation its change touches is this plan's own work: the pages join the Target Files, with a task (P-204 §2).
* **2026-11-23:** Cut from P-156 (Argument Order) for group P-204; command forms agreed in chat; the test inventory follows at refine, once the members before it have landed.
