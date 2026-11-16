# 🗺️ Plan P-150: Miniplan Module
* **Created:** 2026-11-06 | **Last Refined:** 2026-11-06
* **Target Issue / Milestone:** none
* **Plan ID:** P-150
* **Changelog:** Changed: the issue lane's mini plan lives in `AAPP::MiniPlan`, one module for every mini plan and its worktree, several open at once
* **Commit Mode:** microcommits
* **Changelog Mode:** plan
<!-- The plan's single CHANGELOG.md entry: `<Added|Changed|Fixed>: <one line>`. `aapp draft` pre-fills it
     from the title; reword it and pick the section while refining. `aapp commit` writes it into
     CHANGELOG.md on the plan's first code commit; `aapp freeze` refuses a missing or malformed field. -->
* **Status:** ✅ Done
* **Base:** `c8ba698` (feature/perl-port-of-the-kit)
* **Worktree:** .workspace/P150 (plan/P150-miniplan-module)
* **Group:** P-111
* **Commits:** `5ca2cbb` (feature/perl-port-of-the-kit)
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
The issue lane's mini plan (P-52) is a temporary plan with its own worktree, cut from the branch it lands on, that ends as one commit on that branch under the `integrate/<branch>` lock. Its code sits in `AAPP::Issue` and the `AAPP::Runner::Issue::*` words, and about ten modules recognise a mini plan by the `fix-` prefix.

P-130's `land now` amendment needs the same mechanism. This plan moves it into one module, `AAPP::MiniPlan`, that both share, with behaviour unchanged for the issue lane. It runs before P-130, which only reuses it.

---

## 2. Technical Blueprint

### 2.1 `AAPP::MiniPlan` (`lib/AAPP/MiniPlan.pm`)
A mini plan has a kind and a key. The module owns:
- its names: the mini plan file in `current/`, its worktree under `.workspace/`, and its branch, all derived from the kind and key, so each is unique and distinct;
- writing and reading it: header, Target Files (today's `write_mini`, `mini_entries`);
- its worktree: cut from the branch it lands on, with the kit links, and dropped again (today's `fix_worktree`, `drop_fix_worktree`);
- its changes and its one commit: what it changed, whether it touched an undeclared file, the squash into one commit (today's `fix_changes`, `fix_has_undeclared`, `squash_fix`);
- the landing under the `integrate/<branch>` lock (today's `land_fix` and `_land_locked`, without the issue's ledger steps);
- abort: the mini plan, its worktree and its branch dropped;
- one matcher, `is_mini($file)`, and `open_minis($kind)`, used by every module that skips or finds mini plans today.

### 2.2 Names
| Kind | Mini plan | Worktree | Branch |
|---|---|---|---|
| issue | `current/fix-<n>.md` | `.workspace/fix-<n>` | `fix/<n>` |
| amendment | `current/amend-<group>-R<n>.md` | `.workspace/amend-<group>-R<n>` | `amend/<group>-R<n>` |

The issue names stay as they are. The amendment kind is defined and tested here; P-130 is its first caller.

### 2.3 Several at once
Several mini plans may be open together, each with its own worktree: one issue fix and any number of amendments. The issue lane keeps its one-fix-at-a-time rule as its own check in `AAPP::Runner::Issue::Fix`, not in the module.

### 2.4 What stays with the issue lane
`AAPP::Issue` keeps what is the issue's own: the fix limits (`fix_size`, `fix_over_limits`, the lines changed), the issue row and archive, the tracker notice, unblocking the plans waiting on it, and bringing the fix to groups. It calls `AAPP::MiniPlan` for everything in §2.1.

### 🔄 Migration & Compatibility Strategy
- **Compatibility Mode**: `Clean Break` (Default)
- **Fallback Inventory**: `None (Clean Break)`: the issue lane's names and behaviour are unchanged; the old helpers leave `AAPP::Issue` and `AAPP::State`, with no alias.

---

## 🔨 3. Implementation Steps & Execution Checklist
*Phased progression checklist. Mark tasks completed (`[x]`) as you progress so any interrupted or resumed session knows exactly where to pick up.*

### Phase 1: The module
- [x] Task 1.1: `lib/docs/core/miniplan.md` and `t/core/miniplan.t`: names per kind, two kinds open at once, the matcher, abort (§2.1–2.3).
- [x] Task 1.2: `lib/AAPP/MiniPlan.pm` with the primitives of §2.1, moved from `AAPP::Issue` and `AAPP::State`.

### Phase 2: The callers
- [x] Task 2.1: The issue lane (`AAPP::Issue`, `fix`, `close`, `abort`, `hotfix`) calls `AAPP::MiniPlan`; its one-fix-at-a-time rule stays in `fix` (§2.3, §2.4).
- [x] Task 2.2: Every `fix-` prefix check uses `is_mini` / `open_minis` (§2.1).

### Phase 3: Verification & Documentation
- [x] Task 3.1: `./aapp test strict quiet` and `t/test-run strict quiet` green; the issue suites pass unchanged.
- [ ] Task 3.2: `t/core/miniplan.t` registered in `lib/AAPP/Tests.pm` through a group amendment request.
- [x] Task 3.3: `AAPP::MiniPlan` in P-111's `## Architecture & Codemap` section, through a group amendment request.
- [x] Task 3.4: Log every finding outside the Target Files as an issue (`aapp issue log`); none stays in chat only.

---

## 💥 4. Blast Radius & System Boundaries
*Defines exactly what files may be modified or created. Serves as a strict boundary wall for execution.*

### 📂 Target Files (Modifications & Additions)
> **Rule for Execution Agent:** You are strictly forbidden from modifying any files outside of this explicit list without prior human approval.
>
> **Authoring rule:** the **first** `backticked path` on a line is the target. Everything after it is prose — the pre-commit hook ignores it, so naming another file in a description does *not* grant access to it. To add a second file, give it its own line. (`NEW FILE` and similar markers are skipped, so the path after them is used.)
- [ ] `NEW FILE` -> `lib/AAPP/MiniPlan.pm` -> The mini plan module (§2.1).
- [ ] `NEW FILE` -> `lib/docs/core/miniplan.md` -> Its contract and test lines.
- [ ] `NEW FILE` -> `t/core/miniplan.t` -> Its tests.
- [ ] `lib/AAPP/Issue.pm` -> The mini plan primitives leave; the issue's own steps call the module (§2.4).
- [ ] `lib/AAPP/State.pm` -> `issue_fix_file` / `issue_fix_id` move to the module.
- [ ] `lib/AAPP/Runner/Issue/Fix.pm` -> Calls the module; keeps one fix at a time.
- [ ] `lib/AAPP/Runner/Issue/Close.pm` -> Calls the module.
- [ ] `lib/AAPP/Runner/Issue/Abort.pm` -> Calls the module.
- [ ] `lib/AAPP/Runner/Issue/Hotfix.pm` -> The bound mini plan check through the module.
- [ ] `lib/AAPP/Hooks/PreCommit.pm` -> Mini plan checks through the module.
- [ ] `lib/AAPP/Hooks/PostRewrite.pm` -> Mini plan checks through the module.
- [ ] `lib/AAPP/Hooks/WriteGuard.pm` -> Mini plan checks through the module.
- [ ] `lib/AAPP/Health.pm` -> Mini plan checks through the module.
- [ ] `lib/AAPP/Plan.pm` -> Mini plan checks through the module.
- [ ] `lib/AAPP/Runner/Plan/Status.pm` -> Mini plan checks through the module.
- [ ] `lib/AAPP/Runner/Plan/ConflictFree.pm` -> Mini plan checks through the module.
- [ ] `lib/AAPP/Runner/Plan/Abort.pm` -> Mini plan checks through the module.
- [x] `lib/docs/core/miniplan.md` -> R233 (by P-125)

### 🛑 Out of Bounds (Do Not Touch)
- [ ] `lib/cmd_issue.sh` -> The bash issue lane stays until P-122.
- [ ] `tests/verbs/` -> The issue suites pass unchanged.

### Amendments
- R233 2026-11-16 · `lib/docs/core/miniplan.md` · F3: replace deleted t/test-run Run: line with aapp test (by P-125, landed `8e6e9dc1`)

---

## ❓ 5. Open Questions (Optional / Gate)
*Use this section ONLY for genuine, unresolved decisions requiring human input. If the design is fully determined, write `*(None — design is fully specified)*`.*
*Do NOT populate with already-decided choices or answer questions yourself.*
* [x] **Question 1:** R numbers count per group and several groups may be open at once, so the amendment names carry the group (`amend-P111-R125`). Decided 2026-11-06.

---

## 📦 6. Change Log & Refinement History
* **2026-11-06:** Plan implementation completed and archived to done/.
* **2026-11-06:** Deviation: Task 3.2 is not needed; `t/core/miniplan.t` calls `AAPP::MiniPlan` with `perl_call`, as `pre-commit.t` does, so `lib/AAPP/Tests.pm` is unchanged (R129 refused).
* **2026-11-06:** Deviation: `issue_fix_name` and `issue_fix_id` stay in `AAPP::State`, where `t/core/issue_id.t` tests them, and take their names from `AAPP::MiniPlan`.
* **2026-11-06:** Plan activated into ⚡ In Development via start.
* **2026-11-06:** Plan locked and frozen into 🔷 Frozen via freeze.
*Tracks how the plan evolved across sessions.*
* **2026-11-06:** Drafted with the developer from the P-130 review: the mini plan shared by the issue lane and `land now` amendments, several at once, named by issue or request.
<!-- An implementation review adds `## 🔍 7. Implementation Review` (findings, `aapp review flag`) and
     `## 🧩 8. Review Fixes` (the implementer's answers, `aapp review fix`) here, written on first use.
     Neither is written by hand; `aapp review check <id>` lists what is still open (exit 1), so a
     `pre-done` gate can refuse a plan with open findings or unticked fixes. -->

