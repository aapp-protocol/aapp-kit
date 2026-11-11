# 🗺️ Plan P-112: Perl Port Of The Kit Amendments
* **Created:** 2026-10-19 | **Last Refined:** 2026-10-24
* **Plan ID:** P-112
* **Kind:** amendments
* **Changelog:** Changed: Perl Port Of The Kit Amendments
* **Commit Mode:** microcommits
* **Changelog Mode:** plan
<!-- A group's amendments member (P-101): drafted with its group, started by the group's `start`, archived
     last. It takes what development finds: members request (`aapp refine <id> request`), an approver grants
     (`approve` / `refuse`), it implements and lands on the feature branch (`aapp commit … land`), members
     rebase. Its Target Files grow only by approved requests. Corrections of the group's text go into the
     group plan with a line under `## Decisions` (`aapp refine <id> decision`). Only verbs write the three
     sections at the end. -->
* **Status:** ✅ Done
* **Base:** `fa3a42e` (feature/perl-port-of-the-kit)
* **Worktree:** .workspace/P112 (plan/P112-perl-port-of-the-kit-amendments)
* **Group:** P-111
* **Commits:** `41e579d` (plan/P112-perl-port-of-the-kit-amendments), `e0aeb86` (plan/P112-perl-port-of-the-kit-amendments), `373da77` (plan/P112-perl-port-of-the-kit-amendments), `6649edb` (plan/P112-perl-port-of-the-kit-amendments)
<!-- AAPP-PROTOCOL:START v1.0.0 -->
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
The group's amendments member: the one place where what the group's development finds is requested, approved, recorded and made. Members are never amended after start. Typical requests: a test outside a member that asserts the behaviour the member changes (landed here, the member rebases and turns it green); a file two members need; a correction of the group's text.

---

## 2. Technical Blueprint
Each request is implemented as its approval describes; corrections of the group's text are recorded under `## Decisions`.

### 🔄 Migration & Compatibility Strategy
- **Compatibility Mode**: `Clean Break` (Default)
- **Fallback Inventory**: `None (Clean Break)`

---

## 🔨 3. Implementation Steps & Execution Checklist
- [ ] Task 1: Implement each approved request; land it (`aapp commit … land`).
- [ ] Task 2: Leave no request pending or approved without landing before the group's members are archived.

---

## 💥 4. Blast Radius & System Boundaries

### 📂 Target Files (Modifications & Additions)
<!-- Empty: an approved file is changed by its requester and recorded in the plan that owns it (P-129). -->
- [ ] `lib/AAPP/Runner/Issue/Close.pm` -> R96 close again finishes a kept hotfix put-back
- [ ] `tests/verbs/issue.sh` -> R97 hotfix set-aside checks the kept ref, not the buffer
- [ ] `tests/verbs/plan.abort.sh` -> R98 abort keeps the hotfix stash and its ref
- [ ] `lib/AAPP/Tests.pm` -> R101 %LIBRARIES group_docs names AAPP::GroupDocs
- [ ] `tests/verbs/plan.sh` -> R106 switchboard test accepts the noun-first names (aapp plan status, aapp plan active)
- [ ] `tests/verbs/draft.sh` -> R107 draft test drops the state_matrix.md check; no plan word writes a board
- [ ] `tests/verbs/freeze.sh` -> R108 freeze tests drop the state_matrix.md check; the uncommitted-edit hint may name aapp plan commit
- [ ] `tests/verbs/freeze-start.sh` -> R109 freeze-start test: the uncommitted-edit hint may name aapp plan commit
- [ ] `tests/verbs/done.sh` -> R110 done test: the matrix-row check leaves; done prunes the plans queue instead
- [ ] `t/core/integrate.t` -> R111 integrate tests accept 'aapp plan done P-54 integrate' and match 'held by PID'
- [ ] `lib/AAPP/Runner/Ai.pm` -> R124 the ai runner under the name the dispatcher derives (ai -> Ai), in place of AI.pm

### 🛑 Out of Bounds (Do Not Touch)

---

## ❓ 5. Open Questions (Optional / Gate)
*(None — design is fully specified)*

---

## 📦 6. Change Log & Refinement History
* **2026-11-11:** Retired (P-130): its requests and decisions moved into P-111's Amendments Ledger; archived to done/ by hand.
* **2026-10-25:** Unfrozen to 📝 Refining to empty target files per P-129.
* **2026-10-19:** Plan activated into ⚡ In Development via start.
* **2026-10-19:** Drafted with its group.

---

## Scope Requests
- **R1** 2026-10-20 · P-115 · `lib/AAPP/Logger.pm` · Logger opens the log file with :encoding(UTF-8) (use utf8 port-wide) — landed `41e579d`
- **R2** 2026-10-20 · P-115 · `lib/AAPP/Logger.pm` · Logger writes no emoji to the log file (symbols stripped, terminal unchanged) — landed `e0aeb86`
- **R3** 2026-10-20 · P-115 · `tests/write-guard_test.sh` · write-guard fixture copies lib/AAPP into .githooks/AAPP; the no-python3 deny test keeps perl and git on PATH — landed `373da77`
- **R4** 2026-10-20 · P-115 · `tests/pre-commit_test.sh` · pre-commit fixtures that copy the hook libraries also copy lib/AAPP into the hook folder (pause reason via AAPP::JSON) — landed `373da77`
- **R5** 2026-10-21 · P-115 · `lib/AAPP/Util.pm` · AAPP::Util: the central module for reused helpers; first plan_number and plan_sort (plans sorted by number, one implementation) — landed `373da77`
- **R6** 2026-10-21 · P-115 · § ⚙️ 2. Operational Modules & Command Libraries (`lib/`) · List AAPP::Util (central reused helpers) in the codemap's core modules and in the structural map — applied
- **R7** 2026-10-21 · P-115 · § 📂 3. Global Structural Mapping · Add lib/AAPP/Util.pm to the structural map's AAPP/ listing — applied
- **R8** 2026-10-21 · P-115 · `lib/docs/core/write-guard.md` · Contract drops test_deny_payload_without_python (the python fallback it tested is gone) — landed `373da77`
- **R9** 2026-10-21 · P-115 · § Shared Hook Library & Parser Boundaries (P-37) · Hooks load AAPP::* from the installed kit ($AAPP_LIB, else the install location); init copies nothing into .githooks/ — applied
- **R10** 2026-10-21 · P-115 · § 📂 3. Global Structural Mapping · Structural map: lib/AAPP/ is loaded from the installed kit, not copied; .githooks/ holds no AAPP/ — applied
- **R11** 2026-10-21 · P-115 · § ⚙️ 2. Operational Modules & Command Libraries (`lib/`) · Codemap: init merges settings via AAPP::JSON and copies no Perl modules into .githooks/ — applied
- **R12** 2026-10-21 · P-115 · `lib/AAPP/Constants.pm` · Constants declares every default the Perl modules use (widths, title/subject limits, lock waits, plans-commit retries, remote, dev branches, modes, integrate target, kit dir name, data/state home, JSON format version) — landed `373da77`
- **R13** 2026-10-21 · P-115 · `lib/AAPP/Runner.pm` · Runner loads a verb module with a block eval: require on AAPP/Cmd/<Verb>.pm, no string eval — landed `6649edb`
- **R14** 2026-10-22 · P-126 · `lib/AAPP/Constants.pm` · P-126: test harness defaults (watchdog 60 s, jobs step 4, sandbox prefix, fallback git identity, default branch) go into AAPP::Constants — closed · landed `4a47a16`
- **R15** 2026-10-23 · P-126 · § 📂 3. Global Structural Mapping · P-126: the test engine is lib/AAPP/Tests.pm, the tests are t/core|verb/<name>.t — applied
- **R16** 2026-10-23 · P-126 · § Test Harness Sandbox Confinement · P-126: the test engine is lib/AAPP/Tests.pm, the tests are t/core|verb/<name>.t — applied
- **R17** 2026-10-23 · P-126 · § ⚙️ 2. Operational Modules & Command Libraries (`lib/`) · P-126: the test engine is lib/AAPP/Tests.pm, the tests are t/core|verb/<name>.t — applied
- **R18** 2026-10-23 · P-126 · § 🔒 3. Enforcement Engines & Hook Templates (`templates/`) · P-126: the test engine is lib/AAPP/Tests.pm, the tests are t/core|verb/<name>.t — applied
- **R19** 2026-10-23 · P-126 · `lib/AAPP/Tests.pm` · was tests/AAPP/Tests.pm: the test engine is a core module, not a test, so it sits with the runtime modules; its sandbox kit is built without tests, as an install ships none (P-121) — closed · landed `cabcde9`
- **R20** 2026-10-23 · P-126 · `t/core/output.t` · was tests/AAPP/Core/Output.pm: tests live in t/ as in any Perl project, named after their contract (lib/docs/core/output.md), runnable alone with prove -l t/ — closed · landed `cabcde9`
- **R21** 2026-10-23 · P-126 · `t/test-run` · was tests/test-run: the temporary runner sits with the tests until P-125 routes aapp test to the engine; nothing Perl stays in tests/ — closed · landed `cabcde9`
- **R22** 2026-10-23 · P-126 · `.agents/hooks/test-gate.sh` · TEST_CMD runs t/test-run instead of tests/test-run, because the runner moved (R21) — closed · landed `5652c1d`
- **R23** 2026-10-23 · P-126 · — · P-116 to P-125 name t/core/<name>.t, t/verb/<verb>.t and lib/AAPP/Tests.pm instead of tests/AAPP/, because of the P-126 re-scope (R19–R21); P-121 adds that the install ships no tests, as tests run from a kit checkout; P-111 §3 member lines follow (its Architecture & Codemap: D4–D7) — applied
- **R24** 2026-10-23 · P-111 · — · new member P-130 (amendments ledger in Perl), after P-120: the review of P-129 found the owner of a request unenforced, its why optional, approvals invisible to start and to other groups' ledgers, and the ledger's worktree unneeded; built once in Perl, the bash kit keeps P-129 — applied
- **R25** 2026-10-23 · P-123 · `lib/AAPP/Tests.pm` · lib_call passes { stdin => text } to a Perl function too (its fork reads /dev/null): plan_states tests read a Status line from stdin ('-'), as the bash suite does · for P-126 — closed · landed `0b972a4`
- **R26** 2026-10-23 · P-123 · — closed · unused
- **R27** 2026-10-23 · P-123 · — closed · unused
- **R28** 2026-10-23 · P-123 · — closed · unused
- **R29** 2026-10-23 · P-123 · `lib/AAPP/Tests.pm` · %LIBRARIES gains aapp_lib => lib/aapp-lib.sh: the issue_ledger writers (ledger_set_cell, ledger_archive_row, ledger_set_archive_commit, ledger_relink, roadmap_prune) are still bash until P-117 ports the issue lane; their tests call them through lib_call's bash route, as P-126 §2.1.9 foresees · for P-126 — closed · landed `3330ff2`
- **R30** 2026-10-23 · P-123 · `lib/docs/verbs/draft.md` · lib/docs/verbs/draft.md names tests/aapp_lib_test.sh::test_subject_max_len, which P-123 deleted: the line points at t/core/aapp_lib.t and says a value that is not a number is refused (R27) — closed · landed `c282704`
- **R31** 2026-10-23 · P-123 · `lib/docs/verbs/draft.md` · lib/docs/verbs/draft.md drops the test_subject_max_len line R30 repointed: a verb contract names t/verb/ files only (the engine refuses t/core/ there), and lib/docs/core/aapp_lib.md already names t/core/aapp_lib.t::test_subject_max_len — closed · landed `5fd4f62`
- **R32** 2026-10-23 · P-123 · — closed · unused
- **R33** 2026-10-23 · P-123 · `lib/AAPP/Tests.pm` · AAPP::Tests gains in_dir($dir, $code): runs test code with another directory as cwd and returns to the test's own, dying with the code's error; Phase 2 suites (notes, integrate, install, sync, release) run aapp and git in a second clone or remote, and issue_ledger.t's private copy moves there (one helper, reused) · for P-126 — closed · landed `92293ab`
- **R34** 2026-10-23 · P-123 · — closed · unused
- **R35** 2026-10-23 · P-123 · `lib/docs/verbs/refine.md` · lib/docs/verbs/refine.md drops its three tests/hooks_test.sh lines (pre-refine veto, on-refine failure, post-refine payload): P-123 deleted that suite, a verb contract names t/verb/ files only, and lib/docs/core/hooks.md names the same three tests in t/core/hooks.t — closed · landed `5e2fe63`
- **R36** 2026-10-23 · P-123 · `lib/docs/verbs/matrix.md` · lib/docs/verbs/matrix.md line 'Broader coverage ... tests/matrix_test.sh' points at t/core/matrix.t: P-123 ported and deleted that suite — closed · landed `1984a0a`
- **R37** 2026-10-23 · P-123 · `lib/docs/verbs/done.md` · lib/docs/verbs/done.md drops its nine tests/integrate_test.sh lines (integration on done): P-123 ported and deleted that suite, a verb contract names t/verb/ files only, and lib/docs/core/integrate.md names the same tests in t/core/integrate.t — closed · landed `ec6839d`
- **R38** 2026-10-23 · P-123 · — closed · unused
- **R39** 2026-10-24 · P-111 · — · new member P-131 (lifecycle governance: an outside program approves freeze, start, done and abort per aapp.governance mode, mode-aware CLI messages, yield rules in the lifecycle skills), 13th after P-119: the twiat run showed an agent chaining draft, freeze, start and done without yielding to the developer; P-119 creates the AAPP::Cmd::Plan it extends — applied
- **R40** 2026-10-24 · P-111 · — · new member P-132 (layered configuration: system and user main.conf above the repository's git config, a higher level always winning, allow-listed administrative keys only, read and never written by the kit), 6th after P-123 and before P-131: settings that bind the agent, such as P-131's governance mode and handler, need a place the agent cannot change; decided with the developer in the P-131 review — applied
- **R41** 2026-10-24 · P-123 · `lib/AAPP/Tests.pm` · the test sandbox also drops REPO_ROOT and PLANS_DIR: aapp exports REPO_ROOT to the hooks it runs, so under the pre-done gate the bash ledger writers in t/core/issue_ledger.t acted on the real project's .plans ledgers instead of the fixture (7 failures; nothing written only because the ids did not match). The sandbox keeps dropping GIT_* and AAPP_* and adds these two exact names · for P-126 — closed · landed `e83d584`
- **R42** 2026-10-24 · P-111 · — · new member P-133 (read the whole group plan: every pointer to a group plan in start/freeze-start, status, AGENTS.md, the aapp-start skill and group-template.md names §1 Goal and §2 Shared Decisions before ## Architecture & Codemap), 6th after P-123 (`D4`) — applied
- **R43** 2026-10-24 · P-111 · — · new member P-134 (Perl lifecycle verb tests: redraft of aborted P-124, salvaging ref/p124-cli-tests over the single prepared repository and .git/aapp.log event assertions after the verb ports, `D1`–`D3`, `D7`), 17th after P-135 — applied
- **R44** 2026-10-24 · P-111 · — · new member P-135 (Perl core tests redesign: redesigns the 16 non-pure t/core/*.t suites into Group (b) 3 single-fixture files and Group (c) 13 shared-repository Pool K + .git/aapp.log event-verified files, `D6`, `D7`), 16th after P-121 and before P-134 — applied
- **R45** 2026-10-24 · P-111 · — · P-111 group introduction, §1 Goal, §2 Shared Decisions, §3 Members & Order and ## Architecture & Codemap aligned with `.plans/pickup/perl-port-test-salvage-rfc.md` (`D1`–`D7`) and strict references `.plans/pickup/perl-port-single-repo-schema.md`, `.plans/pickup/perl-port-logging-events-spec.md`, and `.plans/pickup/perl-port-test-matrix-tabular-check.md` — applied
- **R46** 2026-10-24 · P-111 · — · new member P-136 (Perl test engine update & AAPP::TestRepo split: update lib/AAPP/Tests.pm with log-event slicing and assertion helpers, and split single prepared mock repo provisioning into lib/AAPP/TestRepo.pm, D8), 16th after P-121 and before P-135; P-111 §3, architecture and codemap updated — applied
- **R47** 2026-10-24 · P-111 · — · new member P-137 (Perl port documentation and manuals overhaul: comprehensive rewrite of README.md, MANUAL.md, and CHEATSHEET.md to fact-check and document pure Perl runtime, layered config, lifecycle governance, and group amendments), 21st after P-122 and before P-112 — applied
- **R48** 2026-10-26 · P-116 · `lib/AAPP/State.pm` · implement provider exchange in State::_allocate_id for aapp-planid provider · for P-115 — closed · landed `850223a`
- **R49** 2026-10-27 · P-116 · `lib/AAPP/Constants.pm` · add commit limits and note TTL defaults to Constants · for P-127 — closed · landed `07e14ef`
- **R50** 2026-10-28 · P-138 · § 2. Shared Decisions · CLI hierarchy for every ported command: everything that is a CLI command lives under lib/AAPP/Runner/ (top-level verbs Runner/<Verb>.pm; nouns plan, issue, review, pickup as Runner/<Noun>.pm with words in Runner/<Noun>/<Word>.pm), each with one public sub run; AAPP::Runner reads one parameter per layer and maps today's verb names to the new modules until P-140 renames the commands; all other modules stay single modules in lib/AAPP/; no lib/AAPP/Cmd/ — refused: Superseded by R52 (noun-first directly adopted)
- **R51** 2026-10-28 · P-138 · § 3. Members & Order · member order: P-116, P-138, then P-136 (test engine and mock repo) and P-135 (sweep of every test that exists by then and runs git under the hood: t/core/*.t and t/verb/review.t) before the ports P-117–P-121, P-131, P-130, so each port writes its Perl tests once, on the engine it keeps; the bash verb suites stay the safety net beside it; then P-134, P-125, P-122, P-137, P-112 last — applied
- **R52** 2026-10-28 · P-138 · § 2. Shared Decisions · Adopt noun-first CLI architecture (lib/AAPP/Runner/) across all ported verbs; absorb Group P-140 into Group P-111 (plan commands to aapp plan in P-119, issue ledger words to aapp issue in P-117, pickup commands to aapp pickup, refine eliminated in clean break); all CLI commands live in lib/AAPP/Runner/ with single-parameter delegation; all other modules stay single modules in lib/AAPP/; no lib/AAPP/Cmd/ — applied
- **R53** 2026-10-28 · P-138 · § Architecture & Codemap · Align ARCHITECTURE.md and .agents/CODEMAP.md with noun-first CLI hierarchy: replace lib/AAPP/Cmd/ with lib/AAPP/Runner/, add noun dispatchers (Plan, Issue, Pickup, Review) and word modules under lib/AAPP/Runner/<Noun>/<Word>.pm, route aapp entrypoint to AAPP::Runner — applied
- **R54** 2026-10-28 · P-138 · `tests/verb_contracts_test.sh` · verb contract shape check accepts a Perl-tested verb: Run line `t/test-run verb <verb>` as well as `aapp test verb <verb>` (review is the first verb tested only in t/verb/) — closed · landed `1124058`
- **R55** 2026-10-28 · P-138 · § 3. Members & Order · member scope lines from P-138: P-118 status shows 'fixes <done>/<total>' for a plan with review fixes (AAPP::Review::counts); P-119 done refuses open review items through AAPP::Review::gate (then the review line leaves .agents/hooks/test-gate.sh) and plan draft records a plan drafted from a topic RFC with AAPP::Rfc::link_plan — refused: replaced by R57
- **R56** 2026-10-28 · P-138 · `docs/reference/14-agent-skills-and-slash-commands.md` · the /aapp-review skill row in the skills page: P-138 names docs/reference/19-skills-and-slash-commands.md, which P-143 merged into page 14 — closed · landed `1124058`
- **R57** 2026-10-28 · P-138 · § 3. Members & Order · replaces R55: P-118 status shows 'fixes <done>/<total>' for a plan with review fixes (AAPP::Review::counts); P-119 done refuses open review items through AAPP::Review::gate, and the review line then leaves .agents/hooks/test-gate.sh — closed · unused
- **R58** 2026-10-28 · P-138 · § Architecture & Codemap · Architecture & Codemap for P-138: CODEMAP lists lib/AAPP/Review.pm (a plan's review §7/§8: findings, fixes, the owner rule, the amendment check, counts, gate) and lib/AAPP/Runner/Review.pm with its words Draft (writes the RFC from templates/rfc-template.md), Flag, Fix, Check; ARCHITECTURE names the review: design through a local RFC, implementation through signed findings in §7 answered in §8, checked before done — closed · unused
- **R59** 2026-10-28 · P-138 · `lib/plugins.tsv` · P-15's reserved plugin is renamed aapp-adversarial-review: aapp-review is the /aapp-review skill of the review verb (P-138) — closed · landed `1124058`
- **R60** 2026-10-28 · P-138 · `t/core/hooks.t` · the reserved-plugin example in test_plugin_registry_listing uses aapp-adversarial-review, the renamed P-15 plugin — closed · landed `1124058`
- **R61** 2026-10-28 · P-136 · `t/core/test_engine.t` · P-136 engine tests: its Out of Bounds t/core/*.t line also matches this Target File — refused: plan has been refined
- **R62** 2026-10-28 · P-136 · `t/core/test_repo.t` · P-136 TestRepo tests: its Out of Bounds t/core/*.t line also matches this Target File — refused: plan has been refined
- **R63** 2026-10-28 · P-136 · — refused: plan has been refined
- **R64** 2026-10-28 · P-136 · `lib/AAPP/Config.pm` · P-136: issue-state registry (Planned, Incubated) beside the plan states, with issue_status_render, so the seed writes issue rows from it; P-117 extends it — refused: decision moved to plan 117
- **R65** 2026-10-28 · P-136 · § 3. Members & Order · the %LIBRARIES switch moved from P-136 to P-135: P-136's line drops it, P-135's names it — closed · unused
- **R66** 2026-10-28 · P-136 · — closed · unused
- **R67** 2026-10-28 · P-136 · — closed · unused
- **R68** 2026-10-28 · P-136 · — closed · unused
- **R69** 2026-10-28 · P-136 · — closed · unused
- **R70** 2026-10-29 · P-135 · `lib/AAPP/TestRepo.pm` · the seed writes no issue notes; tests of notes seed and check their own — closed · landed `2569dc2`
- **R71** 2026-10-29 · P-135 · `t/core/test_repo.t` · the seed writes no issue notes; tests of notes seed and check their own — closed · landed `2569dc2`
- **R72** 2026-10-29 · P-135 · `lib/docs/core/test_repo.md` · the seed writes no issue notes; tests of notes seed and check their own — closed · landed `2569dc2`
- **R73** 2026-10-30 · P-135 · `lib/AAPP/TestRepo.pm` · Pool K seeds every integrate/worktree_hooks case: P-52 and P-61 get a second target (src/k05.py, src/k12.py); group P-56 gets ARCHITECTURE.md and CODEMAP.md sections and a second member P-59 (src/k09.py) — closed · landed `2569dc2`
- **R74** 2026-10-30 · P-135 · `t/core/test_repo.t` · Pool K seeds every integrate/worktree_hooks case: P-52 and P-61 get a second target (src/k05.py, src/k12.py); group P-56 gets ARCHITECTURE.md and CODEMAP.md sections and a second member P-59 (src/k09.py) — closed · landed `2569dc2`
- **R75** 2026-10-30 · P-135 · `lib/docs/core/test_repo.md` · Pool K seeds every integrate/worktree_hooks case: P-52 and P-61 get a second target (src/k05.py, src/k12.py); group P-56 gets ARCHITECTURE.md and CODEMAP.md sections and a second member P-59 (src/k09.py) — closed · landed `2569dc2`
- **R76** 2026-10-30 · P-135 · `lib/AAPP/TestRepo.pm` · Pool K seeds P-54 (src/k10.py) and P-60 (src/k13.py; 13 files) for the integrate action chains, and empty_roadmap keeps its $1; see .plans/pickup/test-condensing/P135-core-tests.md — closed · landed `2569dc2`
- **R77** 2026-10-30 · P-135 · `t/core/test_repo.t` · Pool K seeds P-54 (src/k10.py) and P-60 (src/k13.py; 13 files) for the integrate action chains, and empty_roadmap keeps its $1; see .plans/pickup/test-condensing/P135-core-tests.md — closed · landed `2569dc2`
- **R78** 2026-10-30 · P-135 · `lib/docs/core/test_repo.md` · Pool K seeds P-54 (src/k10.py) and P-60 (src/k13.py; 13 files) for the integrate action chains, and empty_roadmap keeps its $1; see .plans/pickup/test-condensing/P135-core-tests.md — closed · landed `2569dc2`
- **R79** 2026-10-30 · P-135 · `lib/AAPP/TestRepo.pm` · Pool K declares 13 source files, so src/k13.py (P-60's target) is seeded; R76 left it at 12 — refused: not needed: no test reads src/k13.py, and a plan may target a file not yet written
- **R80** 2026-10-31 · P-117 · `lib/AAPP/Constants.pm` · issue lane defaults: symptom 250 chars, text 100 lines, issueFixWait 5 min, maxEmergencyHotfixes 2 — closed · landed `ff35dbb`
- **R81** 2026-10-31 · P-117 · `lib/AAPP/HookDispatcher.pm` · plugin_step leaves the do list to its caller, run after the word's work — closed · landed `ff35dbb`
- **R82** 2026-10-31 · P-117 · `lib/AAPP/Constants.pm` · DEFAULT_OFFLINE_ID_OFFSET (1000) for offline issue and plan ids — closed · landed `ff35dbb`
- **R83** 2026-10-31 · P-117 · `lib/AAPP/Plan.pm` · AAPP::Plan with group_merge_parent for issue close; P-119 extends it — closed · landed `ff35dbb`
- **R84** 2026-10-31 · P-117 · `lib/AAPP/Constants.pm` · issue sync window (15), cache max (200), list cap (20) defaults — closed · landed `ff35dbb`
- **R85** 2026-10-31 · P-117 · `lib/AAPP/HookDispatcher.pm` · plugin_run_do runs the running aapp (AAPP_SCRIPT_DIR), says when it cannot start — closed · landed `ff35dbb`
- **R86** 2026-10-31 · P-117 · `lib/AAPP/Plan.pm` · AAPP::Plan gains link_kit, write_plan_field, write_active_buffer for issue fix — closed · landed `ff35dbb`
- **R87** 2026-10-31 · P-117 · `lib/AAPP/Constants.pm` · fix limits (3 files, 25 lines) and fixCollision (notice) defaults — closed · landed `ff35dbb`
- **R88** 2026-10-31 · P-117 · `lib/AAPP/HookDispatcher.pm` · plugin and hook envelopes sent as compact JSON (#206) — closed · landed `ff35dbb`
- **R89** 2026-10-31 · P-117 · `lib/AAPP/HookDispatcher.pm` · envelope as one line in bash's layout (order, ': ' and ', '); R88 compact broke 6 tests — closed · landed `ff35dbb`
- **R90** 2026-11-01 · P-117 · `lib/AAPP/Plan.pm` · AAPP::Plan gains carry_notes (squash notes) and integrate_wait for issue close — closed · landed `ff35dbb`
- **R91** 2026-11-01 · P-117 · `lib/AAPP/Constants.pm` · integrate wait bounds (10 s, 600 s) — closed · landed `ff35dbb`
- **R92** 2026-11-01 · P-117 · `tests/verbs/offline.sh` · offline.sh clean-status check ignores state_matrix.md (no board in Perl words) — closed · landed `ff35dbb`
- **R93** 2026-11-01 · P-117 · `lib/AAPP/Tests.pm` · event_or_die picks the last event matching every wanted field (a call dispatches several) — refused: file alredy in the plan
- **R94** 2026-11-03 · P-118 · `lib/docs/verbs/status.md` · status verb ingress and effects contract update — refused: already in P-118 Target Files
- **R95** 2026-11-03 · P-118 · `lib/AAPP/Tests.pm` · take status and help off @BASH_VERBS in lib/AAPP/Tests.pm · for P-135 — closed · landed `e04770b`
- **R96** 2026-11-03 · P-146 · `lib/AAPP/Runner/Issue/Close.pm` · close again finishes a kept hotfix put-back — closed · landed `96ee51b`
- **R97** 2026-11-03 · P-146 · `tests/verbs/issue.sh` · hotfix set-aside checks the kept ref, not the buffer — closed · landed `96ee51b`
- **R98** 2026-11-03 · P-146 · `tests/verbs/plan.abort.sh` · abort keeps the hotfix stash and its ref — closed · landed `96ee51b`
- **R99** 2026-11-03 · P-146 · § 📂 3. Global Structural Mapping · Rebase.pm in the lib/AAPP tree — applied
- **R100** 2026-11-03 · P-146 · § ⚙️ 2. Operational Modules & Command Libraries (`lib/`) · AAPP::Rebase module entry; issue lane rebases through it — applied
- **R101** 2026-11-03 · P-119 · `lib/AAPP/Tests.pm` · %LIBRARIES group_docs names AAPP::GroupDocs — closed · landed `f6cf3eb`
- **R102** 2026-11-04 · P-119 · `lib/AAPP/Constants.pm` · P-119 plan defaults: plan branch and worktree templates, integrate mode, slug cap — closed · landed `f6cf3eb`
- **R103** 2026-11-04 · P-119 · `t/core/integrate.t` · integrate.t A538: a read-only .plans/done fails the archive (bash and Perl) — closed · landed `f6cf3eb`
- **R104** 2026-11-04 · P-119 · `t/core/test_repo.t` · test_repo.t: the prepared repository seeds the plans queue, not a board (P-119 Task 2.6) — closed · landed `f6cf3eb`
- **R105** 2026-11-04 · P-119 · `t/core/test_repo.t` · test_repo.t pool D: no matrix check; a seeded plans queue holds no plan (P-119 Task 2.6) — closed · landed `f6cf3eb`
- **R106** 2026-11-04 · P-119 · `tests/verbs/plan.sh` · switchboard test accepts the noun-first names (aapp plan status, aapp plan active) — closed · landed `f6cf3eb`
- **R107** 2026-11-04 · P-119 · `tests/verbs/draft.sh` · draft test drops the state_matrix.md check; no plan word writes a board — closed · landed `f6cf3eb`
- **R108** 2026-11-04 · P-119 · `tests/verbs/freeze.sh` · freeze tests drop the state_matrix.md check; the uncommitted-edit hint may name aapp plan commit — closed · landed `f6cf3eb`
- **R109** 2026-11-04 · P-119 · `tests/verbs/freeze-start.sh` · freeze-start test: the uncommitted-edit hint may name aapp plan commit — closed · landed `f6cf3eb`
- **R110** 2026-11-04 · P-119 · `tests/verbs/done.sh` · done test: the matrix-row check leaves; done prunes the plans queue instead — closed · landed `f6cf3eb`
- **R111** 2026-11-04 · P-119 · `t/core/integrate.t` · integrate tests accept 'aapp plan done P-54 integrate' and match 'held by PID' — closed · landed `f6cf3eb`
- **R112** 2026-11-04 · P-119 · § 3. Members & Order · Members & Order: P-147 (leftover cleanup) runs after P-125, P-130, P-142 and before P-122 — closed · unused
- **R113** 2026-11-04 · P-119 · `lib/AAPP/Tests.pm` · verb_call runs a plan short form (draft, tdd, freeze, start, freeze-start, done, active, plan-status) through AAPP::Runner::Plan; they and plan leave @BASH_VERBS — closed · landed `f6cf3eb`
- **R114** 2026-11-04 · P-119 · `t/core/integrate.t` · integrate.t hook.dispatch checks name the event as step, not name (name is the handler) — closed · landed `f6cf3eb`
- **R115** 2026-11-04 · P-119 · `lib/AAPP/HookDispatcher.pm` · hook.dispatch status: a failing gate handler is veto for pre-* and failed for on-* (the handler did the step and failed) — closed · landed `f6cf3eb`
- **R116** 2026-11-04 · P-142 · `lib/verbs.tsv` · register pickup verb in verbs.tsv — closed · landed `7175d68`
- **R117** 2026-11-04 · P-142 · `lib/AAPP/Tests.pm` · register pickup in Tests.pm libraries and pools — closed · landed `7175d68`
- **R118** 2026-11-05 · P-142 · § ⚙️ 2. Operational Modules & Command Libraries (`lib/`) · Pickup.pm and Runner/Pickup in CODEMAP — applied
- **R119** 2026-11-05 · P-142 · § 📂 3. Global Structural Mapping · lib/AAPP/Pickup.pm in the structural map — applied
- **R120** 2026-11-05 · P-142 · `templates/AGENTS.md` · pickup CLI reference in templates/AGENTS.md — refused: deferred until P-119 finishes
- **R121** 2026-11-05 · P-142 · `t/core/install.t` · update pickup template expectations to 4-field format — closed · landed `7175d68`
- **R122** 2026-11-05 · P-142 · `t/core/template_sync.t` · match onboarding item in 4-field format — closed · landed `7175d68`
- **R123** 2026-11-05 · P-142 · `templates/AGENTS.md` · pickup CLI reference in templates/AGENTS.md — closed · landed `7175d68`
- **R124** 2026-11-05 · P-120 · `lib/AAPP/Runner/Ai.pm` · the ai runner under the name the dispatcher derives (ai -> Ai), in place of AI.pm — closed · landed `cde7c50`
- **R125** 2026-11-05 · P-120 · `lib/AAPP/Tests.pm` · take commit, note and ai off @BASH_VERBS (Task 2.4) — closed · landed `cde7c50`
- **R126** 2026-11-05 · P-131 · `lib/AAPP/Runner/Issue/Close.pm` · governance yield guidance in issue close limit refusals — closed · landed `fbd7160d`
- **R127** 2026-11-05 · P-131 · `lib/AAPP/Runner/Plan/Draft.pm` · post-draft governance yield guidance — closed · landed `fbd7160d`
- **R128** 2026-11-05 · P-131 · `lib/AAPP/Tests.pm` · governance gate assertions — refused: withdrawn
- **R129** 2026-11-06 · P-150 · `lib/AAPP/Tests.pm` · register miniplan in %LIBRARIES and %POOLS for t/core/miniplan.t (P-150 Task 3.2) — refused: not needed: the tests use perl_call
- **R130** 2026-11-06 · P-150 · § ⚙️ 2. Operational Modules & Command Libraries (`lib/`) · AAPP::MiniPlan module entry in the lib/ module list (P-150 Task 3.3) — applied
- **R131** 2026-11-06 · P-130 · `t/core/pre-commit.t` · the lock test's decision line moves into the group ledger (P-130) — closed · landed `3590970`
- **R132** 2026-11-06 · P-130 · `t/core/output_json.t` · a group lists its members without an amendments member (P-130) — closed · landed `3590970`
- **R133** 2026-11-06 · P-130 · `lib/docs/core/output_json.md` · test line: a group's members without an amendments member (P-130) — closed · landed `3590970`
- **R134** 2026-11-06 · P-130 · `t/core/test_repo.t` · the fixture group carries its ledger, no amendments member (P-130) — closed · landed `3590970`
- **R135** 2026-11-06 · P-130 · `t/verb/review.t` · fix done reads the group ledger's requests (P-130) — closed · landed `3590970`
- **R136** 2026-11-06 · P-130 · `lib/docs/verbs/review.md` · fix done reads the group ledger (P-130) — closed · landed `3590970`
- **R137** 2026-11-06 · P-130 · `tests/verbs/plan-status.sh` · plan-status <amend-id> leaves; requests via plan amend group status (P-130) — closed · landed `3590970`
- **R138** 2026-11-06 · P-130 · `tests/verbs/issue.branch.sh` · a group has no amendments member to archive (P-130) — closed · unused
- **R139** 2026-11-06 · P-130 · `lib/docs/verbs/status.md` · the waiting-requests line names the group ledger (P-130) — closed · landed `3590970`
- **R140** 2026-11-06 · P-130 · `lib/docs/verbs/draft.md` · a group is drafted with its ledger, no amendments member (P-130) — closed · landed `3590970`
- **R141** 2026-11-06 · P-130 · `t/core/integrate.t` · the group done fixture drops its amendments member step (P-130) — closed · landed `3590970`
- **R142** 2026-11-06 · P-130 · `lib/docs/core/test_repo.md` · test_repo contract: 36 seeded plans, groups carry their ledger (P-130) — closed · landed `3590970`
- **R143** 2026-11-06 · P-130 · `lib/docs/verbs/draft.md` · draft contract: the strict-mode join test line (P-130) — closed · landed `3590970`
- **R144** 2026-11-06 · P-130 · § 📂 3. Global Structural Mapping · the retired amendments template leaves the structural map (P-130) — applied

## Decisions
- **D1** 2026-10-21 · § 📂 3. Global Structural Mapping · R7 · Structural map lists Util, Constants, Logger, Runner and Paths::kit_dir (the last three done in P-127, missing)
- **D2** 2026-10-21 · § Shared Hook Library & Parser Boundaries (P-37) · R9 · Hooks load AAPP::* from the installed kit; init copies no Perl modules
- **D3** 2026-10-21 · § ⚙️ 2. Operational Modules & Command Libraries (`lib/`) · R6 · Codemap lists AAPP::Util; also Constants, Logger, Runner (done in P-127, missing) and Paths::kit_dir
- **D4** 2026-10-23 · § 📂 3. Global Structural Mapping · R15 · the test engine is a core module; tests in t/ (P-126)
- **D5** 2026-10-23 · § Test Harness Sandbox Confinement · R16 · tests in t/, engine lib/AAPP/Tests.pm (P-126)
- **D6** 2026-10-23 · § ⚙️ 2. Operational Modules & Command Libraries (`lib/`) · R17 · test engine in lib/AAPP/Tests.pm (P-126)
- **D7** 2026-10-23 · § 🔒 3. Enforcement Engines & Hook Templates (`templates/`) · R18 · the develop gate checks t/ (P-126)
- **D8** 2026-10-24 · § 📂 3. Global Structural Mapping · R45 · Structural map lists Governance.pm, log_event in Logger.pm, main.conf in Config.pm, claims in State.pm, and setup_shared_repo + log-event slicing in Tests.pm (D1–D7)
- **D9** 2026-10-24 · § Test Harness Sandbox Confinement · R45 · Single prepared repository (`$sandbox/repo`), `.git/aapp.log` byte-offset event slicing (`event_or_die`, `no_event_or_die`, `log_match_or_die`), and 6-pointer `copy_fixture` rewrite (D2, D3, D6, D7)
- **D10** 2026-10-24 · § ⚙️ 2. Operational Modules & Command Libraries (`lib/`) · R45 · Codemap lists `log_event` in Logger.pm, `main.conf` in Config.pm, `claims_for_path` in State.pm, `AAPP::Governance`, and `setup_shared_repo` / `event_or_die` in Tests.pm (D1–D7)
- **D11** 2026-10-24 · § 📂 3. Global Structural Mapping · R46 · Structural map lists TestRepo.pm under lib/AAPP/ as mock repository builder (D8)
- **D12** 2026-10-24 · § Test Harness Sandbox Confinement · R46 · Test harness AAPP::Tests delegates repository setup to AAPP::TestRepo::setup_shared_repo (D8)
- **D13** 2026-10-24 · § ⚙️ 2. Operational Modules & Command Libraries (`lib/`) · R46 · Codemap lists lib/AAPP/TestRepo.pm and updates Tests.pm (D8)
- **D14** 2026-10-28 · § 2. Shared Decisions · R52 · Adopt noun-first CLI architecture (lib/AAPP/Runner/) across all ported verbs; absorb Group P-140 into Group P-111
- **D15** 2026-10-28 · § 3. Members & Order · R51 · Member order: P-116, P-138, then P-136, P-135 before verb ports P-117–P-121, P-131, P-130; then P-134, P-125, P-122, P-137, P-112 last
- **D16** 2026-10-28 · § 📂 3. Global Structural Mapping · R53 · Structural map lists lib/AAPP/Runner/ universal CLI hierarchy replacing Cmd/
- **D17** 2026-10-28 · § 🏗️ 1. Core Executables & CLI Switchboard · R53 · Primary dispatcher aapp routes in-process to AAPP::Runner
- **D18** 2026-10-28 · § ⚙️ 2. Operational Modules & Command Libraries (`lib/`) · R53 · Codemap lists lib/AAPP/Runner/ layout with noun sub-namespaces and single-parameter delegation
- **D19** 2026-10-28 · § Test Harness Sandbox Confinement · R53 · Verb and scenario tests call AAPP::Runner::* in-process via lib_call
- **D20** 2026-11-03 · § 📂 3. Global Structural Mapping · R99 · Rebase.pm joins the lib/AAPP tree (P-146)
- **D21** 2026-11-03 · § ⚙️ 2. Operational Modules & Command Libraries (`lib/`) · R100 · AAPP::Rebase entry; issue lane rebases through it (P-146)
- **D22** 2026-11-05 · § ⚙️ 2. Operational Modules & Command Libraries (`lib/`) · R118 · Pickup.pm and Runner/Pickup in CODEMAP
- **D23** 2026-11-05 · § 📂 3. Global Structural Mapping · R119 · lib/AAPP/Pickup.pm in the structural map
- **D24** 2026-11-06 · § ⚙️ 2. Operational Modules & Command Libraries (`lib/`) · R130 · AAPP::MiniPlan module entry (P-150)
- **D25** 2026-11-11 · § 📂 3. Global Structural Mapping · R144 · the amendments template is retired; the group plan carries its ledger (P-130)

## Follow-ups
