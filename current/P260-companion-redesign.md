# 🗺️ Plan P-260: Companion Redesign (Hosted AAPP Worktrees & Two-Way Visibility)
* **Created:** 2026-12-27
* **Last Refined:** 2026-12-27
* **Target Issue:** none
* **Plan ID:** P-260
* **Changelog:** Changed: host AAPP companions as linked worktrees under .workspace/companion/<name>, record portable two-way links in PROJECT.MD, and show companions and mismatch warnings in aapp status
* **Commit Mode:** atomic
* **Changelog Mode:** plan
* **Status:** 🟣 Under Review
* **Base:** none
* **Commits:** none
<!-- AAPP-PROTOCOL:START v0.9.0 -->
<!-- AAPP-PROTOCOL:END -->

---

## 1. Context & Architectural Goal
Today `aapp companion add` registers an AAPP repository only in `checkout` mode (outside the parent workspace) and explicitly refuses `worktree` mode for AAPP repos (`Add.pm:73-76`). As a result, agents working in the parent repository have no workspace-local visibility into the companion, `aapp status` never mentions linked companions, and the companion has no awareness of its parent.

This plan redesigns companion repositories so that working on a companion from a parent gives immediate visibility in the parent and makes both repos (and their agents) aware of the link — whether for one plan or many:
1. **Hosted AAPP worktree:** Mount AAPP companions at `.workspace/companion/<name>` with the companion's own `.githooks`, `.agents`, `.plans`, and `.claude` linked (reusing `AAPP::Plan`'s kit-link helper), so the companion's hooks, guard, and nested plan worktrees (`.workspace/companion/<name>/.workspace/P<n>`) run natively.
2. **Portable two-way link:** Record only the repo name in both repos' `.agents/PROJECT.MD` (`## Companions`), and keep local machine paths strictly in each repo's local git config.
3. **Session-start visibility & mismatch detection:** Surface companions (branch, dirty count, ahead/behind, active plans) and link mismatches in `aapp status`, and add one sentence in `templates/seeds/AGENTS.md`.

---

## 2. Technical Blueprint

### 2.1 Hosted AAPP Companion Worktrees (`Add.pm`, `Remove.pm`, `Plan.pm`)
- **Reversing the P-90 refusal (`Add.pm`):** Detect whether `<source>` is an AAPP repository (`-d "$from/.plans" && -d "$from/.agents"`). For an AAPP companion:
  - Create its worktree inside the parent at `.workspace/companion/<name>` on branch `companion/<parent-name>` (reusing it if it already exists), **always cut from the companion's developing branch** (resolved from the companion's `aapp.devBranch`, falling back to its default working branch such as `main` when no separate dev branch exists — never from an arbitrary checked-out feature/plan branch).
  - Reuse a generalized kit-link helper extracted from `AAPP::Plan` (`@KIT_LINKS` symlinks + `info/exclude` entries) targeting the companion's own `$primary_root` and `$common_dir`, so `.plans`, `.agents`, `.githooks`, and `.claude` are linked inside `.workspace/companion/<name>`.
  - Work inside `.workspace/companion/<name>` belongs strictly to the companion: its `aapp commit` lands on its own branches, its `aapp done` lands on its own working branch, and its plan worktrees nest under `.workspace/companion/<name>/.workspace/P<n>`.
  - The parent only hosts the folder and reports on it; `.workspace` remains excluded from parent staging.
- **Removal (`Remove.pm`):** Unlink/remove `.workspace/companion/<name>` (guarded against dirty/unpushed changes unless `force`), unset local git config on both sides, and remove the `## Companions` entry from both repos' `.agents/PROJECT.MD` (committed on each repo's `.agents` branch).

### 2.2 Two-Way Link Recording (`Companion.pm`, `Add.pm`, `Remove.pm`)
- **Tracked, both sides (`.agents/PROJECT.MD`, name only — zero paths, remotes, or plan IDs):**
  - Parent `.agents/PROJECT.MD` under `## Companions`:
    `* **Companion:** <name>` (one line per companion)
  - Companion `.agents/PROJECT.MD` under `## Companions`:
    `* **Companion Parent:** <parent-name>`
- **Local, both sides (git config):**
  - Parent: `aapp.companion.<name>.path` (pointing to `.workspace/companion/<name>`), `aapp.companion.<name>.mode`, and `aapp.allowPath`.
  - Companion: `aapp.companionParent.<name>.path` (pointing to the parent repository's local path).
- `aapp companion add` writes both `.agents/PROJECT.MD` entries (committed on each repo's `.agents` worktree) and both local git config entries; `aapp companion remove` cleans both sides.
- No plan-to-plan links are stored; the link is per repository.
- **Non-AAPP companions:** Keep today's `checkout`, `worktree`, and `clone` topologies unchanged, recording `* **Companion:** <name>` in the parent's `.agents/PROJECT.MD` (no companion-side `PROJECT.MD` or parent git config is written since the target is not an AAPP repo).

### 2.3 `aapp status` Companions Block & Mismatch Warnings (`Runner/Status.pm`, `Runner/Companion/Status.pm`)
- **Parent `aapp status`:** When companions exist (in `.agents/PROJECT.MD` or git config), emit a `Companions` section with one block per companion:
  - Name, folder (`.workspace/companion/<name>`), working branch, dirty count, ahead/behind.
  - Companion's active plans in development (Plan ID, title, status, worktree folder), read offline from the companion's `.plans/current/`.
  - Include the structured companion summary in `aapp status json` as well.
- **Companion `aapp status`:** When a parent is registered (in `.agents/PROJECT.MD` or `aapp.companionParent.<name>.path`), print a one-line `Parent: <name> (<path>)` line in the briefing (and include `parent` in `aapp status json`) plus any mismatch warnings below.
- **Mismatch warnings (both sides, exit 0):**
  - `PROJECT.MD` names a companion/parent with no local git config path → warn and print both fixes (`aapp companion add <name> <path>` or `aapp companion remove <name>`).
  - Local git config has a path with no `PROJECT.MD` line → warn and print both fixes.
  - Configured folder is missing or is no longer the expected git repo → warn and print both fixes (`aapp companion add <name> <new-path>` or `aapp companion remove <name>`).

### 2.4 Rules Template (`templates/seeds/AGENTS.md`)
- Add one concise sentence stating that work inside a companion folder follows that companion's own `.agents/AGENTS.md` and `aapp` commands.

### 🔄 Migration & Compatibility Strategy
- **Compatibility Mode**: `Clean Break` (Default)
- **Fallback Inventory**: `None (Clean Break)` *(Non-AAPP repositories keep `checkout`, `worktree`, and `clone` topologies.)*

---

## 🔨 3. Implementation Steps & Execution Checklist

### Phase 1: Kit-Link Helper & Two-Way Metadata
- [ ] Task 1.1: Generalize the kit-folder symlinking helper in `lib/AAPP/Plan.pm` so it can link `.plans`, `.agents`, `.githooks`, and `.claude` for a specified repository root and common git dir.
- [ ] Task 1.2: Add `.agents/PROJECT.MD` `## Companions` reader/writer helpers and mismatch detector in `lib/AAPP/Runner/Companion.pm` (and register any new config key in `lib/AAPP/Config.pm`).

### Phase 2: Companion Add / Remove / Status & Main Briefing
- [ ] Task 2.1: Update `lib/AAPP/Runner/Companion/Add.pm` to host AAPP companions as linked worktrees at `.workspace/companion/<name>`, write local git config on both sides, and commit `.agents/PROJECT.MD` on both sides.
- [ ] Task 2.2: Update `lib/AAPP/Runner/Companion/Remove.pm` to cleanly remove hosted AAPP worktrees, unset git config on both sides, and remove the `PROJECT.MD` lines on both sides.
- [ ] Task 2.3: Update `lib/AAPP/Runner/Companion/Status.pm` and `lib/AAPP/Runner/Status.pm` to render the `Companions` block (metrics + active plans in development) and emit mismatch warnings (exit 0) on both parent and companion.
- [ ] Task 2.4: Add the companion working-rules sentence to `templates/seeds/AGENTS.md`.

### Phase 3: Tests & Documentation
- [ ] Task 3.1: Expand `t/verb/companion.t` and `t/verb/status.t` to cover hosted AAPP companion worktrees (linked hooks/guard, nested plan worktree), two-way `PROJECT.MD` + git config writes/removal, `aapp status` companion blocks, and all three mismatch warnings.
- [ ] Task 3.2: Update `lib/docs/verbs/companion.md`, `lib/docs/verbs/status.md`, `docs/reference/17-companion-development.md`, `docs/reference/03-configuration-matrix.md`, and `docs/reference/08-output-json.md`.
- [ ] Task 3.3: Update `ARCHITECTURE.md` and `.agents/CODEMAP.md` for the generalized kit-link helper and companion status integration.
- [ ] Task 3.4: Run full relevant test suites (`t/verb/companion.t`, `t/verb/status.t`, `t/core/verb_contracts.t`) and verify `CHANGELOG.md`.

---

## 💥 4. Blast Radius & System Boundaries

### 📂 Target Files (Modifications & Additions)
> **Rule for Execution Agent:** You are strictly forbidden from modifying any files outside of this explicit list without prior human approval.
- [ ] `lib/AAPP/Plan.pm` -> Generalize kit-folder symlinking helper for explicit repo root and common git dir.
- [ ] `lib/AAPP/Config.pm` -> Register `aapp.companionParent.<name>.path` in allowed config keys.
- [ ] `lib/AAPP/Runner/Companion.pm` -> Add `PROJECT.MD` `## Companions` reader/writer, two-way config helpers, and mismatch detector.
- [ ] `lib/AAPP/Runner/Companion/Add.pm` -> Host AAPP companions at `.workspace/companion/<name>` with linked kit folders and two-way `PROJECT.MD`/config writes.
- [ ] `lib/AAPP/Runner/Companion/Remove.pm` -> Clean up hosted AAPP worktrees and two-way `PROJECT.MD`/config entries.
- [ ] `lib/AAPP/Runner/Companion/Status.pm` -> Collect companion active plans in development and mismatch diagnostics.
- [ ] `lib/AAPP/Runner/Status.pm` -> Render the `Companions` section and mismatch warnings in `aapp status` (text and JSON).
- [ ] `templates/seeds/AGENTS.md` -> Add one sentence stating work in a companion folder follows that companion's own `.agents/AGENTS.md` and `aapp` commands.
- [ ] `t/verb/companion.t` -> Add tests for hosted AAPP worktrees, two-way links, removal, and mismatch warnings.
- [ ] `t/verb/status.t` -> Add tests for `aapp status` `Companions` block and mismatch warnings.
- [ ] `lib/docs/verbs/companion.md` -> Update verb contract for hosted AAPP worktrees and two-way linking.
- [ ] `lib/docs/verbs/status.md` -> Document the `Companions` section and mismatch warnings.
- [ ] `docs/reference/17-companion-development.md` -> Document redesigned companion workflow, hosted worktrees, and two-way `PROJECT.MD` links.
- [ ] `docs/reference/03-configuration-matrix.md` -> Document the companion parent path git config key.
- [ ] `docs/reference/08-output-json.md` -> Document the `companions` field in `aapp status json`.
- [ ] `ARCHITECTURE.md` -> Update companion topology and kit-link helper architecture.
- [ ] `.agents/CODEMAP.md` -> Update ownership entries for companion helpers and status integration.

### 🛑 Out of Bounds (Do Not Touch)
- [ ] `.githooks/` -> Guard Section 2 self-protected.
- [ ] `.agents/skills/aapp-*` -> Guard Section 2 self-protected.
- [ ] `lib/AAPP/Hooks/WriteGuard.pm` -> Companion guard delegation already works once `.githooks/blast-radius-guard` is linked inside `.workspace/companion/<name>`.

---

## ❓ 5. Open Questions (Optional / Gate)
*List ONLY genuine, unresolved decisions requiring human input when drafting — do not invent already-decided questions or answer them yourself.*
*Once the developer answers a question, **do NOT delete it**: mark it resolved (`* [x] **Question N:** ... — **Decision:** <decision taken>`) so the decision trail stays in the plan.*
* [x] **Question 1 (Companion parent config key):** What git config key in the companion repository should hold the parent repository's local path (e.g. `aapp.companionParent.<name>.path` or `aapp.companion.parent.<name>.path`)? — **Decision:** `aapp.companionParent.<name>.path`.
* [x] **Question 2 (Hosted worktree branch rule):** Git forbids checking out the same branch in two worktrees of the same repo. When `aapp companion add <name> <path>` mounts an AAPP companion at `.workspace/companion/<name>`, should it cut a dedicated branch (e.g. `companion/<parent-name>`) from the companion's working branch, or require that the companion's working branch is not currently checked out in its primary checkout? — **Decision:** Cut `companion/<parent-name>`, always from the companion's developing branch (resolved from the companion's `aapp.devBranch`, falling back to its default working branch when none exists).
* [x] **Question 3 (Companion's own `aapp status`):** What should the companion's own `aapp status` show about its parent — a one-line `Parent: <name> (<path>)` header plus mismatch warnings, or mismatch warnings only? — **Decision:** Show a one-line `Parent: <name> (<path>)` header plus mismatch warnings (exit 0).
* [x] **Question 4 (Non-AAPP companions):** Should non-AAPP companions keep today's `checkout`, `worktree`, and `clone` modes unchanged (and optionally still record `* **Companion:** <name>` in the parent's `.agents/PROJECT.MD`)? — **Decision:** Keep today's `checkout`, `worktree`, and `clone` modes unchanged for non-AAPP companions, recording `* **Companion:** <name>` in the parent's `.agents/PROJECT.MD`.

---

## 📦 6. Change Log & Refinement History
* **2026-12-27:** Plan initialized via `aapp draft companion-redesign`.
* **2026-12-27:** Authored blueprint for hosted AAPP companion worktrees, portable two-way `PROJECT.MD` + local git config links, `aapp status` companion visibility and mismatch warnings, and four open questions.
* **2026-12-27:** Resolved Question 1: companion stores parent path under `aapp.companionParent.<name>.path`.
* **2026-12-27:** Resolved Question 2: hosted AAPP companion worktree uses branch `companion/<parent-name>`, always cut from the companion's developing branch.
* **2026-12-27:** Resolved Question 4: non-AAPP companions keep `checkout`, `worktree`, and `clone` modes unchanged, with parent-side `PROJECT.MD` entry.
* **2026-12-27:** Resolved Question 3: companion's own `aapp status` prints a one-line `Parent: <name> (<path>)` header plus mismatch warnings. All §5 open questions are now resolved.
