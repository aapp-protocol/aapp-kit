# 🗺️ Plan P-214: Plan Arguments
* **Created:** 2026-11-23 | **Last Refined:** 2026-11-23
* **Target Issue / Milestone:** none
* **Plan ID:** P-214
* **Changelog:** Changed: plan abort and restore take a bare reason last; plan closes names the plan first; review flag takes its finding last; plan block, unblock, rename and queue commits name their event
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
A few plan and review commands are off P-204 §2's grammar: `plan abort` and `plan restore` take a `reason "<text>"` keyword, `plan closes add|remove <id> <num>` puts the action before the plan, `review flag <id> "<finding>" [file <path>]` puts its text before a keyword. Their commits, and those of `block`, `unblock`, `rename` and `queue`, are subjected `plan(refine): …` or `roadmap: …`.

**Goal:** these commands follow the grammar through P-156's argument reader, and their commits name their event.

---

## 2. Technical Blueprint

### 2.1 Command forms
| Today | After |
| :--- | :--- |
| `plan abort <id> [reason "<text>"] [keep-branch] [force] [force-cleanup] [confirm]` | `plan abort <id> [keep-branch] [force] [force-cleanup] [confirm] ["<reason>"]` |
| `plan restore <id> [reason "<text>"]` | `plan restore <id> ["<reason>"]` |
| `plan closes add\|remove <id> <num>` | `plan closes <id> add\|remove <num>` |
| `review flag <id> "<finding>" [file <path>]` | `review flag <id> [file <path>] "<finding>"` |

`block`, `unblock`, `rename`, `queue`, `commit`, `tdd` and the other review words stay.

### 2.2 Commit subjects
| Command | Today | After |
| :--- | :--- | :--- |
| `plan block` / `unblock` | `plan(refine): <id> blocked on #<n>` / `unblocked from #<n>` | `plan(block): <id> on #<n>` / `plan(unblock): <id> from #<n>` |
| `plan rename` | `plan(refine): <id> renamed to <file>` | `plan(rename): <id> to <file>` |
| `plan queue` | `roadmap: queue <id>` / `roadmap: queue <id> removed` | `plan(queue): <id> …` / `plan(queue): <id> removed` |

`refine` stays the event of `plan commit`, `plan closes` and `plan tdd`.

### 2.3 Arguments
`AAPP::Util::args_read` (P-156).

### 🔄 Migration & Compatibility Strategy
- **Compatibility Mode**: `Clean Break`.
- **Fallback Inventory**: `None (Clean Break)`: the `reason` keyword, the leading `closes` action and the leading finding leave the kit.

---

## 🔨 3. Implementation Steps & Execution Checklist

### Phase 1: Commands and subjects
- [ ] Task 1.1: `abort`, `restore`, `closes`, `review flag` (§2.1) through the reader.
- [ ] Task 1.2: The `plan(block|unblock|rename|queue):` subjects (§2.2).

### Phase 2: Docs
- [ ] Task 2.1: Contracts `lib/docs/verbs/plan.md`, `review.md`; `CHEATSHEET.md`; the seed and the review skill; the lifecycle prefix table in `templates/seeds/AGENTS.md`.

### Phase 3: Verification
- [ ] Task 3.1: Test inventory at refine (`aapp tdd`), against the test files as the members before it leave them; full suite (`aapp test strict quiet`).
- [ ] Task 3.2: Nothing in `ARCHITECTURE.md` or `.agents/CODEMAP.md`: P-204's `## Architecture & Codemap` holds the changes.
- [ ] Task 3.3: Log every finding outside the Target Files as an issue (`aapp issue log`).


### Phase 4: User documentation
- [ ] Task 4.1: The user pages this plan's change touches, in its own Target Files (P-204 §2): `docs/reference/02-cli-commands-and-verbs.md`, `docs/reference/01-lifecycle-state-machine.md`, `docs/reference/03-configuration-matrix.md`, `docs/reference/07-issue-protocol.md`, `docs/reference/14-agent-skills-and-slash-commands.md`, `docs/reference/16-group-amendments.md`, `docs/recipes/troubleshooting/worktree-collision-recovery.md`, `MANUAL.md`; each re-checked against the code at refine.
---

## 💥 4. Blast Radius & System Boundaries

### 📂 Target Files (Modifications & Additions)
> **Rule for Execution Agent:** You are strictly forbidden from modifying any files outside of this explicit list without prior human approval.
>
> **Authoring rule:** the **first** `backticked path` on a line is the target. Everything after it is prose.
- [ ] `lib/AAPP/Runner/Plan/Abort.pm` -> Reason last.
- [ ] `lib/AAPP/Runner/Plan/Restore.pm` -> Reason last.
- [ ] `lib/AAPP/Runner/Plan/Closes.pm` -> Plan first.
- [ ] `lib/AAPP/Runner/Review/Flag.pm` -> Finding last.
- [ ] `lib/AAPP/Runner/Plan/Block.pm` -> Subject.
- [ ] `lib/AAPP/Runner/Plan/Unblock.pm` -> Subject.
- [ ] `lib/AAPP/Runner/Plan/Rename.pm` -> Subject.
- [ ] `lib/AAPP/Runner/Plan/Queue.pm` -> Subjects.
- [ ] `lib/docs/verbs/plan.md` -> The forms and subjects.
- [ ] `lib/docs/verbs/review.md` -> `flag` form.
- [ ] `t/verb/plan/abort.t` -> Reason last.
- [ ] `t/verb/plan_restore.t` -> Reason last.
- [ ] `t/verb/plan/closes.t` -> Plan first.
- [ ] `t/verb/review.t` -> `flag` form.
- [ ] `t/verb/plan/rename.t` -> Subject.
- [ ] `t/verb/plan/queue.t` -> Subjects.
- [ ] `t/verb/plan/block.t` -> Subjects.
- [ ] `CHEATSHEET.md` -> The forms.
- [ ] `templates/seeds/AGENTS.md` -> Commands and the lifecycle prefix table.
- [ ] `templates/skills/aapp-review/SKILL.md` -> `flag` form.
- [ ] `docs/reference/02-cli-commands-and-verbs.md` -> `plan abort`, `restore`, `closes`, `review flag` forms and the subjects.
- [ ] `docs/reference/01-lifecycle-state-machine.md` -> `plan abort` and `restore` forms.
- [ ] `docs/reference/03-configuration-matrix.md` -> Forms named beside the keys.
- [ ] `docs/reference/07-issue-protocol.md` -> `plan closes` form.
- [ ] `docs/reference/14-agent-skills-and-slash-commands.md` -> `aapp-review` skill.
- [ ] `docs/reference/16-group-amendments.md` -> `plan abort` of a member.
- [ ] `docs/recipes/troubleshooting/worktree-collision-recovery.md` -> `plan abort`.
- [ ] `MANUAL.md` -> The plan commands.

### 🛑 Out of Bounds (Do Not Touch)
- [ ] `lib/AAPP/Hooks/WriteGuard.pm` -> Unchanged.

---

## ❓ 5. Open Questions (Optional / Gate)
*(None — design is fully specified)*

---

## 📦 6. Change Log & Refinement History
* **2026-11-23:** The user documentation its change touches is this plan's own work: the pages join the Target Files, with a task (P-204 §2).
* **2026-11-23:** Cut from P-156 (Argument Order) for group P-204; command forms agreed in chat; the test inventory follows at refine, once the members before it have landed.
