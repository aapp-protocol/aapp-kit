# 🗺️ Plan P-260: Companion Redesign (Hosted AAPP Worktrees & Two-Way Visibility)
* **Created:** 2026-12-27
* **Last Refined:** 2026-12-27
* **Target Issue:** none
* **Plan ID:** P-260
* **Changelog:** Changed: `aapp companion add` hosts an AAPP repository as a linked worktree under `.workspace/companion/<name>`, known to both repositories; `aapp status` shows companions and parents
* **Commit Mode:** microcommits
* **Changelog Mode:** plan
* **Status:** ⚡ In Development
* **Base:** `0c76f75d` (develop)
* **Worktree:** .workspace/P260 (plan/P260-companion-redesign)
* **Commits:** `8226cade`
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
Today `aapp companion add` registers an AAPP repository only in `checkout` mode (outside the parent workspace) and explicitly refuses `worktree` mode for AAPP repos (`Add.pm:73-76`). As a result, agents working in the parent repository have no workspace-local visibility into the companion, `aapp status` never mentions linked companions, and the companion has no awareness of its parent.

This plan redesigns companion repositories so that working on a companion from a parent gives immediate visibility in the parent and makes both repos (and their agents) aware of the link — whether for one plan or many:
1. **Hosted AAPP worktree:** Plain `aapp companion add <name> <path>` mounts an AAPP companion at `<parent-primary>/.workspace/companion/<name>` (mode `worktree`) with the companion's own `.githooks`, `.agents`, `.plans`, and `.claude` linked (reusing `AAPP::Plan`'s kit-link helper), so the companion's hooks and guard run natively. Plan worktrees keep `start`'s placement under the companion's primary checkout, and the parent's `WriteGuard.pm` delegates for both the hosted worktree and the companion's primary root.
2. **Two-way local config + opt-in tracked `PROJECT.MD` link:** Local paths live strictly in each repo's local git config (`aapp.companion.<name>.path` in the parent, `aapp.companionParent.<parent-name>.path` in the companion). Opt-in tracked links (`track` token) record only the repo name in both repos' `.agents/PROJECT.MD` (`## Companions`).
3. **Side-effect-free session-start visibility:** Surface companions (branch, dirty count, ahead/behind, active plans) and mismatch notices in `aapp status`, and add one sentence in `templates/seeds/AGENTS.md`.

---

## 2. Technical Blueprint

### 2.1 Hosted AAPP Companion Worktrees (`Add.pm`, `Remove.pm`, `Plan.pm`, `Issue.pm`, `State.pm`, `WriteGuard.pm`)
- **Mode selection (`Add.pm`):**
  - Plain `aapp companion add <name> <path> [ track ] [ parent <parent-name> ]`: detects whether `<path>` is an AAPP repository (`-d "$from/.plans" && -d "$from/.agents"`). For an AAPP source, hosts it with mode `worktree` at `<parent-primary>/.workspace/companion/<name>` (resolved against `AAPP::Paths::resolve()->{primary_root}`, never `cwd`).
  - The `worktree` token on an AAPP source gives the same hosted worktree; a source that is itself a linked worktree of an AAPP repository is hosted from that repository.
  - A URL source stays mode `clone`, outside the two-way link.
  - `track` with a URL source, and `parent <parent-name>` with any source that is not an AAPP repository, are refused.
  - Non-AAPP sources keep today's `checkout`, `worktree`, and `clone` modes unchanged (and record `* **Companion:** <name>` in parent's `.agents/PROJECT.MD` only when `track` is passed).
- **Parent name derivation (`<parent-name>`):**
  - Derived from the parent's primary checkout folder basename, normalized to `$NAME_RE` (`^[a-z0-9_-]+$`), or overridden with `parent <parent-name>`.
  - Refuses if `<parent-name>` is already held in the companion's git config (`aapp.companionParent.<parent-name>.path`) by a different parent path.
- **Branch rule (`companion/<parent-name>`):**
  - Hosted worktree uses branch `companion/<parent-name>`, always cut from the companion's developing branch (resolved from the companion's `aapp.devBranch`, falling back to its default working branch such as `main` when none exists — never from an arbitrary checked-out feature/plan branch).
  - The lookup is the kit's one development-branch lookup (`AAPP::Issue::issue_dev_branch` over `AAPP::State::dev_branch` and `branch_ref`), given an optional folder; no second copy.
  - If `companion/<parent-name>` already exists, `add` fast-forwards it to the companion's developing branch and refuses if it has diverged.
- **Kit links & plan worktree placement:**
  - Generalize `AAPP::Plan::link_kit` to accept explicit `$primary_root` and `$common_dir`, and link `.plans`, `.agents`, `.githooks`, and `.claude` into `<parent-primary>/.workspace/companion/<name>` (updating the companion's `info/exclude`).
  - `aapp start` and `aapp freeze-start` run from a hosted companion folder (a folder below `<parent path>/.workspace/companion/` of a registered `aapp.companionParent.<parent-name>.path`; decided in `AAPP::Plan::wt_request`, which both share) always creates a plan worktree (even when `aapp.planWorktrees = off`), keeping `start`'s standard placement under `<companion-primary>/.workspace/P<n>` so `done` lands cleanly on the plan's base.
  - `lib/AAPP/Hooks/WriteGuard.pm` delegates to `<companion-primary>/.githooks/blast-radius-guard` for writes targeting either the hosted worktree (`aapp.companion.<name>.path`) or the companion's primary root (resolved via the worktree's common git dir / stored companion root), so edits inside `<companion-primary>/.workspace/P<n>` are authorized through the companion's guard.
- **Transactional `add` order & rollback:**
  1. Validate both repos, parent name collision, branch fast-forward/creation readiness, and (if `track`) clean `.agents/PROJECT.MD` in both repos.
  2. Create worktree at `<parent-primary>/.workspace/companion/<name>` and link kit folders.
  3. Write local git configs on parent (`aapp.companion.<name>.path`, `.mode`, `aapp.allowPath`) and companion (`aapp.companionParent.<parent-name>.path`).
  4. If `track`, update and commit only the `## Companions` section of `.agents/PROJECT.MD` on both repos' `.agents` branches.
  5. On any failure after step 2, roll back the created worktree, git config entries, and uncommitted edits before returning refusal.
- **Removal (`Remove.pm`):**
  - For hosted AAPP worktrees, count `<companion-dev-branch>..HEAD` instead of full history (`rev-list --count HEAD`) when checking unmerged work.
  - Delete `companion/<parent-name>` when nothing is unmerged; under `force`, keep the branch and name it in the output.
  - Remove the hosted worktree, unset local git configs on both sides, and remove the `## Companions` entry from both `.agents/PROJECT.MD` files if present (refusing if `PROJECT.MD` has uncommitted edits).

### 2.2 Two-Way Link Recording (`Companion.pm`, `Add.pm`, `Remove.pm`)
- **Local git config (always written for AAPP companions):**
  - Parent: `aapp.companion.<name>.path`, `aapp.companion.<name>.mode` (`worktree`), and `aapp.allowPath`.
  - Companion: `aapp.companionParent.<parent-name>.path` (local git config only; not added to `AAPP::Config::%UPPER_ALLOWLIST`).
- **Tracked `.agents/PROJECT.MD` (opt-in via `track` token; name only — zero paths, remotes, or plan IDs):**
  - Parent `.agents/PROJECT.MD` under `## Companions`: `* **Companion:** <name>` (one line per companion).
  - Companion `.agents/PROJECT.MD` under `## Companions`: `* **Companion Parent:** <parent-name>`.
  - Verbs edit strictly the `## Companions` section and refuse if `.agents/PROJECT.MD` has uncommitted edits.
- No plan-to-plan links are stored; the link is per repository.

### 2.3 Side-Effect-Free `aapp status` & Mismatch Notices (`Runner/Status.pm`, `Runner/Companion/Status.pm`, `State.pm`)
- **Zero side effects:** Split read-only companion state collection (`companion_read`) from `post-companion-status` hook dispatch in `Companion/Status.pm`, so `aapp status` never fires `post-companion-status` hooks on every briefing.
- **Folder-taking active-plans reader (`lib/AAPP/State.pm`):** Add a helper accepting a repository directory (`$dir`) to list active plans in development (Plan ID, title, status, worktree folder) offline from `<dir>/.plans/current/`.
- **Parent `aapp status`:** When companions exist (in `.agents/PROJECT.MD` or git config), emit a `Companions` section (and `companions` in `aapp status json`) with one block per companion: name, folder, branch, dirty count, ahead/behind, and active plans in development.
- **Companion `aapp status`:** When a parent is registered (in `.agents/PROJECT.MD` or `aapp.companionParent.<parent-name>.path`), print a one-line `Parent: <name> (<path>)` header (and `parent` in `aapp status json`) plus any mismatch notices.
- **Mismatch notices (both sides, exit 0):**
  - `PROJECT.MD` names a companion/parent with no local git config path → informational notice ("not linked here") showing **only** `aapp companion add <name> <path>` (never suggesting `remove`, which would delete the tracked line for the whole team).
  - Local git config has a path whose folder is missing or no longer the expected git repo → warning showing both `aapp companion add <name> <new-path>` and `aapp companion remove <name>`.

### 2.4 Rules Template (`templates/seeds/AGENTS.md`)
- Add one concise sentence stating that work inside a companion folder follows that companion's own `.agents/AGENTS.md` and `aapp` commands.

### 2.5 Test Inventory (`t/verb/companion.t`, `t/verb/status.t`, `t/verb/plan/start.t`, `t/core/output_json.t`)
- **Reversed:** `test_companion_add_worktree_refuses_aapp_repo` → now verifies plain `add` hosts an AAPP repo as a linked `worktree` at `<parent-primary>/.workspace/companion/<name>`.
- **Updated:** `test_companion_guard_delegation_aapp` → updated for plain `add` hosting mode and delegation for both hosted worktree and companion primary root.
- **Altered:** the documented-fields check of `status json` in `t/core/output_json.t` covers `companions` and `parent`.
- **Unchanged (kept):** `test_companion_remove_worktree_guards_unpushed` for non-AAPP worktrees.
- **New tests:**
  - Reused `companion/<parent-name>` branch (fast-forwards cleanly when behind; refuses when diverged).
  - Colliding `<parent-name>` refused unless explicit `parent <name>` is given.
  - WriteGuard delegation for a write inside `<companion-primary>/.workspace/P<n>` from the parent repo.
  - Opt-in `track` writing/removing `## Companions` in both `PROJECT.MD` files (and refusing dirty `PROJECT.MD`).
  - `aapp status` Companions block, companion-side `Parent:` line, zero `post-companion-status` side effects, and mismatch notices (`not linked here` showing `add` only; missing folder showing `add`/`remove`).
  - `start` from a hosted companion folder makes a plan worktree with `aapp.planWorktrees = off` (`t/verb/plan/start.t`).
  - A failure after the worktree was made rolls everything back.
  - Full user flow: `add`, `start` (plan worktree created even with `planWorktrees = off`), `commit`, `done`, `remove` without `force` (deleting clean `companion/<parent-name>` branch).

### 🔄 Migration & Compatibility Strategy
- **Compatibility Mode**: `Clean Break` (Default)
- **Fallback Inventory**: `None (Clean Break)` *(Non-AAPP repositories keep `checkout`, `worktree`, and `clone` topologies.)*

---

## 🔨 3. Implementation Steps & Execution Checklist

### Phase 1: Shared Helpers (Kit Links, Active Plans Reader, Guard Delegation)
- [ ] Task 1.1: Generalize `link_kit` in `lib/AAPP/Plan.pm` to accept explicit `$primary_root` and `$common_dir`.
- [ ] Task 1.2: Add a folder-taking active-plans reader in `lib/AAPP/State.pm` for offline inspection of a companion's `.plans/current/`, and an optional folder for the development-branch lookup (`lib/AAPP/State.pm`, `lib/AAPP/Issue.pm`).
- [ ] Task 1.3: Update `lib/AAPP/Hooks/WriteGuard.pm` so companion guard delegation covers both the hosted worktree path and the companion's primary root (covering `<companion-primary>/.workspace/P<n>`).
- [ ] Task 1.4: Update `wt_request` in `lib/AAPP/Plan.pm` so `start` and `freeze-start` from a hosted companion worktree always create a plan worktree; test in `t/verb/plan/start.t`.

### Phase 2: Companion Add / Remove / Status & Main Briefing
- [ ] Task 2.1: Add `.agents/PROJECT.MD` `## Companions` reader/writer (editing only that section, refusing dirty `PROJECT.MD`), `<parent-name>` normalizer/collision check, and mismatch detector in `lib/AAPP/Runner/Companion.pm`.
- [ ] Task 2.2: Update `lib/AAPP/Runner/Companion/Add.pm` to host AAPP repos at `<parent-primary>/.workspace/companion/<name>` on `companion/<parent-name>` (cut/ff from companion's dev branch), link kit folders, write two-way git config, handle opt-in `track` + `parent <name>`, and roll back cleanly on failure.
- [ ] Task 2.3: Update `lib/AAPP/Runner/Companion/Remove.pm` to count `<dev-branch>..HEAD` for hosted companions, delete clean `companion/<parent-name>` (keep & name under `force`), unset both git configs, and clean tracked `PROJECT.MD` lines if present.
- [ ] Task 2.4: Split side-effect-free `companion_read` from `post-companion-status` in `lib/AAPP/Runner/Companion/Status.pm`, and render the parent `Companions` block, companion `Parent:` line, and mismatch notices in `lib/AAPP/Runner/Status.pm` (text & JSON).
- [ ] Task 2.5: Add the companion working-rules sentence to `templates/seeds/AGENTS.md`.

### Phase 3: Tests & Documentation
- [ ] Task 3.1: Update and add all §2.5 test cases in `t/verb/companion.t`, `t/verb/status.t` and `t/core/output_json.t`.
- [ ] Task 3.2: Update `lib/docs/verbs/companion.md`, `lib/docs/verbs/status.md`, `lib/docs/verbs/plan.md`, `MANUAL.md`, `docs/reference/02-cli-commands-and-verbs.md`, `docs/reference/17-companion-development.md`, `docs/reference/03-configuration-matrix.md`, `docs/reference/08-output-json.md`, and `CHEATSHEET.md`.
- [ ] Task 3.3: Update `ARCHITECTURE.md` and `.agents/CODEMAP.md` for the generalized kit-link helper, companion guard delegation, and status integration.
- [ ] Task 3.4: Run the changed test files, then the full `aapp test`, on the committed work; verify `CHANGELOG.md`.

---

## 💥 4. Blast Radius & System Boundaries

### 📂 Target Files (Modifications & Additions)
> **Rule for Execution Agent:** You are strictly forbidden from modifying any files outside of this explicit list without prior human approval.
- [ ] `lib/AAPP/Plan.pm` -> Generalize `link_kit` for explicit repo root and common git dir; `wt_request` always makes a plan worktree from a hosted companion folder.
- [ ] `lib/AAPP/Issue.pm` -> `issue_dev_branch` takes an optional repository folder.
- [ ] `lib/AAPP/State.pm` -> Add folder-taking active-plans reader for offline companion inspection; optional folder for `dev_branch` and `branch_ref`.
- [ ] `lib/AAPP/Hooks/WriteGuard.pm` -> Delegate guard checks for both hosted companion worktree and companion primary root.
- [ ] `lib/AAPP/Runner/Companion.pm` -> Add `PROJECT.MD` `## Companions` reader/writer, `<parent-name>` normalizer, two-way config helpers, and mismatch detector.
- [ ] `lib/AAPP/Runner/Companion/Add.pm` -> Host AAPP companions at `<parent-primary>/.workspace/companion/<name>` on `companion/<parent-name>`, opt-in `track` and `parent <name>`, transactional rollback.
- [ ] `lib/AAPP/Runner/Companion/Remove.pm` -> Count `<dev-branch>..HEAD`, delete clean `companion/<parent-name>` (keep & name under `force`), clean two-way config and tracked `PROJECT.MD`.
- [ ] `lib/AAPP/Runner/Companion/Status.pm` -> Split read-only `companion_read` from `post-companion-status` hook; collect active plans and mismatch notices.
- [ ] `lib/AAPP/Runner/Status.pm` -> Render parent `Companions` block, companion `Parent:` line, and mismatch notices in `aapp status` (text and JSON).
- [ ] `templates/seeds/AGENTS.md` -> Add one sentence stating work in a companion folder follows that companion's own `.agents/AGENTS.md` and `aapp` commands.
- [ ] `t/verb/companion.t` -> Reverse/update existing tests and add §2.5 test inventory (reused branch, parent-name collision, guard delegation, `track`, full user flow).
- [ ] `t/verb/status.t` -> Add tests for parent `Companions` block, companion `Parent:` line, zero hook side effects, and mismatch notices.
- [ ] `t/verb/plan/start.t` -> Test that `start` from a hosted companion folder makes a plan worktree.
- [ ] `t/core/output_json.t` -> Cover `companions` and `parent` of `status json`.
- [ ] `lib/docs/verbs/plan.md` -> Contract of `start` and `freeze-start` from a hosted companion folder.
- [ ] `MANUAL.md` -> Update the companion chapter's summary line.
- [ ] `lib/docs/verbs/companion.md` -> Update verb contract for hosted AAPP worktrees, `track`, and `parent <name>`.
- [ ] `lib/docs/verbs/status.md` -> Document `Companions` section, `Parent:` line, and mismatch notices.
- [ ] `docs/reference/02-cli-commands-and-verbs.md` -> Update `aapp companion` and `aapp status` entries.
- [ ] `docs/reference/17-companion-development.md` -> Document redesigned companion workflow, hosted worktrees, branch rule, and opt-in `PROJECT.MD` links.
- [ ] `docs/reference/03-configuration-matrix.md` -> Document `aapp.companionParent.<name>.path`.
- [ ] `docs/reference/08-output-json.md` -> Document `companions` and `parent` fields in `aapp status json`.
- [ ] `CHEATSHEET.md` -> Update companion rows and settings.
- [ ] `ARCHITECTURE.md` -> Update companion topology, kit-link helper, and guard delegation architecture.
- [ ] `.agents/CODEMAP.md` -> Update ownership entries for companion helpers, active-plans reader, and status integration.

### 🛑 Out of Bounds (Do Not Touch)
- [ ] `.githooks/` -> Guard Section 2 self-protected.
- [ ] `.agents/skills/aapp-*` -> Guard Section 2 self-protected.
- [ ] `lib/AAPP/Config.pm` -> `%UPPER_ALLOWLIST` is for system/user config only, not local companion paths.

### Amendments
- **DEV-1** 2026-12-28 · `lib/AAPP/Runner/Companion/Add.pm` · track with a URL source is not refused: it records the parent's Companion line as for every non-AAPP companion, as the answer to Question 4 says.
- **DEV-2** 2026-12-28 · `lib/AAPP/Runner/Status.pm` · One repository can be the companion of several parents, so aapp status prints one Parent: line per parent and status json holds a list, parents, not one parent field.
- **DEV-3** 2026-12-28 · `lib/AAPP/Runner/Companion/Add.pm` · A hosted companion also records aapp.companion.<name>.root, the companion's primary checkout: once the hosted folder is gone nothing else names it. add takes over a registration whose folder is missing, as the mismatch notice tells the user to.
- **DEV-4** 2026-12-28 · `lib/AAPP/Runner/Companion.pm` · Ahead and behind of a hosted companion count against its development branch: companion/<parent-name> has no upstream, so 0/0 would hide work that has not landed.

---

## ❓ 5. Open Questions (Optional / Gate)
*List ONLY genuine, unresolved decisions requiring human input when drafting — do not invent already-decided questions or answer them yourself.*
*Once the developer answers a question, **do NOT delete it**: mark it resolved (`* [x] **Question N:** ... — **Decision:** <decision taken>`) so the decision trail stays in the plan.*
* [x] **Question 1 (Companion parent config key):** What git config key in the companion repository should hold the parent repository's local path (e.g. `aapp.companionParent.<name>.path` or `aapp.companion.parent.<name>.path`)? — **Decision:** `aapp.companionParent.<name>.path`.
* [x] **Question 2 (Hosted worktree branch rule):** Git forbids checking out the same branch in two worktrees of the same repo. When `aapp companion add <name> <path>` mounts an AAPP companion at `.workspace/companion/<name>`, should it cut a dedicated branch (e.g. `companion/<parent-name>`) from the companion's working branch, or require that the companion's working branch is not currently checked out in its primary checkout? — **Decision:** Cut `companion/<parent-name>`, always from the companion's developing branch (resolved from the companion's `aapp.devBranch`, falling back to its default working branch when none exists).
* [x] **Question 3 (Companion's own `aapp status`):** What should the companion's own `aapp status` show about its parent — a one-line `Parent: <name> (<path>)` header plus mismatch warnings, or mismatch warnings only? — **Decision:** Show a one-line `Parent: <name> (<path>)` header plus mismatch warnings (exit 0).
* [x] **Question 4 (Non-AAPP companions):** Should non-AAPP companions keep today's `checkout`, `worktree`, and `clone` modes unchanged (and optionally still record `* **Companion:** <name>` in the parent's `.agents/PROJECT.MD`)? — **Decision:** Keep today's `checkout`, `worktree`, and `clone` modes unchanged for non-AAPP companions, recording `* **Companion:** <name>` in the parent's `.agents/PROJECT.MD` when `track` is passed.

---

## 📦 6. Change Log & Refinement History
* **2026-12-28:** Commit Mode switched to microcommits (config) for 8226cade.
* **2026-12-28:** Plan frozen and activated into ⚡ In Development via freeze-start.
* **2026-12-27:** Plan initialized via `aapp draft companion-redesign`.
* **2026-12-27:** Authored blueprint for hosted AAPP companion worktrees, portable two-way `PROJECT.MD` + local git config links, `aapp status` companion visibility and mismatch warnings, and four open questions.
* **2026-12-27:** Resolved Question 1: companion stores parent path under `aapp.companionParent.<name>.path`.
* **2026-12-27:** Resolved Question 2: hosted AAPP companion worktree uses branch `companion/<parent-name>`, always cut from the companion's developing branch.
* **2026-12-27:** Resolved Question 4: non-AAPP companions keep `checkout`, `worktree`, and `clone` modes unchanged, with parent-side `PROJECT.MD` entry.
* **2026-12-27:** Resolved Question 3: companion's own `aapp status` prints a one-line `Parent: <name> (<path>)` header plus mismatch warnings. All §5 open questions are now resolved.
* **2026-12-27:** Carried RFC review decisions D1–D8 (C1–C12) into §1–§4: kept standard plan worktree placement with `WriteGuard.pm` primary-root delegation, forced plan worktrees on `start` from hosted companions, fast-forward/refuse on reused `companion/<parent-name>`, `<dev-branch>..HEAD` unmerged check + branch cleanup on `remove`, opt-in `track` for `PROJECT.MD` with `add`-only notice, `<parent-name>` normalization + collision check, side-effect-free `companion_read`, primary-checkout path resolution, transactional rollback, dropped `Config.pm`, and added `State.pm`, `Start.pm`, `WriteGuard.pm`, `CHEATSHEET.md`, `02-cli-commands-and-verbs.md`, and §2.5 test inventory.
* **2026-12-28:** Checked against the code: the forced plan worktree moves to `AAPP::Plan::wt_request` (shared by `start` and `freeze-start`; `Start.pm` dropped), the development-branch lookup takes a folder (`Issue.pm` added), refusals for `track` and `parent` where they mean nothing, and the missing tests, contract and `MANUAL.md` added to §4.
