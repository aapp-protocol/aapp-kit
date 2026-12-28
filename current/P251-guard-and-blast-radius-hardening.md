# 🗺️ Plan P-251: Guard And Blast Radius Hardening
* **Created:** 2026-12-27
* **Last Refined:** 2026-12-28
* **Target Issue:** #169
* **Plan ID:** P-251
* **Changelog:** Fixed: the write guard decides a linked path by the file it leads to; Target File patterns count as overlaps in `conflict-check`, `start` and the other collision checks; `[0-9]` ranges match
* **Commit Mode:** microcommits
* **Changelog Mode:** plan
* **Status:** ⚡ In Development
* **Also Closes:** #194
* **Base:** `1605342f` (develop)
* **Worktree:** .workspace/P251 (plan/P251-guard-and-blast-radius-hardening)
* **Commits:** `92134658`, `cc6ceccf`, `62c728a3`, `9ea3b02a`
<!-- AAPP-PROTOCOL:START v0.9.0 -->
<!-- AAPP-INVARIANTS v0.9.0 -->
> ### ⚡ Critical Execution Invariants (Read Before Writing Code)
> 1. **Blast Radius Lock**: You are strictly confined to the files listed under `### 📂 Target Files`. If write-guard refuses an edit, **do NOT bypass it** with shell scripts or sed — ask the user to add the file to Target Files first.
> 2. **Changelog Requirement**: Every commit touching source code **must** update `CHANGELOG.md` (or `.plans/CHANGELOG.md`). Run syntax checks and automated tests *before* updating the changelog.
> 3. **Attribution Trailer**: Respect configured repo attribution (`git config aapp.aiAttribution`: `none | lax | strict | notes`). When operating in `lax` or `strict` mode, AI commits must carry standard emailless semantic trailers (`AI-Agent:`, `AI-Vendor:`, `AI-Model:`). Synthetic emails are forbidden.
> 4. **Plan-Bound Commits**: Commit implementation with `aapp commit [ note "<text>" ] [ agent <Agent> vendor <Vendor> model <Model> ] "<msg>"` (or set `AAPP_AGENT_*`) so the plan records its commits. Never stage or commit the plan file yourself — the helper commits it alone. `aapp done` archives only recorded work.
> 5. **Mid-Execution Bugs**:
>    - *Non-blocking* (a bug, gap or stale text, including outside your Target Files): do not fix it; log it as an issue (`aapp issue log <sev> <type> file <path> [ file <path> ]... "<symptom>"`) and continue your plan.
>    - *Blocking and unrelated to this plan's change* (even in one of your own Target Files): run `aapp issue hotfix file <path> [ file <path> ]... "<symptom>"` (`plan` after `hotfix` when it clearly needs its own plan) and stop; it logs the issue, queues it and blocks this plan (in a single checkout it also stashes your uncommitted work in those files). The fix runs in the main checkout (`aapp issue fix next-blocker`).
>    - *Caused by this plan's change, or in code it must rewrite anyway*: that is plan work; fix it here.
> 6. **User Documentation Sync**: If your implementation introduces or alters user-facing behavior, CLI commands/options, configuration flags, or operational workflows, you **must** update documentation in accordance with the locations and conventions defined in `.agents/PROJECT.MD` (e.g. `MANUAL.md`, `README.md`, or `docs/`). End users and adopters must never be left guessing about new or changed system behavior. Documentation files and `.agents/PROJECT.MD` are always-allowed workspace invariants.
> 7. **Architecture & Codemap Sync**: If your implementation introduces new files, functions, CLI verbs, or alters architectural boundaries, you **must** update `ARCHITECTURE.md` and `.agents/CODEMAP.md` (or repo-root `CODEMAP.md`). Both files are always-allowed workspace invariants. A group member (`* **Group:**`) leaves both to its group plan's `## Architecture & Codemap` section, which the group's `done` applies.
> 8. **Fail-Closed Invariant**: Silent fallbacks (`|| true`, `|| pwd`, unchecked defaults, empty catch blocks) are strictly prohibited. Every operation must fail closed with a clear diagnostic unless a fallback is explicitly justified in code comments and registered under §2's Fallback Inventory.
> 9. **Execution Scratchpad (Optional Helper)**: Use `.plans/pickup/scratch/<plan-id>.md` as a shared working board when a task benefits from it—jotting notes, edge cases, or breaking a large §3 task into micro-tasks to resume across sessions or delegate to subagents (tick the §3 task only once its micro-tasks are verified). Check it when resuming if non-empty, and update its `Handoff State` before yielding. Out-of-scope findings still follow Invariant 5 at once, and anything that must last goes into the plan or a commit before done/abort removes the file; never cite the scratch file in a plan, a commit or the changelog.
> 10. **Project Rules**: Apply every rule in `.agents/PROJECT.MD` while implementing: its conventions, checks and documentation targets bind this plan as much as the invariants above.
<!-- AAPP-PROTOCOL:END -->

---

## 1. Context & Architectural Goal
The blast radius has holes where a path is compared as the text it was written in:

- **#169:** the write guard folds `.` and `..` but never follows a symbolic link. A write to `src/link.txt`, a link into another repository, is decided as `src/link.txt` and changes the other repository. A link to a file inside the repository passes the same way, even when that file is Out of Bounds.
- **#194:** `conflict-check`, `conflict-free` and the activation gate compare Target Files as plain strings: `src/*.sh` and `src/a.sh` pass as disjoint, although the guard and the pre-commit hook read the first as a pattern.
- **Ranges:** `AAPP::Paths::glob_to_regex` escapes the `-` in `[0-9]`, so the class matches `0`, `-` and `9` only, and `[!a]` matches `!` and `a`. #194 depends on this matcher.

**Goal:** one rule for each comparison, used everywhere: the guard decides a write by the file it lands in, and two Target File entries collide when one path can match both.

**Reach:** the write guard sees only edit tools that call a `PreToolUse` hook. An edit made any other way (another agent, `sed`, a script, a person) first meets the pre-commit hook, which sees a change to a file of this repository and not one made through a link in another repository. The overlap checks run in the `aapp` commands and hold for every agent.

**Not in this plan:** protecting the kit's own hooks and skills (P-263).

**Constraints:** the guard stays quick (no git started for a path in the checkout); core Perl only; nothing here is a defence against a determined actor, which stays the deployment's job.

---

## 2. Technical Blueprint

### 2.1 Real paths (`AAPP::Paths::real_path`)
- `real_path($path)`: the absolute path with `.` and `..` folded first (`abs_path`), then every symbolic link followed, component by component with `readlink`. A part that does not exist is kept as written, so a new file and a dangling link both get the path a write would create. Returns undef for a loop (more than `LINK_MAX_HOPS`, 40, in `AAPP::Constants`).
- `Cwd::realpath` is not used: it gives no answer for a path whose folder does not exist yet.

### 2.2 The write guard (`AAPP::Hooks::WriteGuard`)
- `canonicalize_path` leaves; its callers use `AAPP::Paths::abs_path` or `real_path`. An empty target still exits 0 before either is called.
- The guard holds two paths: the **written** path (`abs_path`) and the **real** path (`real_path`). A loop is denied (`out_of_bounds`).
- **Self-protection** (kit hooks, skills, settings) stays as it is: checked on the written path, before links are followed, so a bridged `.claude/skills/aapp-*` path is refused as today.
- **The credentials list** is checked on both paths; a match on either denies.
- **Everything after that** uses the real path only: same repository, companion, allowlist, pause, always-allowed files, plan binding, Out of Bounds, Target Files. The folders it is compared with (repository root, primary root, git common dir, `.plans`, `.agents`, `.offline`, companion paths, allowlist entries) go through `real_path` too, so a repository, `/tmp` or `~/.claude` reached through a link keeps working.
- What follows for a link:
  - **To another file of the repository:** that file must be a Target File and not Out of Bounds. This is what the pre-commit hook sees, since git records the change on that file.
  - **Into a companion:** the companion's own guard decides. The payload is handed over unchanged; the companion's guard follows the link itself.
  - **Anywhere else outside:** denied, unless the real path is under an allowlist entry (built in, or `aapp.allowPath`). Listing the link as a Target File does not grant it.
- **Message:** when the two paths differ, a denial names both: `File 'src/link.txt' (a link to '<real path>') …`, followed by the present text.

### 2.3 Patterns (`AAPP::Paths`)
- `glob_tokens($glob)` cuts a pattern into tokens (character, `?`, class, `*`, `**`, and the optional folders of `**/`); `glob_to_regex` is built from it, so there is one reading of a pattern.
- **Classes:** ranges (`[0-9]`) and negation (`[!a]`, `[^a]`) work as in a shell, and a class never matches `/`. A `[` without its `]` is a plain character.
- `patterns_overlap($a, $b)`: 1 when one path can match both entries, each read as `match_pattern_list` reads it (exact path, folder ending in `/`, or pattern). Equal entries and two plain paths are answered by string comparison; a plain path against a pattern by `match_pattern_list`; two patterns by walking both token lists together, with the pairs already seen remembered. No file system and no git: files that do not exist yet count.
- Two classes are compared over the ASCII characters; beyond ASCII they count as overlapping only when both are negated.

### 2.4 Where entries are compared
| Question | Place | Now uses |
| :--- | :--- | :--- |
| Do two plans collide? | `AAPP::Plan::compare_targets` (`conflict-check`, `conflict-free`, waves); `AAPP::Health` Pair 7 | `patterns_overlap` |
| Who holds this entry? | `AAPP::Amend::claims_for_path` (activation gate, amend requests, `plan status`, `freed_notice`) | `patterns_overlap` |
| Does a pending blocker fix touch my targets? | `AAPP::Plan::activation_gate` | `match_pattern_list` |
| Does a plan list this fixed file? | `AAPP::Issue::check_collisions`, `notice_listing_plans` | `match_pattern_list` |
| Is this file one of my own targets? | `AAPP::Runner::Amend` (`request`, `deviation`), `AAPP::Runner::Issue::Hotfix`, `AAPP::Review::is_target` | `match_pattern_list` |

- **What is named:** a collision names the plain path when one of the two entries is one, else the first plan's pattern. The JSON fields keep their shape.
- **Claims:** a claim gains `target`, the holder's entry. The activation gate adds it when it differs: `Shares Target File 'src/a.sh' with in-flight plan 'P-3' (its 'src/*.sh')!`. An owner's record of a landed amendment still claims nothing by itself; the plan's other entries are weighed on their own.
- **Shared documents** stay exempt (`is_shared_doc`), a folder or pattern below `docs/` included.
- **Stays exact:** the files a small fix declares (`AAPP::MiniPlan`, `aapp issue close`). A pattern there would loosen the size limits.

### 2.5 Effect on running plans
A plan started before this lands keeps running; an overlap by pattern shows at the next `start`, `conflict-check` or planning health check.

### 🔄 Migration & Compatibility Strategy
- **Compatibility Mode**: `Clean Break` (Default)
- **Fallback Inventory**: `None (Clean Break)`

---

## 🔨 3. Implementation Steps & Execution Checklist
*New tests are written first and seen to fail.*

### Phase 1: Path helpers
- [x] Task 1.1: `real_path` and `LINK_MAX_HOPS` (§2.1). Tests: Required Tests, Task 1.1.
- [x] Task 1.2: `glob_tokens`, `glob_to_regex` built from it, `patterns_overlap` (§2.3). Tests: Required Tests, Task 1.2.

### Phase 2: The write guard
- [x] Task 2.1: the written and the real path: `canonicalize_path` removed, self-protection kept on the written path, credentials on both, every later decision on the real path with the compared folders resolved too, denials naming both paths (§2.2). Tests: Required Tests, Task 2.1.

### Phase 3: Overlaps
- [x] Task 3.1: `compare_targets` and Pair 7 (§2.4). Tests: Required Tests, Task 3.1.
- [x] Task 3.2: `claims_for_path` with `target`, and the activation gate with its pending-fix check (§2.4). Tests: Required Tests, Task 3.2.
- [x] Task 3.3: `check_collisions`, `notice_listing_plans`, and the own-target checks in `Amend`, `Hotfix` and `Review` (§2.4). Tests: Required Tests, Task 3.3.

### Phase 4: Documentation
- [ ] Task 4.1: contracts: `paths.md`, `write-guard.md`, `plan_resolver.md`, `plan.md` ("targets compare exactly" becomes the overlap rule), `amend.md`, `issue.md`, `companion.md`, `review.md`; one line per new test.
- [ ] Task 4.2: user pages: `02-blast-radius-engine.md` (links, patterns, which edits the guard sees), `13-planning-health-engine.md` (Pair 7), `02-cli-commands-and-verbs.md` (`conflict-check`), `03-configuration-matrix.md` (`aapp.allowPath` and links), `17-companion-development.md`, `blast-radius-recovery.md` (a refused link and what to do) and `CHEATSHEET.md`.
- [ ] Task 4.3: `ARCHITECTURE.md` (Layer 1, Plan Conflict Audit) and `.agents/CODEMAP.md` (`Paths`, `Amend`, the write guard).

### Phase 5: Verification
- [ ] Task 5.1: run the full kit suite (`./aapp test strict quiet`) and syntax checks.
- [ ] Task 5.2: log every finding outside the Target Files as an issue (`aapp issue log`); none stays in chat only.

### Required Tests
Task 1.1:
- `t/core/paths.t::test_real_path_follows_links` (new): a linked file, a linked folder, a chain, a relative link, a dangling link, a new file in a new folder; a loop gives undef.

Task 1.2:
- `t/core/paths.t::test_glob_classes` (new): `[0-9]` matches `5` and not `-`; `[!a]` and `[^a]`; no class matches `/`; an unclosed `[`.
- `t/core/paths.t::test_patterns_overlap` (new): a table of pairs, each checked in both orders: plain, folder, `*`, `?`, classes, `**`, disjoint patterns with a common start.
- `t/core/write-guard.t::test_glob_targets` (altered): `migrations/5_x.sql` is allowed.

Task 2.1:
- `t/core/write-guard.t::test_links_decide_by_real_file` (new): a link to a Target File allowed; to an Out of Bounds or undeclared file denied; to a path outside denied although the link is a Target File, naming both paths; a linked folder and a dangling link alike; a link to a credentials file denied (`hard_deny`); a loop denied; a skill bridged by a link still denied (`self_protection`).
- `t/core/write-guard.t::test_linked_roots_still_match` (new): a repository opened through a link, and an `aapp.allowPath` folder that is a link, decide as before.
- `t/verb/companion.t::test_companion_guard_follows_links` (new): a link into an AAPP companion is decided by the companion's plan; a companion's link that leads out of it is denied.
- Checked unchanged: `test_self_protection`, `test_external_paths_and_precedence`, `test_linked_worktree_and_held_plans`, `test_workspace_worktree_reads_its_buffer`, `test_plans_as_linked_worktree`, `test_pause_blocks_code_writes`, `test_companion_guard_delegation_aapp`.

Task 3.1:
- `t/verb/plan/conflict-check.t::test_conflict_check_matches_patterns` (new; calls added to action A042 in `t/actions/E1.pm`): pattern against path, folder against path, pattern against pattern; exit 1 naming the path; disjoint patterns exit 0.
- `t/core/plan_resolver.t::test_pair7_matches_patterns` (new).
- Checked unchanged: the other `conflict-check` and `conflict-free` tests, which read A042.

Task 3.2:
- `t/verb/plan/start.t::test_pattern_target_blocks_start` (new): a plan in development holds `src/*.py`; a plan with `src/a.py` is refused, both entries named.
- `t/verb/plan/start.t::test_pending_fix_under_pattern_blocks_start` (new).
- `t/verb/amend.t::test_request_under_anothers_pattern_waits` (new): the request names the holder.

Task 3.3:
- `t/verb/issue.t::test_collision_by_pattern` (new): `issue fix` and `close` name a plan that lists the file by pattern.
- `t/verb/amend.t::test_own_pattern_covers_file` (new): a request for a file the plan's own pattern covers is refused; a deviation naming it is taken.
- `t/verb/issue.t::test_hotfix_own_pattern_targets_parent` (new): a hotfix on a file the member's own pattern covers targets the feature branch.
- `t/verb/review.t::test_flag_file_under_pattern` (new): a finding on a file a target pattern covers is taken as the plan's own.

---

## 💥 4. Blast Radius & System Boundaries
*Shares files with P-260 (`WriteGuard.pm`, `Plan.pm`, `companion.t`, docs): the two are not in development at the same time. Either order works; the second one applies `real_path` to the companion folders the first one compares.*

### 📂 Target Files (Modifications & Additions)
> **Rule for Execution Agent:** You are strictly forbidden from modifying any files outside of this explicit list without prior human approval.
>
> **Authoring rule:** the **first** `backticked path` on a line is the target. Everything after it is prose — the pre-commit hook ignores it, so naming another file in a description does *not* grant access to it. To add a second file, give it its own line. (`NEW FILE` and similar markers are skipped, so the path after them is used.)
- [ ] `lib/AAPP/Constants.pm` -> `LINK_MAX_HOPS` (Task 1.1).
- [ ] `lib/AAPP/Paths.pm` -> `real_path`, pattern tokens and overlap (Tasks 1.1, 1.2).
- [ ] `lib/AAPP/Health.pm` -> Pair 7 by overlap (Task 3.1).
- [ ] `lib/AAPP/Issue.pm` -> collisions by pattern (Task 3.3).
- [ ] `lib/AAPP/Hooks/WriteGuard.pm` -> written and real path (Task 2.1).
- [ ] `lib/AAPP/Plan.pm` -> `compare_targets`, `activation_gate` (Tasks 3.1, 3.2).
- [ ] `lib/AAPP/Amend.pm` -> `claims_for_path` (Task 3.2).
- [ ] `lib/AAPP/Runner/Amend.pm` -> own-target checks (Task 3.3).
- [ ] `lib/AAPP/Runner/Issue/Hotfix.pm` -> own-target check (Task 3.3).
- [ ] `lib/AAPP/Review.pm` -> `is_target` (Task 3.3).
- [ ] `t/core/paths.t` -> new tests (Phase 1).
- [ ] `t/core/plan_resolver.t` -> Pair 7 (Task 3.1).
- [ ] `t/core/write-guard.t` -> new and altered tests (Tasks 1.2, 2.1).
- [ ] `t/verb/companion.t` -> new test (Task 2.1).
- [ ] `t/actions/E1.pm` -> pattern plans in A042 (Task 3.1).
- [ ] `t/verb/plan/conflict-check.t` -> new test (Task 3.1).
- [ ] `t/verb/plan/start.t` -> new tests (Task 3.2).
- [ ] `t/verb/amend.t` -> new tests (Tasks 3.2, 3.3).
- [ ] `t/verb/review.t` -> new test (Task 3.3).
- [ ] `t/verb/issue.t` -> new tests (Task 3.3).
- [ ] `lib/docs/core/paths.md` -> contract (Task 4.1).
- [ ] `lib/docs/core/write-guard.md` -> contract (Task 4.1).
- [ ] `lib/docs/core/plan_resolver.md` -> contract (Task 4.1).
- [ ] `lib/docs/verbs/plan.md` -> contract (Task 4.1).
- [ ] `lib/docs/verbs/amend.md` -> contract (Task 4.1).
- [ ] `lib/docs/verbs/issue.md` -> contract (Task 4.1).
- [ ] `lib/docs/verbs/companion.md` -> contract (Task 4.1).
- [ ] `lib/docs/verbs/review.md` -> contract (Task 4.1).
- [ ] `docs/concepts/02-blast-radius-engine.md` -> links, patterns, which edits the guard sees (Task 4.2).
- [ ] `docs/reference/13-planning-health-engine.md` -> Pair 7 (Task 4.2).
- [ ] `docs/reference/02-cli-commands-and-verbs.md` -> `conflict-check` (Task 4.2).
- [ ] `docs/reference/03-configuration-matrix.md` -> `aapp.allowPath` (Task 4.2).
- [ ] `docs/reference/17-companion-development.md` -> links and the guard (Task 4.2).
- [ ] `docs/recipes/troubleshooting/blast-radius-recovery.md` -> a refused link (Task 4.2).
- [ ] `CHEATSHEET.md` -> `conflict-check` (Task 4.2).
- [ ] `ARCHITECTURE.md` -> Layer 1, Plan Conflict Audit (Task 4.3).
- [ ] `.agents/CODEMAP.md` -> owners (Task 4.3).

### 🛑 Out of Bounds (Do Not Touch)
- [ ] `lib/AAPP/Hooks/PreCommit.pm` -> already matches staged files by pattern; git records a change on the real file.
- [ ] `lib/AAPP/MiniPlan.pm` -> a fix's declared files stay exact.
- [ ] `lib/AAPP/Runner/Issue/Close.pm` -> a fix's declared files stay exact.

### Amendments
- **DEV-1** 2026-12-28 · `lib/AAPP/Paths.pm` · Two classes are compared exactly over all characters, not over ASCII only: trying each range's edges needs less code and also finds [é] inside [à-ü].
- **DEV-2** 2026-12-28 · `lib/AAPP/Plan.pm` · freed_notice also finds waiting requests by overlap: a freed pattern would otherwise name none of the files it covered.

---

## ❓ 5. Open Questions (Optional / Gate)
*(None — design is fully specified)*

---

## 📦 6. Change Log & Refinement History
* **2026-12-28:** Plan frozen and activated into ⚡ In Development via freeze-start.
*Tracks how the plan evolved across sessions.*
* **2026-12-27:** Plan initialized from issue #169.
* **2026-12-28:** Design, test inventory and Target Files written for #169 and #194, `[0-9]` ranges included since #194 depends on them; protection of the kit's hooks and skills is P-263.

