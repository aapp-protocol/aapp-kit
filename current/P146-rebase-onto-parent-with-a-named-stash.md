# 🗺️ Plan P-146: Rebase Onto Parent With A Named Stash
* **Created:** 2026-11-01 | **Last Refined:** 2026-11-02
* **Target Issue / Milestone:** P-111 (Perl port of the kit)
* **Plan ID:** P-146
* **Changelog:** Changed: one module, `AAPP::Rebase`, sets uncommitted work aside as a named stash pinned by a kit ref and rebases plan and fix branches onto their parent; hints name the kit command, never `git rebase --autostash`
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
A member of group P-111 (Perl Port Of The Kit). A plan branch takes fixes from its parent branch by rebase only, and an issue fix branch is rebased when its branch moved. Today the kit does this in three places with three copies of the logic, and hands the rest to the person: about fifteen places print or document `git rebase --autostash <parent>` (`issue close`'s "Next:" line, commit's amendment landing, `plan` integrate, `AGENTS.md`, the `aapp-start` and `aapp-done` skills, `docs/reference/`).

For a novice and for agents working several plans at once, this is unsafe:
- `--autostash` leaves untracked files out.
- Git's stash list (`refs/stash`) is shared by every worktree. Concurrent stashes contend for `refs/stash.lock` and shift `stash@{n}`; `hotfix` reads its new stash as `stash@{0}` after pushing, so another session's push in between records the wrong one.
- An autostash that does not re-apply lands in the stash list as `autostash`, with nothing naming its plan; `git stash clear` or a `pop` in another worktree destroys it.
- The user is given a bare git command, against "one command per user action".

This plan gives the kit one module, `AAPP::Rebase`, that sets work aside, puts it back, and rebases onto a parent. Every caller in the plan and issue lanes uses it, and every hint names the kit command.

- **Port Findings:** `.plans/pickup/perl-port-findings.md`. Check it for rows this plan owns, before start and before done.
- **Execution Order:** Runs after P-119 (Plan Lifecycle) and P-120 (Commit), whose modules it changes, and before P-121, whose `pause` sets work aside the same way. The bash sites go with P-122.

---

## 2. Technical Blueprint

### 2.1 The Module (`AAPP::Rebase`)
Git plumbing only, beside `AAPP::CommitEngine`; it knows nothing of plans or issues. Callers pass the worktree, the parent and an id they already have (`P-118`, `fix-212`, `hotfix-212`).

| Function | Returns |
|---|---|
| `set_aside($worktree, $id, @paths)` | `RETURN_OK` with the stash id, or nothing to set aside; `RETURN_FAIL` |
| `put_back($worktree, $id)` | `RETURN_OK`; `RETURN_FAIL` on an apply conflict (markers kept) |
| `rebase_onto($worktree, $parent, $id)` | `RETURN_OK`; `RETURN_FAIL` on a conflict |
| `in_progress($worktree)` | true while a rebase is stopped in the worktree |

Nothing else in the kit runs `git stash` or `git rebase` on a worktree. `AAPP::Plan` gains nothing.

### 2.2 Set Aside
1. `git status --porcelain` (limited to `@paths` when given). Clean → nothing set aside, `RETURN_OK`.
2. Under the kit's named lock `stash`: `git stash push -u -m "<prefix>-<id>-<UTC stamp>" [-- @paths]`. The prefix (`aapp-rebase`) is a constant in `AAPP::Constants`.
3. Its commit id is read by the exact message (`git stash list --format='%H %gs'`), never as `stash@{0}`, and pinned: `git update-ref refs/aapp/stash/<id> <sha>`. The ref keeps the work through `git stash clear`, a `pop` elsewhere, or reflog expiry, and finds it without scanning the list.
4. An id that already has a ref refuses: its earlier work is still kept.
5. The kit's links (`@KIT_LINKS`) are in `info/exclude`; `-u` never stashes ignored paths (proved by a test).

### 2.3 Rebase
1. **Pre-flight:** `in_progress` → fail closed: an unfinished rebase is in the worktree. `git merge-base --is-ancestor <parent> HEAD` → `RETURN_OK`, nothing touched.
2. `set_aside`.
3. `git rebase <parent>`, without `--autostash`. A stop is aborted (`git rebase --abort`), so the branch is at its tip again; the work is put back (2.4) and the conflicting commits and files are reported. `RETURN_FAIL`.
4. `put_back`.

### 2.4 Put Back
1. No ref for the id → `RETURN_OK`.
2. `git stash apply --index <sha>`; when the index cannot be restored, `git stash apply <sha>`.
3. **Clean:** under the lock `stash`, the entry's current `stash@{n}` is found by its id and dropped, and the ref is deleted. `RETURN_OK`.
4. **Conflict:** the conflict markers stay in the worktree for the person or agent to resolve; the ref stays as a backup. The kit names the conflicting files, the ref and the command that finishes (2.5). `RETURN_FAIL`.

### 2.5 Callers
- **Resume:** `aapp plan resume <id>` (and `aapp plan start <id>` on a plan in `⚡ In Development`) runs `rebase_onto` with the plan's `* **Base:**` parent. Run again after an apply conflict was resolved, it drops the kept stash and its ref.
- **Integrate:** `done` with `aapp.autoRebase true` runs `rebase_onto`; with `false` its refusal names the resume command.
- **Amendment landing:** commit's landing of R<n> runs `rebase_onto` on the requester's worktree; the "must rebase" lines for other members name the resume command.
- **Issue fix landing:** `AAPP::Issue::land_fix` rebases `fix/<n>` with `rebase_onto` when the issue's branch moved.
- **Hotfix in a single checkout:** `hotfix` sets the named files aside with `set_aside` (id `hotfix-<n>`); `close` puts them back with `put_back`. The `aapp_hotfix_stash` buffer and `AAPP::Issue::reapply_stash` go.

### 2.6 Hints and Documents
`AAPP::Issue::report_unblocked` ("Next: …"), the integrate and commit refusals, `templates/AGENTS.md`, `templates/skills/aapp-start/SKILL.md`, `templates/skills/aapp-done/SKILL.md`, `docs/reference/10-integration-and-rebase.md` and `docs/reference/03-configuration-matrix.md` name the kit command only.

### 2.7 Test Engine Integration & Pool Assignment (Pool K)
1. **Harness Registration (`lib/AAPP/Tests.pm`)**: `rebase => 'AAPP::Rebase'` in `%LIBRARIES`; `'core/rebase' => ['K']` in `%POOLS`.
2. **Core suite `t/core/rebase.t`**: works in its own copy of the prepared repository, on a branch and worktree it makes there behind a Pool K parent; no seeded plan is added.
3. **Existing suites**: `t/core/integrate.t` keeps its `aapp.autoRebase` checks; the bash issue suites keep testing `hotfix`'s set-aside and `close`'s put-back.

### 🔄 Migration & Compatibility Strategy
- **Compatibility Mode**: `Clean Break`
- **Fallback Inventory**: `None (Clean Break)`

---

## 🔨 3. Implementation Steps & Execution Checklist

### Phase 1: The Module (`lib/AAPP/Rebase.pm`)
- [ ] Task 1.1: Add the stash prefix (`aapp-rebase`) and ref prefix (`refs/aapp/stash/`) to `lib/AAPP/Constants.pm`.
- [ ] Task 1.2: Implement `set_aside`, `put_back`, `rebase_onto` and `in_progress` in `lib/AAPP/Rebase.pm` (§2.1–2.4).
- [ ] Task 1.3: Contract lines in `lib/docs/core/rebase.md` and tests in `t/core/rebase.t`; register in `lib/AAPP/Tests.pm` (§2.7):
  - clean worktree: no stash, no ref;
  - unstaged and untracked work carried over;
  - kit links not stashed;
  - another session's stash pushed meanwhile is neither applied nor dropped;
  - a second `set_aside` for a kept id refuses;
  - rebase conflict: branch and work as they were;
  - unfinished rebase refused;
  - `--index` falls back to a plain apply;
  - apply conflict: markers on disk, ref kept; the next `put_back` after resolving drops both.

### Phase 2: Callers and Hints
- [ ] Task 2.1: The resume command runs `rebase_onto` (§2.5).
- [ ] Task 2.2: `done`'s integrate (`aapp.autoRebase`) and its refusal.
- [ ] Task 2.3: Commit's amendment landing and its "must rebase" lines.
- [ ] Task 2.4: `land_fix` rebases with `rebase_onto`; `report_unblocked` names the resume command.
- [ ] Task 2.5: `hotfix` and `close` use `set_aside` and `put_back`; the hotfix buffer and `reapply_stash` go.

### Phase 3: Verification & Documentation
- [ ] Task 3.1: Run the full suites (`aapp test strict`, `t/test-run strict`) and `perl -c` on every changed module.
- [ ] Task 3.2: `templates/AGENTS.md`, both skills, `lib/docs/verbs/` and the two `docs/reference/` pages name the resume command; no `git rebase --autostash` is left in them.
- [ ] Task 3.3: `ARCHITECTURE.md` and `.agents/CODEMAP.md` changes go into P-111's `## Architecture & Codemap` section.
- [ ] Task 3.4: Verify `CHANGELOG.md` updates and run syntax/build checks.
- [ ] Task 3.5: Log every finding outside the Target Files as an issue (`aapp issue log`).

---

## 💥 4. Blast Radius & System Boundaries

### 📂 Target Files (Modifications & Additions)
> **Rule for Execution Agent:** You are strictly forbidden from modifying any files outside of this explicit list without prior human approval.
>
> **Authoring rule:** the **first** `backticked path` on a line is the target. Everything after it is prose.
- [ ] `lib/AAPP/Constants.pm` -> Stash and ref prefixes.
- [ ] `NEW FILE` -> `lib/AAPP/Rebase.pm` -> `set_aside`, `put_back`, `rebase_onto`, `in_progress`.
- [ ] `lib/AAPP/Issue.pm` -> `land_fix` and `close` use the module; `report_unblocked` names the resume command; `reapply_stash` goes.
- [ ] `lib/AAPP/Runner/Issue/Hotfix.pm` -> Single-checkout set-aside through `set_aside`.
- [ ] `lib/AAPP/Runner/Plan/Start.pm` -> The resume command (P-119's module).
- [ ] `lib/AAPP/Runner/Plan/Done.pm` -> Integrate's rebase and refusal (P-119's module).
- [ ] `lib/AAPP/Runner/Commit.pm` -> Amendment landing (P-120's module).
- [ ] `lib/AAPP/Tests.pm` -> `%LIBRARIES` and `%POOLS` entries for `rebase`.
- [ ] `NEW FILE` -> `lib/docs/core/rebase.md` -> Contract for `AAPP::Rebase`.
- [ ] `NEW FILE` -> `t/core/rebase.t` -> Tests for `AAPP::Rebase` (Pool K).
- [ ] `lib/docs/core/integrate.md` -> `aapp.autoRebase` lines name the resume command.
- [ ] `t/core/integrate.t` -> `aapp.autoRebase` checks follow the new refusal text.
- [ ] `lib/docs/verbs/plan.md` -> The resume command's form and effects.
- [ ] `lib/docs/verbs/commit.md` -> Landing names the resume command.
- [ ] `lib/docs/verbs/issue.md` -> `hotfix` and `close` set-aside and put-back effects.
- [ ] `templates/AGENTS.md` -> Rebase lines name the resume command.
- [ ] `templates/skills/aapp-start/SKILL.md` -> Resume step names the resume command.
- [ ] `templates/skills/aapp-done/SKILL.md` -> Pre-done rebase names the resume command.
- [ ] `docs/reference/10-integration-and-rebase.md` -> Examples use the resume command.
- [ ] `docs/reference/03-configuration-matrix.md` -> `aapp.integrate` / `aapp.autoRebase` text.

### 🛑 Out of Bounds (Do Not Touch)
- [ ] `lib/*.sh` -> The bash sites retire with P-122; not changed here.
- [ ] `lib/AAPP/Plan.pm` -> Plan governance only; the rebase lives in `AAPP::Rebase`.

---

## ❓ 5. Open Questions (Optional / Gate)
* [x] **Question 1:** Which command resumes a plan with the rebase? Decided: `aapp plan resume <id>` with `aapp plan start <id>` on an active plan as an alias.
* [x] **Question 2:** How is a kept stash recovered after an apply conflict? Decided: the worktree keeps the conflict markers for resolution; `refs/aapp/stash/<id>` stays as a backup until the resume command, run again, finishes.
* [x] **Question 3:** Rebase conflict behavior? Decided: the rebase aborts (`git rebase --abort`), the branch returns to its tip, the work set aside is put back, and the conflicting commits and files are reported.
* [x] **Question 4:** Where does the routine live? Decided: its own module, `AAPP::Rebase`, used by the plan and issue lanes alike; no wrapper in `AAPP::Plan`.

---

## 📦 6. Change Log & Refinement History
*Tracks how the plan evolved across sessions.*
* **2026-11-02:** Reshaped as a P-111 member: `AAPP::Rebase` module (`set_aside`, `put_back`, `rebase_onto`, `in_progress`); issue fix landing and single-checkout hotfix as callers; test engine integration (Pool K); execution order before P-121.
* **2026-11-02:** Refined blueprint: clean worktree no-op, lock for concurrent stashes, dedicated ref (`refs/aapp/stash/<id>`), index fallback on apply, conflict markers kept on apply conflict; resolved Questions 1–3.
* **2026-11-01:** Drafted: one kit routine rebases a plan branch with a named stash; hints name the kit command.
<!-- An implementation review adds `## 🔍 7. Implementation Review` (findings, `aapp review flag`) and
     `## 🧩 8. Review Fixes` (the implementer's answers, `aapp review fix`) here, written on first use.
     Neither is written by hand; `aapp review check <id>` lists what is still open (exit 1), so a
     `pre-done` gate can refuse a plan with open findings or unticked fixes. -->
