# 🗺️ Plan P-184: Close Fixes In Kit Worktrees
* **Created:** 2026-11-21 | **Last Refined:** 2026-11-21
* **Target Issue / Milestone:** #268
* **Plan ID:** P-184
* **Changelog:** Fixed: an issue whose files are in a kit worktree closes against that worktree's branch, and a close without a commit leaves the archive's commit empty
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
- A fix to a file in a kit worktree (`.githooks`, `.agents`, `.plans`) is committed on that worktree's own branch (`githooks`, `agents`, `plans`), never on a code branch.
- `aapp issue close` assumes a code branch: a row with no `Branch` cell lands on the development branch. So for such an issue (#268, seen closing #267):
  - `close <n> sha <sha>` is refused: the commit is not on `develop`;
  - `aapp issue branch <n> <branch>` would fix it, but an agent may not name a branch on its own, so it stops and waits for a person;
  - `close <n>` without `sha` goes through and records the tip of `develop`, an unrelated commit.
- Goal: closing such an issue is one natural command any agent can run unsupervised. The branch follows from where the files are; no guess, no human step. A close with no commit records none.

---

## 2. Technical Blueprint
- **The kit worktree of a path (`AAPP::Paths::kit_worktree`):** for a repository path under `.plans/`, `.agents/` or `.githooks/`, the worktree's folder (`plans_dir`, `agents_dir`, `hooks_dir` of `resolve`); else none. One accessor, next to the folders it reads.
- **The issue's branch (`AAPP::Issue::issue_branch_state`):** for a row that names no branch, when every path of its Location (`location_paths`) is in one kit worktree, the branch is that worktree's branch, read with `AAPP::Paths::branch_of` (never a hard-coded name). Otherwise, as today: the development branch.
  - It counts as known: `close` and `fix` do not ask the `aapp-issue-branch` plugin, and nothing is written to the `Branch` cell.
  - Paths in two kit worktrees, or a kit worktree and code: no kit branch; today's rule applies.
- **`close <n> sha <sha>`** then checks the commit against that branch, as it checks any issue's branch today.
- **`close` without `sha` and no fix of its own** records no commit:
  - the archive row's commit cell is empty (`ledger_archive_row` writes no backticks around an empty commit);
  - the plans waiting on the issue resume at once (`unblock_plans` with no commit, as a tracker's closure does);
  - the tracker is told no commit; the re-notify of an archived row sends none either (it sends `HEAD` today).
  - A close of a fix (mini plan) is unchanged: it records the fix's commit.
- **`issue fix` for a kit worktree file:** see Q1.

### 🔄 Migration & Compatibility Strategy
- **Compatibility Mode**: `Clean Break`
- **Fallback Inventory**: `None (Clean Break)`

---

## 🔨 3. Implementation Steps & Execution Checklist

### Phase 1: The branch follows the worktree
- [ ] Task 1.1: `AAPP::Paths::kit_worktree($path)`. **Tests:** `t/core/paths.t::test_kit_worktree_of_path`.
- [ ] Task 1.2: `issue_branch_state` takes the kit worktree's branch for a row whose Location is all in one kit worktree; `close` and `fix` skip the plugin for it. **Tests:** `t/verb/issue.t::test_close_takes_kit_worktree_branch`.

### Phase 2: No commit given, none recorded
- [ ] Task 2.1: `close` without `sha` and without a fix records no commit: empty archive cell, waiting plans resume at once, the tracker told no commit; the archived re-notify sends none. **Tests:** `t/verb/issue.t::test_close_without_sha_records_no_commit`.

### Phase 3: Docs
- [ ] Task 3.1: `lib/docs/verbs/issue.md`: the issue's branch for kit worktree files; `sha` default: no commit; the tests' contract lines.
- [ ] Task 3.2: `docs/reference/07-issue-protocol.md`: a close without a commit sends none.
- [ ] Task 3.3: `ARCHITECTURE.md` (an issue belongs to a branch, P-78) and `.agents/CODEMAP.md` (`kit_worktree`).
- [ ] Task 3.4: `templates/AGENTS.md`: closing an issue whose files are in a kit worktree: commit there, then `aapp issue close <n> sha <sha>`.

### Phase 4: Verification
- [ ] Task 4.1: `./aapp test strict quiet` in the plan's worktree is green.
- [ ] Task 4.2: Log every finding outside the Target Files as an issue (`aapp issue log`).

---

## 💥 4. Blast Radius & System Boundaries

### 📂 Target Files (Modifications & Additions)
- [ ] `lib/AAPP/Paths.pm` -> `kit_worktree`.
- [ ] `lib/AAPP/Issue.pm` -> `issue_branch_state` takes the kit worktree's branch; `ledger_archive_row` writes an empty commit cell.
- [ ] `lib/AAPP/Runner/Issue/Close.pm` -> no `sha`, no fix: no commit; no plugin ask for a kit branch.
- [ ] `lib/AAPP/Runner/Issue/Fix.pm` -> no plugin ask for a kit branch; Q1.
- [ ] `t/core/paths.t` -> `test_kit_worktree_of_path`.
- [ ] `lib/docs/core/paths.md` -> its contract line.
- [ ] `t/verb/issue.t` -> the close tests.
- [ ] `lib/docs/verbs/issue.md` -> branch and `sha` text; contract lines.
- [ ] `docs/reference/07-issue-protocol.md` -> a close without a commit.
- [ ] `templates/AGENTS.md` -> closing a kit worktree issue.
- [ ] `ARCHITECTURE.md` -> an issue's branch for kit worktree files.
- [ ] `.agents/CODEMAP.md` -> `kit_worktree`.

### 🛑 Out of Bounds (Do Not Touch)
- [ ] `lib/AAPP/HookDispatcher.pm` -> the `aapp-issue-branch` plugin protocol is unchanged.

---

## ❓ 5. Open Questions (Optional / Gate)
* [ ] **Q1 — `issue fix` for a file in a kit worktree.** `.githooks/*` and `.agents/skills/aapp-*` are refused today (protected); other `.agents` files (`CODEMAP.md`, `PROJECT.MD`, `.agents/hooks/*`) would get a fix cut from the `agents` branch, landing through `close` onto the branch the `.agents` worktree has checked out.
  - (a) default: `fix` refuses a file in a kit worktree and says how: edit it in that worktree, commit there, `aapp issue close <n> sha <sha>` (how kit worktree changes are made today);
  - (b) `fix` opens the mini plan on the kit branch and `close` lands it there.
* [ ] **Q2 — `close` without `sha` for an issue with no fix:** (a) default: no commit recorded, as above; (b) refused, asking for `sha` (no commit-less close by the CLI; a tracker's closure keeps its own path).

---

## 📦 6. Change Log & Refinement History
*Tracks how the plan evolved across sessions.*
* **2026-11-21:** Drafted from #268.
<!-- An implementation review adds `## 🔍 7. Implementation Review` (findings, `aapp review flag`) and
     `## 🧩 8. Review Fixes` (the implementer's answers, `aapp review fix`) here, written on first use.
     Neither is written by hand; `aapp review check <id>` lists what is still open (exit 1), so a
     `pre-done` gate can refuse a plan with open findings or unticked fixes. -->

