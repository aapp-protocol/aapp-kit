# 🗺️ Plan P-194: Restore Clears Start Fields
* **Created:** 2026-11-22 | **Last Refined:** 2026-11-22
* **Target Issue / Milestone:** #271
* **Plan ID:** P-194
* **Changelog:** Fixed: a restored plan comes back unstarted (`Base: none`, no `Worktree`, `Commits: none`), so its next start makes a plan worktree again (#271)
* **Commit Mode:** microcommits
* **Changelog Mode:** plan
* **Status:** 🟣 Under Review
* **Base:** none
* **Commits:** none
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
`aapp plan restore` brings an aborted plan back to `current/` as 🟣 Under Review. It resets `Status`, `Last Refined`, `Aborted` and `Group`, but it keeps `Base`, `Worktree` and `Commits` from the aborted run.

`start` reads a plan that has a `Base` as "started before" (`AAPP::Runner::Plan::Start::where`). It then starts the plan in place in the current checkout, even with `aapp.planWorktrees` on, and skips the group-member check that only a first start runs (`Start.pm`, `member_group_check` behind `!defined plan_base`).

So after a restore, the next start binds the plan on the development branch in the main checkout, with a header that names a removed worktree and lists commits that may no longer exist. This happened with P-186.

A restored plan is Under Review: it hasn't started. Its header should say so, the same way a freshly drafted one does.

---

## 2. Technical Blueprint

### 2.1 Restore resets the start fields
`AAPP::Plan::_restore_edits` adds three changes to the header edit it already makes:
- `Base` → `none` (the drafted value);
- `Worktree` → removed (a draft has no such line);
- `Commits` → `none` (the drafted value).

Each field is changed only when present, as the existing `Status` and `Last Refined` edits are.

### 2.2 The earlier run stays on record
Before resetting, the edit reads the old values. When `Commits` held hashes, the restore's change log line names them:
`Plan restored: <reason>; earlier commits: <hashes>`.

The plan's history then keeps what the aborted run did. That matters after `abort keep-branch`, where those commits are still on the kept branch.

### 2.3 After `abort keep-branch`
The kept branch still exists. The next start with a plan worktree builds the default branch name, finds it taken, and refuses, naming the branch (`wt_prepare`, unchanged). The developer then deletes the branch, or names another one with `start <id> worktree <path> branch <name>`.

This is the existing refusal, not new behaviour. The plan only stops the silent in-place start.

### 2.4 Not in this plan
- `start`'s "started before" rule stays as it is: it is right for a plan that really was started and paused, blocked or resumed.
- `abort` keeps writing what it writes; the archived copy in `aborted/` still shows the run as it was.

### 🔄 Migration & Compatibility Strategy
- **Compatibility Mode**: `Clean Break` (Default)
- **Fallback Inventory**: `None (Clean Break)`

### 🧪 Test inventory
| Test | Kind | Proves |
| :--- | :--- | :--- |
| `t/verb/plan_restore.t::test_restore_resets_start_fields` | new | with `aapp.planWorktrees on`, a plan started (worktree made), aborted and restored comes back with `Base: none`, no `Worktree` line and `Commits: none`; a later `freeze-start` makes `.workspace/P<n>` again and records it in `Worktree` |
| `t/verb/plan_restore.t::test_restore_names_earlier_commits` | new | a restored plan whose aborted run recorded commits names them in the restore's change log line |
| `t/verb/plan_restore.t` (existing four) | kept | they draft and abort without starting, so `Base` and `Commits` are already `none` and no `Worktree` line exists; their assertions don't read those fields |

---

## 🔨 3. Implementation Steps & Execution Checklist
Each test is written with its task, together with its contract line in `lib/docs/verbs/plan.md`.

### Phase 1: Restore
- [ ] Task 1.1: In `_restore_edits`, read `Commits` before the edit; reset `Base`, remove `Worktree`, reset `Commits` (§2.1).
  **Tests:** `test_restore_resets_start_fields`.
- [ ] Task 1.2: Name the earlier commits in the change log line when there were any (§2.2).
  **Tests:** `test_restore_names_earlier_commits`.

### Phase 2: Contract and verification
- [ ] Task 2.1: `lib/docs/verbs/plan.md`, the `restore` effect: add the reset fields and the change log wording.
- [ ] Task 2.2: Run `./aapp test strict quiet`; all green.
- [ ] Task 2.3: Log every finding outside the Target Files as an issue (`aapp issue log`); none stays in chat only.

---

## 💥 4. Blast Radius & System Boundaries

### 📂 Target Files (Modifications & Additions)
> **Rule for Execution Agent:** You are strictly forbidden from modifying any files outside of this explicit list without prior human approval.
>
> **Authoring rule:** the **first** `backticked path` on a line is the target. Everything after it is prose — the pre-commit hook ignores it, so naming another file in a description does *not* grant access to it. To add a second file, give it its own line. (`NEW FILE` and similar markers are skipped, so the path after them is used.)
- [ ] `lib/AAPP/Plan.pm` -> `_restore_edits`.
- [ ] `lib/docs/verbs/plan.md` -> the `restore` effect and two contract lines.
- [ ] `t/verb/plan_restore.t` -> two tests.

### 🛑 Out of Bounds (Do Not Touch)
- [ ] `lib/AAPP/Runner/Plan/Start.pm` -> the "started before" rule stays.
- [ ] `lib/AAPP/Runner/Plan/Abort.pm` -> abort's records stay.

---

## ❓ 5. Open Questions (Optional / Gate)
*(None — design is fully specified)*

---

## 📦 6. Change Log & Refinement History
*Tracks how the plan evolved across sessions.*
* **2026-11-22:** Drafted from #271: restore resets Base, Worktree and Commits, and names earlier commits in its change log line.
<!-- An implementation review adds `## 🔍 7. Implementation Review` (findings, `aapp review flag`) and
     `## 🧩 8. Review Fixes` (the implementer's answers, `aapp review fix`) here, written on first use.
     Neither is written by hand; `aapp review check <id>` lists what is still open (exit 1), so a
     `pre-done` gate can refuse a plan with open findings or unticked fixes. -->

