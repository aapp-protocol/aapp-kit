# 🗺️ Plan P-185: Refine To Freeze Recipe
* **Created:** 2026-11-22 | **Last Refined:** 2026-11-22
* **Target Issue / Milestone:** none
* **Plan ID:** P-185
* **Changelog:** Added: cookbook recipe on refining a large plan until it is ready to freeze, with a worked example
* **Commit Mode:** microcommits
* **Changelog Mode:** plan
* **Status:** ✅ Done
* **Base:** `06f0ba93` (develop)
* **Worktree:** .workspace/P185 (plan/P185-refine-to-freeze-recipe)
* **Commits:** `178b78e1`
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
P-180 (plan-document write lock) was a large plan: 65 tasks in 9 phases and about 47 Target Files. It went from freeze to its last phase in one evening, with no amendment requests and two recorded deviations. The approach used to refine it is worth keeping: it is a repeatable way to bring any large plan to freeze.

The cookbook has no recipe for refining a single plan. "Planning a Plan Group" covers splitting work across plans; "Failure-First TDD Workflows" covers declaring tests. This plan adds a Track 3 recipe that teaches the refining approach as general practice, with P-180's figures as a worked example.

The source material is the local note `.plans/pickup/p180-planning-walkthrough.md`, which is not tracked. The recipe is written fresh from it for adopters. It never links the note.

---

## 2. Technical Blueprint

### 2.1 Where it goes
- **New file:** `docs/recipes/workflows/refining-a-plan-to-freeze.md`.
- **Catalogue:** `COOKBOOK.md`, Track 3 (Advanced Lifecycle Workflows), as item 5 after "Planning a Plan Group", labelled `Advanced`.
- **Protocol name:** `COOKBOOK.md`'s opening line expands AAPP as "Agent-Assisted Planning Protocol"; `README.md`, `MANUAL.md` and `ARCHITECTURE.md` say "Asymmetric Agent Planning Protocol". The cookbook line takes the correct name.
- **Cross-links:** the recipe's Related References name "Planning a Plan Group" and "Failure-First TDD Workflows". "Planning a Plan Group" gains one line in its Related References pointing back to the new recipe.

### 2.2 Shape
The recipe follows the existing recipe format (`planning-a-plan-group.md` is the model):
- **Front matter:**
  - `title: "Refining a Plan to Freeze"`;
  - `description`: one line;
  - `category: "workflows"`;
  - `difficulty: "advanced"`;
  - `tags: [planning, refining, freeze, inventory, testing, review]`.
- **Sections:** `# 🍳 Recipe: Refining a Plan to Freeze`, `## 🎯 Goal`, `## 📋 Prerequisites`, `## 🛠️ Step-by-Step Instructions`, `## 💡 Why It Works`, `## ⚠️ Critical Invariants & Gotchas`, `## 🔗 Related References`, `## 🧭 Continuous Navigation`.

### 2.3 Content
**Each step is general first.** It says what to do, which `aapp` commands it uses, and why it matters. Then a short `> **Worked example (P-180):**` block gives the figures for that step.

The steps, in order and weighted as the planning showed:
1. **Check readiness against the code before freezing.** Ask whether the plan is ready, not to freeze it. The freeze gate checks form (open questions, Target Files syntax); only a check against the code shows whether callers, writers, defaults and targets agree with the plan. Example: the gate would have passed, and the check found six gaps.
2. **Correct one point per prompt, with its reason.** The agent restates the design after each correction; the next correction starts from that restatement. The reason carries the design further than the correction. Example: "so one command's edits never ride along in another's commit" turned a short write lock into a lease held until commit.
3. **Take a full inventory; leave no tie-breaking to implementation.** List every site the change touches, with file and line; unify on one implementation of each operation, one setting and one recovery path. Example: every write of a plan file, in five operations, including stray writers.
4. **Log bad code found along the way as issues that land first.** `aapp issue log`, then queue and fix before the plan starts; the plan keeps only its own job. Example: four places where the kit ran itself as a subprocess became four issues, fixed before start, which also kept the timing baseline clean.
5. **Take a test inventory before freezing; attach each test to its task.** New tests by name, existing tests that change or are removed, and tests checked and kept, each with its reason. Each test goes on the task it proves; a phase is done when its tests and all earlier phases' tests pass; the last phase only checks that every test exists. Marked as the step with the most value: every existing test is a caller of the changed code. Example: 37 new, 4 altered, 1 removed; three design holes found that no earlier step had caught.
6. **Pause, then compare before and after.** Leave the plan for a while (overnight works), then ask the agent how the plan differs from its first proposal and whether it improved, naming gains and costs. The plan lives in git, so every settled point survives the pause, whether a night or a weekend; the only rush is to get the design right, not to start implementing. Example: the comparison showed the first proposal would not have prevented the problem it was written for.
7. **Run one review round and check each finding against the code.** A second agent reviews the finished plan; each finding is verified before it goes in; answering the review often turns up more. Example: four findings accepted, and two more found by the planning agent while answering.

**Commands and settled points.** Each settled point is committed with `aapp plan commit <id> "<what changed>"`. Unsettled points go in §5 as open questions, so `aapp freeze` refuses until they are answered. Before freezing, the plan is refreshed against neighbouring plans settled after it (`aapp plan conflict-check` where Target Files overlap).

**Why It Works.** It opens with the protocol's name, *Asymmetric Agent Planning Protocol*: effort goes into the design first, and implementation follows a settled plan. Settled design is committed, so time spent on it is never lost, and implementation runs fast because nothing is left to decide (P-180: 65 tasks landed in one evening). The section then separates what carries over from what was particular to the example. In P-180 the design changed mid-way because the developer had a better idea than the one presented; plain-words explanations exposed the agent's model so it could be corrected. That part does not carry over to every plan: often the agent's first or second proposal is good. What carries over is step 2.

**Gotchas:**
- A plan that passes the freeze gate is not thereby ready.
- A finding outside the plan's job is an issue, not a new task.
- Commit only settled points, never in the middle of a disagreement.
- A test inventory that skips the tests that stay unchanged misses the callers that break.

### 2.4 Writing rules
- **Generic to any adopter:** no paths or rules specific to this repository in the steps. P-180's figures appear only in the example blocks.
- **No vendor or agent names:** "the planning agent" and "a second agent".
- **No commit hashes, dates or issue numbers:** they go stale.
- **Only real commands:** every `aapp` command named exists in `CHEATSHEET.md` at implementation time.
- **Short sentences and lists**, matching the other recipes.

### 🔄 Migration & Compatibility Strategy
- **Compatibility Mode**: `Clean Break` (Default)
- **Fallback Inventory**: `None (Clean Break)`

---

## 🔨 3. Implementation Steps & Execution Checklist

### Phase 1: The recipe
- [x] Task 1.1: Write `docs/recipes/workflows/refining-a-plan-to-freeze.md` per §2.2–§2.4: front matter, Goal, Prerequisites, the seven steps each with its worked-example block, Why It Works, Gotchas, Related References, Continuous Navigation.
- [x] Task 1.2: Check every `aapp` command the recipe names against `CHEATSHEET.md` and `aapp help <verb>`.

### Phase 2: Catalogue and links
- [x] Task 2.1: Add the recipe to `COOKBOOK.md` Track 3 as item 5, with its `Advanced` label and a one-line description.
- [x] Task 2.2: Correct `COOKBOOK.md`'s opening line to "Asymmetric Agent Planning Protocol (AAPP)".
- [x] Task 2.3: Add a line to `docs/recipes/workflows/planning-a-plan-group.md`'s Related References pointing to the new recipe.

### Phase 3: Verification
- [x] Task 3.1: Check that every relative link in the new recipe and both edited files resolves.
- [x] Task 3.2: Run the kit's docs checks (`./aapp test strict quiet`) and confirm they pass.
- [x] Task 3.3: Log every finding outside the Target Files as an issue (`aapp issue log`); none stays in chat only.

---

## 💥 4. Blast Radius & System Boundaries

### 📂 Target Files (Modifications & Additions)
> **Rule for Execution Agent:** You are strictly forbidden from modifying any files outside of this explicit list without prior human approval.
>
> **Authoring rule:** the **first** `backticked path` on a line is the target. Everything after it is prose — the pre-commit hook ignores it, so naming another file in a description does *not* grant access to it. To add a second file, give it its own line. (`NEW FILE` and similar markers are skipped, so the path after them is used.)
- [ ] `NEW FILE` -> `docs/recipes/workflows/refining-a-plan-to-freeze.md` -> the recipe.
- [ ] `COOKBOOK.md` -> Track 3 item 5; the protocol's name in the opening line.
- [ ] `docs/recipes/workflows/planning-a-plan-group.md` -> one Related References line.

### 🛑 Out of Bounds (Do Not Touch)
- [ ] `lib/` -> no code changes; this is a docs plan.
- [ ] `MANUAL.md`, `README.md` -> the cookbook is their link to recipes already.

---

## ❓ 5. Open Questions (Optional / Gate)
*(None — design is fully specified)*

---

## 📦 6. Change Log & Refinement History
* **2026-11-22:** Plan implementation completed and archived to done/.
* **2026-11-22:** Plan frozen and activated into ⚡ In Development via freeze-start.
*Tracks how the plan evolved across sessions.*
* **2026-11-22:** Drafted: a Track 3 recipe on refining a plan to freeze, P-180 as the worked example.
* **2026-11-22:** Protocol name in the recipe (pause and Why It Works); `COOKBOOK.md` name corrected.
<!-- An implementation review adds `## 🔍 7. Implementation Review` (findings, `aapp review flag`) and
     `## 🧩 8. Review Fixes` (the implementer's answers, `aapp review fix`) here, written on first use.
     Neither is written by hand; `aapp review check <id>` lists what is still open (exit 1), so a
     `pre-done` gate can refuse a plan with open findings or unticked fixes. -->

