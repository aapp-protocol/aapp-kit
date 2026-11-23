# 🗺️ Plan P-211: Commit Grammar
* **Created:** 2026-11-23 | **Last Refined:** 2026-11-23
* **Target Issue / Milestone:** none
* **Plan ID:** P-211
* **Changelog:** Changed: aapp commit takes its message last, after its options; an amendment commit is aapp commit amendment <n> "<msg>"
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
`aapp commit` takes its message first (`aapp commit "<msg>" [agent …] [note "…"] [changelog "…"]`, `aapp commit "<msg>" amendment <n>`), against P-204 §2's grammar, while `amend` and `adopt` already lead with their word.

**Goal:** the message comes last, after every option, read through P-156's argument reader.

---

## 2. Technical Blueprint

### 2.1 Command forms
| Today | After |
| :--- | :--- |
| `commit "<msg>" [agent <A>] [vendor <V>] [model <M>] [note "<text>"] [changelog "<text>"]` | `commit [agent <A>] [vendor <V>] [model <M>] [note "<text>"] [changelog "<text>"] "<msg>"` |
| `commit "<msg>" amendment <n>` | `commit amendment <n> "<msg>"` |

`commit amend ["<msg>"]` and `commit adopt <sha>…` stay.

### 2.2 Who names the form
Every hint that names an amendment or fix commit follows: the mini plan's retry hint (`AAPP::MiniPlan`, R and C keys, P-208), the amend verb's messages (P-205), the pre-commit hook's reminders, the issue and pickup commit hints, the skills and the seeds. P-205 and P-208 land before this plan with today's form; this plan changes them.

### 2.3 Arguments
`AAPP::Util::args_read` (P-156): unknown tokens and a message not last are refused before any write.

### 🔄 Migration & Compatibility Strategy
- **Compatibility Mode**: `Clean Break`.
- **Fallback Inventory**: `None (Clean Break)`: the leading message leaves the kit.

---

## 🔨 3. Implementation Steps & Execution Checklist

### Phase 1: The command
- [ ] Task 1.1: `lib/AAPP/Runner/Commit.pm` reads its options, then the message last.

### Phase 2: Every hint
- [ ] Task 2.1: The hints and messages of §2.2; contract `lib/docs/verbs/commit.md`; `CHEATSHEET.md`.

### Phase 3: Verification
- [ ] Task 3.1: Test inventory at refine (`aapp tdd`), against the test files as the members before it leave them; full suite (`aapp test strict quiet`).
- [ ] Task 3.2: Nothing in `ARCHITECTURE.md` or `.agents/CODEMAP.md`: P-204's `## Architecture & Codemap` holds the changes.
- [ ] Task 3.3: Log every finding outside the Target Files as an issue (`aapp issue log`).


### Phase 4: User documentation
- [ ] Task 4.1: The user pages this plan's change touches, in its own Target Files (P-204 §2): `docs/reference/02-cli-commands-and-verbs.md`, `docs/reference/05-ai-attribution-and-notes.md`, `docs/reference/13-planning-health-engine.md`, `docs/reference/16-group-amendments.md`, `docs/recipes/getting-started/solo-developer-workflow.md`, `docs/recipes/troubleshooting/worktree-collision-recovery.md`, `docs/recipes/workflows/emergency-hotfixes.md`, `docs/recipes/workflows/multi-agent-worktrees.md`, `docs/recipes/workflows/tdd-failure-assertions.md`, `README.md`, `MANUAL.md`; each re-checked against the code at refine.
---

## 💥 4. Blast Radius & System Boundaries

### 📂 Target Files (Modifications & Additions)
> **Rule for Execution Agent:** You are strictly forbidden from modifying any files outside of this explicit list without prior human approval.
>
> **Authoring rule:** the **first** `backticked path` on a line is the target. Everything after it is prose.
- [ ] `lib/AAPP/Runner/Commit.pm` -> Message last.
- [ ] `lib/AAPP/MiniPlan.pm` -> Retry hint.
- [ ] `lib/AAPP/Runner/Amend.pm` -> Messages naming the amendment commit.
- [ ] `lib/AAPP/Hooks/PreCommit.pm` -> Reminders naming `aapp commit`.
- [ ] `lib/AAPP/Runner/Issue/Commit.pm` -> Hint.
- [ ] `lib/AAPP/Runner/Pickup/Commit.pm` -> Hint.
- [ ] `lib/docs/verbs/commit.md` -> The forms.
- [ ] `lib/docs/verbs/issue.md` -> The fix commit form.
- [ ] `lib/docs/verbs/plan.md` -> The amendment commit form.
- [ ] `lib/docs/verbs/amend.md` -> The amendment commit form.
- [ ] `t/verb/commit.t` -> The forms.
- [ ] `CHEATSHEET.md` -> The forms.
- [ ] `templates/seeds/AGENTS.md` -> Commit commands.
- [ ] `templates/seeds/issues.md` -> The fix commit form.
- [ ] `templates/checklists/execution-invariants.md` -> Commit form.
- [ ] `templates/skills/aapp-fix/SKILL.md` -> Commit form.
- [ ] `templates/skills/aapp-pause/SKILL.md` -> Commit form.
- [ ] `docs/reference/02-cli-commands-and-verbs.md` -> `aapp commit` forms.
- [ ] `docs/reference/05-ai-attribution-and-notes.md` -> Attribution tokens before the message.
- [ ] `docs/reference/13-planning-health-engine.md` -> Hints naming `aapp commit`.
- [ ] `docs/reference/16-group-amendments.md` -> `aapp commit amendment <n> "<msg>"`.
- [ ] `docs/recipes/getting-started/solo-developer-workflow.md` -> `aapp commit`.
- [ ] `docs/recipes/troubleshooting/worktree-collision-recovery.md` -> `aapp commit`.
- [ ] `docs/recipes/workflows/emergency-hotfixes.md` -> The fix commit.
- [ ] `docs/recipes/workflows/multi-agent-worktrees.md` -> `aapp commit`.
- [ ] `docs/recipes/workflows/tdd-failure-assertions.md` -> `aapp commit`.
- [ ] `README.md` -> `aapp commit` in the quick start.
- [ ] `MANUAL.md` -> `aapp commit`.

### 🛑 Out of Bounds (Do Not Touch)
- [ ] `lib/AAPP/Hooks/WriteGuard.pm` -> Unchanged.

---

## ❓ 5. Open Questions (Optional / Gate)
*(None — design is fully specified)*

---

## 📦 6. Change Log & Refinement History
* **2026-11-23:** The user documentation its change touches is this plan's own work: the pages join the Target Files, with a task (P-204 §2).
* **2026-11-23:** Cut from P-156 (Argument Order) for group P-204; command forms agreed in chat; the test inventory follows at refine, once the members before it have landed.
