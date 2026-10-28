# 🗺️ Plan P-136: Perl Test Engine And Mock Repository Builder
* **Created:** 2026-10-24 | **Last Refined:** 2026-10-24
* **Target Issue / Milestone:** none
* **Plan ID:** P-136
* **Changelog:** Added: update test engine `AAPP::Tests` with event log byte-offset slicing, assertion helpers, and action execution; create `AAPP::TestRepo` to build the single prepared repository
* **Commit Mode:** microcommits
* **Changelog Mode:** plan
<!-- The plan's single CHANGELOG.md entry: `<Added|Changed|Fixed>: <one line>`. `aapp draft` pre-fills it
     from the title; reword it and pick the section while refining. `aapp commit` writes it into
     CHANGELOG.md on the plan's first code commit; `aapp freeze` refuses a missing or malformed field. -->
* **Status:** ⚡ In Development
* **Base:** `1124058` (feature/perl-port-of-the-kit)
* **Worktree:** .workspace/P136 (plan/P136-perl-test-engine-and-mock-repo)
* **Group:** P-111
* **Commits:** `9a31043` (plan/P136-perl-test-engine-and-mock-repo), `d6d6716` (plan/P136-perl-test-engine-and-mock-repo), `8f3c1c5` (plan/P136-perl-test-engine-and-mock-repo), `a183aec` (plan/P136-perl-test-engine-and-mock-repo), `99e096a` (plan/P136-perl-test-engine-and-mock-repo), `d882042` (plan/P136-perl-test-engine-and-mock-repo)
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
>    - *Non-blocking* (a bug, gap or stale text, including outside your Target Files): do not fix it; log it as an issue (`aapp refine issues`) and continue your plan.
>    - *Blocking and unrelated to this plan's change* (even in one of your own Target Files): run `aapp issue hotfix "<text>" file <path>…` (add `plan` when it clearly needs its own plan) and stop; it logs the issue, queues it and blocks this plan (in a single checkout it also stashes your uncommitted work in those files). The fix runs in the main checkout (`aapp issue fix next-blocker`).
>    - *Caused by this plan's change, or in code it must rewrite anyway*: that is plan work; fix it here.
> 6. **User Documentation Sync**: If your implementation introduces or alters user-facing behavior, CLI commands/options, configuration flags, or operational workflows, you **must** update documentation in accordance with the locations and conventions defined in `.agents/PROJECT.MD` (e.g. `MANUAL.md`, `README.md`, or `docs/`). End users and adopters must never be left guessing about new or changed system behavior. Documentation files and `.agents/PROJECT.MD` are always-allowed workspace invariants.
> 7. **Architecture & Codemap Sync**: If your implementation introduces new files, functions, CLI verbs, or alters architectural boundaries, you **must** update `ARCHITECTURE.md` and `.agents/CODEMAP.md` (or repo-root `CODEMAP.md`). Both files are always-allowed workspace invariants. A group member (`* **Group:**`) leaves both to its group plan's `## Architecture & Codemap` section, which the group's `done` applies.
> 8. **Fail-Closed Invariant**: Silent fallbacks (`|| true`, `|| pwd`, unchecked defaults, empty catch blocks) are strictly prohibited. Every operation must fail closed with a clear diagnostic unless a fallback is explicitly justified in code comments and registered under §2's Fallback Inventory.
<!-- AAPP-PROTOCOL:END -->

---

## 1. Context & Architectural Goal
Plan `P-136` is a member of group `P-111` (*Perl Port Of The Kit*). It executes right after `P-138` (`R51`, `D15`) and before `P-135` (core tests redesign) and the verb ports (`P-117`–`P-121`, `P-131`, `P-130`). At that point only the core modules, the hooks (`P-116`) and the `review` runner (`P-138`) are in Perl: this plan builds the engine mechanisms and the seeded repository without calling any verb, and each later port registers its own actions on them.

Per Decision **`D8`** in `.plans/pickup/perl-port-test-salvage-rfc.md`:
1. `lib/AAPP/Tests.pm` (currently ~1,240 lines) must be enhanced with the capabilities required by the single prepared repository schema and event telemetry spec: multi-repo byte-offset event slicing of `.git/aapp.log`, event assertions (`event_or_die`, `no_event_or_die`, `log_match_or_die`), action runner (`run_action` writing `$sandbox/state/A<nnn>.json` and epoch replay), and universal worktree pointer rewriting.
2. The creation of the mock repository and all that includes creations in it (pre-seeding the 7 verb pools: Pools L, S, C, G, I, D, K and Shared Docs with disjoint mock source files `src/l01.py`..`src/d16.py` and `src/k01.py`..`src/k12.py`, the 37 seeded plans of Pools S, C, G, I, D and K (Pool L has none; `aapp.planId` set to 34), issues `#1`..`#8` with `aapp.issueId` set to 9, branches `develop`, `module/auth`, `third/other`, and bare remotes `$sandbox/origin.git`, `$sandbox/comp-non-aapp`, and `$sandbox/comp-aapp`) is split into a **separate module**: `lib/AAPP/TestRepo.pm` (`AAPP::TestRepo`) to cleanly isolate test repository provisioning logic from test harness orchestration (`lib/AAPP/Tests.pm`).

**Strict Implementation References (`D7`, `D8`):**
- **Test Salvage RFC (Decisions `D2`, `D3`, `D6`, `D7`, `D8`):** `.plans/pickup/perl-port-test-salvage-rfc.md`
- **Single Prepared Repository Schema (Disjoint Pools & Pre-Seeding):** `.plans/pickup/perl-port-single-repo-schema.md`
- **Logging Events Spec (§2–§5 Telemetry & Assertions):** `.plans/pickup/perl-port-logging-events-spec.md`
- **Tabular Verification Matrix:** `.plans/pickup/perl-port-test-matrix-tabular-check.md`

---

## 2. Technical Blueprint

### 2.1 `AAPP::TestRepo` (`lib/AAPP/TestRepo.pm`) — Single Prepared Repository Builder
Ports and isolates repository fixture synthesis from `lib/AAPP/Tests.pm`:
- **`setup_shared_repo($sandbox)`**:
  - Initializes `$sandbox/repo` on branch `develop` (initial commit `C0`) and runs the sandbox kit's `aapp init` in it (as `init_project` does), configures `aapp.perlLogFile` to `aapp.log` (`$sandbox/repo/.git/aapp.log`), disables GPG signing, and configures test committer identity.
  - Provisions bare remotes: `$sandbox/origin.git`, `$sandbox/comp-non-aapp`, and `$sandbox/comp-aapp`.
  - Provisions 7 disjoint source file pools (`Pool L`: `src/l01.py`..`src/l08.py`, `Pool S`: `src/s01.py`..`src/s08.py`, `Pool C`: `src/c01.py`..`src/c06.py`, `Pool G`: `src/g01.py`..`src/g08.py`, `Pool I`: `src/i01.py`..`src/i12.py`, `Pool D`: `src/d01.py`..`src/d16.py`, `Pool K`: `src/k01.py`..`src/k12.py`) and `Shared Docs` (`README.md`, `CHANGELOG.md`, `ARCHITECTURE.md`, `.agents/CODEMAP.md`) per `perl-port-single-repo-schema.md` §2.2.
  - Pre-seeds the 37 plans of `perl-port-single-repo-schema.md` §2.3 (Pools S, C, G, I, D and K; Pool L none) with headers, §3 required tests, §4 Target Files and initial statuses, and sets `aapp.planId` to `34` for the drafts of `E1`.
  - Pre-seeds issues `#1`..`#8` in `.plans/ISSUES.md` and `.plans/issues_road_map.md` with `aapp.issueId` set to `9` per `perl-port-single-repo-schema.md` §2.4.
  - Provisions branches: `develop`, `module/auth`, `third/other`, `remote-only/dev`.
  - Seeds disposable edge sandboxes in `$sandbox/edges/` for bootstrap edge-cases (missing ledgers or no `.git`).
  - Runs the sandbox kit's `aapp matrix` before the final `.plans` commit, so `.plans/state_matrix.md` is in sync at `E0` (the Perl `AAPP::Runner::Plan::Matrix` once `P-119` ports it). `t/core/test_repo.t` audits it with `aapp matrix check`.
  - Exportable helper methods: `seed_pool_l`, `seed_pool_s`, `seed_pool_c`, `seed_pool_g`, `seed_pool_i`, `seed_pool_d`, `seed_pool_k`, `seed_shared_docs`, `seed_plans`, `seed_issues`.

### 2.2 `AAPP::Tests` (`lib/AAPP/Tests.pm`) — Test Harness Enhancements
- **Delegation to `AAPP::TestRepo`**: Calls `AAPP::TestRepo::setup_shared_repo($sandbox)` during `setup_shared_repo` invocation.
- **Multi-Repo Byte-Offset Event Log Slicing**:
  - In `lib_call` and `run_aapp`, dynamically resolves the active target repository's log file (from target repository directory `.git/aapp.log`, `$ENV{AAPP_LOG_FILE}`, or `$sandbox/repo/.git/aapp.log`).
  - Records file size / byte offset before execution, then reads the appended slice post-execution.
  - Decodes JSONL lines into `$res->{events}` (arrayref of event hashrefs) and `$res->{log_lines}` (arrayref of raw log lines), combined with in-memory events returned from forked `lib_call`. This supports multi-repo test suites like `pre-commit.t` (`$sandbox/core-pre-commit`) and `write-guard.t` (`$sandbox/core-write-guard`).
- **Test Assertion Helpers**:
  - `event_or_die($r, $command, $event, %expected_data)`: finds matching event by command and event, verifies expected data keys (exact string, qr// regex, or arrayref).
  - `no_event_or_die($r, $command, $event)`: asserts that no event with command/event was emitted.
  - `log_match_or_die($r, $tag, $regex, $desc)`: asserts a line with tag matching regex exists in log lines.
- **Action Execution, State Capture & Epoch Replay**:
  - `run_action($action_id, $code_sub)`: runs the code block (which calls `lib_call` or `run_aapp`), captures `{ rc, ret, out, err, events, log_lines }`, writes state snapshot to `$sandbox/state/$action_id.json`.
  - Actions are registered with their epoch (`E0`..`E7`) and prerequisites; a partial verb run (`aapp test verb <name>`) replays only the registered prerequisite chain of its pool. This plan ships the registry and replay mechanism, exercised by its own test actions; each port registers its verb's actions, called through `AAPP::Runner::<Noun>->run(@args)` (`P-138`; the schema's `AAPP::Cmd::<Verb>` names read as these).
- **Universal Worktree Pointer Rewrite in `copy_fixture`**:
  - Adapts existing `copy_fixture` pointer rewriting by scanning `.git/worktrees/*/gitdir` and any file named `.git` containing `gitdir:`, rewriting the source fixture prefix to the destination directory.
- **Test Library Map (`%LIBRARIES`) unchanged**: its bash lines (`attribution`, `hook_dispatcher`, `adoption`, `group_docs`, `aapp_lib`) stay; each switches to Perl together with the tests that call it (`P-135` and the ports), and `$BASH_BASE_LIBRARY` goes with `aapp_lib`.

### 🔄 Migration & Compatibility Strategy
- **Compatibility Mode**: `Clean Break` (Default).
- **Fallback Inventory**: `None`. All new assertion helpers fail closed with clear diagnostics naming file, line, and mismatched data.

---

## 🔨 3. Implementation Steps & Execution Checklist

### Phase 1: Separate Mock Repository Builder (`AAPP::TestRepo`)
- [x] Task 1.1: Author `lib/AAPP/TestRepo.pm` with `setup_shared_repo($sandbox)` provisioning `$sandbox/repo`, `$sandbox/origin.git`, `$sandbox/comp-non-aapp`, `$sandbox/comp-aapp`, the 7 source pools (L, S, C, G, I, D, K) and Shared Docs, the 37 seeded plans of schema §2.3 (`aapp.planId = 34`), and issues `#1`..`#8` (`aapp.issueId = 9`).
- [x] Task 1.2: Author unit contract test `t/core/test_repo.t` verifying that `AAPP::TestRepo` produces a valid, in-sync repository topology.
- [x] Task 1.3: Author core contract `lib/docs/core/test_repo.md`.

### Phase 2: Test Engine Enhancements (`AAPP::Tests`)
- [x] Task 2.1: Add multi-repo byte-offset event log slicing to `lib/AAPP/Tests.pm` in `lib_call` and `run_aapp`.
- [x] Task 2.2: Add assertion helpers `event_or_die`, `no_event_or_die`, and `log_match_or_die` to `lib/AAPP/Tests.pm`.
- [x] Task 2.3: Add `run_action`, state snapshot capture, and epoch replay for partial verb runs to `lib/AAPP/Tests.pm`.
- [x] Task 2.4: Generalize worktree pointer rewrite in `copy_fixture`.
- [x] Task 2.5: Author `t/core/test_engine.t` (log slicing, the three assertion helpers, `run_action`, replay, pointer rewrite) and its core contract `lib/docs/core/test_engine.md`.

### Phase 3: Verification & Documentation
- [x] Task 3.1: Run `t/test-run strict quiet` and `./aapp test strict quiet` to confirm zero regressions across all existing suites.
- [x] Task 3.2: Verify `CHANGELOG.md` updates and run `perl -c lib/AAPP/TestRepo.pm` and `perl -c lib/AAPP/Tests.pm`.
- [x] Task 3.3: Log every finding outside the Target Files as an issue (`aapp issue log`); none stays in chat only.

---

## 💥 4. Blast Radius & System Boundaries

### 📂 Target Files (Modifications & Additions)
> **Rule for Execution Agent:** You are strictly confined to the files listed under `### 📂 Target Files`.
- [ ] `NEW FILE` -> `lib/AAPP/TestRepo.pm` -> Single prepared repository builder (`setup_shared_repo`), provisioning pools L, S, C, G, I, D, K, mock files, branches, plans, issues.
- [ ] `lib/AAPP/Tests.pm` -> Add multi-repo log slicing, assertion helpers (`event_or_die`, `no_event_or_die`, `log_match_or_die`), `run_action`, state capture, epoch replay, pointer rewrite.
- [ ] `NEW FILE` -> `t/core/test_repo.t` -> Unit contract test for `AAPP::TestRepo`.
- [ ] `NEW FILE` -> `lib/docs/core/test_repo.md` -> Core contract for `AAPP::TestRepo`.
- [ ] `NEW FILE` -> `t/core/test_engine.t` -> Tests for the `AAPP::Tests` additions.
- [ ] `NEW FILE` -> `lib/docs/core/test_engine.md` -> Core contract for `t/core/test_engine.t`.

### 🛑 Out of Bounds (Do Not Touch)
- [ ] `t/verb/` -> Verb test suites are implemented in `P-134` and `P-125`.

---

## ❓ 5. Open Questions (Optional / Gate)
*(None — design is fully specified by RFC Decision D8 and single-repo schema)*

---

## 📦 6. Change Log & Refinement History
* **2026-10-28:** Plan frozen and activated into ⚡ In Development via freeze-start.
* **2026-10-28:** Aligned with the consolidated schema (37 seeded plans, `aapp.planId = 34`) and `R63`: setup runs the sandbox kit's `aapp init` and `aapp matrix`.
* **2026-10-28:** Out of Bounds `t/core/*.t` line removed: it matched this plan's own test files; files outside Target Files stay refused anyway.
* **2026-10-28:** Plan frozen and activated into ⚡ In Development via freeze-start.
* **2026-10-28:** Fitted to its place after `P-138` (`R51`): no verb calls in setup (matrix written from the seed), action registry and replay as mechanisms, `%LIBRARIES` left to the plans that rewrite its tests, engine tests in `t/core/test_engine.t`.
* **2026-10-24:** Drafted per RFC Decision `D8` to update `lib/AAPP/Tests.pm` and create separate mock repository builder `lib/AAPP/TestRepo.pm` before test suite implementation (`P-135`, `P-134`, `P-125`).
* **2026-10-24:** Refined to align seeded pools (7 pools L, S, C, G, I, D, K + Shared Docs, mock files `l01`..`d16`, `k01`..`k12`, plans `P-1`..`P-35`, `P-1L`, `P-2L`, `P-290`, `P-50`..`P-62`, issues `#1`..`#8`, remotes `comp-*`), multi-repo log slicing, epoch replay, and `%LIBRARIES` switch off bash.
