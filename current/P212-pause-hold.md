# 🗺️ Plan P-212: Pause Hold
* **Created:** 2026-11-23 | **Last Refined:** 2026-11-23
* **Target Issue / Milestone:** none
* **Plan ID:** P-212
* **Changelog:** Changed: aapp pause hold [shared] ["<reason>"] engages the brake; a bare reason no longer competes with status and resume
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
`aapp pause [shared] [<reason>…]` engages the brake with the words after its options as the reason, while `pause status` and `pause resume` are words of the same noun: a reason starting with `status` or `resume` cannot be given, and the reason is spread over several arguments.

**Goal:** engaging the brake is an action of its own, `hold`, with the reason as one trailing text.

---

## 2. Technical Blueprint

### 2.1 Command forms
| Today | After |
| :--- | :--- |
| `pause [shared] [<reason>…]` | `pause hold [shared] ["<reason>"]` |

`pause status` and `pause resume` stay. A bare `aapp pause` prints the usage and changes nothing, as `pause help` does.

### 2.2 Arguments
`AAPP::Util::args_read` (P-156): an unknown word after `pause` is refused, naming `hold`, `status` and `resume`.

### 🔄 Migration & Compatibility Strategy
- **Compatibility Mode**: `Clean Break`.
- **Fallback Inventory**: `None (Clean Break)`: `aapp pause <reason>` leaves the kit.

---

## 🔨 3. Implementation Steps & Execution Checklist

### Phase 1: The command
- [ ] Task 1.1: `hold` word (`lib/AAPP/Runner/Pause/Hold.pm`), the brake moved out of the bare noun; the bare noun prints the usage.

### Phase 2: Docs
- [ ] Task 2.1: Contract `lib/docs/verbs/pause.md`; `CHEATSHEET.md`; the skill and the seed.

### Phase 3: Verification
- [ ] Task 3.1: Test inventory at refine (`aapp tdd`), against the test files as the members before it leave them; full suite (`aapp test strict quiet`).
- [ ] Task 3.2: Nothing in `ARCHITECTURE.md` or `.agents/CODEMAP.md`: P-204's `## Architecture & Codemap` holds the changes.
- [ ] Task 3.3: Log every finding outside the Target Files as an issue (`aapp issue log`).

---

## 💥 4. Blast Radius & System Boundaries

### 📂 Target Files (Modifications & Additions)
> **Rule for Execution Agent:** You are strictly forbidden from modifying any files outside of this explicit list without prior human approval.
>
> **Authoring rule:** the **first** `backticked path` on a line is the target. Everything after it is prose.
- [ ] `NEW FILE` -> `lib/AAPP/Runner/Pause/Hold.pm` -> `pause hold`.
- [ ] `lib/AAPP/Runner/Pause.pm` -> Words; the bare noun prints the usage.
- [ ] `lib/AAPP/Pause.pm` -> Messages naming the command.
- [ ] `lib/docs/verbs/pause.md` -> The forms.
- [ ] `t/verb/pause.t` -> The forms.
- [ ] `CHEATSHEET.md` -> The forms.
- [ ] `templates/seeds/AGENTS.md` -> Pause commands.
- [ ] `templates/skills/aapp-pause/SKILL.md` -> Pause commands.

### 🛑 Out of Bounds (Do Not Touch)
- [ ] `lib/AAPP/Hooks/WriteGuard.pm` -> Unchanged.

---

## ❓ 5. Open Questions (Optional / Gate)
*(None — design is fully specified)*

---

## 📦 6. Change Log & Refinement History
* **2026-11-23:** Cut from P-156 (Argument Order) for group P-204; command forms agreed in chat; the test inventory follows at refine, once the members before it have landed.
