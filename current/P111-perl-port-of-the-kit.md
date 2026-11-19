# 🧩 Group Plan P-111: Perl Port Of The Kit
* **Created:** 2026-10-19 | **Last Refined:** 2026-11-03
* **Plan ID:** P-111
* **Changelog:** Changed: port the kit runtime, hooks and test harness from bash to Perl 5.26+ with a single-pass workspace state model, decorative-only emojis and a built-in JSON engine
* **Commit Mode:** microcommits
* **Changelog Mode:** plan
* **Status:** ⚡ In Development
* **Base:** `fa3a42e` (port/perl)
* **Feature Branch:** feature/perl-port-of-the-kit
* **Members:** P-113, P-115, P-116, P-117, P-118, P-119, P-120, P-121, P-122, P-123, P-125, P-126, P-127, P-130, P-131, P-132, P-133, P-134, P-135, P-136, P-137, P-138, P-142, P-145, P-146, P-147, P-149, P-150, P-155, P-153, P-156, P-157, P-160, P-161, P-163
* **Commits:** none
<!-- AAPP-PROTOCOL:START v1.0.0 -->
<!-- A group plan writes no code. `aapp start <group> [base <branch>]` cuts `feature/<slug>` from the parent
     branch; members are planned with `aapp draft <slug> group P-111` (or `aapp refine <id> group P-111`) and
     start from the feature branch. `aapp done <group>` refuses while a member is open, applies the sections
     below, runs the pre-done gate on the feature branch and merges it into the parent. -->

> **Read this whole plan before starting or resuming any member.** §1 says why the group exists and how its success is measured; §2 holds the decisions every member keeps; `## Architecture & Codemap` is the target architecture. A member's own plan is read against them.

---

## 1. Goal
The kit's design holds; its cost is ~20.5k lines of bash spawning ~45k processes in a single verb suite (`1,494 s` CPU across 1,764 assertions, `sys > user` 2:1). This group ports the test harness, hooks, and CLI verbs from bash (and `python3` JSON helpers) to Perl 5.26+ directly into a unified noun-first CLI architecture (`lib/AAPP/Runner/`, absorbing Group P-140):
1. **Slim and modularize the test suite (`P-113`, `P-126`, `P-123`, `P-136`, `P-135`, `P-134`, `P-125`):** keep verb behaviour and core wrapper tests, fold `#nnn` regressions into behaviour tests, add `lib/docs/core/<module>.md` contracts, and move to the `AAPP::Tests` Perl harness (`lib/AAPP/Tests.pm`) and separate mock repo builder (`lib/AAPP/TestRepo.pm`, `D8`) over a single pre-seeded repository (`$sandbox/repo`, `.plans/pickup/perl-port-single-repo-schema.md`) and native `.git/aapp.log` event telemetry (`AAPP::Logger::log_event`, `.plans/pickup/perl-port-logging-events-spec.md`), verified against `.plans/pickup/perl-port-test-matrix-tabular-check.md`.
2. **Single-pass Perl core and state model (`P-127`, `P-115`, `P-132`):** read `git config` and upper-level `main.conf` files (`AAPP::Config`), paths, active-plan buffer, `.plans/current/*.md`, plan states, and ledgers once per process (`AAPP::State`), with a single deterministic kit JSON module (`AAPP::JSON`, retiring `python3`), structured event logging (`AAPP::Logger`), and decorative-only emoji normalization (`AAPP::Text`).
3. **Port hooks and verbs by slice directly to noun-first runners (`P-116`, `P-138`, `P-136`, `P-135`, `P-117`–`P-121`, `P-131`, `P-130`), then verb tests (`P-134`, `P-125`), bash removal (`P-122`) and manuals overhaul (`P-137`):** hooks first (`P-116`), then the first noun runner & review skill (`P-138`), test engine update & mock repo (`P-136`) and core test redesign (`P-135`), followed by noun-first verb ports: issue/offline lane with issue ledger words (`P-117`), read-only verbs (`P-118`), plan lifecycle noun & words (`P-119`, absorbing P-139), lifecycle governance (`P-131`), commit/notes/ai (`P-120`), amendments ledger as `plan amend` (`P-130`), and setup/release (`P-121`). Test suites (`P-134`, `P-125`) test the noun-first CLI once without throwaway intermediate suites, followed by bash clean break (`P-122`) and user documentation overhaul (`P-137`).

Design & measurements: `.plans/pickup/perl-port-rfc.md` (settled 2026-10-19) and `.plans/pickup/perl-port-test-salvage-rfc.md` (`D1`–`D8`, settled 2026-10-24), with strict implementation references `.plans/pickup/perl-port-single-repo-schema.md`, `.plans/pickup/perl-port-logging-events-spec.md`, and `.plans/pickup/perl-port-test-matrix-tabular-check.md` (`D7`, `D8`). Merge criterion: every member archived and the `pre-done` gate green on `feature/perl-port-of-the-kit`.

## 2. Shared Decisions
- **Perl floor & dependencies:** Perl `5.26` (`use 5.026; use strict; use warnings; use utf8;`). Core modules only (`Digest::SHA`, `File::Spec`, `File::Path`, `File::Basename`, `File::Copy`, `POSIX`, `Time::HiRes`, `Cwd`). Zero CPAN dependencies.
- **One kit JSON module (`AAPP::JSON`), never `JSON::PP`:** `JSON::PP` is absent from Debian's `perl-base`, packaged apart on Fedora/RHEL, and Perl hash order / alphabetical `canonical` sorting violates the table-order contract (`docs/reference/08-output-json.md`). `AAPP::JSON` provides an ordered `@_` key-value builder (`json_obj(k1 => $v1, ...)`), 2-space pretty-printer, and reader for write-guard payloads, `.claude/settings.json`, and pause snapshots — replacing `python3` everywhere (folding in the "Perl in place of python3" pickup entry).
- **Emojis are decorative only (`AAPP::Text`):** Every parser normalizes headings, statuses, and table cells by stripping leading non-ASCII symbols/emojis and spaces via `^(?:(?=[^\x00-\x7F])[\p{S}\p{Me}\x{2139}]|[\x{200D}\x{FE0E}\x{FE0F}\s])+`. This strips all kit emojis (including `ℹ️` U+2139 `Ll`, arrows `Sm`, skin tones `Sk`, keycaps `Me`) while keeping leading ASCII symbols (`` ` ``, `$`, `~`) and accented/non-Latin letters (`Árak`, `日本語`). Emojis are emitted for human readers only and never required when reading back.
- **One workspace state read per process (`AAPP::State`):** One `git config --list -z` and one `git rev-parse --show-toplevel --git-common-dir --git-dir` per process, plus one in-memory pass over `aapp_active_plan`, `.plans/current/*.md` (headers, §3 required tests, §4 Target Files / Required Test Files / Out of Bounds), plan states, and ledgers. Hooks and verbs query `AAPP::State` in memory.
- **Noun-first CLI architecture (`lib/AAPP/Runner/`, absorbing P-140):**
  - Everything that is a CLI command lives under `lib/AAPP/Runner/`; every shared core module stays a single module in `lib/AAPP/` (no `lib/AAPP/Cmd/`).
  - Top-level verb: `lib/AAPP/Runner/<Verb>.pm` (`Status.pm`, `Help.pm`, `Commit.pm`, `Note.pm`, `Ai.pm`, etc.).
  - Noun: `lib/AAPP/Runner/<Noun>.pm` (`Plan.pm`, `Issue.pm`, `Pickup.pm`, `Review.pm`), with its words in `lib/AAPP/Runner/<Noun>/<Word>.pm` (`AAPP::Runner::Plan::Draft`, `Freeze`, `Start`, `Done`, `Commit`, etc.; hyphenated words join parts).
  - One file per command; one parameter per layer: `AAPP::Runner` reads only the first parameter and calls `AAPP::Runner::<Name>->run(@rest)`; a noun module reads only its first parameter (the word) and calls `AAPP::Runner::<Noun>::<Word>->run(@rest)`; with no word it runs its bare form (e.g. switchboard for `plan`) or lists its words. The delegate step is written once in `AAPP::Runner` and called across layers.
  - One public sub per command module: `run`.
- **Clean break eliminating `refine` and legacy top-level verbs:**
  - `refine` leaves the kit entirely: plan forms become `aapp plan <word>` (`plan commit`, `plan rename`, `plan block`, `plan unblock`, `plan closes`, `plan join`, `plan leave`, `plan amend`), issue forms become `aapp issue commit`, `aapp issue branch`, `aapp issue note`, and pickup becomes `aapp pickup commit`.
  - `aapp plan commit <id> "<msg>"` commits plan text in `.plans/`; `aapp commit "<msg>"` commits code for the active plan.
  - Reserved words: noun words are reserved after the noun; a plan named like a plan word is referenced by its ID (`P-<n>`).
- **Events of a noun (`pre-<noun>` / `post-<noun>`, absorbing P-140):** A noun without lifecycle events of its own fires one pair for all its words: `pre-<noun>` (a gate, before the word reads or writes anything; a registered handler that refuses stops the word with exit 1) and `post-<noun>` (an observer, after the word's effect). Payload: `command` the noun, `event` the word, `args` as typed, and on `post-` what the word produced. `issue` (P-117) and `pickup` (P-142) follow it; `plan` words keep their lifecycle events (`pre-freeze`, `post-done`, …, P-119). Handlers may do anything with the payload; the kit ignores their result and guards no loops.
- **Tests vs. code boundary & revised ordering (`D1`–`D8`, `R51`):** Hooks (`P-116`) and the first noun runner `review` (`P-138`) are implemented, followed by the test engine update (`P-136`) and core test redesign sweep (`P-135`). Then noun-first verb ports (`P-117`–`P-121`, `P-131`, `P-130`) write their Perl tests once directly against `AAPP::Runner` and the prepared mock repo, avoiding throwaway intermediate test suites. Each ported module emits structured telemetry via `AAPP::Logger::log_event($command, $event, \%data)`.
- **Porting parent branch & `develop` fix-only workflow:** Before starting the port, a tag is placed on `develop` at the cut point and a porting parent branch (e.g. `port/perl`) is cut from `develop`. The group is started from that parent (`aapp start P-111 base <parent>`); `aapp done P-111` merges into `<parent>`, and `<parent>` goes into `develop` by the user's hand. During the port, `develop` keeps the working bash kit and takes fixes only; fixes reach the port by merging `develop` into `<parent>`. The `aapp` that drives the port is the installed `develop` kit; no `aapp install` is run from the port branch until it lands.
- **Single source for verb syntax, behavior, logging & test matrix (`D7`):** Member plans treat `aapp help <verb> full`, `lib/docs/{verbs,core}/*.md`, `.plans/pickup/perl-port-single-repo-schema.md`, `.plans/pickup/perl-port-logging-events-spec.md`, and `.plans/pickup/perl-port-test-matrix-tabular-check.md` as strict implementation references.
- **Modular test harness (`lib/AAPP/Tests.pm`), separate mock repo builder (`lib/AAPP/TestRepo.pm`), single prepared repository & log-event verification (`D2`, `D3`, `D6`, `D7`, `D8`):** Test files live in `t/core/*.t` and `t/verb/*.t` (run by `lib/AAPP/Tests.pm`, runnable alone via `prove -l t/`). Per Decision `D8`, creation of the single prepared mock repository at `$sandbox/repo` (`$self->{shared_repo}`) is implemented as a dedicated module `lib/AAPP/TestRepo.pm` (`AAPP::TestRepo`), isolating repository provisioning from test harness execution (`P-136`). Verb tests (`P-134`, `P-125`) call `AAPP::Runner::*->run(@args)` via `lib_call` (plus 2 CLI smoke tests per verb via `run_aapp`), slice `.git/aapp.log` by byte offset before and after each call, and assert behavior via `event_or_die`, `no_event_or_die`, and `log_match_or_die`.
- **Adopter plugins and hooks:** Keep the language-neutral JSON stdin + POSIX environment protocol unchanged.

## 3. Members & Order
1. **P-113** (`P113-slim-the-test-suites.md`): slim the bash suites to verb behaviour and core wrappers, fold `#nnn` regressions into behaviour tests, and author `lib/docs/core/<module>.md` contracts. Code untouched.
2. **P-127** (`P127-perl-foundation.md`): `AAPP::Constants` (declared return numbers), `AAPP::Paths`, `AAPP::Config`, `AAPP::Logger` (standard output line, `aapp.perlLogFile`), `AAPP::Runner` (signals, crash handling, exit codes), and the comment rule. Nothing in the bash kit switched.
3. **P-115** (`P115-perl-core-and-state-model.md`): `AAPP::Text` (emoji-free normalizer + wrap/cut), `AAPP::JSON` (the one JSON writer and reader, for code and tests; retiring `python3`), `AAPP::Output`, `AAPP::State`, `AAPP::CommitEngine`, `AAPP::Health`, and `aapp` hybrid verb routing, on P-127's foundation. The slimmed bash suites are its safety net.
4. **P-126** (`P126-perl-test-runner.md`): the test engine `lib/AAPP/Tests.pm` on the foundation and core, the temporary `t/test-run`, the `output` proof file `t/core/output.t`, and the two-runner gate command.
5. **P-123** (`P123-perl-core-test-modules.md`): core suites to `t/core/*.t`; the seven core-library test files call `AAPP::*` directly.
6. **P-133** (`P133-read-the-whole-group-plan.md`): every pointer to a group plan (`start`/`freeze-start`, `status`, `AGENTS.md`, `aapp-start` skill, `group-template.md`) names the whole group plan (§1 Goal, §2 Shared Decisions, `## Architecture & Codemap`) first (`D4`).
7. **P-132** (`P132-layered-configuration.md`): system and user `main.conf` files above the repository's git config, a higher level always winning; upper levels take allow-listed administrative keys only, read and never written by the kit.
8. **P-116** (`P116-perl-hooks-and-write-guard.md`): port `aapp-pre-commit`, `aapp-pre-commit-develop`, `aapp-commit-msg`, `aapp-post-commit`, `aapp-post-rewrite`, `blast-radius-guard.sh`, `AAPP::HookDispatcher`, and `AAPP::Attribution` to Perl over `AAPP::State`, `AAPP::JSON`, and `AAPP::Logger::log_event`.
9. **P-138** (`P138-review-verb-and-skill.md`): first noun runner (`lib/AAPP/Runner/Review/`), RFC template, review findings §7 and review fixes §8, establishing the `AAPP::Runner` layered delegation.
10. **P-136** (`P136-perl-test-engine-and-mock-repo.md`): update test engine `lib/AAPP/Tests.pm` with multi-repo log-event byte-offset slicing, assertion helpers (`event_or_die`, `no_event_or_die`, `log_match_or_die`), and epoch replay; create separate mock repository builder `lib/AAPP/TestRepo.pm` (`AAPP::TestRepo`) provisioning the 7 pools (L, S, C, G, I, D, K), mock files, plans, and issues per single-repo schema (`D8`).
11. **P-135** (`P135-perl-core-tests-redesign.md`): redesign the 16 non-pure `t/core/*.t` suites (323 contract tests across 25 core files) and sweep existing tests (`t/core/*.t`, `t/verb/review.t`) over the prepared repository, switching each ported library's `%LIBRARIES` line to Perl with the suites that call it.
12. **P-117** (`P117-perl-issue-and-offline-lane.md`): port `aapp issue` (`log`, `hotfix`, `fix`, `queue`, `close`, `abort`, `list`, plus ledger words `commit`, `branch`, `note`, absorbing P-144) and `offline` under `lib/AAPP/Runner/Issue/` and `Offline.pm`.
13. **P-118** (`P118-perl-readonly-verbs.md`): port `status`, `help`, and `AAPP::Adoption` under `lib/AAPP/Runner/` (`matrix` and `plan-status` move under `aapp plan` in P-119).
14. **P-146** (`P146-rebase-onto-parent-with-a-named-stash.md`): dedicated `AAPP::Rebase` module: named stash pinned by `refs/aapp/stash/<id>`, put back by id, and rebase onto a parent; moves the issue lane (`hotfix`, `close`, fix landing) onto it. P-119, P-120 and P-121 write their callers against it.
15. **P-119** (`P119-perl-plan-lifecycle.md`): port all plan lifecycle and query commands directly under the `aapp plan` noun (`lib/AAPP/Runner/Plan/`, absorbing P-139): `draft`, `tdd`, `freeze`, `start`, `freeze-start`, `done`, `active`, `status`, `matrix`, `commit`, `rename`, `block`, `unblock`, `closes`, `join`, `leave`, `abort`, `conflict-check`, `conflict-free`, `rebase`, and `AAPP::GroupDocs`.
16. **P-145** (`P145-plan-restore.md`): port `aapp plan restore` (`lib/AAPP/Runner/Plan/Restore.pm` and `AAPP::Plan::plan_restore`) recovering aborted blueprints back to `.plans/current/` with state matrix re-entry and ledger accounting.
17. **P-142** (`P142-pickup-commands.md`): port pickup commands and unworked ideas queue under `lib/AAPP/Runner/Pickup/` with dynamic categories (`sort/<category>/`), date-first ledger line, flagless `stdin` JSON ingress, age triage, and atomic `draft` promotion bridge.
18. **P-131** (`P131-lifecycle-governance-and-review-gates.md`): lifecycle governance: external gate for `plan freeze`, `plan start`, `plan done`, `plan abort`.
19. **P-120** (`P120-perl-commit-and-integration.md`): port `commit` (code commit, distinguished from `plan commit`), `note`, and `ai` under `lib/AAPP/Runner/`; the amendment landing rebases through `AAPP::Rebase`.
20. **P-150** (`P150-miniplan-module.md`): `AAPP::MiniPlan`, the issue lane's mini plan and its worktree in one module shared with `land now` amendments, several open at once, named by issue or by group and request.
21. **P-130** (`P130-perl-amendments-ledger.md`): amendments ledger under `aapp plan amend` (plan deviation and group scope) embedded directly into group plan.
22. **P-121** (`P121-perl-setup-and-release.md`): port `init`, `install`, `upgrade`, `uninstall`, `develop`, `sync`, `release`, `companion`, `hook`, `pause`/`resume`, and `test` under `lib/AAPP/Runner/`.
23. **P-155** (`P155-one-git-call-per-question.md`): the kit asks git once per question: settings from `AAPP::Config`, paths derived from `AAPP::Paths::resolve`, refs, staged files and file states in one call each, one accessor per question; ceilings per hook (`t/core/git_calls.t`); before P-134, so its measurements start from the lean kit.
24. **P-157** (`P157-remaining-git-calls-via-accessors.md`): the modules outside P-155 ask git through its accessors (#229), and a source scan in `t/core/git_calls.t` keeps every module on them; before P-134, so its baseline starts from the lean kit.
25. **P-134** (`P134-perl-lifecycle-verb-tests.md`): lifecycle verb checks (`plan`, `status`, `draft`, `tdd`, `freeze`, `freeze-start`, `active`, `start`, `done`, `abort`, `conflict-check`, `conflict-free`) in `t/verb/plan.t` and `t/verb/plan/*.t` over the prepared repository; the other plan words go to P-125.
26. **P-160** (`P160-git-module.md`): `AAPP::Git`, the only code that runs git, accessors and bash included: one exported sub per operation, every module imports what it uses; every decision takes text and paths; git contract tests in `t/core/git.t`; the bash kit leaves (`aapp` entry in Perl, `lib/*.sh`, `refine`, `matrix`).
27. **P-125** (`P125-perl-remaining-verb-tests-and-switch.md`): every unported test in the reshaped form (kit logic in-process, git contract, a few end-to-end flows), the ten plan words and P-130's checks included; `aapp test` switches to `AAPP::Tests`; bash suites removed.
28. **P-163** (`P163-plan-document-module.md`): `AAPP::Doc::Plan`, the one module that reads, writes and edits plan documents: sections by name, every line format defined once, a source scan keeps it the only way; after P-125.
29. **P-147** (`P147-perl-port-leftover-cleanup.md`): the port's leftover list: the plan board leaves code and templates, messages name `refine`'s successor words, the moved verbs' contracts merge into `plan.md`; after P-125, before P-122.
30. **P-149** (`P149-ledger-status-by-name.md`): an issue row's status read from its Status cell by name, a work-queue line done only when ticked; one accessor each in `AAPP::State` (#218).
31. **P-122** (`P122-remove-bash-clean-break.md`): the log key becomes `aapp.logFile`; the user docs state the Perl 5.26+ runtime.
32. **P-153** (`P153-group-noun-and-architecture-spec.md`): establish the first-class `aapp group` noun, Member Execution Pipeline board, chapter-based `GroupDoc` parser/writer, and architectural specification projection delimiter (`<!-- AAPP-GROUP-SPEC:END -->`).
33. **P-156** (`P156-cli-grammar-standardization.md`): unify kit-wide CLI grammar with strict free-text-last parsing and action-target consistency, separating `issue abort` from `withdraw` and introducing `pause hold`.
34. **P-137** (`P137-perl-port-documentation-and-manuals.md`): comprehensive user documentation overhaul (`README.md`, `MANUAL.md`, `CHEATSHEET.md`) documenting the pure Perl 5.26+ runtime with noun-first CLI.

## Architecture & Codemap
*Every changed section of `ARCHITECTURE.md` and `.agents/CODEMAP.md`, written out whole in a ```` fence, under the exact heading it has (or will have) in the file. Members do not edit these files; read the sections here as the target architecture. At the group's `done` a section replaces the file's section with the same heading, or is added at the end. `aapp refine` records a base line above each fence: `done` refuses a section the file changed meanwhile. Write `No changes.` under a file that keeps its content.*

### ARCHITECTURE.md
<!-- aapp-base: e28e6edc004e07b38c41db76e04fb11ddd1f1d3f8a894528c5134a327ee7d95c -->
````markdown
## 🚀 1. Executive Summary & Philosophy
* **Primary Purpose:** Asymmetric Agent Planning Protocol (AAPP) — a deterministic, low-dependency protocol decoupling planning, agent behavioral rules, and git enforcement hooks from application code using isolated Git worktrees and dual-layer blast radius enforcement.
* **Core Pillars:**
  * **Worktree Isolation:** Blueprints (`plans`), agent behavioral rules (`agents`), and enforcement hooks (`githooks`) reside on isolated orphan git branches, keeping design text completely decoupled from active application code branches.
  * **Dual-Layer Blast Radius Enforcement:** Layer 1 write-time interception (PreToolUse hook) prevents out-of-bounds file edits before touching disk; Layer 2 authoritative pre-commit gate blocks unauthorized staged commits.
  * **Single-Active-Plan Architecture:** Per-worktree execution pointer buffers (`$(git rev-parse --git-path aapp_active_plan)`) eliminate cross-plan interference and enable deterministic parallel multi-agent workflows.
  * **Single-Pass Workspace State (`AAPP::State`):** Each CLI command and Git hook loads repository configuration (`git config --list -z`), paths (`git rev-parse`), active-plan buffers, `.plans/current/*.md` blueprints, and ledgers once per process in memory.
  * **Master Emergency Brake & Multi-Worktree State Preserver ("Hibernate & Wake"):** Circuit Breaker (`aapp pause`, `aapp pause status`, `aapp pause resume`) quarantines in-flight changes into SHA-addressed stashes across dynamically discovered worktrees, blocks codebase modifications, and safely wakes with drift forensics.
  * **Zero Non-Core Dependencies:** Pure Perl 5.26+ core modules and Git plumbing, with a built-in deterministic JSON engine (`AAPP::JSON`) and decorative-only emoji normalizer (`AAPP::Text`).

---
````
<!-- aapp-base: d13c111c020802c911d29255c51e2725162546e89ceb55962ce932be7a4cd2d7 -->
````markdown
## ⚙️ 2. Technology Stack & Runtime
* **Core Language Runtime:** Perl (5.26+, `use 5.026; use strict; use warnings; use utf8;`) and Git (2.20+).
* **Dependencies:** Zero external CPAN, npm, pip, or Python packages. Core Perl modules only (`Digest::SHA`, `File::Spec`, `File::Path`, `File::Basename`, `File::Copy`, `POSIX`, `Time::HiRes`, `Cwd`).
* **Attribution Engine:** Git semantic commit trailers (`AI-Agent:`, `AI-Vendor:`, `AI-Model:`) and native git notes across two fixed namespaces: `refs/notes/commits` (developer notes) and `refs/notes/ai` (AI traces).
* **Git Access:** Git is started only by the `AAPP::Git` family: one runner (fork, pipes, non-blocking stdin), every sub returning `($rc, $value)`. The only kit bash is the four hook wrappers (no git) and `templates/blast-radius-guard.sh`.

---
````
<!-- aapp-base: 0e4e276623f91cb62537c6fcae416df1b623b665a5450270be0c24eadb27611f -->
````markdown
## 📂 3. Global Structural Mapping
```text
├── aapp                   # Primary Perl CLI executable & verb dispatcher
├── lib/                   # Operational Perl modules, registries & contracts
│   ├── verbs.tsv          # Canonical CLI manifest; 5th column links daily verbs to their contracts
│   ├── plugins.tsv        # Canonical kit-reserved action plugin registry
│   ├── plugin_do.tsv      # Whitelist of aapp commands allowed in plugin `do` lists
│   ├── docs/verbs/        # Per-verb behaviour contracts: ingress, failure modes, effects, tests (P-34)
│   ├── docs/core/         # Per-module core behaviour contracts: `## Tests` (P-113)
│   └── AAPP/              # Core Perl 5.26+ runtime & verb modules (hooks load them from the installed kit; never copied)
│       ├── Constants.pm   # Every default, return numbers & their exit codes
│       ├── Util.pm        # Central reused helpers (plan_number, plan_sort); one implementation each
│       ├── Logger.pm      # The one agent output line, structured event emitter (`log_event`) & log file (`aapp.logFile`, no emoji)
│       ├── Runner.pm      # CLI entry, signals, crash handling, exit codes
│       ├── Config.pm      # Multi-level INI (`main.conf`) & single-pass git config reader, plan status registry (`aapp.planState.*`)
│       ├── Paths.pm       # Single-pass repository/worktree path resolver, kit locator (kit_dir), globs, OS & named locks
│       ├── Git.pm         # The one git runner (fork, pipes, non-blocking stdin), caches & repository paths
│       ├── Git/           # One module per git action: Config, Refs, History, Index, Tree, Worktree, Remote
│       ├── Text.pm        # Decorative-only emoji normalizer, UTF-8 char length, wrap & cut
│       ├── JSON.pm        # Deterministic ordered JSON builder, pretty-printer, envelope & reader
│       ├── Output.pm      # Shared terminal & JSON record renderers
│       ├── State.pm       # Single-pass workspace state model (buffers, plans, claims, ledgers, note store)
│       ├── CommitEngine.pm# Unified .plans worktree commit engine (plans_commit)
│       ├── Health.pm      # 8-pair mechanical planning health validator
│       ├── Pickup.pm      # 4-field entry parser, safe path resolver, relative age & dynamic categories
│       ├── Governance.pm  # Pluggable external lifecycle governance protocol (`aapp.governance*`, HITL/strict/lax/autonomous)
│       ├── HookDispatcher.pm # Lifecycle hook & action plugin dispatcher (SHA-256 + watchdog)
│       ├── Attribution.pm # AI identity resolution, trailer decorator & staged note writer
│       ├── Adoption.pm    # Adoption checklist rules catalogue, sync engine & open-task counter
│       ├── GroupDocs.pm   # Group plan ARCHITECTURE.md / CODEMAP.md section stamper & applier
│       ├── Issue.pm       # Issue domain helpers, provider exchange, outbox & fix-worktree engine
│       ├── Plan.pm        # Plan lifecycle, worktree (_wt_*), squash (_sq_*) & integration (_ig_*)
│       ├── Rebase.pm      # Named stash set-aside/put-back (refs/aapp/stash/<id>) & rebase onto a parent
│       ├── Sync.pm        # Kit worktree push, pull & sync (core git or the on-sync handler)
│       ├── Hook.pm        # Lifecycle events catalog, hook registry & plugin audit, hook-test, hook-hash
│       ├── Pause.pm       # Emergency brake: snapshot, work set aside through Rebase, status & resume
│       ├── TestRepo.pm    # Single prepared mock repository builder (setup_shared_repo, pools L, S, C, G, I, D)
│       ├── Tests.pm       # Test engine (`aapp test`): shared repo (`setup_shared_repo`), log-event slicing, fixture copies, watchdog, parallel workers, recap
│       ├── Hooks/         # Hook implementation modules (PreCommit, CommitMsg, PostCommit, PostRewrite, WriteGuard, PreCommitDevelop)
│       └── Runner/        # Universal CLI command hierarchy (single-parameter dispatch; top-level verbs & nouns Plan/, Issue/, Pickup/, Review/)
├── templates/             # Version-controlled hook entrypoints and starter blueprints
│   ├── pre-commit, commit-msg, post-commit, post-rewrite # Hook wrappers git runs: find their AAPP hook beside them, run no git
│   ├── blast-radius-guard.sh # Layer 1 PreToolUse write-guard Perl entrypoint
│   ├── aapp-pre-commit    # Layer 2 Authoritative pre-commit Perl entrypoint
│   ├── aapp-pre-commit-develop # Develop-only contract correspondence hook entrypoint
│   ├── aapp-commit-msg    # Commit-msg conciseness & trailer validator Perl entrypoint
│   ├── aapp-post-commit   # Post-commit Option C staged note attacher Perl entrypoint
│   ├── aapp-post-rewrite  # Post-rewrite commit SHA mapper Perl entrypoint
│   ├── plan-template.md   # ADR-style blueprint template
│   ├── group-template.md  # Group plan blueprint template (with its Amendments Ledger)
│   ├── adoption.md        # Starter adoption checklist template (P-63)
│   ├── issues.md          # Active flat defect table template
│   ├── issues_road_map.md # Work queue template (plan blockers, queued issues)
│   ├── done-issues-archive.md # Relocated defect archive template
│   ├── 000-archive-ledger.md  # Master architectural archive ledger template
│   └── skills/            # Universal AAPP lifecycle skills
├── t/                     # Perl test files run by `AAPP::Tests` (`aapp test`, or `prove -l t/`); not installed
│   ├── core/              # `<name>.t`: the tests of `lib/docs/core/<name>.md`
│   └── verb/              # `<verb>.t`: the tests of `lib/docs/verbs/<verb>.md`
├── scripts/               # Migration and maintenance utilities
│   ├── scrub-attribution.sh # Attribution migration & SHA repair utility
│   └── kit-on-release.sh  # Kit self-release on-release action delegate hook (P-59)
├── .plans/                # Isolated planning worktree (mounted on branch 'plans')
├── .agents/               # Behavioral rules & codemap worktree (branch 'agents')
├── .claude/               # Gitignored Claude Code bridge (relative symlinks)
├── .githooks/             # Blast radius enforcement worktree (branch 'githooks')
├── CHANGELOG.md           # Public release notes & keep-a-changelog ledger
├── README.md              # Project overview & quick start guide
├── MANUAL.md              # Comprehensive manual & technical reference
├── CHEATSHEET.md          # 1-page cheatsheet for human & agent reference
└── ARCHITECTURE.md        # System architecture overview & invariants
```

---
````
<!-- aapp-base: e50b2e8beb951919efe5fa748d7bb7f0d4fd87d46a07aef4457344de8d48be9b -->
````markdown
#### Shared Hook Library & Parser Boundaries (P-37)
`AAPP::Doc::Plan` (over `AAPP::Doc`) is the single owner of plan text: it reads, writes and edits every plan, finds headings and sub-blocks by name whatever their number, and renders and parses each plan line kind once; no module holds a hand-written plan regex, and `AAPP::State`'s plan accessors and `AAPP::Plan`'s writers go through it. `lib/AAPP/` (`AAPP::State`, `AAPP::Paths`, `AAPP::Text`, `AAPP::Config`) owns plan and group progress, glob matching (`glob_to_regex`, `match_pattern_list`), decorative-only emoji normalization (`AAPP::Text`), and platform detection (`aapp_os`). `lib/AAPP/` is the only copy: hook entrypoints in `.githooks/` load `AAPP::*` from the installed kit (`$AAPP_LIB` when an `aapp` verb runs the hook, else `AAPP::Paths::kit_dir()`'s `lib/`); `aapp init` copies no Perl modules. A hook that cannot load them refuses (the write guard exits 2). Every parser normalizes headings, statuses, and table cells by stripping leading non-ASCII symbols/emojis and whitespace (`^(?:(?=[^\x00-\x7F])[\p{S}\p{Me}\x{2139}]|[\x{200D}\x{FE0E}\x{FE0F}\s])+`), so emojis are decorative only. Parser boundaries: target and Out of Bounds headings count only inside `## 4.`, match by normalized name (`Target Files`, `Required Test Files` grant writes; `Out of Bounds` vetoes), any other heading ends the region, fenced blocks and `>` lines are never parsed.
````
<!-- aapp-base: d8825859e59331c696e8fa0957df341ead7661ab78e9102254b57c6ac68c5654 -->
````markdown
#### Test Harness Sandbox Confinement
All tests are files in `t/` (`t/core/<name>.t`, `t/verb/<verb>.t`, each a package of `test_*` subs named after its contract) run by the test engine `lib/AAPP/Tests.pm` (`AAPP::Tests`, a core module), which confines every test to a disposable sandbox under the system's temporary directory (an installed kit ships no tests). Once per test run, `setup_shared_repo($sandbox)` delegates to `AAPP::TestRepo::setup_shared_repo($sandbox)` (`lib/AAPP/TestRepo.pm`) to build a single pre-seeded repository at `$sandbox/repo` (`$self->{shared_repo}`) with disjoint mock source files (`src/l01.py`..`src/d16.py` and `src/k01.py`..`src/k12.py`), pre-seeded plans (`P-1`..`P-35`, `P-1L`, `P-2L`, `P-290`, `P-50`..`P-62`) across Pools L, S, C, G, I, D, K, and issues (`#1`..`#8`, `aapp.issueId = 9`), bare remotes (`$sandbox/origin.git`, `comp-non-aapp`, `comp-aapp`), plus `aapp.logFile` set to `.git/aapp.log` (`.plans/pickup/perl-port-single-repo-schema.md`, `D8`). Verb and scenario tests call `AAPP::*` and `AAPP::Runner::*` functions in-process via `lib_call` (forking the test for fresh caches with zero `perl` interpreter startup), slice `.git/aapp.log` by byte offset before and after each call into `$res->{events}` and `$res->{log_lines}`, and assert behavior via `event_or_die`, `no_event_or_die`, and `log_match_or_die` (`.plans/pickup/perl-port-logging-events-spec.md`), alongside 2 thin CLI smoke tests per verb (`run_aapp`). When a file uses a dedicated fixture copy (`copy_fixture`), all 6 worktree pointer locations are rewritten in-process in Perl; `prove -l t/` runs any file alone with a TAP plan (`setup_shared_repo` initializes `$sandbox/repo` on demand). Each test executes in its own process group under a `60 s` watchdog (killing `-PGID` on timeout; an interrupt stops each worker's group with TERM, a grace period, then KILL) with developer identity inherited and GPG signing disabled (`gpgsign false`). Test order and descriptions come from `lib/docs/verbs/<verb>.md` and `lib/docs/core/<name>.md` (`## Tests`), verified bidirectionally, and failed `not ok` lines are repeated after the summary banner. The engine's defaults are `TEST_*` in `AAPP::Constants`.
````
<!-- aapp-base: 9e0118d0205066c56e8c84707dd0387f8cc2323bf5e36c856148860f47578181 -->
````markdown
## Output: Records, Terminal, JSON (P-91)

`aapp status` and `aapp issue list` collect what they show into records first: structured records holding raw values (slugs, ids, dates, full text). Two renderers in `AAPP::Output` and `AAPP::JSON` print the records and compute nothing, so the outputs cannot disagree.

* **Terminal.** Every line within `aapp.statusOutputWidth` characters (default 85). An item's long text wraps with a hanging indent (`AAPP::Text::out_wrap`); an issue's facts stand on a line of their own, the symptom below it. The briefing cuts long text (`aapp.statusTextMax`, `AAPP::Text::out_cut`) and caps long lists (`aapp.statusItemsMax`); `issue list` never cuts. The full text stays in its file.
* **JSON.** A bare `json` token prints one JSON object on stdout and nothing else: the document, or, when the run fails, an error document (`error.code`, `message`, `aapp_config`, P-100), the exit code saying which. A JSON run never waits for input; whatever it says on the way is in its `notices`, grouped as `warning` and `info`. Its fields are a contract, versioned and documented in `docs/reference/08-output-json.md`; adding a field keeps the version, renaming or removing one raises it. Text is verbatim (inline Markdown as written), absent values are `null`, enums are lowercase slugs.

`AAPP::JSON` is the kit's single JSON builder, 2-space pretty-printer, and reader (taking ordered `@_` key-value pairs so keys always appear in the order documented in `08-output-json.md`, without `JSON::PP` or `python3`).
````
````markdown
#### Verb Behaviour Contracts (P-34)
Each daily verb's behaviour is specified once, at `lib/docs/verbs/<verb>.md` (Ingress, Preconditions, Failure modes, Effects, Exit, Tests), and `lib/verbs.tsv` links it in a fifth `contract` column so agents reach the contract in the same read as the registry. The contract is the source of truth; tests in `t/verb/<verb>.t` are derived from it, failure modes first, and current code that violates a line is marked `⚠️ Divergence` in the contract rather than described as intended. Correspondence is bidirectional and fail-closed (`t/core/verb_contracts.t`): every daily row names an existing contract, every contract has exactly one row, every declared test exists. `aapp develop` seeds `.githooks/aapp-pre-commit-develop` (`AAPP::Hooks::PreCommitDevelop`) to run that check on commits touching the registry, contracts, core tests or verb suites; `aapp init` never seeds it. `aapp help` stays user-facing and never renders contracts.
````

### .agents/CODEMAP.md
<!-- aapp-base: 0afb347550e05020da2659c286a8a2bc52d4d4ca4bec83706f142fb9e449e011 -->
````markdown
## 🏗️ 1. Core Executables & CLI Switchboard

### 🚀 Primary Dispatcher (`aapp`)
* **Purpose:** Single source of truth for Perl 5.26+ CLI entrypoint, base resolution, and command routing.
* **Key Functions:**
  * `find_kit()` -> The kit to run: the folder `aapp` was started from (`local`), else the installed kit (`installed`), else the folder of its real path.
  * `known_topic($base, $cmd)`, `runner_module($base, $cmd)`, `run_plugin($cmd, @args)` -> `<verb> help` answered by `aapp help`; a command with its `lib/AAPP/Runner/<Name>.pm`; else an action plugin in `.agents/skills/<cmd>/` (samples refused), else the catalog.
  * `kit_version()` -> The `AAPP_VERSION="…"` line below `__DATA__`, the line the release hook stamps; `AAPP::Runner::Version` prints it.
* **Responsibilities:** Resolves runtime environment (`AAPP_RUNTIME=installed|local`, `AAPP_BASE`), enforces plugin re-entrancy guards (`AAPP_PLUGIN_STEP`), asserts front-door Git repository membership via `AAPP::Git`, maps the short forms through `AAPP::Runner::Plan::short_form`, and dispatches verbs in-process to `AAPP::Runner`.
* **Anti-Wrapper Warning:** Never write wrapper shell scripts around `aapp` commands; invoke `aapp` directly.

---
````
<!-- aapp-base: aeb41292a570d5e5073203a14d0c577c7f13772aaa984f1b8b12e12164bbcb08 -->
````markdown
## ⚙️ 2. Operational Modules & Command Libraries (`lib/`)

### 🧱 Core State, Config, Paths, Text & JSON (`lib/AAPP/`)
* **`lib/AAPP/Constants.pm`:** Every default the modules use (widths, limits, waits, retries, remote, branches, modes, kit and state folder names, JSON format version) and the declared return numbers with their exit codes; no module hard-codes a default.
* **`lib/AAPP/Util.pm`:** Central reused helpers, one implementation each: `plan_number`, `plan_sort` (plans by number, not as text).
* **`lib/AAPP/Logger.pm` & `lib/AAPP/Runner.pm`:** The one agent output line (`print_msg`, `[ TAG ] text`), structured event emitter (`log_event($command, $event, \%data)`), and optional log file (`aapp.logFile`, UTF-8, no emoji); the CLI entry with signal handling, crash reporting, universal single-parameter layered dispatch (`run`), and exit codes from return numbers.
* **`lib/AAPP/Config.pm`:** Multi-level INI (`main.conf`, `System > User > Repo` inverted precedence with upper-level allowlist) over `AAPP::Git::Config`'s one `git config --list -z`, plus Plan Status Registry (`aapp.planState.*`, matching by canonical name after `AAPP::Text` emoji stripping). No module runs `git config --get`: git's own layer (`git_get`, `git_get_all`), writes that keep the cache current (`set`, `add`, `unset`), the remotes (`remotes`, `remote_url` with `insteadOf`), and `override` for a test's settings in memory (P-155).
* **`lib/AAPP/Paths.pm`:** Single-pass repository and worktree path resolver (through `AAPP::Git::repo_paths`; it starts no git of its own), the one kit locator (`kit_dir`, OS-aware), glob matcher (`glob_to_regex`, `match_pattern_list`), platform detector (`aapp_os`), and named lock engine (`lock_acquire`, `lock_release`, `lock_held`). Paths derived without git (P-155): `git_dir_of` (a worktree's `.git` entry), `buffer_path`, `exclude_path`, `current_branch` and `branch_of` (the `HEAD` file).
* **`lib/AAPP/Git.pm` & `lib/AAPP/Git/*.pm`:** The only code that starts git (P-160). `AAPP::Git`: the runner `run_git` (fork, pipes, stdin written without blocking), the caches, `last_error`, the repository paths (`toplevel`, `git_dir`, `common_dir`, `git_path`), `init_repo`. One module per action: `Config` (the one list, `config_get` with `fresh`, set/unset), `Refs` (revs, branches, `refs_present`, tags), `History` (log, trailers, `show_many`, `missing_commits`, notes), `Index` (`status` records, staged/changed paths, `is_ignored`, `commit`), `Tree` (stash by id, merge, squash, rebase, reset), `Worktree` (work worktrees apart from kit mounts: `mount_orphan`, `worktree_remove` refuses a mount), `Remote` (fetch, pull, push, clone). Every sub returns `($rc, $value)`, `$value` always defined, and dies outside list context. Contract `lib/docs/core/git.md`, tests `t/core/git/*.t`.
* **`lib/AAPP/Text.pm`:** Decorative-only emoji normalizer (`strip_leading_emoji`), UTF-8 character counter (`aapp_char_len`), line wrapper (`out_wrap`), truncator (`out_cut`), and pickup line splitter (`pickup_entry_split`).
* **`lib/AAPP/JSON.pm`:** Zero-dependency ordered JSON builder (`json_obj`, `json_list`, `json_str`, `json_strn`, `json_num`, `json_numn`, `json_bool`), 2-space pretty-printer, envelope/notices/error document builders (`docs/reference/08-output-json.md`), and JSON reader for hook/plugin payloads, `.claude/settings.json`, and pause snapshots.
* **`lib/AAPP/Output.pm`:** Shared terminal and JSON record renderers (`issue_render_terminal`, `issue_render_json`, `out_width`).
* **`lib/AAPP/Doc.pm`:** A document as items over lines (`doc_read`, `from_text`); the forms `insert`, `replace`, `remove`, `append`; `move`; `save` writes atomically and, for a file under `plans_root()`, records its hash under `.plans/pickup/doc-hashes/`; `write_check_report` names plans written outside the module (`examples/hooks/doc-write-check.sample`). Contract `lib/docs/core/doc.md`.
* **`lib/AAPP/Doc/Plan.pm`:** The plan kind over `AAPP::Doc` (`plan_read`): the kind from the title (plan, group plan, issue fix, amendment), head-block fields by definition (`field`, `set_field`), headings and sub-blocks by name (`section`, `sub_block`, `add_section`, `remove_section`, `sub_append`), the custom block last, `order_check`, `change_log_add`, and one renderer and parser per plan line kind (target, request, decision, deviation, finding, fix, blocked-on, owner record, commits). Contract `lib/docs/core/doc_plan.md`.
* **`lib/AAPP/State.pm`:** Single-pass workspace state loader reading `aapp_active_plan`, held plans across worktrees, `.plans/current/*.md` blueprints (headers, Status slugs, §3 required tests, §4 Target Files / Required Test Files / Out of Bounds), cross-plan/cross-ledger file claims (`claims_for_path`), and the issue/archive/roadmap/offline ledgers (`ISSUES.md`, `done/000-issues-archive.md`, `issues_road_map.md`, `.offline/`) plus the external issue text store (`~/.local/state/aapp/<key>/issues-data.md`); plan text is read through `AAPP::Doc::Plan`. Branch policy over `AAPP::Git::Refs` and `AAPP::Git::Worktree`: `branch_ref` (local, else a remote's) and `dev_branch`.
* **`lib/AAPP/CommitEngine.pm`:** Authoritative `.plans` worktree commit engine (`plans_commit`), enforcing explicit pathspecs, lock retry, and attribution decoration.
* **`lib/AAPP/Rebase.pm`:** The one place that sets work aside and rebases a worktree, through `AAPP::Git::Tree` (`set_aside`, `put_back`, `rebase_onto`, `in_progress`): work set aside as stash `aapp-rebase-<id>-<UTC stamp>` under the named lock `stash`, pinned by `refs/aapp/stash/<id>` and put back by its commit id; a conflicting put-back keeps the markers and adds `refs/aapp/applied/<id>`; a rebase that stops is aborted. Knows nothing of plans or issues.
* **`lib/AAPP/Sync.pm`:** Kit worktree transport for `push`, `pull` and `sync`: remote, worktrees and strategy (`aapp.remote`, `aapp.syncWorktrees`, `aapp.syncStrategy`, `aapp.pullStrategy`), the `pre-sync` gate, core git or the `on-sync` handler, the notes refs through `AAPP::Runner::Note`, the `sync.sync` event and `post-sync`.
* **`lib/AAPP/Hook.pm`:** The lifecycle events catalog (one list), the hooks registry and `aapp.hook.*` audit with each handler's SHA state, the kit's and the project's plugins (`lib/plugins.tsv`), `hook-test` and `hook-hash`.
* **`lib/AAPP/Pause.pm`:** The emergency brake: the in-flight guard, each worktree's work set aside through `AAPP::Rebase` (`pause-<branch>`), the snapshot `<git-common-dir>/aapp_paused` through `AAPP::JSON`, `.plans/PAUSED.md`, `status`, and `resume` with drift, put-back and planning health.
* **`lib/AAPP/MiniPlan.pm`:** Mini plans (issue fixes, `land now` amendments): names per kind and key (`fix-<n>`, `amend-<owner>-R<n>`), one matcher (`is_mini`), worktree, one-commit landing under the integration lock; several open at once.
* **`lib/AAPP/Health.pm`:** 8-pair mechanical integrity engine (`Pairs 1–8`, `check_fix_cells`, `check_issues_table_shape`, `check_ledger_issues`, `check_pickup_entries`).
* **`lib/AAPP/Pickup.pm`:** 4-field line parser, relative age calculator, path traversal guard (`.plans/pickup/`), and dynamic category scanner (`sort/<category>/`).
* **`lib/AAPP/Governance.pm`:** Pluggable external lifecycle governance protocol (`check_gate`, `aapp.governance` modes `hitl | strict | lax | autonomous`, `aapp.governanceHandler` JSON over stdio).
* **`lib/AAPP/TestRepo.pm`:** Single prepared repository builder (`AAPP::TestRepo`): provisions `$sandbox/repo`, `$sandbox/origin.git`, `$sandbox/comp-non-aapp`, `$sandbox/comp-aapp`, 7 disjoint source pools (L, S, C, G, I, D, K) and Shared Docs, mock files `src/l01.py`..`src/d16.py` and `src/k01.py`..`src/k12.py`, pre-seeded plans (`P-1`..`P-35`, `P-1L`, `P-2L`, `P-290`, `P-50`..`P-62`), and issues (`#1`..`#8`, `aapp.issueId = 9`) per the single-repo schema (`D8`).
* **`lib/AAPP/Tests.pm`:** The test engine (`AAPP::Tests`): runs `t/core/*.t` and `t/verb/*.t` in contract order (`load_tests`, `select_tests`, `run_tests`, `run_file` for `prove`), one sandboxed kit and one shared pre-seeded repository per run (`make_sandbox`, delegating repository provisioning to `AAPP::TestRepo::setup_shared_repo`), `.git/aapp.log` byte-offset event slicing (`event_or_die`, `no_event_or_die`, `log_match_or_die`), 6-pointer fixture copies (`copy_fixture`), `hookless` / `commit_with_hooks` / `perl_call`, plan fixtures through `AAPP::Doc::Plan` (`plan_fixture`, `plan_write`, `plan_hand_edit`, `plan_change`, `plan_set`, `plan_value`, `plan_entries`), process-group watchdog (`run_isolated`, `stop_live`), and assertion helpers (`run_cmd`, `run_aapp`, `ok_cmd`, `fail_cmd`, `eq_or_die`, `match_or_die`, `true_or_die`, `file_exists_or_die`, `skip`, `lib_call`, `in_dir`, `init_repo`, `init_project`).
* **`lib/AAPP/Adoption.pm`:** Repository adoption rules catalogue, checklist sync engine (`sync_adoption_checklist`), and open-task counter (`adoption_open_count`) for `.plans/adoption.md`.
* **`lib/AAPP/GroupDocs.pm`:** Group plan `## Architecture & Codemap` section stamper (`group_docs_stamp`) and applier (`group_docs_apply`).
* **`lib/AAPP/HookDispatcher.pm` & `lib/AAPP/Attribution.pm`:** Lifecycle hook and action plugin dispatcher (`Digest::SHA` verification of `.agents/skills/aapp-hooks/registry.tsv`, process-group watchdog timeout, `AAPP_PLUGIN_LIST` / `AAPP_PLUGIN_DO` handling) and AI attribution identity/trailer/note layer.

### 🎯 Plan Lifecycle & Integration Engine (`lib/AAPP/Plan.pm`, `lib/AAPP/Runner/Plan.pm`, `lib/AAPP/Runner/Plan/*.pm`)
* **Purpose:** Implements `aapp plan` and all its subcommands (`draft`, `tdd`, `freeze`, `start`, `freeze-start`, `done`, `active`, `status`, `commit`, `rename`, `block`, `unblock`, `closes`, `join`, `leave`, `amend`, `abort`, `conflict-check`, `conflict-free`) over `AAPP::State`, `AAPP::CommitEngine`, and `AAPP::GroupDocs`; `AAPP::Plan`'s writers (`write_plan_field`, `set_status`, `set_member`, `target_line_add`, `request_set_state`) edit plans through `AAPP::Doc::Plan`.
* **Worktrees, Squash & Integration:** Includes `_wt_start` (plan worktree provisioning `.workspace/P<num>` and relative kit symlinks), `_sq_*` (squash on the plan branch before archive under `aapp.integrate = squash` or `plan_made_for_issue`), and `_ig_*` (parent lock `integrate/<parent>`, `aapp.autoRebase`, headless CAS fast-forward, and `_wt_quarantine` cleanup).

### 🐛 Issue & Offline Lane (`lib/AAPP/Issue.pm`, `lib/AAPP/Runner/Issue.pm`, `lib/AAPP/Runner/Issue/*.pm`, `lib/AAPP/Runner/Offline.pm`)
* **Purpose:** Implements `aapp issue` (`log`, `hotfix`, `fix`, `fix ... abort`, `queue`, `close`, `abort`, `list`, `list note <num>`, `commit`, `branch`, `note`) and `aapp offline` (`mount`, `unmount`, `on`, `off`, `status`, `sync`), including `issue_provider` plugin exchange (`aapp-issue-tracker`, `aapp-issue-note-filter`, `aapp-issue-branch`), `.workspace/fix-<num>` worktrees, mini-plans (`current/fix-<num>.md`), and single-commit fix landing (`_issue_land_fix`); the fix landing rebases with `AAPP::Rebase::rebase_onto`, and a single-checkout `hotfix` sets work aside as `hotfix-<n>` that `close` puts back.

### 📊 Read-Only, Review, Pickup, Commit, Note, AI, Setup & Release Modules (`lib/AAPP/Runner/*.pm`)
* **`AAPP::Runner::Status`, `AAPP::Runner::Help`, `AAPP::Runner::Review`, `AAPP::Runner::Pickup`:** 4-pillar recovery briefing (`aapp status [short | json]`), contract-backed help (`aapp help [<verb> [full]]`), review noun with RFC/findings/fixes (`aapp review ...`), and pickup noun (`aapp pickup [list | add | edit | delete | categories | draft | commit]`).
* **`AAPP::Runner::Commit`, `AAPP::Runner::Note`, `AAPP::Runner::Ai`:** Plan-bound code commit helper (`commit`, `amend`, `adopt`, `land`, distinguished from `plan commit`), Git notes manager (`note [status | stage | push | pull]`), and AI attribution switchboard (`ai [status | none | lax | strict | notes | credits]`).
* **`AAPP::Runner::Init`, `Install`, `Upgrade`, `Uninstall`, `Develop`:** Workspace initializer (merging `.claude/settings.json` via `AAPP::JSON`; it copies no Perl modules or shell libraries into `.githooks/`), global installer (no tests in the installed kit), upgrade from the upstream clone, uninstaller, and live develop links.
* **`AAPP::Runner::Push`, `Pull`, `Sync`, `Release`, `Companion`, `Test`:** Worktree transport over `AAPP::Sync`, milestone release engine (`release`), companion repo manager (`companion`), and test runner (`test`: runs `lib/AAPP/Tests.pm` over `t/` in parallel with `strict`/`quiet`/`bail`/`list`/`jobs` selection; P-125).
* **`AAPP::Runner::Hooks`, `HookStatus`, `Plugins`, `PluginStatus`, `HookTest`, `HookRun`, `HookHash`, `Pause` (`Pause::Status`, `Pause::Resume`):** Thin runners over `AAPP::Hook` and `AAPP::Pause`; `pause` is a noun whose words `status` and `resume` take no arguments.

---
````
<!-- aapp-base: bc86aef5ebc8c050ca5ab5370b6dd601b5f6e26041fc222c60abda18f0c6715a -->
````markdown
## 🔒 3. Enforcement Engines & Hook Templates (`templates/`)

### 🪝 Hook Wrappers (`templates/pre-commit`, `commit-msg`, `post-commit`, `post-rewrite`)
* **Purpose:** What git runs. Each finds its AAPP hook beside it (`.githooks`), else in the main checkout's `.githooks` (a wrapper in `.git/hooks`), else in `./.githooks`, worked out in the shell with no process and no git, then runs it; the hook asks `AAPP::Git` itself. `pre-commit` also runs the develop engine when seeded, then the project's own checks below its marked line.

### 🛡️ Layer 1 Write-Time Interceptor (`templates/blast-radius-guard.sh`, `lib/AAPP/Hooks/WriteGuard.pm`)
* **Purpose:** PreToolUse hook intercepting file-writing tools (`Write`, `Edit`, `MultiEdit`, `NotebookEdit`) in Perl via `AAPP::State` and `AAPP::JSON` before disk touches (Sections 1–5: canonicalization, self-protection, external hard-deny/allowlist, G1 companion delegation, circuit breaker, workspace invariants, and active/held plan Target Files).

### 🛑 Layer 2 Commit-Time Gate (`templates/aapp-pre-commit`, `lib/AAPP/Hooks/PreCommit.pm`)
* **Purpose:** Authoritative git pre-commit gate evaluating staged changes in a single pass over `AAPP::State` (circuit breaker, blast radius, frozen §2/§4/group-section design lock, `CHANGELOG.md` rule, roadmap auto-prune, `ISSUES.md` relocation invariant, portability check, and atomic commit mode).
* **Develop Gate (`templates/aapp-pre-commit-develop`, `lib/AAPP/Hooks/PreCommitDevelop.pm`):** Seeded by `aapp develop` to verify bidirectional correspondence between `lib/verbs.tsv`, `lib/docs/verbs/*.md`, `lib/docs/core/*.md`, and `t/{verb,core}/*.t`.

### ✍️ Commit Message, Post-Commit & Post-Rewrite Hooks (`lib/AAPP/Hooks/CommitMsg.pm`, `PostCommit.pm`, `PostRewrite.pm`)
* `templates/aapp-commit-msg`: Enforces subject/line/body conciseness limits and validates `AI-*` semantic trailers via `AAPP::Attribution`.
* `templates/aapp-post-commit`: Attaches staged notes (`aapp_pending_note.<sha256>`) to `refs/notes/commits` and `refs/notes/ai`.
* `templates/aapp-post-rewrite`: Updates the bound plan's `* **Commits:**` SHAs after `git rebase` or `git commit --amend` and commits via `AAPP::CommitEngine::plans_commit`.

---
````
````markdown
### 📜 Verb Behaviour Contracts (`lib/docs/verbs/`)
* **Purpose:** Canonical owner of each daily verb's behaviour: ingress, preconditions, failure modes, effects, exit and derived tests (P-34). Resolve a verb's contract through the fifth column of `lib/verbs.tsv`.
* **Tests:** `t/verb/<verb>.t` and `t/verb/<verb>/*.t` (run with `aapp test verb <verb>`); correspondence in `t/core/verb_contracts.t`, both ways: every test a contract names exists, and every test a verb suite reports is named by its verb's contract, so a test whose behaviour left the contract fails (P-81).
* **Develop hook:** `templates/aapp-pre-commit-develop` (`AAPP::Hooks::PreCommitDevelop`), seeded into `.githooks/` by `aapp develop` only; removed by `aapp uninstall` inside the repository.
* **Anti-Wrapper Warning:** Never describe verb behaviour in skill prose that disagrees with the contract. Change the contract first, then the code and its verb suite. Mark current code that violates a contract line as `⚠️ Divergence`, not as intended behaviour.

````
````markdown
### 🧪 Unified Test Runner Orchestrator (`lib/AAPP/Runner/Test.pm`)
* **Purpose:** Single entrypoint for automated test discovery, selective filtering, process-group isolation, execution timing, and assertion metric aggregation across all kit components (`AAPP::Tests`).
* **Key Behaviors:**
  * Zero double-dash invariant: bare positional tokens (`list`, `strict`, `quiet`, `bail`, `jobs <n>`).
  * Parallel scheduling (P-67): up to N suites at once, N from `jobs <n>` or `aapp.testWorkers` / `aapp.testMode`, else CPU count rounded down to a multiple of 4; each suite's output captured and flushed in one write when it finishes; summary rows in selection order; signal handlers stop running workers and remove temporary sandboxes on exit or interrupt.
  * Suite parts (P-68): `t/verb/<verb>/<part>.t` and `t/verb/<verb>.<part>.t` belong to `<verb>`; `verb <verb>` runs them with `<verb>.t` (plus `t/core/*.t`), each scheduled as its own suite.
  * Fail-closed sandbox propagation (`AAPP_TEST_SANDBOX_STRICT=1`).
  * Kit suites only: suites come from `$AAPP_BASE/t` (the kit clone or installed copy) and run from the kit's root; a kit without `t/` fails closed.
* **Anti-Wrapper Warning:** Never bypass process-group sandboxing or alter suite exit codes.
````

---

## 💥 4. Blast Radius & System Boundaries

### 📂 Target Files (Modifications & Additions)
- [ ] `ARCHITECTURE.md` -> Sections from `## Architecture & Codemap`, applied at the group's `done`.
- [ ] `.agents/CODEMAP.md` -> Sections from `## Architecture & Codemap`, applied after the merge.

### 🛑 Out of Bounds (Do Not Touch)

---

## ❓ 5. Open Questions (Optional / Gate)
*(None — design is fully specified in `.plans/pickup/perl-port-rfc.md`)*

---

## 📋 Amendments Ledger

### Scope Requests
- **R1** 2026-10-20 · P-115 · `lib/AAPP/Logger.pm` · Logger opens the log file with :encoding(UTF-8) (use utf8 port-wide) — closed · landed `41e579d`
- **R2** 2026-10-20 · P-115 · `lib/AAPP/Logger.pm` · Logger writes no emoji to the log file (symbols stripped, terminal unchanged) — closed · landed `e0aeb86`
- **R3** 2026-10-20 · P-115 · `tests/write-guard_test.sh` · write-guard fixture copies lib/AAPP into .githooks/AAPP; the no-python3 deny test keeps perl and git on PATH — closed · landed `373da77`
- **R4** 2026-10-20 · P-115 · `tests/pre-commit_test.sh` · pre-commit fixtures that copy the hook libraries also copy lib/AAPP into the hook folder (pause reason via AAPP::JSON) — closed · landed `373da77`
- **R5** 2026-10-21 · P-115 · `lib/AAPP/Util.pm` · AAPP::Util: the central module for reused helpers; first plan_number and plan_sort (plans sorted by number, one implementation) — closed · landed `373da77`
- **R6** 2026-10-21 · P-115 · § ⚙️ 2. Operational Modules & Command Libraries (`lib/`) · List AAPP::Util (central reused helpers) in the codemap's core modules and in the structural map — applied
- **R7** 2026-10-21 · P-115 · § 📂 3. Global Structural Mapping · Add lib/AAPP/Util.pm to the structural map's AAPP/ listing — applied
- **R8** 2026-10-21 · P-115 · `lib/docs/core/write-guard.md` · Contract drops test_deny_payload_without_python (the python fallback it tested is gone) — closed · landed `373da77`
- **R9** 2026-10-21 · P-115 · § Shared Hook Library & Parser Boundaries (P-37) · Hooks load AAPP::* from the installed kit ($AAPP_LIB, else the install location); init copies nothing into .githooks/ — applied
- **R10** 2026-10-21 · P-115 · § 📂 3. Global Structural Mapping · Structural map: lib/AAPP/ is loaded from the installed kit, not copied; .githooks/ holds no AAPP/ — applied
- **R11** 2026-10-21 · P-115 · § ⚙️ 2. Operational Modules & Command Libraries (`lib/`) · Codemap: init merges settings via AAPP::JSON and copies no Perl modules into .githooks/ — applied
- **R12** 2026-10-21 · P-115 · `lib/AAPP/Constants.pm` · Constants declares every default the Perl modules use (widths, title/subject limits, lock waits, plans-commit retries, remote, dev branches, modes, integrate target, kit dir name, data/state home, JSON format version) — closed · landed `373da77`
- **R13** 2026-10-21 · P-115 · `lib/AAPP/Runner.pm` · Runner loads a verb module with a block eval: require on AAPP/Cmd/<Verb>.pm, no string eval — closed · landed `6649edb`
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
- **R145** 2026-11-11 · P-121 · `lib/docs/verbs/pause.md` · pause, resume and unpause verb contract, written before the port (P-121 Task 0.1) — closed · landed `c8963ae`
- **R146** 2026-11-11 · P-121 · `t/verb/pause.t` · pause, resume and unpause tests, green against bash before the port (P-121 Task 0.1) — closed · landed `c8963ae`
- **R147** 2026-11-11 · P-121 · `lib/docs/core/install.md` · install contract: no tests/ in the installed kit (P-121 Task 0.3) — closed · landed `c8963ae`
- **R148** 2026-11-11 · P-121 · `lib/verbs.tsv` · verbs.tsv names lib/docs/verbs/pause.md for pause and resume (P-121 Task 0.1) · for P-138 — closed · landed `c8963ae`
- **R149** 2026-11-11 · P-121 · `lib/AAPP/Constants.pm` · setup, sync, hook and pause defaults as constants (P-121 Task 0.2) · for P-127 — closed · landed `c8963ae`
- **R150** 2026-11-11 · P-121 · `lib/AAPP/HookDispatcher.pm` · hook timeout default read from AAPP::Constants, one copy (P-121 Task 0.2) · for P-116 — closed · landed `c8963ae`
- **R151** 2026-11-11 · P-121 · `t/core/install.t` · the installed kit holds no tests/ (P-121 Task 0.3) · for P-135 — closed · landed `c8963ae`
- **R152** 2026-11-12 · P-121 · `lib/AAPP/Paths.pm` · install_dir(): the data-home kit folder, split out of kit_dir, which reuses it (P-121 deviation) · for P-115 — closed · landed `c8963ae`
- **R153** 2026-11-12 · P-121 · `lib/AAPP/Constants.pm` · BIN_HOME_DEFAULT .local/bin for install, develop and uninstall (P-121) · for P-127 — closed · landed `c8963ae`
- **R154** 2026-11-12 · P-121 · `lib/AAPP/Constants.pm` · DEFAULT_UPSTREAM_URL for aapp upgrade (P-121) · for P-127 — closed · landed `c8963ae`
- **R155** 2026-11-12 · P-121 · `t/core/install.t` · init copies no .sh library into .githooks; a kit without its hook engine templates fails loudly naming the OS (P-121 §2.1) · for P-135 — closed · landed `c8963ae`
- **R156** 2026-11-12 · P-121 · `lib/docs/core/install.md` · install contract: init copies no .sh library; a kit without its hook engines fails loudly (P-121 §2.1) — closed · landed `c8963ae`
- **R157** 2026-11-12 · P-121 · `lib/AAPP/Constants.pm` · init seed defaults: aiCredits, pullStrategy, planWorktrees, integrateCleanup, quarantineIgnored (P-121) · for P-127 — closed · landed `c8963ae`
- **R158** 2026-11-12 · P-121 · `lib/docs/verbs/pause.md` · pause CLI: aapp pause [shared] [<reason>], aapp pause status, aapp pause resume; the resume and unpause verbs go (P-121) — closed · landed `c8963ae`
- **R159** 2026-11-12 · P-121 · `t/verb/pause.t` · pause CLI: aapp pause [shared] [<reason>], aapp pause status, aapp pause resume; the resume and unpause verbs go (P-121) — closed · landed `c8963ae`
- **R160** 2026-11-12 · P-121 · `lib/docs/core/matrix.md` · pause CLI: aapp pause [shared] [<reason>], aapp pause status, aapp pause resume; the resume and unpause verbs go (P-121) · for P-147 — closed · landed `c8963ae`
- **R161** 2026-11-12 · P-121 · `t/core/matrix.t` · pause CLI: aapp pause [shared] [<reason>], aapp pause status, aapp pause resume; the resume and unpause verbs go (P-121) · for P-147 — closed · landed `c8963ae`
- **R162** 2026-11-12 · P-121 · `lib/cmd_matrix.sh` · pause CLI: aapp pause [shared] [<reason>], aapp pause status, aapp pause resume; the resume and unpause verbs go (P-121) · for P-122 — closed · landed `c8963ae`
- **R163** 2026-11-12 · P-121 · `templates/skills/aapp-pause/SKILL.md` · pause CLI: aapp pause [shared] [<reason>], aapp pause status, aapp pause resume; the resume and unpause verbs go (P-121) — closed · landed `c8963ae`
- **R164** 2026-11-12 · P-121 · `docs/reference/01-lifecycle-state-machine.md` · pause CLI: aapp pause [shared] [<reason>], aapp pause status, aapp pause resume; the resume and unpause verbs go (P-121) — closed · landed `c8963ae`
- **R165** 2026-11-12 · P-121 · `docs/reference/02-cli-commands-and-verbs.md` · pause CLI: aapp pause [shared] [<reason>], aapp pause status, aapp pause resume; the resume and unpause verbs go (P-121) · for P-138 — closed · landed `c8963ae`
- **R166** 2026-11-12 · P-121 · `docs/reference/09-event-telemetry.md` · pause CLI: aapp pause [shared] [<reason>], aapp pause status, aapp pause resume; the resume and unpause verbs go (P-121) · for P-142 — closed · landed `c8963ae`
- **R167** 2026-11-12 · P-121 · `docs/reference/13-planning-health-engine.md` · pause CLI: aapp pause [shared] [<reason>], aapp pause status, aapp pause resume; the resume and unpause verbs go (P-121) — closed · landed `c8963ae`
- **R168** 2026-11-12 · P-121 · `docs/reference/14-agent-skills-and-slash-commands.md` · pause CLI: aapp pause [shared] [<reason>], aapp pause status, aapp pause resume; the resume and unpause verbs go (P-121) · for P-138 — closed · landed `c8963ae`
- **R169** 2026-11-12 · P-121 · `lib/verbs.tsv` · pause CLI: aapp pause [shared] [<reason>], aapp pause status, aapp pause resume; the resume and unpause verbs go (P-121) · for P-138 — closed · landed `c8963ae`
- **R170** 2026-11-12 · P-121 · `lib/docs/verbs/matrix.md` · pause CLI: aapp pause [shared] [<reason>], aapp pause status, aapp pause resume; the resume and unpause verbs go (P-121) · for P-119 — closed · landed `c8963ae`
- **R171** 2026-11-12 · P-121 · `lib/AAPP/Hooks/PreCommit.pm` · pause CLI: aapp pause [shared] [<reason>], aapp pause status, aapp pause resume; the resume and unpause verbs go (P-121) · for P-116 — closed · unused
- **R172** 2026-11-12 · P-121 · `lib/AAPP/Hooks/WriteGuard.pm` · pause CLI: aapp pause [shared] [<reason>], aapp pause status, aapp pause resume; the resume and unpause verbs go (P-121) · for P-116 — closed · landed `c8963ae`
- **R173** 2026-11-12 · P-121 · `lib/AAPP/Runner/Status.pm` · pause CLI: aapp pause [shared] [<reason>], aapp pause status, aapp pause resume; the resume and unpause verbs go (P-121) · for P-118 — closed · landed `c8963ae`
- **R174** 2026-11-12 · P-121 · `CHEATSHEET.md` · pause CLI: aapp pause [shared] [<reason>], aapp pause status, aapp pause resume; the resume and unpause verbs go (P-121) · for P-138 — closed · landed `c8963ae`
- **R175** 2026-11-12 · P-121 · `README.md` · pause CLI: aapp pause [shared] [<reason>], aapp pause status, aapp pause resume; the resume and unpause verbs go (P-121) · for P-137 — closed · landed `c8963ae`
- **R176** 2026-11-12 · P-121 · `templates/AGENTS.md` · pause CLI: aapp pause [shared] [<reason>], aapp pause status, aapp pause resume; the resume and unpause verbs go (P-121) · for P-119 — closed · landed `c8963ae`
- **R177** 2026-11-12 · P-121 · `lib/AAPP/Runner/Pause/Status.pm` · pause CLI: pause becomes a noun with the words status and resume, each its own runner (P-121) — closed · landed `c8963ae`
- **R178** 2026-11-12 · P-121 · `lib/AAPP/Runner/Pause/Resume.pm` · pause CLI: pause becomes a noun with the words status and resume, each its own runner (P-121) — closed · landed `c8963ae`
- **R179** 2026-11-12 · P-121 · `t/core/event_telemetry.t` · pause CLI: tests call aapp pause resume; the resume verb goes (P-121) · for P-135 — closed · landed `c8963ae`
- **R180** 2026-11-12 · P-121 · `t/core/pre-commit.t` · pause CLI: tests call aapp pause resume; the resume verb goes (P-121) · for P-135 — closed · landed `c8963ae`
- **R181** 2026-11-12 · P-121 · `t/core/write-guard.t` · pause CLI: tests call aapp pause resume; the resume verb goes (P-121) · for P-135 — closed · landed `c8963ae`
- **R182** 2026-11-12 · P-121 · `docs/reference/02-cli-commands-and-verbs.md` · pause CLI: the matrix advice names aapp pause resume, missed by its first request (P-121) · for P-138 — refused: matrix is retired; P-122 removes it
- **R183** 2026-11-12 · P-121 · `lib/cmd_matrix.sh` · pause CLI: the matrix advice names aapp pause resume, missed by its first request (P-121) · for P-122 — refused: matrix is retired; P-122 removes it
- **R184** 2026-11-12 · P-121 · `lib/AAPP/Tests.pm` · P-121 ports init, install, develop, upgrade, uninstall, companion, test, pause, push, pull, sync, the hook and plugin verbs and release: they leave @BASH_VERBS (update, resume and unpause are no verbs any more), so their event checks run (P-121 Task 3.4) · for P-135 — closed · landed `c8963ae`
- **R185** 2026-11-12 · P-121 · § 🚀 1. Executive Summary & Philosophy · the pause brake reads aapp pause, aapp pause status and aapp pause resume (P-121) — applied
- **R186** 2026-11-12 · P-121 · § 📂 3. Global Structural Mapping · lib/AAPP tree: Sync.pm, Hook.pm and Pause.pm, the shared modules of P-121's runners (P-121 §2.7) — applied
- **R187** 2026-11-12 · P-121 · § ⚙️ 2. Operational Modules & Command Libraries (`lib/`) · CODEMAP: AAPP::Sync, AAPP::Hook and AAPP::Pause entries; the setup, sync, release, companion, hook, pause and test runners as built (P-121 §2.7) — applied
- **R188** 2026-11-12 · P-121 · § ⚙️ 2. Operational Modules & Command Libraries (`lib/`) · CODEMAP: the AAPP::Sync, AAPP::Hook and AAPP::Pause entries, left out of D28 (P-121 §2.7) — applied
- **R189** 2026-11-12 · P-155 · `t/core/hooks.t` · P-155 fallout: test_event_envelope removes a remote in-process; Config's cache keeps it, so the test resets Config as a new process would · for P-147 — closed · landed `6b42dc3`
- **R190** 2026-11-12 · P-155 · § ⚙️ 2. Operational Modules & Command Libraries (`lib/`) · CODEMAP: AAPP::Paths (git_dir_of, buffer_path, exclude_path, current_branch, branch_of, git_show_many), AAPP::Config (git_get, git_get_all, add, override, remotes, remote_url) and AAPP::State (refs_present, ref_exists, worktrees): one accessor per git question (P-155 §2.2) — applied
- **R191** 2026-11-13 · P-134 · `lib/docs/verbs/draft.md` · P-134 deletes tests/verbs/draft*.sh: the contract's test lines point at t/verb/plan/<word>.t instead (P-147 merges them into plan.md later) · for P-147 — closed · unused
- **R192** 2026-11-13 · P-134 · `lib/docs/verbs/tdd.md` · P-134 deletes tests/verbs/tdd*.sh: the contract's test lines point at t/verb/plan/<word>.t instead (P-147 merges them into plan.md later) · for P-147 — closed · unused
- **R193** 2026-11-13 · P-134 · `lib/docs/verbs/freeze.md` · P-134 deletes tests/verbs/freeze*.sh: the contract's test lines point at t/verb/plan/<word>.t instead (P-147 merges them into plan.md later) · for P-147 — closed · unused
- **R194** 2026-11-13 · P-134 · `lib/docs/verbs/freeze-start.md` · P-134 deletes tests/verbs/freeze-start*.sh: the contract's test lines point at t/verb/plan/<word>.t instead (P-147 merges them into plan.md later) · for P-147 — closed · unused
- **R195** 2026-11-13 · P-134 · `lib/docs/verbs/start.md` · P-134 deletes tests/verbs/start*.sh: the contract's test lines point at t/verb/plan/<word>.t instead (P-147 merges them into plan.md later) · for P-147 — closed · unused
- **R196** 2026-11-13 · P-134 · `lib/docs/verbs/done.md` · P-134 deletes tests/verbs/done*.sh: the contract's test lines point at t/verb/plan/<word>.t instead (P-147 merges them into plan.md later) · for P-147 — closed · unused
- **R197** 2026-11-13 · P-134 · `lib/docs/verbs/active.md` · P-134 deletes tests/verbs/active*.sh: the contract's test lines point at t/verb/plan/<word>.t instead (P-147 merges them into plan.md later) · for P-147 — closed · unused
- **R198** 2026-11-13 · P-134 · `lib/docs/verbs/plan-status.md` · P-134 deletes tests/verbs/plan-status*.sh: the contract's test lines point at t/verb/plan/<word>.t instead (P-147 merges them into plan.md later) · for P-147 — closed · unused
- **R199** 2026-11-13 · P-134 · `t/verb/plan.t` · the bare plan switchboard's two checks move from tests/verbs/plan.sh to their own file — closed · landed `13d332c`
- **R200** 2026-11-14 · P-160 · `lib/AAPP/Git/Config.pm` · P-160 DEV-1 git module family: AAPP::Git::Config (config list and its answers, remotes) — refused: superseded: P-160 refined
- **R201** 2026-11-14 · P-160 · `lib/AAPP/Git/Refs.pm` · P-160 DEV-1 git module family: AAPP::Git::Refs (revisions, refs, branches, tags) — refused: superseded: P-160 refined
- **R202** 2026-11-14 · P-160 · `lib/AAPP/Git/History.pm` · P-160 DEV-1 git module family: AAPP::Git::History (log, trailers, show, ancestry, counts, notes) — refused: superseded: P-160 refined
- **R203** 2026-11-14 · P-160 · `lib/AAPP/Git/Index.pm` · P-160 DEV-1 git module family: AAPP::Git::Index (status, staged and changed paths, stage, commit) — refused: superseded: P-160 refined
- **R204** 2026-11-14 · P-160 · `lib/AAPP/Git/Tree.pm` · P-160 DEV-1 git module family: AAPP::Git::Tree (checkout, reset, merge, rebase, stash) — refused: superseded: P-160 refined
- **R205** 2026-11-14 · P-160 · `lib/AAPP/Git/Worktree.pm` · P-160 DEV-1 git module family: AAPP::Git::Worktree (work worktrees and kit mounts apart) — refused: superseded: P-160 refined
- **R206** 2026-11-14 · P-160 · `lib/AAPP/Git/Remote.pm` · P-160 DEV-1 git module family: AAPP::Git::Remote (fetch, pull, push, clone) — refused: superseded: P-160 refined
- **R207** 2026-11-14 · P-160 · § ## ⚙️ 2. Technology Stack & Runtime · P-160: add a line: Git is started only by the AAPP::Git family (one runner: fork, pipes, non-blocking stdin; every sub returns ($rc, $value)); the only kit bash is the four hook wrappers (no git) and blast-radius-guard.sh — applied
- **R208** 2026-11-14 · P-160 · § ## 📂 3. Global Structural Mapping · P-160: in lib/AAPP/ add Git.pm (the one git runner, caches, repository paths) and Git/ (Config, Refs, History, Index, Tree, Worktree, Remote); under templates/ list pre-commit, commit-msg, post-commit, post-rewrite: wrappers that find their AAPP hook beside them and run no git — applied
- **R209** 2026-11-14 · P-160 · § ## 🏗️ 1. Core Executables & CLI Switchboard · P-160: the aapp entry is Perl: find_kit (start folder, installed kit, real path), help for <verb> help, repository check, plugin-step gate, short forms via AAPP::Runner::Plan::short_form, Runner modules, action plugins; version in a __DATA__ AAPP_VERSION line, printed by AAPP::Runner::Version; drop has_kit_signature and is_safe_to_consume_kit_dir — applied
- **R210** 2026-11-14 · P-160 · § ## ⚙️ 2. Operational Modules & Command Libraries (`lib/`) · P-160: add AAPP::Git and lib/AAPP/Git/*.pm (subs per git action, ($rc, $value), dies outside list context; contract lib/docs/core/git.md, tests t/core/git/*.t); Paths resolves through AAPP::Git::repo_paths and starts no git; Config reads AAPP::Git::Config's list; State asks Git::Refs and Git::Worktree; Rebase works through Git::Tree; drop matrix from the plan words — applied
- **R211** 2026-11-14 · P-160 · § ## 🔒 3. Enforcement Engines & Hook Templates (`templates/`) · P-160: add a line for the hook wrappers templates/pre-commit, commit-msg, post-commit, post-rewrite: each finds its AAPP hook beside it (or the main checkout's .githooks, or ./.githooks) with no process and no git, then runs it — applied
- **R212** 2026-11-14 · P-160 · § ## ⚙️ 2. Operational Modules & Command Libraries (`lib/`) · P-160: drop `matrix` from the plan words in the Plan Lifecycle entry (missed in D34) — applied
- **R213** 2026-11-15 · P-125 · `t/core/install.t` · test_test_verb_runs_a_named_suite asserts bash test summary output after P-125 switches aapp test to Perl · for P-160 — closed · landed `8e6e9dc1`
- **R214** 2026-11-15 · P-125 · § Architecture & Codemap · F3: add P-125 Architecture & Codemap entry replacing bash harness and t/test-run references — applied
- **R215** 2026-11-15 · P-125 · `lib/AAPP/Hooks/PreCommitDevelop.pm` · F2: point PreCommitDevelop from deleted tests/verb_contracts_test.sh and tests/verbs/ to t/core/verb_contracts.t and t/verb/ · for P-160 — closed · landed `8e6e9dc1`
- **R216** 2026-11-15 · P-125 · `CONTRIBUTING.md` · F3: replace deleted t/test-run reference with aapp test in CONTRIBUTING.md — closed · landed `8e6e9dc1`
- **R217** 2026-11-15 · P-125 · `.agents/skills/aapp-tdd/SKILL.md` · F3: replace deleted tests/verbs/ reference with t/verb/ in aapp-tdd skill — closed · unused
- **R218** 2026-11-15 · P-125 · `lib/docs/core/aapp_lib.md` · F3: replace deleted t/test-run Run: line with aapp test — closed · landed `8e6e9dc1`
- **R219** 2026-11-15 · P-125 · `lib/docs/core/adoption.md` · F3: replace deleted t/test-run Run: line with aapp test — closed · landed `8e6e9dc1`
- **R220** 2026-11-15 · P-125 · `lib/docs/core/ai_attribution.md` · F3: replace deleted t/test-run Run: line with aapp test — closed · landed `8e6e9dc1`
- **R221** 2026-11-15 · P-125 · `lib/docs/core/config.md` · F3: replace deleted t/test-run Run: line with aapp test · for P-160 — closed · landed `8e6e9dc1`
- **R222** 2026-11-15 · P-125 · `lib/docs/core/doc_links.md` · F3: replace deleted t/test-run Run: line with aapp test — closed · landed `8e6e9dc1`
- **R223** 2026-11-15 · P-125 · `lib/docs/core/event_telemetry.md` · F3: replace deleted t/test-run Run: line with aapp test · for P-160 — closed · landed `8e6e9dc1`
- **R224** 2026-11-15 · P-125 · `lib/docs/core/git_calls.md` · F3: replace deleted t/test-run Run: line with aapp test · for P-160 — closed · landed `8e6e9dc1`
- **R225** 2026-11-15 · P-125 · `lib/docs/core/git.md` · F3: replace deleted t/test-run Run: line with aapp test · for P-160 — closed · landed `8e6e9dc1`
- **R226** 2026-11-15 · P-125 · `lib/docs/core/group_docs.md` · F3: replace deleted t/test-run Run: line with aapp test — closed · landed `8e6e9dc1`
- **R227** 2026-11-15 · P-125 · `lib/docs/core/hooks.md` · F3: replace deleted t/test-run Run: line with aapp test · for P-160 — closed · landed `8e6e9dc1`
- **R228** 2026-11-15 · P-125 · `lib/docs/core/install.md` · F3: replace deleted t/test-run Run: line with aapp test · for P-121 — closed · landed `8e6e9dc1`
- **R229** 2026-11-15 · P-125 · `lib/docs/core/integrate.md` · F3: replace deleted t/test-run Run: line with aapp test · for P-147 — closed · landed `8e6e9dc1`
- **R230** 2026-11-15 · P-125 · `lib/docs/core/issue_id.md` · F3: replace deleted t/test-run Run: line with aapp test — closed · landed `8e6e9dc1`
- **R231** 2026-11-15 · P-125 · `lib/docs/core/issue_ledger.md` · F3: replace deleted t/test-run Run: line with aapp test · for P-149 — closed · landed `8e6e9dc1`
- **R232** 2026-11-15 · P-125 · `lib/docs/core/kit_release_hook.md` · F3: replace deleted t/test-run Run: line with aapp test — closed · landed `8e6e9dc1`
- **R233** 2026-11-15 · P-125 · `lib/docs/core/miniplan.md` · F3: replace deleted t/test-run Run: line with aapp test · for P-150 — closed · landed `8e6e9dc1`
- **R234** 2026-11-15 · P-125 · `lib/docs/core/notes.md` · F3: replace deleted t/test-run Run: line with aapp test — closed · landed `8e6e9dc1`
- **R235** 2026-11-15 · P-125 · `lib/docs/core/output_json.md` · F3: replace deleted t/test-run Run: line with aapp test · for P-130 — closed · landed `8e6e9dc1`
- **R236** 2026-11-15 · P-125 · `lib/docs/core/output.md` · F3: replace deleted t/test-run Run: line with aapp test · for P-126 — closed · landed `8e6e9dc1`
- **R237** 2026-11-15 · P-125 · `lib/docs/core/paths.md` · F3: replace deleted t/test-run Run: line with aapp test · for P-160 — closed · landed `8e6e9dc1`
- **R238** 2026-11-15 · P-125 · `lib/docs/core/pickup.md` · F3: replace deleted t/test-run Run: line with aapp test · for P-142 — closed · landed `8e6e9dc1`
- **R239** 2026-11-15 · P-125 · `lib/docs/core/plan_resolver.md` · F3: replace deleted t/test-run Run: line with aapp test — closed · landed `8e6e9dc1`
- **R240** 2026-11-15 · P-125 · `lib/docs/core/plan_states.md` · F3: replace deleted t/test-run Run: line with aapp test — closed · landed `8e6e9dc1`
- **R241** 2026-11-15 · P-125 · `lib/docs/core/plugin_protocol.md` · F3: replace deleted t/test-run Run: line with aapp test — closed · landed `8e6e9dc1`
- **R242** 2026-11-15 · P-125 · `lib/docs/core/pre-commit.md` · F3: replace deleted t/test-run Run: line with aapp test · for P-160 — closed · landed `8e6e9dc1`
- **R243** 2026-11-15 · P-125 · `lib/docs/core/rebase.md` · F3: replace deleted t/test-run Run: line with aapp test · for P-146 — closed · landed `8e6e9dc1`
- **R244** 2026-11-15 · P-125 · `lib/docs/core/release.md` · F3: replace deleted t/test-run Run: line with aapp test — closed · landed `8e6e9dc1`
- **R245** 2026-11-15 · P-125 · `lib/docs/core/sync.md` · F3: replace deleted t/test-run Run: line with aapp test — closed · landed `8e6e9dc1`
- **R246** 2026-11-15 · P-125 · `lib/docs/core/template_sync.md` · F3: replace deleted t/test-run Run: line with aapp test — closed · landed `8e6e9dc1`
- **R247** 2026-11-15 · P-125 · `lib/docs/core/test_repo.md` · F3: replace deleted t/test-run Run: line with aapp test · for P-147 — closed · landed `8e6e9dc1`
- **R248** 2026-11-15 · P-125 · `lib/docs/core/worktree_hooks.md` · F3: replace deleted t/test-run Run: line with aapp test — closed · landed `8e6e9dc1`
- **R249** 2026-11-15 · P-125 · `lib/docs/core/write-guard.md` · F3: replace deleted t/test-run Run: line with aapp test · for P-130 — closed · landed `8e6e9dc1`
- **R250** 2026-11-15 · P-125 · `lib/docs/verbs/review.md` · F3: update Run line from t/test-run to aapp test · for P-122 — closed · landed `8e6e9dc1`
- **R251** 2026-11-15 · P-125 · `lib/docs/verbs/pause.md` · F3: update Run line from t/test-run to aapp test · for P-121 — closed · landed `8e6e9dc1`
- **R252** 2026-11-15 · P-125 · `lib/docs/verbs/pickup.md` · F3: update Run line from t/test-run to aapp test · for P-142 — closed · landed `8e6e9dc1`
- **R253** 2026-11-15 · P-125 · § Architecture & Codemap · F18: write out ARCHITECTURE.md Verb Behaviour Contracts and CODEMAP.md Verb Behaviour Contracts and Unified Test Runner Orchestrator as fenced sections — applied
- **R254** 2026-11-16 · P-163 · `examples/hooks/plan-calls-check.sample` · P-163 §2.4 pre-done scan: the local gate handler scanning lib/ for plan parsing outside AAPP::Doc — closed · landed `a040c740`
- **R255** 2026-11-16 · P-163 · `lib/AAPP/Config.pm` · P-163: Config's Status line read and write (status_line_of_lines, plan_set_status) move to AAPP::Doc::Plan; Config keeps the status registry · for P-115 — closed · landed `069796b7`
- **R256** 2026-11-16 · P-163 · `lib/docs/core/plan_states.md` · P-163: plan_states contract test lines follow Config's Status line move to AAPP::Doc::Plan · for P-125 — closed · unused
- **R257** 2026-11-16 · P-163 · `templates/group-template.md` · P-163 Task 1.3a: the umbrella Changelog comment between the group header fields removed · for P-133 — closed · landed `f1fb4354`
- **R258** 2026-11-16 · P-163 · `lib/AAPP/Config.pm` · P-163: plan_status_line reads AAPP::State's cached plan view instead of parsing the plan on every status check (the hot path behind the slower test run) · for P-115 — closed · landed `a2add14f`
- **R259** 2026-11-16 · P-163 · `t/actions/E3.pm` · A082 appends to a plan and restores .plans by git: the last write-check warning (Task 3.4); its plan writes go through save · for P-134 — closed · landed `04d954b3`
- **R260** 2026-11-16 · P-163 · `t/verb/plan_restore.t` · reads plan fields by regex; reads go through AAPP::Doc::Plan (Task 3.2) · for P-145 — closed · landed `c4aa259e`
- **R261** 2026-11-16 · P-163 · `t/verb/offline.t` · reads Blocked On and Plan ID by regex; reads go through AAPP::Doc::Plan (Task 3.2) · for P-125 — closed · landed `b15a13b0`
- **R262** 2026-11-16 · P-163 · `t/core/issue_id.t` · builds a Blocked On line by hand; through field_render and blocked_on_render (Task 3.1) — closed · landed `1e248e91`
- **R263** 2026-11-16 · P-163 · `t/core/worktree_hooks.t` · reads the Commits field by regex; reads go through AAPP::Doc::Plan (Task 3.2) · for P-160 — closed · landed `18a3f59f`
- **R264** 2026-11-16 · P-163 · `t/core/integrate.t` · reads Emergency Hotfixes by regex; reads go through AAPP::Doc::Plan (Task 3.2) · for P-160 — closed · landed `5a102002`
- **R265** 2026-11-16 · P-163 · § Architecture & Codemap · P-163: CODEMAP adds lib/AAPP/Doc.pm (a document as items over lines: doc_read, from_text, the forms insert, replace, remove, append, move; save atomic, recording a hash under .plans/pickup/doc-hashes; write_check_report) and lib/AAPP/Doc/Plan.pm (the plan kind: kind from the title, head-block fields by definition, headings and sub-blocks by name, the custom block last, order_check, one renderer and parser per plan line kind: target, request, decision, deviation, finding, fix, blocked-on, owner record, commits); State's plan accessors and Plan's writers keep their names and go through AAPP::Doc::Plan; Tests.pm gains plan_fixture, plan_write, plan_hand_edit, plan_change, plan_set, plan_value, plan_entries. ARCHITECTURE Shared Hook Library & Parser Boundaries: AAPP::Doc::Plan is the single owner of plan text, no hand-written plan regex outside it — applied
- **R266** 2026-11-17 · P-163 · `lib/docs/verbs/commit.md` · DEV-5: commit's contract records the Commits hash only (no branch); test_records_sha_and_branch renamed test_records_sha, detached line follows · for P-125 — closed · landed `864bbf4c`
- **R267** 2026-11-17 · P-163 · `t/core/worktree_hooks.t` · DEV-5: the worktree commit fixture expects the Commits entry as the hash alone, no branch · for P-160 — closed · landed `0e408bfb`
- **R268** 2026-11-17 · P-163 · `lib/docs/core/worktree_hooks.md` · DEV-5: post-rewrite drops a recorded commit only when it was in the rebased history (ORIG_HEAD); contract line for the new case: a commit adopted from another branch survives a rebase · for P-125 — closed · landed `77dd04f5`
- **R269** 2026-11-17 · P-147 · § Architecture & Codemap · Remove deleted templates/state_matrix.md from Global Structural Mapping — approved (Lorand Veres)
- **R270** 2026-11-17 · P-147 · § 📂 3. Global Structural Mapping · Remove deleted templates/state_matrix.md from Global Structural Mapping — applied
- **R271** 2026-11-18 · P-147 · `t/verb/plan/abort.t` · Rename test_abort_draft_moves_to_aborted_and_cleans_matrix (F2) · for P-163 — closed · landed `0eea67a2`
- **R272** 2026-11-18 · P-122 · `t/core/hooks.t` · Unset aapp.logFile before default test and restore it in test_event_logger_sample (P-122 fallout) · for P-163 — closed · landed `12ddb0a5`
- **R273** 2026-11-19 · P-122 · `templates/plan-template.md` · Remove hidden Blocked On / Emergency Hotfixes / Also Closes HTML comments from plan-template.md · for P-147 — closed · landed `12ddb0a5`

### Decisions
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
- **D26** 2026-11-12 · § 🚀 1. Executive Summary & Philosophy · R185 · the brake reads aapp pause, aapp pause status and aapp pause resume
- **D27** 2026-11-12 · § 📂 3. Global Structural Mapping · R186 · Sync.pm, Hook.pm and Pause.pm join the lib/AAPP tree (P-121)
- **D28** 2026-11-12 · § ⚙️ 2. Operational Modules & Command Libraries (`lib/`) · R187 · AAPP::Sync, AAPP::Hook and AAPP::Pause entries; P-121's runners as built
- **D29** 2026-11-12 · § ⚙️ 2. Operational Modules & Command Libraries (`lib/`) · R188 · Module entries for AAPP::Sync, AAPP::Hook and AAPP::Pause, missed by D28
- **D30** 2026-11-12 · § ⚙️ 2. Operational Modules & Command Libraries (`lib/`) · R190 · AAPP::Config, AAPP::Paths and AAPP::State entries name P-155's accessors
- **D31** 2026-11-14 · § ## ⚙️ 2. Technology Stack & Runtime · R207 · Git access line from P-160
- **D32** 2026-11-14 · § ## 📂 3. Global Structural Mapping · R208 · Git family and hook wrappers in the tree, from P-160
- **D33** 2026-11-14 · § ## 🏗️ 1. Core Executables & CLI Switchboard · R209 · Perl aapp entry, from P-160
- **D34** 2026-11-14 · § ## ⚙️ 2. Operational Modules & Command Libraries (`lib/`) · R210 · Git family and the modules asking it, from P-160
- **D35** 2026-11-14 · § ## 🔒 3. Enforcement Engines & Hook Templates (`templates/`) · R211 · Hook wrappers entry, from P-160
- **D36** 2026-11-14 · § ## ⚙️ 2. Operational Modules & Command Libraries (`lib/`) · R212 · matrix leaves the plan words, from P-160
- **D37** 2026-11-15 · § Architecture & Codemap · R214 · ⚙️ 2. Operational Modules & Command Libraries (`lib/`): update Test runner (aapp test over t/) and Tests.pm (hookless, commit_with_hooks, perl_call) for P-125
- **D38** 2026-11-15 · § ARCHITECTURE.md · F8 · `#### Verb Behaviour Contracts (P-34)`: replace `tests/verbs/<verb>.sh` with `t/verb/<verb>.t`, `tests/verb_contracts_test.sh` with `t/core/verb_contracts.t`, and `.githooks/aapp-pre-commit-develop` with `AAPP::Hooks::PreCommitDevelop` (P-125)
- **D39** 2026-11-15 · § .agents/CODEMAP.md · F8 · `### 📜 Verb Behaviour Contracts (lib/docs/verbs/)` and `### 🧪 Unified Test Runner Orchestrator`: replace `tests/verbs/<verb>.sh`, `tests/verbs/<verb>.<part>.sh`, `tests/verb_contracts_test.sh`, `templates/aapp-pre-commit-develop`, and `$AAPP_BASE/tests` with `t/verb/<verb>.t`, `t/verb/<verb>/<part>.t`, `t/core/verb_contracts.t`, `AAPP::Hooks::PreCommitDevelop`, and `$AAPP_BASE/t` (P-125)
- **D40** 2026-11-15 · § Architecture & Codemap · R253 · F18: add Verb Behaviour Contracts (P-34), 📜 Verb Behaviour Contracts (`lib/docs/verbs/`), 🧪 Unified Test Runner Orchestrator (`lib/AAPP/Runner/Test.pm`)
- **D41** 2026-11-16 · § Architecture & Codemap · R265 · Shared Hook Library & Parser Boundaries (P-37): AAPP::Doc::Plan owns plan text; ⚙️ 2. Operational Modules & Command Libraries (`lib/`): adds lib/AAPP/Doc.pm and lib/AAPP/Doc/Plan.pm, State, Plan and Tests.pm entries name the family
- **D42** 2026-11-17 · § 📂 3. Global Structural Mapping · R270 · Remove deleted templates/state_matrix.md from Global Structural Mapping (P-147)

---

## 📦 6. Change Log & Refinement History
* **2026-11-11:** The amendments member P-112 retired (P-130): its requests and decisions moved into this plan's Amendments Ledger; P-112 archived.
* **2026-11-03:** P-146 (`AAPP::Rebase`) moves before P-119; P-119 adds `aapp plan rebase`; P-120's amendment landing rebases through `AAPP::Rebase`.
* **2026-10-28:** Adopted noun-first CLI architecture (lib/AAPP/Runner/) directly into Perl port, absorbing Group P-140 into P-119 (plan noun), P-117 (issue words), and P-130 (plan amend); updated codemap and member ordering.
* **2026-10-24:** Aligned log_event 3-arg signature, AAPP::Cmd::<Verb>->run(@args) class method entrypoint, P-136 %LIBRARIES switch off bash, and single-repo schema disjoint pools (L, S, C, G, I, D, K + Shared Docs, mock files `l01`..`d16`, `k01`..`k12`, plans `P-1`..`P-35`, `P-1L`, `P-2L`, `P-290`, `P-50`..`P-62`, issues `#1`..`#8`, remotes `comp-*`).
* **2026-10-24:** Added P-137 (Perl port documentation and manuals overhaul) as #21 after P-122.
* **2026-10-24:** Added P-136 (Perl test engine update & AAPP::TestRepo split per Decision D8) before test suite implementations (P-135, P-134, P-125); updated group architecture and codemap.
* **2026-10-24:** Aligned group introduction, §1 Goal, §2 Shared Decisions, §3 Members & Order (`P-133`, `P-132`, `P-116`–`P-121`, `P-131`, `P-130`, `P-135`, `P-134`, `P-125`, `P-122`, `P-112`), and `## Architecture & Codemap` with `.plans/pickup/perl-port-test-salvage-rfc.md` (`D1`–`D7`) and strict references `.plans/pickup/perl-port-single-repo-schema.md`, `.plans/pickup/perl-port-logging-events-spec.md`, and `.plans/pickup/perl-port-test-matrix-tabular-check.md`.
* **2026-10-19:** Group started: `feature/perl-port-of-the-kit` from `port/perl`.
* **2026-10-19:** Plan locked and frozen into 🔷 Frozen via freeze.
* **2026-10-19:** Group drafted and refined from settled RFC (`.plans/pickup/perl-port-rfc.md`).
* **2026-10-19:** Added transitional bash/Perl coexistence inventory, core wrapper test rule, and complete `ARCHITECTURE.md` and `.agents/CODEMAP.md` replacement sections per RFC §5.1 review.

