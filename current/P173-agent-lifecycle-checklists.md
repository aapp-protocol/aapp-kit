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
Unify the kit's per-phase agent checklists around `.agents/templates/` (project-customizable, drift-tracked via `Init.pm` and `Adoption.pm`) and `.plans/scratch/<plan-id>.md` (per-plan working notes, cleaned up on `done` and `abort`), keeping `plan-template.md`, skills, and archived ADRs lean and free of duplicated rules. **Merge criterion:** every member archived and the pre-done gate green on the feature branch.

## 2. Shared Decisions
- **Canonical checklist location (`.agents/templates/`):** Phase checklists live in `templates/*.md` and are seeded into `.agents/templates/` on `aapp init` without overwriting existing project files (upstream changes write `.new` and trigger `[TEMPLATE-DRIFT]` in `Adoption.pm`).
- **Per-plan scratchpad (`.plans/scratch/<plan-id>.md`):** Resolved through one accessor in `AAPP::Paths`, gitignored in `.plans/.gitignore`, and deleted by `aapp plan done` and `aapp plan abort`.
- **Single source, no duplication:** Skills (`aapp-digest`, `aapp-review`, `aapp-freeze`, `aapp-start`) point to the canonical checklist rather than duplicating rule prose; `plan-template.md` keeps only the empty `<!-- AAPP-PROTOCOL:START/END -->` markers until `start` injects `execution-invariants.md`.

## 3. Members & Order
1. **P-152** (`P152-execution-invariants-template-lifecycle.md`): `.agents/templates/execution-invariants.md` (JIT injection at `start`, cleanup at `done`), `.plans/scratch/<plan-id>.md` accessor and cleanup, and lean `plan-template.md`.
2. **P-174** (`P174-refine-compliance-checklist.md`): `.agents/templates/refine-checklist.md` (refine, design-review, and pre-freeze compliance checklist) and skill pointers (`aapp-digest`, `aapp-review`, `aapp-freeze`). Runs after `P-152`.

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
