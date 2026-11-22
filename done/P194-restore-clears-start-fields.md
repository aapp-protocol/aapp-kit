# 🗺️ Plan P-194: Restore Clears Start Fields
* **Created:** 2026-11-22 | **Last Refined:** 2026-11-22
* **Target Issue / Milestone:** #271
* **Plan ID:** P-194
* **Changelog:** Fixed: a restored plan's header comes back as a draft's: every field the aborted run wrote is reset or removed, so its next start makes a plan worktree again (#271)
* **Commit Mode:** microcommits
* **Changelog Mode:** plan
* **Status:** ✅ Done
* **Base:** `e31d0aac` (develop)
* **Worktree:** .workspace/P194 (plan/P194-restore-clears-start-fields)
* **Commits:** `f7c3ac37`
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

A restored plan is Under Review: it hasn't started. Its header should say so, the same way a freshly drafted one does. Checking the whole header, not three named fields, also catches two more leftovers: `Reason` (written by abort, never removed) and `Emergency Hotfixes` (the aborted run's hotfixes, which count against `aapp.maxEmergencyHotfixes`).

---

## 2. Technical Blueprint

### 2.1 Every header field is classified, in one place
Two lists at the top of `AAPP::Plan`, next to the restore code, sort every header field the kit knows:
- **`@RESTORE_KEEP`:** the plan's intent, kept as it is:
  `Created`, `Target Issue / Milestone`, `Plan ID`, `Changelog`, `Commit Mode`, `Changelog Mode`, `Also Closes`, `Blocked On`.
  `Group` is kept too, then set by restore's existing group logic.
- **`%RESTORE_RESET`:** what a run wrote, mapped to the value a fresh draft has (`undef` removes the line):
  - `Status` → 🟣 Under Review (rendered, as today);
  - `Last Refined` → today;
  - `Base` → `none`;
  - `Commits` → `none`;
  - `Worktree`, `Aborted`, `Reason`, `Emergency Hotfixes` → removed.

`Blocked On` is kept on purpose. It names open issues, and the start gate checks them again. `Members` and `Feature Branch` belong to group plans, which restore refuses.

### 2.2 Restore walks the whole header
`_restore_edits` goes through every field in the restored plan's header:
- a field in `%RESTORE_RESET` gets its draft value, or its line removed;
- a field in `@RESTORE_KEEP` stays;
- **a field in neither list stays,** and the restore prints one notice naming it:
  `[ NOTICE ] [Restore] Header field '<name>' is not one the kit knows; kept as it is.`
  An adopter's own field survives. A lifecycle field added later without being classified shows up the first time a plan is restored.

### 2.3 The earlier run stays on record
Before resetting, the edit reads `Commits`. When it held hashes, the restore's change log line names them:
`Plan restored: <reason>; earlier commits: <hashes>`.
After `abort keep-branch`, those commits are still on the kept branch, and the history says so.

### 2.4 After `abort keep-branch`
The next start with a plan worktree finds the default branch name taken and refuses, naming it (`wt_prepare`, unchanged). The developer deletes the branch, or names another with `start <id> worktree <path> branch <name>`. This plan only stops the silent in-place start.

### 2.5 Not in this plan
- `start`'s "started before" rule stays: it is right for a plan that really was started and paused, blocked or resumed.
- `abort` keeps writing what it writes; the copy in `aborted/` still shows the run as it was.

### 🔄 Migration & Compatibility Strategy
- **Compatibility Mode**: `Clean Break` (Default)
- **Fallback Inventory**: `None (Clean Break)`. Keeping an unknown field is not a fallback; it is the adopter's own data, named in a notice.

### 🧪 Test inventory
| Test | Kind | Proves |
| :--- | :--- | :--- |
| `t/verb/plan_restore.t::test_restore_resets_start_fields` | new | with `aapp.planWorktrees on`, a plan started (worktree made), aborted and restored has `Status` Under Review, `Base: none`, `Commits: none`, and no `Worktree`, `Aborted` or `Reason` line; a later `freeze-start` makes `.workspace/P<n>` again and records it |
| `t/verb/plan_restore.t::test_restore_walks_the_whole_header` | new | an aborted plan given `Emergency Hotfixes`, `Blocked On`, `Also Closes` and a custom `Owner` field comes back with `Emergency Hotfixes` removed, `Blocked On` and `Also Closes` kept, `Owner` kept and named in a notice |
| `t/verb/plan_restore.t::test_restore_names_earlier_commits` | new | a restored plan whose aborted run recorded commits names them in the restore's change log line |
| `t/verb/plan_restore.t` (existing four) | kept | they draft and abort without starting; the fields they assert (`Status`, `Aborted`, the change log line, `Group`) keep the values they assert |

---

## 🔨 3. Implementation Steps & Execution Checklist
Each test is written with its task, together with its contract line in `lib/docs/verbs/plan.md`.

### Phase 1: Restore
- [x] Task 1.1: Add `@RESTORE_KEEP` and `%RESTORE_RESET` at the top of `AAPP::Plan` (§2.1).
- [x] Task 1.2: `_restore_edits` walks the header: reset, keep, or keep with a notice (§2.2).
  **Tests:** `test_restore_resets_start_fields`, `test_restore_walks_the_whole_header`.
- [x] Task 1.3: Name the earlier commits in the change log line when there were any (§2.3).
  **Tests:** `test_restore_names_earlier_commits`.

### Phase 2: Contract and verification
- [x] Task 2.1: `lib/docs/verbs/plan.md`, the `restore` effect: the header comes back as a draft's (the fields reset and removed, the fields kept, the notice for an unknown field) and the change log wording.
- [x] Task 2.2: Run `./aapp test strict quiet`; all green.
- [x] Task 2.3: Log every finding outside the Target Files as an issue (`aapp issue log`); none stays in chat only.

---

## 💥 4. Blast Radius & System Boundaries

### 📂 Target Files (Modifications & Additions)
> **Rule for Execution Agent:** You are strictly forbidden from modifying any files outside of this explicit list without prior human approval.
>
> **Authoring rule:** the **first** `backticked path` on a line is the target. Everything after it is prose — the pre-commit hook ignores it, so naming another file in a description does *not* grant access to it. To add a second file, give it its own line. (`NEW FILE` and similar markers are skipped, so the path after them is used.)
- [ ] `lib/AAPP/Plan.pm` -> the two field lists and `_restore_edits`.
- [ ] `lib/docs/verbs/plan.md` -> the `restore` effect and three contract lines.
- [ ] `t/verb/plan_restore.t` -> three tests.

### 🛑 Out of Bounds (Do Not Touch)
- [ ] `lib/AAPP/Runner/Plan/Start.pm` -> the "started before" rule stays.
- [ ] `lib/AAPP/Runner/Plan/Abort.pm` -> abort's records stay.

### Amendments
- **DEV-1** 2026-11-22 · `lib/AAPP/Plan.pm` · An unknown header field is not kept in the header: AAPP::Doc::Plan moves it under Custom project additions on every save; the restore notice says so

---

## ❓ 5. Open Questions (Optional / Gate)
*(None — design is fully specified)*

---

## 📦 6. Change Log & Refinement History
* **2026-11-22:** Plan implementation completed and archived to done/.
* **2026-11-22:** Plan frozen and activated into ⚡ In Development via freeze-start.
*Tracks how the plan evolved across sessions.*
* **2026-11-22:** Drafted from #271: restore resets Base, Worktree and Commits, and names earlier commits in its change log line.
* **2026-11-22:** Restore walks the whole header against two field lists (kept, reset); an unknown field is kept and named. Also clears `Reason` and `Emergency Hotfixes`.
<!-- An implementation review adds `## 🔍 7. Implementation Review` (findings, `aapp review flag`) and
     `## 🧩 8. Review Fixes` (the implementer's answers, `aapp review fix`) here, written on first use.
     Neither is written by hand; `aapp review check <id>` lists what is still open (exit 1), so a
     `pre-done` gate can refuse a plan with open findings or unticked fixes. -->

