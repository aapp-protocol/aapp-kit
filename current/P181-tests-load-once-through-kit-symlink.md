# 🗺️ Plan P-181: Tests Load Once Through Kit Symlink
* **Created:** 2026-11-21 | **Last Refined:** 2026-11-21
* **Target Issue / Milestone:** #259
* **Plan ID:** P-181
* **Changelog:** Fixed: aapp resolves the aapp-kit link to the kit's real path, so a test run through it loads each test file once and messages name the clone in use; the done gate and the docs run tests as aapp test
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
- `aapp` on PATH reaches the kit through the `aapp-kit` link (`aapp develop`), so the dispatcher exports `AAPP_BASE` as the link path.
- `AAPP::Tests->new` takes that path as is. The runner loads the test files under it; tests that build their own harness load them again under `$KIT_ROOT` (the real path).
- `require` keys `%INC` by the path string, so each file compiles twice: `t/actions/E*.pm` die (`register_action(A200): already registered`) and three `test_engine.t` tests fail (#259). Present since P-125.
- It went unseen because the `pre-done` gate and the docs run tests as `./aapp test`, where the kit is the real path.
- Goal: the kit path is resolved where it is found, so every consumer sees one spelling, the real one, and names the clone whose code runs; every test run in the gate and the docs goes through `aapp` on PATH, the route users take.

---

## 2. Technical Blueprint
- **Kit path, resolved where it is found:** the dispatcher's `find_kit` (`aapp`) returns the installed kit `<data home>/aapp-kit` as its real path (`Cwd::realpath`), so `AAPP_BASE`, `AAPP_LIB` and `AAPP_TEMPLATES` hold it. `AAPP::Paths::kit_dir` does the same for its `<data home>/aapp-kit` answer, which hooks run by a plain `git commit` use. `AAPP::Tests` is unchanged: its kit and `$KIT_ROOT` now agree.
  - Unchanged: a clone run as `./aapp` (already its real path); a copied install (a real folder); `develop`, `install`, `uninstall` (they act on `install_dir()`, the link itself); `aapp_command` (`AAPP_SCRIPT_DIR`).
  - Messages that print the kit (`aapp hooks` samples Location, the plugin registry and test directory refusals, `init` errors) name the linked clone instead of `~/.local/share/aapp-kit`.
  - Consequence: `pool_errors` (skipped while `kit ne $KIT_ROOT`) now runs on a run through the link too.
- **Tests (failure first):**
  - `t/core/paths.t::test_kit_dir_resolves_link`: with no `AAPP_LIB` and `<data home>/aapp-kit` a link to a kit, `kit_dir` returns the kit's real path.
  - `t/core/install.t::test_linked_kit_runs_as_real_path`: a kit linked as `<data home>/aapp-kit` and run through a link on PATH reports the kit's real path (the `aapp hooks` samples Location line).
  - The three #259 tests in `test_engine.t` pass when run as `aapp test` through the link.
- **Done gate:** `.agents/hooks/test-gate.sh` runs `aapp test strict quiet` and `aapp review check`, never `./aapp`; re-pinned with `aapp hook-hash .agents/hooks/test-gate.sh pre-done 900 gate`.
- **Docs:** tests are run as `aapp test` after `./aapp develop` (an installed kit ships no `t/`). `./aapp` stays only for `./aapp develop` and `./aapp install`, which run before `aapp` is on PATH.

### 🔄 Migration & Compatibility Strategy
- **Compatibility Mode**: `Clean Break`
- **Fallback Inventory**: `None (Clean Break)`

---

## 🔨 3. Implementation Steps & Execution Checklist

### Phase 1: Failure first
- [ ] Task 1.1: Add `test_kit_dir_resolves_link` to `t/core/paths.t` and its line to `lib/docs/core/paths.md`; it fails.
- [ ] Task 1.2: Add `test_linked_kit_runs_as_real_path` to `t/core/install.t` and its line to `lib/docs/core/install.md`; it fails.

### Phase 2: Fix
- [ ] Task 2.1: `find_kit` in `aapp` returns the installed kit's real path.
- [ ] Task 2.2: `AAPP::Paths::kit_dir` returns `<data home>/aapp-kit` as its real path.
- [ ] Task 2.3: `aapp test file paths install test_engine` (PATH) is green, the three #259 tests included.

### Phase 3: Gate and docs
- [ ] Task 3.1: `.agents/hooks/test-gate.sh`: `TEST_CMD='aapp test strict quiet'`; the review check calls `aapp` (the `./aapp` preference goes); re-pin with `aapp hook-hash`.
- [ ] Task 3.2: `CONTRIBUTING.md`: the commands table names `aapp test`.
- [ ] Task 3.3: `docs/guides/01-troubleshooting.md`: `aapp test strict`.
- [ ] Task 3.4: `docs/recipes/workflows/tdd-failure-assertions.md`: drop `./aapp test` from the project runner examples (it runs the kit's suites, not a project's).
- [ ] Task 3.5: `docs/reference/19-platform-verification.md`: the Linux row names `aapp test`; step 1 runs `./aapp develop` then `aapp test`.
- [ ] Task 3.6: `ARCHITECTURE.md` and `.agents/CODEMAP.md`: the dispatcher and `kit_dir` resolve the installed kit to its real path.

### Phase 4: Verification
- [ ] Task 4.1: `aapp test strict` (PATH) green; `grep -rn '\./aapp test'` over the repo finds nothing.
- [ ] Task 4.2: Log every finding outside the Target Files as an issue (`aapp issue log`).

---

## 💥 4. Blast Radius & System Boundaries

### 📂 Target Files (Modifications & Additions)
- [ ] `aapp` -> `find_kit` returns the installed kit's real path.
- [ ] `lib/AAPP/Paths.pm` -> `kit_dir` returns the installed kit's real path.
- [ ] `t/core/paths.t` -> `test_kit_dir_resolves_link`.
- [ ] `lib/docs/core/paths.md` -> its contract line.
- [ ] `t/core/install.t` -> `test_linked_kit_runs_as_real_path`.
- [ ] `lib/docs/core/install.md` -> its contract line.
- [ ] `.agents/hooks/test-gate.sh` -> gate runs `aapp`, never `./aapp`.
- [ ] `CONTRIBUTING.md` -> `aapp test` in the commands table.
- [ ] `docs/guides/01-troubleshooting.md` -> `aapp test strict`.
- [ ] `docs/recipes/workflows/tdd-failure-assertions.md` -> no kit runner among project runners.
- [ ] `docs/reference/19-platform-verification.md` -> `aapp test` after `./aapp develop`.
- [ ] `ARCHITECTURE.md` -> the installed kit is resolved to its real path.
- [ ] `.agents/CODEMAP.md` -> dispatcher and `kit_dir` resolve the installed kit to its real path.

### 🛑 Out of Bounds (Do Not Touch)
- [ ] `lib/AAPP/Tests.pm` -> the engine keeps its kit as given.
- [ ] `lib/AAPP/Runner/Develop.pm` -> links stay on `install_dir()`.

---

## ❓ 5. Open Questions (Optional / Gate)
* [x] **Q1 — where the path is resolved:** where it is found: `find_kit` in `aapp` and `AAPP::Paths::kit_dir` return the installed kit's real path; `AAPP::Tests` stays as is.
* [x] **Q2 — the gate:** in this plan, last, so P-181's own `done` is the first to run the corrected gate.
* [ ] **Q3 — testing a change in a second clone:** `aapp` on PATH runs the linked clone. Trying a change made in another clone needs `./aapp` there, or `./aapp develop` there (re-links the global `aapp`). Which is the documented way?

---

## 📦 6. Change Log & Refinement History
*Tracks how the plan evolved across sessions.*
* **2026-11-21:** Drafted from #259.
* **2026-11-21:** Q1: resolve at `find_kit` and `kit_dir`; Q2: gate in this plan.
<!-- An implementation review adds `## 🔍 7. Implementation Review` (findings, `aapp review flag`) and
     `## 🧩 8. Review Fixes` (the implementer's answers, `aapp review fix`) here, written on first use.
     Neither is written by hand; `aapp review check <id>` lists what is still open (exit 1), so a
     `pre-done` gate can refuse a plan with open findings or unticked fixes. -->

