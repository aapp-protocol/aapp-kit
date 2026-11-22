# 🗺️ Plan P-174: Refine Compliance Checklist
* **Created:** 2026-11-19 | **Last Refined:** 2026-11-22
* **Target Issue / Milestone:** none
* **Plan ID:** P-174
* **Changelog:** Added: a refine checklist, written once into a plan's scratch file at draft; the digest, review and freeze skills read it through
* **Commit Mode:** microcommits
* **Changelog Mode:** plan
* **Status:** ✅ Done
* **Base:** `82ec6c37` (feature/agent-lifecycle-checklists)
* **Worktree:** .workspace/P174 (plan/P174-refine-compliance-checklist)
* **Group:** P-173
* **Commits:** `0e259d91`
<!-- AAPP-PROTOCOL:START v0.9.0 -->
<!-- AAPP-INVARIANTS v0.9.0 -->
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
> 9. **Execution Scratchpad (Optional Helper)**: Use `.plans/scratch/<plan-id>.md` as a shared working board when a task benefits from it—jotting notes, edge cases, or breaking a large §3 task into micro-tasks to resume across sessions or delegate to subagents (tick the §3 task only once its micro-tasks are verified). Check it when resuming if non-empty, and update its `Handoff State` before yielding. Out-of-scope findings still follow Invariant 5 at once, and anything that must last goes into the plan or a commit before done/abort removes the file; never cite the scratch file in a plan, a commit or the changelog.
> 10. **Project Rules**: Apply every rule in `.agents/PROJECT.MD` while implementing: its conventions, checks and documentation targets bind this plan as much as the invariants above.
<!-- AAPP-PROTOCOL:END -->

---

## 1. Context & Architectural Goal
Member 2 of group `P-173` (*Agent Lifecycle Checklists*), after `P-152`.

When drafting, refining, reviewing, or checking freeze-readiness of a plan, agents repeatedly miss project-wide rules (such as `PROJECT.MD`'s bare-token CLI rule and status-by-name rule), parent group `§2 Shared Decisions` (module layout, noun-level events, `Tests.pm` registration), or callers and tests affected by a clean break that are missing from `§4 Target Files`.

**Goal:** One canonical checklist in the kit, `templates/checklists/refine-checklist.md` (P-182's template home, read in place, never copied into a project), whose first check sends the agent to the project's own rules in `.agents/PROJECT.MD`. The kit writes it into the plan's scratch file (`.plans/scratch/<plan-id>.md`, P-152) at `aapp draft` and fresh again after every refine round, so every refining session, whatever it knows, runs the whole checklist; `aapp-digest`, `aapp-review` and `aapp-freeze` work through that file. What the checks find is written into the plan, where it survives the session.

---

## 2. Technical Blueprint

### 2.1 Canonical Checklist (`templates/checklists/refine-checklist.md`)
Author `templates/checklists/refine-checklist.md` (universal and stack-agnostic for any adopter repository, without protocol markers; in the kit only, read through `AAPP::Paths::template_path('checklists/refine-checklist.md')`; a project's own checks live in `.agents/PROJECT.MD`, which check 1 applies) covering five checks:
1. **`.agents/PROJECT.MD` compliance:** repository conventions (CLI/API argument style, status/state matching, error handling, and user/developer doc targets declared in `PROJECT.MD`).
2. **Group `§2 Shared Decisions` compliance** (when `* **Group:**` is set): shared module/file layout, shared event/hook conventions, and test registration rules declared by the parent group.
3. **`§4 Target Files` completeness & safety:**
   - Search the repository's source, tests, docs, and templates for every symbol, command, event, or file changed or removed (including sibling entrypoints, catalogs, and help/status hints) so all affected callers, contracts, and tests are in `§4`.
   - Record the tests the change touches as a test inventory in the plan: new, altered, checked and unchanged, each test with the task it belongs to, each test file in `§4`.
   - State explicitly which sibling commands/paths stay vs. move.
   - Verify zero Guard Section 2 self-protected paths (Pair 5).
4. **Internal consistency & concrete decisions:**
   - Cross-check `§1`, `§2`, `§3`, and `§4` for contradictions and vague target descriptions (every `§4` file maps to a concrete `§3` task).
   - Remove undecided hedges (`"if needed"`, `"or keep if..."`) — decide them in `§2`/`§4` or raise them in `§5 Open Questions`.
   - For group members: include `§3` tasks for any `P-<group>` `## Architecture & Codemap` updates, any `§2 Shared Decisions` conflicts (heading request or deviation), and any one-time migration of existing plans.
5. **Clean break & gate readiness:** no unlisted fallbacks in `§2`, and every `§5` Open Question resolved before freeze.

The checklist ends with an `## Audit Notes` section: where the agent records grep hits and audit results (check 3's callers and tests) before they become `§4` lines and test inventory. Its closing line: *this file is local and rewritten after every refine round; never cite it in the plan, a commit message or `CHANGELOG.md`; write what matters into the plan.*

### 2.2 The Checklist in the Scratch File
The scratch file (path from P-152's accessor in `AAPP::Paths`; local, git-ignored) holds the refine checklist from draft until `start`:
- **At `aapp draft`** (`lib/AAPP/Runner/Plan/Draft.pm`): written from `templates/checklists/refine-checklist.md` through `AAPP::Paths::template_path`, no exceptions: a group plan gets it too and keeps it through its development until its `done` or `abort` removes it (a group's `start` writes no skeleton; the file may later become the group's own board). A draft that cannot write it refuses before its commit. A draft that fails after writing it (its commit or a refusing `on-refine` handler) removes it with the plan: no failed draft leaves a scratch file behind.
- **After a refine round** (`lib/AAPP/Runner/Plan/Commit.pm`): an `aapp plan commit` of a plan in 🟣 Under Review or 📝 Refining that changed a design section (§1 Context, §2 Technical Blueprint, §3 Implementation Steps, §4 Blast Radius, §5 Open Questions, and a group plan's `## Architecture & Codemap`) rewrites it fresh once the commit landed: the round is recorded in the plan, and the next round runs the whole checklist again. A commit that only adds Change Log lines or touches the header is no round and leaves it.
  - **The sections changed** come from the reader the design lock already uses (`locked_change`'s walk of `AAPP::Git::Index::diff_text` with `$doc->section_of_line`), turned into one function that both callers reuse: it returns the sections a commit changes; the lock asks it for a section outside ticks and Change Log lines, this plan asks it for a design section.
  - **A missing file** (a plan drafted before this plan, or on another machine) is written by the plan's next `aapp plan commit` before `start`, round or not.
- **Never after `start`:** from `start` the file is the execution note board (P-152, which clears it there); `plan commit` of a plan in development never writes it. Other plan edits (`rename`, `closes`, `block`, `join`, `amend`) never write it.
- **Guides, not gates:** the kit writes the checklist; it does not check that it was worked through.

### 2.3 Skill Wiring
- **`templates/skills/aapp-digest/SKILL.md`**, **`templates/skills/aapp-review/SKILL.md`** (Step 2) and **`templates/skills/aapp-freeze/SKILL.md`:** one step: work through `.plans/scratch/<plan-id>.md` (the refine checklist, written by the kit) before committing a refinement, finishing a design review, or freezing; write what it finds into the plan.

### 🔄 Migration & Compatibility Strategy
- **Compatibility Mode**: `Clean Break` (Default)
- **Fallback Inventory**: `None (Clean Break)`

---

## 🔨 3. Implementation Steps & Execution Checklist
*Phased progression checklist. Mark tasks completed (`[x]`) as you progress so any interrupted or resumed session knows exactly where to pick up.*

### 🧪 Test inventory
**New:** `t/verb/plan/draft.t::test_draft_writes_refine_checklist`, `::test_draft_refuses_without_checklist`, `::test_failed_draft_leaves_no_checklist`, `::test_group_draft_writes_refine_checklist` (facts in `t/actions/E1.pm`); `t/verb/plan/commit.t::test_refine_round_rewrites_checklist`, `::test_change_log_commit_keeps_checklist`, `::test_missing_checklist_written`, `::test_commit_in_development_keeps_scratch`. Each sits on its task below.

**Altered:** none.

**Checked, unchanged**
| Test | Why it stays |
| :--- | :--- |
| `t/verb/plan/commit.t::test_commit_refuses_locked_section_edit` and the other design-lock cases | `locked_change` keeps its answers; only its section reader becomes a shared function (Task 1.3) |
| `t/verb/plan/commit.t::test_commit_stages_only_plan_and_stamps_group` | the scratch file is git-ignored (P-152's `scratch/` in `.plans/.gitignore`) and never staged |
| `t/verb/plan/draft.t` `porcelain` and `staged` facts (`test_named_draft_scaffolds_and_commits`, `test_commit_takes_only_its_paths`, `test_bare_draft_commits`) | the scratch file is ignored, so `git status --porcelain` stays as asserted; this relies on P-152 landing first |

### Phase 1: The Checklist and the Scratch File
- [x] Task 1.0: Right after `start`, from this plan's worktree: a heading request on P-173's `## Architecture & Codemap` (`aapp plan amend group P-173 request "<why>" heading "## Architecture & Codemap"`); once approved, the section changes:
  - `ARCHITECTURE.md` fence, the scratch file: *a group plan writes no skeleton: it keeps the refine checklist until its `done`* (this plan).
  - `ARCHITECTURE.md` fence, the protocol block, P-152 as landed: *a restart of a plan already ⚡ keeps a filled block and its scratch file and fills or writes only what is missing; `done` and `abort` empty it; a group or mini plan takes no block* (replacing *idempotent* and *`done` empties it*).
  - `.agents/CODEMAP.md` fence, `lib/AAPP/Doc/Plan.pm` and the protocol entry: `protocol_filled()` beside `protocol_fill` and `protocol_empty` (whether the one marker pair holds lines).
- [x] Task 1.1: Author `templates/checklists/refine-checklist.md` (`NEW FILE`, universal/stack-agnostic; ending with `## Audit Notes` and the never-cite line, §2.1) covering `PROJECT.MD`, group `§2 Shared Decisions`, `§4` search completeness + Pair 5, internal consistency, and clean-break/gate checks.
- [x] Task 1.2: `aapp draft` writes the checklist into the scratch file (§2.2), a group plan's draft included; a draft that cannot refuses before its commit; a draft that fails after writing it removes it. **Tests:** `t/verb/plan/draft.t::test_draft_writes_refine_checklist` (fact: the scratch file's text after action A010's draft), `t/verb/plan/draft.t::test_draft_refuses_without_checklist` (a new action with the checklist template unreadable), `t/verb/plan/draft.t::test_failed_draft_leaves_no_checklist` (a draft refused by an `on-refine` handler of kind `draft`: no plan, no scratch file), `t/verb/plan/draft.t::test_group_draft_writes_refine_checklist` (a group plan's draft), all recorded in `t/actions/E1.pm`.
- [x] Task 1.3: One function returning the sections a plan commit changes, from `locked_change`'s reader; `locked_change` reuses it. **Tests:** `t/verb/plan/commit.t` (the design-lock cases unchanged).
- [x] Task 1.4: `aapp plan commit` rewrites the checklist after a refine round, and writes a missing one before `start`; never in development. **Tests:** `t/verb/plan/commit.t::test_refine_round_rewrites_checklist`, `t/verb/plan/commit.t::test_change_log_commit_keeps_checklist`, `t/verb/plan/commit.t::test_missing_checklist_written`, `t/verb/plan/commit.t::test_commit_in_development_keeps_scratch`.

### Phase 2: Skill Wiring
- [x] Task 2.1: The step of §2.3 in `templates/skills/aapp-digest/SKILL.md`, `templates/skills/aapp-review/SKILL.md`, and `templates/skills/aapp-freeze/SKILL.md`.

### Phase 3: Verification
- [x] Task 3.1: `lib/docs/verbs/plan.md`: the checklist at `draft` and after a refine round, with the test lines.
- [x] Task 3.2: `MANUAL.md` (its Execution Invariants section): the scratch file holds the refine checklist from `draft`, rewritten after every refine round, until `start` makes it the execution skeleton.
- [x] Task 3.3: Run `./aapp test strict quiet` and verify `CHANGELOG.md` updates.
- [x] Task 3.4: Log every finding outside the Target Files as an issue (`aapp issue log`); none stays in chat only.

---

## 💥 4. Blast Radius & System Boundaries
*Defines exactly what files may be modified or created. Serves as a strict boundary wall for execution.*

### 📂 Target Files (Modifications & Additions)
> **Rule for Execution Agent:** You are strictly forbidden from modifying any files outside of this explicit list without prior human approval.
>
> **Authoring rule:** the **first** `backticked path` on a line is the target. Everything after it is prose — the pre-commit hook ignores it, so naming another file in a description does *not* grant access to it. To add a second file, give it its own line. (`NEW FILE` and similar markers are skipped, so the path after them is used.)
- [ ] `NEW FILE` -> `templates/checklists/refine-checklist.md` -> Canonical refine, design-review, and pre-freeze compliance checklist, in the kit's template home.
- [ ] `lib/AAPP/Runner/Plan/Draft.pm` -> Writes the checklist into the scratch file.
- [ ] `lib/AAPP/Runner/Plan/Commit.pm` -> The sections a commit changes (one function); rewrites the checklist after a refine round.
- [ ] `lib/docs/verbs/plan.md` -> Contract and test lines.
- [ ] `MANUAL.md` -> The scratch file's refine phase, from `draft` to `start`.
- [ ] `t/verb/plan/draft.t` -> The checklist at draft.
- [ ] `t/actions/E1.pm` -> Facts: the scratch file after A010's draft; a draft with the checklist template unreadable.
- [ ] `t/verb/plan/commit.t` -> The rewrite after a refine round.
- [ ] `templates/skills/aapp-digest/SKILL.md` -> Work through the scratch file during refinement.
- [ ] `templates/skills/aapp-review/SKILL.md` -> Work through the scratch file in Step 2 design review.
- [ ] `templates/skills/aapp-freeze/SKILL.md` -> Work through the scratch file before freeze.
- [x] `templates/skills/aapp-digest/SKILL.md` -> R2 (by P-182)
- [x] `lib/AAPP/Runner/Offline.pm` -> R11 (by P-174)
- [x] `t/verb/offline.t` -> R12 (by P-174)
- [x] `lib/docs/verbs/offline.md` -> R13 (by P-174)

### 🛑 Out of Bounds (Do Not Touch)
- [ ] `templates/documents/plan-template.md` -> Owned by `P-152`.

### Amendments
- R2 2026-11-22 · `templates/skills/aapp-digest/SKILL.md` · names templates/plan-template.md, moved to templates/documents/plan-template.md (by P-182, landed `9b7eab13`)
- **DEV-1** 2026-11-22 · `lib/AAPP/Runner/Plan/Draft.pm` · an offline draft writes no refine checklist (its id is temporary); offline sync writes it under the real id
- **DEV-2** 2026-11-22 · `lib/AAPP/Runner/Plan/Commit.pm` · the refine checklist is written once (draft, offline sync, or plan commit when missing) and never rewritten: a plain list, dated notes as leads; start replaces it; no design-section reader (Task 1.3 reverted)
- R11 2026-11-22 · `lib/AAPP/Runner/Offline.pm` · P-174: offline sync writes the refine checklist for a published draft under its real id (an offline draft's id is temporary) (by P-174, landed `0e259d91`)
- R12 2026-11-22 · `t/verb/offline.t` · P-174: offline sync's test that a published draft gets its refine checklist (by P-174, landed `0e259d91`)
- R13 2026-11-22 · `lib/docs/verbs/offline.md` · P-174: offline sync's behaviour and test lines for the refine checklist (by P-174, landed `0e259d91`)

---

## ❓ 5. Open Questions (Optional / Gate)
* [x] **Question 1 (reaching a template in the installed kit):** the kit writes the checklist into the plan's scratch file, a repository-relative path the skills name (§2.2); no lookup command. Decided 2026-11-22.

---

## 📦 6. Change Log & Refinement History
* **2026-11-22:** Plan implementation completed and archived to done/.
* **2026-11-22:** Plan activated into ⚡ In Development via start.
* **2026-11-22:** Plan activated into ⚡ In Development via start.
* **2026-11-22:** Plan locked and frozen into 🔷 Frozen via freeze.
*Tracks how the plan evolved across sessions.*
* **2026-11-19:** Plan initialized from `pickup.md`.
* **2026-11-19:** Refined blast radius and locked module boundaries.
* **2026-11-22:** Aligned with the template home (P-182): the checklist in the kit's `templates/checklists/`, read in place; no seeding, no `.new` drift; project checks in `.agents/PROJECT.MD`; Q1 open (how an agent reaches a kit template).
* **2026-11-22:** Test inventory (check 3 run for this plan); draft facts in `t/actions/E1.pm`.
* **2026-11-22:** The checklist ends with `## Audit Notes` and the never-cite line.
* **2026-11-22:** The checklist lives in the scratch file: written at draft, rewritten after each refine round (a plan commit changing a design section before `start`); skills work through it; Q1 decided.
* **2026-11-22:** Changelog line says what the plan adds; Target Issue none.
* **2026-11-22:** Group plans keep the checklist until done; a failed draft leaves no scratch file; MANUAL.md in targets.
* **2026-11-22:** Task 1.0: the heading request on P-173's Architecture & Codemap (the group checklist; P-152 as landed).
<!-- An implementation review adds `## 🔍 7. Implementation Review` (findings, `aapp review flag`) and
     `## 🧩 8. Review Fixes` (the implementer's answers, `aapp review fix`) here, written on first use.
     Neither is written by hand; `aapp review check <id>` lists what is still open (exit 1), so a
     `pre-done` gate can refuse a plan with open findings or unticked fixes. -->

