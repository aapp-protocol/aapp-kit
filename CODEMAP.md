# 🗺️ Code Map & Interface Registry: Agent Planning Kit (AAPP)

> **Rule for All Agents:** Before creating a new file, script, function, or wrapper, you MUST scan this map. If a module exists that covers the concern, you must extend or import it. Maintain single sources of truth for path resolution, state transitions, and configuration.
>
> **The Callable Contract Standard:** For each component, record the callable contract: invocation forms (arguments, stdin), outputs (stdout, stderr), exit codes, environment variables read, and files touched. An agent must be able to call or test it without reading the source.

---

## 🏗️ 1. Core Executables & CLI Switchboard

### 🚀 Primary Dispatcher (`aapp`)
* **Purpose:** Single source of truth for Perl 5.26+ CLI entrypoint, base resolution, and command routing.
* **Key Functions:**
  * `find_kit()` -> The kit to run: the folder `aapp` was started from (`local`), else the installed kit as its real path (`installed`; a link `aapp develop` made names the clone), else the folder of its real path.
  * `known_topic($base, $cmd)`, `runner_module($base, $cmd)`, `run_plugin($cmd, @args)` -> `<verb> help` answered by `aapp help`; a command with its `lib/AAPP/Runner/<Name>.pm`; else an action plugin in `.agents/skills/<cmd>/` (samples refused), else the catalog.
  * `kit_version()` -> The `AAPP_VERSION="…"` line below `__DATA__`, the line the release hook stamps; `AAPP::Runner::Version` prints it.
* **Responsibilities:** Resolves runtime environment (`AAPP_RUNTIME=installed|local`, `AAPP_BASE`), enforces plugin re-entrancy guards (`AAPP_PLUGIN_STEP`), asserts front-door Git repository membership via `AAPP::Git`, maps the short forms through `AAPP::Runner::Plan::short_form`, and dispatches verbs in-process to `AAPP::Runner`.
* **Anti-Wrapper Warning:** Never write wrapper shell scripts around `aapp` commands; invoke `aapp` directly.

---
## ⚙️ 2. Operational Modules & Command Libraries (`lib/`)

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
* **`lib/AAPP/Doc.pm`:** A document as items over lines (`doc_read`, `from_text`); the forms `insert`, `replace`, `remove`, `append`; `move` (rename only: a move across file systems is refused); `save` writes in place (the inode kept), dies for a plan file this process holds no lease on (`is_plan_file`, `is_plan_rel`, `plans_rel`) and, for a file under `plans_root()`, records its hash under `.plans/pickup/doc-hashes/`; `write_check_report` names plans written outside the module (`examples/hooks/doc-write-check.sample`), the warned hash kept apart (`<store>.warned`) so the recorded hash means the last kit write or plans commit (`record_text`). Contract `lib/docs/core/doc.md`.
* **`lib/AAPP/LockBroker.pm`:** The lock broker (P-180), core Perl only: one lock list per domain, one line per file keyed on its identity (`identity`, `render`, `parse`, `find`), changed under a `mkdir` guard (`with_list`); `lock` (re-entrant, waits in growing steps, takes a stale line over through the caller's recovery: `is_stale`, `alive`, `start_time`; records the start hash), `check` (size, mtime and content hash), `stamp` (the last-write hash), `file_hash`, `status`, `line_of`, `refresh`, `release`. Contract `lib/docs/core/lock_broker.md`.
* **`lib/AAPP/Doc/Plan.pm`:** The plan kind over `AAPP::Doc` (`plan_read`): the kind from the title (plan, group plan, issue fix, amendment), head-block fields by definition (`field`, `set_field`), the protocol block's only writers (`protocol_fill`, `protocol_empty`) and its reader (`protocol_filled`) (§6), headings and sub-blocks by name (`section`, `sub_block`, `add_section`, `remove_section`, `sub_append`), the custom block last, `order_check`, `change_log_add`, and one renderer and parser per plan line kind (target, request, decision, deviation, finding, fix, blocked-on, owner record, commits). Contract `lib/docs/core/doc_plan.md`.
* **`lib/AAPP/State.pm`:** Single-pass workspace state loader reading `aapp_active_plan`, held plans across worktrees, `.plans/current/*.md` blueprints (headers, Status slugs, §3 required tests, §4 Target Files / Required Test Files / Out of Bounds, with `oob_covered` naming the Target Files an Out of Bounds entry covers, as the write guard matches), cross-plan/cross-ledger file claims (`claims_for_path`), and the issue/archive/roadmap/offline ledgers (`ISSUES.md`, `done/000-issues-archive.md`, `issues_road_map.md`, `.offline/`) plus the external issue text store (`~/.local/state/aapp/<key>/issues-data.md`); plan text is read through `AAPP::Doc::Plan`. Branch policy over `AAPP::Git::Refs` and `AAPP::Git::Worktree`: `branch_ref` (local, else a remote's) and `dev_branch`.
* **`lib/AAPP/CommitEngine.pm`:** Authoritative `.plans` worktree commit engine (`plans_commit`), enforcing explicit pathspecs, lock retry, and attribution decoration; the plan files pass the gate first (`AAPP::Plan::commit_leases`; `{ approved => 1 }` from `aapp plan commit` and `amend … decision` lets checked hand edits through), and after the commit their recorded hashes follow the committed text and their leases are released.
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

### 🎯 Plan Lifecycle & Integration Engine (`lib/AAPP/Plan.pm`, `lib/AAPP/Runner/Plan.pm`, `lib/AAPP/Runner/Plan/*.pm`)
* **Purpose:** Implements `aapp plan` and all its subcommands (`draft`, `tdd`, `freeze`, `start`, `freeze-start`, `done`, `active`, `status`, `commit`, `rename`, `block`, `unblock`, `closes`, `join`, `leave`, `amend`, `abort`, `conflict-check`, `conflict-free`) over `AAPP::State`, `AAPP::CommitEngine`, and `AAPP::GroupDocs`; `AAPP::Plan`'s writers (`write_plan_field`, `set_status`, `set_member`, `target_line_add`, `request_set_state`) edit plans through `AAPP::Doc::Plan`.
* **Plan file writes (P-180):** the lease table (`%LEASES`, `lease`, `lease_of`, `lease_held`, `lease_check`, `lease_stamp`, `lease_release`, `lease_recover`, `leases_end` at exit) and the five operations that alone write a plan file: `plan_edit`, `plan_create`, `plan_move`, `plan_remove`, `plan_rollback` (with `rollback_files`, `undo_new`); `commit_leases` for `plans_commit`, the gate (P-207: content unchanged since the last write; unless `approved`, `started_clean`: the start hash is the committed version's at the file's origin); `refuse_uncommitted`, the early refusal of a plan holding edits that did not come through the kit; the hook envelope (`lease_records`, `lease_records_json`, `lease_records_parse`, `leases_lend`, `leases_back`, `adopt_lent`, `lent_alive`).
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
## 🚦 4. Interface Contracts & Architectural Invariants

1. **Path Resolution:** Always resolve repository root via `git rev-parse --show-toplevel` or git common directory. Do NOT use fragile relative assumptions like `../../`.
2. **Never Edit Generated Artifacts Directly:** Never edit `.githooks/*` directly; edit `templates/` and run `aapp init` to synchronize.
3. **Two-Lane Boundary:** Never file a raw bug as a plan or a raw feature request in `issues_road_map.md`. A bug fix too large for a direct patch is promoted to a plan with `aapp draft <slug> issue <num>`.
4. **Relocation Invariant:** Active `ISSUES.md` holds ONLY unresolved items (`🟠 Incubated`, `🔵 Planned`, `🟠 In Progress`). Resolved issues belong exclusively in `.plans/done/000-issues-archive.md`.

---

## 🔌 5. Canonical Extension Points & Action Plugins Registry

To prevent naming drift across development, blueprint authoring, and runtime tooling, standard plugin extension points are cataloged here. The runtime switchboard and `aapp plugins` inspect these standard names directly:

| Plugin Name | Namespace / Role | Invocation Trigger | Input / Output Contract | Shipped Sample Source | Installed Target |
| :--- | :--- | :--- | :--- | :--- | :--- |
| **`aapp-issue-tracker`** | Issues | `AAPP::Issue::issue_provider` | Payload Standard: `issue.log`, `issue.refine`, `issue.fix`, `issue.fix-abort`, `issue.abort`, `issue.close`, `issue.list`, `issue.next-blocker`; reference `docs/reference/07-issue-protocol.md` | `examples/plugins/aapp-issue-tracker/run.sample` | `.agents/skills/aapp-issue-tracker/run` |
| **`aapp-issue-note-filter`** *(P-80)* | Issues | The note hand-over of `issue fix` and `issue list note <num>` (`AAPP::Issue::filter_note`) | Payload Standard: `issue.note-show` → `{"status": "ok", "note": "<text to show>"}`; a failure withholds the note; the stored note is untouched | `examples/plugins/aapp-issue-note-filter/run.sample` | `.agents/skills/aapp-issue-note-filter/run` |
| **`aapp-issue-branch`** *(P-83)* | Issues | `AAPP::Issue::issue_ask_branch` at `issue fix` and a direct `issue close`, for a row that names no branch | Payload Standard: `issue.branch` (the issue and its `files`) → `{"status": "ok", "branch": "<name>"}`; `declined` is the development branch; a failure refuses the fix | `examples/plugins/aapp-issue-branch/run.sample` | `.agents/skills/aapp-issue-branch/run` |
| **`aapp-review`** *(planned, P-15)* | Code Quality | `/aapp-review` / CLI dispatch | Review Packet JSON on `stdin` → Markdown findings on `stdout` | — (not shipped yet) | `.agents/skills/aapp-review/run` |
| **`kit-on-release`** *(P-59)* | Kit Lifecycle | `on-release` hook (`scripts/kit-on-release.sh`) | Triggered during `aapp release` -> synchronizes `templates/` delimiters with `.agents/AGENTS.md` and verifies test suite | In-repo script | `scripts/kit-on-release.sh` |
| **`hello-tool`** | Showcase / Demo | `aapp hello-tool` | CLI arguments → stdout greeting | `examples/plugins/hello-tool/run.sample` | `.agents/skills/hello-tool/run` |
### 📨 Plugin Payload Standard (P-32, P-77)
The issue plugins the kit calls (`aapp-issue-tracker`, `aapp-issue-note-filter`) speak one exchange; `aapp-planid` keeps its present contract (`plan.allocate` → `{"id": "P-<int>"}` or a bare number) until plans get their own chapter. Built by `AAPP::HookDispatcher::build_event_envelope`, sent by `plugin_step` / `run_action_plugin`, answers read by `AAPP::JSON::json_field`. The full reference, kept equal to the code by a test, is `docs/reference/06-plugin-protocol.md` and `docs/reference/07-issue-protocol.md`.

**The kit asks: JSON envelope on stdin**
```json
{
  "version": "1.0",
  "event": "issue.log",
  "timestamp": "2026-10-12T09:14:03Z",
  "actor": "lorand",
  "repository": {
    "root": "/path/to/project",
    "branch": "develop",
    "remote": { "name": "origin", "url": "git@github.com:acme/app.git" }
  },
  "data": { "severity": "High", "type": "CORE", "date": "2026-10-12", "location": "lib/auth.sh",
            "symptom": "login fails on Safari", "branch": "develop", "status": "Incubated", "link": "", "description": "seen by QA on Safari 17" },
  "extra": {}
}
```
* **`event`:** the step. `data` carries the whole subject; `issue.log` has no `id`, every later issue step has one.
* **`repository.remote`:** `aapp.remote` (default `origin`) via `git remote get-url`; credentials stripped; `null` without a remote. The envelope carries no secret; credentials are the plugin's responsibility.
* **`extra`:** reserved for arbitrary data, `{}` by default; the kit never interprets it.
* **env:** `AAPP_ACTION`, `AAPP_REPO_ROOT`, the step's ids, and the two answer files `AAPP_PLUGIN_LIST` and `AAPP_PLUGIN_DO`.

**The plugin answers: one flat JSON object on stdout; the exit code decides**
```json
{ "status": "ok", "message": "Created PROJ-101 on the tracker", "handled": "description, notes", "id": "PROJ-101", "tracker": "jira" }
```
* **`status`:** `ok`, `declined` (the kit does everything) or `failed`. **`message`:** one sentence shown to the user.
* **`handled`:** what the plugin took care of; whatever it does not name, the kit does.
* **`id`:** required on `ok` for `issue.log`: the plugin's own key or number becomes the id. `tracker` and `url` are informational and never interpreted.
* **`AAPP_PLUGIN_LIST`:** one flat object per line in the shape of `data` (the issues of `issue.list`).
* **`AAPP_PLUGIN_DO`:** aapp commands as a person types them, one per line, run after the step from the whitelist `lib/plugin_do.tsv`; a refused line is reported and the rest still run.
* A plugin running a writing `aapp` verb during a step is refused and pointed to `do`; reading verbs work. An answer echoing a newer `version` is refused. Plain-text output is rejected.
* Plugin **absence** means the kit does everything. A failing plugin: each step defines the outcome (`issue.log` and `issue.next-blocker` refuse; the others fall back to the kit with a warning).

### 📋 Extension Point Rules
1. **Verbatim Naming Invariant:** Shipped sample directories in `examples/plugins/<name>/` match the canonical installed plugin directory in `.agents/skills/<name>/` **verbatim**. No rename translation mapping is permitted.
2. **The `.sample` Inactive Suffix:** Reference examples carry the `.sample` suffix (`run.sample`, `.sample/` directories). The execution engine and resolver strictly ignore `.sample` assets until an adopter explicitly activates them.
3. **Runtime Source of Truth:** `lib/plugins.tsv` (P-46) is the shipped registry of kit-reserved names (`name`, `role`, `state` = `shipped` | `planned:<plan-id>`, `events`, `counter`, `sample`); this table documents it. It is kit-owned and replaced on every install/upgrade — adopters never edit it, and their own plugins need no row. A new kit plugin is one registry row; a test fails when a sample directory or a plugin-name literal in `lib/` has no row.
4. **Supported and ad hoc:** the exchange above binds the plugins the kit calls by reserved name. Any other plugin or script is a CLI user: the CLI's locks and checks are its only safeguard.
### 🖨️ Output Renderers (`lib/AAPP/Output.pm`, `lib/AAPP/JSON.pm`, `lib/AAPP/Text.pm`)
* **Purpose:** Shared rendering for commands that print records (P-91): terminal width, wrapping and cutting, and the JSON writer.
* **Key Functions:**
  * `AAPP::Output::out_width` -> `aapp.statusOutputWidth` (default and minimum in `AAPP::Constants`). `AAPP::Text::out_wrap` -> text wrapped at spaces with a hanging indent, a word longer than the width whole on its own line; `AAPP::Text::out_cut` -> text cut at the last space before the limit, ending in `…`. Both count characters with `AAPP::Text::char_len`.
  * The JSON writer (P-94), `AAPP::JSON`: `json_str` / `json_strn`, `json_num` / `json_numn`, `json_bool`, `json_strlist`, `json_list`, `json_obj` build a document, keys in call order, `null` for an empty nullable value, strings through `escape`; `pretty` prints it with a 2-space indent. `envelope_pairs` -> the envelope's pairs; `repository_json` -> the remote (`remote_json`), the branch, the path unless `aapp.jsonLocalPath false` (`json_local_path`); `notices_json` -> the `notices` object, `{ "warning": [], "info": [] }`; `remarks` -> what a command printed, as notice lines; `error_document` -> the error document, its `code` and `aapp_config` read from the message (P-100). The contract: `docs/reference/08-output-json.md`.
* **Consumers:** `AAPP::Runner::Status`, `AAPP::Runner::Issue` (`issue list`).
* **Anti-Wrapper Warning:** Never print JSON by hand elsewhere: field order, `null` and escaping are decided here.
### 📥 Pickup Entries (`lib/AAPP/Text.pm`, `lib/AAPP/Pickup.pm`, `lib/AAPP/Health.pm`)
* **Purpose:** The one form of a pickup idea, `- [ ] <title>: <text>` (P-96), and its gate at `aapp pickup commit`.
* **Key Functions:**
  * `AAPP::Text::pickup_entry_split` -> title and text: the title ends at the first `: ` outside backticks (or a `:` ending the line); empty when there is none. The one split: the gate and the briefing's pickup records read it.
  * `AAPP::Text::pickup_title_max` -> `aapp.pickupTitleMax` (default 72); fails naming the key below 10 or when not a number. `AAPP::Text::pickup_entry_files` -> the `.plans/pickup/` paths an entry names. `AAPP::Text::char_len` -> characters, not bytes; the one length every width or limit check uses.
  * `AAPP::Pickup`: `parse_line` / `format_line`, `read_pickup` / `write_pickup`, `resolve_key`, `resolve_file`, `scan_categories`, `calculate_age` for the `aapp pickup` words.
  * `AAPP::Health::check_pickup_entries` -> refuses, line by line, a non-checkbox entry, and an unworked one without a title, with a title over the limit, without text, or naming a `.plans/pickup/` file that does not exist; files are checked for the entries the commit adds or changes only (`.plans/pickup/` is gitignored).
* **Consumers:** `aapp pickup commit` (`AAPP::Runner::Pickup::Commit`); the Pickup records of `AAPP::Runner::Status`.
### 🧾 Issue Records (`lib/AAPP/State.pm`, `lib/AAPP/Output.pm`)
* **Purpose:** One record per active issue for every issue view (P-92): `aapp issue list`, the Issues pillar of `aapp status`, and their JSON.
* **Key Functions:**
  * `AAPP::State::issue_records(@ids)` -> one hash per issue, fields as `AAPP::Output::ISSUE_FIELDS` names them; the active ledger in recorded order, then the issues staged offline; or the ids given, in order. Severity and status are lowercase slugs; location and symptom as written.
  * `AAPP::State::records_by_branch(\@records, $current, $dev, $fill)` -> records reordered, this branch's first, once an issue names a branch; `$fill` shows `$dev` for an issue that names none, for the terminal.
  * `AAPP::Output::issue_render_terminal(\@records, $width, $cut)` -> each issue as the views show it (P-93): the facts line, the tracker's names on a `· ` line, the symptom wrapped at 8 spaces, cut at `$cut` when above 0.
  * `AAPP::Output::issue_render_json(\@records)` -> the JSON list of `issue` objects (P-94), for both commands.
  * `AAPP::State::issue_text_counts` -> per issue, the count from the kit's store of descriptions and notes, no text; `issue_notes_counted` -> false where an `aapp-issue-tracker` provider is installed (the count is then unknown).
  * `AAPP::State::state_file` -> a per-machine state file beside the repository's Git data (the tracker's names for issues, the sync stamp).
* **Anti-Wrapper Warning:** A view never reads a ledger row or the note store itself: it reads records. No text of a description or note goes into a record.
### 📜 Verb Behaviour Contracts (`lib/docs/verbs/`)
* **Purpose:** Canonical owner of each daily verb's behaviour: ingress, preconditions, failure modes, effects, exit and derived tests (P-34). Resolve a verb's contract through the fifth column of `lib/verbs.tsv`.
* **Tests:** `t/verb/<verb>.t` and `t/verb/<verb>/*.t` (run with `aapp test verb <verb>`); correspondence in `t/core/verb_contracts.t`, both ways: every test a contract names exists, and every test a verb suite reports is named by its verb's contract, so a test whose behaviour left the contract fails (P-81).
* **Develop hook:** `templates/aapp-pre-commit-develop` (`AAPP::Hooks::PreCommitDevelop`), seeded into `.githooks/` by `aapp develop` only; removed by `aapp uninstall` inside the repository.
* **Anti-Wrapper Warning:** Never describe verb behaviour in skill prose that disagrees with the contract. Change the contract first, then the code and its verb suite. Mark current code that violates a contract line as `⚠️ Divergence`, not as intended behaviour.

### 🧪 Unified Test Runner Orchestrator (`lib/AAPP/Runner/Test.pm`)
* **Purpose:** Single entrypoint for automated test discovery, selective filtering, process-group isolation, execution timing, and assertion metric aggregation across all kit components (`AAPP::Tests`).
* **Key Behaviors:**
  * Zero double-dash invariant: bare positional tokens (`list`, `strict`, `quiet`, `bail`, `jobs <n>`).
  * Parallel scheduling (P-67): up to N suites at once, N from `jobs <n>` or `aapp.testWorkers` / `aapp.testMode`, else CPU count rounded down to a multiple of 4; each suite's output captured and flushed in one write when it finishes; summary rows in selection order; signal handlers stop running workers and remove temporary sandboxes on exit or interrupt.
  * Suite parts (P-68): `t/verb/<verb>/<part>.t` and `t/verb/<verb>.<part>.t` belong to `<verb>`; `verb <verb>` runs them with `<verb>.t` (plus `t/core/*.t`), each scheduled as its own suite.
  * Fail-closed sandbox propagation (`AAPP_TEST_SANDBOX_STRICT=1`).
  * Kit suites only: suites come from `$AAPP_BASE/t` (the kit clone or installed copy) and run from the kit's root; a kit without `t/` fails closed.
* **Anti-Wrapper Warning:** Never bypass process-group sandboxing or alter suite exit codes.
## 6. Templates, Checklists & the Scratch File (P-173)
* **`templates/documents/`, `templates/checklists/`, `templates/seeds/`:** the template home: plan, group and RFC templates; the refine checklist, the execution invariants and the execution skeleton; the starters `aapp init` copies once (ledgers, `PROJECT.MD`, `CODEMAP.md`, `ARCHITECTURE.md`, `CHANGELOG.md`, `adoption.md`) and the managed documents (`AGENTS.md`, `pickup.md`, `release_checklist.md`). Hook engines, `skills/` and `claude/` stay at the top of `templates/`.
* **`AAPP::Paths::template_path($relative)`:** the one template resolver: `$AAPP_TEMPLATES`, else the installed kit's `templates/`; a missing template refuses naming the path and `aapp install`.
* **`AAPP::Paths::scratch_path($plan_id)`:** the scratch file's path, `.plans/pickup/scratch/<plan-id>.md`, for every caller (draft, plan commit, start, done, abort).
* **`AAPP::Paths::review_rfc_dir([$plans_dir])` & `remove_plan_rfcs($plan_id)`:** the review RFC folder (`REVIEW_RFC_DIR` = `pickup/scratch/review`) for `aapp review draft`, and the single cleanup helper `done` and `abort` (unless `keep-review`) call to unlink `p<n>-*-rfc.md`.
* **`AAPP::Doc::Plan::protocol_fill($template_text)` / `protocol_empty()`:** the only writers between a plan's protocol markers: one marker pair or a refusal naming the fault; the template's inner lines with their version line. `protocol_filled()` says whether the one marker pair holds lines (a restart keeps a filled block).
* **`AAPP::Runner::Plan::Draft`:** commits through `AAPP::Plan::edit_commit` (kind `draft`, `args` as given, `files` as committed, `r_num`/`why` of a strict-mode join) and writes the refine checklist into the scratch file.
* **`AAPP::Runner::Plan::Commit`:** the sections a plan commit changed (one function, shared with `locked_change`); after a refine round on a plan not yet started, the refine checklist rewritten into the scratch file.
* **`AAPP::Plan::edit_event`:** the refine payload, one shape for every kind: `plan_id`, `kind`, `args`, `files`, `r_num`, `why`, and `commit` for `post-refine`.
* **`AAPP::Runner::Plan::Start`, `Done`, `Abort`:** `start` fills the invariants and writes the execution skeleton into the scratch file; `done` empties the protocol block and removes the scratch file; `abort` removes it.
