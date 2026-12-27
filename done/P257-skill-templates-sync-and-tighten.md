# 🗺️ Plan P-257: Skill Templates Sync And Tighten
* **Created:** 2026-12-27
* **Last Refined:** 2026-12-27
* **Target Issue:** none
* **Plan ID:** P-257
* **Changelog:** Changed: sync skill and plan templates and hook registry header with current CLI contracts and tighten ambiguous agent instructions
* **Commit Mode:** microcommits
* **Changelog Mode:** plan
* **Status:** ✅ Done
* **Also Closes:** #344
* **Base:** `5ee923ff` (develop)
* **Worktree:** .workspace/P257 (plan/P257-skill-templates-sync-and-tighten)
* **Commits:** `2dd845e5`
<!-- AAPP-PROTOCOL:START v0.9.0 -->
<!-- AAPP-PROTOCOL:END -->

---

## 1. Context & Architectural Goal
Several skill templates under `templates/skills/` have drifted from the current Perl CLI contracts (`lib/AAPP/Runner/*.pm`) and contain loose wording that leaves room for autonomous agent misinterpretation (such as optional-looking required arguments, unguarded release flags, or unclear HITL stop boundaries). In addition, `templates/skills/aapp-hooks/registry.tsv` omits recently shipped events such as `on-pickup`, `pre-release`, and `post-release`.

This plan brings all drifted skill templates, the hook registry template, and the plan templates' Open Questions wording back into exact parity with the current kit, tightens ambiguous instructions into explicit fail-closed rules, and adds regression checks in `t/core/install.t`.

---

## 2. Technical Blueprint

### 2.1 CLI Contract Parity & Wording Tightening (`templates/skills/*/SKILL.md`)
Update the following ten template files (leaving `aapp`, `aapp-review`, and `plan` unchanged as they already match the kit):

1. `templates/skills/aapp-pause/SKILL.md`:
   - Update frontmatter `argument-hint` from `"[status | resume | [shared] <reason>]"` to `"[hold [shared] [reason \"<text>\"] | status | resume]"`.
   - Fix typo `quarantees` → `quarantines`.
   - Add an explicit **Fail Closed** rule: run `aapp pause ...` directly; never create `.plans/PAUSED.md`, run `git stash`, or edit pause buffers by hand; stop and report any non-zero diagnostic verbatim.

2. `templates/skills/aapp-freeze/SKILL.md`:
   - Update frontmatter `argument-hint` to `"<plan-id or plan-name>"`.
   - Replace `aapp freeze [target]` and the false claim that omitting `<target>` prompts or selects candidates (`Freeze.pm` enforces `count => 'one'`). Use `aapp freeze <id>` and state: if invoked without an ID, list incubator plans with `aapp plan list` and ask the user which plan to freeze; never guess or pick one automatically.
   - Tighten Step 0: if `.plans/pickup/scratch/<plan-id>.md` holds unresolved findings or missing targets, stop and update the plan with `aapp plan commit <plan-id> "<what changed>"` before freezing, because `start` overwrites the file.
   - Tighten the **Unresolved Open Questions** diagnostic: when the user answers a question, mark it `[x]` with the decision taken (never delete answered questions from §5).

3. `templates/skills/aapp-start/SKILL.md`:
   - Update frontmatter `argument-hint` to `"<plan-id or plan-name>"`.
   - Replace `aapp start [target]` and the false claim that omitting `<target>` auto-activates or prompts (`Start.pm` enforces `count => 'one'`). Use `aapp start <id>` and state: if invoked without an ID, list frozen plans with `aapp plan list` and ask the user which plan to start; never guess or pick one automatically.
   - Remove the legacy `🔷 Ready for Execution` parenthetical on line 28; `Freeze.pm` writes `🔷 Frozen`.

4. `templates/skills/aapp-release/SKILL.md`:
   - Keep `context: fork` in frontmatter (asserted by `t/core/install.t`).
   - Replace the retired bash function name `_release_rollback()` with plain behavior: atomic rollback restores branch refs on any Phase B failure.
   - Replace the stale footer link to `.plans/current/P38-milestone-release-bundling-and-tag-ledgers.md` with `.agents/AGENTS.md`.
   - Add an explicit **HITL & Fail-Closed Guard**: never pass `yes`, `push`, `unverified`, `no-archive`, or `no-changelog` unless the user explicitly requested that exact token; default to `aapp release <version-or-bump> check` (read-only simulation) when previewing or when confirmation is not explicit; on non-zero exit, stop and report the diagnostic without manually tagging, merging, or editing `CHANGELOG.md`.

5. `templates/skills/aapp-plan/SKILL.md`:
   - In Scenario A, cover all live statuses explicitly: `🟣 Under Review` / `📝 Refining` (resolve open questions, then `/aapp-freeze <id>`), `🔷 Frozen` (`/aapp-start <id>`), `⚡ In Development` (report progress and boundaries), and `🏁 Implemented` (ready for `/aapp-done <id>`). Remove the `aapp freeze-start <id>` shortcut suggestion from agent advice so agents do not chain freeze and start.
   - In Scenario B Step 2, explicitly state: never fold new work into a plan already `⚡ In Development` or `🏁 Implemented`; draft a separate plan instead.
   - In Scenario B Step 3, note `aapp draft <slug> issue <num>` when promoting an issue.

6. `templates/skills/aapp-digest/SKILL.md`:
   - Replace legacy `ISSUE-74` / `ISSUE-004` examples with `#74` / `#4`.
   - In Step 2 (Issue Lane — small fix): make explicit that the agent stops after `aapp issue log` and does **not** queue the issue or start `/aapp-fix` in the same turn.
   - In Step 3 (NEW vs AMEND): explicitly forbid amending a plan already `⚡ In Development` or `🏁 Implemented`.
   - In Step 5: clarify that the digested entry is removed from `pickup.md` only after the plan is drafted and committed, leaving all other entries untouched.

7. `templates/skills/aapp-done/SKILL.md`:
   - Update frontmatter `argument-hint` to `"<plan-id or plan-name>"`.
   - Tighten the **Unticked TDD Assertions** diagnostic instruction: run the declared tests first; only if they pass, tick the boxes and commit with `aapp plan commit <id> "tick verified TDD assertions"` before retrying `aapp done`.

8. `templates/skills/aapp-fix/SKILL.md`:
   - In Step 2, state explicitly: run the project's tests inside `.workspace/fix-<num>` before running `aapp commit changelog ...`.

9. `templates/skills/aapp-status/SKILL.md`:
   - Tighten the closing Next Action sentence so it does not always recommend `/aapp-digest <idea>` when an active plan, implemented plan, or queued blocker takes precedence; direct the agent to state the actual next action in a few lines and wait for user direction.

10. `templates/skills/aapp-tdd/SKILL.md`:
    - Update frontmatter `argument-hint` to `"<plan-id or slug>"`.
    - Add an explicit **HITL Yield** rule to Step 3: stop after committing the enumerated failure tests and yield to the user; do not invoke `aapp freeze` or `aapp start` in the same turn.

### 2.2 Hook Registry Template (`templates/skills/aapp-hooks/registry.tsv`)
- Add `on-pickup`, `pre-release`, and `post-release` to the header event overview, and add a pointer line (`Run 'aapp hooks events' for the full catalog.`) so the template header stays accurate without duplicating every observer event.

### 2.3 Plan Templates Open Questions Preservation (`templates/documents/plan-template.md`, `templates/documents/group-template.md`)
- Replace the ambiguous §5 guidance in `templates/documents/plan-template.md` (and add matching guidance to `templates/documents/group-template.md`) so agents never clear answered questions:
  - Clarify that `*(None — design is fully specified)*` is only for plans that have no open questions at draft time, and agents must not invent already-decided questions or answer them themselves.
  - Explicitly require: once the developer answers a question, **do NOT delete it** — check it off (`* [x] **Question N:** ... — **Decision:** <decision taken>`) so the decision trail remains in the plan.

### 2.4 Regression Checks (`t/core/install.t`)
- Extend `test_skill_frontmatter` / `test_skill_sync_and_pruning` / `test_template_shapes` in `t/core/install.t` to assert:
  - `aapp-pause/SKILL.md` frontmatter `argument-hint` uses `hold`.
  - `aapp-freeze/SKILL.md` and `aapp-start/SKILL.md` require `<id>` (no `[target]` optional syntax).
  - `aapp-release/SKILL.md` references `.agents/AGENTS.md` (not `.plans/current/P38-`) and includes the `check`-default / explicit-token safety guard.
  - `templates/documents/plan-template.md` instructs marking answered questions `[x]` with the decision and forbids deleting them.

### 🔄 Migration & Compatibility Strategy
- **Compatibility Mode**: `Clean Break` (Default)
- **Fallback Inventory**: `None (Clean Break)`

---

## 🔨 3. Implementation Steps & Execution Checklist

### Phase 1: Update Skill Templates & Hook Registry Header
- [x] Task 1.1: Update `templates/skills/aapp-pause/SKILL.md` (`argument-hint`, typo fix, Fail Closed rule).
- [x] Task 1.2: Update `templates/skills/aapp-freeze/SKILL.md` and `templates/skills/aapp-start/SKILL.md` (mandatory `<id>`, missing-ID prompt rule, Step 0 tightening, remove legacy status text).
- [x] Task 1.3: Update `templates/skills/aapp-release/SKILL.md` (remove `_release_rollback()` and stale `P38` footer, add HITL/fail-closed guard, preserve `context: fork`).
- [x] Task 1.4: Update `templates/skills/aapp-plan/SKILL.md` and `templates/skills/aapp-digest/SKILL.md` (all live statuses, forbid amending in-development/implemented plans, replace `ISSUE-004` with `#<num>`, stop after logging small issues).
- [x] Task 1.5: Update `templates/skills/aapp-done/SKILL.md`, `templates/skills/aapp-fix/SKILL.md`, `templates/skills/aapp-status/SKILL.md`, and `templates/skills/aapp-tdd/SKILL.md` (argument hints, test-before-tick/commit rules, next-action clarity, TDD HITL yield).
- [x] Task 1.6: Update `templates/skills/aapp-hooks/registry.tsv` (add `on-pickup`, `pre-release`, `post-release` and pointer to `aapp hooks events`).
- [x] Task 1.7: Update `## ❓ 5. Open Questions` guidance in `templates/documents/plan-template.md` and `templates/documents/group-template.md` to forbid deleting answered questions and require `[x]` + recorded decision.

### Phase 2: Regression Tests & Verification
- [x] Task 2.1: Add frontmatter and contract assertions in `t/core/install.t`.
- [x] Task 2.2: Run `aapp test core install` and `aapp test core verb_contracts` and `aapp test core template_sync` and confirm all pass.
- [x] Task 2.3: Verify `CHANGELOG.md` entry is populated on commit and log any finding outside Target Files via `aapp issue log`.

---

## 💥 4. Blast Radius & System Boundaries

### 📂 Target Files (Modifications & Additions)
> **Rule for Execution Agent:** You are strictly forbidden from modifying any files outside of this explicit list without prior human approval.
- [ ] `templates/skills/aapp-pause/SKILL.md` -> Update `argument-hint`, fix typo, add Fail Closed rule.
- [ ] `templates/skills/aapp-freeze/SKILL.md` -> Require `<id>`, tighten Step 0 and missing-ID handling.
- [ ] `templates/skills/aapp-start/SKILL.md` -> Require `<id>`, tighten missing-ID handling, drop legacy status label.
- [ ] `templates/skills/aapp-release/SKILL.md` -> Fix footer and rollback wording, add HITL/fail-closed guard.
- [ ] `templates/skills/aapp-plan/SKILL.md` -> Cover all live statuses, forbid amending active plans, drop agent `freeze-start` shortcut.
- [ ] `templates/skills/aapp-digest/SKILL.md` -> Update issue ID examples, clarify issue-lane stop and amend boundaries.
- [ ] `templates/skills/aapp-done/SKILL.md` -> Tighten `argument-hint` and TDD test-before-tick instruction.
- [ ] `templates/skills/aapp-fix/SKILL.md` -> Require running tests before committing inside fix worktree.
- [ ] `templates/skills/aapp-status/SKILL.md` -> Tighten next-action guidance after verbatim briefing.
- [ ] `templates/skills/aapp-tdd/SKILL.md` -> Tighten `argument-hint` and add post-TDD HITL yield rule.
- [ ] `templates/skills/aapp-hooks/registry.tsv` -> Add missing events (`on-pickup`, `pre-release`, `post-release`) and `aapp hooks events` pointer.
- [ ] `templates/documents/plan-template.md` -> Tighten §5 Open Questions wording so answered questions are marked `[x]` with the decision taken and never deleted.
- [ ] `templates/documents/group-template.md` -> Add matching §5 Open Questions preservation wording.
- [ ] `t/core/install.t` -> Add assertions for tightened skill frontmatter, CLI contract parity, and plan-template §5 wording.
- [x] `templates/seeds/AGENTS.md` -> R1 (by P-257)
- [x] `docs/reference/01-lifecycle-state-machine.md` -> R2 (by P-257)

### 🛑 Out of Bounds (Do Not Touch)
- [ ] `.agents/skills/` -> Guard Section 2 self-protected; synced via `aapp init` after template changes land.
- [ ] `lib/AAPP/` -> No CLI runtime changes; skills are being brought into parity with existing runners.

### Amendments
- **R1** 2026-12-27 · P-257 · `templates/seeds/AGENTS.md` · #344: the seed names the status '🔷 Ready for Execution'; the code knows only '🔷 Frozen' — closed · landed `2dd845e5`
- **R2** 2026-12-27 · P-257 · `docs/reference/01-lifecycle-state-machine.md` · #344: the lifecycle reference names '🔷 Ready for Execution' and calls Frozen its alias; the code knows only '🔷 Frozen' — closed · landed `2dd845e5`

---

## ❓ 5. Open Questions (Optional / Gate)
*(None — design is fully specified)*

---

## 📦 6. Change Log & Refinement History
* **2026-12-27:** Plan implementation completed and archived to done/.
* **2026-12-27:** Plan frozen and activated into ⚡ In Development via freeze-start.
* **2026-12-27:** Plan initialized via `aapp draft skill-templates-sync-and-tighten`.
* **2026-12-27:** Authored blueprint covering all 10 drifted/ambiguous skill templates, `registry.tsv`, and `t/core/install.t` regression checks.
* **2026-12-27:** Added `templates/documents/plan-template.md` and `templates/documents/group-template.md` §5 Open Questions preservation wording (mark answered `[x]` with decision; never delete).
* **2026-12-27:** Implemented all §3 tasks in `.workspace/P257` (`8aa0f14b`); all 796 tests in 63 `core` files passed (including `core/install` 43/43, `core/template_sync` 15/15, `core/verb_contracts` 13/13).

## 🔍 7. Implementation Review
- **F1** 2026-12-27 · Lorand Veres · `templates/documents/plan-template.md` · The §5 example '* [x] **Question 1:** [Original question] — **Decision:** [decision taken]' is a real list line: aapp draft copies it into every new plan as a fake answered question; freeze passes it (it checks only open [ ] lines) and the new 'never delete answered questions' rule tells agents to keep it. Move the [x] form into the italic guidance text; same in group-template.md. — done
- **F2** 2026-12-27 · Lorand Veres · `templates/skills/aapp-hooks/registry.tsv` · The new header line calls on-pickup an 'In-transaction action delegate'; AAPP::Hook runs it in notify mode by default (it brings ideas into pickup.md before a pickup commit or list; a failure puts the file back, never vetoes). Word it as Hook.pm's catalog does. — done

## 🧩 8. Review Fixes
- [x] F1: Move [x] example into italic guidance in plan-template.md and group-template.md
- [x] F2: Reword on-pickup in registry.tsv to match Hook.pm catalog

