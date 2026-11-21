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
**Before the group starts, after P-180 lands:** P-180 rewrites `ARCHITECTURE.md` §3 (the file tree) and the `AAPP::Paths` and `AAPP::Doc` lines of `.agents/CODEMAP.md` directly. Those sections are not in this group's `## Architecture & Codemap` yet; once P-180 has landed, add them here as P-180 left them, with the template home in the tree (`templates/documents/`, `checklists/`, `seeds/` instead of the loose template files), `template_path` and `scratch_path` on the `AAPP::Paths` line, and `protocol_fill`/`protocol_empty` on the `AAPP::Doc::Plan` line; a plan commit stamps their base lines from P-180's text.

**The group starts after P-180 has landed** (and so after #255–#258): P-182 writes plans through P-180's operations (`plan_create`; an `on-refine` handler at draft gets P-180's lease envelope) and changes the same `lib/AAPP/Runner/Plan/Draft.pm` and `lib/AAPP/Plan.pm`.

1. **P-182** (`P182-template-home-and-draft-hooks.md`): the template home and resolver, no template copies in projects, `aapp draft` through the refine hooks, one refine payload. First: P-152 and P-174 put their templates in its home.
2. **P-152** (`P152-execution-invariants-template-lifecycle.md`): `templates/checklists/execution-invariants.md` (filled in at `start`, emptied at `done`), the `.plans/scratch/<plan-id>.md` accessor and cleanup, and a lean plan template. After P-182; to be refined to the template home before freeze (its `.agents/templates/` seeding and `.new` drift go).
3. **P-174** (`P174-refine-compliance-checklist.md`): `templates/checklists/refine-checklist.md` (refine, design-review and pre-freeze checks, ending at `.agents/PROJECT.MD`) and skill pointers (`aapp-digest`, `aapp-review`, `aapp-freeze`). After P-152; to be refined to the template home before freeze.

## Architecture & Codemap
*Every changed section of `ARCHITECTURE.md` and `.agents/CODEMAP.md`, written out whole in a ```` fence, under the exact heading it has (or will have) in the file. Members do not edit these files; read the sections here as the target architecture. At the group's `done` a section replaces the file's section with the same heading, or is added at the end. `aapp plan commit` records a base line above each fence: `done` refuses a section the file changed meanwhile. Write `No changes.` under a file that keeps its content.*

### ARCHITECTURE.md
<!-- aapp-base: 229a650ece106e038bdf4a0dd7de66f2b5eaf1f7065217389429ecab34c65cdd -->
````markdown
#### Three-Tier Document Governance & Delimited Template Sync (P-25)
Templates, managed documents and seeds are kept apart (P-182):

- **Templates (read in place, never copied):** the documents and checklists the kit renders again and again (`templates/documents/plan-template.md`, `group-template.md`, `rfc-template.md`; `templates/checklists/*.md`) are read from the installed kit through `AAPP::Paths::template_path`. No project holds a copy, so nothing drifts; `aapp install` replaces them on every upgrade, so they are never edited. A project customizes through `.agents/PROJECT.MD` (its own rules) and `on-refine` with kind `draft` (the shape of new plans).
- **Tier 2 (Managed Documents):** core protocol blocks synchronized strictly within HTML delimiters (`<!-- AAPP-PROTOCOL:START -->` ... `<!-- AAPP-PROTOCOL:END -->`) in `.agents/AGENTS.md` and `.plans/pickup.md`, from `templates/seeds/`, preserving surrounding custom rules and user ideas.
- **Tier 3 (Pure Project Domain Data):** live ledgers and project ownership docs (`.plans/ISSUES.md`, `.plans/issues_road_map.md`, `.plans/plans_road_map.md`, `.agents/CODEMAP.md`, `.agents/PROJECT.MD`, `ARCHITECTURE.md`) are seeded once from `templates/seeds/` on initial install and never overwritten.
````

<!-- aapp-base: 269b5557d30e8282bf01b934d3b2c698ef8473cc31e994dd6141d629ad9dca84 -->
````markdown
#### Kit Release Lifecycle Hook & Version Synchronizer (P-59)
The AAPP Kit dogfoods its lifecycle hook engine by implementing `scripts/kit-on-release.sh` as an `on-release` action delegate. During `aapp release`, it extracts `AAPP_RAW_VERSION` via Dual Delivery (env + STDIN JSON) and atomically synchronizes the `AAPP_VERSION="<version>"` line below `__DATA__` in the `aapp` entry and advances `<!-- AAPP-PROTOCOL:START v<version> -->` delimiter blocks across every template under `templates/`, subfolders included.
````

<!-- aapp-base: new -->
````markdown
## Agent Lifecycle Checklists: Templates, Invariants & the Scratch File (P-173)
Every agent, in any project, gets the same standard checks at each phase, so a project's rules are re-read at refine and written into the plan, where they outlast an agent's context. Guides, not gates: the kit writes the checklists, it never checks that they were worked through.

- **One template home (P-182):** the kit's `templates/`, in `documents/`, `checklists/` and `seeds/`, read through `AAPP::Paths::template_path($relative)` only (`$AAPP_TEMPLATES` in tests, else the installed kit).
- **`aapp draft` through the refine hooks (P-182):** a draft commits through `edit_commit` with kind `draft`, so `pre-refine`, `on-refine` (which may shape the new plan inside the draft's commit) and `post-refine` see it; there is no `post-draft`. Every refine event carries one payload: `plan_id`, `kind`, `args`, `files`, `r_num`, `why` (and `commit` after it lands); `r_num` and `why` name the R-line a strict-mode join wrote into its group's ledger (P-130), from `draft … group` and `plan join` alike.
- **The scratch file (P-152, P-174):** `.plans/scratch/<plan-id>.md`, local and git-ignored, one file in two phases. From `draft` until `start` it holds the refine checklist (`templates/checklists/refine-checklist.md`), rewritten fresh after every refine round (an `aapp plan commit` that changed a design section of a plan not yet started), so every refining session runs the whole checklist; the checklist's first check is the project's `.agents/PROJECT.MD`. At `start` it becomes the execution skeleton (`templates/checklists/execution-scratch.md`: Handoff State, Micro-Tasks, Findings & Edge Cases), an optional helper for resuming and for subagents. `done` and `abort` remove it; it is never cited in a plan, a commit or the changelog.
- **Execution invariants just in time (P-152):** the plan template's protocol block is empty. `start` fills it from `templates/checklists/execution-invariants.md` through `AAPP::Doc::Plan::protocol_fill`: exactly one marker pair in the plan and in the template, only the template's inner lines injected, headed by a version line from the template's start marker, the plan's markers kept; idempotent. `done` empties it (`protocol_empty`) before archiving. The invariants end by pointing to `.agents/PROJECT.MD`.
````

### .agents/CODEMAP.md
<!-- aapp-base: new -->
````markdown
## 6. Templates, Checklists & the Scratch File (P-173)
* **`templates/documents/`, `templates/checklists/`, `templates/seeds/`:** the template home: plan, group and RFC templates; the refine checklist, the execution invariants, the execution skeleton and the release checklist; the starters `aapp init` copies once (ledgers, `PROJECT.MD`, `CODEMAP.md`, `ARCHITECTURE.md`, `CHANGELOG.md`, `adoption.md`) and the managed documents (`AGENTS.md`, `pickup.md`). Hook engines, `skills/` and `claude/` stay at the top of `templates/`.
* **`AAPP::Paths::template_path($relative)`:** the one template resolver: `$AAPP_TEMPLATES`, else the installed kit's `templates/`; a missing template refuses naming the path and `aapp install`.
* **`AAPP::Paths::scratch_path($plan_id)`:** the scratch file's path, `.plans/scratch/<plan-id>.md`, for every caller (draft, plan commit, start, done, abort).
* **`AAPP::Doc::Plan::protocol_fill($template_text)` / `protocol_empty()`:** the only writers between a plan's protocol markers: one marker pair or a refusal naming the fault; the template's inner lines with their version line; idempotent.
* **`AAPP::Runner::Plan::Draft`:** commits through `AAPP::Plan::edit_commit` (kind `draft`, `args` as given, `files` as committed, `r_num`/`why` of a strict-mode join) and writes the refine checklist into the scratch file.
* **`AAPP::Runner::Plan::Commit`:** the sections a plan commit changed (one function, shared with `locked_change`); after a refine round on a plan not yet started, the refine checklist rewritten into the scratch file.
* **`AAPP::Plan::edit_event`:** the refine payload, one shape for every kind: `plan_id`, `kind`, `args`, `files`, `r_num`, `why`, and `commit` for `post-refine`.
* **`AAPP::Runner::Plan::Start`, `Done`, `Abort`:** `start` fills the invariants and writes the execution skeleton into the scratch file; `done` empties the protocol block and removes the scratch file; `abort` removes it.
````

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
* **2026-11-22:** `## Architecture & Codemap` written: the template tiers and the release hook (replaced), the agent lifecycle checklists (new section), CODEMAP §6 (new); §3: the group starts after P-180, and the sections P-180 rewrites are added after it lands.
