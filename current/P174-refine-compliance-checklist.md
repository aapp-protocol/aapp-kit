# 🗺️ Plan P-174: Refine Compliance Checklist
* **Created:** 2026-11-19 | **Last Refined:** 2026-11-19
* **Target Issue / Milestone:** #[Issue ID or Milestone] *(`aapp draft <slug> issue <num>` writes the issue ID here and links this plan in the issue's `Target Plan / Fix` cell — the issue stays open until the fix ships)*
* **Plan ID:** P-174
* **Changelog:** Changed: Refine Compliance Checklist
* **Commit Mode:** microcommits
* **Changelog Mode:** plan
* **Status:** 🟣 Under Review
* **Base:** none
* **Group:** P-173
* **Commits:** none
<!-- AAPP-PROTOCOL:START v0.9.0 -->
<!-- DO NOT EDIT THIS BLOCK DIRECTLY - IT IS MANAGED BY AAPP INIT. PLACE CUSTOMIZATIONS OUTSIDE. -->
<!-- Status must be exactly ONE of: 🟣 Under Review | 📝 Refining | 🔷 Frozen | ⚡ In Development | 🟥 BLOCKED | ✅ Done
     The pre-commit hook and write-guard read this line. A 🔷 Frozen plan is an approved backlog
     specification. A ⚡ In Development plan enforces the locked blast radius during implementation.
     A plan whose Status says BLOCKED grants no commit rights at all. A ✅ Done plan is archived in
     .plans/done/ and records terminal completion in the archive ledger. -->

> ### ⚡ Critical Execution Invariants (Read Before Writing Code)
> 1. **Blast Radius Lock**: You are strictly confined to the files listed under `### 📂 Target Files`. If write-guard refuses an edit, **do NOT bypass it** with shell scripts or sed — ask the user to add the file to Target Files first.
> 2. **Changelog Requirement**: Every commit touching source code **must** update `CHANGELOG.md` (or `.plans/CHANGELOG.md`). Run syntax checks and automated tests *before* updating the changelog.
> 3. **Attribution Trailer**: Respect configured repo attribution (`git config aapp.aiAttribution`: `none | lax | strict | notes`). When operating in `lax` or `strict` mode, AI commits must carry standard emailless semantic trailers (`AI-Agent:`, `AI-Vendor:`, `AI-Model:`). Synthetic emails are forbidden.
> 4. **Plan-Bound Commits**: Commit implementation with `aapp commit "<msg>" [agent <Agent> vendor <Vendor> model <Model>] [note "<text>"]` (or set `AAPP_AGENT_*`) so the plan records its commits. Never stage or commit the plan file yourself — the helper commits it alone. `aapp done` archives only recorded work.
> 5. **Mid-Execution Bugs**:
>    - *Non-blocking* (a bug, gap or stale text, including outside your Target Files): do not fix it; log it as an issue (`aapp issue log <sev> <type> "<symptom>" file <path>…`) and continue your plan.
>    - *Blocking and unrelated to this plan's change* (even in one of your own Target Files): run `aapp issue hotfix "<text>" file <path>…` (add `plan` when it clearly needs its own plan) and stop; it logs the issue, queues it and blocks this plan (in a single checkout it also stashes your uncommitted work in those files). The fix runs in the main checkout (`aapp issue fix next-blocker`).
>    - *Caused by this plan's change, or in code it must rewrite anyway*: that is plan work; fix it here.
> 6. **User Documentation Sync**: If your implementation introduces or alters user-facing behavior, CLI commands/options, configuration flags, or operational workflows, you **must** update documentation in accordance with the locations and conventions defined in `.agents/PROJECT.MD` (e.g. `MANUAL.md`, `README.md`, or `docs/`). End users and adopters must never be left guessing about new or changed system behavior. Documentation files and `.agents/PROJECT.MD` are always-allowed workspace invariants.
> 7. **Architecture & Codemap Sync**: If your implementation introduces new files, functions, CLI verbs, or alters architectural boundaries, you **must** update `ARCHITECTURE.md` and `.agents/CODEMAP.md` (or repo-root `CODEMAP.md`). Both files are always-allowed workspace invariants. A group member (`* **Group:**`) leaves both to its group plan's `## Architecture & Codemap` section, which the group's `done` applies.
> 8. **Fail-Closed Invariant**: Silent fallbacks (`|| true`, `|| pwd`, unchecked defaults, empty catch blocks) are strictly prohibited. Every operation must fail closed with a clear diagnostic unless a fallback is explicitly justified in code comments and registered under §2's Fallback Inventory.
<!-- AAPP-PROTOCOL:END -->

---

## 1. Context & Architectural Goal
Member 2 of group `P-173` (*Agent Lifecycle Checklists*), after `P-152`.

When drafting, refining, reviewing, or checking freeze-readiness of a plan, agents repeatedly miss project-wide rules (such as `PROJECT.MD`'s bare-token CLI rule and status-by-name rule), parent group `§2 Shared Decisions` (module layout, noun-level events, `Tests.pm` registration), or callers and tests affected by a clean break that are missing from `§4 Target Files`.

**Goal:** Establish one canonical, project-customizable checklist at `.agents/templates/refine-checklist.md` (seeded and drift-tracked via `P-152`'s `.agents/templates/` mechanism), and wire `aapp-digest`, `aapp-review`, and `aapp-freeze` to run it on every refine, design review, and pre-freeze check (recording working grep/audit notes in `.plans/scratch/<plan-id>.md` when helpful).

---

## 2. Technical Blueprint

### 2.1 Canonical Checklist (`templates/refine-checklist.md`)
Author `templates/refine-checklist.md` (without protocol markers, seeded to `.agents/templates/refine-checklist.md` by `Init.pm` using `P-152`'s non-overwriting `.new` drift pattern) covering four checks:
1. **`.agents/PROJECT.MD` compliance:** bare CLI tokens (never `--flags`), status matched by name only (never by glyph), fail-closed error handling (`die "System: ..."` / `die "AAPP: ..."`), and user/developer doc targets.
2. **Group `§2 Shared Decisions` compliance** (when `* **Group:**` is set): module layout (`Runner/<Noun>/<Word>.pm` with single-parameter dispatch), noun-level `pre-<noun>` / `post-<noun>` events and `AAPP::Logger::log_event`, and `AAPP::Tests` `%MODULES` registration.
3. **`§4 Target Files` completeness & safety:**
   - Grep `lib/`, `t/`, `templates/`, and `lib/docs/` for every symbol, verb, event, or file changed or removed (including sibling entrypoints like `FreezeStart`, event catalogs like `Hook.pm`, and status/help hints) so all affected callers, contracts, and tests are in `§4`.
   - State explicitly which sibling commands stay vs. move (e.g. `Abort`/`Restore` vs. `Start`/`Done`).
   - Verify zero Guard Section 2 self-protected paths (Pair 5).
4. **Internal consistency & concrete decisions:**
   - Cross-check `§1`, `§2`, `§3`, and `§4` for contradictions (e.g. "move" vs. "delegate") and vague Target File descriptions (every `§4` file maps to a concrete `§3` task).
   - Remove undecided hedges (`"if needed"`, `"or keep if..."`) — decide them in `§2`/`§4` or raise them in `§5 Open Questions`.
   - For group members: include `§3` tasks for any `P-<group>` `## Architecture & Codemap` updates, any `§2 Shared Decisions` conflicts (heading request or deviation), and any one-time migration of existing plans.
5. **Clean break & gate readiness:** no unlisted fallbacks in `§2`, and every `§5` Open Question resolved before freeze; verify lifecycle event rules (`pre-<noun>`/`post-<noun>` only for words without their own lifecycle events).

### 2.2 Skill & Seeding Wiring
- **`lib/AAPP/Runner/Init.pm`:** include `refine-checklist.md` in the `.agents/templates/` seed list alongside `execution-invariants.md` (`P-152`).
- **`templates/skills/aapp-digest/SKILL.md`**, **`templates/skills/aapp-review/SKILL.md`** (Step 2), and **`templates/skills/aapp-freeze/SKILL.md`:** add one pointer step instructing the agent to run `.agents/templates/refine-checklist.md` (using `.plans/scratch/<plan-id>.md` for working audit notes if needed) before committing refinements or freezing.

### 🔄 Migration & Compatibility Strategy
- **Compatibility Mode**: `Clean Break` (Default)
- **Fallback Inventory**: `None (Clean Break)`

---

## 🔨 3. Implementation Steps & Execution Checklist
*Phased progression checklist. Mark tasks completed (`[x]`) as you progress so any interrupted or resumed session knows exactly where to pick up.*

### Phase 1: Checklist Template & Seeding
- [ ] Task 1.1: Author `templates/refine-checklist.md` (`NEW FILE`) covering `PROJECT.MD`, group `§2 Shared Decisions`, `§4` grep completeness + Pair 5, and clean-break/gate checks.
- [ ] Task 1.2: Add `refine-checklist.md` to `.agents/templates/` seeding in `lib/AAPP/Runner/Init.pm` (and drift tests in `t/core/template_sync.t`).

### Phase 2: Skill Wiring
- [ ] Task 2.1: Reference `.agents/templates/refine-checklist.md` in `templates/skills/aapp-digest/SKILL.md`, `templates/skills/aapp-review/SKILL.md`, and `templates/skills/aapp-freeze/SKILL.md`.

### Phase 3: Verification
- [ ] Task 3.1: Run `./aapp test strict quiet` and verify `CHANGELOG.md` updates.
- [ ] Task 3.2: Log every finding outside the Target Files as an issue (`aapp issue log`); none stays in chat only.

---

## 💥 4. Blast Radius & System Boundaries
*Defines exactly what files may be modified or created. Serves as a strict boundary wall for execution.*

### 📂 Target Files (Modifications & Additions)
> **Rule for Execution Agent:** You are strictly forbidden from modifying any files outside of this explicit list without prior human approval.
>
> **Authoring rule:** the **first** `backticked path` on a line is the target. Everything after it is prose — the pre-commit hook ignores it, so naming another file in a description does *not* grant access to it. To add a second file, give it its own line. (`NEW FILE` and similar markers are skipped, so the path after them is used.)
- [ ] `NEW FILE` -> `templates/refine-checklist.md` -> Canonical refine, design-review, and pre-freeze compliance checklist.
- [ ] `lib/AAPP/Runner/Init.pm` -> Seed `.agents/templates/refine-checklist.md` via `P-152`'s template-drift mechanism.
- [ ] `templates/skills/aapp-digest/SKILL.md` -> Reference `.agents/templates/refine-checklist.md` during refinement.
- [ ] `templates/skills/aapp-review/SKILL.md` -> Reference `.agents/templates/refine-checklist.md` in Step 2 design review.
- [ ] `templates/skills/aapp-freeze/SKILL.md` -> Reference `.agents/templates/refine-checklist.md` before freeze.
- [ ] `t/core/template_sync.t` -> Verify `refine-checklist.md` seeding and `.new` drift handling.

### 🛑 Out of Bounds (Do Not Touch)
- [ ] `templates/plan-template.md` -> Owned by `P-152`.

---

## ❓ 5. Open Questions (Optional / Gate)
*(None — design is fully specified)*

---

## 📦 6. Change Log & Refinement History
*Tracks how the plan evolved across sessions.*
* **2026-11-19:** Plan initialized from `pickup.md`.
* **2026-11-19:** Refined blast radius and locked module boundaries.
<!-- An implementation review adds `## 🔍 7. Implementation Review` (findings, `aapp review flag`) and
     `## 🧩 8. Review Fixes` (the implementer's answers, `aapp review fix`) here, written on first use.
     Neither is written by hand; `aapp review check <id>` lists what is still open (exit 1), so a
     `pre-done` gate can refuse a plan with open findings or unticked fixes. -->

