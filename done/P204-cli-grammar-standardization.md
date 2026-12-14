# 🧩 Group Plan P-204: CLI Grammar Standardization
* **Created:** 2026-11-22 | **Last Refined:** 2026-11-25
* **Plan ID:** P-204
* **Changelog:** Changed: one command grammar, action before target and free text last; `aapp amend` for every plan's ledger; an `aapp group` noun
* **Commit Mode:** microcommits
* **Changelog Mode:** plan
* **Status:** ✅ Done
* **Emergency Hotfixes:** #306
* **Base:** `066fdcf0` (develop)
* **Worktree:** .workspace/P204 (feature/cli-grammar-standardization)
* **Feature Branch:** feature/cli-grammar-standardization
* **Members:** P-156, P-205, P-208, P-153, P-206, P-210, P-211, P-212, P-213, P-214, P-217, P-218, P-219, P-220, P-230
* **Commits:** `f9e3fd3a`
<!-- A group plan writes no code. `aapp start <group> [base <branch>]` cuts `feature/<slug>` from the parent
     branch; members are planned with `aapp draft <slug> group P-204` (or `aapp plan join <id> P-204`) and
     start from the feature branch. `aapp done <group>` refuses while a member is open, applies the sections
     below, runs the pre-done gate on the feature branch and merges it into the parent. -->

> **Read this whole plan before starting or resuming any member.** §1 says why the group exists and how its success is measured; §2 holds the decisions every member keeps; `## Architecture & Codemap` is the target architecture. A member's own plan is read against them.

---

## 1. Goal
The kit's commands follow one grammar, `aapp <noun> <action> <target> [ <keyword> <value> ]... [ <token> ]... "<text>" [ json ] [ quiet ]`, read by one argument reader and answered through one result renderer, built in member plans that land on the group's feature branch. Every command of the kit moves in this group, in one pass. Develop keeps today's commands, rules and skills until the group merges, so no one meets half-changed arguments: the group is run with develop's `aapp`, and each member tests with `./aapp` in its own worktree.

Merge criterion: every member archived and the pre-done gate green on the feature branch.

## 2. Shared Decisions
- **Grammar:** `aapp <noun> <action> <target> [ <keyword> <value> ]... [ <token> ]... "<text>" [ json ] [ quiet ]`.
- **Allow-list:** each runner declares its spec at the top of its module: its targets (each with a count and the check of its kind, the existing function, never a new one), its keywords (each with a count), its tokens, its number of texts and whether it takes `quiet`. The counts are `one` (exactly one), `optional` (zero or one), `one-plus` (one or more) and `optional-plus` (zero, one or more), each matching its help notation; only the last target may be `optional`, `one-plus` or `optional-plus`. Any other argument refuses the whole command before any write, even when every other argument is valid.
- **Tokens are one word:** two words become one with a hyphen (`land-now` replaces `land now`; as `keep-branch`, `force-cleanup`).
- **Texts:** a command takes a fixed number of positional texts (0, 1 or 2), each required and non-empty, after every keyword and token. An optional text is always a keyword value, never a bare text. A reason is always `reason`: the keyword `reason "<text>"`, the placeholder `"<reason>"`, a table column, a ledger state (`withdrawn · <reason>`), an event payload field; the term `why` leaves the kit; `note`, `changelog`, `summary`, `heading` and `msg` keep their own meanings. The shell removes quotes, so the kit cannot tell a quoted text from a word: an argument equal to a word of the spec is that word.
- **Flags:** `json` and `quiet` are read from the end only, in either order, each at most once; a trailing `json` or `quiet` is always the flag. `json` is accepted by every command; `quiet` only where the spec allows it.
- **Help notation:** an optional part in brackets with a space inside each, `[ reason "<text>" ]`; a mandatory part without brackets; alternatives `( add | remove )`; an optional repeat `[ file <path> [ file <path> ]... ]`; a required repeat `<id> [ <id> ]...`; ASCII `...`. A verb contract's first line is the one place a form is written, and `aapp help <verb>` prints it; "How to read a command line" in `docs/reference/02-cli-commands-and-verbs.md` explains the order, the notation and the counts to people (P-156), with a legend in `CHEATSHEET.md`; a refusal ends with `see 'aapp help <verb>'`, so runners hold no usage strings.
- **One reader (P-156):** `AAPP::Util::args_read($spec, @args)` returns `(RETURN_OK, \%parsed)` or `(RETURN_FAIL, $message)` and prints nothing.
- **One result and one renderer (P-156):** every command's `run`, and the dispatcher's own refusal, returns `{ rc, message, data, notices }`; a refusal is a result. `AAPP::Runner` renders it: text (the message and the notices, quiet honoured) or JSON (the envelope with the command's own fields at the top level, `message` for a command without a record of its own, the error document on failure; `docs/reference/08-output-json.md` stays at version `1.0`, fields are only added). Helpers return explicit values, never `return undef`; a failure travels as `(RETURN_FAIL, $message)` up to the result.
- **A declared stream:** `aapp test` keeps its TAP stream while it runs, and its result comes at the end through the renderer (counts, the failed tests as `data`); with `json` the stream goes to stderr, so stdout holds one object.
- **Word checks (P-156, P-213):** `AAPP::Util::allow_list($given, @list)`: exact membership of a list, a hash lookup with no pattern and no case folding. `AAPP::Util::snake_word($given, $allowed, $max_len)`: one snake word (`^[A-Za-z0-9_]+$`), at most `$max_len` characters, matched regardless of case against a list or a single text; it returns the allowed spelling. Issue severity is the kit list `ISSUE_SEVERITIES` in `AAPP::Constants`, checked by `allow_list`. Issue type is the project's list in `aapp.issueTypes` (default `CORE`), each of its words one snake word of at most `ISSUE_TYPE_MAX_LEN` 32 characters (`snake_word`, when the list is read): the area, the where, or what the issue is; checked by `allow_list`, and stored and printed in the list's own letters. Both are positional and required in `issue log <sev> <type> "<symptom>"` and `pickup draft <key> issue <sev> <type>`; both commands check the lists, and a type from a tracker, on an old row, or removed from the list makes `Health` warn, never refuse. Adoption lists the setting (`[SET-ISSUE-TYPES]`), which a team keeps equal across its clones.
- **A trailing `help` prints help at every layer:** a last argument `help` (`-h`, `--help`) after any noun or word prints that command's help and runs nothing; `help` is never a value or a text (P-156).
- **A bare noun prints its help:** a noun given without a word (`aapp hooks`, `aapp pause`) prints `aapp help <noun>`'s text and exits 0; an unknown word is refused (P-156's dispatcher).
- **One name per command; aliases in one table:** a command has one canonical name. An alias exists only for a convention (`--version`, `-v`, `-h`, `--help`, `update`), in `lib/aliases.tsv` (`alias<TAB>canonical<TAB>reason`), read by one lookup in `AAPP::Runner` that the dispatcher and the `aapp` entry use: the canonical name first, then the table, else the refusal (P-156). A rename in a later release is a line in that table.
- **Text is tested as text:** a function that only reads text or arguments (a spec check, a line parser, a form check, the reader itself) is tested by calling it directly on text: no repository, no git, no sandbox.
- **Commit subjects name their noun and event:** `<noun>(<event>): <text>` (`amend(request): …`, `group(add): …`, `pickup(edit): …`, `plan(block): …`); `plan(refine):` stays the event of a plan's own edit (`plan commit`, `closes`, `tdd`).
- **One pass over every command:** every runner under `lib/AAPP/Runner/` moves in this group; no member leaves a command for a later plan. Each member's §3 has one task per command, naming that command's tests.
- **The first member to change a command moves its runner:** a runner moves to its spec, the reader and its result, whole, in the first member that changes its command: its arguments or its answer. A member that only edits a runner's internals, a hint or a message does not move it. A new runner is built on the reader from the start.
- **A second path until the last member:** a command not yet moved still prints and returns a bare number, and the renderer accepts it, so the suite stays green on the feature branch. The final member removes that path and checks that no command returns a bare number. Develop keeps today's commands until the group merges.
- **The final member (P-220) is the clean-up log:** it stays `📝 Refining` until its turn; any member adds a clean-up task to it with a §2 line saying what is removed and why. It owns the kit's shared texts (`templates/seeds/AGENTS.md`, the skills and seeds that name command forms) and a test that every form follows the help notation. One exception: a member that adds a `daily` verb to `lib/verbs.tsv` adds that verb's row to the seed's CLI Reference table itself, since `t/core/verb_contracts.t::test_daily_verbs_in_agent_reference` checks every daily verb is there and the suite stays green at each step.
- **Issues in the group's way:** #286, #282, #281 and #283 are fixed before the group starts. An issue in a member's files is closed by that member (`aapp plan closes add`).
- **A kind switch, not a forward chain:** `aapp plan start`, `aapp plan freeze-start` and `aapp plan done` pass through one switch in `AAPP::Runner::Plan` (P-153): the id's form, the file, its kind (`plan`, `group`, `mini`, from the title or the file name), then the delegate of that kind, in process; a mini plan is refused, naming the command that lands it. No runner branches on kind. `aapp issue abort` ends an open fix, or withdraws the issue when none is open (P-210). Each resolution is one place.
- **`aapp plan <word>` is canonical; the short forms are aliases:** `draft`, `tdd`, `freeze`, `start`, `freeze-start`, `done` and `active` are lines of `lib/aliases.tsv` forwarding to `plan <word>`, for the skills and daily use; a new plan word needs no top-level name. `plan-status` leaves.
- **Each plan documents its own change:** a member updates the user pages its change touches (`README.md`, `MANUAL.md`, `CHEATSHEET.md`, `docs/`) in its own Target Files, while its context and internals are known; no documentation plan waits for the group.
- **Clean break:** an old form leaves the kit; nothing detects, names or migrates it.
- **One amendments verb:** `aapp amend <action> <pid> …` for every plan and every action, `heading` and `decision` included; `<pid>` is the plan you work on, which links the entry to it. No `for <owner-id>`, no `group` scope token.
- **The ledger follows the plan named:** found by the one resolver, `AAPP::State::ledger_file`, on the one plan reader: its kind from its title (`is_group_plan`), its group from its header (`plan_field($file, 'Group')`). A group plan's entries go to its own `## 📋 Amendments Ledger`; a plan's go to its group's ledger when it has a group (where the other members see them), else to its own `### Amendments`. A group id therefore names the group's ledger.
- **A request belongs to the plan that makes it:** its owner is the requester, the plan its line already records; the line's `· for P-<n>` part leaves.
- **Heading requests are the only requests against the group plan:** they change its `## Architecture & Codemap` sections.
- **Requests return to their plans:** at a group's `done` the amend module moves each file request from the group's ledger into the plan it belongs to; heading requests stay on the group plan. The group's `done` calls it before it archives the group. Members are mostly archived by then. A plan file in `done/` or `release/*/plans/` is otherwise terminal: this move and `aapp amend archived` (P-208) are the only kit writes into one.
- **Group commands live under `aapp group`** (P-153); `aapp plan` keeps the words for plans.
- **Existing groups:** every group plan in `.plans/current/` is brought to the new form once (its request lines lose `· for P-<n>`), and its `done` moves its requests like any other group's. Archived groups stay as they are.

## 3. Members & Order
Members run in eleven steps, at most two at once; each lands on the feature branch, and the other lane rebases onto it (`aapp plan rebase`). The two members of a step share no file: `aapp plan conflict-check` on them passes. A file found shared during development is owned by the member listed first in the step; the other waits or requests it through the ledger.

| Step | Lane A | Lane B |
| :--- | :--- | :--- |
| 1 | P-156 | — |
| 2 | P-205 | P-213 |
| 3 | P-153 | — |
| 4 | P-206 | P-212 |
| 5 | P-217 | P-214 |
| 6 | P-210 | P-208 |
| 7 | P-219 | — |
| 8 | P-211 | — |
| 9 | P-218 | — |
| 10 | P-220 | — |
| 11 | P-230 | — |

1. **P-156** (`P156-command-reader-and-result.md`): the reader (`args_read`), the flags in `Runner.pm`, the result and its renderer, the second path, `snake_word` and the issue-field constants; #200, #280. First: every other member builds on it.
2. **P-205** (`P205-amend-verb.md`): `aapp amend request | approve | refuse | withdraw | decision | deviation | status`, the ledger from the plan's header, and the move of requests into their plans at a group's `done`. It takes the ledger words P-153 drops, and both change group `done`.
3. **P-208** (`P208-amend-archived-plans.md`): `aapp amend archived`, a small correction to an archived plan, worked in a mini plan from the development branch and recorded in that plan. After P-205: it is an action of the amend verb; it waits for #286 (the `pre-done` gate on mini plan landings).
4. **P-153** (`P153-group-noun-and-architecture-spec.md`): the `aapp group` noun without the ledger words, its runners built on the reader; the kind switch in front of `plan start`, `freeze-start` and `done`; the short forms as aliases; it moves `Plan/Draft` and `Plan/Restore` (both lose `group`), and `Plan/Join` and `Plan/Leave` leave; #220. After the amend verb.
5. **P-206** (`P206-group-landing-switch.md`): a group's `* **Landing:** feature | parent`, set only by `aapp group landing <gid> feature|parent` before freeze; `parent` lands each member on the group's parent; `Group/Landing` built on the reader. After P-153 (the `aapp group` noun).
6. **P-210** (`P210-issue-lane-grammar.md`): every issue command (`log`, `hotfix`, `fix`, `queue`, `close`, `abort`, `list`, `commit`, `branch`, `note`) and `Offline`; `issue log <sev> <type> "<symptom>"` with the lists, `fix … [ reason "<text>" ]`, `abort` resolves by state; `Health.pm`, the adoption item and the configuration page. After P-206 (both change `Issue/Fix.pm`).
7. **P-211** (`P211-commit-grammar.md`): `aapp commit [ options ] "<msg>"`, `aapp commit request <n> "<msg>"`, `aapp commit amend [ msg "<msg>" ]`, `adopt`, `record`, every hint naming them. After P-208 (the C mini plan's hint) and P-210 (the fix commit hints).
8. **P-212** (`P212-pause-hold.md`): `aapp pause hold [ shared ] [ reason "<text>" ]`, `status`, `resume`.
9. **P-213** (`P213-pickup-grammar.md`): every pickup command; `add`, `edit`, `draft` with the texts last, `draft … issue <sev> <type>` through `snake_word`; `pickup(<event>):` subjects.
10. **P-214** (`P214-plan-arguments.md`): every `plan` and `review` command no member before it changes (`Plan/Abort`, `Active`, `Block`, `Unblock`, `Closes`, `Commit`, `ConflictCheck`, `ConflictFree`, `Done`, `Freeze`, `FreezeStart`, `Queue`, `Rebase`, `Rename`, `Start`, `Status`, `Tdd`, `Review/*`); `plan abort … [ reason "<text>" ]`, `plan closes <id> ( add | remove ) <num>`, `review flag` with its finding last; `plan(block|unblock|rename|queue):` subjects; #260, #239, #272, #273, #287. After P-153.
11. **P-217** (`P217-core-commands.md`): `status`, `help`, `test` (its declared stream), `release`, `develop`; #233, #214.
12. **P-218** (`P218-setup-and-hook-commands.md`): `init`, `install`, `upgrade`, `uninstall`, `version`, the hook commands, `plugins`, `plugin-status`; #275.
13. **P-219** (`P219-remote-commands.md`): `sync`, `pull`, `push`, `companion`, `note` (`stage` with its text last), `ai`; #266, #225.
14. **P-220** (`P220-cli-grammar-cleanup.md`, `📝 Refining` until its turn): removes the second path; the shared texts; the notation test; the clean-up tasks the members add.
15. **P-230** (`P230-call-with-message-removal.md`): `call_with_message` and `outcome` leave; the engine functions return their message. After P-220.

## Architecture & Codemap
*Every changed section of `ARCHITECTURE.md` and `.agents/CODEMAP.md`, written out whole in a ```` fence, under the exact heading it has (or will have) in the file. Members do not edit these files; read the sections here as the target architecture. At the group's `done` a section replaces the file's section with the same heading, or is added at the end. `aapp plan commit` records a base line above each fence: `done` refuses a section the file changed meanwhile. Write `No changes.` under a file that keeps its content.*

### ARCHITECTURE.md
<!-- aapp-base: fa75b6800ba455f766019cc5e8a53e8aabbb96250196d126fe1e4f70ec860b8a -->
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
│       ├── Util.pm        # Central reused helpers (plan_number, plan_sort, args_read: the one argument reader); one implementation each
│       ├── Logger.pm      # The one agent output line, structured event emitter (`log_event`) & log file (`aapp.logFile`, no emoji)
│       ├── Runner.pm      # CLI entry, signals, crash handling, exit codes
│       ├── Config.pm      # Multi-level INI (`main.conf`) & single-pass git config reader, plan status registry (`aapp.planState.*`)
│       ├── Paths.pm       # Single-pass repository/worktree path resolver, kit locator (kit_dir), template resolver (template_path), scratch file (scratch_path), globs, OS & named locks
│       ├── Git.pm         # The one git runner (fork, pipes, non-blocking stdin), caches & repository paths
│       ├── Git/           # One module per git action: Config, Refs, History, Index, Tree, Worktree, Remote
│       ├── Text.pm        # Decorative-only emoji normalizer, UTF-8 char length, wrap & cut
│       ├── JSON.pm        # Deterministic ordered JSON builder, pretty-printer, envelope & reader
│       ├── Output.pm      # Shared terminal & JSON record renderers
│       ├── State.pm       # Single-pass workspace state model (buffers, plans, claims, ledgers, note store)
│       ├── Doc.pm         # Document model: blocks, fences, selectors, save & move (P-163)
│       ├── Doc/Plan.pm    # The plan kind: head fields, default sections, the protocol block (fill, empty), every plan line format
│       ├── Doc/Group.pm   # The group kind: head fields (Landing), chapters, members order, the spec up to its delimiter
│       ├── CommitEngine.pm# Unified .plans worktree commit engine (plans_commit)
│       ├── Health.pm      # 8-pair mechanical planning health validator
│       ├── Pickup.pm      # 4-field entry parser, safe path resolver, relative age & dynamic categories
│       ├── Governance.pm  # Pluggable external lifecycle governance protocol (`aapp.governance*`, HITL/strict/lax/autonomous)
│       ├── HookDispatcher.pm # Lifecycle hook & action plugin dispatcher (SHA-256 + watchdog)
│       ├── Attribution.pm # AI identity resolution, trailer decorator & staged note writer
│       ├── Adoption.pm    # Adoption checklist rules catalogue, sync engine & open-task counter
│       ├── GroupDocs.pm   # Group plan ARCHITECTURE.md / CODEMAP.md section stamper & applier
│       ├── Issue.pm       # Issue domain helpers, provider exchange, outbox & fix-worktree engine
│       ├── MiniPlan.pm    # Mini plans of issue fixes and `land-now` amendments: worktree, squash, landing
│       ├── Review.pm      # Plan review: RFC in design, signed findings and fixes in development
│       ├── Plan.pm        # Plan lifecycle, worktree (wt_*), squash (sq_*) & integration (ig_*)
│       ├── Rebase.pm      # Named stash set-aside/put-back (refs/aapp/stash/<id>) & rebase onto a parent
│       ├── Sync.pm        # Kit worktree push, pull & sync (core git or the on-sync handler)
│       ├── Hook.pm        # Lifecycle events catalog, hook registry & plugin audit, hooks test, hooks hash
│       ├── Pause.pm       # Emergency brake: snapshot, work set aside through Rebase, status & resume
│       ├── TestRepo.pm    # Single prepared mock repository builder (setup_shared_repo, pools L, S, C, G, I, D)
│       ├── Tests.pm       # Test engine (`aapp test`): shared repo (`setup_shared_repo`), log-event slicing, fixture copies, watchdog, parallel workers, recap
│       ├── Hooks/         # Hook implementation modules (PreCommit, CommitMsg, PostCommit, PostRewrite, WriteGuard, PreCommitDevelop)
│       └── Runner/        # Universal CLI command hierarchy (single-parameter dispatch; top-level verbs such as Amend.pm & nouns Plan/, Group/, Issue/, Pickup/, Review/, Pause/)
├── templates/             # Hook entrypoints, skills and the template home (read in place, never copied into a project)
│   ├── pre-commit, commit-msg, post-commit, post-rewrite # Hook wrappers git runs: find their AAPP hook beside them, run no git
│   ├── blast-radius-guard.sh # Layer 1 PreToolUse write-guard Perl entrypoint
│   ├── aapp-pre-commit    # Layer 2 Authoritative pre-commit Perl entrypoint
│   ├── aapp-pre-commit-develop # Develop-only contract correspondence hook entrypoint
│   ├── aapp-commit-msg    # Commit-msg conciseness & trailer validator Perl entrypoint
│   ├── aapp-post-commit   # Post-commit Option C staged note attacher Perl entrypoint
│   ├── aapp-post-rewrite  # Post-rewrite commit SHA mapper Perl entrypoint
│   ├── documents/         # Plan, group plan (with its Amendments Ledger) and RFC templates
│   ├── checklists/        # Refine checklist, execution invariants, execution skeleton
│   ├── seeds/             # Starters `aapp init` copies once (ledgers, adoption, PROJECT.MD, codemap, architecture, changelog) and the managed AGENTS.md, pickup.md, release_checklist.md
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

<!-- aapp-base: aa048422bf14218725f39e33fa4877f8809bd478e752ae2e438bcf2a06fedc16 -->
````markdown
#### Plan Worktrees (P-54)
Opt-in (`aapp.planWorktrees`): a plan's first `start`/`freeze-start` creates its own branch (`aapp.planBranch`, `--no-track`) and worktree, cut from the development branch (`AAPP::State::dev_branch`) or, for a group member, from the group's landing branch (`AAPP::State::group_branch`: its feature branch, or its parent under `* **Landing:** parent`, P-206), and binds the plan in that worktree's buffer only. An in-place `start` records the checkout's `HEAD` as the Base. The kit reaches the worktree through relative symlinks (`.githooks`, `.agents`, `.plans`, `.claude`) excluded via the common `info/exclude`, never copies, so there is still one plan store and one hook engine. Creation is a transaction (`wt_prepare`, `wt_create`, `wt_locate`, `wt_fail` in `AAPP::Plan`): worktree → links → bind → `on-start` (may rename/move) → read-back → record `Worktree:`/`Base:` → commit, with a snapshot rollback (`AAPP::Plan::snapshot`) on any failure. Issue fixes stay on the development branch (`issue fix` refuses inside a plan worktree); plans take fixes by rebase only. The `post-rewrite` hook (`AAPP::Hooks::PostRewrite`) keeps `Commits:` true across rebase and amend. `done` lands a worktree plan in its parent branch, the branch its `Base:` names (`AAPP::State::integrate_target`; no setting moves it): with `aapp.integrate` = `squash`/`ff`/`hook` or that strategy word; under `manual` (seeded) `AAPP::Plan::ig_decide` asks a terminal before any check, write or lock, and refuses without one; `no-integrate` archives only. `target <branch>` is a one-run choice for a plan in no group whose parent is gone, refused for a group and a member. The landing happens after all checks ran before the archive (ancestry, clean main checkout, open issue fix under the issue lock, hotfix cap, a registered `on-integrate` for `hook`); the mutating engine (`ig_*` in `AAPP::Plan`) runs after the archive commit and is safe to retry; cleanup refuses when sensitive ignored files would be deleted unless they are quarantined into the git common dir.
````

<!-- aapp-base: 941ff299be1c1f1464574d454c697a1f6cd5db4b0757db5988fee3089300c817 -->
````markdown
#### Plan Groups (P-64)
A group plan (`# 🧩 Group Plan P-<n>:`, the one marker verbs read) is a planning container for several member plans (`* **Group:**`, listed in its `* **Members:**` and in its `## 3. Members & Order`), managed under one noun, `aapp group` (P-153), and read and written through `AAPP::Doc::Group`. It holds its own `## 📋 Amendments Ledger` (P-130); its specification ends at `<!-- AAPP-GROUP-SPEC:END -->`, the part `aapp group spec` projects. `ARCHITECTURE.md` and `CODEMAP.md` changes live whole in the group plan and are applied by heading (`AAPP::GroupDocs`), guarded by checksum base lines (`<!-- aapp-base: … -->`); members never edit them. Groups do not nest. Its `* **Landing:**` (`feature` | `parent`, written only by `aapp group landing` before freeze, P-206) names where members start and land (`AAPP::State::group_branch`): its feature branch, or its parent, no feature branch cut. Fixes stay on the development branch, except group-caused ones (`issue fix … group`), which land on the group's landing branch. Its lifecycle (landing, members, ownership, the ledger, `done`) is *Group Lifecycle: Ownership, Amendments, Done (P-103)*.
````

<!-- aapp-base: de2365ac6594e5ffc347ef336c85d67e56ad43512075a03692576dd48bbbe7b1 -->
````markdown
#### Plan Abort (P-69)
`aapp plan abort <id>` is the second way out of `.plans/current/`: `done` without the code. Every refusal comes before any change; the archive to `.plans/aborted/` (plan, `000-aborted-ledger.md`, issue row, plans queue line) is one commit under the snapshot `done` uses; the worktree and branch go only after that commit lands. The direction is one-way: a plan's abort hands its Target Issue back as 🟡 `Incubated` and never closes or withdraws it. A plan without its own worktree keeps its commits; nothing is reverted. A group plan's abort removes the whole group (open members, its feature branch when it has one) after a confirmation.
````

<!-- aapp-base: 610629f205c4f5fc329a8cfc4af9564f88003c05049cffe3e3404447003ec73e -->
````markdown
## Group Lifecycle: Ownership, Amendments, Done (P-103)

**A plan in development belongs to its checkout (P-99).** An edit of a plan in development (`aapp plan commit`) runs only from its recorded worktree, or, for a plan without one, from the checkout whose active-plan buffer holds it. Elsewhere it is refused, and the refusal says what to do instead: tell the developer, log an issue, or add a pickup line. Ownership rests on the place, never on something an agent holds: sessions lose memory on a reboot or a session cap. Verbs that write defined fields (commit hashes, blocked state, closes, a group's members, amendment requests) run from any checkout. Every plan edit fires `pre-refine` (gate), `on-refine` (in-transaction) and `post-refine` (observer), with the kind of edit in the payload. The design lock also covers a frozen group's `## Architecture & Codemap`.

**Members are never amended after start (P-101, P-130, P-205).** Every plan's amendments go through one verb, `aapp amend <action> <pid> …`, naming the plan worked on; the ledger follows it (`AAPP::State::ledger_file`): a group plan's own `## 📋 Amendments Ledger` (`### Scope Requests`, `R<n>`; `### Decisions`, `D<k>`) for the group and its members, the plan's own `### Amendments` otherwise; a deviation always goes to the plan's own. A member's session requests a file (`aapp amend request <pid> file <path> "<reason>"`) or a correction of a group heading (`… heading "<heading>" "<reason>"`, the only request against a group plan); a request belongs to the plan making it, its requester. With `aapp.amendmentApprovalRequired` (default `true`) an approver, a person or a managing agent, approves it (`aapp amend approve <pid> <n>`; with `false` a file request is approved when made). Approval edits no plan's §4: the write guard and the pre-commit hook let the requester write that file until its one commit, `aapp commit request <n> "<msg>"` (trailer `Amendment: R<n>`, not recorded in the requester's Commits). With `land-now` that commit lands at once on the ledger plan's branch, built on its tip under the `integrate/<parent>` lock (refused when the file moved there), and the requester rebases, dropping its copy; otherwise it lands with the requester's `done`, which finds the commit by the trailer (the squash commit under a squash). A landed request is recorded in the requester's plan: the file in its Target Files and a `### Amendments` line at the end of its §4 with the landed hash, the only lines the design lock accepts there. The requester's `done` closes its requests (`closed · landed`, `unused`, `withdrawn`), `plan abort` withdraws them, and a later change to the file is a new request. At the group's `done` the file requests return to their plans (`AAPP::Runner::Amend::return_requests`): landed lines leave the group, refused, withdrawn and unused ones are appended to the requester's `### Amendments` in `done/` or `release/*/plans/` (`AAPP::Plan::archived_file`); heading requests, decisions and `new member` lines stay. A small correction to an archived plan is `aapp amend archived <pid> file <path> "<reason>"` (P-208): approved as any request, worked in an amendment mini plan cut from the development branch, landed there as one amendment commit and recorded in the archived plan, its own `### Amendments` its ledger. Members rebase onto the landing branch as they take a parent's commits; status shows the order. Request lines move by verbs only; `aapp amend status <pid>`, `plan-status` and `status` show them. The ledger is the group's ordered record of what its planning missed; the plans hold the after-care with their own logic. The group plan's `## Architecture & Codemap` stays the one guide: a correction is written into it and recorded as a decision (`aapp amend decision <pid> <n> "<reason>"`) in the same commit, and members read the specification (`aapp group spec <gid>`, or the plan up to `<!-- AAPP-GROUP-SPEC:END -->`) at start and at every session start or resume.

**A group's `done` gates before it claims delivery (P-102).** With every member archived and the requests returned to their plans, checks and the gate run on the feature branch first; only then are the `ARCHITECTURE.md` sections and the umbrella changelog entry committed, restored by `reset --hard` when a hook refuses that commit. The group is archived, the parent fast-forwarded, the `.agents/CODEMAP.md` sections committed, and cleanup runs last. A `parent` group (P-206) has no feature branch: its sections and changelog entry are committed in a temporary worktree on a branch cut from the parent and land through the same integration, its preconditions included; nothing else is merged, and the worktree and its branch are removed, after a refusal too.
````

<!-- aapp-base: c56c15d6e99bf46d29cd03258f346f5c90b3291c5fa43673addc34e07d2ef012 -->
````markdown
#### Issue Fix Safeguards & Size Limits (P-82)
An issue fix is small by measure, held to a bounded scope checked mechanically at `aapp issue close`: at most 3 changed files (`aapp.fixMaxFiles`, default 3) and 25 changed lines (`aapp.fixMaxLines`, default 25), with `0` disabling either limit. A fix exceeding limits cannot land: `close` prints the numbers and directs the developer to `aapp issue abort <n>` followed by `aapp draft <slug> issue <n>` to promote the fix to a blueprint. Every changed file must be declared before it is touched: files outside the issue row's `Location` require an explicit reason, one for the files declared (`aapp issue fix <n> file <path> reason "<text>"`), committed to the mini plan beside each file (`- [ ] `<path>` -> <reason>`) and mirrored to the issue's out-of-band notes as one note (`file <path>: <reason>`); undeclared changed files are refused at `close`. Guard Section 2 protected files (`.githooks/*`, skills, IDE rules) are barred from mini plans entirely. Finally, opening a fix or adding a file warns if an active plan in `⚡ In Development` already targets that file (`aapp.fixCollision refuse` turns this into a refusal overridden only by `force`), protecting concurrent plans from silent rebase collisions while ignoring blocked plans.
````

<!-- aapp-base: 93f4ddb04666eea278cccc9aeac674f7a9ebfdb8299e97053faf0823abb09b3a -->
````markdown
## Output: Records, Terminal, JSON (P-91)

`aapp status` and `aapp issue list` collect what they show into records first: structured records holding raw values (slugs, ids, dates, full text). Two renderers in `AAPP::Output` and `AAPP::JSON` print the records and compute nothing, so the outputs cannot disagree.

* **Terminal.** Every line within `aapp.statusOutputWidth` characters (default 85). An item's long text wraps with a hanging indent (`AAPP::Text::out_wrap`); an issue's facts stand on a line of their own, the symptom below it. The briefing cuts long text (`aapp.statusTextMax`, `AAPP::Text::out_cut`) and caps long lists (`aapp.statusItemsMax`); `issue list` never cuts. The full text stays in its file.
* **JSON.** A bare `json` token prints one JSON object on stdout and nothing else: the document, or, when the run fails, an error document (`error.code`, `message`, `aapp_config`, P-100), the exit code saying which. A JSON run never waits for input; the lines its steps print on the way, warnings among them, go to stderr. Its `state` (`notice`, `warning` or `error`, from the final return code) says how it ended: a run that warned still exits 0, so a reader checks `state` every time. Its fields are a contract, versioned and documented in `docs/reference/08-output-json.md`; adding a field keeps the version, renaming or removing one raises it. Text is verbatim (inline Markdown as written), absent values are `null`, enums are lowercase slugs.

`AAPP::JSON` is the kit's single JSON builder, 2-space pretty-printer, and reader (taking ordered `@_` key-value pairs so keys always appear in the order documented in `08-output-json.md`, without `JSON::PP` or `python3`).
````

### .agents/CODEMAP.md
<!-- aapp-base: 10f3d13a5d7f2232c94dcb1676d473c91b5fd937ada1c5a791fbb1abc461d899 -->
````markdown
### 🧱 Core State, Config, Paths, Text & JSON (`lib/AAPP/`)
* **`lib/AAPP/Constants.pm`:** Every default the modules use (widths, limits, waits, retries, remote, branches, modes, kit and state folder names, JSON format version) and the declared return numbers with their exit codes; the issue fields (`ISSUE_SEVERITIES`, `ISSUE_TYPE_MAX_LEN`, `DEFAULT_ISSUE_TYPES`); no module hard-codes a default.
* **`lib/AAPP/Util.pm`:** Central reused helpers, one implementation each: `plan_number`, `plan_sort` (plans by number, not as text), `args_read` (P-156: a command's arguments read against its spec, the allow-list; `(RETURN_OK, \%parsed)` or `(RETURN_FAIL, $message)`, printing nothing), `snake_word` (one snake word against a list or a single text, any case, the allowed spelling returned), `allow_list` (P-213: exact membership of a list, a hash lookup, no pattern, no case folding). Contract `lib/docs/core/util.md`.
* **`lib/AAPP/Logger.pm` & `lib/AAPP/Runner.pm`:** The one message line (`print_msg($rc, $message, $level)`, the only function that prints and logs a message: the tag from the rc, `ERROR` for a failure, `WARN` for `RETURN_WARN`, `NOTICE` at level 0 and `INFO` at level 1 for success; `[ TAG ] [ <command>:<word> ] text`, the command set by the dispatcher, a hook's own name in a hook; printed and logged by `aapp.verbosity`, level 0 the command's final message, level 1 every step), structured event emitter (`log_event($command, $event, \%data)`), and optional log file (`aapp.logFile`, UTF-8, no emoji, the time then the printed line); the CLI entry with signal handling, crash reporting, the trailing flags `json` and `quiet` (read from the end only; `quiet` is verbosity 0 for the run; under `json` step lines go to stderr), universal single-parameter layered dispatch (`run`), the one result renderer (a command's `{ rc, message, data, view }`: as text the final message at level 0 and the view as it is, or the JSON document of `docs/reference/08-output-json.md` with its `state`, the error document on failure), and exit codes from return numbers. Contract `lib/docs/core/runner.md`.
* **`lib/AAPP/Config.pm`:** Multi-level INI (`main.conf`, `System > User > Repo` inverted precedence with upper-level allowlist) over `AAPP::Git::Config`'s one `git config --list -z`, plus Plan Status Registry (`aapp.planState.*`, matching by canonical name after `AAPP::Text` emoji stripping). No module runs `git config --get`: git's own layer (`git_get`, `git_get_all`), writes that keep the cache current (`set`, `add`, `unset`), the remotes (`remotes`, `remote_url` with `insteadOf`), and `override` for a test's settings in memory (P-155). `issue_types` (P-213): the project's issue types from `aapp.issueTypes`, a space-separated list in its own letters, each word one snake word of at most `ISSUE_TYPE_MAX_LEN` characters; `DEFAULT_ISSUE_TYPES` when unset.
* **`lib/AAPP/Paths.pm`:** Single-pass repository and worktree path resolver (through `AAPP::Git::repo_paths`; it starts no git of its own), the one kit locator (`kit_dir`, OS-aware; the installed kit as its real path), the one template resolver (`template_path`) and the scratch file's path (`scratch_path`) (§6), the kit worktree a path lies in (`kit_worktree`, from `%KIT_WORKTREES`), glob matcher (`glob_to_regex`, `match_pattern_list`), platform detector (`aapp_os`), named lock engine (`lock_acquire`, `lock_release`, `lock_held`, `holder_alive`), and the kit's one lock wait and lease age (`lock_wait` from `aapp.lockWait`, `lock_max_age`). Paths derived without git (P-155): `git_dir_of` (a worktree's `.git` entry), `buffer_path`, `exclude_path`, `current_branch` and `branch_of` (the `HEAD` file).
* **`lib/AAPP/Git.pm` & `lib/AAPP/Git/*.pm`:** The only code that starts git (P-160). `AAPP::Git`: the runner `run_git` (fork, pipes, stdin written without blocking), the caches, `last_error`, the repository paths (`toplevel`, `git_dir`, `common_dir`, `git_path`), `init_repo`. One module per action: `Config` (the one list, `config_get` with `fresh`, set/unset), `Refs` (revs, branches, `refs_present`, tags), `History` (log, trailers, `show_many`, `missing_commits`, notes), `Index` (`status` records, staged/changed paths, `is_ignored`, `commit`), `Tree` (stash by id, merge, squash, rebase, reset), `Worktree` (work worktrees apart from kit mounts: `mount_orphan`, `worktree_remove` refuses a mount), `Remote` (fetch, pull, push, clone). Every sub returns `($rc, $value)`, `$value` always defined, and dies outside list context. Contract `lib/docs/core/git.md`, tests `t/core/git/*.t`.
* **`lib/AAPP/Text.pm`:** Decorative-only emoji normalizer (`strip_leading_emoji`), UTF-8 character counter (`char_len`), line wrapper (`out_wrap`), truncator (`out_cut`), and pickup line splitter (`pickup_entry_split`).
* **`lib/AAPP/JSON.pm`:** Zero-dependency ordered JSON builder (`json_obj`, `json_list`, `json_str`, `json_strn`, `json_num`, `json_numn`, `json_bool`), 2-space pretty-printer, envelope/notices/error document builders (`docs/reference/08-output-json.md`), and JSON reader for hook/plugin payloads, `.claude/settings.json`, and pause snapshots.
* **`lib/AAPP/Output.pm`:** Shared terminal and JSON record renderers (`issue_render_terminal`, `issue_render_json`, `out_width`).
* **`lib/AAPP/Doc.pm`:** A document as items over lines (`doc_read`, `from_text`); the forms `insert`, `replace`, `remove`, `append`; `move` (rename only: a move across file systems is refused); `save` writes in place (the inode kept), dies for a plan file this process holds no lease on (`is_plan_file`, `is_plan_rel`, `plans_rel`) and, for a file under `plans_root()`, records its hash under `.plans/pickup/doc-hashes/`; `write_check_report` names plans written outside the module (`examples/hooks/doc-write-check.sample`), the warned hash kept apart (`<store>.warned`) so the recorded hash means the last kit write or plans commit (`record_text`). Contract `lib/docs/core/doc.md`.
* **`lib/AAPP/LockBroker.pm`:** The lock broker (P-180), core Perl only: one lock list per domain, one line per file keyed on its identity (`identity`, `render`, `parse`, `find`), changed under a `mkdir` guard (`with_list`); `lock` (re-entrant, waits in growing steps, takes a stale line over through the caller's recovery: `is_stale`, `alive`, `start_time`; records the start hash), `check` (size, mtime and content hash), `stamp` (the last-write hash), `file_hash`, `status`, `line_of`, `refresh`, `release`. Contract `lib/docs/core/lock_broker.md`.
* **`lib/AAPP/Doc/Plan.pm`:** The plan kind over `AAPP::Doc` (`plan_read`): the kind from the title (plan, group plan, issue fix, amendment), head-block fields by definition (`field`, `set_field`), the protocol block's only writers (`protocol_fill`, `protocol_empty`) and its reader (`protocol_filled`) (§6), headings and sub-blocks by name (`section`, `sub_block`, `add_section`, `remove_section`, `sub_append`), the custom block last, `order_check`, `change_log_add`, and one renderer and parser per plan line kind (target, request, decision, deviation, finding, fix, blocked-on, owner record, commits). Contract `lib/docs/core/doc_plan.md`.
* **`lib/AAPP/Doc/Group.pm`:** The group kind over `AAPP::Doc` (P-153): the kind from the title, head fields (`Members`, `Feature Branch`, `Landing`), chapters by name (goal, shared decisions, members & order, architecture & codemap, ledger, change log), fixed forms by `index`/`substr`, the group block order check (the `Landing` allow-list with it), nested fences, `render_spec` up to `<!-- AAPP-GROUP-SPEC:END -->`, `sync_members`, `add_member`, `reorder_member`. Contract `lib/docs/core/doc_group.md`.
* **`lib/AAPP/State.pm`:** Single-pass workspace state loader reading `aapp_active_plan`, held plans across worktrees, `.plans/current/*.md` blueprints (headers, Status slugs, §3 required tests, §4 Target Files / Required Test Files / Out of Bounds, with `oob_covered` naming the Target Files an Out of Bounds entry covers, as the write guard matches), cross-plan/cross-ledger file claims (`claims_for_path`), and the issue/archive/roadmap/offline ledgers (`ISSUES.md`, `done/000-issues-archive.md`, `issues_road_map.md`, `.offline/`) plus the external issue text store (`~/.local/state/aapp/<key>/issues-data.md`); plan text is read through `AAPP::Doc::Plan`. Branch policy over `AAPP::Git::Refs` and `AAPP::Git::Worktree`: `branch_ref` (local, else a remote's) and `dev_branch`. Groups: `is_group_plan` (by the title), the ledger a plan's amendments go to (`ledger_file`), a group's landing (`group_landing`, `feature` when missing) and the branch its members start from and land on (`group_branch`, P-206).
* **`lib/AAPP/CommitEngine.pm`:** Authoritative `.plans` worktree commit engine (`plans_commit`), enforcing explicit pathspecs, lock retry, and attribution decoration; the plan files pass the gate first (`AAPP::Plan::commit_leases`; `{ approved => 1 }` from `aapp plan commit` and `amend … decision` lets checked hand edits through), and after the commit their recorded hashes follow the committed text and their leases are released.
* **`lib/AAPP/Rebase.pm`:** The one place that sets work aside and rebases a worktree, through `AAPP::Git::Tree` (`set_aside`, `put_back`, `rebase_onto`, `in_progress`): work set aside as stash `aapp-rebase-<id>-<UTC stamp>` under the named lock `stash`, pinned by `refs/aapp/stash/<id>` and put back by its commit id; a conflicting put-back keeps the markers and adds `refs/aapp/applied/<id>`; a rebase that stops is aborted. Knows nothing of plans or issues.
* **`lib/AAPP/Sync.pm`:** Kit worktree transport for `push`, `pull` and `sync`: remote, worktrees and strategy (`aapp.remote`, `aapp.syncWorktrees`, `aapp.syncStrategy`, `aapp.pullStrategy`), the `pre-sync` gate, core git or the `on-sync` handler, the notes refs through `AAPP::Runner::Note`, the `sync.sync` event and `post-sync`.
* **`lib/AAPP/Hook.pm`:** The lifecycle events catalog (one list), the hooks registry and `aapp.hook.*` audit with each handler's SHA state, the kit's and the project's plugins (`lib/plugins.tsv`), `hooks test` and `hooks hash`, the mode allow-list (`@MODES`: `gate notify`) and `default_mode` (`notify` for a `post-*` event, else `gate`), which `hooks hash`, `hooks list` and the dispatcher share.
* **`lib/AAPP/Pause.pm`:** The emergency brake: the in-flight guard, each worktree's work set aside through `AAPP::Rebase` (`pause-<branch>`), the snapshot `<git-common-dir>/aapp_paused` through `AAPP::JSON`, `.plans/PAUSED.md`, `status`, and `resume` with drift, put-back and planning health.
* **`lib/AAPP/MiniPlan.pm`:** Mini plans (issue fixes, `land-now` amendments): names per kind and key (`fix-<n>`, `amend-<owner>-R<n>`), one matcher (`is_mini`), worktree, one-commit landing under the integration lock; several open at once.
* **`lib/AAPP/Health.pm`:** 8-pair mechanical integrity engine (`Pairs 1–8`, `check_fix_cells`, `check_issues_table_shape`, `check_ledger_issues`, `check_pickup_entries`).
* **`lib/AAPP/Pickup.pm`:** 4-field line parser, relative age calculator, path traversal guard (`.plans/pickup/`), and dynamic category scanner (`sort/<category>/`).
* **`lib/AAPP/Governance.pm`:** Pluggable external lifecycle governance protocol (`check_gate`, `aapp.governance` modes `hitl | strict | lax | autonomous`, `aapp.governanceHandler` JSON over stdio).
* **`lib/AAPP/TestRepo.pm`:** Single prepared repository builder (`AAPP::TestRepo`): provisions `$sandbox/repo`, `$sandbox/origin.git`, `$sandbox/comp-non-aapp`, `$sandbox/comp-aapp`, 7 disjoint source pools (L, S, C, G, I, D, K) and Shared Docs, mock files `src/l01.py`..`src/d16.py` and `src/k01.py`..`src/k12.py`, pre-seeded plans (`P-1`..`P-35`, `P-1L`, `P-2L`, `P-290`, `P-50`..`P-62`), and issues (`#1`..`#8`, `aapp.issueId = 9`) per the single-repo schema (`D8`).
* **`lib/AAPP/Tests.pm`:** The test engine (`AAPP::Tests`): runs `t/core/*.t` and `t/verb/*.t` in contract order (`load_tests`, `select_tests`, `run_tests`, `run_file` for `prove`), one sandboxed kit and one shared pre-seeded repository per run (`make_sandbox`, delegating repository provisioning to `AAPP::TestRepo::setup_shared_repo`), `.git/aapp.log` byte-offset event slicing (`event_or_die`, `no_event_or_die`, `log_match_or_die`), 6-pointer fixture copies (`copy_fixture`), `hookless` / `commit_with_hooks` / `perl_call`, plan fixtures through `AAPP::Doc::Plan` (`plan_fixture`, `plan_write`, `plan_hand_edit`, `plan_change`, `plan_set`, `plan_value`, `plan_entries`), process-group watchdog (`run_isolated`, `stop_live`), and assertion helpers (`run_cmd`, `run_aapp`, `ok_cmd`, `fail_cmd`, `eq_or_die`, `match_or_die`, `true_or_die`, `file_exists_or_die`, `skip`, `lib_call`, `in_dir`, `init_repo`, `init_project`, `kit_command`). A library call (`perl_call` other than `verb_call`) releases the plan leases it took when it returns; the fixture helpers write plan files through `AAPP::Plan`'s operations and release at once, `plan_hand_edit` writes bytes unlocked, and `copy_fixture` leaves `aapp-locker/` behind.
* **`lib/AAPP/Adoption.pm`:** Repository adoption rules catalogue, checklist sync engine (`sync_adoption_checklist`), and open-task counter (`adoption_open_count`) for `.plans/adoption.md`.
* **`lib/AAPP/GroupDocs.pm`:** Group plan `## Architecture & Codemap` section stamper (`group_docs_stamp`) and applier (`group_docs_apply`).
* **`lib/AAPP/HookDispatcher.pm` & `lib/AAPP/Attribution.pm`:** Lifecycle hook and action plugin dispatcher (`Digest::SHA` verification of `.agents/skills/aapp-hooks/registry.tsv`, process-group watchdog timeout, `AAPP_PLUGIN_LIST` / `AAPP_PLUGIN_DO` handling, the verb's plan locks lent to a hook: `locks` in the payload, `AAPP_LOCK_LEASES`, the capped timeout; a dry run from `hooks test`: `dry_run` in the payload, `AAPP_DRY_RUN=1` in the handler's environment, taken away on every other run) and AI attribution identity/trailer/note layer.
````

<!-- aapp-base: 5236783ddf177dee4453359f82cc714c1d85a8476066b9c1f4d8953cf839ef2a -->
````markdown
### 🎯 Plan Lifecycle & Integration Engine (`lib/AAPP/Plan.pm`, `lib/AAPP/Runner/Plan.pm`, `lib/AAPP/Runner/Plan/*.pm`)
* **Purpose:** Implements `aapp plan` and all its subcommands (`draft`, `tdd`, `freeze`, `start`, `freeze-start`, `done`, `active`, `status`, `commit`, `rename`, `block`, `unblock`, `closes`, `abort`, `conflict-check`, `conflict-free`) over `AAPP::State`, `AAPP::CommitEngine`, and `AAPP::GroupDocs`; `AAPP::Plan`'s writers (`write_plan_field`, `set_status`, `set_member`, `target_line_add`, `request_set_state`) edit plans through `AAPP::Doc::Plan`.
* **Plan file writes (P-180):** the lease table (`%LEASES`, `lease`, `lease_of`, `lease_held`, `lease_check`, `lease_stamp`, `lease_release`, `lease_recover`, `leases_end` at exit) and the five operations that alone write a plan file: `plan_edit`, `plan_create`, `plan_move`, `plan_remove`, `plan_rollback` (with `rollback_files`, `undo_new`); `commit_leases` for `plans_commit`, the gate (P-207: content unchanged since the last write; unless `approved`, `started_clean`: the start hash is the committed version's at the file's origin); `refuse_uncommitted`, the early refusal of a plan holding edits that did not come through the kit; the hook envelope (`lease_records`, `lease_records_json`, `lease_records_parse`, `leases_lend`, `leases_back`, `adopt_lent`, `lent_alive`).
* **Worktrees, Squash & Integration:** Includes `_wt_start` (plan worktree provisioning `.workspace/P<num>` and relative kit symlinks), `_sq_*` (squash on the plan branch before archive under `aapp.integrate = squash` or `plan_made_for_issue`), and `_ig_*` (parent lock `integrate/<parent>`, `aapp.autoRebase`, headless CAS fast-forward, and `_wt_quarantine` cleanup).
* **Group noun (P-153, P-206):** `AAPP::Runner::Group` reads one word and runs `lib/AAPP/Runner/Group/<Word>.pm` (`info` by default, `next`, `check`, `spec`, `list`, `add`, `order`, `remove`, `landing`, `draft`, `start`, `done`), firing `pre-group`/`post-group` and `log_event('group', <word>)` for the words without lifecycle events of their own; group plans are read and written through `AAPP::Doc::Group`; `AAPP::Plan` keeps the shared group primitives (`group_start`, `group_done`, `members_of`, `member_record`).
* **Amend verb (P-205):** `AAPP::Runner::Amend` (`aapp amend request | archived | approve | refuse | withdraw | decision | deviation | status <pid> …`, `archived` from P-208): the ledger from `AAPP::State::ledger_file`, the requester as owner, subjects `amend(<action>):`, `post-amend`; `return_requests` at a group's `done`, with `AAPP::Plan::archived_file` finding an archived requester; `amend archived` and its C actions take an archived plan's own file as their ledger (`AAPP::Plan::archived_file`, P-208); `ledger_file` is unchanged.
````

<!-- aapp-base: 2d3fd4f0051addfb239ed69180fd3ef3043743eddf1634928f7163021aa19032 -->
````markdown
### 🐛 Issue & Offline Lane (`lib/AAPP/Issue.pm`, `lib/AAPP/Runner/Issue.pm`, `lib/AAPP/Runner/Issue/*.pm`, `lib/AAPP/Runner/Offline.pm`)
* **Purpose:** Implements `aapp issue` (`log`, `hotfix`, `fix`, `queue`, `close`, `abort` (P-210: an open fix ends, otherwise the issue is withdrawn), `list`, `list note <num>`, `commit`, `branch`, `note`) and `aapp offline` (`mount`, `unmount`, `on`, `off`, `status`, `sync`), including `issue_provider` plugin exchange (`aapp-issue-tracker`, `aapp-issue-note-filter`, `aapp-issue-branch`), `.workspace/fix-<num>` worktrees, mini-plans (`current/fix-<num>.md`), and single-commit fix landing (`_issue_land_fix`); the fix landing rebases with `AAPP::Rebase::rebase_onto`, and a single-checkout `hotfix` sets work aside as `hotfix-<n>` that `close` puts back.
````

<!-- aapp-base: 71cc98e75e2ee4fcdfb9e182c0c53c549b0041a190230cc9fc5321bacb94a84f -->
````markdown
### 📊 Read-Only, Review, Pickup, Commit, Note, AI, Setup & Release Modules (`lib/AAPP/Runner/*.pm`)
* **`AAPP::Runner::Status`, `AAPP::Runner::Help`, `AAPP::Runner::Review`, `AAPP::Runner::Pickup`:** 4-pillar recovery briefing (`aapp status [ short | plans ]`), contract-backed help (`aapp help [ <verb> [ full ] ]`, the form on the contract's first line in the help notation), review noun with RFC/findings/fixes (`aapp review ...`), and pickup noun (`aapp pickup ( list | add | edit | delete | categories | draft | commit )`).
* **`AAPP::Runner::Commit` (`Commit::Request`, `Commit::Amend`, `Commit::Adopt`, `Commit::Record`), `AAPP::Runner::Note` (`Note::Status`, `Note::Stage`, `Note::Push`, `Note::Pull`), `AAPP::Runner::Ai` (`Ai::Status`, `Ai::None`, `Ai::Lax`, `Ai::Strict`, `Ai::Notes`, `Ai::Credits`):** Plan-bound code commit helper, distinguished from `plan commit` (P-211): `[ changelog "<text>" ] [ note "<text>" ] [ agent <A> vendor <V> model <M> ] "<msg>"`, `request <n> … "<msg>"`, `amend [ msg "<msg>" ] …`, `adopt <sha> [ <sha> ]...`, `record ( <sha> [ <sha> ]... | none )`, the message last, the identity checked by `AAPP::Attribution::identity_keywords`; the `note` noun (P-219): `status`, `stage ( msg "<msg>" | msg-file <path> ) [ text "<text>" ] [ agent <A> vendor <V> model <M> ]`, `push [ <remote> ]`, `pull [ <remote> ]`, its module keeping the notes helpers `AAPP::Sync` and the hooks call (`push_notes`, `pull_notes`, `ensure_setup`, which lists each kit notes ref in `notes.rewriteRef` once it exists, `strip_hash_bytes`); and the `ai` noun (P-219): `( status | none | lax | strict | credits )`, `notes [ on | off ]`, the mode read through `AAPP::Attribution::mode_setting`. A bare noun answers the advisory.
* **`AAPP::Runner::Init`, `Install`, `Upgrade`, `Uninstall`, `Develop`:** Workspace initializer (merging `.claude/settings.json` via `AAPP::JSON`; it copies no Perl modules or shell libraries into `.githooks/`), global installer (no tests in the installed kit), upgrade from the upstream clone, uninstaller, and live develop links.
* **`AAPP::Runner::Push`, `Pull`, `Sync`, `Release`, `Companion` (`Companion::Add`, `Companion::List`, `Companion::Status`, `Companion::Push`, `Companion::Remove`), `Test`:** Worktree transport over `AAPP::Sync` (`push | pull | sync [ <remote> ] [ builtin | hook ]`, read by `AAPP::Sync::command`, streams, P-219), milestone release engine (`release`), the `companion` noun (P-219: `add <name> ( <path> [ worktree ] | <url> )`, `list`, `status [ <name> ]`, `push <name>`, `remove <name> [ force ]`; a bare noun answers the advisory), and test runner (`test`: runs `lib/AAPP/Tests.pm` over `t/` in parallel with `strict`/`quiet`/`bail`/`list`/`jobs` selection; P-125).
* **`AAPP::Runner::Hooks` (`Hooks::List`, `Hooks::Events`, `Hooks::Test`, `Hooks::Hash`), `AAPP::Runner::Plugins` (`Plugins::List`), `AAPP::Runner::Pause` (`Pause::Hold`, `Pause::Status`, `Pause::Resume`):** Thin runners over `AAPP::Hook` and `AAPP::Pause`. `hooks` is a noun: `list`, `events`, `test <event> [ <plan-id> ]`, `hash <path> [ event <event> ] [ timeout <seconds> ] [ mode <mode> ]` (P-218); `plugins list` (P-218); `pause` is a noun: `hold [ shared ] [ reason "<text>" ]` engages the brake (P-212), `status` and `resume` take no arguments. A bare noun answers the advisory.

---
````

---

## 💥 4. Blast Radius & System Boundaries

### 📂 Target Files (Modifications & Additions)
- [ ] `ARCHITECTURE.md` -> Sections from `## Architecture & Codemap`, applied at the group's `done`.
- [ ] `.agents/CODEMAP.md` -> Sections from `## Architecture & Codemap`, applied after the merge.

### 🛑 Out of Bounds (Do Not Touch)

---

## ❓ 5. Open Questions (Optional / Gate)
* [x] **Architecture & Codemap (gate):** written 2026-11-23 on the text P-173's merge left: `## 📂 3. Global Structural Mapping`, `#### Plan Worktrees (P-54)`, `#### Plan Groups (P-64)`, `#### Plan Abort (P-69)` and `## Group Lifecycle: Ownership, Amendments, Done (P-103)` in `ARCHITECTURE.md`; the core modules and plan lifecycle sections of `.agents/CODEMAP.md` (P-153, P-205, P-206, P-208).
* [x] **Question 1 (Released members):** a member bundled into `release/*/plans/` by a release during the group gets its requests in its file there: they belong to its implementation and are looked up with it. Decided 2026-11-22.

---

## 📋 Amendments Ledger

### Scope Requests
- **R1** 2026-11-25 · P-205 · `lib/AAPP/Util.pm` · DEV-1: the helper-message wrapper in AAPP::Util, its test and contract line · for P-156 — closed · landed `56591719`
- **R2** 2026-11-25 · P-205 · `t/core/util.t` · DEV-1: the helper-message wrapper in AAPP::Util, its test and contract line · for P-156 — closed · landed `56591719`
- **R3** 2026-11-25 · P-205 · `lib/docs/core/util.md` · DEV-1: the helper-message wrapper in AAPP::Util, its test and contract line · for P-156 — closed · landed `56591719`
- **R4** 2026-11-25 · P-205 · `lib/docs/core/hooks.md` · The contract line of hooks.t::test_post_amend_in_catalog (hooks.t is a P-205 Target File, its contract was missed) · for P-153 — closed · landed `56591719`
- **R5** 2026-11-25 · P-213 · § 2. Shared Decisions · Word checks: severity and type by allow_list, the type in the list's own letters (uppercase withdrawn), both row-writing commands check the lists — applied
- **R6** 2026-11-25 · P-213 · § 🧱 Core State, Config, Paths, Text & JSON (`lib/AAPP/`) · Util line names allow_list — applied
- **R7** 2026-11-25 · P-213 · `lib/AAPP/Util.pm` · allow_list: exact membership of a kit or project list, for issue severity and type (pickup draft first) · for P-156 — closed · landed `37e10df4`
- **R8** 2026-11-25 · P-213 · `lib/docs/core/util.md` · allow_list: exact membership of a kit or project list, for issue severity and type (pickup draft first) · for P-156 — closed · landed `37e10df4`
- **R9** 2026-11-25 · P-213 · `t/core/util.t` · allow_list: exact membership of a kit or project list, for issue severity and type (pickup draft first) · for P-156 — closed · landed `37e10df4`
- **R10** 2026-11-25 · P-213 · `lib/AAPP/Config.pm` · issue_types: the aapp.issueTypes reader (default DEFAULT_ISSUE_TYPES, each word a snake word), for every module — closed · landed `37e10df4`
- **R11** 2026-11-25 · P-213 · `lib/docs/core/config.md` · issue_types: the aapp.issueTypes reader (default DEFAULT_ISSUE_TYPES, each word a snake word), for every module — closed · landed `37e10df4`
- **R12** 2026-11-25 · P-213 · `t/core/config.t` · issue_types: the aapp.issueTypes reader (default DEFAULT_ISSUE_TYPES, each word a snake word), for every module — closed · landed `37e10df4`
- **R13** 2026-11-25 · P-213 · § 🧱 Core State, Config, Paths, Text & JSON (`lib/AAPP/`) · Config line names issue_types — applied
- **R14** 2026-11-25 · P-153 · `t/core/template_sync.t` · The group template's spec delimiter line (P-153 §2.1) is an allowed HTML comment, beside its version line · for P-220 — closed · landed `3e560551`
- **R15** 2026-11-25 · P-153 · `lib/docs/core/template_sync.md` · Its test line names the group template's spec delimiter as allowed · for P-220 — closed · landed `3e560551`
- **R16** 2026-11-25 · P-153 · `lib/AAPP/Runner/Plan/Tdd.pm` · plan draft returns a result (P-153 §2.9): tdd's auto-draft renders it and takes its return number · for P-214 — closed · landed `3e560551`
- **R17** 2026-11-25 · P-153 · `lib/AAPP/Runner/Issue/Hotfix.pm` · plan draft returns a result (P-153 §2.9): hotfix's plan draft renders it and takes its return number · for P-210 — closed · landed `3e560551`
- **R18** 2026-11-26 · P-153 · `lib/docs/verbs/status.md` · The member guide now names 'aapp group spec <gid>' (P-153 Task 3.5): the Plans pillar's guide line · for P-206 — closed · landed `3e560551`
- **R19** 2026-11-26 · P-153 · `lib/AAPP/Runner/Help.pm` · The short forms become lib/aliases.tsv lines (P-153 Task 3.3a): help resolves a topic through AAPP::Runner::canonical_name, not short_form · for P-217 — closed · landed `3e560551`
- **R20** 2026-11-26 · P-153 · `docs/reference/06-plugin-protocol.md` · plan-status leaves (P-153 Task 3.3a): the plugin protocol's list of read-only verbs names plan status · for P-210 — closed · landed `3e560551`
- **R21** 2026-11-26 · P-206 · `lib/AAPP/Doc/Plan.pm` · Landing joins the group kind's head fields, defined in Doc::Plan's %FIELDS{group} (P-206 §2.1): one line after Feature Branch · for P-205 — closed · landed `e5ab17fb`
- **R22** 2026-11-26 · P-217 · `aapp` · P-217 help is catalog only: known_topic drops the skill branch, so 'aapp <plugin> help' reaches the plugin · for P-218 — closed · withdrawn: trailing help is P-220 Task 4.4's; P-217 does not touch it
- **R23** 2026-11-26 · P-217 · `t/core/hooks.t` · P-217 help is catalog only: test_action_plugin_fallthrough drops the 'help <plugin>' checks; 'aapp <plugin> help' reaches the plugin · for P-218 — closed · withdrawn: relied on R22; replaced by a request without the trailing help
- **R24** 2026-11-26 · P-217 · `lib/docs/core/hooks.md` · P-217 help is catalog only: the fallthrough line names 'aapp <plugin> help' only · for P-218 — closed · withdrawn: relied on R22; replaced by a request without the trailing help
- **R25** 2026-11-26 · P-217 · `lib/docs/core/runner.md` · P-217 help is catalog only: a plugin's trailing help reaches the plugin, not 'aapp help <plugin>' · for P-220 — closed · withdrawn: trailing help is P-220 Task 4.4's; P-217 does not touch it
- **R26** 2026-11-27 · P-217 · `t/core/runner.t` · P-217 help returns a result: test_bare_noun_prints_its_help checks the result's rc, not a bare RETURN_OK · for P-220 — closed · landed `22596726`
- **R27** 2026-11-27 · P-217 · `lib/AAPP/Runner.pm` · P-217 help returns a result: delegate's Returns comment names help's result in place of RETURN_OK · for P-220 — closed · landed `22596726`
- **R28** 2026-11-27 · P-217 · `t/core/hooks.t` · P-217 help is catalog only: test_action_plugin_fallthrough drops its 'help <plugin>', 'help <plugin> full' and 'aapp <plugin> help' checks; the plugin run checks stay · for P-218 — closed · landed `22596726`
- **R29** 2026-11-27 · P-217 · `lib/docs/core/hooks.md` · P-217 help is catalog only: the fallthrough test line names the plugin runs only · for P-218 — closed · landed `22596726`
- **R30** 2026-11-27 · P-217 · `lib/AAPP/JSON.pm` · P-217 a failed result with fields: the error document adds them after error (aapp test json keeps its counts and failed tests) · for P-156 — closed · landed `22596726`
- **R31** 2026-11-27 · P-217 · `lib/docs/core/runner.md` · P-217 a failed result with fields: the error document adds them after error (aapp test json keeps its counts and failed tests) · for P-220 — closed · landed `22596726`
- **R32** 2026-11-27 · P-217 · `lib/AAPP/Runner.pm` · P-217 a failed result with fields: render passes the result's data to the error document (R30) · for P-220 — closed · landed `22596726`
- **R33** 2026-11-27 · P-217 · `t/core/runner.t` · P-217 a failed result with fields: test_render_failure_error_document checks the fields after error · for P-220 — closed · landed `22596726`
- **R34** 2026-11-27 · P-214 · `lib/AAPP/Runner/Issue/Abort.pm` · plan abort returns a result (P-214): the in-process caller reads its rc · for P-210 — closed · landed `5513cda5`
- **R35** 2026-11-28 · P-210 · `CONTRIBUTING.md` · P-210: the bug line names the old issue log order; symptom last — closed · landed `1648df3e`
- **R36** 2026-11-28 · P-210 · § Issue Fix Safeguards & Size Limits (P-82) · P-210: the section names issue fix <n> abort and file <path> "<why>"; abort <n> and one reason replace them — applied
- **R37** 2026-11-28 · P-210 · `lib/AAPP/MiniPlan.pm` · P-210: the entry comment names <path>\t<why>; why leaves the kit (P-204 §2), reason replaces it · for P-208 — closed · landed `1648df3e`
- **R38** 2026-11-28 · P-210 · `lib/docs/core/miniplan.md` · P-210: the write_file line names <path>\t<why>; reason replaces it · for P-208 — closed · landed `1648df3e`
- **R39** 2026-11-28 · P-208 · § 🧱 Core State, Config, Paths, Text & JSON (`lib/AAPP/`) · P-208: the Amend verb line names amend archived and its C actions taking the archived plan's own file as their ledger (AAPP::Plan::archived_file); ledger_file is unchanged, as a member's done reads the group ledger from its file in done/ — closed · withdrawn: named the wrong heading; refiled under Plan Lifecycle & Integration Engine
- **R40** 2026-11-28 · P-208 · § 🎯 Plan Lifecycle & Integration Engine (`lib/AAPP/Plan.pm`, `lib/AAPP/Runner/Plan.pm`, `lib/AAPP/Runner/Plan/*.pm`) · P-208: the Amend verb line names amend archived and its C actions taking the archived plan's own file as their ledger (AAPP::Plan::archived_file); ledger_file is unchanged, as a member's done reads the group ledger from its file in done/ — closed · withdrawn
- **R41** 2026-11-28 · P-219 · § 📊 Read-Only, Review, Pickup, Commit, Note, AI, Setup & Release Modules (`lib/AAPP/Runner/*.pm`) · P-219: the Runner line for Note, Ai and Companion names their word modules (Note::Stage, Ai::Credits, Companion::Add, as Pause) and their new forms — applied
- **R42** 2026-11-28 · P-219 · `lib/AAPP/Hooks/PostCommit.pm` · P-219 #266: the staged note's first attach creates its notes ref; post-commit then lists it in notes.rewriteRef (AAPP::Runner::Note::ensure_setup), so an amend keeps it — closed · landed `5bbf8e8a`
- **R43** 2026-12-12 · P-211 · § Group Lifecycle: Ownership, Amendments, Done (P-103) · P-211: the request commit is aapp commit request <n> "<msg>" — applied
- **R44** 2026-12-12 · P-211 · § 📊 Read-Only, Review, Pickup, Commit, Note, AI, Setup & Release Modules (`lib/AAPP/Runner/*.pm`) · P-211: the Commit line names its word modules (Commit::Request, Amend, Adopt, Record) and its forms, as R41 — applied
- **R45** 2026-12-12 · P-211 · `t/verb/help.t` · test_help_json_document reads commit's contract as one form; commit now has five forms, so its expected forms follow the split — closed · landed `ded110a3`
- **R46** 2026-12-12 · P-204 · § ## 📂 3. Global Structural Mapping · P-218: the tree's Hook.pm line names hooks test and hooks hash in place of hook-test and hook-hash — applied
- **R47** 2026-12-12 · P-204 · § ### 🧱 Core State, Config, Paths, Text & JSON (`lib/AAPP/`) · P-218: the Hook.pm line names hooks test, hooks hash, the mode allow-list and the default-mode function; the HookDispatcher.pm line names dry_run and AAPP_DRY_RUN — applied
- **R48** 2026-12-12 · P-220 · `t/verb/plan/queue.t` · The plans queue seed now carries an empty '## 🔧 Corrections' section (§2.2): test_corrections_read_and_write starts from a queue seeded before it, the section stripped — closed · landed `72f1a478`
- **R49** 2026-12-12 · P-220 · § 🎯 Plan Lifecycle & Integration Engine · The Amend verb line: 'amend archived' and its C actions take an archived plan's own file as their ledger (AAPP::Plan::archived_file, P-208); ledger_file is unchanged — closed · withdrawn: The heading lacks its paths; requested again with the full heading
- **R50** 2026-12-12 · P-220 · § 📊 Read-Only, Review, Pickup, Commit, Note, AI, Setup & Release Modules · A bare noun answers the advisory (three lines); 'aapp pickup ( list | add | … )'; 'aapp status [ short | plans ]' — closed · withdrawn: The heading lacks its paths; requested again with the full heading
- **R51** 2026-12-12 · P-220 · § 🎯 Plan Lifecycle & Integration Engine (`lib/AAPP/Plan.pm`, `lib/AAPP/Runner/Plan.pm`, `lib/AAPP/Runner/Plan/*.pm`) · The Amend verb line: 'amend archived' and its C actions take an archived plan's own file as their ledger (AAPP::Plan::archived_file, P-208); ledger_file is unchanged — applied
- **R52** 2026-12-12 · P-220 · § 📊 Read-Only, Review, Pickup, Commit, Note, AI, Setup & Release Modules (`lib/AAPP/Runner/*.pm`) · A bare noun answers the advisory (three lines); 'aapp pickup ( list | add | … )'; 'aapp status [ short | plans ]' — applied
- **R53** 2026-12-12 · P-230 · § 🧱 Core State, Config, Paths, Text & JSON (`lib/AAPP/`) · The Logger.pm & Runner.pm line: print_msg($rc, $message, $level), the tag from the rc, the command named, aapp.verbosity, the log line; the result { rc, message, data, view } — applied
- **R54** 2026-12-12 · P-230 · § Output: Records, Terminal, JSON (P-91) · Add the section: the JSON line names state in place of notices, and a run's step lines on stderr — applied
- **R55** 2026-12-13 · P-230 · `t/core/doc.t` · AAPP::Logger::quiet leaves the kit (aapp.verbosity, P-230 Task 1.1): two tests set it locally; they set $AAPP::Logger::verbosity to 0 instead — closed · landed `be617d7c`
- **R56** 2026-12-13 · P-230 · `lib/AAPP/Runner/Pickup/Add.pm` · Calls AAPP::Pickup::pickup_title_max in scalar context; with get_int returning (rc, message) it must read the pair and refuse with the returned message (Task 2.1). — closed · landed `be617d7c`
- **R57** 2026-12-13 · P-230 · `lib/AAPP/Runner/Pickup/Commit.pm` · Calls AAPP::Pickup::pickup_title_max in scalar context; with get_int returning (rc, message) it must read the pair and refuse with the returned message (Task 2.1). — closed · landed `be617d7c`
- **R58** 2026-12-13 · P-230 · `lib/AAPP/Runner/Pickup/Edit.pm` · Calls AAPP::Pickup::pickup_title_max in scalar context; with get_int returning (rc, message) it must read the pair and refuse with the returned message (Task 2.1). — closed · landed `be617d7c`
- **R59** 2026-12-13 · P-230 · `t/core/output.t` · test_width_setting reads out_width's refusal on stderr; out_width now returns it as (RETURN_FAIL, message), so the check reads ret[1] (Task 2.1). — closed · landed `be617d7c`
- **R60** 2026-12-13 · P-230 · `t/core/integrate.t` · The named-lock tests compare lock_acquire's return in scalar context; it now returns (rc, message), so they read its first value (Task 2.1). — closed · landed `be617d7c`
- **R61** 2026-12-13 · P-230 · `lib/AAPP/Doc/Plan.pm` · AAPP::Doc->doc_read (and plan_read) now returns (RETURN_OK, $doc) or (RETURN_FAIL, message) instead of printing; this file reads its document from the pair (Task 2.1). — closed · landed `be617d7c`
- **R62** 2026-12-13 · P-230 · `lib/AAPP/Runner/Group/List.pm` · AAPP::Doc->doc_read (and plan_read) now returns (RETURN_OK, $doc) or (RETURN_FAIL, message) instead of printing; this file reads its document from the pair (Task 2.1). — closed · landed `be617d7c`
- **R63** 2026-12-13 · P-230 · `t/verb/plan_restore.t` · AAPP::Doc->doc_read (and plan_read) now returns (RETURN_OK, $doc) or (RETURN_FAIL, message) instead of printing; this file reads its document from the pair (Task 2.1). — closed · landed `be617d7c`
- **R64** 2026-12-13 · P-230 · `t/verb/group.t` · AAPP::Doc->doc_read (and plan_read) now returns (RETURN_OK, $doc) or (RETURN_FAIL, message) instead of printing; this file reads its document from the pair (Task 2.1). — closed · landed `be617d7c`
- **R65** 2026-12-13 · P-230 · `t/verb/plan/rename.t` · AAPP::Doc->doc_read (and plan_read) now returns (RETURN_OK, $doc) or (RETURN_FAIL, message) instead of printing; this file reads its document from the pair (Task 2.1). — closed · landed `be617d7c`
- **R66** 2026-12-13 · P-230 · `t/core/test_repo.t` · AAPP::Doc->doc_read (and plan_read) now returns (RETURN_OK, $doc) or (RETURN_FAIL, message) instead of printing; this file reads its document from the pair (Task 2.1). — closed · landed `be617d7c`
- **R67** 2026-12-13 · P-230 · `t/verb/review.t` · AAPP::Doc->doc_read (and plan_read) now returns (RETURN_OK, $doc) or (RETURN_FAIL, message) instead of printing; this file reads its document from the pair (Task 2.1). — closed · landed `be617d7c`
- **R68** 2026-12-13 · P-230 · `t/core/ai_attribution.t` · Task 2.1: attribution_decorate and attribution_note return (rc, message); the test's helper reads the rc pair and the message. — closed · landed `be617d7c`
- **R69** 2026-12-13 · P-230 · `t/core/issue_id.t` · Task 2.1: issue_id_body and issue_id_normalize return (rc, value or message); the test reads the pair and the returned message. — closed · landed `be617d7c`
- **R70** 2026-12-13 · P-230 · `t/core/doc.t` · Task 2.1: doc_read, save and move return (rc, message); the tests read the pair and the returned message. — closed · landed `be617d7c`
- **R71** 2026-12-13 · P-230 · `t/core/hooks.t` · Task 2.2: plans_commit returns (rc, message); the lease tests read its rc from the pair — closed · landed `be617d7c`
- **R72** 2026-12-13 · P-230 · `t/core/miniplan.t` · Task 2.2: MiniPlan's worktree and open_plan return (rc, path); the tests read the path from the pair — closed · landed `be617d7c`
- **R73** 2026-12-13 · P-230 · `t/core/doc.t` · plan_create and plan_move return (rc, message) (Task 2.3): test_hash_recorded_and_moved reads their rc — closed · landed `be617d7c`
- **R74** 2026-12-13 · P-230 · `t/core/hooks.t` · plan_edit returns (rc, message) (Task 2.3): the lent-lease and on-refine tests read its rc, and print its message where they check it — closed · landed `be617d7c`
- **R75** 2026-12-13 · P-230 · `lib/AAPP/Runner/Group/List.pm` · Task 3.4: 'group list' prints its rows itself; they become the result's view, and the file leaves %UNCONVERTED — closed · landed `be617d7c`
- **R76** 2026-12-13 · P-230 · `lib/AAPP/Runner/Commit/Adopt.pm` · kit and notice leave Runner::Commit (Task 3.5); adopt's warning prints as a step — closed · landed `be617d7c`
- **R77** 2026-12-13 · P-230 · `lib/AAPP/Runner/Commit/Record.pm` · kit leaves Runner::Commit (Task 3.5); record refuses when the Commits field is not written — closed · landed `be617d7c`
- **R78** 2026-12-13 · P-230 · `t/verb/pause.t` · pause resume's drift is a warning step on stderr (Task 3.7); the test reads both streams — closed · landed `be617d7c`
- **R79** 2026-12-13 · P-230 · `lib/docs/verbs/offline.md` · offline sync names an issue that stays staged in a warning step on stderr now, not on stdout — closed · landed `be617d7c`
- **R80** 2026-12-13 · P-230 · `docs/recipes/troubleshooting/blast-radius-recovery.md` · Its diagnostic table quotes the guard and pre-commit banners; they now print without the emoji, so quote them as printed — closed · landed `be617d7c`
- **R81** 2026-12-13 · P-230 · `docs/reference/15-configuration-hierarchy.md` · Its Config Refusal sample line now prints as an ERROR line without the emoji — closed · landed `be617d7c`

### Decisions
- **D1** 2026-11-25 · § 2. Shared Decisions · R5 · Word checks: allow_list for severity and type, the type in the list's own letters; both row-writing commands check the lists
- **D2** 2026-11-25 · § 🧱 Core State, Config, Paths, Text & JSON (`lib/AAPP/`) · R6 · Util line names allow_list
- **D3** 2026-11-25 · § 🧱 Core State, Config, Paths, Text & JSON (`lib/AAPP/`) · R13 · Config line names issue_types
- **D4** 2026-11-28 · § Issue Fix Safeguards & Size Limits (P-82) · R36 · P-210: abort <n> and one reason in the P-82 section
- **D5** 2026-11-28 · § 📊 Read-Only, Review, Pickup, Commit, Note, AI, Setup & Release Modules (`lib/AAPP/Runner/*.pm`) · R41 · P-219: Note, Ai and Companion named with their word modules and new forms, as Pause
- **D6** 2026-12-12 · § Group Lifecycle: Ownership, Amendments, Done (P-103) · R43 · P-211: the request commit is aapp commit request <n> "<msg>"
- **D7** 2026-12-12 · § 📊 Read-Only, Review, Pickup, Commit, Note, AI, Setup & Release Modules (`lib/AAPP/Runner/*.pm`) · R44 · P-211: the Commit line names its word modules and forms, as R41
- **D8** 2026-12-12 · § ## 📂 3. Global Structural Mapping · R46 · R46: the tree's Hook.pm line names hooks test and hooks hash
- **D9** 2026-12-12 · § ### 🧱 Core State, Config, Paths, Text & JSON (`lib/AAPP/`) · R47 · R47: the Hook.pm line names hooks test, hooks hash, the mode allow-list and default_mode; the HookDispatcher.pm line names dry_run and AAPP_DRY_RUN
- **D10** 2026-12-12 · § 🎯 Plan Lifecycle & Integration Engine (`lib/AAPP/Plan.pm`, `lib/AAPP/Runner/Plan.pm`, `lib/AAPP/Runner/Plan/*.pm`) · R51 · The Amend verb line names amend archived and its C actions with the archived plan's own file as ledger; ledger_file unchanged (P-208)
- **D11** 2026-12-12 · § 📊 Read-Only, Review, Pickup, Commit, Note, AI, Setup & Release Modules (`lib/AAPP/Runner/*.pm`) · R52 · A bare noun answers the advisory (P-214); aapp pickup ( list | add | … ) and aapp status [ short | plans ] in the help notation
- **D12** 2026-12-12 · § 🧱 Core State, Config, Paths, Text & JSON (`lib/AAPP/`) · R53 · The Logger.pm & Runner.pm line: print_msg($rc, $message, $level), the tag from the rc, the command named, aapp.verbosity, the log line; the result { rc, message, data, view }
- **D13** 2026-12-12 · § Output: Records, Terminal, JSON (P-91) · R54 · Output: Records, Terminal, JSON (P-91) added: the JSON line names state in place of notices, and a run's step lines on stderr

---

## 📦 6. Change Log & Refinement History
* **2026-12-14:** Plan implementation completed and archived to done/.
* **2026-11-25:** Group started: `feature/cli-grammar-standardization` from `develop`.
* **2026-11-25:** Plan locked and frozen into 🔷 Frozen via freeze.
* **2026-11-25:** §2: a member adding a `daily` verb adds its row to `templates/seeds/AGENTS.md`'s CLI Reference table (P-205 `amend`, P-153 `group`); the rest of the seed stays P-220's.
* **2026-11-24:** §2: a trailing `help` prints that command's help at every layer.
* **2026-11-24:** §2: a kind switch in front of `plan start`, `freeze-start` and `done` (P-153); `aapp plan <word>` canonical, the short forms aliases, `plan-status` leaves.
* **2026-11-24:** §2: a bare noun prints its help; one name per command, conventional aliases in `lib/aliases.tsv`. The Codemap's hook, plugin and pause runners follow (`hooks` and `plugins` nouns).
* **2026-11-24:** §2: `reason` replaces `why` in every use (keyword, placeholder, column, ledger state, payload field); the Architecture section's amend forms follow.
* **2026-11-24:** §2: text is tested as text, by a direct call with no repository.
* **2026-11-24:** §2 allow-list: targets with a count and the check of their kind; one set of counts for targets and keywords; only the last target optional or repeated.
* **2026-11-24:** §2: the commit subject rule `<noun>(<event>):`, the members' shared reference.
* **2026-11-24:** §2: the first member to change a command (its arguments or its answer) moves its runner. §3: P-153 moves `Plan/Draft` and `Plan/Restore` and keeps #220; P-214 moves the other `plan` and `review` commands and takes #272, #273.
* **2026-11-24:** Every command moves in one pass: §1 and §2 gain the allow-list, one-word tokens, the text and flag rules, the help notation, the one result and renderer, `snake_word` and the issue fields, the second path and the final member; §3 runs fourteen members in eight steps, two at once; the sections gain `snake_word`, the renderer and `land-now`.
* **2026-11-23:** §2: each member documents its own change.
* **2026-11-23:** P-156 cut into the shared argument reader (first) and P-210 to P-214; §2 gains the reader and the short-form resolution; §3 orders ten members; the sections gain `args_read`, the issue lane's `abort` and `pause hold`.
* **2026-11-23:** P-208 joins, second in order: `aapp amend archived`; §2 names it as the second kit write into archived plans; its lines in the sections.
* **2026-11-23:** Architecture & Codemap sections written for P-153, P-205 and P-206; the gate ticked; `* **Members:**` follows §3; the P-152 waits leave (archived).
* **2026-11-22:** Group drafted: goal, shared decisions, member order.
