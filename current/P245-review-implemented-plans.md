# 🗺️ Plan P-245: Review Implemented Plans
* **Created:** 2026-12-27
* **Last Refined:** 2026-12-27
* **Target Issue:** #334
* **Plan ID:** P-245
* **Changelog:** Changed: the review skill and docs cover reviewing an implemented plan
* **Commit Mode:** microcommits
* **Changelog Mode:** plan
* **Status:** ⚡ In Development
* **Base:** `3dad5b79` (develop)
* **Worktree:** .workspace/P245 (plan/P245-review-implemented-plans)
* **Commits:** `fb8cce97`, `56aa7d59`, `f84dd7d1`, `7703deee`, `79eceb94`, `744ed754`
<!-- AAPP-PROTOCOL:START v0.9.0 -->
<!-- AAPP-INVARIANTS v0.9.0 -->
> ### ⚡ Critical Execution Invariants (Read Before Writing Code)
> 1. **Blast Radius Lock**: You are strictly confined to the files listed under `### 📂 Target Files`. If write-guard refuses an edit, **do NOT bypass it** with shell scripts or sed — ask the user to add the file to Target Files first.
> 2. **Changelog Requirement**: Every commit touching source code **must** update `CHANGELOG.md` (or `.plans/CHANGELOG.md`). Run syntax checks and automated tests *before* updating the changelog.
> 3. **Attribution Trailer**: Respect configured repo attribution (`git config aapp.aiAttribution`: `none | lax | strict | notes`). When operating in `lax` or `strict` mode, AI commits must carry standard emailless semantic trailers (`AI-Agent:`, `AI-Vendor:`, `AI-Model:`). Synthetic emails are forbidden.
> 4. **Plan-Bound Commits**: Commit implementation with `aapp commit [ note "<text>" ] [ agent <Agent> vendor <Vendor> model <Model> ] "<msg>"` (or set `AAPP_AGENT_*`) so the plan records its commits. Never stage or commit the plan file yourself — the helper commits it alone. `aapp done` archives only recorded work.
> 5. **Mid-Execution Bugs**:
>    - *Non-blocking* (a bug, gap or stale text, including outside your Target Files): do not fix it; log it as an issue (`aapp issue log <sev> <type> file <path> [ file <path> ]... "<symptom>"`) and continue your plan.
>    - *Blocking and unrelated to this plan's change* (even in one of your own Target Files): run `aapp issue hotfix file <path> [ file <path> ]... "<symptom>"` (`plan` after `hotfix` when it clearly needs its own plan) and stop; it logs the issue, queues it and blocks this plan (in a single checkout it also stashes your uncommitted work in those files). The fix runs in the main checkout (`aapp issue fix next-blocker`).
>    - *Caused by this plan's change, or in code it must rewrite anyway*: that is plan work; fix it here.
> 6. **User Documentation Sync**: If your implementation introduces or alters user-facing behavior, CLI commands/options, configuration flags, or operational workflows, you **must** update documentation in accordance with the locations and conventions defined in `.agents/PROJECT.MD` (e.g. `MANUAL.md`, `README.md`, or `docs/`). End users and adopters must never be left guessing about new or changed system behavior. Documentation files and `.agents/PROJECT.MD` are always-allowed workspace invariants.
> 7. **Architecture & Codemap Sync**: If your implementation introduces new files, functions, CLI verbs, or alters architectural boundaries, you **must** update `ARCHITECTURE.md` and `.agents/CODEMAP.md` (or repo-root `CODEMAP.md`). Both files are always-allowed workspace invariants. A group member (`* **Group:**`) leaves both to its group plan's `## Architecture & Codemap` section, which the group's `done` applies.
> 8. **Fail-Closed Invariant**: Silent fallbacks (`|| true`, `|| pwd`, unchecked defaults, empty catch blocks) are strictly prohibited. Every operation must fail closed with a clear diagnostic unless a fallback is explicitly justified in code comments and registered under §2's Fallback Inventory.
> 9. **Execution Scratchpad (Optional Helper)**: Use `.plans/pickup/scratch/<plan-id>.md` as a shared working board when a task benefits from it—jotting notes, edge cases, or breaking a large §3 task into micro-tasks to resume across sessions or delegate to subagents (tick the §3 task only once its micro-tasks are verified). Check it when resuming if non-empty, and update its `Handoff State` before yielding. Out-of-scope findings still follow Invariant 5 at once, and anything that must last goes into the plan or a commit before done/abort removes the file; never cite the scratch file in a plan, a commit or the changelog.
> 10. **Project Rules**: Apply every rule in `.agents/PROJECT.MD` while implementing: its conventions, checks and documentation targets bind this plan as much as the invariants above.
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
- [ ] Task 1.1: `templates/skills/aapp-review/SKILL.md`: the `description:` line, Step 1 and Step 3 name 🏁 Implemented and the reopen/return switch.

### Phase 2: User documentation
- [ ] Task 2.1: `docs/reference/21-review-process.md`: the intro names both Statuses.
- [ ] Task 2.2: `docs/reference/14-agent-skills-and-slash-commands.md`: both `aapp-review` rows.
- [ ] Task 2.3: `docs/recipes/workflows/plan-and-code-review.md`: the Goal line, the Prerequisites line and the Part 3 step for an implemented plan.
- [ ] Task 2.4: `CHEATSHEET.md`: the `review flag` row signs into a ⚡ or 🏁 plan's §7.
- [ ] Task 2.5: `ARCHITECTURE.md`: the `Review.pm` line says signed findings and fixes in development or implemented.

### Phase 3: Verification
- [ ] Task 3.1: Check every command and message the docs quote against `aapp help review full` and `lib/docs/verbs/review.md`; run `./aapp test file template_sync verb_contracts doc_links`.
- [ ] Task 3.2: Log every finding outside the Target Files as an issue (`aapp issue log`).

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
* **2026-12-27:** Plan frozen and activated into ⚡ In Development via freeze-start.
* **2026-12-27:** Plan restored: Refining: CHEATSHEET.md and ARCHITECTURE.md join the targets
* **2026-12-27:** Plan aborted: Back to refining: two more targets before development
* **2026-12-27:** Plan frozen and activated into ⚡ In Development via freeze-start.
*Tracks how the plan evolved across sessions.*
* **2026-12-27:** Promoted from #334; blueprint, tasks and targets written.

