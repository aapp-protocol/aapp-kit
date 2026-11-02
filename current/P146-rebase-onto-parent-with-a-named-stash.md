# 🗺️ Plan P-146: Rebase Onto Parent With A Named Stash
* **Created:** 2026-11-01 | **Last Refined:** 2026-11-01
* **Target Issue / Milestone:** P-111 (Perl port of the kit)
* **Plan ID:** P-146
* **Changelog:** Changed: plan branches are rebased onto their parent by the kit, the work set aside as a named stash and put back by its id; hints name the kit command, never `git rebase --autostash`
* **Commit Mode:** microcommits
* **Changelog Mode:** plan
<!-- The plan's single CHANGELOG.md entry: `<Added|Changed|Fixed>: <one line>`. `aapp draft` pre-fills it
     from the title; reword it and pick the section while refining. `aapp commit` writes it into
     CHANGELOG.md on the plan's first code commit; `aapp freeze` refuses a missing or malformed field. -->
* **Status:** 🟣 Under Review
* **Base:** none
* **Group:** P-111
* **Commits:** none
<!-- AAPP-PROTOCOL:START v0.9.0 -->
<!-- DO NOT EDIT THIS BLOCK DIRECTLY - IT IS MANAGED BY AAPP INIT. PLACE CUSTOMIZATIONS OUTSIDE. -->
<!-- Status must be exactly ONE of: 🟣 Under Review | 📝 Refining | 🔷 Frozen | ⚡ In Development | 🟥 BLOCKED | ✅ Done
     The pre-commit hook and write-guard read this line. A 🔷 Frozen plan is an approved backlog
     specification. A ⚡ In Development plan enforces the locked blast radius during implementation.
     A plan whose Status says BLOCKED grants no commit rights at all. A ✅ Done plan is archived in
     .plans/done/ and records terminal completion in the archive ledger. -->
<!-- * **Blocked On:** #<num>        <- written by verbs: 'aapp issue hotfix' or 'aapp refine <id> blocked <num>' adds it; 'aapp issue close' removes it -->
<!-- * **Emergency Hotfixes:** #<num> <- append-only, written by 'aapp issue hotfix'; more than aapp.maxEmergencyHotfixes blocks the plan for good -->
<!-- * **Also Closes:** #<n>, #<m>  <- written by 'aapp refine <id> closes <num> [remove]': further issues this plan sorts; 'aapp done' closes them with the plan's commit -->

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
A plan branch takes fixes from its parent branch by rebase only. Today the kit hands that step to the person: about fifteen places print or document `git rebase --autostash <parent>` (`issue close`'s "Next:" line, commit's amendment landing, `plan` integrate, `AGENTS.md`, the `aapp-start` and `aapp-done` skills, `docs/reference/`).

For a novice and for autonomous multi-plan agents, this is unsafe:
- `--autostash` leaves untracked files out.
- Git's stash stack (`refs/stash`) is repository-global, shared across all active worktrees. When multiple active plans rebase concurrently, uncoordinated stashes risk `.git/refs/stash.lock` contention, index shifting, or cross-worktree stash contamination.
- When an autostash does not re-apply cleanly, Git drops it into the global stash list under the generic name `autostash`; nothing identifies which plan it belongs to, and external commands like `git stash clear` or `git stash pop` in another worktree can destroy it.
- `--index` restore is fragile and fails completely when rebased code collides with staged entries, even if working-tree changes would apply cleanly.
- The user is given a bare git command, violating the "one command per user action" principle.

Goal: one robust kit routine (`AAPP::Plan::rebase_onto_parent`) performs the rebase. It performs pre-flight checks, skips stashing if clean, sets dirty work aside as a named stash protected by a dedicated kit ref (`refs/aapp/stash/<plan-id>`), rebases, restores work with an `--index` fallback, preserves conflict markers for agent/developer resolution, and cleans up only after successful application. Every caller (resume, integrate, amendment landing) uses it, and every hint names the kit command.

This plan works on the Perl side only. It runs after P-119 (`aapp plan` words) and P-120 (`commit`), whose modules it changes; the bash sites go with P-122.

---

## 2. Technical Blueprint

### The routine: `AAPP::Plan::rebase_onto_parent($worktree, $parent, $plan_id)`

1. **Pre-Flight Checks:**
   - **Interrupted Rebase Detection:** Check if `.git/rebase-merge` or `.git/rebase-apply` exists in `$worktree` (or `$worktree/.git/` in linked worktrees). If so, fail closed with diagnostic: an unfinished rebase is in progress; return `RETURN_FAIL`.
   - **Ancestry Check:** Test `git merge-base --is-ancestor <parent> HEAD`. If true, the branch already contains the parent's tip → return `RETURN_OK`, nothing touched.

2. **Dirty Tree Detection & Dedicated Ref Pinning:**
   - Run `git status --porcelain` in `$worktree`. If completely clean (no unstaged, staged, or untracked changes), record `$stashed = 0` and proceed directly to Step 3.
   - If dirty:
     - Push stash with lock-retry loop on `.git/refs/stash.lock` (up to 5 attempts with exponential backoff 0.1s..0.5s):
       ```bash
       git stash push -u -m "<prefix>-<plan_id>-<UTC stamp>"
       ```
       The prefix (`aapp-rebase`) is defined in `AAPP::Constants`.
     - Read the new stash commit SHA immediately (`git stash list --format='%H %gs'`, matching the exact message).
     - Pin the commit SHA to a dedicated Git ref:
       ```bash
       git update-ref refs/aapp/stash/<plan_id> <commit-sha>
       ```
       This dedicated ref ensures the commit object is immutable, immune to `git stash clear` or global stash pops from other sessions, and requires zero list scanning.
     - The kit's own symlinks (`@KIT_LINKS`) are in `.git/info/exclude`, so `-u` leaves them untouched (verified by test). Record `$stashed = 1`.

3. **Rebase Execution:**
   - Run `git rebase <parent>` (no `--autostash`).
   - If the rebase stops on a conflict:
     - Abort the rebase: `git rebase --abort`. The plan branch is restored to its exact pre-rebase tip.
     - If `$stashed`: restore the stash via Step 4 so uncommitted work remains intact.
     - Report the rebase conflict loudly with the conflicting commits and target files.
     - Return `RETURN_FAIL`.

4. **Put Back with `--index` Fallback:**
   - If `$stashed == 0`, proceed to Step 5.
   - If `$stashed == 1`:
     - Attempt restoration with index state: `git stash apply --index <commit-sha>`.
     - If `--index` fails due to index conflict but the working tree is clean, fallback to standard apply: `git stash apply <commit-sha>`.
     - If apply succeeds cleanly, proceed to Step 5.
     - If apply conflicts, proceed to Step 6.

5. **Clean Removal:**
   - Once the stash has applied cleanly:
     - Delete the dedicated ref: `git update-ref -d refs/aapp/stash/<plan_id>`.
     - Look up `<commit-sha>` in `git stash list` to identify its current `stash@{n}` index (safely accounting for concurrent pushes/drops in other worktrees) and drop it: `git stash drop stash@{n}`.
   - Return `RETURN_OK`.

6. **Apply Conflict Handling:**
   - Do **NOT** wipe or reset the worktree. Leave the conflict markers in place in `$worktree` so the developer or autonomous agent can inspect and resolve them directly in their declared Target Files.
   - Keep the dedicated ref `refs/aapp/stash/<plan_id>` active as an emergency backup.
   - Emit a clear diagnostic naming the conflicting files, the preserved stash ref, and the command to finalize recovery once conflicts are resolved.
   - Return `RETURN_FAIL`.

---

### Callers
- **Resume:** `aapp plan resume <id>` (and default `aapp plan start <id>` on an active plan in `⚡ In Development`) rebases its worktree onto the plan's `* **Base:**` parent through `rebase_onto_parent`.
- **Integrate:** `aapp done` with `aapp.autoRebase true` rebases through `rebase_onto_parent`; with `false` its refusal names the resume command, not raw git.
- **Amendment Landing:** `aapp commit ... amendment <n>` landing an approved amendment on the parent branch rebases the requester's worktree through `rebase_onto_parent`; notification lines for sibling members instruct them to run the resume command.

### Hints and documents
`AAPP::Issue::report_unblocked` ("Next: … rebase the plan branch …"), integrate and commit refusals, `templates/AGENTS.md`, `templates/skills/aapp-start/SKILL.md`, `templates/skills/aapp-done/SKILL.md`, `docs/reference/10-integration-and-rebase.md` and `docs/reference/03-configuration-matrix.md` name the kit command only.

### 🔄 Migration & Compatibility Strategy
- **Compatibility Mode**: `Clean Break`
- **Fallback Inventory**: `None (Clean Break)`

---

## 🔨 3. Implementation Steps & Execution Checklist

### Phase 1: The Routine
- [ ] Task 1.1: Add `AAPP_REBASE_PREFIX` and `AAPP_STASH_REF_PREFIX` (`refs/aapp/stash/`) constants to `lib/AAPP/Constants.pm`.
- [ ] Task 1.2: Implement `rebase_onto_parent` in `lib/AAPP/Plan.pm` (Steps 1–6 of §2):
  - Pre-flight interrupted rebase check and ancestry no-op.
  - Clean tree detection (no-op stashing when working tree has no uncommitted changes).
  - Lock-retry loop for `git stash push -u` against `.git/refs/stash.lock`.
  - Dedicated ref pinning via `git update-ref refs/aapp/stash/<plan_id>`.
  - Rebase execution with clean abort on conflict.
  - Stash restore with `--index` fallback to standard apply.
  - Safe drop and ref deletion on clean apply; preserve conflict markers and backup ref on apply conflict.
- [ ] Task 1.3: Contract lines in `lib/docs/core/integrate.md` and tests in `t/core/integrate.t`:
  - Clean rebase with no uncommitted work (no stash pushed, no ref created).
  - Rebase carrying dirty unstaged and untracked files.
  - Multi-worktree concurrent stash push lock-retry.
  - Kit symlinks (`@KIT_LINKS`) excluded from stash.
  - Rebase conflict clean abort restoring original branch state.
  - `--index` fallback test when staged changes conflict.
  - Apply conflict preserves conflict markers on disk and leaves backup ref intact.

### Phase 2: Callers and Hints
- [ ] Task 2.1: The resume command (`aapp plan resume <id>` and `aapp plan start <id>` on active plan) executes `rebase_onto_parent`.
- [ ] Task 2.2: `done` integrate (`aapp.autoRebase`) and refusal messages use the routine and resume command.
- [ ] Task 2.3: `commit ... amendment <n>` landing and member notification lines use the routine and resume command.
- [ ] Task 2.4: `AAPP::Issue::report_unblocked` names the resume command.

### Phase 3: Verification & Documentation
- [ ] Task 3.1: Run full test suites (`aapp test strict`, `t/test-run strict`) and `perl -c` on every changed module.
- [ ] Task 3.2: `templates/AGENTS.md`, `aapp-start`, `aapp-done` skills, and `docs/reference/` pages name the resume command; eliminate all remaining references to `git rebase --autostash`.
- [ ] Task 3.3: `ARCHITECTURE.md` and `.agents/CODEMAP.md` changes go into P-111's `## Architecture & Codemap` section.
- [ ] Task 3.4: Verify `CHANGELOG.md` updates and run syntax/build checks.
- [ ] Task 3.5: Log every finding outside Target Files as an issue (`aapp issue log`).

---

## 💥 4. Blast Radius & System Boundaries

### 📂 Target Files (Modifications & Additions)
> **Rule for Execution Agent:** You are strictly forbidden from modifying any files outside of this explicit list without prior human approval.
>
> **Authoring rule:** the **first** `backticked path` on a line is the target. Everything after it is prose.
- [ ] `lib/AAPP/Constants.pm` -> The rebase stash prefix and dedicated ref prefix constants.
- [ ] `lib/AAPP/Plan.pm` -> `rebase_onto_parent` implementation.
- [ ] `lib/AAPP/Issue.pm` -> `report_unblocked` names the resume command.
- [ ] `lib/AAPP/Runner/Plan/Start.pm` -> Resume command handling (`resume` and `start` on active plan).
- [ ] `lib/AAPP/Runner/Plan/Done.pm` -> Integrate's rebase and refusal using routine.
- [ ] `lib/AAPP/Runner/Commit.pm` -> Amendment landing's rebase and notification lines.
- [ ] `lib/docs/core/integrate.md` -> Contract lines for `rebase_onto_parent`.
- [ ] `t/core/integrate.t` -> Unit and integration tests for `rebase_onto_parent`.
- [ ] `lib/docs/verbs/plan.md` -> Resume command contract.
- [ ] `lib/docs/verbs/commit.md` -> Landing contract naming the resume command.
- [ ] `templates/AGENTS.md` -> Rebase instructions naming the resume command.
- [ ] `templates/skills/aapp-start/SKILL.md` -> Resume step naming the resume command.
- [ ] `templates/skills/aapp-done/SKILL.md` -> Pre-done rebase naming the resume command.
- [ ] `docs/reference/10-integration-and-rebase.md` -> Documentation and examples.
- [ ] `docs/reference/03-configuration-matrix.md` -> `aapp.integrate` / `aapp.autoRebase` configuration text.

### 🛑 Out of Bounds (Do Not Touch)
- [ ] `lib/*.sh` -> The bash sites retire with P-122; not changed here.

---

## ❓ 5. Open Questions (Optional / Gate)
* [x] **Question 1:** Which command resumes a plan with the rebase? Decided: `aapp plan resume <id>` with `aapp plan start <id>` on an active plan as an alias.
* [x] **Question 2:** How is a kept stash recovered after an apply conflict? Decided: Working tree preserves conflict markers directly for immediate resolution; dedicated ref `refs/aapp/stash/<plan-id>` is preserved as an emergency backup until conflict resolution is finalized.
* [x] **Question 3:** Rebase conflict behavior? Decided: Rebase aborts cleanly (`git rebase --abort`) restoring the branch to its initial pre-rebase tip and re-applying any stashed local work, reporting conflicting commits and files loudly.

---

## 📦 6. Change Log & Refinement History
*Tracks how the plan evolved across sessions.*
* **2026-11-02:** Refined blueprint: added clean worktree no-op, lock-retry for concurrent multi-worktree stashes, dedicated ref pinning (`refs/aapp/stash/<id>`), index fallback on apply, and preserved conflict markers on apply conflict; resolved Open Questions 1–3.
* **2026-11-01:** Drafted: one kit routine rebases a plan branch with a named stash; hints name the kit command.
<!-- An implementation review adds `## 🔍 7. Implementation Review` (findings, `aapp review flag`) and
     `## 🧩 8. Review Fixes` (the implementer's answers, `aapp review fix`) here, written on first use.
     Neither is written by hand; `aapp review check <id>` lists what is still open (exit 1), so a
     `pre-done` gate can refuse a plan with open findings or unticked fixes. -->
