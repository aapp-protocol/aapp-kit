# 🗺️ Plan P-251: Guard And Blast Radius Hardening
* **Created:** 2026-12-27
* **Last Refined:** 2026-12-28
* **Target Issue:** #169
* **Plan ID:** P-251
* **Changelog:** Fixed: the write guard decides a linked path by the file it leads to and protects the kit's hooks and skills in mounted worktrees; Target File patterns count as overlaps in `conflict-check`, `start` and the other collision checks; `[0-9]` ranges match
* **Commit Mode:** microcommits
* **Changelog Mode:** plan
* **Status:** 🟣 Under Review
* **Also Closes:** #143, #194
* **Base:** none
* **Commits:** none
<!-- AAPP-PROTOCOL:START v0.9.0 -->
<!-- AAPP-PROTOCOL:END -->

---

## 1. Context & Architectural Goal
The blast radius has holes where a path is compared as the text it was written in:

- **#169:** the write guard folds `.` and `..` but never follows a symbolic link. A write to `src/link.txt`, a link into another repository, is decided as `src/link.txt` and changes the other repository. A link to a file inside the repository passes the same way, even when that file is Out of Bounds.
- **#143:** the guard protects `.agents/skills/aapp-*` and `plan`, not the start skill `aapp`.
- **Protection in mounted worktrees:** `.agents` and `.githooks` are worktrees of their own in every installed repository. The guard makes a path relative to its worktree before it checks protection, so `.githooks/pre-commit` becomes `pre-commit` and `.agents/skills/aapp-done/SKILL.md` becomes `skills/aapp-done/SKILL.md`: both are allowed today. Following links (#169) would send every bridged `.claude/skills/aapp-*` path the same way, so it is fixed here.
- **#194:** `conflict-check`, `conflict-free` and the activation gate compare Target Files as plain strings: `src/*.sh` and `src/a.sh` pass as disjoint, although the guard and the pre-commit hook read the first as a pattern.
- **Ranges:** `AAPP::Paths::glob_to_regex` escapes the `-` in `[0-9]`, so the class matches `0`, `-` and `9` only, and `[!a]` matches `!` and `a`. #194 depends on this matcher.

**Goal:** one rule for each comparison, used everywhere: a write is decided by the file it lands in, protected paths come from one list, and two Target File entries collide when one path can match both.

**Constraints:** the guard stays quick (no git started for a path in the checkout); core Perl only; nothing here is a defence against a determined actor, which stays the deployment's job.

---

## 2. Technical Blueprint

### 2.1 Real paths (`AAPP::Paths::real_path`)
- `real_path($path)`: the absolute path with `.` and `..` folded first (`abs_path`), then every symbolic link followed, component by component with `readlink`. A part that does not exist is kept as written, so a new file and a dangling link both get the path a write would create. Returns undef for a loop (more than `LINK_MAX_HOPS`, 40, in `AAPP::Constants`).
- `Cwd::realpath` is not used: it gives no answer for a path whose folder does not exist yet.

### 2.2 The write guard (`AAPP::Hooks::WriteGuard`)
- `canonicalize_path` leaves; its callers use `AAPP::Paths::abs_path` or `real_path`. An empty target still exits 0 before either is called.
- The guard holds two paths: the **written** path (`abs_path`) and the **real** path (`real_path`). A loop is denied (`out_of_bounds`).
- **Protection and the credentials list** are checked on both, as absolute paths; a match on either denies. This makes them independent of the worktree a path lies in.
- **Everything after that** uses the real path only: same repository, companion, allowlist, pause, always-allowed files, plan binding, Out of Bounds, Target Files. The folders it is compared with (repository root, primary root, git common dir, `.plans`, `.agents`, `.offline`, companion paths, allowlist entries) go through `real_path` too, so a repository, `/tmp` or `~/.claude` reached through a link keeps working.
- What follows for a link:
  - **To another file of the repository:** that file must be a Target File and not Out of Bounds. This is what the pre-commit hook sees, since git records the change on that file.
  - **Into a companion:** the companion's own guard decides. The payload is handed over unchanged; the companion's guard follows the link itself.
  - **Anywhere else outside:** denied, unless the real path is under an allowlist entry (built in, or `aapp.allowPath`). Listing the link as a Target File does not grant it.
- **Message:** when the two paths differ, a denial names both: `File 'src/link.txt' (a link to '<real path>') …`, followed by the present text.

### 2.3 One list of protected paths (`AAPP::Paths`)
- `our @PROTECTED_PATHS`, at the top of the module, one row per rule: a pattern and its reason. `protected_reason($path)` returns the reason, or undef; it matches a relative and an absolute path alike.
- Rows: kit settings and skills (`.claude/settings.json`, `.claude/settings.local.json`, `.agents/claude/`, and in `.agents/skills/` and `.claude/skills/`: `aapp`, `aapp-*`, `plan`); hooks (`.githooks/`, `.git/hooks/`); `.git/config`; `.cursor/rules/`. A skill is matched by its whole folder name: `aapp` and `plan` exactly, so a project's own `aapplication` or `planner` skill stays free.
- Three copies leave: the regexes in `WriteGuard`, `@SELF_PROTECTED` in `AAPP::Health` (Pair 5) and `@PROTECTED` in `AAPP::Issue` (`check_protected`). Pair 5 and `issue fix` thereby also refuse the `aapp` and `plan` skills and `.git/config`. Their own message texts stay; Pair 5 ends each with `Move it to Out of Bounds.`, and for kit settings and skills adds that the source is `templates/`.

### 2.4 Patterns (`AAPP::Paths`)
- `glob_tokens($glob)` cuts a pattern into tokens (character, `?`, class, `*`, `**`, and the optional folders of `**/`); `glob_to_regex` is built from it, so there is one reading of a pattern.
- **Classes:** ranges (`[0-9]`) and negation (`[!a]`, `[^a]`) work as in a shell, and a class never matches `/`. A `[` without its `]` is a plain character.
- `patterns_overlap($a, $b)`: 1 when one path can match both entries, each read as `match_pattern_list` reads it (exact path, folder ending in `/`, or pattern). Equal entries and two plain paths are answered by string comparison; a plain path against a pattern by `match_pattern_list`; two patterns by walking both token lists together, with the pairs already seen remembered. No file system and no git: files that do not exist yet count.
- Two classes are compared over the ASCII characters; beyond ASCII they count as overlapping only when both are negated.

### 2.5 Where entries are compared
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

### 2.6 Effect on running plans
A plan started before this lands keeps running; an overlap by pattern shows at the next `start`, `conflict-check` or planning health check.

### 🔄 Migration & Compatibility Strategy
- **Compatibility Mode**: `Clean Break` (Default)
- **Fallback Inventory**: `None (Clean Break)`

---

## 🔨 3. Implementation Steps & Execution Checklist
*New tests are written first and seen to fail.*

### Phase 1: Path helpers
- [ ] Task 1.1: `real_path` and `LINK_MAX_HOPS` (§2.1). Tests: Required Tests, Task 1.1.
- [ ] Task 1.2: `@PROTECTED_PATHS` and `protected_reason`; `AAPP::Health` and `AAPP::Issue` read them, their own lists removed (§2.3). Tests: Required Tests, Task 1.2.
- [ ] Task 1.3: `glob_tokens`, `glob_to_regex` built from it, `patterns_overlap` (§2.4). Tests: Required Tests, Task 1.3.

### Phase 2: The write guard
- [ ] Task 2.1: protection and the credentials list on the written and the real path; `canonicalize_path` removed (§2.2). Tests: Required Tests, Task 2.1.
- [ ] Task 2.2: every later decision on the real path, the compared folders resolved too, denials naming both paths (§2.2). Tests: Required Tests, Task 2.2.

### Phase 3: Overlaps
- [ ] Task 3.1: `compare_targets` and Pair 7 (§2.5). Tests: Required Tests, Task 3.1.
- [ ] Task 3.2: `claims_for_path` with `target`, and the activation gate with its pending-fix check (§2.5). Tests: Required Tests, Task 3.2.
- [ ] Task 3.3: `check_collisions`, `notice_listing_plans`, and the own-target checks in `Amend`, `Hotfix` and `Review` (§2.5). Tests: Required Tests, Task 3.3.

### Phase 4: Documentation
- [ ] Task 4.1: contracts: `paths.md`, `write-guard.md`, `plan_resolver.md`, `plan.md` ("targets compare exactly" becomes the overlap rule), `amend.md`, `issue.md`, `companion.md`, `review.md`; one line per new test.
- [ ] Task 4.2: user pages: `02-blast-radius-engine.md` (links, protected list, patterns), `13-planning-health-engine.md`, `01-lifecycle-state-machine.md`, `02-cli-commands-and-verbs.md` (`conflict-check`), `03-configuration-matrix.md` (`aapp.allowPath` and links), `17-companion-development.md`, `blast-radius-recovery.md` (a refused link and what to do), `CHEATSHEET.md`, and the Pair 5 rule in `templates/seeds/AGENTS.md`.
- [ ] Task 4.3: `ARCHITECTURE.md` (Layer 1, Plan Conflict Audit) and `.agents/CODEMAP.md` (`Paths`, `Amend`, the write guard).

### Phase 5: Verification
- [ ] Task 5.1: run the full kit suite (`./aapp test strict quiet`) and syntax checks.
- [ ] Task 5.2: log every finding outside the Target Files as an issue (`aapp issue log`); none stays in chat only.

### Required Tests
Task 1.1:
- `t/core/paths.t::test_real_path_follows_links` (new): a linked file, a linked folder, a chain, a relative link, a dangling link, a new file in a new folder; a loop gives undef.

Task 1.2:
- `t/core/paths.t::test_protected_reason` (new): every row, relative and absolute; `aapplication`, `planner` and a custom skill are free.
- `t/core/plan_resolver.t::test_pair5_self_protection` (altered): the `aapp` and `plan` skills are refused too.
- `t/verb/issue.t::test_protected_file_refused` (altered): the `aapp` skill is refused too.

Task 1.3:
- `t/core/paths.t::test_glob_classes` (new): `[0-9]` matches `5` and not `-`; `[!a]` and `[^a]`; no class matches `/`; an unclosed `[`.
- `t/core/paths.t::test_patterns_overlap` (new): a table of pairs, each checked in both orders: plain, folder, `*`, `?`, classes, `**`, disjoint patterns with a common start.
- `t/core/write-guard.t::test_glob_targets` (altered): `migrations/5_x.sql` is allowed.

Task 2.1:
- `t/core/write-guard.t::test_self_protection` (altered): the `aapp` start skill, canonical and bridged.
- `t/core/write-guard.t::test_protection_in_mounted_worktrees` (new): with `.agents` and `.githooks` as worktrees, hooks, skills and settings are denied, directly and through a plan worktree's links; `.agents/PROJECT.MD` stays writable.

Task 2.2:
- `t/core/write-guard.t::test_links_decide_by_real_file` (new): a link to a Target File allowed; to an Out of Bounds or undeclared file denied; to a path outside denied although the link is a Target File, naming both paths; a linked folder and a dangling link alike; a loop denied.
- `t/core/write-guard.t::test_linked_roots_still_match` (new): a repository opened through a link, and an `aapp.allowPath` folder that is a link, decide as before.
- `t/verb/companion.t::test_companion_guard_follows_links` (new): a link into an AAPP companion is decided by the companion's plan; a companion's link that leads out of it is denied.
- Checked unchanged: `test_external_paths_and_precedence`, `test_linked_worktree_and_held_plans`, `test_workspace_worktree_reads_its_buffer`, `test_plans_as_linked_worktree`, `test_pause_blocks_code_writes`, `test_companion_guard_delegation_aapp`.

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
- [ ] `lib/AAPP/Paths.pm` -> `real_path`, protected paths, pattern tokens and overlap (Tasks 1.1-1.3).
- [ ] `lib/AAPP/Health.pm` -> Pair 5 from the one list; Pair 7 by overlap (Tasks 1.2, 3.1).
- [ ] `lib/AAPP/Issue.pm` -> `check_protected` from the one list; collisions by pattern (Tasks 1.2, 3.3).
- [ ] `lib/AAPP/Hooks/WriteGuard.pm` -> written and real path (Tasks 2.1, 2.2).
- [ ] `lib/AAPP/Plan.pm` -> `compare_targets`, `activation_gate` (Tasks 3.1, 3.2).
- [ ] `lib/AAPP/Amend.pm` -> `claims_for_path` (Task 3.2).
- [ ] `lib/AAPP/Runner/Amend.pm` -> own-target checks (Task 3.3).
- [ ] `lib/AAPP/Runner/Issue/Hotfix.pm` -> own-target check (Task 3.3).
- [ ] `lib/AAPP/Review.pm` -> `is_target` (Task 3.3).
- [ ] `t/core/paths.t` -> new tests (Phase 1).
- [ ] `t/core/plan_resolver.t` -> Pairs 5 and 7 (Tasks 1.2, 3.1).
- [ ] `t/core/write-guard.t` -> new and altered tests (Tasks 1.3, 2.1, 2.2).
- [ ] `t/verb/companion.t` -> new test (Task 2.2).
- [ ] `t/actions/E1.pm` -> pattern plans in A042 (Task 3.1).
- [ ] `t/verb/plan/conflict-check.t` -> new test (Task 3.1).
- [ ] `t/verb/plan/start.t` -> new tests (Task 3.2).
- [ ] `t/verb/amend.t` -> new tests (Tasks 3.2, 3.3).
- [ ] `t/verb/review.t` -> new test (Task 3.3).
- [ ] `t/verb/issue.t` -> new and altered tests (Tasks 1.2, 3.3).
- [ ] `lib/docs/core/paths.md` -> contract (Task 4.1).
- [ ] `lib/docs/core/write-guard.md` -> contract (Task 4.1).
- [ ] `lib/docs/core/plan_resolver.md` -> contract (Task 4.1).
- [ ] `lib/docs/verbs/plan.md` -> contract (Task 4.1).
- [ ] `lib/docs/verbs/amend.md` -> contract (Task 4.1).
- [ ] `lib/docs/verbs/issue.md` -> contract (Task 4.1).
- [ ] `lib/docs/verbs/companion.md` -> contract (Task 4.1).
- [ ] `lib/docs/verbs/review.md` -> contract (Task 4.1).
- [ ] `docs/concepts/02-blast-radius-engine.md` -> links, protected list, patterns (Task 4.2).
- [ ] `docs/reference/13-planning-health-engine.md` -> Pairs 5 and 7 (Task 4.2).
- [ ] `docs/reference/01-lifecycle-state-machine.md` -> Pair 5 line (Task 4.2).
- [ ] `docs/reference/02-cli-commands-and-verbs.md` -> `conflict-check` (Task 4.2).
- [ ] `docs/reference/03-configuration-matrix.md` -> `aapp.allowPath` (Task 4.2).
- [ ] `docs/reference/17-companion-development.md` -> links and the guard (Task 4.2).
- [ ] `docs/recipes/troubleshooting/blast-radius-recovery.md` -> a refused link (Task 4.2).
- [ ] `CHEATSHEET.md` -> protected paths, `conflict-check` (Task 4.2).
- [ ] `templates/seeds/AGENTS.md` -> Pair 5 rule (Task 4.2).
- [ ] `ARCHITECTURE.md` -> Layer 1, Plan Conflict Audit (Task 4.3).
- [ ] `.agents/CODEMAP.md` -> owners (Task 4.3).

### 🛑 Out of Bounds (Do Not Touch)
- [ ] `lib/AAPP/Hooks/PreCommit.pm` -> already matches staged files by pattern; git records a change on the real file.
- [ ] `lib/AAPP/MiniPlan.pm` -> a fix's declared files stay exact.
- [ ] `lib/AAPP/Runner/Issue/Close.pm` -> a fix's declared files stay exact.

---

## ❓ 5. Open Questions (Optional / Gate)
*(None — design is fully specified)*

---

## 📦 6. Change Log & Refinement History
*Tracks how the plan evolved across sessions.*
* **2026-12-27:** Plan initialized from issue #169.
* **2026-12-28:** Design, test inventory and Target Files written for #169, #143 and #194; protection in mounted worktrees and `[0-9]` ranges included, since both fixes depend on them.

