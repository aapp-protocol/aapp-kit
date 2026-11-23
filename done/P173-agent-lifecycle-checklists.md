# 🧩 Group Plan P-173: Agent Lifecycle Checklists
* **Created:** 2026-11-19 | **Last Refined:** 2026-11-22
* **Plan ID:** P-173
* **Changelog:** Added: Agent Lifecycle Checklists
* **Commit Mode:** microcommits
* **Changelog Mode:** plan
* **Status:** ✅ Done
* **Base:** `e31d0aac` (develop)
* **Worktree:** .workspace/P173 (feature/agent-lifecycle-checklists)
* **Feature Branch:** feature/agent-lifecycle-checklists
* **Members:** P-152, P-174, P-182
* **Commits:** `765bd743`
<!-- A group plan writes no code. `aapp start <group> [base <branch>]` cuts `feature/<slug>` from the parent
     branch; members are planned with `aapp draft <slug> group P-173` (or `aapp plan join <id> P-173`) and
     start from the feature branch. `aapp done <group>` refuses while a member is open, applies the sections
     below, runs the pre-done gate on the feature branch and merges it into the parent. -->

> **Read this whole plan before starting or resuming any member.** §1 says why the group exists and how its success is measured; §2 holds the decisions every member keeps; `## Architecture & Codemap` is the target architecture. A member's own plan is read against them.

---

## 1. Goal
Give every agent, in any project, the same standard checks at each phase (refine, freeze, start), so a project's rules are re-read at refine and written into the plan, where they survive an agent's growing context at implementation. Templates live in one place, the kit's `templates/`, read in place; a project adds its own rules in `.agents/PROJECT.MD` and shapes rendered plans through the refine hooks; `.plans/scratch/<plan-id>.md` holds per-plan working notes, removed on `done` and `abort`. Agents keep their own notes and setups; nothing here replaces them. **Merge criterion:** every member archived and the pre-done gate green on the feature branch.

## 2. Shared Decisions
- **One template home (P-182):** every template is read from the kit's `templates/`, in subfolders (`documents/`, `checklists/`, `seeds/`), through `AAPP::Paths::template_path($relative)` only. No template is copied into a project; `.agents/` holds what agents follow, never templates. The checklists of this group go in `templates/checklists/`.
- **Standard and custom:** a kit checklist holds the standard checks and ends by pointing to `.agents/PROJECT.MD`, where a project's own rules live (project-owned, never synced). Guides, not gates: the checklist asks the agent to re-read and apply, it does not refuse work.
- **Shaping rendered documents:** a project changes what `aapp draft` renders through `on-refine` with kind `draft` (P-182); no template copy, no new hook event.
- **Per-plan scratchpad (`.plans/scratch/<plan-id>.md`):** Resolved through one accessor in `AAPP::Paths`, gitignored in `.plans/.gitignore`, and deleted by `aapp plan done` and `aapp plan abort`.
- **Single source, no duplication:** Skills (`aapp-digest`, `aapp-review`, `aapp-freeze`, `aapp-start`) point to the canonical checklist rather than duplicating rule prose; `plan-template.md` keeps only the empty `<!-- AAPP-PROTOCOL:START/END -->` markers until `start` injects `execution-invariants.md`.

## 3. Members & Order
P-182 writes plans through P-180's operations (`plan_create`; an `on-refine` handler at draft gets P-180's lease envelope).

1. **P-182** (`P182-template-home-and-draft-hooks.md`): the template home and resolver, no template copies in projects, `aapp draft` through the refine hooks, one refine payload. First: P-152 and P-174 put their templates in its home.
2. **P-152** (`P152-execution-invariants-template-lifecycle.md`): `templates/checklists/execution-invariants.md` (filled in at `start`, emptied at `done`), the `.plans/scratch/<plan-id>.md` accessor and cleanup, and a lean plan template. After P-182; to be refined to the template home before freeze (its `.agents/templates/` seeding and `.new` drift go).
3. **P-174** (`P174-refine-compliance-checklist.md`): `templates/checklists/refine-checklist.md` (refine, design-review and pre-freeze checks, ending at `.agents/PROJECT.MD`) and skill pointers (`aapp-digest`, `aapp-review`, `aapp-freeze`). After P-152; to be refined to the template home before freeze.

## Architecture & Codemap
*Every changed section of `ARCHITECTURE.md` and `.agents/CODEMAP.md`, written out whole in a ```` fence, under the exact heading it has (or will have) in the file. Members do not edit these files; read the sections here as the target architecture. At the group's `done` a section replaces the file's section with the same heading, or is added at the end. `aapp plan commit` records a base line above each fence: `done` refuses a section the file changed meanwhile. Write `No changes.` under a file that keeps its content.*

### ARCHITECTURE.md
<!-- aapp-base: c946f6e32ad7eec849e5697462e18374060ad482ab7e5037cd092cc06244e8a6 -->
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
│       ├── Paths.pm       # Single-pass repository/worktree path resolver, kit locator (kit_dir), template resolver (template_path), scratch file (scratch_path), globs, OS & named locks
│       ├── Git.pm         # The one git runner (fork, pipes, non-blocking stdin), caches & repository paths
│       ├── Git/           # One module per git action: Config, Refs, History, Index, Tree, Worktree, Remote
│       ├── Text.pm        # Decorative-only emoji normalizer, UTF-8 char length, wrap & cut
│       ├── JSON.pm        # Deterministic ordered JSON builder, pretty-printer, envelope & reader
│       ├── Output.pm      # Shared terminal & JSON record renderers
│       ├── State.pm       # Single-pass workspace state model (buffers, plans, claims, ledgers, note store)
│       ├── Doc.pm         # Document model: blocks, fences, selectors, save & move (P-163)
│       ├── Doc/Plan.pm    # The plan kind: head fields, default sections, the protocol block (fill, empty), every plan line format
│       ├── CommitEngine.pm# Unified .plans worktree commit engine (plans_commit)
│       ├── Health.pm      # 8-pair mechanical planning health validator
│       ├── Pickup.pm      # 4-field entry parser, safe path resolver, relative age & dynamic categories
│       ├── Governance.pm  # Pluggable external lifecycle governance protocol (`aapp.governance*`, HITL/strict/lax/autonomous)
│       ├── HookDispatcher.pm # Lifecycle hook & action plugin dispatcher (SHA-256 + watchdog)
│       ├── Attribution.pm # AI identity resolution, trailer decorator & staged note writer
│       ├── Adoption.pm    # Adoption checklist rules catalogue, sync engine & open-task counter
│       ├── GroupDocs.pm   # Group plan ARCHITECTURE.md / CODEMAP.md section stamper & applier
│       ├── Issue.pm       # Issue domain helpers, provider exchange, outbox & fix-worktree engine
│       ├── MiniPlan.pm    # Mini plans of issue fixes and `land now` amendments: worktree, squash, landing
│       ├── Review.pm      # Plan review: RFC in design, signed findings and fixes in development
│       ├── Plan.pm        # Plan lifecycle, worktree (wt_*), squash (sq_*) & integration (ig_*)
│       ├── Rebase.pm      # Named stash set-aside/put-back (refs/aapp/stash/<id>) & rebase onto a parent
│       ├── Sync.pm        # Kit worktree push, pull & sync (core git or the on-sync handler)
│       ├── Hook.pm        # Lifecycle events catalog, hook registry & plugin audit, hook-test, hook-hash
│       ├── Pause.pm       # Emergency brake: snapshot, work set aside through Rebase, status & resume
│       ├── TestRepo.pm    # Single prepared mock repository builder (setup_shared_repo, pools L, S, C, G, I, D)
│       ├── Tests.pm       # Test engine (`aapp test`): shared repo (`setup_shared_repo`), log-event slicing, fixture copies, watchdog, parallel workers, recap
│       ├── Hooks/         # Hook implementation modules (PreCommit, CommitMsg, PostCommit, PostRewrite, WriteGuard, PreCommitDevelop)
│       └── Runner/        # Universal CLI command hierarchy (single-parameter dispatch; top-level verbs & nouns Plan/, Issue/, Pickup/, Review/, Pause/)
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

<!-- aapp-base: 229a650ece106e038bdf4a0dd7de66f2b5eaf1f7065217389429ecab34c65cdd -->
````markdown
#### Three-Tier Document Governance & Delimited Template Sync (P-25)
Templates, managed documents and seeds are kept apart (P-182):

- **Templates (read in place, never copied):** the documents and checklists the kit renders again and again (`templates/documents/plan-template.md`, `group-template.md`, `rfc-template.md`; `templates/checklists/*.md`) are read from the installed kit through `AAPP::Paths::template_path`. No project holds a copy, so nothing drifts; `aapp install` replaces them on every upgrade, so they are never edited. A project customizes through `.agents/PROJECT.MD` (its own rules) and `on-refine` with kind `draft` (the shape of new plans).
- **Tier 2 (Managed Documents):** core protocol blocks synchronized strictly within HTML delimiters (`<!-- AAPP-PROTOCOL:START -->` ... `<!-- AAPP-PROTOCOL:END -->`) in `.agents/AGENTS.md`, `.plans/pickup.md` and `.plans/release/release_checklist.md`, from `templates/seeds/`, on every `aapp init`, preserving surrounding custom rules, user ideas and release steps.
- **Tier 3 (Pure Project Domain Data):** live ledgers and project ownership docs (`.plans/ISSUES.md`, `.plans/issues_road_map.md`, `.plans/plans_road_map.md`, `.agents/CODEMAP.md`, `.agents/PROJECT.MD`, `ARCHITECTURE.md`) are seeded once from `templates/seeds/` on initial install and never overwritten.
````

<!-- aapp-base: 269b5557d30e8282bf01b934d3b2c698ef8473cc31e994dd6141d629ad9dca84 -->
````markdown
#### Kit Release Lifecycle Hook & Version Synchronizer (P-59)
The AAPP Kit dogfoods its lifecycle hook engine by implementing `scripts/kit-on-release.sh` as an `on-release` action delegate. During `aapp release`, it extracts `AAPP_RAW_VERSION` via Dual Delivery (env + STDIN JSON) and atomically synchronizes the `AAPP_VERSION="<version>"` line below `__DATA__` in the `aapp` entry and advances `<!-- AAPP-PROTOCOL:START v<version> -->` delimiter blocks across every template under `templates/`, subfolders included.
````

<!-- aapp-base: new -->
````markdown
## Agent Lifecycle Checklists: Templates, Invariants & the Scratch File (P-173)
Every agent, in any project, gets the same standard checks at each phase, so a project's rules are re-read at refine and written into the plan, where they outlast an agent's context. Guides, not gates: the kit writes the checklists, it never checks that they were worked through.

- **One template home (P-182):** the kit's `templates/`, in `documents/`, `checklists/` and `seeds/`, read through `AAPP::Paths::template_path($relative)` only (`$AAPP_TEMPLATES` in tests, else the installed kit).
- **`aapp draft` through the refine hooks (P-182):** a draft commits through `edit_commit` with kind `draft`, so `pre-refine`, `on-refine` (which may shape the new plan inside the draft's commit) and `post-refine` see it; there is no `post-draft`. Every refine event carries one payload: `plan_id`, `kind`, `args`, `files`, `r_num`, `why` (and `commit` after it lands); `r_num` and `why` name the R-line a strict-mode join wrote into its group's ledger (P-130), from `draft … group` and `plan join` alike.
- **The scratch file (P-152, P-174):** `.plans/scratch/<plan-id>.md`, local and git-ignored, one file in two phases. From `draft` until `start` it holds the refine checklist (`templates/checklists/refine-checklist.md`), written once (at `draft`, at `offline sync`, or by `aapp plan commit` when missing) and never rewritten: a helper read through at each refinement, review and freeze, with room for the agent's dated notes, leads to re-check; the checklist's first check is the project's `.agents/PROJECT.MD`. At `start` it becomes the execution skeleton (`templates/checklists/execution-scratch.md`: Handoff State, Micro-Tasks, Findings & Edge Cases), an optional helper for resuming and for subagents. A group plan writes no skeleton: it keeps the refine checklist until its `done`. `done` and `abort` remove it; it is never cited in a plan, a commit or the changelog.
- **Execution invariants just in time (P-152):** the plan template's protocol block is empty. `start` fills it from `templates/checklists/execution-invariants.md` through `AAPP::Doc::Plan::protocol_fill`: exactly one marker pair in the plan and in the template, only the template's inner lines injected, headed by a version line from the template's start marker, the plan's markers kept. A restart of a plan already ⚡ keeps a filled block and its scratch file, and fills or writes only what is missing. `done` and `abort` empty it (`protocol_empty`) before archiving; a group or mini plan takes no block. The invariants end by pointing to `.agents/PROJECT.MD`.
````

### .agents/CODEMAP.md
<!-- aapp-base: 110b95370a7020a5dcf06b6332bc4a9f2173e5e519628693b87a8ba6f7b0d9df -->
````markdown
### 🧱 Core State, Config, Paths, Text & JSON (`lib/AAPP/`)
* **`lib/AAPP/Constants.pm`:** Every default the modules use (widths, limits, waits, retries, remote, branches, modes, kit and state folder names, JSON format version) and the declared return numbers with their exit codes; no module hard-codes a default.
* **`lib/AAPP/Util.pm`:** Central reused helpers, one implementation each: `plan_number`, `plan_sort` (plans by number, not as text).
* **`lib/AAPP/Logger.pm` & `lib/AAPP/Runner.pm`:** The one agent output line (`print_msg`, `[ TAG ] text`), structured event emitter (`log_event($command, $event, \%data)`), and optional log file (`aapp.logFile`, UTF-8, no emoji); the CLI entry with signal handling, crash reporting, universal single-parameter layered dispatch (`run`), and exit codes from return numbers.
* **`lib/AAPP/Config.pm`:** Multi-level INI (`main.conf`, `System > User > Repo` inverted precedence with upper-level allowlist) over `AAPP::Git::Config`'s one `git config --list -z`, plus Plan Status Registry (`aapp.planState.*`, matching by canonical name after `AAPP::Text` emoji stripping). No module runs `git config --get`: git's own layer (`git_get`, `git_get_all`), writes that keep the cache current (`set`, `add`, `unset`), the remotes (`remotes`, `remote_url` with `insteadOf`), and `override` for a test's settings in memory (P-155).
* **`lib/AAPP/Paths.pm`:** Single-pass repository and worktree path resolver (through `AAPP::Git::repo_paths`; it starts no git of its own), the one kit locator (`kit_dir`, OS-aware; the installed kit as its real path), the one template resolver (`template_path`) and the scratch file's path (`scratch_path`) (§6), the kit worktree a path lies in (`kit_worktree`, from `%KIT_WORKTREES`), glob matcher (`glob_to_regex`, `match_pattern_list`), platform detector (`aapp_os`), named lock engine (`lock_acquire`, `lock_release`, `lock_held`, `holder_alive`), and the kit's one lock wait and lease age (`lock_wait` from `aapp.lockWait`, `lock_max_age`). Paths derived without git (P-155): `git_dir_of` (a worktree's `.git` entry), `buffer_path`, `exclude_path`, `current_branch` and `branch_of` (the `HEAD` file).
* **`lib/AAPP/Git.pm` & `lib/AAPP/Git/*.pm`:** The only code that starts git (P-160). `AAPP::Git`: the runner `run_git` (fork, pipes, stdin written without blocking), the caches, `last_error`, the repository paths (`toplevel`, `git_dir`, `common_dir`, `git_path`), `init_repo`. One module per action: `Config` (the one list, `config_get` with `fresh`, set/unset), `Refs` (revs, branches, `refs_present`, tags), `History` (log, trailers, `show_many`, `missing_commits`, notes), `Index` (`status` records, staged/changed paths, `is_ignored`, `commit`), `Tree` (stash by id, merge, squash, rebase, reset), `Worktree` (work worktrees apart from kit mounts: `mount_orphan`, `worktree_remove` refuses a mount), `Remote` (fetch, pull, push, clone). Every sub returns `($rc, $value)`, `$value` always defined, and dies outside list context. Contract `lib/docs/core/git.md`, tests `t/core/git/*.t`.
* **`lib/AAPP/Text.pm`:** Decorative-only emoji normalizer (`strip_leading_emoji`), UTF-8 character counter (`char_len`), line wrapper (`out_wrap`), truncator (`out_cut`), and pickup line splitter (`pickup_entry_split`).
* **`lib/AAPP/JSON.pm`:** Zero-dependency ordered JSON builder (`json_obj`, `json_list`, `json_str`, `json_strn`, `json_num`, `json_numn`, `json_bool`), 2-space pretty-printer, envelope/notices/error document builders (`docs/reference/08-output-json.md`), and JSON reader for hook/plugin payloads, `.claude/settings.json`, and pause snapshots.
* **`lib/AAPP/Output.pm`:** Shared terminal and JSON record renderers (`issue_render_terminal`, `issue_render_json`, `out_width`).
* **`lib/AAPP/Doc.pm`:** A document as items over lines (`doc_read`, `from_text`); the forms `insert`, `replace`, `remove`, `append`; `move` (rename only: a move across file systems is refused); `save` writes in place (the inode kept), dies for a plan file this process holds no lease on (`is_plan_file`, `is_plan_rel`, `plans_rel`) and, for a file under `plans_root()`, records its hash under `.plans/pickup/doc-hashes/`; `write_check_report` names plans written outside the module (`examples/hooks/doc-write-check.sample`). Contract `lib/docs/core/doc.md`.
* **`lib/AAPP/LockBroker.pm`:** The lock broker (P-180), core Perl only: one lock list per domain, one line per file keyed on its identity (`identity`, `render`, `parse`, `find`), changed under a `mkdir` guard (`with_list`); `lock` (re-entrant, waits in growing steps, takes a stale line over through the caller's recovery: `is_stale`, `alive`, `start_time`), `check`, `stamp`, `status`, `line_of`, `refresh`, `release`. Contract `lib/docs/core/lock_broker.md`.
* **`lib/AAPP/Doc/Plan.pm`:** The plan kind over `AAPP::Doc` (`plan_read`): the kind from the title (plan, group plan, issue fix, amendment), head-block fields by definition (`field`, `set_field`), the protocol block's only writers (`protocol_fill`, `protocol_empty`) and its reader (`protocol_filled`) (§6), headings and sub-blocks by name (`section`, `sub_block`, `add_section`, `remove_section`, `sub_append`), the custom block last, `order_check`, `change_log_add`, and one renderer and parser per plan line kind (target, request, decision, deviation, finding, fix, blocked-on, owner record, commits). Contract `lib/docs/core/doc_plan.md`.
* **`lib/AAPP/State.pm`:** Single-pass workspace state loader reading `aapp_active_plan`, held plans across worktrees, `.plans/current/*.md` blueprints (headers, Status slugs, §3 required tests, §4 Target Files / Required Test Files / Out of Bounds, with `oob_covered` naming the Target Files an Out of Bounds entry covers, as the write guard matches), cross-plan/cross-ledger file claims (`claims_for_path`), and the issue/archive/roadmap/offline ledgers (`ISSUES.md`, `done/000-issues-archive.md`, `issues_road_map.md`, `.offline/`) plus the external issue text store (`~/.local/state/aapp/<key>/issues-data.md`); plan text is read through `AAPP::Doc::Plan`. Branch policy over `AAPP::Git::Refs` and `AAPP::Git::Worktree`: `branch_ref` (local, else a remote's) and `dev_branch`.
* **`lib/AAPP/CommitEngine.pm`:** Authoritative `.plans` worktree commit engine (`plans_commit`), enforcing explicit pathspecs, lock retry, and attribution decoration; it checks the plan files' leases first (`AAPP::Plan::commit_leases`) and releases the committed files' leases after.
* **`lib/AAPP/Rebase.pm`:** The one place that sets work aside and rebases a worktree, through `AAPP::Git::Tree` (`set_aside`, `put_back`, `rebase_onto`, `in_progress`): work set aside as stash `aapp-rebase-<id>-<UTC stamp>` under the named lock `stash`, pinned by `refs/aapp/stash/<id>` and put back by its commit id; a conflicting put-back keeps the markers and adds `refs/aapp/applied/<id>`; a rebase that stops is aborted. Knows nothing of plans or issues.
* **`lib/AAPP/Sync.pm`:** Kit worktree transport for `push`, `pull` and `sync`: remote, worktrees and strategy (`aapp.remote`, `aapp.syncWorktrees`, `aapp.syncStrategy`, `aapp.pullStrategy`), the `pre-sync` gate, core git or the `on-sync` handler, the notes refs through `AAPP::Runner::Note`, the `sync.sync` event and `post-sync`.
* **`lib/AAPP/Hook.pm`:** The lifecycle events catalog (one list), the hooks registry and `aapp.hook.*` audit with each handler's SHA state, the kit's and the project's plugins (`lib/plugins.tsv`), `hook-test` and `hook-hash`.
* **`lib/AAPP/Pause.pm`:** The emergency brake: the in-flight guard, each worktree's work set aside through `AAPP::Rebase` (`pause-<branch>`), the snapshot `<git-common-dir>/aapp_paused` through `AAPP::JSON`, `.plans/PAUSED.md`, `status`, and `resume` with drift, put-back and planning health.
* **`lib/AAPP/MiniPlan.pm`:** Mini plans (issue fixes, `land now` amendments): names per kind and key (`fix-<n>`, `amend-<owner>-R<n>`), one matcher (`is_mini`), worktree, one-commit landing under the integration lock; several open at once.
* **`lib/AAPP/Health.pm`:** 8-pair mechanical integrity engine (`Pairs 1–8`, `check_fix_cells`, `check_issues_table_shape`, `check_ledger_issues`, `check_pickup_entries`).
* **`lib/AAPP/Pickup.pm`:** 4-field line parser, relative age calculator, path traversal guard (`.plans/pickup/`), and dynamic category scanner (`sort/<category>/`).
* **`lib/AAPP/Governance.pm`:** Pluggable external lifecycle governance protocol (`check_gate`, `aapp.governance` modes `hitl | strict | lax | autonomous`, `aapp.governanceHandler` JSON over stdio).
* **`lib/AAPP/TestRepo.pm`:** Single prepared repository builder (`AAPP::TestRepo`): provisions `$sandbox/repo`, `$sandbox/origin.git`, `$sandbox/comp-non-aapp`, `$sandbox/comp-aapp`, 7 disjoint source pools (L, S, C, G, I, D, K) and Shared Docs, mock files `src/l01.py`..`src/d16.py` and `src/k01.py`..`src/k12.py`, pre-seeded plans (`P-1`..`P-35`, `P-1L`, `P-2L`, `P-290`, `P-50`..`P-62`), and issues (`#1`..`#8`, `aapp.issueId = 9`) per the single-repo schema (`D8`).
* **`lib/AAPP/Tests.pm`:** The test engine (`AAPP::Tests`): runs `t/core/*.t` and `t/verb/*.t` in contract order (`load_tests`, `select_tests`, `run_tests`, `run_file` for `prove`), one sandboxed kit and one shared pre-seeded repository per run (`make_sandbox`, delegating repository provisioning to `AAPP::TestRepo::setup_shared_repo`), `.git/aapp.log` byte-offset event slicing (`event_or_die`, `no_event_or_die`, `log_match_or_die`), 6-pointer fixture copies (`copy_fixture`), `hookless` / `commit_with_hooks` / `perl_call`, plan fixtures through `AAPP::Doc::Plan` (`plan_fixture`, `plan_write`, `plan_hand_edit`, `plan_change`, `plan_set`, `plan_value`, `plan_entries`), process-group watchdog (`run_isolated`, `stop_live`), and assertion helpers (`run_cmd`, `run_aapp`, `ok_cmd`, `fail_cmd`, `eq_or_die`, `match_or_die`, `true_or_die`, `file_exists_or_die`, `skip`, `lib_call`, `in_dir`, `init_repo`, `init_project`, `kit_command`). A library call (`perl_call` other than `verb_call`) releases the plan leases it took when it returns; the fixture helpers write plan files through `AAPP::Plan`'s operations and release at once, `plan_hand_edit` writes bytes unlocked, and `copy_fixture` leaves `aapp-locker/` behind.
* **`lib/AAPP/Adoption.pm`:** Repository adoption rules catalogue, checklist sync engine (`sync_adoption_checklist`), and open-task counter (`adoption_open_count`) for `.plans/adoption.md`.
* **`lib/AAPP/GroupDocs.pm`:** Group plan `## Architecture & Codemap` section stamper (`group_docs_stamp`) and applier (`group_docs_apply`).
* **`lib/AAPP/HookDispatcher.pm` & `lib/AAPP/Attribution.pm`:** Lifecycle hook and action plugin dispatcher (`Digest::SHA` verification of `.agents/skills/aapp-hooks/registry.tsv`, process-group watchdog timeout, `AAPP_PLUGIN_LIST` / `AAPP_PLUGIN_DO` handling, the verb's plan locks lent to a hook: `locks` in the payload, `AAPP_LOCK_LEASES`, the capped timeout) and AI attribution identity/trailer/note layer.

````

<!-- aapp-base: new -->
````markdown
## 6. Templates, Checklists & the Scratch File (P-173)
* **`templates/documents/`, `templates/checklists/`, `templates/seeds/`:** the template home: plan, group and RFC templates; the refine checklist, the execution invariants and the execution skeleton; the starters `aapp init` copies once (ledgers, `PROJECT.MD`, `CODEMAP.md`, `ARCHITECTURE.md`, `CHANGELOG.md`, `adoption.md`) and the managed documents (`AGENTS.md`, `pickup.md`, `release_checklist.md`). Hook engines, `skills/` and `claude/` stay at the top of `templates/`.
* **`AAPP::Paths::template_path($relative)`:** the one template resolver: `$AAPP_TEMPLATES`, else the installed kit's `templates/`; a missing template refuses naming the path and `aapp install`.
* **`AAPP::Paths::scratch_path($plan_id)`:** the scratch file's path, `.plans/scratch/<plan-id>.md`, for every caller (draft, plan commit, start, done, abort).
* **`AAPP::Doc::Plan::protocol_fill($template_text)` / `protocol_empty()`:** the only writers between a plan's protocol markers: one marker pair or a refusal naming the fault; the template's inner lines with their version line. `protocol_filled()` says whether the one marker pair holds lines (a restart keeps a filled block).
* **`AAPP::Runner::Plan::Draft`:** commits through `AAPP::Plan::edit_commit` (kind `draft`, `args` as given, `files` as committed, `r_num`/`why` of a strict-mode join) and writes the refine checklist into the scratch file.
* **`AAPP::Runner::Plan::Commit`:** the sections a plan commit changed (one function, shared with `locked_change`); after a refine round on a plan not yet started, the refine checklist rewritten into the scratch file.
* **`AAPP::Plan::edit_event`:** the refine payload, one shape for every kind: `plan_id`, `kind`, `args`, `files`, `r_num`, `why`, and `commit` for `post-refine`.
* **`AAPP::Runner::Plan::Start`, `Done`, `Abort`:** `start` fills the invariants and writes the execution skeleton into the scratch file; `done` empties the protocol block and removes the scratch file; `abort` removes it.
````

---

## 💥 4. Blast Radius & System Boundaries

### 📂 Target Files (Modifications & Additions)
- [ ] `ARCHITECTURE.md` -> Sections from `## Architecture & Codemap`, applied at the group's `done`.
- [ ] `.agents/CODEMAP.md` -> Sections from `## Architecture & Codemap`, applied after the merge.

### 🛑 Out of Bounds (Do Not Touch)

---

## ❓ 5. Open Questions (Optional / Gate)
*(None — design is fully specified)*

---

## 📋 Amendments Ledger

### Scope Requests
- **R1** 2026-11-22 · P-182 · `aapp` · is_kit checks templates/AGENTS.md, moved to templates/seeds/AGENTS.md: a clone's ./aapp no longer finds its own kit — closed · landed `9b7eab13`
- **R2** 2026-11-22 · P-182 · `templates/skills/aapp-digest/SKILL.md` · names templates/plan-template.md, moved to templates/documents/plan-template.md · for P-174 — closed · landed `9b7eab13`
- **R3** 2026-11-22 · P-182 · `lib/AAPP/Constants.pm` · DEFAULT_TEMPLATE_SYNC is left unused when aapp.templateSync leaves (clean break) — closed · landed `9b7eab13`
- **R4** 2026-11-22 · P-152 · `lib/AAPP/Runner/Plan/FreezeStart.pm` · P-152: freeze-start dispatches through its own runner; it calls Start::activate (fill, skeleton, rollback) instead of start_in_worktree/in_place — closed · landed `82ec6c37`
- **R5** 2026-11-22 · P-152 · `t/core/write-guard.t` · P-152: test_freeze_start_grants_at_once hand-builds P-30 without protocol markers; freeze-start now refuses it; the fixture gains the marker pair — closed · landed `82ec6c37`
- **R6** 2026-11-22 · P-152 · `templates/skills/aapp-start/SKILL.md` · P-152: start on a plan already ⚡ In Development changes nothing in the plan; the skill tells the agent to continue development — closed · withdrawn: the skill's resume text goes to an issue with the restart behaviour
- **R7** 2026-11-22 · P-174 · § ## Architecture & Codemap · P-174: group plans keep the refine checklist until done; the protocol lines follow P-152 as landed (restart keeps a filled block, abort empties it); CODEMAP lists protocol_filled — closed · withdrawn: the lock needs each changed section by its heading; split into three requests
- **R8** 2026-11-22 · P-174 · § Agent Lifecycle Checklists: Templates, Invariants & the Scratch File (P-173) · P-174: group checklist kept; protocol lines as P-152 landed; protocol_filled listed — applied
- **R9** 2026-11-22 · P-174 · § 🧱 Core State, Config, Paths, Text & JSON (`lib/AAPP/`) · P-174: group checklist kept; protocol lines as P-152 landed; protocol_filled listed — applied
- **R10** 2026-11-22 · P-174 · § 6. Templates, Checklists & the Scratch File (P-173) · P-174: group checklist kept; protocol lines as P-152 landed; protocol_filled listed — applied
- **R11** 2026-11-22 · P-174 · `lib/AAPP/Runner/Offline.pm` · P-174: offline sync writes the refine checklist for a published draft under its real id (an offline draft's id is temporary) — closed · landed `0e259d91`
- **R12** 2026-11-22 · P-174 · `t/verb/offline.t` · P-174: offline sync's test that a published draft gets its refine checklist — closed · landed `0e259d91`
- **R13** 2026-11-22 · P-174 · `lib/docs/verbs/offline.md` · P-174: offline sync's behaviour and test lines for the refine checklist — closed · landed `0e259d91`
- **R14** 2026-11-22 · P-174 · § Agent Lifecycle Checklists: Templates, Invariants & the Scratch File (P-173) · P-174 DEV-2: the scratch file's refine checklist is written once, never rewritten; notes dated, wiped at start — applied

### Decisions
- **D1** 2026-11-22 · § Agent Lifecycle Checklists: Templates, Invariants & the Scratch File (P-173) · R8 · group checklist kept; protocol block as P-152 landed
- **D2** 2026-11-22 · § 🧱 Core State, Config, Paths, Text & JSON (`lib/AAPP/`) · R9 · Doc/Plan.pm lists protocol_filled
- **D3** 2026-11-22 · § 6. Templates, Checklists & the Scratch File (P-173) · R10 · protocol_filled entry; no idempotency claim
- **D4** 2026-11-22 · § Agent Lifecycle Checklists: Templates, Invariants & the Scratch File (P-173) · R14 · refine checklist written once, never rewritten
- **D5** 2026-11-23 · § 🧱 Core State, Config, Paths, Text & JSON (`lib/AAPP/`) · P-188 added oob_covered to the State.pm entry on develop

---

## 📦 6. Change Log & Refinement History
* **2026-11-23:** Plan implementation completed and archived to done/.
* **2026-11-22:** Group started: `feature/agent-lifecycle-checklists` from `develop`.
* **2026-11-22:** Plan locked and frozen into 🔷 Frozen via freeze.
* **2026-11-19:** Group drafted.
* **2026-11-22:** `## Architecture & Codemap` written: the template tiers and the release hook (replaced), the agent lifecycle checklists (new section), CODEMAP §6 (new); §3: the group starts after P-180, and the sections P-180 rewrites are added after it lands.
* **2026-11-22:** `## Architecture & Codemap`: `ARCHITECTURE.md` §3 (the tree with the template home) and CODEMAP's core section (`template_path`, `scratch_path`; `protocol_fill`, `protocol_empty`) as P-180 left them.
* **2026-11-22:** The release checklist is a managed document in `templates/seeds/` (P-182 Q3): the tree, tier 2 and CODEMAP §6.
