# 🗺️ Plan P-212: Pause Hold
* **Created:** 2026-11-23 | **Last Refined:** 2026-11-24
* **Target Issue / Milestone:** none
* **Plan ID:** P-212
* **Changelog:** Changed: aapp pause hold [ shared ] [ reason "<text>" ] engages the brake; pause status and resume answer through the result renderer
* **Commit Mode:** microcommits
* **Changelog Mode:** plan
* **Status:** ✅ Done
* **Base:** `e5ab17fb` (feature/cli-grammar-standardization)
* **Worktree:** .workspace/P212 (plan/P212-pause-hold)
* **Group:** P-204
* **Commits:** `e722637f`
<!-- AAPP-PROTOCOL:START v0.9.0 -->
<!-- AAPP-PROTOCOL:END -->

---

## 1. Context & Architectural Goal
`aapp pause [shared] [<reason>…]` engages the brake, taking the words after its options as the reason. `pause status` and `pause resume` are words of the same noun, so a reason starting with `status` or `resume` cannot be given, and the reason is spread over several arguments.

**Goal:** engaging the brake is an action of its own, `hold`, with an optional `reason "<text>"`. Each pause command declares its spec, reads through `AAPP::Util::args_read` and returns its result to the renderer (P-156).

---

## 2. Technical Blueprint

### 2.1 Command forms
In the help notation of P-204 §2.

| Today | After |
| :--- | :--- |
| `pause [shared] [<reason>…]` | `pause hold [ shared ] [ reason "<text>" ]` |
| `pause status` | `pause status` |
| `pause resume` | `pause resume` |

A bare `aapp pause` prints its help, as `aapp help pause` does, and changes nothing (P-156's dispatcher: a noun without a word prints its help).

### 2.2 The result
- `hold` returns the worktrees whose work it set aside and the reason.
- `status` returns the pause state: paused or not, shared or not, the reason, and the set-aside work.
- `resume` returns the drift and the work it put back.

`docs/reference/08-output-json.md` gains these documents.

### 🔄 Migration & Compatibility Strategy
- **Compatibility Mode**: `Clean Break`.
- **Fallback Inventory**: `None (Clean Break)`: `aapp pause <reason>` leaves the kit.

---

## 🔨 3. Implementation Steps & Execution Checklist
Order: step 5 of P-204, beside P-206. Every test that pauses the project with a bare reason is altered to `pause hold [ shared ] reason "<text>"`.

### 🧪 Required Tests (Failure & Boundary Assertions)
> Test assertions that must fail before implementation and pass upon completion. Format: `path::test_name -> asserts <condition>`

Task 1.1, `pause hold`:
- [x] `t/verb/pause.t::test_hold_engages_brake` -> `hold` sets the work aside and writes `PAUSED.md`; `shared` and `reason` are recorded
- [x] `t/verb/pause.t::test_hold_reason_keyword` -> a reason starting with `status` or `resume` is given whole; a bare text is refused
- [x] `t/verb/pause.t::test_bare_noun_prints_help` -> `aapp pause` alone prints `aapp help pause`'s text, exits 0 and changes nothing
- [x] `t/verb/pause.t::test_pause_sets_work_aside_in_every_worktree` -> altered, `pause hold reason "…"`; the same in `test_pause_when_paused_reports`, `test_pause_refused_during_merge`, `test_pause_shared_commits_marker` (`pause hold shared reason "…"`)
- [x] `t/core/pre-commit.t::test_pause_blocks_code_commits` -> altered, `pause hold reason "…"`; the same in `test_pause_inside_plans_worktree`, `test_pause_quarantines_every_worktree`, `test_resume_conflict_loses_nothing`
- [x] `t/core/write-guard.t::test_pause_blocks_code_writes` -> altered, `pause hold reason "away on vacation"`
- [x] `t/core/event_telemetry.t::test_pause_resume_events` -> altered, `pause hold reason "switching tasks"`; `post-pause` and its log event as before

Task 1.2, `pause status`:
- [x] `t/verb/pause.t::test_status_document` -> under `json`, one object with the pause state
- [x] `t/verb/pause.t::test_status_reports` -> altered: the project paused by `pause hold reason "db migration"`
- [x] `t/verb/pause.t::test_words_take_no_arguments` -> altered: `pause status extra` and `pause resume now` refused by their specs, each pointing to `aapp help pause`; the pause set by `pause hold`

Task 1.3, `pause resume`:
- [x] `t/verb/pause.t::test_resume_puts_work_back` -> altered: paused by `pause hold reason "brake"`; the same in `test_resume_names_drift`, `test_resume_conflict_stays_paused`

### Phase 1: The commands, one task each
- [x] Task 1.1: `pause hold` (`lib/AAPP/Runner/Pause/Hold.pm`), the brake moved out of the bare noun; `AAPP::Pause`'s usage and examples name `pause hold`. Tests: Required Tests, Task 1.1. Checked unchanged: `t/verb/help.t::test_help_after_verb_without_contract` (`aapp pause help` is `aapp help pause`, P-156).
- [x] Task 1.2: `pause status`. Tests: Required Tests, Task 1.2.
- [x] Task 1.3: `pause resume`. Tests: Required Tests, Task 1.3. Checked unchanged: `t/verb/pause.t::test_resume_when_active`, `t/verb/pause.t::test_resume_bad_snapshot_refused`; the hints naming `aapp pause status` and `aapp pause resume` (`Status.pm`, `WriteGuard.pm`, `PreCommit.pm`) keep their text.

### Phase 2: Contracts and documentation
- [x] Task 2.1: Contract `lib/docs/verbs/pause.md`, each form in the help notation; `CHEATSHEET.md`.
- [x] Task 2.2: The user pages this plan's change touches (P-204 §2): `docs/reference/02-cli-commands-and-verbs.md`, `docs/reference/01-lifecycle-state-machine.md`, `docs/reference/08-output-json.md`, `docs/reference/09-event-telemetry.md`, `docs/reference/13-planning-health-engine.md`, `docs/reference/14-agent-skills-and-slash-commands.md`, `docs/recipes/workflows/multi-agent-worktrees.md`, `README.md`, `MANUAL.md`; each re-checked against the code at refine.
- [x] Task 2.3: The final member of P-204 gets the clean-up task for the shared texts that name pause commands: `templates/seeds/AGENTS.md`, `templates/skills/aapp-pause/SKILL.md`.
- [x] Task 2.4: Nothing in `ARCHITECTURE.md` or `.agents/CODEMAP.md`: P-204's `## Architecture & Codemap` holds the changes.

### Phase 3: Verification
- [x] Task 3.1: Full suite (`aapp test strict quiet`); log every finding outside the Target Files as an issue (`aapp issue log`).

---

## 💥 4. Blast Radius & System Boundaries

### 📂 Target Files (Modifications & Additions)
> **Rule for Execution Agent:** You are strictly forbidden from modifying any files outside of this explicit list without prior human approval.
>
> **Authoring rule:** the **first** `backticked path` on a line is the target. Everything after it is prose.
- [ ] `NEW FILE` -> `lib/AAPP/Runner/Pause/Hold.pm` -> `pause hold`.
- [ ] `lib/AAPP/Runner/Pause.pm` -> The words; no brake in the bare noun.
- [ ] `lib/AAPP/Runner/Pause/Status.pm` -> Spec and result.
- [ ] `lib/AAPP/Runner/Pause/Resume.pm` -> Spec and result.
- [ ] `lib/AAPP/Pause.pm` -> Messages naming the command; values for the results.
- [ ] `lib/docs/verbs/pause.md` -> The forms.
- [ ] `t/verb/pause.t` -> The forms.
- [ ] `t/core/pre-commit.t` -> The pause tests use `pause hold`.
- [ ] `lib/docs/core/pre-commit.md` -> `test_pause_inside_plans_worktree`'s line names `pause hold shared`.
- [ ] `t/core/write-guard.t` -> The pause test uses `pause hold`.
- [ ] `t/core/event_telemetry.t` -> The pause event through `pause hold`.
- [ ] `CHEATSHEET.md` -> The forms.
- [ ] `docs/reference/02-cli-commands-and-verbs.md` -> `pause hold`.
- [ ] `docs/reference/01-lifecycle-state-machine.md` -> The brake engaged by `pause hold`.
- [ ] `docs/reference/08-output-json.md` -> The pause documents.
- [ ] `docs/reference/09-event-telemetry.md` -> The pause event's command.
- [ ] `docs/reference/13-planning-health-engine.md` -> Hints naming `aapp pause`.
- [ ] `docs/reference/14-agent-skills-and-slash-commands.md` -> `aapp-pause` skill.
- [ ] `docs/recipes/workflows/multi-agent-worktrees.md` -> `aapp pause hold`.
- [ ] `README.md` -> `aapp pause hold`.
- [ ] `MANUAL.md` -> `aapp pause hold`.

### 🧪 Required Test Files
> Test files that must prove this plan's failure cases. Frozen with the blast radius.
- `t/verb/pause.t`
- `t/core/pre-commit.t`
- `t/core/write-guard.t`
- `t/core/event_telemetry.t`

### 🛑 Out of Bounds (Do Not Touch)
- [ ] `lib/AAPP/Hooks/WriteGuard.pm` -> Unchanged.
- [ ] `templates/` -> The shared texts are the final member's (Task 2.3).

### Amendments
- **DEV-1** 2026-11-26 · `lib/AAPP/Pause.pm` · AAPP::Pause::help() leaves: help comes from the contract's first line (P-204 §2), no caller is left once hold reads through args_read

---

## ❓ 5. Open Questions (Optional / Gate)
*(None — design is fully specified)*

---

## 📦 6. Change Log & Refinement History
* **2026-11-26:** Plan implementation completed and archived to done/.
* **2026-11-26:** Plan frozen and activated into ⚡ In Development via freeze-start.
* **2026-11-25:** Test inventory: every test pausing with a bare reason altered to `pause hold` (`pause.t`, `pre-commit.t`, `write-guard.t`, `event_telemetry.t`, which join the targets); the tests kept green named per task.
* **2026-11-24:** A bare `aapp pause` prints its help (P-156's dispatcher).
* **2026-11-24:** Aligned with P-204 §2: `hold [ shared ] [ reason "<text>" ]`; `hold`, `status` and `resume` one task each, through `args_read` and the result renderer; a bare `pause` is the dispatcher's refusal; the shared texts go to the final member.
* **2026-11-23:** The user documentation its change touches is this plan's own work: the pages join the Target Files, with a task (P-204 §2).
* **2026-11-23:** Cut from P-156 (Argument Order) for group P-204; command forms agreed in chat; the test inventory follows at refine, once the members before it have landed.
