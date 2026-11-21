# 🧩 Group Plan P-173: Agent Lifecycle Checklists
* **Created:** 2026-11-19 | **Last Refined:** 2026-11-19
* **Plan ID:** P-173
* **Changelog:** Added: Agent Lifecycle Checklists
* **Commit Mode:** microcommits
* **Changelog Mode:** plan
* **Status:** 🟣 Under Review
* **Base:** none
* **Feature Branch:** none
* **Members:** P-152, P-174, P-182
* **Commits:** none
<!-- A group plan writes no code. `aapp start <group> [base <branch>]` cuts `feature/<slug>` from the parent
     branch; members are planned with `aapp draft <slug> group P-173` (or `aapp plan join <id> P-173`) and
     start from the feature branch. `aapp done <group>` refuses while a member is open, applies the sections
     below, runs the pre-done gate on the feature branch and merges it into the parent. -->

> **Read this whole plan before starting or resuming any member.** §1 says why the group exists and how its success is measured; §2 holds the decisions every member keeps; `## Architecture & Codemap` is the target architecture. A member's own plan is read against them.

---

## 1. Goal
Give every agent, in any project, the same standard checks at each phase (refine, freeze, start), so a project's rules are re-read at refine and written into the plan, where they survive an agent's growing context at implementation. Templates live in one place, the kit's `templates/`, read in place; a project adds its own rules in `.agents/PROJECT.MD` and shapes rendered plans through the refine hooks; `.plans/scratch/<plan-id>.md` holds per-plan working notes, removed on `done` and `abort`. Agents keep their own notes and setups; nothing here replaces them. **Merge criterion:** every member archived and the pre-done gate green on the feature branch.

## 2. Shared Decisions
- **One template home (P-182):** every template is read from the kit's `templates/`, in subfolders (`documents/`, `checklists/`, `seeds/`), through `AAPP::Paths::template_path($relative)` only. No template is copied into a project; `.agents/` holds what agents follow, never templates. The checklists of this group go in `templates/checklists/`.
- **Standard and custom:** a kit checklist holds the standard checks and ends by pointing to `.agents/PROJECT.MD`, where a project's own rules live (project-owned, never synced). Guides, not gates: the checklist asks the agent to re-read and apply, it does not refuse work.
- **Shaping rendered documents:** a project changes what `aapp draft` renders through `on-refine` with kind `draft` (P-182); no template copy, no new hook event.
- **Per-plan scratchpad (`.plans/scratch/<plan-id>.md`):** Resolved through one accessor in `AAPP::Paths`, gitignored in `.plans/.gitignore`, and deleted by `aapp plan done` and `aapp plan abort`.
- **Single source, no duplication:** Skills (`aapp-digest`, `aapp-review`, `aapp-freeze`, `aapp-start`) point to the canonical checklist rather than duplicating rule prose; `plan-template.md` keeps only the empty `<!-- AAPP-PROTOCOL:START/END -->` markers until `start` injects `execution-invariants.md`.

## 3. Members & Order
1. **P-182** (`P182-template-home-and-draft-hooks.md`): the template home and resolver, no template copies in projects, `aapp draft` through the refine hooks, one refine payload. First: P-152 and P-174 put their templates in its home.
2. **P-152** (`P152-execution-invariants-template-lifecycle.md`): `templates/checklists/execution-invariants.md` (filled in at `start`, emptied at `done`), the `.plans/scratch/<plan-id>.md` accessor and cleanup, and a lean plan template. After P-182; to be refined to the template home before freeze (its `.agents/templates/` seeding and `.new` drift go).
3. **P-174** (`P174-refine-compliance-checklist.md`): `templates/checklists/refine-checklist.md` (refine, design-review and pre-freeze checks, ending at `.agents/PROJECT.MD`) and skill pointers (`aapp-digest`, `aapp-review`, `aapp-freeze`). After P-152; to be refined to the template home before freeze.

## Architecture & Codemap
*Every changed section of `ARCHITECTURE.md` and `.agents/CODEMAP.md`, written out whole in a ```` fence, under the exact heading it has (or will have) in the file. Members do not edit these files; read the sections here as the target architecture. At the group's `done` a section replaces the file's section with the same heading, or is added at the end. `aapp plan commit` records a base line above each fence: `done` refuses a section the file changed meanwhile. Write `No changes.` under a file that keeps its content.*

### ARCHITECTURE.md
No changes.

### .agents/CODEMAP.md
No changes.

---

## 💥 4. Blast Radius & System Boundaries

### 📂 Target Files (Modifications & Additions)
- [ ] `ARCHITECTURE.md` -> Sections from `## Architecture & Codemap`, applied at the group's `done`.
- [ ] `.agents/CODEMAP.md` -> Sections from `## Architecture & Codemap`, applied after the merge.

### 🛑 Out of Bounds (Do Not Touch)

---

## ❓ 5. Open Questions (Optional / Gate)
*(None — design is fully specified)*

---

## 📋 Amendments Ledger

### Scope Requests

### Decisions

---

## 📦 6. Change Log & Refinement History
* **2026-11-19:** Group drafted.
