# 🗺️ Plan P-211: Commit Grammar
* **Created:** 2026-11-23 | **Last Refined:** 2026-11-24
* **Target Issue / Milestone:** none
* **Plan ID:** P-211
* **Changelog:** Changed: aapp commit takes its message last, after its options; an amendment commit is aapp commit amendment <n> "<msg>"; amend takes msg "<msg>"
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
`aapp commit` takes its message first (`aapp commit "<msg>" [agent …] [note "…"] [changelog "…"]`, `aapp commit "<msg>" amendment <n>`), and `aapp commit amend ["<msg>"]` takes an optional bare text. Both go against P-204 §2.

**Goal:** every `aapp commit` form follows P-204 §2: the message last, an optional message as a keyword value. Each form declares its spec, reads through `AAPP::Util::args_read` and returns its result to the renderer (P-156).

---

## 2. Technical Blueprint

### 2.1 Command forms
In the help notation of P-204 §2.

| Today | After |
| :--- | :--- |
| `commit "<msg>" [agent <A> vendor <V> model <M>] [note "<text>"] [changelog "<text>"]` | `commit [ agent <A> vendor <V> model <M> ] [ note "<text>" ] [ changelog "<text>" ] "<msg>"` |
| `commit "<msg>" amendment <n>` | `commit amendment <n> [ agent <A> vendor <V> model <M> ] "<msg>"` |
| `commit amend ["<msg>"]` | `commit amend [ msg "<msg>" ]` |
| `commit adopt <sha>…` | `commit adopt <sha> [ <sha> ]...` |

- `agent`, `vendor` and `model` are keywords that come together: the spec requires all three when one is given.
- `amend` without `msg` keeps the message of the commit it amends.

### 2.2 Who names the form
Every hint that names an amendment or fix commit follows:
- the mini plan's retry hint (`AAPP::MiniPlan`, R and C keys, P-208);
- the amend verb's messages (P-205);
- the pre-commit hook's reminders;
- the issue and pickup commit hints.

P-205 and P-208 land before this plan with today's form; this plan changes them. The seeds, skills and checklists that name commit forms are the final member's (P-204 §2).

### 2.3 The result
Each form returns `{ rc, message, data, notices }`: `data` holds the commit's hash, its branch and the plan it recorded in (none for `adopt` of a commit outside a plan). `docs/reference/08-output-json.md` gains the document.

### 🔄 Migration & Compatibility Strategy
- **Compatibility Mode**: `Clean Break`.
- **Fallback Inventory**: `None (Clean Break)`: the leading message and the bare `amend` message leave the kit.

---

## 🔨 3. Implementation Steps & Execution Checklist
Order: step 7 of P-204, beside the setup and hooks member, after P-208 (the C mini plan's hint) and P-210 (the fix commit hints). The tests already in `t/verb/commit.t` for each form (`lib/docs/verbs/commit.md`) are listed at refine with `aapp tdd`, against the test files the members before it leave; the new and changed tests are named here.

### Phase 1: The forms, one task each
- [ ] Task 1.1: `aapp commit`, the message last. Tests:
  - `t/verb/commit.t::test_commit_message_last` -> options in any order before the message; a message before an option is refused before any write
  - `t/verb/commit.t::test_commit_attribution_keywords_together` -> `agent` without `vendor` and `model` is refused
- [ ] Task 1.2: `aapp commit amendment <n>`. Test: `t/verb/commit.t::test_amendment_number_then_message` -> `amendment <n>` before the message; a message before it is refused.
- [ ] Task 1.3: `aapp commit amend`. Tests:
  - `t/verb/commit.t::test_amend_keeps_message` -> without `msg` the amended commit keeps its message
  - `t/verb/commit.t::test_amend_msg_keyword` -> `msg "<msg>"` replaces it; a bare text is refused
- [ ] Task 1.4: `aapp commit adopt`. Test: `t/verb/commit.t::test_adopt_one_or_more` -> one hash and several hashes are recorded; none is refused.

### Phase 2: Every hint
- [ ] Task 2.1: The hints and messages of §2.2. Test: `t/verb/commit.t::test_hints_name_message_last` -> the mini plan's retry hint and the pre-commit reminders name `aapp commit amendment <n> "<msg>"`.
- [ ] Task 2.2: The final member of P-204 gets the clean-up task for the shared texts that name commit forms: `templates/seeds/AGENTS.md`, `templates/seeds/issues.md`, `templates/checklists/execution-invariants.md`, `templates/skills/aapp-fix/SKILL.md`, `templates/skills/aapp-pause/SKILL.md`.

### Phase 3: Contracts and documentation
- [ ] Task 3.1: Contracts `lib/docs/verbs/commit.md`, `issue.md`, `plan.md`, `amend.md`, each form in the help notation; `CHEATSHEET.md`.
- [ ] Task 3.2: The user pages this plan's change touches (P-204 §2): `docs/reference/02-cli-commands-and-verbs.md`, `docs/reference/05-ai-attribution-and-notes.md`, `docs/reference/08-output-json.md`, `docs/reference/13-planning-health-engine.md`, `docs/reference/16-group-amendments.md`, `docs/recipes/getting-started/solo-developer-workflow.md`, `docs/recipes/troubleshooting/worktree-collision-recovery.md`, `docs/recipes/workflows/emergency-hotfixes.md`, `docs/recipes/workflows/multi-agent-worktrees.md`, `docs/recipes/workflows/tdd-failure-assertions.md`, `README.md`, `MANUAL.md`; each re-checked against the code at refine.
- [ ] Task 3.3: Nothing in `ARCHITECTURE.md` or `.agents/CODEMAP.md`: P-204's `## Architecture & Codemap` holds the changes.

### Phase 4: Verification
- [ ] Task 4.1: Full suite (`aapp test strict quiet`); log every finding outside the Target Files as an issue (`aapp issue log`).

---

## 💥 4. Blast Radius & System Boundaries

### 📂 Target Files (Modifications & Additions)
> **Rule for Execution Agent:** You are strictly forbidden from modifying any files outside of this explicit list without prior human approval.
>
> **Authoring rule:** the **first** `backticked path` on a line is the target. Everything after it is prose.
- [ ] `lib/AAPP/Runner/Commit.pm` -> Spec, message last, `msg`, result.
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
- [ ] `docs/reference/02-cli-commands-and-verbs.md` -> `aapp commit` forms.
- [ ] `docs/reference/05-ai-attribution-and-notes.md` -> Attribution keywords before the message.
- [ ] `docs/reference/08-output-json.md` -> The commit document.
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
- [ ] `templates/` -> The shared texts are the final member's (Task 2.2).

---

## ❓ 5. Open Questions (Optional / Gate)
*(None — design is fully specified)*

---

## 📦 6. Change Log & Refinement History
* **2026-11-24:** Aligned with P-204 §2: one task per form (`commit`, `amendment`, `amend`, `adopt`) through `args_read` and the result renderer; `amend [ msg "<msg>" ]`; the help notation; the shared texts go to the final member.
* **2026-11-23:** The user documentation its change touches is this plan's own work: the pages join the Target Files, with a task (P-204 §2).
* **2026-11-23:** Cut from P-156 (Argument Order) for group P-204; command forms agreed in chat; the test inventory follows at refine, once the members before it have landed.
