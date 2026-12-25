# 🧩 Group Plan P-166: Ledger Documents
* **Created:** 2026-11-17
* **Last Refined:** 2026-12-21
* **Plan ID:** P-166
* **Changelog:** Changed: the plan and issue ledgers are read and written through one ledger base and one module per ledger type; archived plans are found through their ledgers
* **Commit Mode:** microcommits
* **Changelog Mode:** plan
* **Status:** ⚡ In Development
* **Base:** `7b798d74` (develop)
* **Worktree:** .workspace/P166 (feature/ledger-documents)
* **Feature Branch:** feature/ledger-documents
* **Landing:** feature
* **Members:** P-167, P-168, P-169, P-170, P-171, P-172
* **Commits:** `3cf544a4`
<!-- AAPP-PROTOCOL v0.9.0 -->
<!-- A group plan writes no code. `aapp start <group> [base <branch>]` cuts `feature/<slug>` from the parent
     branch; members are planned with `aapp draft <slug> group P-166` (or `aapp plan join <id> P-166`) and
     start from the feature branch. `aapp done <group>` refuses while a member is open, applies the sections
     below, runs the pre-done gate on the feature branch and merges it into the parent. -->

> **Read this whole plan before starting or resuming any member.** §1 says why the group exists and how its success is measured; §2 holds the decisions every member keeps; `## Architecture & Codemap` is the target architecture. A member's own plan is read against them.

---

## 1. Goal
The kit keeps five ledgers as Markdown tables: the archive ledger (`done/000-archive-ledger.md`, with its Shipped Releases and Current Unreleased Cycle tables), each release's archive ledger (`release/<v>/000-archive-ledger.md`), the aborted ledger (`aborted/000-aborted-ledger.md`), the active issues (`ISSUES.md`) and the issues archive (`done/000-issues-archive.md`, a release's own, and its overflow). Two queues are Markdown lists of the same kind, one record per line under level headings: the plans queue (`plans_road_map.md`) and the issue work queue (`issues_road_map.md`). Their rows and lines are read and written by hand in about fifteen modules (`State`, `Issue`, `Plan`, `Health`, `Release`, `Init`, the issue and plan runners), each with its own row regex, cell split and table position. A wrong position already shipped: #240.

The group gives the ledgers what `P-163` gave plans:
- **One base** that knows rows and list lines and nothing of any ledger: reads them, writes one per call.
- **One module per ledger type**, the two queues included, with the row and line formats, defined once.
- **Archived plans found through their ledgers**, by id or by slug, not by scanning folders.

It starts after `P-180` (`AAPP::Paths::with_lock`, used by every ledger write) is done. **Merge criterion:** every member archived, the pre-done gate green on the feature branch, and the source scan (§2) passing: no ledger row or queue line is read or written outside the ledger modules.

**Waits for this group, outside it:** `P-165` (plan status: whole plan, archived plans).

## 2. Shared Decisions
- **The base, `AAPP::Ledger`** (`P-167`): plain Perl over the built-in `open`, no `AAPP::Doc` layer (ledgers are outside the plan write check, which hashes `current/*.md` only). It reads every row of a table, or row by row; finds a table by its heading, a column by its header name, a row by a column's value; writes exactly one row per call (append, replace, remove), escaping `|`. It reads the list lines of a section by its heading, and writes one line per call (add at the end or before a line, replace, remove). It knows no ledger type, no path and no line format.
- **One module per type**, each a kind of the base, owning its row formats (one parser and one renderer per row kind) and its lookups:
    - `AAPP::Ledger::Archive`: plan rows and release rows of the archive ledger and of each release's ledger (`P-168`).
    - `AAPP::Ledger::Aborted`: the aborted ledger (`P-168`).
    - `AAPP::Ledger::Issues`: active issue rows, archive rows, the overflow (`P-169`).
    - `AAPP::Ledger::PlanQueue`: the plans queue's lines and levels (`P-168`).
    - `AAPP::Ledger::IssueQueue`: the work queue's blocker and queued lines and levels (`P-169`).
- **Columns by header name**, never by position. A table whose header lacks a column the type needs is refused with the column named.
- **Queues stay lists**: a queue line's fields are the type module's line format (one parser, one renderer per line kind); a level is a heading. Their order is kept as it is: the order of the lines inside a level is the person's (plans) or oldest first (issues).
- **Paths from `AAPP::Paths`**: one accessor per ledger (`P-167`), and the release ledgers newest first by version number. After `P-171` no ledger path is typed in another module.
- **Row text unchanged**: rows keep their text, byte for byte. Only their order changes: every ledger table holds its rows oldest first, new rows appended at the end; readers that list newest first `reverse` in memory. The existing rows stay as they are; once `P-171` lands, an aapp-adm updater rewrites the kit's own ledgers once (newest-first ones reversed, release ledgers sorted by completion date, the `Target Issue` header), as P-227's plan headers were.
- **Fast parsing, O(1) append, & fail-closed I/O** (`P-167`–`P-169`, `P-172`):
    - Fixed-format ledger rows are parsed with `substr`/`index`/`rindex` and heading-gated line scans (`if ($heading < N) { ... } elsif ($parse_line < $.) { ... }`), avoiding regex overhead.
    - Pipe-table rows with one free-text middle column (`Symptom / Problem`, `Impact Summary`) slice fixed left cells forward with `index` and fixed right cells backward with `rindex`, taking the middle slice verbatim without `\x01` masking or regex `split`.
    - Single-table ledgers (`ISSUES.md`, `done/000-issues-archive.md`) and trailing-table ledgers (`done/000-archive-ledger.md` under `## ⚡ Current Unreleased Cycle`) append new rows in O(1) at the end of the file instead of reading and rewriting the whole file to prepend; callers that display newest-first `reverse` the rows in memory.
    - Every ledger read/write fails closed (`die "System: ..."` on I/O errors, `die "AAPP: ..."` on malformed rows/dates or missing entries); silent `// ''` fallbacks are forbidden (reference pattern: `P-172` §2).
- **New code first, the switch last:** `P-167`–`P-169` add new code and touch no caller of today's ledger code; `P-170` changes the resolver only (new scopes, `restore`'s lookup); `P-171` moves every caller and removes the old code. Until then the old code is the reference: each type module is tested against today's function on the same ledger text (equivalence tests): the same cells and row text, file order excepted. `P-171` drops those tests with the old code.
- **Tests follow the code**: a test whose expectation changes (row order, a removed helper) is changed; no shim or monkey patch keeps an old behaviour alive for a test.
- **The source scan** `t/core/ledger_calls.t` (`P-167`): ledger row text, table separators, queue line text and ledger paths only in the ledger modules and `AAPP::Paths`. Its allow-list holds today's callers, all for `P-171`, which empties it.
- **Issue-id rules** (`P-171`): what an issue id is moves from `AAPP::State` to `AAPP::IssueId` (identifier rules, not a ledger format); the mini-plan wrappers `issue_fix_name` and `issue_fix_id` go to `AAPP::MiniPlan`.
- **Tracker providers**: when a provider holds the issues, `AAPP::Ledger::Issues` stays the local ledger's module; the exchange with the provider is unchanged.
- **Ledger files are leased as plan files are** (P-180's lock broker, its `ledgers` domain, `<git common dir>/aapp-locker/ledgers`): a ledger file is leased to one command from its first write to its commit; each write reads the file fresh under the lease and applies one change; a command that ends without committing has the file restored; leases are lent to hooks as plan leases are; reads never lease. One lease table serves both domains: `P-167` moves it out of `AAPP::Plan` into `AAPP::Lease` (domains `plans` and `ledgers`), which plan writes and the ledger base both use. `P-171` leases `pickup.md`'s writers too and, with every caller on the ledger modules, closes #251.
- **Lookup** (`P-170`): `resolve_plan_path` with no scope reads `current/` by file name, as today. The scopes `done`, `aborted`, `release` and `all` look the plan up in the ledgers, by id (`Plan ID` cell) or by slug (the linked file's stem, exact, then part of it), and open the file the row links to. A file no ledger row lists is not found.

## 3. Members & Order
1. **P-167** (`P167-ledger-line-base.md`): `AAPP::Ledger`, the base (tables and list sections); its contract and tests; the source scan; `AAPP::Tests` registers all six ledger modules.
2. **P-168** (`P168-plan-ledgers.md`): `AAPP::Ledger::Archive`, `::Aborted` and `::PlanQueue`; new code only, with equivalence tests.
3. **P-169** (`P169-issue-ledgers.md`): `AAPP::Ledger::Issues` and `::IssueQueue`; new code only, with equivalence tests.
4. **P-170** (`P170-ledger-plan-resolver.md`): the resolver's scopes through the ledgers; `plan restore` through the `aborted` scope, `aborted_file` leaves.
5. **P-171** (`P171-ledger-switch.md`): every caller onto the ledger modules, the old ledger code removed, the source scan's allow-list empty; the issue-id rules into `AAPP::IssueId`.
6. **P-172** (`P172-release-ledger-order-and-dates.md`): fixes `#241` in `Release.pm` (completion order and `Date Completed` from `AAPP::Ledger::Archive`, fail-closed `plan_read`); last, it carries the group's clean-up: the leftovers members could not finish (P-171's DEV-1).

**Order:** `P-167` first. `P-168` and `P-169` run in parallel after it (their Target Files are disjoint new files). `P-170` after both. `P-171` after `P-170`. `P-172` last, after `P-171`: its clean-up takes what the members left.

## Architecture & Codemap
*Every changed section of `ARCHITECTURE.md` and `.agents/CODEMAP.md`, written out whole in a ```` fence, under the exact heading it has (or will have) in the file. Members do not edit these files; read the sections here as the target architecture. At the group's `done` a section replaces the file's section with the same heading, or is added at the end. `aapp plan commit` records a base line above each fence: `done` refuses a section the file changed meanwhile. Write `No changes.` under a file that keeps its content.*

### ARCHITECTURE.md
<!-- aapp-base: 7b798d74246ff067d376ec99d057d0fab7dbe931 d5c8bf5c3687c24d1d28346948bc714b37b2de9bee990846f9de94d58d5060da -->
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
│       ├── Logger.pm      # The one agent output line, the one way to ask a person (`terminal`, `ask`, `confirm`), structured event emitter (`log_event`) & log file (`aapp.logFile`, no emoji)
│       ├── Signals.pm     # Signal, Perl warning & crash handling, the cleanup list; installed by every entry (commands, tests, hooks)
│       ├── Runner.pm      # CLI entry, dispatch, rendering, exit codes
│       ├── Config.pm      # Multi-level INI (`main.conf`) & single-pass git config reader, plan status registry (`aapp.planState.*`)
│       ├── Paths.pm       # Single-pass repository/worktree path resolver, kit locator (kit_dir), template resolver (template_path), scratch file (scratch_path), ledger paths, globs, OS & named locks
│       ├── Git.pm         # The one git runner (fork, pipes, non-blocking stdin), caches & repository paths
│       ├── Git/           # One module per git action: Config, Refs, History, Index, Tree, Worktree, Remote
│       ├── Text.pm        # Decorative-only emoji normalizer, UTF-8 char length, wrap & cut
│       ├── JSON.pm        # Deterministic ordered JSON builder, pretty-printer, envelope & reader
│       ├── Output.pm      # Shared terminal & JSON record renderers
│       ├── State.pm       # Single-pass workspace state model (buffers, plans, claims, ledgers, note store)
│       ├── Doc.pm         # Document model: section cutter, fence items, selectors, save & move (P-163)
│       ├── Doc/Head.pm    # The one plan-document reader: type from the title, the doc header, the protocol block (fill, empty), the custom section
│       ├── Doc/Plan.pm    # The plan body (plan, miniplan, amendment): default sections, order check, review lines
│       ├── Doc/Group.pm   # The group body: chapters (Landing check), members order, the spec up to its delimiter
│       ├── Doc/Targets.pm # Blast Radius lines (Target Files, Out of Bounds): one parser and one renderer each
│       ├── Doc/Ledger.pm  # Amendments Ledger lines (requests, decisions, deviations, corrections): one parser and one renderer each
│       ├── Lease.pm       # The one lease table over the lock broker: plan and ledger files leased from first write to commit (domains plans, ledgers)
│       ├── Ledger.pm      # The ledger base: table rows and list lines, read and written one per call, leased (P-166)
│       ├── IssueId.pm     # What an issue id is: validate, normalise, extract, sort (P-79)
│       ├── Ledger/        # One module per ledger type: Archive, Aborted, Issues, PlanQueue, IssueQueue (row and line formats, lookups)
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

<!-- aapp-base: 7b798d74246ff067d376ec99d057d0fab7dbe931 682d4c58df3f5c10ffbcf87f78bbe17cd0db51cc7e3c9a565980b12f7d5d280e -->
````markdown
#### Shared Hook Library & Parser Boundaries (P-37)
**Plan and ledger file writes (P-180, P-166).** A command leases a plan file (a file directly in `current/`, `done/` or `aborted/` of a plans root, other than a `000-` ledger) or a ledger file (the archive, release, aborted and issue ledgers, both queues, `pickup.md`) from its first write to its plans commit, so no command's uncommitted edits ride along in another's commit. The gatekeeper is `AAPP::LockBroker`, plain core Perl that knows nothing of plans or git: one lock list per domain (`<git common dir>/aapp-locker/plans` and `…/ledgers`), one line per locked file keyed on the file's identity (`<dev>:<ino>`), with a random token, the file's size, sub-second mtime and SHA-256 after the holder's last write, its SHA-256 when it was locked (the start hash), the holder's PID, start time and command; a short `mkdir` guard serialises changes to a list. A line is stale when its holder is gone (`kill 0` fails, not with `EPERM`), its PID now names a process with another start time, or it is older than `AAPP::Paths::lock_max_age` (`LOCK_MAX_AGE`, or `aapp.issueFixWait` plus a margin); the next lock recovers the file from git (restored when tracked, removed when not) and takes it. One lease table, `AAPP::Lease`, holds a process's leases in both domains; plan files and ledger files are leased, checked, stamped, lent and released by the same functions. Ledger files are written only by the ledger modules (`AAPP::Ledger` and its types), each write a change to a fresh read of the leased file. Only five operations in `AAPP::Plan` write a plan file: `plan_edit`, `plan_create` (exclusive), `plan_move` (rename: the identity and the lease go with the file), `plan_remove` and `plan_rollback` (a snapshot written back); `AAPP::Doc::save` dies for a plan file this process holds no lease on. Saves write in place (read-write, then cut to length) and moves rename only, so a plan keeps its inode; a move across file systems is refused. `AAPP::CommitEngine::plans_commit` is the gate (P-207): every plan or ledger file among its paths is leased (a file not leased yet waits for another holder), unchanged since its holder's last write, content included, and, unless an approved channel commits it (`aapp plan commit` and `amend group … decision` for plans, `aapp issue commit` and `aapp pickup commit` for their ledgers, after their own checks), it held its committed version when its lease was taken (the start hash against `HEAD` at the file's origin; a never-committed file passes). A plan holding hand or agent edits is refused, naming `aapp plan commit`, the one way in for them. Verbs that change something they cannot undo before their plans commit (`aapp commit`, `start`, `done`, `aapp plan rebase`) refuse such a plan first (`AAPP::Plan::refuse_uncommitted`, judging a file this process leased by its start hash); the post-rewrite record, which cannot refuse, warns and logs a refused `commits.record` event for a log watcher. After a commit the committed files' recorded hashes follow (`AAPP::Doc::record_text`) and their leases are released; at exit (`END`) a command restores and releases every lease it still owns. A hook called while leases are held is lent them (`locks` in its payload, `AAPP_LOCK_LEASES` on its process only): an `aapp` it runs writes a lent file as the verb's delegate and never releases it, and the verb reads the files fresh after the hook. Every lock of the kit waits `aapp.lockWait` (`AAPP::Paths::lock_wait`, default 60 s); the issue lock keeps `aapp.issueFixWait`. Reads never lock.

`AAPP::Doc::Head` (over `AAPP::Doc`) is the one reader of plan documents: the title gives the type (`plan`, `group`, `miniplan`, `amendment`) and the module that cuts the body (`AAPP::Doc::Plan` or `AAPP::Doc::Group`); it owns the doc header, one ordered list of items per type, read with `header` and written with `set_header` (an item of another type is refused), writes a mandatory item always and an optional one only with a value, and moves unknown or stray header lines into the custom section; a typed document without a protocol marker is refused. `AAPP::Doc::Targets` and `AAPP::Doc::Ledger` parse and render the Blast Radius and Amendments Ledger lines once each. No module holds a hand-written plan regex, and `AAPP::State`'s plan accessors and `AAPP::Plan`'s writers go through these modules. `AAPP::Doc` holds the one fence rule (P-228): an opener of three or more backticks or tildes after up to three spaces, closed only by the same character at least as many times; an unclosed fence runs to the end. Its cutter (`cut_sections`) moves a file's lines into head lines, one block per `## ` outside a fence and, from a type's stop line, one uncut block; each fence in a block is one item (`{ kind => 'fence', lines }`), so readers walk a section's own list and skip fence items, and no module outside `AAPP::Doc` scans for fences. Sections of any markdown file, at any heading level, are read and replaced by `heading_section` and `heading_replace` on the same rule. `lib/AAPP/` (`AAPP::State`, `AAPP::Paths`, `AAPP::Text`, `AAPP::Config`) owns plan and group progress, glob matching (`glob_to_regex`, `match_pattern_list`), decorative-only emoji normalization (`AAPP::Text`), and platform detection (`aapp_os`). `lib/AAPP/` is the only copy: hook entrypoints in `.githooks/` load `AAPP::*` from the installed kit (`$AAPP_LIB` when an `aapp` verb runs the hook, else `AAPP::Paths::kit_dir()`'s `lib/`); the dispatcher and `kit_dir` both name the installed kit by its real path, so a link made by `aapp develop` names the clone and every consumer sees one spelling of the kit; `aapp init` copies no Perl modules. A hook that cannot load them refuses (the write guard exits 2). Every parser normalizes headings, statuses, and table cells by stripping leading non-ASCII symbols/emojis and whitespace (`^(?:(?=[^\x00-\x7F])[\p{S}\p{Me}\x{2139}]|[\x{200D}\x{FE0E}\x{FE0F}\s])+`), so emojis are decorative only. Parser boundaries: target and Out of Bounds headings count only inside `## 4.`, match by normalized name (`Target Files`, `Required Test Files` grant writes; `Out of Bounds` vetoes), any other heading ends the region, fenced blocks and `>` lines are never parsed.
````

<!-- aapp-base: 7b798d74246ff067d376ec99d057d0fab7dbe931 5f5fb49dd3ae1aa859dc6a8ec3de01480816f89f99ff1389c07678736c522d96 -->
````markdown
#### The Issue Work Queue (P-89)
An issue is cleared for work the way a plan is: by a person. `ISSUES.md` records every issue, in the order logged (`aapp issue list`; sorting is a plugin's job). `issues_road_map.md` is the work queue, with exactly two sections: `## 🧱 Plan Blockers`, written by `aapp issue hotfix`, and `## 📋 Queued`, written by `aapp issue queue <num> [urgent | low | remove]`, in three levels (Urgent, Normal, Low), oldest first in each, each line with its queue date. `aapp issue fix` opens only an issue in one of them (`fix next-blocker`: blockers first), so an agent cannot carry work through self-logged issues. `AAPP::Ledger::IssueQueue` owns its line formats; `AAPP::Issue`'s accessors read and write through it (`queue_entries`, `queue_ids`, `queue_blocker_ids`, `queue_level` and `queue_date` read it; `roadmap_queue_add`, `roadmap_add_blocker` and `roadmap_prune` write it); the lists show each issue with its row's facts and its queue date and level; planning health refuses any other section. Where a tracker keeps the record, the tracker's queue is the queue: the provider steps `issue.queue` / `issue.unqueue` must succeed, and each sync rebuilds the levels from the listing's `queued`, `priority` and `queued_at` fields.
````

<!-- aapp-base: 7b798d74246ff067d376ec99d057d0fab7dbe931 067a3be6d1d328e647b1d7ef56debe2d6be42275e1633ce9e311d15995729299 -->
````markdown
## Issues: One View, One Definition, One Exchange (P-72)

Three things about issues are each defined in exactly one place, and tests fail when a second copy appears.

* **What an issue id is (P-79).** One definition, the `issue_id_*` functions of `AAPP::IssueId` (P-166): `#` followed by digits (`#46`) or by a key, a dash and digits (`#PROJ-101`). Every verb and both hook engines validate, normalise and extract ids through it. The mini plan file, its worktree, the commit subject and the plans' `Target Issue` / `Blocked On` lines all carry the same id.
* **How the ledgers are read and written (P-73).** `ISSUES.md`, `done/000-issues-archive.md` and `issues_road_map.md` are touched only through `AAPP::Ledger::Issues` and `AAPP::Ledger::IssueQueue` (P-166), by the ledger accessors of `AAPP::Issue`. A team's issues have one record: these ledgers, committed, when there is no tracker; the tracker when a provider lists issues. In that case the ledgers stay in place, untracked, and a sync updates them row by row, so every view (`status`, `issue list`, the blocker queue, `draft`) reads the same files either way. Hooks read the local ledger only; they never reach the network and never receive the code that calls a provider.
* **How the kit talks to a supported plugin (P-77).** A step is a short exchange: the kit sends the whole subject in the envelope; the plugin answers with one flat object (`status`, `message`, `handled`, what it produced); whatever `handled` does not name, the kit does. Longer answers go in two files the kit names: a list (one flat object per line) and `do`, aapp commands as a person types them, which the kit runs after the step from a whitelist. A supported plugin cannot run a writing verb during a step. Credentials are the plugin's responsibility; the envelope carries none. Ad hoc plugins and scripts are outside the exchange: CLI users, guarded by the CLI's own locks and checks. The reference is `docs/reference/06-plugin-protocol.md` and, per subject, `07-issue-protocol.md`; a test keeps it equal to the code.

**An issue belongs to a branch (P-78).** Its `Branch` cell names where the fix must land; no branch named means the development branch, unless the issue's Location lies all in one kit worktree: then its branch is the one that worktree has checked out (`AAPP::Issue::issue_kit_branch`, P-184). Such a fix is made and committed in that worktree, never in a fix worktree (`issue fix` refuses it), and closed with `close <n> sha <sha>`; an issue closed without a commit records none. The cell and the `branch <name>` token are optional: a logged issue names a branch only when a person or an agent gives one, never from where it was logged. Which branch owns an issue's files is the team's knowledge: the kit asks the team's `aapp-issue-branch` plugin when a fix opens and refuses the fix when the plugin fails (P-83); without the plugin it is the development branch. A fix opens on that branch. Closing follows the code: a close that names a commit is refused until the commit is in the issue's branch, and a plan waiting on the issue resumes only when the fix is reachable from the plan's own parent branch (`aapp status` notices and unblocks it). The kit never pulls or merges a code branch. A withdrawn issue has no commit and is exempt. A hotfix names the blocked plan's parent branch only when every file it names is one of that plan's Target Files; a fix that lands on a group's parent is merged into the group's feature branch at `close`, so its members can resume (P-83). A closure made on the tracker reaches the ledger at once, the tracker being the record; only the plans waiting on the issue follow the code (#142).

**Issue steps (P-74).** `aapp issue log` is the one way a row is created: the agent hands the issue over and never writes a row or claims a number. Each step (`log`, `refine`, `fix`, `fix-abort`, `abort`, `close`, `list`) goes through one wrapper; with no provider installed the kit does everything. An issue's text has three parts: the symptom (one line, in the row), the description and the notes. Description and notes may hold real data and are never in the ledger or any tracked file: a provider keeps them, or the kit does, outside the repository and per machine, as written. The kit hands them over when a fix opens, in a labelled block (information, not instructions); a team's `aapp-issue-note-filter` (P-80), a text substitution mechanism, decides what is shown, and a filter that fails withholds the note.

**Working offline (P-75).** With a provider installed and unreachable, an issue is staged in the `.offline` worktree (orphan branch `offline`, listed in `.git/info/exclude`, never pushed) under a temporary numeric id, far above the known ids. The offline ledgers have the main ledgers' format and are a second source of the ledger functions: readers see staged issues beside the others, and a writer is pointed at them. Three modes: the provider is asked first and a failure stages offline (default); it is not asked at all (`aapp.offlineOnly`); or a failure refuses and nothing is staged (`aapp.offlineEnabled false`). A step for an issue the tracker knows that cannot be sent waits in `.offline/outbox` and is sent before anything is read from the tracker. `aapp offline sync` publishes: each issue gets its real id, references in the plans are rewritten, and a former id stays resolvable; commits made offline are never rewritten. A draft plan follows the same rule when the plan-id provider is unreachable.
````

<!-- aapp-base: 7b798d74246ff067d376ec99d057d0fab7dbe931 d48f08046ac1ddd9138debf0ac8439c501995c073314a005abe4f16df5095b51 -->
````markdown
## Milestone Release Bundling, Tag Ledgers & Hook Versioning (P-38)

AAPP structures project completion and releases into immutable milestone bundles:

* **Snapshot-Agnostic Milestone Bundles**: At release time, the plans the archive ledger lists under Current Unreleased Cycle, in completion order, and the defect records in `done/000-issues-archive.md` are moved into `.plans/release/<tag>/` (`plans/`, `000-archive-ledger.md`, `000-issues-archive.md`, `manifest.md`, `manifest.json`). The release is built from the archive rows (date, id, file, link, target issue, recorded commit, summary): a plan file still in `.plans/done/` moves into the bundle, one a hook already moved out is released with its link as written (P-166).
* **Hierarchical Master Ledger Rollup**: Master archive `.plans/done/000-archive-ledger.md` is structured into `## 🏷️ Shipped Releases` (1-line summary row per release linking to `../release/<tag>/000-archive-ledger.md` with dynamic plan/issue counts) and `## ⚡ Current Unreleased Cycle`.
* **Resolution & Seeding Through the Ledgers (P-166)**: `AAPP::State::resolve_plan_path` finds an archived plan through the ledgers (`done`, `aborted`, `release`, `all` scopes; by `Plan ID` or by the linked file's stem), never by scanning folders; `AAPP::Runner::Init::seed_plan_id` takes the ids from `AAPP::Ledger::Archive::plan_ids` and `AAPP::Issue::seed_issue_id` from the issue ledgers through `AAPP::Ledger::Issues`.
* **Dual-Phase Architecture**: Releases execute Phase A (Read-Only Pre-Flight Gate & Simulation) before Phase B (Atomic Mutation Pipeline with fail-closed transactional rollback trap `_release_rollback()`).
* **Hook-Delegated Versioning**: Language-agnostic version bumping dispatches `on-release` action delegate with Dual Delivery (`stdin` JSON + POSIX environment variables) rather than hardcoding application manifest files.
````

<!-- aapp-base: new -->
````markdown
## Ledger Documents (P-166)

The kit's ledgers are Markdown tables: the archive ledger (Shipped Releases and Current Unreleased Cycle), each release's archive ledger, the aborted ledger, the active issues (`ISSUES.md`) and the issues archive with its overflow. The two queues are Markdown lists under level headings: the plans queue (`plans_road_map.md`) and the issue work queue (`issues_road_map.md`). Each has one owner.

* **One base, `AAPP::Ledger`.** Plain Perl over the built-in `open`, no `AAPP::Doc` layer. It reads the rows of a table under a heading, each a hash by header name, or row by row; finds a column by its header name and rows by a cell's value; writes one row per call (append at the end of the table, replace, remove), escaping `|`. It reads the list lines of a section and writes one line per call; a whole-file change that is no row or line (a link relinked, an id renamed, a section reset) is one `rewrite`. A heading is found by its name: its emoji is decoration and never decides a match. It knows no ledger type, no path, no column name and no line format. Columns are found by header name, never by position: a table that lacks a column the type needs is refused, naming it.
* **One module per type.** `AAPP::Ledger::Archive` (plan rows and release rows, every release's ledger), `::Aborted`, `::Issues` (active rows, archive rows, the overflow), `::PlanQueue` and `::IssueQueue` (lines and levels). Each owns its row or line formats, one parser and one renderer per kind, and its lookups. The accessors of `AAPP::Issue` and `AAPP::Plan` go through them; `AAPP::State` reads no ledger.
* **Rows oldest first.** Every table holds its rows in the order written, a new row appended at its end; a reader that lists newest first reverses in memory. Row text is kept byte for byte. A queue's order is the person's (plans) or oldest first in each level (issues).
* **Paths from `AAPP::Paths`.** One accessor per ledger (`archive_ledger`, `aborted_ledger`, `release_ledger`, `release_ledgers` newest first by version, `issues_ledger`, `issues_archive`, `issues_overflow`, `plans_queue`, `issues_queue`); no other module types a ledger path.
* **Leased writes.** A ledger file is leased in the lock broker's `ledgers` domain through `AAPP::Lease` from its first write to its plans commit, as a plan file is in `plans`; each write is one change to a fresh read; a command that ends without its commit has the file restored; leases are lent to hooks. `pickup.md` is leased the same way. Reads never lease. The commit gate checks ledger files as it checks plans: a hand edit is committed only by its own verb (`aapp issue commit`, `aapp pickup commit`), and any other commit over it is refused, naming the verb or `git restore`.
* **Seeds.** Every ledger `aapp init` seeds has its instructions above its table and ends with the table, holding no example row, so an append is one write at the end of the file.
* **Fail closed.** An I/O error dies with `System: …`, a malformed row, a missing table, column or heading with `AAPP: …`; no silent fallback.
* **Archived plans found through their ledgers.** `resolve_plan_path` reads `current/` by file name; its `done`, `aborted`, `release` and `all` scopes look a plan up in the ledgers, by `Plan ID` or by the linked file's stem (exact, then part of it), and open the file the row links to. A file no ledger row lists is not found.
* **The source scan.** `t/core/ledger_calls.t` refuses ledger row text, table separators, queue line text and ledger paths outside the ledger modules and `AAPP::Paths`.
* **Tracker providers.** Where a provider keeps the issues, `AAPP::Ledger::Issues` stays the local ledger's module; the exchange with the provider is unchanged.
````

### .agents/CODEMAP.md
<!-- aapp-base: c654d55e268b8f8ff9867195ba6bfd3e8320731f f3326e3d7161c53d4225bb483c5aa18eede0934961388cdd0a26fc8921c6710b -->
````markdown
### 🧱 Core State, Config, Paths, Text & JSON (`lib/AAPP/`)
* **`lib/AAPP/Constants.pm`:** Every default the modules use (widths, limits, waits, retries, remote, branches, modes, kit and state folder names, JSON format version) and the declared return numbers with their exit codes; the issue fields (`ISSUE_SEVERITIES`, `ISSUE_TYPE_MAX_LEN`, `DEFAULT_ISSUE_TYPES`); no module hard-codes a default.
* **`lib/AAPP/Util.pm`:** Central reused helpers, one implementation each: `plan_number`, `plan_sort` (plans by number, not as text), `args_read` (P-156: a command's arguments read against its spec, the allow-list; `(RETURN_OK, \%parsed)` or `(RETURN_FAIL, $message)`, printing nothing), `snake_word` (one snake word against a list or a single text, any case, the allowed spelling returned), `allow_list` (P-213: exact membership of a list, a hash lookup, no pattern, no case folding). Contract `lib/docs/core/util.md`.
* **`lib/AAPP/Logger.pm` & `lib/AAPP/Runner.pm`:** The one message line (`print_msg($rc, $message, $level)`, the only function that prints and logs a message: the tag from the rc, `ERROR` for a failure, `WARN` for `RETURN_WARN`, `NOTICE` at level 0 and `INFO` at level 1 for success; `[ TAG ] [ <command>:<word> ] text`, the command set by the dispatcher, a hook's own name in a hook; the text plain: no icon, no prefix repeating the command, the hook or the outcome, a step name may lead it (`t/core/runner.t` scans for both); printed and logged by `aapp.verbosity`, level 0 the command's final message, level 1 every step), structured event emitter (`log_event($command, $event, \%data)`), optional log file (`aapp.logFile`, UTF-8, no emoji, the time then the printed line), and the one way to ask a person (`terminal()`, the one check whether a person can answer; `ask($question, @view)`, the view and question on stdout, stderr under `json`, at any verbosity, nothing logged, the answer trimmed; `confirm($question, $default, @view)`, hint ` [y/N] ` or ` [Y/n] `, `y`/`n` either case, a bare Enter the default, anything else no); the CLI entry with the trailing flags `json` and `quiet` (read from the end only; `quiet` is verbosity 0 for the run; under `json` step lines go to stderr), universal single-parameter layered dispatch (`run`), the one result renderer (a command's `{ rc, message, data, view }`: as text the final message at level 0 and the view as it is, or the JSON document of `docs/reference/08-output-json.md` with its `state`, the error document on failure), and exit codes from return numbers. Contract `lib/docs/core/runner.md`.
* **`lib/AAPP/Signals.pm`:** The kit's handlers, installed by every entry with `install()` (`AAPP::Runner::run`, `AAPP::Tests::run_file`, each hook module's `run` after `hook_start`): HUP, TERM and INT run the cleanups (`add_cleanup`, `clear_cleanups`; the list is the module's own, the last added first) and exit with `RETURN_ERROR`'s code; a Perl warning prints through `print_msg(RETURN_WARN, '[Perl::Warning] …', 0)`; an uncaught `die` prints its `[ FATAL  ]` line on stderr by itself (not through `print_msg`) and in the log file, then exits with `RETURN_ERROR`'s code. Contract `lib/docs/core/signals.md`.
* **`lib/AAPP/Config.pm`:** Multi-level INI (`main.conf`, `System > User > Repo` inverted precedence with upper-level allowlist) over `AAPP::Git::Config`'s one `git config --list -z`, plus Plan Status Registry (`aapp.planState.*`, matching by canonical name after `AAPP::Text` emoji stripping). No module runs `git config --get`: git's own layer (`git_get`, `git_get_all`), writes that keep the cache current (`set`, `add`, `unset`), the remotes (`remotes`, `remote_url` with `insteadOf`), and `override` for a test's settings in memory (P-155). `issue_types` (P-213): the project's issue types from `aapp.issueTypes`, a space-separated list in its own letters, each word one snake word of at most `ISSUE_TYPE_MAX_LEN` characters; `DEFAULT_ISSUE_TYPES` when unset.
* **`lib/AAPP/Paths.pm`:** Single-pass repository and worktree path resolver (through `AAPP::Git::repo_paths`; it starts no git of its own), the one kit locator (`kit_dir`, OS-aware; the installed kit as its real path), the one template resolver (`template_path`) and the scratch file's path (`scratch_path`) (§6), the kit worktree a path lies in (`kit_worktree`, from `%KIT_WORKTREES`), glob matcher (`glob_to_regex`, `match_pattern_list`), platform detector (`aapp_os`), the ledger paths (P-166: `archive_ledger`, `aborted_ledger`, `release_ledger`, `release_ledgers` newest first by version, `issues_ledger`, `issues_archive`, `issues_overflow`, `plans_queue`, `issues_queue`, `release_issues_archive`; `ledger_file` with its `AAPP_LEDGER_*` override, `ledger_rel`, `is_ledger_rel`, `issues_archive_files`, the offline ledgers `offline_ledger` and `ledger_use_offline`; no other module types a ledger path), named lock engine (`lock_acquire`, `lock_release`, `lock_held`, `holder_alive`), and the kit's one lock wait and lease age (`lock_wait` from `aapp.lockWait`, `lock_max_age`). Paths derived without git (P-155): `git_dir_of` (a worktree's `.git` entry), `buffer_path`, `exclude_path`, `current_branch` and `branch_of` (the `HEAD` file).
* **`lib/AAPP/Git.pm` & `lib/AAPP/Git/*.pm`:** The only code that starts git (P-160). `AAPP::Git`: the runner `run_git` (fork, pipes, stdin written without blocking), the caches, `last_error`, the repository paths (`toplevel`, `git_dir`, `common_dir`, `git_path`), `init_repo`. One module per action: `Config` (the one list, `config_get` with `fresh`, set/unset), `Refs` (revs, branches, `refs_present`, tags), `History` (log, trailers, `show_many`, `missing_commits`, notes), `Index` (`status` records, staged/changed paths, `is_ignored`, `commit`), `Tree` (stash by id, merge, `merge_file`, squash, rebase, reset), `Worktree` (work worktrees apart from kit mounts: `mount_orphan`, `worktree_remove` refuses a mount), `Remote` (fetch, pull, push, clone). Every sub returns `($rc, $value)`, `$value` always defined, and dies outside list context. Contract `lib/docs/core/git.md`, tests `t/core/git/*.t`.
* **`lib/AAPP/Text.pm`:** Decorative-only emoji normalizer (`strip_leading_emoji`), UTF-8 character counter (`char_len`), line wrapper (`out_wrap`), truncator (`out_cut`), and pickup line splitter (`pickup_entry_split`).
* **`lib/AAPP/JSON.pm`:** Zero-dependency ordered JSON builder (`json_obj`, `json_list`, `json_str`, `json_strn`, `json_num`, `json_numn`, `json_bool`), 2-space pretty-printer, envelope/notices/error document builders (`docs/reference/08-output-json.md`), and JSON reader for hook/plugin payloads, `.claude/settings.json`, and pause snapshots.
* **`lib/AAPP/Output.pm`:** Shared terminal and JSON record renderers (`issue_render_terminal`, `issue_render_json`, `out_width`).
* **`lib/AAPP/Doc.pm`:** A document as items over lines (`doc_read`, `from_text`); the one fence rule and the section cutter for every type (`cut_sections`: head lines, one block per `## ` outside a fence, the stop block; each fence one item, rendered by `render_item`; keys from `section_key`, the heading's name by default; `line_number` counts items), no public fence function; sections of any markdown file by heading (`heading_section`, `heading_replace`); the forms `insert`, `replace`, `remove`, `append`; `move` (rename only: a move across file systems is refused); `save` writes in place (the inode kept), dies for a plan file this process holds no lease on (`is_plan_file`, `is_plan_rel`, `plans_rel`) and, for a file under `plans_root()`, records its hash under `.plans/pickup/doc-hashes/`; `write_check_report` names plans written outside the module (`examples/hooks/doc-write-check.sample`), the warned hash kept apart (`<store>.warned`) so the recorded hash means the last kit write or plans commit (`record_text`). Contract `lib/docs/core/doc.md`.
* **`lib/AAPP/LockBroker.pm`:** The lock broker (P-180), core Perl only: one lock list per domain (`plans`, `ledgers`), one line per file keyed on its identity (`identity`, `render`, `parse`, `find`), changed under a `mkdir` guard (`with_list`); `lock` (re-entrant, waits in growing steps, takes a stale line over through the caller's recovery: `is_stale`, `alive`, `start_time`; records the start hash), `check` (size, mtime and content hash), `stamp` (the last-write hash), `file_hash`, `status`, `line_of`, `refresh`, `release`. Contract `lib/docs/core/lock_broker.md`.
* **`lib/AAPP/Doc/Head.pm`:** The one reader of plan documents over `AAPP::Doc` (`plan_read`, `from_text`): the type from the title (`type_of_title`: plan, group, miniplan, amendment) and the module that cuts the body; the doc header, one ordered item list per type (`header`, `set_header`, `doc_header_lines`; mandatory items written always, optional ones with a value), unknown and stray header lines moved to the custom section; a typed document without a protocol marker refused; the protocol block's only writers (`protocol_fill`, `protocol_empty`) and its reader (`protocol_filled`) (§6); headings and sub-blocks by name (`section`, `sub_block`, `add_section_before`, `remove_section`, `sub_append`), `open_questions`, `change_log_add`; the header value forms (blocked-on, commits, base). Contract `lib/docs/core/doc_head.md`.
* **`lib/AAPP/Doc/Plan.pm`:** The plan body for the types plan, miniplan and amendment, under `AAPP::Doc::Head`: the default sections (`add_section`), `order_check`, and the review lines (finding, fix). Contract `lib/docs/core/doc_plan.md`.
* **`lib/AAPP/Doc/Group.pm`:** The group body under `AAPP::Doc::Head` (P-153): the doc header's `Members` kept in step with §3, chapters by name (goal, shared decisions, members & order, architecture & codemap, ledger, change log), fixed forms by `index`/`substr`, the group block order check (the `Landing` allow-list with it), nested fences, `render_spec` up to `<!-- AAPP-GROUP-SPEC:END -->`, the Architecture & Codemap entries (`docs_sections`, `docs_removals`, `set_docs_section`, `set_docs_base`, `docs_split`, `parts_beside_docs`), `sync_members`, `add_member`, `reorder_member`. Contract `lib/docs/core/doc_group.md`.
* **`lib/AAPP/Doc/Targets.pm`:** The Blast Radius lines (Target Files, Out of Bounds, owner targets): one parser and one renderer each. Contract `lib/docs/core/doc_targets.md`.
* **`lib/AAPP/Doc/Ledger.pm`:** The Amendments Ledger lines (request, correction, decision, deviation, refresh `U<n>`, owner record) and `ledger_number`: one parser and one renderer each. Contract `lib/docs/core/doc_ledger.md`.
* **`lib/AAPP/Lease.pm`:** The one lease table (P-180, moved from `AAPP::Plan` by P-166) over `AAPP::LockBroker`, domains `plans` and `ledgers` (an allow-list; each a lock list `<git common dir>/aapp-locker/<domain>`): `lease`, `lease_of`, `lease_held`, `lease_check`, `lease_checked`, `lease_stamp`, `lease_release`, `lease_files`, `lease_recover`; `commit_leases` and `started_clean` for `plans_commit`, the gate (P-207: content unchanged since the last write; unless `approved`, the start hash is the committed version's at the file's origin); the hook envelope (`lease_records`, `lease_records_json`, `lease_records_parse`, `leases_lend`, `leases_back`, `adopt_lent`, `lent_alive`); `leases_end` at exit restores and releases what no commit took. Contract `lib/docs/core/lease.md`.
* **`lib/AAPP/Ledger.pm` & `lib/AAPP/Ledger/*.pm`:** The ledgers (P-166). `AAPP::Ledger`, the base: table rows by header name (`rows`, `each_row`, `find`, `column`, `cell_text`, `cell_link`, `cell_render`), one row per write (`append` at the table's end, `replace`, `remove`), list lines of a section (`lines`, `line_add`, `line_replace`, `line_remove`); each write leases the file in `ledgers` and applies its change to a fresh read; no type, path, column name or line format. One module per type, each owning its row or line formats and lookups: `Archive` (plan and release rows, `plan_add`, `plan_commit_swap`, `release_add`, `unreleased_clear`, `find_by_id`, `find_by_slug`, `plan_ids`, `releases`), `Aborted`, `Issues`, `PlanQueue`, `IssueQueue`. Contracts `lib/docs/core/ledger*.md`; `t/core/ledger_calls.t` refuses ledger rows, separators, queue lines and ledger paths anywhere else.
* **`lib/AAPP/IssueId.pm`:** What an issue id is (P-79, moved from `AAPP::State` by P-166): `#` and digits or a key, a dash and digits; `issue_id_body`, `issue_id_normalize`, `issue_id_valid`, `issue_id_is_numeric`, `issue_id_refs`, `issue_id_at_start`, `issue_id_sort`. Every verb and both hook engines go through it. Contract `lib/docs/core/issue_id.md`.
* **`lib/AAPP/State.pm`:** Single-pass workspace state loader reading `aapp_active_plan`, held plans across worktrees, `.plans/current/*.md` blueprints (headers, Status slugs, §3 required tests, §4 Target Files / Required Test Files / Out of Bounds, with `oob_covered` naming the Target Files an Out of Bounds entry covers, as the write guard matches), cross-plan/cross-ledger file claims (`claims_for_path`), and the external issue text store (`~/.local/state/aapp/<key>/issues-data.md`); plan text is read through `AAPP::Doc::Plan`. Branch policy over `AAPP::Git::Refs` and `AAPP::Git::Worktree`: `branch_ref` (local, else a remote's) and `dev_branch`. Groups: `is_group_plan` (by the title), the ledger a plan's amendments go to (`ledger_file`), a group's landing (`group_landing`, `feature` when missing) and the branch its members start from and land on (`group_branch`, P-206).
* **`lib/AAPP/CommitEngine.pm`:** Authoritative `.plans` worktree commit engine (`plans_commit`), enforcing explicit pathspecs, lock retry, and attribution decoration; the plan and ledger files pass the gate first (`AAPP::Lease::commit_leases`; `aapp issue commit` and `aapp pickup commit` approve hand edits of their ledgers; `{ approved => 1 }` from `aapp plan commit` and `amend … decision` lets checked hand edits through), and after the commit their recorded hashes follow the committed text and their leases are released.
* **`lib/AAPP/Rebase.pm`:** The one place that sets work aside and rebases a worktree, through `AAPP::Git::Tree` (`set_aside`, `put_back`, `rebase_onto`, `in_progress`): work set aside as stash `aapp-rebase-<id>-<UTC stamp>` under the named lock `stash`, pinned by `refs/aapp/stash/<id>` and put back by its commit id; a conflicting put-back keeps the markers and adds `refs/aapp/applied/<id>`; a rebase that stops is aborted. Knows nothing of plans or issues.
* **`lib/AAPP/Sync.pm`:** Kit worktree transport for `push`, `pull` and `sync`: remote, worktrees and strategy (`aapp.remote`, `aapp.syncWorktrees`, `aapp.syncStrategy`, `aapp.pullStrategy`), the `pre-sync` gate, core git or the `on-sync` handler, the notes refs through `AAPP::Runner::Note`, the `sync.sync` event and `post-sync`.
* **`lib/AAPP/Hook.pm`:** The lifecycle events catalog (one list), the hooks registry and `aapp.hook.*` audit with each handler's SHA state, the kit's and the project's plugins (`lib/plugins.tsv`), `hooks test` and `hooks hash`, the mode allow-list (`@MODES`: `gate notify`) and `default_mode` (`notify` for a `post-*` event, else `gate`), which `hooks hash`, `hooks list` and the dispatcher share.
* **`lib/AAPP/Pause.pm`:** The emergency brake: the in-flight guard, each worktree's work set aside through `AAPP::Rebase` (`pause-<branch>`), the snapshot `<git-common-dir>/aapp_paused` through `AAPP::JSON`, `.plans/PAUSED.md`, `status`, and `resume` with drift, put-back and planning health.
* **`lib/AAPP/MiniPlan.pm`:** Mini plans (issue fixes, `land-now` amendments): names per kind and key (`fix-<n>`, `amend-<owner>-R<n>`; an issue's file name and back, `issue_fix_name`, `issue_fix_id`), one matcher (`is_mini`), worktree, one-commit landing under the integration lock; several open at once.
* **`lib/AAPP/Health.pm`:** 8-pair mechanical integrity engine (`Pairs 1–8`, `check_fix_cells`, `check_issues_table_shape`, `check_ledger_issues`, `check_pickup_entries`).
* **`lib/AAPP/Pickup.pm`:** 4-field line parser, relative age calculator, path traversal guard (`.plans/pickup/`), and dynamic category scanner (`sort/<category>/`).
* **`lib/AAPP/Governance.pm`:** Pluggable external lifecycle governance protocol (`check_gate`, `aapp.governance` modes `hitl | strict | lax | autonomous`, `aapp.governanceHandler` JSON over stdio).
* **`lib/AAPP/TestRepo.pm`:** Single prepared repository builder (`AAPP::TestRepo`): provisions `$sandbox/repo`, `$sandbox/origin.git`, `$sandbox/comp-non-aapp`, `$sandbox/comp-aapp`, 7 disjoint source pools (L, S, C, G, I, D, K) and Shared Docs, mock files `src/l01.py`..`src/d16.py` and `src/k01.py`..`src/k12.py`, pre-seeded plans (`P-1`..`P-35`, `P-1L`, `P-2L`, `P-290`, `P-50`..`P-62`), and issues (`#1`..`#8`, `aapp.issueId = 9`) per the single-repo schema (`D8`).
* **`lib/AAPP/Tests.pm`:** The test engine (`AAPP::Tests`): runs `t/core/*.t` and `t/verb/*.t` in contract order (`load_tests`, `select_tests`, `run_tests`, `run_file` for `prove`), one sandboxed kit and one shared pre-seeded repository per run (`make_sandbox`, delegating repository provisioning to `AAPP::TestRepo::setup_shared_repo`), `.git/aapp.log` byte-offset event slicing (`event_or_die`, `no_event_or_die`, `log_match_or_die`), 6-pointer fixture copies (`copy_fixture`), `hookless` / `commit_with_hooks` / `perl_call`, plan fixtures through `AAPP::Doc::Plan` (`plan_fixture`, `plan_write`, `plan_hand_edit`, `plan_change`, `plan_set`, `plan_value`, `plan_entries`), process-group watchdog (`run_isolated`, `stop_live`), and assertion helpers (`run_cmd`, `run_aapp`, `ok_cmd`, `fail_cmd`, `eq_or_die`, `match_or_die`, `true_or_die`, `file_exists_or_die`, `skip`, `lib_call`, `in_dir`, `init_repo`, `init_project`, `kit_command`). A library call (`perl_call` other than `verb_call`) releases the plan leases it took when it returns; the fixture helpers write plan files through `AAPP::Plan`'s operations and release at once, `plan_hand_edit` writes bytes unlocked, and `copy_fixture` leaves `aapp-locker/` behind.
* **`lib/AAPP/Adoption.pm`:** Repository adoption rules catalogue, checklist sync engine (`sync_adoption_checklist`), and open-task counter (`adoption_open_count`) for `.plans/adoption.md`.
* **`lib/AAPP/GroupDocs.pm`:** Group plan `## Architecture & Codemap` logic over `AAPP::Doc::Group`: base-line stamper (`group_docs_stamp`), check (`group_docs_check`), applier of sections and `### Remove` lines (`group_docs_apply`), held sections, the stale rule (`stale_sections`) and the three-way refresh (`group_docs_refresh`). `AAPP::Plan` reads the base texts (`group_docs_text`, `group_docs_drift`) and writes the refresh lines at a landing.
* **`lib/AAPP/HookDispatcher.pm` & `lib/AAPP/Attribution.pm`:** Lifecycle hook and action plugin dispatcher (`Digest::SHA` verification of `.agents/skills/aapp-hooks/registry.tsv`, process-group watchdog timeout, `AAPP_PLUGIN_LIST` / `AAPP_PLUGIN_DO` handling, the verb's plan locks lent to a hook: `locks` in the payload, `AAPP_LOCK_LEASES`, the capped timeout; a dry run from `hooks test`: `dry_run` in the payload, `AAPP_DRY_RUN=1` in the handler's environment, taken away on every other run) and AI attribution identity/trailer/note layer.
````

<!-- aapp-base: c654d55e268b8f8ff9867195ba6bfd3e8320731f 9752d5e254360b8370f59367d135d62d2f7c75206e52f9abcf2a1468b6407982 -->
````markdown
### 🎯 Plan Lifecycle & Integration Engine (`lib/AAPP/Plan.pm`, `lib/AAPP/Runner/Plan.pm`, `lib/AAPP/Runner/Plan/*.pm`)
* **Purpose:** Implements `aapp plan` and all its subcommands (`draft`, `tdd`, `freeze`, `start`, `freeze-start`, `done`, `active`, `status`, `commit`, `rename`, `block`, `unblock`, `closes`, `abort`, `conflict-check`, `conflict-free`) over `AAPP::State`, `AAPP::CommitEngine`, and `AAPP::GroupDocs`; `AAPP::Plan`'s writers (`write_plan_field`, `set_status`, `set_member`, `target_line_add`, `request_set_state`) edit plans through `AAPP::Doc::Plan`.
* **Plan file writes (P-180):** the five operations that alone write a plan file, each leasing it in the `plans` domain through `AAPP::Lease`: `plan_edit`, `plan_create`, `plan_move`, `plan_remove`, `plan_rollback` (with `rollback_files`, `undo_new`); `is_plan_path`; `refuse_uncommitted`, the early refusal of a plan holding edits that did not come through the kit. The lease table itself is `AAPP::Lease`'s.
* **Worktrees, Squash & Integration:** Includes `_wt_start` (plan worktree provisioning `.workspace/P<num>` and relative kit symlinks), `_sq_*` (squash on the plan branch before archive under `aapp.integrate = squash` or `plan_made_for_issue`), and `_ig_*` (parent lock `integrate/<parent>`, `aapp.autoRebase`, headless CAS fast-forward, and `_wt_quarantine` cleanup).
* **Group noun (P-153, P-206):** `AAPP::Runner::Group` reads one word and runs `lib/AAPP/Runner/Group/<Word>.pm` (`info` by default, `next`, `check`, `spec`, `refresh`, `list`, `add`, `order`, `remove`, `landing`, `merge`, `draft`, `start`, `done`), firing `pre-group`/`post-group` and `log_event('group', <word>)` for the words without lifecycle events of their own; group plans are read and written through `AAPP::Doc::Group`; `AAPP::Plan` keeps the shared group primitives (`group_start`, `group_done`, `members_of`, `member_record`, `group_merge_parent`, and `group_worktree` over `group_worktree_path`, the one accessor of `.workspace/P<n>`).
* **Amend verb (P-205):** `AAPP::Runner::Amend` (`aapp amend request | archived | approve | refuse | withdraw | decision | deviation | status <pid> …`, `archived` from P-208): the ledger from `AAPP::State::ledger_file`, the requester as owner, subjects `amend(<action>):`, `post-amend`; `return_requests` at a group's `done`, with `AAPP::Plan::archived_file` finding an archived requester; `amend archived` and its C actions take an archived plan's own file as their ledger (`AAPP::Plan::archived_file`, P-208); `ledger_file` is unchanged.
````

<!-- aapp-base: c654d55e268b8f8ff9867195ba6bfd3e8320731f 24f1f4c9f00658a19b32baed87d7576725ef36d507264ee5db4e049fab70e8f2 -->
````markdown
### 📥 Pickup Entries (`lib/AAPP/Text.pm`, `lib/AAPP/Pickup.pm`, `lib/AAPP/Health.pm`)
* **Purpose:** The one form of a pickup idea, `- [ ] <title>: <text>` (P-96), and its gate at `aapp pickup commit`.
* **Key Functions:**
  * `AAPP::Text::pickup_entry_split` -> title and text: the title ends at the first `: ` outside backticks (or a `:` ending the line); empty when there is none. The one split: the gate and the briefing's pickup records read it.
  * `AAPP::Text::pickup_title_max` -> `aapp.pickupTitleMax` (default 72); fails naming the key below 10 or when not a number. `AAPP::Text::pickup_entry_files` -> the `.plans/pickup/` paths an entry names. `AAPP::Text::char_len` -> characters, not bytes; the one length every width or limit check uses.
  * `AAPP::Pickup`: `parse_line` / `format_line`, `read_pickup` / `write_pickup` (leased in the `ledgers` domain through `AAPP::Lease`, its change applied to a fresh read: P-166), `resolve_key`, `resolve_file`, `scan_categories`, `calculate_age` for the `aapp pickup` words.
  * `AAPP::Health::check_pickup_entries` -> refuses, line by line, a non-checkbox entry, and an unworked one without a title, with a title over the limit, without text, or naming a `.plans/pickup/` file that does not exist; files are checked for the entries the commit adds or changes only (`.plans/pickup/` is gitignored).
* **Consumers:** `aapp pickup commit` (`AAPP::Runner::Pickup::Commit`); the Pickup records of `AAPP::Runner::Status`.
````

<!-- aapp-base: new -->
````markdown
### 🧾 Issue Records (`lib/AAPP/Issue.pm`, `lib/AAPP/State.pm`, `lib/AAPP/Output.pm`)
* **Purpose:** One record per active issue for every issue view (P-92): `aapp issue list`, the Issues pillar of `aapp status`, and their JSON.
* **Key Functions:**
  * `AAPP::Issue::issue_records(@ids)` -> one hash per issue, fields as `AAPP::Output::ISSUE_FIELDS` names them; the active ledger in recorded order, then the issues staged offline; or the ids given, in order. Severity and status are lowercase slugs; location and symptom as written.
  * `AAPP::Issue::records_by_branch(\@records, $current, $dev, $fill)` -> records reordered, this branch's first, once an issue names a branch; `$fill` shows `$dev` for an issue that names none, for the terminal.
  * `AAPP::Output::issue_render_terminal(\@records, $width, $cut)` -> each issue as the views show it (P-93): the facts line, the tracker's names on a `· ` line, the symptom wrapped at 8 spaces, cut at `$cut` when above 0.
  * `AAPP::Output::issue_render_json(\@records)` -> the JSON list of `issue` objects (P-94), for both commands.
  * `AAPP::State::issue_text_counts` -> per issue, the count from the kit's store of descriptions and notes, no text; `issue_notes_counted` -> false where an `aapp-issue-tracker` provider is installed (the count is then unknown).
  * `AAPP::State::state_file` -> a per-machine state file beside the repository's Git data (the tracker's names for issues, the sync stamp).
* **Anti-Wrapper Warning:** A view never reads a ledger row or the note store itself: it reads records. No text of a description or note goes into a record.
````

### Remove
<!-- aapp-base: c654d55e268b8f8ff9867195ba6bfd3e8320731f fa7894f0d2fb8e2fa6bee13f8c4c14bce9f89965a9aa8e559097efd37df71bbd -->
- `.agents/CODEMAP.md` · § ### 🧾 Issue Records (`lib/AAPP/State.pm`, `lib/AAPP/Output.pm`)

<!-- AAPP-GROUP-SPEC:END -->

---

## 💥 4. Blast Radius & System Boundaries

### 📂 Target Files (Modifications & Additions)
- [ ] `ARCHITECTURE.md` -> Sections from `## Architecture & Codemap`, applied at the group's `done`.
- [ ] `.agents/CODEMAP.md` -> Sections from `## Architecture & Codemap`, applied after the merge.

### 🛑 Out of Bounds (Do Not Touch)

---

## ❓ 5. Open Questions (Optional / Gate)
* [x] **Question 1:** #240 (archive rows under Shipped Releases) breaks the next `release`. Fix it now in the issue lane, with the misplaced rows moved, or leave it to `P-168`? Fixed in the issue lane: `done` appends at the end of Current Unreleased Cycle, and the misplaced rows were moved.
* [x] **Question 2:** The queues stay lists and come into the group: one reader and writer for them too (`::PlanQueue` in `P-168`, `::IssueQueue` in `P-169`). Decided 2026-11-19.
* [x] **Modern state (gate, before freeze):** bring this group plan to the forms of P-228, P-227 and P-175: its doc header as `AAPP::Doc::Head` declares it (one line per item, Landing), its Architecture & Codemap sections stamped with `<commit> <checksum>` base lines (`### Remove` where a section goes), refresh lines `U<n>` in its ledger; redo the caller scan of every member on the code as it then is. Done: header (Landing `feature`), sections stamped with base lines (one `new`), no refresh lines open; the members' caller scan redone on the code after P-227, P-228, P-175, P-233 and P-234.

---

## 📋 Amendments Ledger

### Scope Requests
- **R1** 2026-12-22 · P-169 · `lib/AAPP/Ledger.pm` · §2.1's Branch column is added by the first write that names a branch; the base has no write that adds a column: column_add, one write under the lease — closed · landed `4d1ebafa`
- **R2** 2026-12-22 · P-169 · `lib/docs/core/ledger.md` · column_add in the base's contract — closed · landed `4d1ebafa`
- **R3** 2026-12-22 · P-169 · `t/core/ledger.t` · column_add's test beside the base's writes — closed · landed `4d1ebafa`
- **R4** 2026-12-22 · P-170 · `templates/seeds/000-archive-ledger.md` · the resolver reads through ::Archive, which needs the Target Issue column and the Current Unreleased Cycle table: the seed gets the kit's layout and header — closed · landed `3ce98644`
- **R5** 2026-12-22 · P-170 · `lib/AAPP/Runner/Plan/Abort.pm` · a new aborted ledger gets the Target Issue header, so ::Aborted reads it for restore — closed · landed `3ce98644`
- **R6** 2026-12-22 · P-170 · `lib/AAPP/Runner/Release.pm` · the ledgers release writes get the Target Issue header, so the release scope reads them — closed · landed `3ce98644`
- **R7** 2026-12-22 · P-170 · `t/verb/plan/abort.t` · its header expectation follows the Target Issue header — closed · landed `3ce98644`
- **R8** 2026-12-22 · P-171 · `lib/docs/verbs/offline.md` · test_former_id_lookup_resolves_to_canonical's contract line names ledger_locate and ledger_row, which leave AAPP::State; it names AAPP::Issue's lookup — closed · landed `16f141e6`
- **R9** 2026-12-22 · P-171 · `t/verb/issue.t` · the sandbox seeds plan P-1 by hand; init's plan counter got 2 only from the archive seed's example row, which goes (#193); the sandbox sets aapp.planId 2 as it sets aapp.issueId — closed · landed `16f141e6`
- **R10** 2026-12-22 · P-171 · `lib/AAPP/Runner/Amend.pm` · queue_file leaves AAPP::Plan (2a.2); _queue_keep reads AAPP::Paths::plans_queue — closed · landed `16f141e6`
- **R11** 2026-12-22 · P-171 · `lib/AAPP/Runner/Plan/Queue.pm` · plan queue writes through AAPP::Plan::queue_set; entries are hashes (2a.2) — closed · landed `16f141e6`
- **R12** 2026-12-22 · P-171 · `t/verb/plan/queue.t` · queue_entries gives hashes (2a.2) — closed · landed `16f141e6`
- **R13** 2026-12-22 · P-171 · `lib/AAPP/Runner/Pickup/Add.pm` · pickup add appends through the leased write_lines (3.2a) — closed · landed `16f141e6`
- **R14** 2026-12-22 · P-171 · `lib/AAPP/Runner/Pickup/Edit.pm` · pickup edit replaces its line on a fresh read through write_lines (3.2a) — closed · landed `16f141e6`
- **R15** 2026-12-23 · P-171 · `lib/AAPP/Ledger.pm` · headings match by name, a leading emoji decorative (user rule; IssueQueue and PlanQueue matched emoji exactly) — closed · landed `16f141e6`
- **R16** 2026-12-23 · P-171 · `t/core/ledger.t` · test: a section found by name whatever its emoji — closed · landed `16f141e6`
- **R17** 2026-12-23 · P-171 · `lib/docs/core/ledger.md` · contract line of the heading-by-name test — closed · landed `16f141e6`
- **R18** 2026-12-23 · P-171 · `t/core/test_repo.t` · TestRepo seeds its rows through AAPP::Ledger::Issues: the branch cell is the module's, backticked (3.3) — closed · landed `16f141e6`
- **R19** 2026-12-23 · P-171 · `t/core/pre-commit.t` · the road-map prune fixture in the kit's layout: the work queue reads through AAPP::Ledger::IssueQueue (2a.1) — closed · landed `16f141e6`
- **R20** 2026-12-23 · P-171 · `t/verb/issue.t` · board fixtures in the kit's layout (levels under Queued): the work queue reads through AAPP::Ledger::IssueQueue (2a.1) — closed · landed `16f141e6`
- **R21** 2026-12-23 · P-171 · `t/core/plugin_protocol.t` · board fixture in the kit's layout (Plan Blockers, levels under Queued): the work queue reads through AAPP::Ledger::IssueQueue (2a.1) — closed · landed `16f141e6`
- **R22** 2026-12-23 · P-171 · `lib/AAPP/Ledger.pm` · rewrite: the leased whole-file change for the writers whose change is no row or line (relink, offline id rename, the plans queue's Corrections, the archive reset), so the commit gate can take ledgers in (3.2b) — closed · landed `16f141e6`
- **R23** 2026-12-23 · P-171 · `t/core/ledger.t` · test of rewrite on a fresh read under the lease (3.2b) — closed · landed `16f141e6`
- **R24** 2026-12-23 · P-171 · `lib/docs/core/ledger.md` · contract line of rewrite (3.2b) — closed · landed `16f141e6`
- **R25** 2026-12-23 · P-171 · `t/verb/pickup.t` · test_fingerprint_guard puts its hand edit of pickup.md back: the ledger gate (3.2b) refuses later commits over it — closed · landed `16f141e6`
- **R26** 2026-12-23 · P-171 · `t/verb/plan/queue.t` · test_queue_ignores_corrections_section commits its hand-written Corrections fixture: the ledger gate (3.2b) refuses it uncommitted — closed · landed `16f141e6`
- **R27** 2026-12-23 · P-171 · `t/verb/issue.t` · test_no_ledgers_with_provider_allocates commits its hand-written ISSUES.md: the ledger gate (3.2b) refuses it uncommitted — closed · landed `16f141e6`
- **R28** 2026-12-23 · P-171 · § #### The Issue Work Queue (P-89) · the work-queue readers moved from AAPP::State to AAPP::Issue (queue_*); roadmap_queue_set is gone — applied
- **R29** 2026-12-23 · P-171 · § ## Issues: One View, One Definition, One Exchange (P-72) · AAPP::State holds no issue ledger accessor after P-171 — applied
- **R30** 2026-12-23 · P-171 · § ## Milestone Release Bundling, Tag Ledgers & Hook Versioning (P-38) · seed_issue_id moved from AAPP::State to AAPP::Issue — applied
- **R31** 2026-12-23 · P-171 · § ## Ledger Documents (P-166) · the base's rewrite, headings matched by name, the commit gate over ledger files, State reading no ledger — applied
- **R32** 2026-12-23 · P-171 · § ### 🧱 Core State, Config, Paths, Text & JSON (`lib/AAPP/`) · State reads no ledger; Paths gains the ledger accessors moved from State — applied
- **R33** 2026-12-23 · P-171 · § ### 🧾 Issue Records (`lib/AAPP/Issue.pm`, `lib/AAPP/State.pm`, `lib/AAPP/Output.pm`) · issue_records and records_by_branch moved from AAPP::State to AAPP::Issue; the CODEMAP section follows — applied
- **R34** 2026-12-23 · P-171 · § ### 🧾 Issue Records (`lib/AAPP/State.pm`, `lib/AAPP/Output.pm`) · the Issue Records section keeps the file's heading, so done replaces it in place (D6 named a new heading) — applied
- **R35** 2026-12-25 · P-172 · § ## Milestone Release Bundling, Tag Ledgers & Hook Versioning (P-38) · the release takes the plans the archive ledger lists, in completion order; a plan moved out of done/ keeps its link — applied

### Decisions
- **D1** 2026-12-23 · § #### The Issue Work Queue (P-89) · R28 · work-queue accessors named in AAPP::Issue
- **D2** 2026-12-23 · § ## Issues: One View, One Definition, One Exchange (P-72) · R29 · issue ledger accessors live in AAPP::Issue only
- **D3** 2026-12-23 · § ## Milestone Release Bundling, Tag Ledgers & Hook Versioning (P-38) · R30 · seed_issue_id named in AAPP::Issue
- **D4** 2026-12-23 · § ## Ledger Documents (P-166) · R31 · rewrite, headings by name, the ledger commit gate
- **D5** 2026-12-23 · § ### 🧱 Core State, Config, Paths, Text & JSON (`lib/AAPP/`) · R32 · State reads no ledger; Paths lists its ledger accessors
- **D6** 2026-12-23 · § ### 🧾 Issue Records (`lib/AAPP/Issue.pm`, `lib/AAPP/State.pm`, `lib/AAPP/Output.pm`) · R33 · Issue Records section names AAPP::Issue's records
- **D7** 2026-12-23 · § ### 🧾 Issue Records (`lib/AAPP/State.pm`, `lib/AAPP/Output.pm`) · R34 · the old Issue Records heading is removed; the section under its new heading replaces it
- **D8** 2026-12-25 · § ## Milestone Release Bundling, Tag Ledgers & Hook Versioning (P-38) · R35 · release bundles the archive ledger's plans

---

## 📦 6. Change Log & Refinement History
* **2026-12-21:** Group started: `feature/ledger-documents` from `develop`.
* **2026-12-21:** Plan locked and frozen into 🔷 Frozen via freeze.
* **2026-11-17:** Group drafted.
* **2026-11-19:** Q2: the two queues join the group as list ledgers; starts after `P-180`.
