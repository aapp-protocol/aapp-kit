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

For a novice this is unsafe:
- `--autostash` leaves untracked files out.
- When the stashed work does not re-apply, git stores it in the stash list shared by every worktree and session, under the generic name `autostash`; nothing says which plan it belongs to.
- The user is given a bare git command, against "one command per user action".

Goal: one kit routine does the rebase. It sets the work aside as a named stash, rebases, puts the stash back by its exact id and removes it only once it applied. Every caller (the resume command, `done`'s integrate, commit's amendment landing) uses it, and every hint names the kit command.

This plan works on the Perl side only. It runs after P-119 (`aapp plan` words) and P-120 (`commit`), whose modules it changes; the bash sites go with P-122.

---

## 2. Technical Blueprint

### The routine: `AAPP::Plan::rebase_onto_parent($worktree, $parent, $plan_id)`
1. **Nothing to do:** the branch already contains the parent's tip → `RETURN_OK`, nothing touched.
2. **Set aside:** with uncommitted or untracked work, `git stash push -u -m "<prefix>-<plan_id>-<UTC stamp>"` in the worktree. The prefix (`aapp-rebase`) is a constant in `AAPP::Constants`. The new entry's commit id is read at once (`git stash list --format='%H %gs'`, the line with that exact message) and kept. The kit's own links (`@KIT_LINKS`) are in `info/exclude`, so `-u` leaves them alone; a test proves it.
3. **Rebase:** `git rebase <parent>`, without `--autostash`. A rebase that stops is aborted (`git rebase --abort`), so the branch is as it was, and the routine goes on to step 4 and reports the conflict.
4. **Put back:** `git stash apply --index <id>`, by the kept id, never by `stash@{n}`.
5. **Remove:** only after a clean apply. The entry's current `stash@{n}` is looked up again by its id (other sessions may have pushed or dropped entries meanwhile), then dropped.
6. **Apply conflict:** the stash is kept; the work in conflict is reset to the rebased tip, so the worktree holds no conflict markers. The kit names the stash and the one kit command that recovers it (§5 Q2). Returns `RETURN_FAIL`.

One implementation: the three callers below call it, and nothing else in the kit runs `git rebase` or `git stash` on a plan worktree.

### Callers
- **Resume:** the user-facing command (§5 Q1, default `aapp plan start <id>` on a plan in `⚡ In Development`) rebases its worktree onto the plan's `* **Base:**` parent through the routine.
- **Integrate:** `done` with `aapp.autoRebase true` rebases through the routine; with `false` its refusal names the resume command, not git.
- **Amendment landing:** commit's landing of R<n> on the parent rebases the requester's branch through the routine; the "must rebase" lines for other members name the resume command.

### Hints and documents
`AAPP::Issue::report_unblocked` ("Next: … rebase the plan branch …"), the integrate and commit refusals, `templates/AGENTS.md`, `templates/skills/aapp-start/SKILL.md`, `templates/skills/aapp-done/SKILL.md`, `docs/reference/10-integration-and-rebase.md` and `docs/reference/03-configuration-matrix.md` name the kit command only.

### 🔄 Migration & Compatibility Strategy
- **Compatibility Mode**: `Clean Break`
- **Fallback Inventory**: `None (Clean Break)`

---

## 🔨 3. Implementation Steps & Execution Checklist

### Phase 1: The routine
- [ ] Task 1.1: Add the stash prefix constant to `lib/AAPP/Constants.pm`.
- [ ] Task 1.2: Implement `rebase_onto_parent` in `lib/AAPP/Plan.pm` (steps 1–6 of §2).
- [ ] Task 1.3: Contract lines in `lib/docs/core/integrate.md` and tests in `t/core/integrate.t`: clean rebase; untracked file carried over; kit links not stashed; rebase conflict leaves the branch and the work as they were; apply conflict keeps the named stash and leaves no conflict markers; another session's stash pushed meanwhile is neither applied nor dropped.

### Phase 2: Callers and hints
- [ ] Task 2.1: The resume command runs the routine (§5 Q1).
- [ ] Task 2.2: `done`'s integrate (`aapp.autoRebase`) and its refusal use the routine and the resume command.
- [ ] Task 2.3: Commit's amendment landing and its "must rebase" lines use the routine and the resume command.
- [ ] Task 2.4: `AAPP::Issue::report_unblocked` names the resume command.

### Phase 3: Verification & Documentation
- [ ] Task 3.1: Run the full suites (`aapp test strict`, `t/test-run strict`) and `perl -c` on every changed module.
- [ ] Task 3.2: `templates/AGENTS.md`, both skills and the two `docs/reference/` pages name the resume command; no `git rebase --autostash` is left in them.
- [ ] Task 3.3: `ARCHITECTURE.md` and `.agents/CODEMAP.md` changes go into P-111's `## Architecture & Codemap` section.
- [ ] Task 3.4: Verify `CHANGELOG.md` updates and run syntax/build checks.
- [ ] Task 3.5: Log every finding outside the Target Files as an issue (`aapp issue log`); none stays in chat only.

---

## 💥 4. Blast Radius & System Boundaries

### 📂 Target Files (Modifications & Additions)
> **Rule for Execution Agent:** You are strictly forbidden from modifying any files outside of this explicit list without prior human approval.
>
> **Authoring rule:** the **first** `backticked path` on a line is the target. Everything after it is prose — the pre-commit hook ignores it, so naming another file in a description does *not* grant access to it. To add a second file, give it its own line. (`NEW FILE` and similar markers are skipped, so the path after them is used.)
- [ ] `lib/AAPP/Constants.pm` -> The rebase stash prefix.
- [ ] `lib/AAPP/Plan.pm` -> `rebase_onto_parent`.
- [ ] `lib/AAPP/Issue.pm` -> `report_unblocked` names the resume command.
- [ ] `lib/AAPP/Runner/Plan/Start.pm` -> The resume command (P-119's module; §5 Q1).
- [ ] `lib/AAPP/Runner/Plan/Done.pm` -> Integrate's rebase and refusal (P-119's module).
- [ ] `lib/AAPP/Runner/Commit.pm` -> Amendment landing's rebase and "must rebase" lines (P-120's module).
- [ ] `lib/docs/core/integrate.md` -> Contract lines for the routine.
- [ ] `t/core/integrate.t` -> Tests for the routine.
- [ ] `lib/docs/verbs/plan.md` -> The resume command's form and effects (P-119's contract).
- [ ] `lib/docs/verbs/commit.md` -> Landing names the resume command.
- [ ] `templates/AGENTS.md` -> Rebase lines name the resume command.
- [ ] `templates/skills/aapp-start/SKILL.md` -> Resume step names the resume command.
- [ ] `templates/skills/aapp-done/SKILL.md` -> Pre-done rebase names the resume command.
- [ ] `docs/reference/10-integration-and-rebase.md` -> Examples use the resume command.
- [ ] `docs/reference/03-configuration-matrix.md` -> `aapp.integrate` / `aapp.autoRebase` text.

### 🛑 Out of Bounds (Do Not Touch)
- [ ] `lib/*.sh` -> The bash sites retire with P-122; not changed here.

---

## ❓ 5. Open Questions (Optional / Gate)
* [ ] **Question 1:** Which command resumes a plan with the rebase? Default: `aapp plan start <id>` on a plan in `⚡ In Development` (a bare token on an existing word, no new word). Alternative: a `rebase` word under `aapp plan`.
* [ ] **Question 2:** How is a kept stash recovered after an apply conflict? Default: `aapp plan start <id> stash` applies the plan's kept named stash by id, leaves the conflict for the person to resolve, and drops the entry once applied.
* [ ] **Question 3:** A rebase that stops on a conflict is aborted and reported (as `done`'s automated rebase does today). Should the resume command instead leave the rebase stopped for the agent to resolve the plan's own lines?

---

## 📦 6. Change Log & Refinement History
*Tracks how the plan evolved across sessions.*
* **2026-11-01:** Drafted: one kit routine rebases a plan branch with a named stash; hints name the kit command.
<!-- An implementation review adds `## 🔍 7. Implementation Review` (findings, `aapp review flag`) and
     `## 🧩 8. Review Fixes` (the implementer's answers, `aapp review fix`) here, written on first use.
     Neither is written by hand; `aapp review check <id>` lists what is still open (exit 1), so a
     `pre-done` gate can refuse a plan with open findings or unticked fixes. -->
