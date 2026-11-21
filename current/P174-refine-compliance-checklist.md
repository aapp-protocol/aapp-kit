# 🗺️ Plan P-174: Refine Compliance Checklist
* **Created:** 2026-11-19 | **Last Refined:** 2026-11-22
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

**Goal:** Establish one canonical checklist in the kit, `templates/checklists/refine-checklist.md` (P-182's template home, read in place, never copied into a project), whose first check sends the agent to the project's own rules in `.agents/PROJECT.MD`, and wire `aapp-digest`, `aapp-review`, and `aapp-freeze` to run it on every refine, design review, and pre-freeze check (recording working grep/audit notes in `.plans/scratch/<plan-id>.md` when helpful).

---

## 2. Technical Blueprint

### 2.1 Canonical Checklist (`templates/checklists/refine-checklist.md`)
Author `templates/checklists/refine-checklist.md` (universal and stack-agnostic for any adopter repository, without protocol markers; in the kit only, read through `AAPP::Paths::template_path('checklists/refine-checklist.md')`; a project's own checks live in `.agents/PROJECT.MD`, which check 1 applies) covering five checks:
1. **`.agents/PROJECT.MD` compliance:** repository conventions (CLI/API argument style, status/state matching, error handling, and user/developer doc targets declared in `PROJECT.MD`).
2. **Group `§2 Shared Decisions` compliance** (when `* **Group:**` is set): shared module/file layout, shared event/hook conventions, and test registration rules declared by the parent group.
3. **`§4 Target Files` completeness & safety:**
   - Search the repository's source, tests, docs, and templates for every symbol, command, event, or file changed or removed (including sibling entrypoints, catalogs, and help/status hints) so all affected callers, contracts, and tests are in `§4`.
   - State explicitly which sibling commands/paths stay vs. move.
   - Verify zero Guard Section 2 self-protected paths (Pair 5).
4. **Internal consistency & concrete decisions:**
   - Cross-check `§1`, `§2`, `§3`, and `§4` for contradictions and vague target descriptions (every `§4` file maps to a concrete `§3` task).
   - Remove undecided hedges (`"if needed"`, `"or keep if..."`) — decide them in `§2`/`§4` or raise them in `§5 Open Questions`.
   - For group members: include `§3` tasks for any `P-<group>` `## Architecture & Codemap` updates, any `§2 Shared Decisions` conflicts (heading request or deviation), and any one-time migration of existing plans.
5. **Clean break & gate readiness:** no unlisted fallbacks in `§2`, and every `§5` Open Question resolved before freeze.

### 2.2 Skill Wiring
- **`templates/skills/aapp-digest/SKILL.md`**, **`templates/skills/aapp-review/SKILL.md`** (Step 2), and **`templates/skills/aapp-freeze/SKILL.md`:** add one pointer step instructing the agent to read the refine checklist (how an agent reaches a template in the installed kit: §5 Question 1) and run it (using `.plans/scratch/<plan-id>.md` for working audit notes if needed) before committing refinements or freezing.

### 🔄 Migration & Compatibility Strategy
- **Compatibility Mode**: `Clean Break` (Default)
- **Fallback Inventory**: `None (Clean Break)`

---

## 🔨 3. Implementation Steps & Execution Checklist
*Phased progression checklist. Mark tasks completed (`[x]`) as you progress so any interrupted or resumed session knows exactly where to pick up.*

### Phase 1: Checklist Template & Seeding
- [ ] Task 1.1: Author `templates/checklists/refine-checklist.md` (`NEW FILE`, universal/stack-agnostic) covering `PROJECT.MD`, group `§2 Shared Decisions`, `§4` search completeness + Pair 5, internal consistency, and clean-break/gate checks.
- [ ] Task 1.2: The way an agent reads the checklist from the installed kit (§5 Question 1).

### Phase 2: Skill Wiring
- [ ] Task 2.1: Point to the refine checklist (as §5 Question 1 decides) in `templates/skills/aapp-digest/SKILL.md`, `templates/skills/aapp-review/SKILL.md`, and `templates/skills/aapp-freeze/SKILL.md`.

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
- [ ] `NEW FILE` -> `templates/checklists/refine-checklist.md` -> Canonical refine, design-review, and pre-freeze compliance checklist, in the kit's template home.
- [ ] `templates/skills/aapp-digest/SKILL.md` -> Point to the refine checklist during refinement.
- [ ] `templates/skills/aapp-review/SKILL.md` -> Point to the refine checklist in Step 2 design review.
- [ ] `templates/skills/aapp-freeze/SKILL.md` -> Point to the refine checklist before freeze.

### 🛑 Out of Bounds (Do Not Touch)
- [ ] `templates/documents/plan-template.md` -> Owned by `P-152`.

---

## ❓ 5. Open Questions (Optional / Gate)
* [ ] **Question 1 (reaching a template in the installed kit):** the checklist lives in the installed kit (P-182), at a machine-specific path no skill or tracked file may name (the portability rule). Options: (a) a bare token on an existing verb prints a kit checklist, for example `aapp plan checklist refine` (no new verb; the resolver finds it); (b) the skill carries the checklist's text itself (no lookup, but the checklist then lives in each skill that uses it); (c) `aapp help` prints the checklist's path for the agent to open.

---

## 📦 6. Change Log & Refinement History
*Tracks how the plan evolved across sessions.*
* **2026-11-19:** Plan initialized from `pickup.md`.
* **2026-11-19:** Refined blast radius and locked module boundaries.
* **2026-11-22:** Aligned with the template home (P-182): the checklist in the kit's `templates/checklists/`, read in place; no seeding, no `.new` drift; project checks in `.agents/PROJECT.MD`; Q1 open (how an agent reaches a kit template).
<!-- An implementation review adds `## 🔍 7. Implementation Review` (findings, `aapp review flag`) and
     `## 🧩 8. Review Fixes` (the implementer's answers, `aapp review fix`) here, written on first use.
     Neither is written by hand; `aapp review check <id>` lists what is still open (exit 1), so a
     `pre-done` gate can refuse a plan with open findings or unticked fixes. -->

