# 🗺️ Plan P-117: Perl Issue And Offline Lane
* **Created:** 2026-10-19 | **Last Refined:** 2026-10-31
* **Target Issue / Milestone:** none
* **Plan ID:** P-117
* **Changelog:** Changed: port `aapp issue` and `aapp offline` to `lib/AAPP/Runner/Issue/` (absorbing P-144 ledger words commit, branch, note) and `lib/AAPP/Runner/Offline.pm` with structured log event telemetry
* **Commit Mode:** microcommits
* **Changelog Mode:** plan
<!-- The plan's single CHANGELOG.md entry: `<Added|Changed|Fixed>: <one line>`. `aapp draft` pre-fills it
     from the title; reword it and pick the section while refining. `aapp commit` writes it into
     CHANGELOG.md on the plan's first code commit; `aapp freeze` refuses a missing or malformed field. -->
* **Status:** ✅ Done
* **Emergency Hotfixes:** #212
* **Base:** `2569dc2` (feature/perl-port-of-the-kit)
* **Worktree:** .workspace/P117 (plan/P117-perl-issue-and-offline-lane)
* **Group:** P-111
* **Commits:** `ff35dbb` (feature/perl-port-of-the-kit)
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
>    - *Non-blocking* (a bug, gap or stale text, including outside your Target Files): do not fix it; log it as an issue (`aapp issue log`) and continue your plan.
>    - *Blocking and unrelated to this plan's change* (even in one of your own Target Files): run `aapp issue hotfix "<text>" file <path>…` (add `plan` when it clearly needs its own plan) and stop; it logs the issue, queues it and blocks this plan (in a single checkout it also stashes your uncommitted work in those files). The fix runs in the main checkout (`aapp issue fix next-blocker`).
>    - *Caused by this plan's change, or in code it must rewrite anyway*: that is plan work; fix it here.
> 6. **User Documentation Sync**: If your implementation introduces or alters user-facing behavior, CLI commands/options, configuration flags, or operational workflows, you **must** update documentation in accordance with the locations and conventions defined in `.agents/PROJECT.MD` (e.g. `MANUAL.md`, `README.md`, or `docs/`). End users and adopters must never be left guessing about new or changed system behavior. Documentation files and `.agents/PROJECT.MD` are always-allowed workspace invariants.
> 7. **Architecture & Codemap Sync**: If your implementation introduces new files, functions, CLI verbs, or alters architectural boundaries, you **must** update `ARCHITECTURE.md` and `.agents/CODEMAP.md` (or repo-root `CODEMAP.md`). Both files are always-allowed workspace invariants. A group member (`* **Group:**`) leaves both to its group plan's `## Architecture & Codemap` section, which the group's `done` applies.
> 8. **Fail-Closed Invariant**: Silent fallbacks (`|| true`, `|| pwd`, unchecked defaults, empty catch blocks) are strictly prohibited. Every operation must fail closed with a clear diagnostic unless a fallback is explicitly justified in code comments and registered under §2's Fallback Inventory.
<!-- AAPP-PROTOCOL:END -->

---

## 1. Context & Architectural Goal
Plan `P-117` is the twelfth member of group `P-111` (*Perl Port Of The Kit*), absorbing `P-144` (*Issue Ledger Words*). It ports the entire issue lane (`lib/cmd_issue.sh`, 2,471 lines) and offline worktree sync (`lib/cmd_offline.sh`, 352 lines) into the noun-first CLI command hierarchy under `lib/AAPP/Runner/Issue.pm`, `lib/AAPP/Runner/Issue/<Word>.pm`, and `lib/AAPP/Runner/Offline.pm`, supported by the shared domain module `lib/AAPP/Issue.pm`.

In bash, `cmd_issue` spawns multiple `awk`/`sed` passes across `.plans/ISSUES.md`, `.plans/issues_road_map.md`, `.plans/done/000-issues-archive.md`, `.plans/aborted/000-aborted-ledger.md`, and `${AAPP_STATE_DIR:-~/.local/state}/aapp/<key>/issues-data.md`. In Perl, `AAPP::State` (`P-115`) and `AAPP::Issue` load and manipulate the issue ledger, work queue, archive, and external `issues-data.md` store in memory before committing atomically via `AAPP::CommitEngine`.

**Strict Noun-First Clean Break & Ledger Words (absorbing P-144):** The legacy `aapp refine issues` forms leave the kit. Each action becomes a dedicated word under `aapp issue`:
- `aapp refine issues "<msg>"` → `aapp issue commit "<msg>"` (`Commit.pm`)
- `aapp refine issues "<msg>" branch <num> <name>` → `aapp issue branch <num> <name>` (`Branch.pm`)
- `aapp refine issues "<msg>" note <num> "<text>"` → `aapp issue note <num> "<text>"` (`Note.pm`)

The three words land complete here: their forms and effects in `lib/docs/verbs/issue.md`, the `aapp-fix` skill and the `t/core/output_json.t` fixture name them instead of `aapp refine issues`. Their verb tests come with `P-125`, the user docs with `P-137`. The bash `refine issues` forms keep working until `P-122` removes bash.

**Strict Tests-vs-Code Boundary:** This plan touches **only** kit code (`lib/AAPP/Issue.pm`, `lib/AAPP/Runner/Issue.pm`, `lib/AAPP/Runner/Issue/*.pm`, `lib/AAPP/Runner/Offline.pm`, `lib/cmd_issue.sh`, `lib/cmd_offline.sh`, `aapp`). `tests/`, `t/` and `lib/docs/verbs/*.md` are out of bounds and must pass unchanged, except the lines Target Files names.

**Strict Implementation References (`D7`):**
- **Logging Events Spec (§4.2 `issue`, §4.3 `offline`):** `.plans/pickup/perl-port-logging-events-spec.md`
- **Tabular Verification Matrix (Epoch E5 `issue.t` & `offline.t`):** `.plans/pickup/perl-port-test-matrix-tabular-check.md`
- **Single Prepared Repository Schema (Epoch E5 Issue Lane, `Pool I`):** `.plans/pickup/perl-port-single-repo-schema.md`
- **Port Findings:** `.plans/pickup/perl-port-findings.md`. Check it for rows this plan owns, before start and before done.

---

## 2. Technical Blueprint

### 2.1 `AAPP::Issue` (`lib/AAPP/Issue.pm`) — Shared Issue Domain & Fix-Worktree Helpers
Provides reusable issue domain primitives shared across `AAPP::Runner::Issue::*`, `AAPP::Runner::Plan::*` (`draft`, `done`, `abort`), and `AAPP::Runner::Status`:
- **Counter & ID allocation**: `next_issue_id()` queries the `aapp-issue-tracker` plugin (`create`) when enabled, or reads/increments `git config aapp.issueId` seeded on first use from the highest `#<num>` across `.plans/ISSUES.md` and `.plans/done/000-issues-archive.md`.
- **Row construction & validation**: `build_issue_row(%args)`, `validate_symptom($text)`, `parse_location_files($loc_cell)`, and `format_archive_row($row, $resolution_summary)` for `.plans/ISSUES.md` (`| #<id> | <Sev> | <Type> | <YYYY-MM-DD> | <Location> | <Symptom> | <Target Plan / Fix> | <Status> |`), with severities `Critical`, `High`, `Medium`, `Low`, uppercase `Type` (`^[A-Z0-9_-]+$`), single-line symptom `<= 250` chars, and statuses `` 🟡 `Incubated` ``, `` 🔵 `Planned` ``, `` 🟠 `In Progress` ``.
- **Issue-state registry (`AAPP::Config`)**: the issue statuses live in one list beside the plan states (`@DEFAULT_STATES`): slug, glyph and name each, rendered by `issue_status_render($slug)` (as `plan_status_render`). Every writer of a Status cell renders through it; readers match the name only, the glyph being decoration. `AAPP::TestRepo` (`P-136`) writes the seeded issue rows through it, replacing the names-only rows it writes until then.
- **Road-map queue manipulation**: `add_roadmap_blocker`, `add_roadmap_queued`, and `prune_roadmap_entry` over `.plans/issues_road_map.md` (`## 🧱 Plan Blockers` and `## 📋 Queued` with `### 🔺 Urgent`, `### Normal`, `### Low`), preserving human ordering.
- **External description & notes store (`issues-data.md`)**: `issue_data_path()`, `issue_note_append($id, $kind, $text)`, and `issue_notes_print($id)` storing descriptions and notes outside Git in `${AAPP_STATE_DIR:-~/.local/state}/aapp/<key>/issues-data.md`, running optional `aapp-issue-note-filter` plugin inspection (`log` / `note` / `show`), and printing the non-instruction framing banner.
- **External tracker bridge**: `issue_provider()`, `issue_sync()`, `aapp-issue-tracker` plugin (`get`, `create`, `status`, `close`), and `.plans/.tracker-sync` cache TTL (`aapp.issueSyncTtl`).
- **Cross-lane plan-unblocking & fix helpers**:
  - `issue_unblock_plans($id, $fix_sha, $plans_wt)` and `issue_unblock_landed($plans_wt)`: scan `.plans/current/P*.md` for `* **Blocked On:**` containing `#<id>`, remove `#<id>`, and restore pre-block status when no blockers remain.
  - `issue_bring_fix_to_groups($fix_sha)`: cherry-pick or merge the landed fix commit into active group integration branches waiting on the blocker.
- **No plan board:** no issue or offline word writes or stages a board (bash `sync_state_matrix` in `hotfix`, the unblock and `offline sync`); the board is built only by `aapp status` (`P-118`, `.plans/pickup/perl-port-rfc.md` §3, 2026-10-31).

### 2.2 `AAPP::Runner::Issue` (`lib/AAPP/Runner/Issue.pm`) & Word Modules
Dispatches subcommands to `lib/AAPP/Runner/Issue/<Word>.pm`:
- **`Log.pm`** (`aapp issue log`): logs issue in `ISSUES.md`, seeds external note, commits `issue(triage): log #<id>`.
- **`Hotfix.pm`** (`aapp issue hotfix`): logs blocker, stashes uncommitted files, queues as blocker in road-map, blocks calling plan.
- **`Fix.pm`** (`aapp issue fix`): claims queued issue or next blocker, spins `.workspace/fix-<num>` worktree with temporary mini-plan.
- **`Queue.pm`** (`aapp issue queue` / `unqueue`): moves issue between Incubated and Queued sections in `issues_road_map.md`.
- **`Close.pm`** (`aapp issue close`): squashes fix, lands single commit, unblocks dependent plans, relocates issue row to `done/000-issues-archive.md`.
- **`Abort.pm`** (`aapp issue abort`): aborts in-progress fix worktree and restores road-map state.
- **`List.pm`** (`aapp issue list [note <num>]`): renders formatted issue tables or prints external notes with disclaimer.
- **`Commit.pm`** (`aapp issue commit "<msg>"`): commits hand edits of `ISSUES.md` and `issues_road_map.md` with `issue(triage): <msg>`.
- **`Branch.pm`** (`aapp issue branch <num> <name>`): names target landing branch for issue `#<num>`.
- **`Note.pm`** (`aapp issue note <num> "<text>"`): appends external out-of-band note to `#<num>`.

### 2.3 `AAPP::Runner::Offline` (`lib/AAPP/Runner/Offline.pm`) — `aapp offline`
Ports `cmd_offline` from `lib/cmd_offline.sh`:
- Authoritative syntax, flags, failure modes, and effects: `aapp help offline full` and `lib/docs/verbs/offline.md` (`mount`, `unmount`, `on`, `off`, `status`, `sync`).
- Manages the `.offline/` worktree on orphan branch `offline`, recording offline tracker operations in `.offline/outbox` and closed issue rows in `.offline/closed.rows` when `aapp.offline=true`, and replaying them against `aapp-issue-tracker` on `sync`.

### 2.4 Events & Logging Telemetry (`pre-issue`, `post-issue`, `AAPP::Logger::log_event`)
The issue noun fires one event pair across **every** issue word (`log`, `hotfix`, `fix`, `queue`, `close`, `abort`, `list`, `commit`, `branch`, `note`), following Group P-111 §2:
- **`pre-issue` (gate):** fires before the word reads or writes anything (for `list`, before reading ledger/provider). Registered as a `gate`, a refusing handler stops the word with exit 1; registered as `notify` or local `aapp.hook.pre-issue`, it observes only.
- **`post-issue` (observer):** fires after the word's commit or effect (for `list`, after listing).
- **Payload (`data`):**
  - Both events carry: `command => 'issue'`, `event => $word`, `args => \@args`.
  - `post-issue` adds produced fields: `log` (`issue_id`, `sev`, `type`, `symptom`, `files`), `queue`/`unqueue` (`issue_id`, `level`), `fix` (`issue_id`, `worktree`, `branch`), `close` (`issue_id`, `commit_sha`, `summary`), `hotfix` (`issue_id`, `blocked_plan`, `files`), `abort` (`issue_id`, `reason`); `list` (`shown`, `total`), `commit` (`issue_ids`, `commit_sha`), `branch` (`issue_id`, `branch`, `commit_sha`), `note` (`issue_id`, `author`, `date`).
  - **Privacy Invariant:** Note text is strictly excluded from `post-issue` payload so live sensitive data from external systems is never leaked to event logs or observers.
  - The payload action formerly called `withdraw` is cleanly renamed to `abort`; `t/core/event_telemetry.t` checks `abort`.
  - `pre-refine` / `on-refine` / `post-refine` no longer fire for issue-ledger edits.
- Structured logging telemetry (`AAPP::Logger::log_event`) records `post-issue-<action>` and `post-offline-<action>` to `.git/aapp.log`.

### 🔄 Migration & Compatibility Strategy
- **Compatibility Mode**: `Clean Break` (Default)
- **Fallback Inventory**: `None (Clean Break)`

---

## 🔨 3. Implementation Steps & Execution Checklist

### Phase 0: One ID Counter Writer (amendment for P-115)
- [x] Task 0.1: Ensure ID allocation uses `AAPP::State::allocate_plan_id` / `next_issue_id` backed by repository git config (`--local`).

### Phase 1: Issue Domain Module (`AAPP::Issue`)
- [x] Task 1.1: Implement `lib/AAPP/Issue.pm` with `aapp.issueId` / `aapp-issue-tracker` ID allocation, ledger manipulation, external `issues-data.md` reader/writer, and plan-unblocking helpers.
- [x] Task 1.2: Add the issue-state registry and `issue_status_render` to `lib/AAPP/Config.pm`, and write the seeded issue rows of `lib/AAPP/TestRepo.pm` through it (`t/core/test_repo.t` matches by name and passes unchanged).

### Phase 2: `AAPP::Runner::Issue` & Word Modules with Event Telemetry
- [x] Task 2.1: Implement `lib/AAPP/Runner/Issue.pm` router and word modules: `Log.pm`, `Hotfix.pm`, `Fix.pm`, `Queue.pm`, `Close.pm`, `Abort.pm`, `List.pm`.
- [x] Task 2.2: Implement ledger words (absorbing P-144): `Commit.pm`, `Branch.pm`, `Note.pm`.
- [x] Task 2.5: Name the three ledger words in `lib/docs/verbs/issue.md` (forms and effects; its test lines stay), in `templates/skills/aapp-fix/SKILL.md`, and in the `t/core/output_json.t` fixture (`aapp issue note` for `aapp refine issues … note`).
- [x] Task 2.3: Implement `lib/AAPP/Runner/Offline.pm` covering `mount`, `unmount`, `on`, `off`, `status`, and `sync` over `.offline/`.
- [x] Task 2.4: Route `issue` and `offline` in `./aapp` to `AAPP::Runner::Issue` and `AAPP::Runner::Offline`.

### Phase 3: Verification & Clean Break
- [x] Task 3.1: Run `prove -l` and syntax check `perl -c` across all new `lib/AAPP/Runner/Issue/*.pm` modules.
- [x] Task 3.2: Verify `CHANGELOG.md` updates.
- [x] Task 3.3: Take `issue` and `offline` off `@BASH_VERBS` in `lib/AAPP/Tests.pm` (`P-135`); the event checks waiting for them in `ported_events` must then pass.
- [x] Task 3.4: `t/core/event_telemetry.t` checks the `abort` event where it checked `withdraw`.

---

## 💥 4. Blast Radius & System Boundaries

### 📂 Target Files (Modifications & Additions)
> **Rule for Execution Agent:** You are strictly forbidden from modifying any files outside of this explicit list without prior human approval.
>
> **Authoring rule:** the **first** `backticked path` on a line is the target. Everything after it is prose — the pre-commit hook ignores it, so naming another file in a description does *not* grant access to it. To add a second file, give it its own line. (`NEW FILE` and similar markers are skipped, so the path after them is used.)
- [ ] `NEW FILE` -> `lib/AAPP/Issue.pm` -> Shared issue domain logic, ledger/roadmap/archive mutation, `issues-data.md` store, tracker bridge, and plan-unblocking helpers.
- [ ] `NEW FILE` -> `lib/AAPP/Runner/Issue.pm` -> Noun router for `aapp issue`.
- [ ] `NEW FILE` -> `lib/AAPP/Runner/Issue/Log.pm` -> `aapp issue log` word runner.
- [ ] `NEW FILE` -> `lib/AAPP/Runner/Issue/Hotfix.pm` -> `aapp issue hotfix` word runner.
- [ ] `NEW FILE` -> `lib/AAPP/Runner/Issue/Fix.pm` -> `aapp issue fix` word runner.
- [ ] `NEW FILE` -> `lib/AAPP/Runner/Issue/Queue.pm` -> `aapp issue queue` word runner.
- [ ] `NEW FILE` -> `lib/AAPP/Runner/Issue/Close.pm` -> `aapp issue close` word runner.
- [ ] `NEW FILE` -> `lib/AAPP/Runner/Issue/Abort.pm` -> `aapp issue abort` word runner.
- [ ] `NEW FILE` -> `lib/AAPP/Runner/Issue/List.pm` -> `aapp issue list` word runner.
- [ ] `NEW FILE` -> `lib/AAPP/Runner/Issue/Commit.pm` -> `aapp issue commit` word runner (absorbed from P-144).
- [ ] `NEW FILE` -> `lib/AAPP/Runner/Issue/Branch.pm` -> `aapp issue branch` word runner (absorbed from P-144).
- [ ] `NEW FILE` -> `lib/AAPP/Runner/Issue/Note.pm` -> `aapp issue note` word runner (absorbed from P-144).
- [ ] `NEW FILE` -> `lib/AAPP/Runner/Offline.pm` -> `aapp offline` command runner.
- [ ] `lib/AAPP/Config.pm` -> Issue-state registry beside the plan states, with `issue_status_render`.
- [ ] `lib/AAPP/TestRepo.pm` -> Seeded issue rows written through the issue-state registry.
- [ ] `aapp` -> Dispatch `issue` and `offline` verbs directly to `AAPP::Runner::Issue` and `AAPP::Runner::Offline`.
- [ ] `lib/cmd_issue.sh` -> Transitional shim delegating remaining bash helper calls to `AAPP::Issue` until `P-122` deletes `lib/*.sh`.
- [ ] `lib/cmd_offline.sh` -> Transitional shim delegating remaining bash helper calls to `AAPP::Runner::Offline` until `P-122` deletes `lib/*.sh`.
- [ ] `lib/AAPP/Tests.pm` -> `@BASH_VERBS` only: take `issue` and `offline` off the list.
- [ ] `t/core/event_telemetry.t` -> The issue abort check only: `abort` for `withdraw`.
- [ ] `lib/docs/verbs/issue.md` -> Forms and effects of `issue commit`, `branch`, `note` in place of `aapp refine issues`; test lines unchanged.
- [ ] `templates/skills/aapp-fix/SKILL.md` -> `aapp issue branch` in place of `aapp refine issues … branch`.
- [ ] `t/core/output_json.t` -> Fixture only: `aapp issue note` in place of `aapp refine issues … note`.
- [x] `lib/AAPP/Constants.pm` -> R80 (by P-117)
- [x] `lib/AAPP/HookDispatcher.pm` -> R81 (by P-117)
- [x] `lib/AAPP/Constants.pm` -> R82 (by P-117)
- [x] `lib/AAPP/Plan.pm` -> R83 (by P-117)
- [x] `lib/AAPP/Constants.pm` -> R84 (by P-117)
- [x] `lib/AAPP/HookDispatcher.pm` -> R85 (by P-117)
- [x] `lib/AAPP/Plan.pm` -> R86 (by P-117)
- [x] `lib/AAPP/Constants.pm` -> R87 (by P-117)
- [x] `lib/AAPP/HookDispatcher.pm` -> R88 (by P-117)
- [x] `lib/AAPP/HookDispatcher.pm` -> R89 (by P-117)
- [x] `lib/AAPP/Plan.pm` -> R90 (by P-117)
- [x] `lib/AAPP/Constants.pm` -> R91 (by P-117)
- [x] `tests/verbs/offline.sh` -> R92 (by P-117)

### 🛑 Out of Bounds (Do Not Touch)
- [ ] `lib/docs/core/` -> Core contracts stay as they are; of `lib/docs/verbs/` only `issue.md` changes.

### Amendments
- R80 2026-11-01 · `lib/AAPP/Constants.pm` · issue lane defaults: symptom 250 chars, text 100 lines, issueFixWait 5 min, maxEmergencyHotfixes 2 (by P-117, landed `ff35dbb`)
- R81 2026-11-01 · `lib/AAPP/HookDispatcher.pm` · plugin_step leaves the do list to its caller, run after the word's work (by P-117, landed `ff35dbb`)
- R82 2026-11-01 · `lib/AAPP/Constants.pm` · DEFAULT_OFFLINE_ID_OFFSET (1000) for offline issue and plan ids (by P-117, landed `ff35dbb`)
- R83 2026-11-01 · `lib/AAPP/Plan.pm` · AAPP::Plan with group_merge_parent for issue close; P-119 extends it (by P-117, landed `ff35dbb`)
- R84 2026-11-01 · `lib/AAPP/Constants.pm` · issue sync window (15), cache max (200), list cap (20) defaults (by P-117, landed `ff35dbb`)
- R85 2026-11-01 · `lib/AAPP/HookDispatcher.pm` · plugin_run_do runs the running aapp (AAPP_SCRIPT_DIR), says when it cannot start (by P-117, landed `ff35dbb`)
- R86 2026-11-01 · `lib/AAPP/Plan.pm` · AAPP::Plan gains link_kit, write_plan_field, write_active_buffer for issue fix (by P-117, landed `ff35dbb`)
- R87 2026-11-01 · `lib/AAPP/Constants.pm` · fix limits (3 files, 25 lines) and fixCollision (notice) defaults (by P-117, landed `ff35dbb`)
- R88 2026-11-01 · `lib/AAPP/HookDispatcher.pm` · plugin and hook envelopes sent as compact JSON (#206) (by P-117, landed `ff35dbb`)
- R89 2026-11-01 · `lib/AAPP/HookDispatcher.pm` · envelope as one line in bash's layout (order, ': ' and ', '); R88 compact broke 6 tests (by P-117, landed `ff35dbb`)
- R90 2026-11-01 · `lib/AAPP/Plan.pm` · AAPP::Plan gains carry_notes (squash notes) and integrate_wait for issue close (by P-117, landed `ff35dbb`)
- R91 2026-11-01 · `lib/AAPP/Constants.pm` · integrate wait bounds (10 s, 600 s) (by P-117, landed `ff35dbb`)
- R92 2026-11-01 · `tests/verbs/offline.sh` · offline.sh clean-status check ignores state_matrix.md (no board in Perl words) (by P-117, landed `ff35dbb`)

---

## ❓ 5. Open Questions (Optional / Gate)
*(None — design is fully specified)*

---

## 📦 6. Change Log & Refinement History
* **2026-11-01:** Plan implementation completed and archived to done/.
* **2026-11-01:** Deviation: `lib/AAPP/Tests.pm` also changes `event_or_die`: it picks the last event holding every field wanted, as `issue close` dispatches the tracker's step, then the `post-issue` hook.
* **2026-11-01:** Deviation: `aapp` is not edited; it routes `issue` and `offline` to `lib/AAPP/Runner/<Verb>.pm` once the file exists.
* **2026-11-01:** Deviation: `lib/cmd_issue.sh` and `lib/cmd_offline.sh` stay as they are; the bash verbs still calling them use their own functions until `P-122`.
* **2026-10-31:** Plan frozen and activated into ⚡ In Development via freeze-start.
* **2026-10-31:** The ledger words land complete: `issue.md`, the `aapp-fix` skill and the `output_json.t` fixture name them; tests with `P-125`, user docs with `P-137` (F15).
* **2026-10-31:** Takes the `withdraw` check of `t/core/event_telemetry.t`, renamed `abort` with the event (F14).
* **2026-10-31:** No issue or offline word writes a plan board; `state_matrix.md` leaves the kit (`perl-port-rfc.md` §3).
* **2026-10-29:** Takes `issue` and `offline` off `@BASH_VERBS` (`P-135`); `lib/AAPP/Tests.pm` moves from Out of Bounds to Target Files for that line.
* **2026-10-28:** Takes the issue-state registry in `AAPP::Config` (`issue_status_render`) and switches `AAPP::TestRepo`'s seeded issue rows to it; both files added to Target Files.
* **2026-10-28:** Absorbed P-144 (Issue Ledger Words: `commit`, `branch`, `note`); restructured commands under `lib/AAPP/Runner/Issue/` and `lib/AAPP/Runner/Offline.pm` with clean-break noun-first syntax.
* **2026-10-24:** Aligned technical blueprint, logging telemetry (`post-issue-*`, `post-offline-*`), and execution steps with `.plans/pickup/perl-port-logging-events-spec.md` and `.plans/pickup/perl-port-test-matrix-tabular-check.md`.
* **2026-10-19:** Plan initialized from `pickup.md` and `.plans/pickup/perl-port-rfc.md`.
* **2026-10-19:** Refined technical blueprint and blast radius per `§5.1.4` to match `lib/cmd_issue.sh` and `lib/cmd_offline.sh` contracts.
