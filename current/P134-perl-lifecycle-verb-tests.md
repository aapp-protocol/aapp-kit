# 🗺️ Plan P-134: Perl Lifecycle Verb Tests
* **Created:** 2026-10-24 | **Last Refined:** 2026-10-28
* **Target Issue / Milestone:** none
* **Plan ID:** P-134
* **Changelog:** Changed: the read-only and plan lifecycle verbs are tested in Perl (`t/verb/*.t`) through their Perl functions on fixtures built once per file, verified via byte-offset event slicing and dual-channel assertions per test salvage RFC and matrix
* **Commit Mode:** microcommits
* **Changelog Mode:** plan
<!-- The plan's single CHANGELOG.md entry: `<Added|Changed|Fixed>: <one line>`. `aapp draft` pre-fills it
     from the title; reword it and pick the section while refining. `aapp commit` writes it into
     CHANGELOG.md on the plan's first code commit; `aapp freeze` refuses a missing or malformed field. -->
* **Status:** ⚡ In Development
* **Base:** `9b45018` (feature/perl-port-of-the-kit)
* **Worktree:** .workspace/P134 (plan/P134-perl-lifecycle-verb-tests)
* **Group:** P-111
* **Commits:** `2fbc41e` (plan/P134-perl-lifecycle-verb-tests), `974ff56` (plan/P134-perl-lifecycle-verb-tests), `be7108d` (plan/P134-perl-lifecycle-verb-tests), `4450ff9` (plan/P134-perl-lifecycle-verb-tests), `a78d522` (plan/P134-perl-lifecycle-verb-tests), `38f0f09` (plan/P134-perl-lifecycle-verb-tests), `340d379` (plan/P134-perl-lifecycle-verb-tests), `76ba59e` (plan/P134-perl-lifecycle-verb-tests), `71cec28` (plan/P134-perl-lifecycle-verb-tests), `9f7f958` (plan/P134-perl-lifecycle-verb-tests), `a615201` (plan/P134-perl-lifecycle-verb-tests), `d9f1f4f` (plan/P134-perl-lifecycle-verb-tests), `eec65bd` (plan/P134-perl-lifecycle-verb-tests), `40a888e` (plan/P134-perl-lifecycle-verb-tests), `13d332c` (plan/P134-perl-lifecycle-verb-tests)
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
>    - *Non-blocking* (a bug, gap or stale text, including outside your Target Files): do not fix it; log it as an issue (`aapp issue log`) and continue your plan.
>    - *Blocking and unrelated to this plan's change* (even in one of your own Target Files): run `aapp issue hotfix "<text>" file <path>…` (add `plan` when it clearly needs its own plan) and stop; it logs the issue, queues it and blocks this plan (in a single checkout it also stashes your uncommitted work in those files). The fix runs in the main checkout (`aapp issue fix next-blocker`).
>    - *Caused by this plan's change, or in code it must rewrite anyway*: that is plan work; fix it here.
> 6. **User Documentation Sync**: If your implementation introduces or alters user-facing behavior, CLI commands/options, configuration flags, or operational workflows, you **must** update documentation in accordance with the locations and conventions defined in `.agents/PROJECT.MD` (e.g. `MANUAL.md`, `README.md`, or `docs/`). End users and adopters must never be left guessing about new or changed system behavior. Documentation files and `.agents/PROJECT.MD` are always-allowed workspace invariants.
> 7. **Architecture & Codemap Sync**: If your implementation introduces new files, functions, CLI verbs, or alters architectural boundaries, you **must** update `ARCHITECTURE.md` and `.agents/CODEMAP.md` (or repo-root `CODEMAP.md`). Both files are always-allowed workspace invariants. A group member (`* **Group:**`) leaves both to its group plan's `## Architecture & Codemap` section, which the group's `done` applies.
> 8. **Fail-Closed Invariant**: Silent fallbacks (`|| true`, `|| pwd`, unchecked defaults, empty catch blocks) are strictly prohibited. Every operation must fail closed with a clear diagnostic unless a fallback is explicitly justified in code comments and registered under §2's Fallback Inventory.
<!-- AAPP-PROTOCOL:END -->

---

## 1. Context & Architectural Goal
Redraft of P-124 (aborted: `.plans/aborted/P124-perl-lifecycle-verb-test-modules.md`). P-124's test files, all passing against the bash CLI, are kept on the branch `ref/p124-cli-tests`; their checks are salvaged here. The design comes from `.plans/pickup/perl-port-test-salvage-rfc.md`.

The group exists to cut process starts (P-111 §1: ~45k processes in one verb suite, `sys > user` 2:1). These tests serve that goal: the verbs are called as Perl functions, each file builds its repositories once, and a test starts as few processes as its contract line needs. The plan runs after the verbs it tests are ported to `AAPP::Cmd::*` (P-118 read-only, P-119 lifecycle). Kit runtime code stays untouched.

**Strict Implementation References (`D7`):**
- **Test Salvage RFC:** `.plans/pickup/perl-port-test-salvage-rfc.md`
- **Tabular Verification Matrix (§3 Lifecycle & Read-Only Verb Suites, 13 files, 248+ tests):** `.plans/pickup/perl-port-test-matrix-tabular-check.md`
- **Single Prepared Repository Schema (Epochs E0–E4, E6):** `.plans/pickup/perl-port-single-repo-schema.md`
- **Logging Events Spec (§4.4 & §4.5):** `.plans/pickup/perl-port-logging-events-spec.md`
- **Port Findings:** `.plans/pickup/perl-port-findings.md`. Check it for rows this plan owns, before start and before done.

---

## 2. Technical Blueprint
1. **Scope:** `status` (`t/verb/status.t`), `help` (`t/verb/help.t`), and the `plan` noun with one file per word, `t/verb/plan/<word>.t`, for `draft`, `tdd`, `freeze`, `start`, `freeze-start`, `done`, `active`, `status`, `commit`, `rename`, `block`, `unblock`, `closes`, `join`, `leave`, `amend`, `abort`, `conflict-check`, `conflict-free`, `queue` and `rebase`, as P-119 has one module per word. `restore` is tested in `t/verb/plan_restore.t` (P-145). `refine` and `matrix` are retired (P-147) and get no Perl tests; their bash suites stay. The group words (`join`, `leave`, `amend group`, `conflict-free <group>`) are tested under `plan`; the checks call their functions, so a later move to another noun changes only the call. Packages `AAPP::T::Verb::<Name>` and `AAPP::T::Verb::Plan::<Word>`, one `test_*` sub per contract line, identifiers `t/verb/<verb>.t::test_<name>` and `t/verb/plan/<word>.t::test_<name>`. The noun keeps its one contract, `lib/docs/verbs/plan.md` (P-119). The runner finds `t/verb/plan/*.t`: `verb plan` runs every word, `verb plan/<word>` one word.
2. **Verb calls through Perl functions with Byte-Offset Slicing:** a test calls the command's `AAPP::Runner::*` function with `lib_call` (a fork of the test: no new program, fresh state per call). `lib_call` records byte offsets into `.git/aapp.log` before and after invocation, parsing the emitted slice into `$res->{events}` (structured JSON objects) and `$res->{log_lines}`. Tests assert results via `event_or_die`, `no_event_or_die`, and `log_match_or_die` in `< 0.01ms`.
3. **Dual-Channel Verification:** `event_or_die` proves the verb logic, dispatch, and parameters occurred; `read_text` / `match_or_die` / `file_exists_or_die` prove the durable state effect on disk without spawning shell subprocesses.
4. **Single Prepared Repository Architecture:** suites execute against the single prepared repository (`$sandbox/repo`) provisioned by `P-136` per `perl-port-single-repo-schema.md`. The actions advance through Pools L, S, C, G, D across Epochs E0–E4 and E6 once per run, on one shared copy (§2.10); the checks assert the telemetry and disk state their actions recorded, with zero per-file repository builds and zero per-test copies.
5. **Few processes in checks:** facts come from files (`.git/aapp_active_plan`, `.git/config`, plan files, ledgers); the remaining git queries are batched (`git rev-parse A B C`, `git log -1 --format=…`); setup commits that do not test the hooks use `--no-verify`.
6. **Salvage:** each test of `ref/p124-cli-tests` splits into *state* (→ the fixture), *action* (→ the function call, or `run_aapp` in the CLI layer) and *checks* (→ shared `check_*` subs reading files and the result record). Exit-code checks become return-number checks (`AAPP::Constants`). A salvage inventory per verb (test → state → action → checks), kept in `.plans/pickup/`, written before that verb's test file, decides its fixtures; it is no review gate, and a missed check is added later. `start` and `status` carry P-133's wording.
7. **Measured:** each file's wall time, CPU time and process count, recorded in §6 against the bash suites it replaces. The suites that exist before the engine change (full run, core, `verb`, each file) are measured before Task 0.1 and again after it, both recorded in §6.
8. **P-130's checks:** the amendments ledger (P-130 §2.0–2.5, §2.7, §2.9; P-130 §2.8 writes no tests) is tested here, in `t/verb/plan/amend.t`, `done.t`, `start.t`, `freeze-start.t`, `status.t` and `draft.t`, with their lines in `lib/docs/verbs/plan.md`; the checks P-130 recorded by hand in its §6 (concurrent requests, a claim across two groups, a start refused by an approval) become tests.
9. **Engine parts already delivered:** P-136 delivered the mock repository builder (`lib/AAPP/TestRepo.pm`) and the actions (`register_action`, `action()`, snapshots). P-135 adds what one file needs: a pooled file runs its tests in one copy, snapshots per file, a failure marker that stops an action's dependants, `facts` in a snapshot, and named results for an action of several calls.
10. **Actions once, then checks (built here):** `lib/AAPP/Tests.pm` runs the actions the selected verb files need once per run, in epoch order, on one worker and one shared copy of the prepared repository, beside the core's worker (D9 unchanged). Each verb file declares the actions its checks need (`%NEEDS`, test name → action ids); a partial run (`verb plan/done`) runs only that chain. A verb file still runs on its own worker, its checks in epoch order; a check waits for its action's snapshot, then reads it, and the watchdog counts the wait. A failure snapshot fails the check at once, naming the failed action. Each action sets the settings it needs. The schema's check waves `W<n>`, the epoch-boundary settings rule and sub-epoch copies are not built. Pooled files (`%POOLS`) and their own actions are unchanged. P-125 adds E5's actions. A file run alone (`perl -Ilib t/<area>/<file>.t`, `run_file`) makes the relative `@INC` entries absolute before any test changes directory; today every test of such a run fails with "Can't locate AAPP/…".
11. **Actions apart from checks:** the actions live in one module per epoch, `t/actions/E<n>.pm` (package `AAPP::T::Actions::E<n>`), loaded by every verb file, since one action can serve checks of several plans (`A051` serves `start.t` and P-125's `issue.t`). This plan writes E0–E4 and E6; P-125 adds E5. Test files hold only checks. A check reads only what its action recorded (result, events, `facts`), never the live repository, which the chain keeps changing; the inventory (§2.6) names each check's action and facts.
12. **Analysis:** `.plans/pickup/test-condensing/P134-lifecycle-verb-tests.md` and its `README.md`.


### 🔄 Migration & Compatibility Strategy
- **Compatibility Mode**: `Clean Break` (Default)
- **Fallback Inventory**: `None (Clean Break)`

---

## 🔨 3. Implementation Steps & Execution Checklist

### Phase 0: Engine
- [x] Task 0.0: Baseline: wall, CPU and process count of the full run, the core, `verb` and each existing file, before any engine change (§2.7), in §6; taken again on the kit after P-155 and P-157, and the before and after engines compared on the same kit commit.
- [x] Task 0.1: The action worker, checks waiting for snapshots and `%NEEDS` (§2.10), the `t/verb/plan/*.t` selection (§2.1), the action modules' loading (§2.11) and a file run alone with `perl -Ilib` (§2.10), with their tests in `t/core/test_engine.t` and lines in `lib/docs/core/test_engine.md`; the baseline measured again and compared in §6.

### Phase 1: Salvage inventory
- [ ] Task 1.1: The salvage inventory per verb from `ref/p124-cli-tests` (§2.6), each before its verb's test file; per check, the action that makes its state and the facts it reads.

### Phase 2: Read-only verbs
- [x] Task 2.1: `status`, `help`, `plan status`; one verb per commit; each file measured.

### Phase 3: Plan lifecycle verbs
- [x] Task 3.1: `draft`, `tdd`, `freeze`, `freeze-start`, `active`.
- [x] Task 3.2: `start`, `done`.
- [ ] Task 3.3: `commit`, `rename`, `block`, `unblock`, `closes`, `join`, `leave`, `amend`, `abort`, `conflict-check`, `conflict-free`, `queue`, `rebase`.
- [ ] Task 3.4: P-130's checks (§2.7) in their verb files, with their contract lines.

### Phase 4: Verification
- [x] Task 4.1: `t/test-run strict quiet` and `./aapp test strict quiet` green; none of these verbs' `.sh` suites left; wall, CPU and process counts recorded.
- [ ] Task 4.2: Log every finding outside the Target Files as an issue (`aapp issue log`); none stays in chat only.

---

## 💥 4. Blast Radius & System Boundaries
*Defines exactly what files may be modified or created. Serves as a strict boundary wall for execution.*

### 📂 Target Files (Modifications & Additions)
> **Rule for Execution Agent:** You are strictly forbidden from modifying any files outside of this explicit list without prior human approval.
>
> **Authoring rule:** the **first** `backticked path` on a line is the target. Everything after it is prose — the pre-commit hook ignores it, so naming another file in a description does *not* grant access to it. To add a second file, give it its own line. (`NEW FILE` and similar markers are skipped, so the path after them is used.)
*Every file is named on its own line, no patterns (#194).*
- [ ] `NEW FILE` -> `t/verb/status.t` -> Tests of `lib/docs/verbs/status.md`.
- [ ] `NEW FILE` -> `t/verb/help.t` -> Tests of `lib/docs/verbs/help.md`.
- [ ] `NEW FILE` -> `t/verb/plan/draft.t` -> Tests of `aapp plan draft`.
- [ ] `NEW FILE` -> `t/verb/plan/tdd.t` -> Tests of `aapp plan tdd`.
- [ ] `NEW FILE` -> `t/verb/plan/freeze.t` -> Tests of `aapp plan freeze`.
- [ ] `NEW FILE` -> `t/verb/plan/start.t` -> Tests of `aapp plan start`.
- [ ] `NEW FILE` -> `t/verb/plan/freeze-start.t` -> Tests of `aapp plan freeze-start`.
- [ ] `NEW FILE` -> `t/verb/plan/done.t` -> Tests of `aapp plan done`.
- [ ] `NEW FILE` -> `t/verb/plan/active.t` -> Tests of `aapp plan active`.
- [ ] `NEW FILE` -> `t/verb/plan/status.t` -> Tests of `aapp plan status`.
- [ ] `NEW FILE` -> `t/verb/plan/commit.t` -> Tests of `aapp plan commit`.
- [ ] `NEW FILE` -> `t/verb/plan/rename.t` -> Tests of `aapp plan rename`.
- [ ] `NEW FILE` -> `t/verb/plan/block.t` -> Tests of `aapp plan block`.
- [ ] `NEW FILE` -> `t/verb/plan/unblock.t` -> Tests of `aapp plan unblock`.
- [ ] `NEW FILE` -> `t/verb/plan/closes.t` -> Tests of `aapp plan closes`.
- [ ] `NEW FILE` -> `t/verb/plan/join.t` -> Tests of `aapp plan join`.
- [ ] `NEW FILE` -> `t/verb/plan/leave.t` -> Tests of `aapp plan leave`.
- [ ] `NEW FILE` -> `t/verb/plan/amend.t` -> Tests of `aapp plan amend`.
- [ ] `NEW FILE` -> `t/verb/plan/abort.t` -> Tests of `aapp plan abort`.
- [ ] `NEW FILE` -> `t/verb/plan/conflict-check.t` -> Tests of `aapp plan conflict-check`.
- [ ] `NEW FILE` -> `t/verb/plan/conflict-free.t` -> Tests of `aapp plan conflict-free`.
- [ ] `NEW FILE` -> `t/verb/plan/queue.t` -> Tests of `aapp plan queue`.
- [ ] `NEW FILE` -> `t/verb/plan/rebase.t` -> Tests of `aapp plan rebase`.
- [ ] `lib/AAPP/Tests.pm` -> The cross-file scheduler and the `t/verb/plan/*.t` selection.
- [ ] `t/core/test_engine.t` -> Tests of the scheduler.
- [ ] `lib/docs/core/test_engine.md` -> The scheduler's contract lines.
- [ ] `NEW FILE` -> `t/actions/E0.pm` -> Epoch E0 actions.
- [ ] `NEW FILE` -> `t/actions/E1.pm` -> Epoch E1 actions.
- [ ] `NEW FILE` -> `t/actions/E2.pm` -> Epoch E2 actions.
- [ ] `NEW FILE` -> `t/actions/E3.pm` -> Epoch E3 actions.
- [ ] `NEW FILE` -> `t/actions/E4.pm` -> Epoch E4 actions.
- [ ] `NEW FILE` -> `t/actions/E6.pm` -> Epoch E6 actions.
- [ ] `lib/docs/verbs/status.md` -> Test identifiers point at `t/verb/status.t`.
- [ ] `lib/docs/verbs/help.md` -> Test identifiers point at `t/verb/help.t`.
- [ ] `lib/docs/verbs/plan.md` -> Test identifiers point at `t/verb/plan/<word>.t`.
- [ ] `DELETE` -> `tests/verbs/status.sh` -> Ported.
- [ ] `DELETE` -> `tests/verbs/plan-status.sh` -> Ported.
- [ ] `DELETE` -> `tests/verbs/help.sh` -> Ported.
- [ ] `DELETE` -> `tests/verbs/draft.sh` -> Ported.
- [ ] `DELETE` -> `tests/verbs/tdd.sh` -> Ported.
- [ ] `DELETE` -> `tests/verbs/freeze.sh` -> Ported.
- [ ] `DELETE` -> `tests/verbs/freeze-start.sh` -> Ported.
- [ ] `DELETE` -> `tests/verbs/active.sh` -> Ported.
- [ ] `DELETE` -> `tests/verbs/start.sh` -> Ported.
- [ ] `DELETE` -> `tests/verbs/start.worktree.sh` -> Ported.
- [ ] `DELETE` -> `tests/verbs/start.group.sh` -> Ported.
- [ ] `DELETE` -> `tests/verbs/done.sh` -> Ported.
- [ ] `DELETE` -> `tests/verbs/done.worktree.sh` -> Ported.
- [ ] `DELETE` -> `tests/verbs/done.squash.sh` -> Ported.
- [ ] `DELETE` -> `tests/verbs/done.closes.sh` -> Ported.
- [ ] `DELETE` -> `tests/verbs/plan.sh` -> Ported.
- [ ] `DELETE` -> `tests/verbs/plan.abort.sh` -> Ported.

### 🛑 Out of Bounds (Do Not Touch)
- [ ] `tests/verb_contracts_test.sh` -> The bash contract checker stays until P-125.
- [ ] `tests/test_helpers.sh` -> Still used by the remaining bash suites.
- [ ] `lib/cmd_test.sh` -> `aapp test` switches in P-125 only.
- [ ] `tests/verbs/refine.sh` -> `refine` is retired, not ported (P-147).
- [ ] `tests/verbs/matrix.sh` -> `matrix` is retired, not ported (P-147).

### Amendments
- **DEV-1** 2026-11-13 · `t/verb/status.t` · §2.4: status checks read edge scenarios, not the prepared repository: one action runs aapp init once in an edge folder, each scenario action copies it, sets its content (changelog history, pickup, adoption, issues, progress plans), runs status and records facts; the prepared repository cannot hold these states at once (user's choice)
- **DEV-2** 2026-11-13 · `lib/AAPP/Tests.pm` · a check's watchdog starts once its snapshots exist; the wait is not counted (each action has its own watchdog)
- **DEV-3** 2026-11-14 · Tasks 3.3 (the ten plan words) and 3.4 (P-130's checks) move to P-125, written in the reshaped form (kit logic in-process, git contract, few end-to-end flows) after the git module member; porting them in this plan's form would be rewritten (user's choice)
- **DEV-4** 2026-11-14 · §2.2/§2.3/§2.5 not met by the ported checks (setup commits run the hooks; commits checked from git, not events); left as they are: P-159 reshapes the ported tests after P-111 (user's choice)

---

## ❓ 5. Open Questions (Optional / Gate)
* [x] **Question 1:** The CLI layer per verb: settled in RFC §5; exactly 2 CLI smoke tests per verb (one success, one refusal), with all remaining checks executed through `AAPP::Cmd::<Verb>->run(@args)`. Decided 2026-10-24.
* [x] **Question 2:** Each file's repositories: settled in single prepared repository schema; one shared prepared repository (`$sandbox/repo`) with ordered epoch actions across pools; no per-test copies. Decided 2026-10-24.
* [x] **Question 3:** Order of execution: settled; runs after P-121 and P-136. Decided 2026-10-24.
* [x] **Question 4:** Place in group order: settled; 18th member of P-111, followed by P-125. Decided 2026-10-24.

---

## 📦 6. Change Log & Refinement History
* **2026-11-13:** Plan frozen and activated into ⚡ In Development via freeze-start.
* **2026-11-13 baseline on the lean kit (Task 0.0, `9b45018`, after P-155 and P-157, before the engine change):** full run 438 tests, 30.4 s wall, 159 s CPU, 24.1k processes; core 402 tests, 24.5 s, 143 s, 21.4k; `verb` 29.4 s, 157 s, 24.1k; each file alone (wall / CPU / processes): `core/integrate` 18.0 / 12.9 / 3216, `core/install` 13.5 / 13.9 / 4039, `core/hooks` 7.9 / 4.8 / 1479, `core/pre-commit` 7.8 / 8.0 / 2014, `core/event_telemetry` 5.8 / 6.0 / 1447, `core/worktree_hooks` 5.5 / 5.6 / 1149, `verb/review` 3.9 / 4.0 / 811, `verb/pickup` 3.7 / 3.7 / 875, `verb/plan_restore` 3.6 / 3.7 / 771, the other 28 files 0.1–3.8 s each.
* **2026-11-13 after the engine change (Task 0.1, `2fbc41e`, same kit code):** full run 443 tests, 30.1 s wall, 160 s CPU, 24.2k processes; core 407 tests, 25.9 s, 151 s, 21.5k; `verb` 30.9 s, 165 s, 24.2k: unchanged within noise, as no file declares `%NEEDS` yet; the five new engine tests add 0.5 s to `test_engine`.
* **2026-11-13 `status` (`974ff56`):** `t/verb/status.t` 29 checks over 20 E0 actions (one `aapp init`, 19 edge scenarios, DEV-1): alone 6.1 s wall, 6.3 s CPU, 1160 processes, against `tests/verbs/status.sh` 13.5 s, 14.0 s, 7523; the action chain runs in 6–9 s.
* **2026-11-13 `help` (`be7108d`):** `t/verb/help.t` 7 checks over one CLI capture (A004): alone 1.4 s wall, 349 processes, against `tests/verbs/help.sh` 2.1 s, 1594.
* **2026-11-13 `plan status` (`4450ff9`):** `t/verb/plan/status.t` 4 checks over A002: alone 1.9 s wall, 1.9 s CPU, 393 processes, against `tests/verbs/plan-status.sh` 2.4 s, 2.4 s, 1337.
* **2026-11-13 `draft` (`a78d522`):** `t/verb/plan/draft.t` 19 checks over 8 E1 actions on the prepared repository (Pool L, I): alone 4.6 s wall, 4.9 s CPU, 992 processes (the prepared repository's build included), against `tests/verbs/draft.sh` 13.9 s, 14.2 s, 8070.
* **2026-11-13 `tdd` (`38f0f09`):** `t/verb/plan/tdd.t` 9 checks over A020–A025: alone 2.5 s wall, 2.6 s CPU, 571 processes, against the whole `tests/verbs/tdd.sh` 3.9 s, 4.0 s, 2178; its 4 `done` gates stay in `tdd.sh` (2.9 s, 1650) until `done`'s E6 chain.
* **2026-11-13 `freeze` (`340d379`):** `t/verb/plan/freeze.t` 11 checks over A037–A039, A041: alone 5.8 s wall, 6.0 s CPU, 1273 processes, against `tests/verbs/freeze.sh` 5.9 s, 6.0 s, 3246. E1 drafts take IDs above every plan present (Pool K seeds P-50–P-61).
* **2026-11-13 `freeze-start`, `active` (`76ba59e`):** E2 actions A049, A050: `freeze-start.t` 7 checks alone 2.9 s, 2.9 s, 659 against 4.5 s, 4.6 s, 2619; `active.t` 6 checks alone 1.6 s, 1.6 s, 428 against 2.1 s, 2.2 s, 1149. Full runs: Perl 45 files 535 tests 43.6 s wall; bash 31 suites 448 tests.
* **2026-11-13 `start` (`71cec28`):** `t/verb/plan/start.t` 32 checks over E2 A045–A048, A052, A053 (seeded P-1, P-3, P-4), E3 A060, A082, A083 and E4 A070–A072 (seeded groups): alone 14.8 s wall, 15.3 s CPU, 2929 processes, against `start.sh`, `start.worktree.sh`, `start.group.sh` 37.0 s, 37.9 s, 19833.
* **2026-11-13 `done` (`9f7f958`, `a615201`, `d9f1f4f`):** `t/verb/plan/done.t` 45 checks and `tdd.t`'s 4 done gates over E6 A100–A102, A105–A113: `done.t` alone 53.1 s wall, 54.8 s CPU, 10418 processes, against the four `done*.sh` 87.6 s, 89.8 s, 49329. Full runs: Perl 47 files 616 tests 102.0 s wall, 207.9 s CPU, the action chain (66 actions, one worker) 101.0 s of it; bash 23 suites 367 tests 45 s. The serial chain is now the run's critical path (Task 4.1).
* **2026-11-14 final (Task 4.1, `13d332c`, nothing else running):** Perl 51 files 651 tests, 208.7 s wall, 369.2 s CPU, 45.9k processes; bash 21 suites 332 tests, 60.0 s wall, 440.8 s CPU, 60.3k processes. The baseline P-160 and P-125 measure against.
* **2026-11-12 baseline (Task 0.0, before the engine change; 12 CPUs, default workers; processes = `/proc/stat` forks):**
  - Full run (`t/test-run quiet`, 423 tests, 35 files): 34.1–39.7 s wall, 200–214 s CPU, 34.3k processes.
  - Core (`core`, 387 tests, 31 files): 24.0 s wall, 136 s CPU, 30.2k processes.
  - `verb` (4 verb files + core, 423 tests): 28.7 s wall, 151 s CPU, 34.3k processes.
  - Each file alone (`perl -I$PWD/lib t/<area>/<file>.t`), wall / CPU / processes: `core/install` 18.5 / 19.3 / 5572; `core/integrate` 19.3 / 14.2 / 4309; `core/pre-commit` 10.6 / 10.9 / 3491; `core/hooks` 8.4 / 5.3 / 1704; `core/event_telemetry` 6.1 / 6.2 / 1874; `core/worktree_hooks` 5.7 / 5.9 / 1563; `core/write-guard` 4.5 / 4.6 / 1457; `verb/pickup` 4.1 / 4.2 / 1308; `verb/review` 4.0 / 4.1 / 1202; `verb/plan_restore` 3.8 / 3.9 / 1105; `verb/pause` 3.0 / 3.1 / 964; the other 24 core files 0.1–3.9 s each, 17–1241 processes.
* **2026-11-12:** Actions once, then checks (§2.10) replaces the wave scheduler; checks read facts only; baseline measured before the engine change.
* **2026-11-12:** Scope: `refine` and `matrix` out (retired), `queue` and `rebase` in; group words stay under `plan`; inventories need no review.
* **2026-10-30:** The scheduler branches an epoch into sub-epochs, each in its own copy, in parallel.
* **2026-10-30:** Builds the cross-file scheduler and the epoch action modules `t/actions/E<n>.pm`; checks read recorded facts.
* **2026-10-30:** One test file per plan word, `t/verb/plan/<word>.t`; one contract, `lib/docs/verbs/plan.md`.
* **2026-10-28:** Aligned tests with noun-first CLI: consolidated plan lifecycle tests under `t/verb/plan.t` executing `AAPP::Runner::Plan::*` over prepared repository.
* **2026-10-24:** Drafted as the redraft of P-124 (aborted): verb tests through Perl functions on fixtures built once, design from `.plans/pickup/perl-port-test-salvage-rfc.md`, checks salvaged from `ref/p124-cli-tests`.
* **2026-10-24:** Refined technical blueprint, D7 references, and checklist with single-repo schema fixture pools, byte-offset event slicing, and dual-channel test assertion helpers per salvage RFC and matrix.

