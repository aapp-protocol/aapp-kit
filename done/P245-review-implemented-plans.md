# 🗺️ Plan P-245: Review Implemented Plans
* **Created:** 2026-12-27
* **Last Refined:** 2026-12-27
* **Target Issue:** #334
* **Plan ID:** P-245
* **Changelog:** Changed: the review skill and docs cover reviewing an implemented plan
* **Commit Mode:** microcommits
* **Changelog Mode:** plan
* **Status:** ✅ Done
* **Base:** `3dad5b79` (develop)
* **Worktree:** .workspace/P245 (plan/P245-review-implemented-plans)
* **Commits:** `c18dc03a`
<!-- AAPP-PROTOCOL:START v0.9.0 -->
<!-- AAPP-PROTOCOL:END -->

---

## 1. Context & Architectural Goal
Since P-242 an implementation review takes a plan that is ⚡ In Development or 🏁 Implemented: a finding on an implemented plan sends it back ⚡ In Development in the same commit, and the last finding settled turns it 🏁 Implemented again. The verb, its contract and the reference pages 01 and 21 §2 say so. The review skill and the user-facing overviews still name ⚡ In Development only, and the skill's Status list has no branch for 🏁 Implemented (#334). This plan brings the skill, the reference overviews, the cheat sheet, ARCHITECTURE and the cookbook in line. Docs only; no code changes.

---

## 2. Technical Blueprint
- **Skill** (`templates/skills/aapp-review/SKILL.md`): the `description:` names both Statuses; Step 1 sends ⚡ In Development **or 🏁 Implemented** to the implementation review (Step 3); Step 3 adds one line: a finding on a 🏁 Implemented plan takes it back ⚡ In Development, and the last finding settled (`fix done` or `fix decline`) on a plan whose tasks are all ticked turns it 🏁 Implemented again; the message names the switch.
- **Reference 21** (`docs/reference/21-review-process.md`): the intro (line 8) names both Statuses for the implementation review, as its own status table already does.
- **Reference 14** (`docs/reference/14-agent-skills-and-slash-commands.md`): the `aapp-review` rows (skills table and slash-command table) say "in development or implemented".
- **Cookbook** (`docs/recipes/workflows/plan-and-code-review.md`): the Goal and Prerequisites lines name both Statuses; Part 3 gets one step, *Reviewing an implemented plan before done*: flag → the plan is back ⚡ In Development → the implementer fixes, `fix done` → 🏁 Implemented again → `aapp done`. One short example with the messages the commands print.
- **Cheat sheet** (`CHEATSHEET.md`): the `review flag` row names a ⚡ or 🏁 plan.
- **Architecture** (`ARCHITECTURE.md`): the `Review.pm` line names both Statuses.
- **Compatibility:** none needed; the behaviour shipped in P-242.

### 🔄 Migration & Compatibility Strategy
- **Compatibility Mode**: `Clean Break`
- **Fallback Inventory**: `None (Clean Break)`

---

## 🔨 3. Implementation Steps & Execution Checklist

### Phase 1: Skill
- [x] Task 1.1: `templates/skills/aapp-review/SKILL.md`: the `description:` line, Step 1 and Step 3 name 🏁 Implemented and the reopen/return switch.

### Phase 2: User documentation
- [x] Task 2.1: `docs/reference/21-review-process.md`: the intro names both Statuses.
- [x] Task 2.2: `docs/reference/14-agent-skills-and-slash-commands.md`: both `aapp-review` rows.
- [x] Task 2.3: `docs/recipes/workflows/plan-and-code-review.md`: the Goal line, the Prerequisites line and the Part 3 step for an implemented plan.
- [x] Task 2.4: `CHEATSHEET.md`: the `review flag` row signs into a ⚡ or 🏁 plan's §7.
- [x] Task 2.5: `ARCHITECTURE.md`: the `Review.pm` line says signed findings and fixes in development or implemented.

### Phase 3: Verification
- [x] Task 3.1: Check every command and message the docs quote against `aapp help review full` and `lib/docs/verbs/review.md`; run `./aapp test file template_sync verb_contracts doc_links`.
- [x] Task 3.2: Log every finding outside the Target Files as an issue (`aapp issue log`).

---

## 💥 4. Blast Radius & System Boundaries

### 📂 Target Files (Modifications & Additions)
> **Rule for Execution Agent:** You are strictly forbidden from modifying any files outside of this explicit list without prior human approval.
>
> **Authoring rule:** the **first** `backticked path` on a line is the target. Everything after it is prose — the pre-commit hook ignores it, so naming another file in a description does *not* grant access to it. To add a second file, give it its own line. (`NEW FILE` and similar markers are skipped, so the path after them is used.)
- [ ] `templates/skills/aapp-review/SKILL.md` -> Step 1 and Step 3 name 🏁 Implemented and the switch (Task 1.1).
- [ ] `docs/reference/21-review-process.md` -> intro names both Statuses (Task 2.1).
- [ ] `docs/reference/14-agent-skills-and-slash-commands.md` -> the `aapp-review` rows (Task 2.2).
- [ ] `docs/recipes/workflows/plan-and-code-review.md` -> Goal line, Prerequisites and the Part 3 step (Task 2.3).
- [ ] `CHEATSHEET.md` -> the `review flag` row (Task 2.4).
- [ ] `ARCHITECTURE.md` -> the `Review.pm` line (Task 2.5).

### 🛑 Out of Bounds (Do Not Touch)
- [ ] `lib/` -> the behaviour shipped in P-242; no code changes.

---

## ❓ 5. Open Questions (Optional / Gate)
*(None — design is fully specified)*

---

## 📦 6. Change Log & Refinement History
* **2026-12-27:** Plan implementation completed and archived to done/.
* **2026-12-27:** Plan frozen and activated into ⚡ In Development via freeze-start.
* **2026-12-27:** Plan restored: Refining: CHEATSHEET.md and ARCHITECTURE.md join the targets
* **2026-12-27:** Plan aborted: Back to refining: two more targets before development
* **2026-12-27:** Plan frozen and activated into ⚡ In Development via freeze-start.
*Tracks how the plan evolved across sessions.*
* **2026-12-27:** Promoted from #334; blueprint, tasks and targets written.

