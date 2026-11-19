# Changelog

All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.0.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

---

## [Unreleased]

### Changed
- port the kit runtime, hooks and test harness from bash to Perl 5.26+ with a single-pass workspace state model, decorative-only emojis and a built-in JSON engine (`P-111`)
- the log key is `aapp.logFile`; the docs state the Perl 5.26+ runtime (`P-122`)
- the plan board leaves the code, and messages name the successor words of `refine` (`P-147`)
- one module reads, writes and edits plan documents; sections are found by name, every line format is defined once (`P-163`)
- the remaining tests move from bash to Perl, checking the kit's logic in-process; `aapp test` runs the Perl test engine; bash test suites and `tests/` removed (`P-125`)
- document agent review, RFC, amendment, and kit design rules in `templates/AGENTS.md` and `.agents/PROJECT.MD` (`P-161`)
- Every git call of the kit goes through one module, `AAPP::Git`; the `aapp` entry is Perl; `aapp refine` and `aapp matrix` are gone (their successor words are in `aapp help`) (`P-160`)
- the read-only and plan lifecycle verbs are tested in Perl (`t/verb/*.t`) through their Perl functions on fixtures built once per file, verified via byte-offset event slicing and dual-channel assertions per test salvage RFC and matrix (`P-134`)
- the rest of the kit asks git through the kit's accessors: settings, refs, branches, remotes and worktree paths without a git call each (`P-157`)
- the kit's commands and hooks ask git once per question: settings from the config cache, paths derived from the repository's directories, branches, staged files and file states in one call each; plans commits decorate in Perl (`P-155`)
- Port `init`, `install`, `upgrade`, `uninstall`, `develop`, `push`, `pull`, `sync`, `release`, `companion`, the hook and plugin verbs, `pause` and `test` to Perl; `pause` takes the words `status` and `resume`; the `resume` and `unpause` verbs go (`P-121`)
- issue fixes open their mini plan through AAPP::MiniPlan::open_plan (`P-154`)
- the amendments ledger enforces each request's owner plan and reason, checks every claim on a file across plans and ledgers, emits structured telemetry, and keeps no worktree of its own (`P-130`)
- the issue lane's mini plan lives in `AAPP::MiniPlan`, one module for every mini plan and its worktree, several open at once (`P-150`)
- Port commit, branch integration, note, and AI attribution verbs (`commit`, `note`, `ai`) to `lib/AAPP/Runner/` (`Commit.pm`, `Note.pm`, `Ai.pm`) with structured telemetry per spec (`P-120`)
- Port plan lifecycle and query commands directly under noun-first 'aapp plan' (lib/AAPP/Runner/Plan/) with reserved words, one module per word, and structured log event telemetry, absorbing P-139 (`P-119`)
- one module, `AAPP::Rebase`, sets uncommitted work aside as a named stash pinned by a kit ref and rebases plan and fix branches onto their parent; hints name the kit command, never `git rebase --autostash` (`P-146`)
- Port workspace recovery and discovery verbs (`status`, `help`) and `AAPP::Adoption` to `lib/AAPP/Runner/` over `AAPP::State` with structured log event telemetry (`P-118`)
- streamline agent instructions for external repositories and prune redundant sections in AGENTS.md
- port `aapp issue` and `aapp offline` to `lib/AAPP/Runner/Issue/` (absorbing P-144 ledger words commit, branch, note) and `lib/AAPP/Runner/Offline.pm` with structured log event telemetry (`P-117`)
- core test suites and `t/verb/review.t` run on the prepared repository with event checks; the test runner takes `aapp.testMode` and `aapp.testWorkers`, runs the core on its own worker and builds only the pools the selected files need (`P-135`)
- port `aapp-pre-commit`, `aapp-commit-msg`, `aapp-post-commit`, `aapp-post-rewrite`, `blast-radius-guard` and `AAPP::HookDispatcher` to Perl 5.26+ over `AAPP::State` with structured log event telemetry (`P-116`)
- a group member's start, its status line, the rules and the group template point agents to the whole group plan (goal, shared decisions, architecture) before work on a member (`P-133`)
- the core test suites run as Perl test files (`t/core/*.t`) under `AAPP::Tests` (`P-123`)
- an approved amendment is made by the member that requested it, in one commit recorded in the plan that owns the logic, archived or not (`P-129`)
- Perl Port Of The Kit Amendments (`P-112`)
- slim the test suites to verb behaviour and core wrappers, fold `#nnn` regressions into behaviour tests, and add `lib/docs/core/` contracts (P-113) (`P-113`)

### Added
- `aapp plan restore <id> [reason "<text>"] [group <group-id> | group none]` brings an aborted plan back to `.plans/current/` as Under Review, in its group, its issue Planned again (`P-145`)
- pluggable external governance protocol, configurable HITL lifecycle enforcement, and dynamic CLI prompt steering with structured telemetry (`P-131`)
- `aapp pickup` CLI suite with a 4-field ledger line (`Date : Title : file : description`), dynamic category discovery under `sort/`, flagless `stdin` JSON ingress, age sorting/triage, and atomic `draft` promotion bridge (`P-142`)
- update test engine `AAPP::Tests` with event log byte-offset slicing, assertion helpers, and action execution; create `AAPP::TestRepo` to build the single prepared repository (`P-136`)
- `aapp review` verb and `/aapp-review` skill: an RFC drafted from a template, signed implementation findings in a plan's §7 and their follow-up fixes in §8 (`P-138`)
- a reference page for group amendments: requests, approval, the amendment commit and request states (`docs/reference/20-group-amendments.md`)
- settings can be set in system and user config files above the repository; a higher level always wins (`P-132`)
- Perl 5.26+ test engine (`AAPP::Tests`) for the `t/` test files, with per-test fixture copies, a process-group watchdog, parallel workers and an end-of-run failure recap, run through `t/test-run` or `prove -l t/` (`P-126`)
- Perl 5.26+ core (`AAPP::Config`, `AAPP::Paths`, `AAPP::Text`, `AAPP::JSON`, `AAPP::State`), decorative-only emoji normalizer, and hybrid `aapp` verb dispatcher retiring `python3` (P-115) (`P-115`)
- Perl 5.26+ foundation modules (`AAPP::Constants`, `AAPP::Paths`, `AAPP::Config`, `AAPP::Logger`, `AAPP::Runner`) with declared return numbers, signal and crash handling, and an optional log file (`aapp.perlLogFile`) (P-127) (`P-127`)

### Fixed
- PreCommit no longer requires CHANGELOG.md when committing scripts or hooks inside the .agents worktree or .agents/ paths (`#235`)
- allow aapp commit ... amendment <n> through pre-commit before either plan has written its CHANGELOG.md entry (`#236`)
- a group's done checks its checkout and binding up front; decisions stamp their sections; group docs are written as UTF-8 (`P-176`)
- design-lock and amend decision refusals now name the changed sections or fenced Architecture & Codemap headings instead of hardcoded Section 2 and Section 4 text (`#237`)
- plan amend request/approve/refuse/deviation now refuse pre-existing uncommitted edits in the plan or group file before modifying or committing (`#238`)
- an issue row's status is read from its Status cell by name, and a queue line counts as done only when ticked (`P-149`)
- t/core/miniplan.t ends with the run_file line, so it runs alone (`#227`)
- the aapp.amendmentApprovalRequired default is declared in AAPP::Constants (`#223`)
- plan start ignores an amendments member's Target Files line whose request is closed (`#221`)
- the hook dispatcher decodes a handler's output before printing it on a UTF-8 stream (`#217`)
- aapp test is listed under setup, not as a daily verb; the rules-file check finds skills in the CLI Reference table (`#212`)
- Perl id allocation no longer gives two processes the same id (`#211`)
- the user docs cover every verb form, every setting the kit reads and the sections lost when MANUAL.md was split; duplicate reference pages are merged and settings that do not exist removed (`P-143`)
- the plan and amendments templates name aapp issue log, not aapp refine issues, for logging non-blocking findings (`#195`)
- refine approve no longer refuses a file the amendments member's own Target Files list (`#190`)
- Fixed: the design lock no longer reads a numbered heading inside a fenced block as the plan's own section (#186) (`#186`)
- Fixed: AAPP::Logger's print sub is print_msg, no longer the Perl built-in name say (#182) (`#182`)

## [0.9.0] - 2026-10-19

### Added
- Modular Cookbook (`COOKBOOK.md`) and topic-based recipe architecture (`docs/recipes/`) (`P-56`)
- Kit release lifecycle hook and template version synchronizer (`P-59`)
- Milestone release bundling, tag ledgers, and hook-based versioning (`P-38`)
- `aapp companion` manages companion repositories for cross-repo co-development (P-90) (`P-90`)
- the briefing and its JSON show a plan's task progress and a group's members done (P-98) (`P-98`)
- parent-branch integration lock, atomic landing CAS, and unified named locks (P-107) (`P-107`)
- automated clean rebase on integrate ff and configurable documentation governance (P-106) (`P-106`)
- sample observer event logger hook and post-* lifecycle telemetry (P-104) (`P-104`)
- groups take what development finds through an amendments member with approval, plans in development are amended only from their own checkout, and a group's `done` gates before its docs commit (P-103) (`P-103`)
- every group has an amendments member that takes the files and decisions development finds, with approval, landing and status, so members stay as frozen (P-101) (`P-101`)
- a plan in development is amended only from its own checkout; `refine` fires `pre-refine`, `on-refine` and `post-refine` (P-99) (`P-99`)
- `aapp status` and `aapp issue list` read cleanly in a narrow terminal, and print one JSON document with `json` (P-91) (`P-91`)
- `aapp status json` and `aapp issue list json` print one JSON document, its fields documented in `docs/reference/08-output-json.md` (P-94) (`P-94`)
- a plan lists the further issues it sorts (`aapp refine <plan> closes <num>`); `done` closes them with the plan's commit (P-86) (`P-86`)
- issue ledger behind one module, and the `aapp-issue-tracker` provider at every issue step (P-72) (`P-72`)
- on-demand .offline worktree for air-gapped issues, local archive, and draft plans (P-75) (`P-75`)
- `aapp-issue-note-filter`, a team-written text filter the kit runs on a note before showing it (P-80) (`P-80`)
- `aapp issue log`; the `aapp-issue-tracker` provider gets the whole issue at every step and can keep the record; issue descriptions and notes outside the repository (P-74) (`P-74`)
- a team plugin, `aapp-issue-branch`, names the branch a fix lands on; a fix on a group's parent is merged into its feature branch (P-83) (`P-83`)
- an issue carries the branch its fix lands on; fixing, closing and unblocking follow that branch (P-78) (`P-78`)
- an issue id is defined once, and a tracker's key (`#PROJ-101`) is a valid id (P-79) (`P-79`)
- adoption checklist: `aapp init` writes a local setup guide of checkbox tasks to `.plans/adoption.md`; open tasks show in `aapp status` (`P-63`)
- `aapp issue abort <num>` withdraws an issue with its plan or mini plan (`P-76`)
- `aapp plan abort` command to safely decommission in-flight plans, clean worktrees/branches, and archive to .plans/aborted/ (`P-69`)
- `aapp plan conflict-check` and `conflict-free` commands to audit plan concurrency and blast-radius overlap (`P-65`)
- group plans: a group cuts a feature branch from its parent branch, its members (`draft … group <id>`) start into it, the group's `done` merges it into the parent; group-caused fixes land on the feature branch (`P-64`)
- `pre-done` test gate sample: `aapp done` refuses while the project's test command fails (`P-60`)
- Lifecycle hook pre-mutation quality gates and return code abort protocol (`P-23`)
- Automated worktree branch integration, parent-branch targeting, and safe cleanup (`aapp done <id> integrate`) (`P-55`)
- `aapp start` can create a branch and worktree per plan (`aapp.planWorktrees`) and open a session there (`aapp.planSession`) (`P-54`)
- Hook Security, Integrity & Trust Model documentation in MANUAL.md covering SHA-256 tamper-evident verification, privilege separation, and safe rotation runbook.
- `/aapp-fix #<num>` skill; `aapp issue fix` waits for uncommitted work instead of refusing, takes its files from the issue log, and a plan cannot start on a file a queued plan blocker will change (`P-58`)
- `aapp.commitMode` (atomic by default) and plans recording the commit and changelog modes they were built with (`P-51`)
- `aapp issue hotfix` blocks a plan on a logged, queued issue, and `aapp issue fix` opens a temporary mini plan for it, one fix at a time; frozen plans no longer block edits (`P-52`)
- Plan rename with issue-link repair, issue promotion in `aapp draft`, and pickup/issue commits without raw git (`P-50`)
- Three-tier document governance and delimited template sync (`#73`) (`P-25`)
- Shared docs never block concurrent plans; one plan-declared changelog entry per plan (`aapp.changelogMode`); union merge for CHANGELOG.md (`P-48`)
- Plugin registry (`P-46`): kit-owned `lib/plugins.tsv`; `aapp plugins` shows Kit Plugins (reserved, incl. planned) and Your Plugins split by a delimiter, warns on unregistered `aapp-*` names.
- Skills drive the CLI (`P-47`): `aapp refine` commits plan edits, `aapp help <verb>` prints contracts, AGENTS.md CLI Reference; skills use `aapp issue`/`aapp draft`; loud `aapp tdd` commit.
- Issue ID allocation & lifecycle (`P-32`): `aapp issue` (`next`, `allocate`, `close`, `list`), `aapp.issueId` seeded from both ledgers on first use, `aapp-issue-tracker` provider, JSON plugin payload standard (`aapp-planid` too), `aapp done` closes its Target Issue, Pair 8.
- Conciseness Enforcement & Changelog Governance (`P-28`): Adds single-line changelog bullet enforcement (<= 300 chars) in pre-commit and commit message body gates (<= 1200 chars / <= 20 lines) in commit-msg.
- General-Purpose Git Notes Infrastructure & Worktree Hooks (`P-44`): Adds dedicated Git Notes subsystem with `aapp note` (`status`, `stage`, `push`, `pull`), separated developer and AI namespaces, and audit guards.
- Plan-Bound Commit Helper (`P-39`): Adds `aapp commit "<msg>"` (`lib/cmd_commit.sh`) supporting `amend`, `adopt <sha>...`, bare attribution tokens, and automatic recording of commit SHAs into active plan front matter.
- Attribution Policy Tiers & Single Identity Layer (`P-40`): Adds four discrete attribution modes (`none`, `lax`, `strict`, `notes`) and consolidated AI identity resolution in `lib/attribution.sh`.
- Opt-In Failure Test Declaration & TDD Gate (`P-35`): Adds `aapp tdd <id>` and `/aapp-tdd` skill to declare failure-first test assertions (§3) and target test files (§4) before plan freeze.
- Verb behaviour contracts `lib/docs/verbs/` for the 11 daily verbs, linked from `lib/verbs.tsv`; derived suites `tests/verbs/`, `aapp test verb [name]`, develop-only correspondence hook (`P-34`).
- Runtime Reachability Gate & Inspection-Only Mode (`P-36`): Adds Section 0 to pre-commit hook verifying that `aapp` is reachable via `$PATH` or `~/.local/bin/aapp`; enters Inspection-Only mode on missing runtime.
- Test Runtime Confinement (`P-36`): Adds `confine_test_runtime` and `init_sandbox_project` to `tests/test_helpers.sh` dynamically isolating sandbox `$HOME`, `$XDG_DATA_HOME`, and `$PATH` across test suites.
- Unified Test Runner CLI (`P-31`): Adds `aapp test` (`lib/cmd_test.sh`) to discover, execute, and aggregate test suites across `tests/*_test.sh` with subshell isolation and execution timing.
- Universal Test Harness & Sandbox Confinement (`P-26`): Adds `tests/test_helpers.sh` with fail-closed sandbox confinement assertion and non-interactive GPG signing bypass.
- Linked Worktree Hook Execution & Regression Suite (`P-26`): Adds `tests/worktree_hooks_test.sh` verifying that commits in `.plans` and `.agents` trigger hooks and enforce conciseness invariants.
- Plan Status Registry & Derived State Matrix (`P-30`): Adds `lib/plan_states.sh` as the single source of truth for plan statuses, dropping retired glyphs without alias to keep statuses colour-blind friendly.
- `aapp matrix` (`P-30`): Re-derives `state_matrix.md` from `Status:` lines in `.plans/current/*.md` while preserving roadmap annotations, purging orphan rows, and auditing via `check`.
- Status auto-sync (`P-30`): `aapp status` re-derives `state_matrix.md` before reading it, so the Roadmap line and Next Action footer report the real board instead of a stale cache.

### Changed
- Reference documentation sequence renumbered and adoption links modernized (`P-110`)
- Modular technical specification (`docs/`) and executive portal `MANUAL.md` architecture (`P-57`)
- an issue fix is held to 3 files and 25 lines (configurable) and to its declared files; plans in development are named (P-82) (`P-82`)
- every verb and hook reads and writes a plan's Status line through one registry-backed accessor, recognising a status by its name, so the hooks honour adopter statuses as the verbs do (`P-108`)
- `ARCHITECTURE.md`'s invariant rules are headings grouped by topic, without numbers; Plan Groups points to the group lifecycle; history wording removed (P-105) (`P-105`)
- a JSON run that fails prints an error document; warnings and remarks of the run are in its `notices` (P-100) (`P-100`)
- `aapp issue list` and the Issues pillar show each issue's facts on one line and its symptom wrapped below (P-93) (`P-93`)
- `aapp status` shows recently landed changelog entries and wrapped pickup ideas (`P-88`)
- `aapp status` collects each section into records; every line of the briefing keeps to `aapp.statusOutputWidth` (P-92) (`P-92`)
- a pickup entry is `- [ ] <title>: <text>`, its title no longer than `aapp.pickupTitleMax` (72); `aapp refine pickup` refuses any other form (P-96) (`P-96`)
- the road map is a work queue in three levels; `aapp issue queue`; fixes only for queued issues; lists show severity and dates (P-89) (`P-89`)
- every issue fix is made in its own worktree and lands as one commit, the SHA its archive row names (P-85) (`P-85`)
- `done` squashes on the plan branch before the archive (squash setup, and any plan made for an issue), so recorded commits are on the parent (P-84) (`P-84`)
- `aapp help <verb>` is short and answers `aapp <verb> help`; `/aapp` start skill; the rules file drops its per-verb walkthroughs (`P-87`)
- one answer contract for the plugins the kit calls (P-77) (`P-77`)
- every issue ledger read and write goes through one ledger section in `lib/aapp-lib.sh` (P-73) (`P-73`)
- every verb test is named by its verb's contract; a test no contract names fails the suite (P-81) (`P-81`)
- `aapp test` runs suites in parallel and splits the slowest verb suites; a full run takes about a minute instead of six (`P-71`)
- a verb suite may have parts (`tests/verbs/<verb>.<part>.sh`) that run in parallel; the slowest verb suites are split (`P-68`)
- `aapp test` runs suites in parallel (`jobs <n>`; `jobs 1` runs them one at a time) (`P-67`)
- default plan worktrees to .workspace/{id} and enable cross-worktree guard resolution (#112) (`P-61`)
- Enshrined Hook Security & Trust Model (Rule 20), Milestone Release Bundling (Rule 21), and Continuous Navigation (Rule 22) in ARCHITECTURE.md; synchronized directory tree.
- Decoupled Git Notes from Commit Attribution (`P-45`): Untangles Git Notes from commit message trailers into orthogonal dimensions, enabling independent note attachment across all attribution modes.
- Consolidated AI Attribution Switchboard (`P-43`): Collapses legacy standalone `ai-*` verbs into unified `aapp ai [none|lax|strict|notes|status|credits]` command with clean-break retirements.
- Zero Double-Dash Flags Invariant Enforcement: Purged isolated double-dash flags across operational commands in adherence to clean-break bare keyword tokens: `aapp matrix check`, `aapp pause shared`, and `aapp hooks events`.
- Strict Bare Token CLI Parsing for `aapp note stage`: Purged ambiguous double-dash flags in `lib/cmd_note.sh` in favor of canonical bare token ingress: `aapp note stage "<content>" msg "<msg>"`.
- Dual Scaffolding Entry Points & Continuous Execution Ingress (`P-42`): Enhanced `aapp tdd <slug>` to draft new blueprints with TDD failure sections atomically or upgrade incubator plans while refusing unallocated Plan IDs.
- Default AI Attribution Policy (#90): Changed default attribution policy from `lax` to `none` during fresh init and in library fallbacks, ensuring AI trailers remain an explicit opt-in developer choice.
- CLI-First Universal Skills Alignment (`P-41`): Realigned universal lifecycle skills to invoke authoritative CLI commands first and fail closed with diagnostics rather than executing manual hacks.

### Fixed
- aapp release reads a done plan's Plan ID and Commits header through parse_plan_field/parse_plan_commits, ignoring example lines in the plan body (#173) (`#173`)
- add upstream tracking telemetry (ahead/behind vs remote) to status briefing (`#170`)
- document pushing worktrees to a dedicated separate remote repository in MANUAL.md (`#171`)
- docs and help name none as the default attribution mode and lax as the recommended mode when opting in; help examples use aapp ai <mode> (`#168`)
- a small fix is defined as one meeting none of the promotion criteria, whatever its line count, in AGENTS.md and the aapp-fix skill (`#95`)
- aapp test runs only the suites of the kit it runs from, never the current repository's tests, aapp.testCommand or a detected project runner; the health audit fallback is gone (`#92`)
- plan parsing no longer grants writes under the retired Emergency Hotfix Extensions heading (`#87`)
- done clears the active plan buffers only after its archive commit lands, so a failed commit leaves them bound (`#124`)
- ARCHITECTURE.md lists only the scripts that exist and gives the hook watchdog default as 10s (aapp.hookTimeout) (`#108`)
- the MANUAL names the post-done event where it still said on-done (`#110`)
- start and freeze-start refused for a plan bound in another worktree name the command that resumes it there (`#162`)
- the ledger-access test passes its name pattern through the environment, so awk prints no escape warnings and matches a literal dot (`#161`)
- the pre-done test gate sample prints one line before the tests run, naming the command and the plan it waits for (`#167`)
- a group's `done` runs the gate before committing its docs, restores them when a hook refuses that commit, and cleans up last (P-102) (`P-102`)
- clarify issue log writes ISSUES.md only without a road-map line (`#164`)
- route -h and --help after verbs to help dispatcher (`#163`)
- a bare `aapp draft` names the plan after the pickup entry's title and writes its text into §1, with a bounded slug and a draft subject within `aapp.subjectMaxLen` (P-97) (`P-97`)
- Action plugin help fallthrough, dispatcher AAPP_REPO_ROOT export, and sample plugin queue handling (`P-95`)
- an empty work queue shows no issue in the status briefing (`#154`)
- the manual names the git notes the squash at `aapp done` does not carry (`#151`)
- the squash at `aapp done` carries the last commit's AI note and every replaced commit's note (`#149`)
- `ARCHITECTURE.md` describes the squash on the plan branch (P-84) (`#150`)
- `ledger_set_archive_commit` corrects the commit an archived issue row names (`#148`)
- `/aapp` and `/aapp-status` show the output of `aapp status` unchanged, with remarks after it (`#145`)
- `/aapp` and `/aapp-status` report what `aapp status` printed, item by item, without dropping fields (`#144`)
- a fix's first commit, refused by a hook, can be retried with its `changelog` token (`#133`)
- an issue closed on the tracker is closed here at once; a plan waiting on it resumes when the fix commit is in its branch (`#142`)
- the agent CLI reference has a line for aapp offline (`#141`)
- the issue and provider suites set aapp.offlineEnabled false: a failing provider is a failure there (`#140`)
- aapp issue list asks no provider inside a plugin step; the retired issue next and allocate are no longer named (`#139`)
- the resolver tests no longer expect the issue provider to number issues through the counter (`#138`)
- the issue branch tests no longer log rows by hand (`#137`)
- a logged issue names a branch only when one is given; otherwise the development branch (`#136`)
- the agent rules and the fix, start and done skills describe fixes on the issue's branch (`#135`)
- the issues table check accepts a ledger with further columns (`#134`)
- adding files to an open group fix keeps its worktree and group, so `issue close` still lands it on the feature branch (`#132`)
- the contracts, the agent rules, the manual and the usage line of `refine … blocked` and `draft … issue` say they take any issue id, a tracker's key included (`#131`)
- a bare `aapp draft` offers the issues awaiting a plan (Incubated), not the planned ones (`#93`)
- an issue fix's changelog entry describes the change; the issue log's fix cell holds links only (`P-66`)
- when its archive commit fails, `aapp done` restores the plan, ledgers and matrix, so a retry archives the plan (`#121`)
- `aapp done` finds a TDD plan's required test files in the plan's worktree, so it no longer refuses from the main checkout (`#119`)
- write guard reads the active plan for files in subdirectories again; worktree tests follow `.workspace/{id}` (`P-62`)
- seeded hook registry header lists `on-integrate` (`#116`)
- `aapp test` keeps a suite's exit status in its default output, so an aborted suite shows as failed (`#115`)
- Refuse to consume if `[ -f "$dir/.git" ]` or if inside a linked worktree. (`#113`)
- `on-sync` SHA pin now enforced: test registers its real hash; sync refuses without the dispatcher (no unpinned fallback) (`#109`)
- Say `/aapp-fix #<num>` (`aapp issue fix <num>`); `file` only adds a file the log does not name. (`#101`)
- Refuse when the plan file has uncommitted changes: "commit them with `aapp refine` first". (`#107`)
- Union the Location paths with the `file` tokens when opening a fix. (`#105`)
- Compile without writing bytecode (e.g. `compile()` on the source, or `PYTHONDONTWRITEBYTECODE`/a temp `cfile`). (`#106`)
- Skip the check for any plan with a recorded `Base:` (it was started), not by Status. (`#103`)
- Widen non-blocking to "bug, gap or stale text"; add a final §3 checkbox to log such findings as issues. (`#102`)
- the write guard allows `.plans/` and `.agents/` writes from inside those worktrees, and by absolute path from a linked worktree (`#84`)
- the pre-commit hook allows `.gitattributes` (written by `aapp init`), so it can be committed outside a plan (`#97`)
- `aapp refine` checks the commit subject length and shape before committing, and blocks a plan on an issue with `aapp refine <id> blocked <num>` (`P-49`)
- Anchor template protocol delimiter regexes and prevent unclosed marker warning from aborting aapp init.
- Preserve Git Notes Configuration in `aapp ai notes`: Retains `notes.rewriteRef` and `union` merge strategy during note mode toggling, ensuring notes persist across amends and rebases seamlessly.
- Destructive Remote Push/Fetch Refspecs (#91): Removed dangerous refspec overwriting in `cmd_ai_notes`, preventing unintentional force-pushes or remote tracking mapping corruption.
- Lifecycle Commits & Done Verification (#81, `P-39`): Migrates lifecycle verbs to `plans_commit`, verifies recorded commits in plan headers upon completion, and dispatches `pre-done` veto hook.
- Human Lifecycle Verbs & Trailerless Commits (#81, `P-40`): Resolves issue where human terminal commits and lifecycle verbs failed in `.plans` worktree; `lax` mode allows trailerless commits to pass.
- Retired Legacy Commit Attribution Mode (`P-40`): Replaced retired `aapp.aiAttribution=commit` with actionable fail-closed migration guidance directing users to `aapp ai lax` or `aapp ai strict`.
- Bounded `plan_has_required_test_files` parser to Section 4 and outside code fences per P-37 parser boundaries (`P-35`).
- `freeze`/`freeze-start` refuse plans outside the incubator; `done` refuses plans not ⚡ In Development (#89).
- `aapp draft`: titles with `/`, `&` or `\` no longer break scaffolding; `aapp done` ledger rows carry Target Issue and summary (`P-34`, #78, #88).
- Target Files parser no longer reads blockquotes, foreign subsections or fenced examples as write targets (`P-37`, #82).
- Dispatcher Front-Door Exemption List (`P-36`): Removes `init` from front-door `REPO_ROOT` exemption in `aapp` (Rule 9), ensuring `init` fails fast when run outside an existing git repository.
- Centralized Git Root Assertion & Fail-Fast Dispatch (`P-33`): `aapp` asserts repository membership once before dispatch and exports `REPO_ROOT`; operational verbs outside a repo exit 1 with a stderr diagnostic instead of treating `$PWD` as the root. Purges the silent `|| pwd` / `|| true` root fallbacks across `lib/`. Adds `ARCHITECTURE.md` rule 9.
- Worktree Hook Test Re-Init Invocation (`P-31`): Fixes re-init test step in `tests/worktree_hooks_test.sh` to target `$KIT/aapp` rather than consumed drop-in clone path.
- Universal Worktree Hook Dispatching & Root Resolution (`P-26`): Replaces `--show-toplevel` with `git rev-parse --git-common-dir` in Tier 1 master hook wrappers (`templates/pre-commit`, `templates/commit-msg`, `templates/post-commit`) and hook injection templates in `lib/cmd_init.sh`, ensuring hooks resolve the shared `.githooks/` directory reliably across primary branches and linked worktrees.
- Test Suite Identity & Confinement Purge (`P-26`): Purges hardcoded `T <t@t>` and uncontained host repo configuration mutations across test suites (`sync_test.sh`, `install_test.sh`, `pre-commit_test.sh`, `write-guard_test.sh`, `hooks_test.sh`, `plan_resolver_test.sh`, `ai_attribution_test.sh`).
- Idempotent Worktree Hook Symlink Seeding & Ignore Hygiene (`P-26`): Seeds `.githooks` symlinks (`.plans/.githooks -> ../.githooks` and `.agents/.githooks -> ../.githooks`) on `aapp init` and ignores `.githooks` in `.plans/.gitignore` and `.agents/.gitignore` to prevent orphan branch pollution.
- Lifecycle matrix updates (`P-30`): `aapp draft`, `freeze`, `freeze-start` and `start` now re-derive `state_matrix.md` before committing instead of patching a row's emoji in place, so a plan's row moves to the correct section. Previously a frozen or started plan kept its old section and only changed colour.
- Next Action footer resolution (`P-30`): `aapp status` resolves the frozen and incubator plan suggestions from each blueprint's `Status:` line via the status registry. The previous `awk` reads anchored on numbered matrix headings and returned nothing once headings changed, silently disabling both branches of the footer.
- Plan lane bucketing (`P-30`): `aapp plan-status` reports blueprints whose status matches no registry entry under a distinct `❓ Unrecognized` heading instead of folding them into the Incubator, where a typo'd status was invisible.
- Distribution Asset Preservation, .sample Convention & CLI Discovery (`P-24`): Preserves `examples/` in `$SHARE_DIR/examples/` during `aapp install` with clean directory purging, establishes canonical in-place `*.sample` naming for reference plugins and hooks to prevent accidental execution, adds engine pattern filtering in `resolve_plugin_entrypoint` and `aapp` switchboard ignoring `.sample` files, introduces standard extension points catalog and available sample discovery in `aapp plugins` and `aapp hooks`, and validates drop-in zero-footprint isolation.
- Tiered CLI Discovery, Canonical Verb Manifest & Cheatsheet Parity (`P-27`): Adds zero-dependency `lib/verbs.tsv` manifest defining 32 verbs across 5 visual discovery tiers, implements deterministic mechanical scaffolding (`aapp draft [slug]`) with No-Dead-End fallback, refactors `aapp help` to render tiered output, adds lifecycle event catalog discovery (`aapp hooks --events`), unifies 13 repository settings into a scannable configuration matrix in `CHEATSHEET.md` and `MANUAL.md`, and adds automated parity test suites (Tests 53–59).
- Universal Skills Pruning & No-Dead-End Invariant (`P-29`): Prunes Universal Skills from templates down to 8 core cognitive workflows + plan alias, keeping retired verbs strictly in CLI; implements No-Dead-End Invariant across retained skills with 10-item candidate ceilings and dynamic state-aware Next Action footer in status briefings.
- Config-Backed Monotonic Plan ID Allocation (`P-22`): Replaces three-tier file scanning with an atomic monotonic counter in git config (`aapp.planId`) and adds optional multi-contributor provider plugin contract, superseding `#69`.
- Lifecycle Plugin Hooks & Action Plugins Engine (`P-12`): Adds zero-dependency lifecycle hook engine with hash-locked registry (`registry.tsv`), Dual Delivery dispatch (`stdin` JSON + POSIX env), and action plugin support.
- Automated Remote Worktree Synchronization (`P-10`): Adds `aapp push`, `aapp pull`, and `aapp sync` to automate synchronization across isolated orphan worktrees (`.plans`, `.agents`, `.githooks`) with `--ff-only` safety.
- Clean Break Invariant & Migration Strategy: Mandates clean-break default requiring legacy shims, backwards-compatibility fallbacks, and aliases to be explicitly declared in Section 2 of plans.
- Master Emergency Brake & Multi-Worktree State Preserver (`P-21`): Adds `aapp pause` and `aapp resume` for atomic multi-worktree collision prevention, quarantining in-flight changes into SHA-addressed stashes.
- Overview Pulse & Short Status (`lib/cmd_status.sh`): Adds high-density backlog metrics to `aapp status` banner and supports positional `aapp status short` for remote reporting.

### Changed
- README/MANUAL §14: platform verification status; non-Linux environments flagged untested (help wanted).
- Shared hook library `lib/aapp-lib.sh`: one plan parser, glob helpers and `aapp_os` for CLI and hooks; fail-closed load (`P-37`).
- MANUAL FAQ: cross-plan alignment RFC example for solo multi-agent planning.
- Deprecate Drop-In Mode & Single Global Distribution (`P-36`): Deprecates broken drop-in installation (`./aapp-kit/aapp init`), removes parent climbing and Phase 7 folder consumption from `lib/cmd_init.sh`, single-sources runtime detection in `aapp` via `AAPP_RUNTIME=installed|local`, and enforces physical canonical fast-fail check in `lib/cmd_init.sh` rejecting uninstalled clones against external repositories. Global `aapp install` retains self-consumption of temporary installer clones.
- Blueprint Status Taxonomy & Archival Authoritative Invariant (`templates/plan-template.md`, `templates/AGENTS.md`, `.agents/AGENTS.md`, `templates/skills/aapp-done/SKILL.md`): Adds `✅ Done` to the blueprint status enum and comment taxonomy, establishes the Archival Authoritative Invariant in `AGENTS.md` specifying that presence in `.plans/done/000-archive-ledger.md` or `.plans/done/` is terminal proof of completion, and updates `aapp-done` skill documentation.
- Project Documentation Strategy & Plan Template Sync: Added Documentation Conventions section to `PROJECT.MD` and anchored plan template doc sync invariant to project conventions.
- Strict Status Enum Clean Break: Purged legacy dual-syntax fallbacks (`🟠`, `🟢`, `🟡`) in favor of canonical status markers (`⚡ In Development`, `🔷 Frozen`, `📝 Refining`).
- Color-Blind Friendly Plan Status Standard: Adopted distinct silhouettes across plan lifecycle (`🟣 Under Review`, `📝 Refining`, `🔷 Frozen`, `⚡ In Development`, `🟥 BLOCKED`).
- Canonical Blueprint Planning Decoupling (`P-20`): Decoupled active plan buffer management to `aapp active`, added `aapp plan-status`, and established Canonical Planning Invariant.
- Polyglot Callable Contract Standard: Added dual-pattern contract specifications in codemap templates for system scripting and application code.
- Portability & Relative Path Enforcement: Added Section 1b pre-commit check rejecting machine-specific `file:///` URIs and absolute home paths in tracked files (`#71`).
- First-Run Onboarding Loop & Context Alignment (`P-19`): Pre-seeds pickup onboarding item and adds 3-step first-loop guidance to `aapp init` completion.
- Security & Threat Model Documentation: Formulated pair-programming trust model, 4-layer defense hierarchy, and OS containment boundaries in documentation.
- Single-Active-Plan Architecture & Worktree Isolation: Decoupled specification freeze from active coding context with per-worktree active plan buffer (`#57`).
- Flagless CLI Switchboard: Added atomic plan management verbs with disjointness activation gates preventing target collisions between active plans.
- Linked Worktree Resolution & Fail-Closed Quarantine: Resolves `.plans/` across linked worktrees via `git-common-dir` with fail-closed write protection.
- Planning-Health Pair 7: Added collision validator ensuring concurrent active plans never claim intersecting target files.
- Universal Skills & Governance Templates: Added `aapp-start`, `aapp-freeze-start`, `aapp-plan` universal skills, and updated governance templates.
- Frozen Plan Immutability & Design-Lock: Added commit-time design-lock blocking modifications to technical blueprints and blast radius on frozen plans (`#68`).
- Invariant Documentation Allowlist: Added `CHEATSHEET.md` to Section 3 always-allowed invariants alongside `README.md` and `MANUAL.md`.
- Historical AI Attribution Scrubber (`scripts/scrub-attribution.sh`): Added migration script to convert legacy co-author trailers to emailless trailers.
- Planning-Health Pair 6: Added commit hash validator asserting all recorded hashes resolve to valid commits in git object database.
- AI Attribution Suite (`lib/cmd_ai.sh`): Implemented `aapp ai-*` switchboard (`ai-status`, `ai-commit`, `ai-notes`, `ai-off`, `ai-credits`) with emailless trailers and option C git notes.
- Multi-Agent Path Authorization: Added Section 2c allowlist for Claude Code, Antigravity, Cursor, and Codex, with Section 2b hard-deny security boundaries (`#65`).
- Plan ID Canonical Standard & Shorthand Resolver (`lib/plan_resolver.sh`): Added unpadded Plan ID resolution (`P-9`, `9`), slugs, and `#` issue collision rejection.
- Planning-Health Pairs 4 & 5: Added Plan ID uniqueness validation and mechanical blocking of self-protection paths in Target Files.
- Flat Issue Ledger & Relocation Invariant: Consolidated `ISSUES.md` into a single flat database table and relocated resolved issues to archive ledger.
- Planning-Health Pairs 1-3: Added referential integrity validation between issues, priority board, and archive ledger.

### Fixed
- Plan Header Status on Archival (`lib/cmd_plan.sh`, `tests/install_test.sh`): Updates blueprint header status line to `* **Status:** ✅ Done` and appends an archival entry to `## 📦 6. Change Log` when executing `aapp done`, preventing completed plans from remaining permanently stamped as `⚡ In Development` in `.plans/done/` (#77).
- Antigravity IDE Autocomplete Parity (`P-29`, `#70`): Sets `disable-model-invocation: false` across all retained universal skills in `templates/skills/`, restoring slash command autocomplete in modern AI IDEs (Antigravity IDE, Claude Code).
- Dynamic Context Briefing Footer & Bare Ingestion (`P-29`, `#72`): Replaces static `/aapp-digest` looping suggestion in `cmd_status.sh` with state-aware Next Action evaluator and provides 3-tier fallback in bare `aapp-digest` invocations.
- Documentation Anchor Integrity & Table of Contents Synchronization (`README.md`, `MANUAL.md`): Fixes broken navigation links across the Table of Contents in both `README.md` and `MANUAL.md`. Synchronizes section numbering and titles in `README.md` (adding missing entries for Section 9 AI Attribution and Section 10 Security, and updating Section 8 Universal Skills), fixes Command Reference anchor in `MANUAL.md`, completes Section 4 subheadings, and removes decorative emojis from markdown headings (`Smart Adaptive Branch Protection`, `Flat Issue Ledger Schema`, `The Relocation Invariant & Archival Protocol`, `Priority Board`, `Issue Conciseness Invariant`) to ensure 100% deterministic, cross-platform anchor resolution matching GitHub's Markdown slugger API without trailing unicode variation selectors.
- Signature-Gated Self-Consumption (`aapp`, `lib/cmd_install.sh`, `lib/cmd_init.sh`, `lib/cmd_help.sh`, `README.md`, `CHEATSHEET.md`, `tests/install_test.sh`): Replaces unconstrained `rm -rf` basename allowlist with content-based kit signature and clean working tree checks (`is_safe_to_consume_kit_dir`), preserving directories with extra files, non-kit contents, or uncommitted modifications (#51). Expanded install test suite to 54 passing tests.
- Drop-in Target Repository Resolution (`lib/cmd_init.sh`, `tests/install_test.sh`): Resolves target repository to enclosing project root when `agent-planning-kit` or `aapp-develop-kit` is executed from outside the kit directory, preferring kit repository root only when cwd is inside it (#50). Expanded install test suite to 49 passing tests.
- Glob Path Traversal Precision & Safe Character Class Matching (`templates/blast-radius-guard.sh`, `templates/aapp-pre-commit`, `tests/write-guard_test.sh`, `tests/pre-commit_test.sh`): Implements pure-Bash `glob_to_regex` compilation and 3-tier fast path matching (`Exact` -> `Prefix` -> `Regex`) in write-guard and pre-commit engines (#56). Resolves path traversal porosity where single-star wildcards (`*`) unintentionally matched slashes (`/`), adds recursive globstar (`**`) and single-character (`?`) matching, and supports parameterized bracket character classes (`[...]`) with strict anti-"funny regex" boundaries, expanding automated test coverage to 209 test cases.
- Write-Guard Deny Schema & Telemetry (`templates/blast-radius-guard.sh`, `tests/write-guard_test.sh`): Adds `hookEventName: "PreToolUse"` and `permissionDecisionReason` to `hookSpecificOutput` in both Python and POSIX fallback paths and mirrors violation notices to stderr so agents receive actionable self-correction feedback (#52), with complete test assertions (#62).
- Deterministic Pre-Commit Worktree Changelog Verification (`templates/aapp-pre-commit`, `tests/pre-commit_test.sh`): Replaced non-deterministic 900s wall-clock mtime check on `.plans/CHANGELOG.md` with git-verified worktree status checks (`status --porcelain` and latest commit inspection) and root index staging checks (#55), expanding test coverage to 188 automated tests.
- Hook Status Enum & Draft Plan Isolation (`templates/blast-radius-guard.sh`, `templates/aapp-pre-commit`): Filters out incubator drafts (`🔴 Under Review`, `🟡 Refining`) from active plans in write-guard and pre-commit, ensuring unfrozen blueprints do not lock the blast radius or block repository commits before being greenlit (#64).

### Removed
- Dropped `--keep` Flag (`aapp`, `lib/cmd_install.sh`, `lib/cmd_init.sh`, `lib/cmd_help.sh`, `README.md`, `CHEATSHEET.md`, `tests/install_test.sh`): Restores pure zero-flag minimalism for `aapp init` and `aapp install`, while retaining signature-gated and uncommitted-change content protections (`is_safe_to_consume_kit_dir`) and preserving `aapp develop` for kit development.

### Changed
- Architecture & Codemap Sync Invariant (`ARCHITECTURE.md`, `templates/plan-template.md`, `templates/architecture.md`): Aligns blueprint template execution invariants (Invariant 5) and Phase 3 verification checklist to require keeping `ARCHITECTURE.md` and `CODEMAP.md` in sync whenever new modules, commands, or interface contracts are implemented, and updates root system architecture documentation to accurately reflect the multi-worktree engine.
- PreToolUse Matcher Coverage: Added `MultiEdit` to PreToolUse matcher in `templates/claude/settings.json` and `lib/cmd_init.sh` with automatic non-destructive settings upgrade during `aapp init` (closing matcher half of `#53`).
- Added `.git/config` and `*/.git/config` to Section 2 self-protection in `templates/blast-radius-guard.sh`.
- Added Guard allowlist metrics line to `aapp init` completion banner.
- Updated `MANUAL.md`, `README.md`, and `templates/AGENTS.md` to document the Layer 1 evaluation pipeline, allowlist configuration, and the Layer 1 tool-scoped vs. Layer 2 commit gate boundary.
- Updated `lib/cmd_status.sh` to extract and display Plan IDs alongside status badges in Pillar [3/4], and to source `lib/plan_resolver.sh`.
- Updated `templates/plan-template.md` to include `Plan ID: P-XX` metadata header.
- Updated Universal Skills (`aapp-freeze`, `aapp-done`, `aapp-digest`) and `templates/AGENTS.md` to support shorthand resolution and enforce explicit plan targets on state transitions.
- Updated `lib/cmd_status.sh` to be strictly read-only and idempotent, removing brittle legacy parser heuristics (`sed '/Resolved Issues/,$d'` and unanchored grep) while reporting priority board drift and unsequenced active issues non-destructively.
- Updated `templates/skills/aapp-done/SKILL.md` to enforce the Relocation Invariant by moving resolved issues to `000-issues-archive.md` upon plan verification.
- Automated Issue Roadmap Hygiene in `templates/aapp-pre-commit` (Section 3b) auto-pruning resolved issues (`✅` or `Resolved`) from `issues_road_map.md` in under 5ms, enforcing an active-only priority board.
- Universal AAPP Skills (`templates/skills/aapp-*/SKILL.md`) natively stored in `.agents/skills/` and bridged to `.claude/skills/` via granular relative symlinks, exposing slash commands (`/aapp-status`, `/aapp-digest`, `/aapp-freeze`, `/aapp-done`, `/aapp-release`) across Google Antigravity, Claude Code, Cursor, and OpenAI Codex (ISSUE-061).
- Decoupled Claude Code configuration (`.agents/claude/settings.json`) versioned on the orphan `agents` worktree and bridged to `.claude/settings.json`, with non-destructive adopter migration, divergence key-merging, and `.claude/` gitignore hygiene.
- Section 2 write-guard self-protection in `blast-radius-guard.sh` for `.agents/claude/*`, `.claude/settings.json`, `.agents/skills/aapp-*`, and `.claude/skills/aapp-*` closing the inode aliasing bypass.
- Automated tests for settings decoupling, gitignore hygiene, granular skill bridging, user skill preservation, clean upgrades, and frontmatter drift control, expanding the test suite to 101 automated test cases.
- Claude Code `hookSpecificOutput.permissionDecision: "deny"` and exit code 2 in `blast-radius-guard.sh` (ISSUE-001).
- Non-destructive git plumbing orphan branch creation fallback in `cmd_init.sh` for git < 2.42 (ISSUE-003).
- Deletion (`D`) diff-filter enforcement in `aapp-pre-commit` to prevent deleting Out-of-Bounds files (ISSUE-005).
- Shell extension (`.sh`, `.bash`, `.zsh`) and CLI binary support in `CORE_CODE_REGEX` (ISSUE-036).
- Extended regression tests for backticked targets, deletions, and Claude Code JSON schema (ISSUE-031, ISSUE-032, ISSUE-040).
- Phased Implementation Steps & Execution Checklist section in `templates/plan-template.md` and `.plans/plan-template.md`.
- Dual-location CHANGELOG modification check in `templates/aapp-pre-commit` supporting both root and `.plans/CHANGELOG.md`.
- Dual-location documentation resolution in `templates/AGENTS.md`, `cmd_init.sh`, and `cmd_status.sh` for `CODEMAP.md`, `ARCHITECTURE.md`, `CHANGELOG.md`, and `ISSUES.md`.
- Pure POSIX JSON decision fallback in `blast-radius-guard.sh` for zero-dependency execution without `python3` (ISSUE-009).
- Developer workspace exemption for `aapp-develop-kit` and `agent-planning-kit` in `cmd_install.sh` and `cmd_init.sh` (ISSUE-014).
- Corrupted/unclosed marker protection in `sync_agent_rules` preventing data loss when `<!-- AAPP-PROTOCOL:END -->` is missing (ISSUE-017).
- First-class `aapp develop` command linking development repositories into global paths via symlinks for live editable development.
- Master Archival Ledger seeded at `.plans/done/000-archive-ledger.md` using repo-relative paths, decoupling completed history from active `state_matrix.md` dashboards.
- Formalized `/aapp:` family command triggers and Stable vs. Edge release conventions in `templates/AGENTS.md` and `templates/release_checklist.md`.
- Smart Adaptive Branch Protection Guard in `templates/aapp-pre-commit` preventing accidental direct commits to stable branches (`main`, `master`, `production`) when active development branches exist, with full trunk-based fail-open support and `ALLOW_MAIN_COMMIT` bypass.

### Fixed
- Fixed target extraction in `blast-radius-guard.sh` and `aapp-pre-commit` when targets use backticked markers like `` `NEW FILE` -> `path` `` (ISSUE-035).
- Fixed path normalization in `blast-radius-guard.sh` to strip `$REPO_ROOT/` from absolute paths provided by Claude Code (ISSUE-002).
- Fixed subfolder cwd-relative fail-open behavior in `blast-radius-guard.sh` and `aapp-pre-commit` (ISSUE-004).
- Fixed `SKIP_BLAST_RADIUS=1` bypass evaluation order in `aapp-pre-commit` to precede CHANGELOG enforcement (ISSUE-008).
- Fixed unquoted plan variables in `cmd_status.sh` to safely handle plan filenames containing spaces (ISSUE-006).
- Fixed `ISSUES.md` table parsing in `cmd_status.sh` for bold markdown IDs and `Resolved` status filtering (ISSUE-037).
- Fixed hook manager detection in `cmd_init.sh` to warn when custom non-shell hooks are present (ISSUE-038).
- Fixed `AAPP_VERSION` subshell capture in `cmd_upgrade.sh` and suppressed installer consumption notice on upgrades (ISSUE-013).
- Fixed drop-in target repository detection in `cmd_init.sh` when initialized from standalone kit clones (ISSUE-015).
- Removed unused dead variable assignments (`IS_RESTORE`, `AAPP_IS_DROP_IN`) across CLI commands (ISSUE-018).
- Fixed relative blueprint link path in `templates/issues.md` (ISSUE-028).
- Corrected directory structure mapping in `templates/architecture.md` and `ARCHITECTURE.md` (ISSUE-029).
- Modernized and renamed example blueprint to kebab-case `examples/example-plan-unified-install-and-upgrade.md` (ISSUE-039).
- Synchronized Table of Contents anchors, syntax check descriptions, and safe orphan branch plumbing docs in `README.md` and `MANUAL.md` (ISSUE-020, ISSUE-021, ISSUE-024, ISSUE-025, ISSUE-026, ISSUE-027).
- Streamed JSON stdin in `blast-radius-guard.sh` to prevent `ARG_MAX` argument length crashes and fail-open bypass on large writes (ISSUE-041).
- Filtered resolved issues in `cmd_status.sh` roadmap parser to ensure accurate context recovery briefings (ISSUE-042).
- Safely unlinked `$SHARE_DIR` and `$BIN_DIR` symlinks before installation in `cmd_install.sh` to prevent traversing into and deleting source code (ISSUE-043).
- Replaced non-portable BSD `sed -i` with dynamic `awk` version stamping in `cmd_init.sh` (ISSUE-044).
- Cleaned up broken/dangling symlinks in `cmd_uninstall.sh` (ISSUE-045).
- Replaced obsolete POSIX `head -1` with `head -n 1` and quoted repository root expansions in `blast-radius-guard.sh` (ISSUE-046).
- Supported dash list bullets in plan status parser and trimmed leading spaces in pickup idea count in `cmd_status.sh` (ISSUE-047).
- Executed `aapp-pre-commit` via shell in `pre-commit` to prevent silent bypass when execute bit is dropped, and added explicit UTF-8 encoding in schema check (ISSUE-048).

### Changed
- Moved `SKIP_BLAST_RADIUS=1` check to hook entrypoints to guarantee emergency bypass.
- Reorganized starter files: canonical `CODEMAP.md` seeded in `.agents/`, canonical `ISSUES.md` seeded in `.plans/`, and public `ARCHITECTURE.md` & `CHANGELOG.md` seeded at repository root with automatic legacy migration.
- dummy
