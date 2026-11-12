# 🗺️ Plan P-157: Remaining Git Calls Via Accessors
* **Created:** 2026-11-12 | **Last Refined:** 2026-11-12
* **Target Issue / Milestone:** #229
* **Plan ID:** P-157
* **Changelog:** Changed: the rest of the kit asks git through the kit's accessors: settings, refs, branches, remotes and worktree paths without a git call each
* **Commit Mode:** microcommits
* **Changelog Mode:** plan
<!-- The plan's single CHANGELOG.md entry: `<Added|Changed|Fixed>: <one line>`. `aapp draft` pre-fills it
     from the title; reword it and pick the section while refining. `aapp commit` writes it into
     CHANGELOG.md on the plan's first code commit; `aapp freeze` refuses a missing or malformed field. -->
* **Status:** ⚡ In Development
* **Base:** `6b42dc3` (feature/perl-port-of-the-kit)
* **Worktree:** .workspace/P157 (plan/P157-remaining-git-calls-via-accessors)
* **Group:** P-111
* **Commits:** `fed089e` (plan/P157-remaining-git-calls-via-accessors), `c304ae8` (plan/P157-remaining-git-calls-via-accessors), `2c6fa7f` (plan/P157-remaining-git-calls-via-accessors), `e289031` (plan/P157-remaining-git-calls-via-accessors)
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
P-155 gave each git question one accessor and moved its own Target Files onto them. About 25 sites in other modules still ask git once per site (#229). This plan moves them onto the same accessors, adds none, and makes the rule hold for every module: `t/core/git_calls.t` scans `lib/AAPP/` for the banned git forms.

---

## 2. Technical Blueprint
1. **Accessors (P-155, unchanged):** `AAPP::Config` (`get`, `git_get`, `git_get_all`, `keys_with_prefix`, `set`, `add`, `unset`, `remotes`, `remote_url`), `AAPP::State` (`refs_present`, `ref_exists`, `worktrees`), `AAPP::Paths` (`current_branch`, `branch_of`, `git_dir_of`, `buffer_path`).
2. **Sites (#229):**
   - **Settings:** `Hook.pm` (`aapp.hook.*` audit, a fallback counter), `Companion.pm` (`names`, `git_config`, `_unregister`; its writes through `Config::set`/`add`/`unset` so the cache stays current), `Issue.pm::issue_author` (`user.name`).
   - **Refs:** `Issue.pm` (`offline` branch, `main`/`master` in one call, group feature branches in one call), `Issue/Fix.pm`, `MiniPlan.pm`, `Plan/Abort.pm` (two sites).
   - **Branch:** `Runner/Commit.pm::branch_name`, `Issue.pm` (two), `Issue/Fix.pm`, `PostRewrite.pm`, `Plan/Start.pm`, `Plan/Done.pm`, `Companion.pm::metrics`, `Pause.pm`.
   - **Paths:** `MiniPlan.pm` (a fix worktree's buffer), `Pause.pm::in_flight` (the stopped operation's file in the worktree's git dir, from `git_dir_of`, not one `rev-parse --git-path` per operation and worktree).
   - **Worktrees and remotes:** `Pause.pm::worktrees` → `State::worktrees`; `JSON.pm::remote_json` → `Config::remote_url`.
3. **Every module (guard):** `t/core/git_calls.t` gets a source scan: no `.pm` under `lib/AAPP/` runs a banned form (`config --get`, `show-ref`, `stripspace`, the buffer's `--git-path`, `--abbrev-ref HEAD`, `branch --show-current`, `remote` / `remote get-url`). The one listed exception: `State::_counter_setting`, the id counters read fresh under their lock (F20).
4. **Behaviour:** unchanged; detached HEAD keeps each site's own word (`detached`, `HEAD`, undef) as today.
5. **Not in scope:** `lib/*.sh` (P-122), `Tests.pm` and `TestRepo.pm`.

### 🔄 Migration & Compatibility Strategy
- **Compatibility Mode**: `Clean Break` (Default)
- **Fallback Inventory**: `None (Clean Break)`

---

## 🔨 3. Implementation Steps & Execution Checklist
*Phased progression checklist. Mark tasks completed (`[x]`) as you progress so any interrupted or resumed session knows exactly where to pick up.*

### Phase 1: Guard
- [x] Task 1.1: The source scan in `t/core/git_calls.t` and its contract line (§2.3); it fails on today's sites.

### Phase 2: Sites
- [x] Task 2.1: Settings and remotes: `Hook.pm`, `Companion.pm`, `Issue.pm::issue_author`, `JSON.pm` (§2.2).
- [x] Task 2.2: Refs and branches: `Issue.pm`, `Issue/Fix.pm`, `MiniPlan.pm`, `Runner/Commit.pm`, `PostRewrite.pm`, `Plan/Start.pm`, `Plan/Done.pm`, `Plan/Abort.pm` (§2.2).
- [x] Task 2.3: `Pause.pm`: worktrees, branch and in-flight paths (§2.2).

### Phase 3: Verification
- [x] Task 3.1: `t/test-run strict quiet` and `./aapp test strict quiet` green; the scan passes; git starts of a core run measured against P-155's §6.
- [x] Task 3.2: Log every finding outside the Target Files as an issue (`aapp issue log`); none stays in chat only.

---

## 💥 4. Blast Radius & System Boundaries
*Defines exactly what files may be modified or created. Serves as a strict boundary wall for execution.*

### 📂 Target Files (Modifications & Additions)
> **Rule for Execution Agent:** You are strictly forbidden from modifying any files outside of this explicit list without prior human approval.
>
> **Authoring rule:** the **first** `backticked path` on a line is the target. Everything after it is prose — the pre-commit hook ignores it, so naming another file in a description does *not* grant access to it. To add a second file, give it its own line. (`NEW FILE` and similar markers are skipped, so the path after them is used.)
- [ ] `lib/AAPP/Hook.pm` -> Settings from `AAPP::Config`.
- [ ] `lib/AAPP/Runner/Companion.pm` -> Settings, writes and branch through the accessors.
- [ ] `lib/AAPP/Issue.pm` -> `user.name`, refs, branch.
- [ ] `lib/AAPP/Runner/Issue/Fix.pm` -> Ref and branch.
- [ ] `lib/AAPP/MiniPlan.pm` -> Ref and buffer path.
- [ ] `lib/AAPP/Pause.pm` -> Worktrees, branch, in-flight paths.
- [ ] `lib/AAPP/Hooks/PostRewrite.pm` -> Branch.
- [ ] `lib/AAPP/JSON.pm` -> `remote_json` through `Config::remote_url`.
- [ ] `lib/AAPP/Runner/Commit.pm` -> `branch_name`.
- [ ] `lib/AAPP/Runner/Plan/Start.pm` -> Branch.
- [ ] `lib/AAPP/Runner/Plan/Done.pm` -> Branch.
- [ ] `lib/AAPP/Runner/Plan/Abort.pm` -> Refs.
- [ ] `t/core/git_calls.t` -> The source scan (§2.3).
- [ ] `lib/docs/core/git_calls.md` -> Its contract line.

### 🛑 Out of Bounds (Do Not Touch)
- [ ] `lib/AAPP/Tests.pm` -> Test engine: P-134's.
- [ ] `lib/AAPP/TestRepo.pm` -> Test repository builder.

---

## ❓ 5. Open Questions (Optional / Gate)
*Use this section ONLY for genuine, unresolved decisions requiring human input. If the design is fully determined, write `*(None — design is fully specified)*`.*
*Do NOT populate with already-decided choices or answer questions yourself.*
*(None — design is fully specified)*

---

## 📦 6. Change Log & Refinement History
* **2026-11-12:** Plan frozen and activated into ⚡ In Development via freeze-start.
*Tracks how the plan evolved across sessions.*
* **2026-11-12:** Drafted from #229: the sites outside P-155 onto its accessors, and a source scan for every module.
* **Result:** the source scan finds no banned form; core run 402 tests, git starts 9.0k → 8.8k (the core runs few of these modules; the verb suites run most); suites green strict (438 Perl, 540 bash). `Companion.pm::_unregister` keeps its `--unset-all` writes: `Config::unset` refuses a multi-valued key (#230).
<!-- An implementation review adds `## 🔍 7. Implementation Review` (findings, `aapp review flag`) and
     `## 🧩 8. Review Fixes` (the implementer's answers, `aapp review fix`) here, written on first use.
     Neither is written by hand; `aapp review check <id>` lists what is still open (exit 1), so a
     `pre-done` gate can refuse a plan with open findings or unticked fixes. -->

