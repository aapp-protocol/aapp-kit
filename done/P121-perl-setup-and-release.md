# 🗺️ Plan P-121: Perl Setup And Release
* **Created:** 2026-10-19 | **Last Refined:** 2026-11-11
* **Target Issue / Milestone:** none
* **Also Closes:** #226
* **Plan ID:** P-121
* **Changelog:** Changed: Port `init`, `install`, `upgrade`, `uninstall`, `develop`, `push`, `pull`, `sync`, `release`, `companion`, the hook and plugin verbs, `pause` and `test` to Perl; `pause` takes the words `status` and `resume`; the `resume` and `unpause` verbs go
* **Commit Mode:** microcommits
* **Changelog Mode:** plan
<!-- The plan's single CHANGELOG.md entry: `<Added|Changed|Fixed>: <one line>`. `aapp draft` pre-fills it
     from the title; reword it and pick the section while refining. `aapp commit` writes it into
     CHANGELOG.md on the plan's first code commit; `aapp freeze` refuses a missing or malformed field. -->
* **Status:** ✅ Done
* **Base:** `964e0fb` (feature/perl-port-of-the-kit)
* **Worktree:** .workspace/P121 (plan/P121-perl-setup-and-release)
* **Group:** P-111
* **Commits:** `c8963ae` (feature/perl-port-of-the-kit)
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
Plan `P-121` is the eighteenth member of group `P-111` (*Perl Port Of The Kit*). It ports all 11 remaining setup, sync, release, hook, pause, companion, and test bash modules into one `lib/AAPP/Runner/<Verb>.pm` per verb (the dispatcher loads `hook-status` as `HookStatus.pm`); verbs that share code call one shared module (`AAPP::Sync`, `AAPP::Hook`, `AAPP::Pause`):
- `lib/cmd_init.sh` (1,072 lines) -> `lib/AAPP/Runner/Init.pm` (`aapp init`)
- `lib/cmd_install.sh` (187 lines) -> `lib/AAPP/Runner/Install.pm` (`aapp install`)
- `lib/cmd_upgrade.sh` (44 lines) -> `lib/AAPP/Runner/Upgrade.pm` (`aapp upgrade`)
- `lib/cmd_uninstall.sh` (55 lines) -> `lib/AAPP/Runner/Uninstall.pm` (`aapp uninstall`)
- `lib/cmd_develop.sh` (123 lines) -> `lib/AAPP/Runner/Develop.pm` (`aapp develop`)
- `lib/cmd_sync.sh` (429 lines) -> `lib/AAPP/Runner/{Push,Pull,Sync}.pm` over `lib/AAPP/Sync.pm`
- `lib/cmd_release.sh` (896 lines) -> `lib/AAPP/Runner/Release.pm` (`aapp release`)
- `lib/cmd_companion.sh` (337 lines) -> `lib/AAPP/Runner/Companion.pm` (`aapp companion`)
- `lib/cmd_hook.sh` (402 lines) -> `lib/AAPP/Runner/{Hooks,HookStatus,Plugins,PluginStatus,HookTest,HookRun,HookHash}.pm` over `lib/AAPP/Hook.pm`
- `lib/cmd_pause.sh` (584 lines) -> `lib/AAPP/Runner/{Pause,Resume,Unpause}.pm` over `lib/AAPP/Pause.pm`
- `lib/cmd_test.sh` (397 lines) -> `lib/AAPP/Runner/Test.pm` (`aapp test`)

JSON is read and written through `AAPP::JSON`: `init`'s `.claude/settings.json` hook merge (`decode`, an ordered key-preserving merge, 2-space `pretty`) and the pause snapshot.

**Runner layout:** a runner in `lib/AAPP/Runner/` reads its arguments and calls the shared module, which holds the verb family's logic. P-140 (noun-first CLI) later moves only the runners.

**Strict Tests-vs-Code Boundary:** This plan touches **only** kit code (`lib/AAPP/Runner/*.pm`, the shared modules, `lib/cmd_*.sh`, `aapp`). `tests/`, `t/` and `lib/docs/verbs/*.md` change only by amendment requests in P-111's ledger (`aapp plan amend group P-111 request "<why>" file <path>`), as the install contract does (§2.1).

**Strict Implementation References (`D7`):**
- **Logging Events Spec (§4.7 setup, companion, sync, test, hook, and release verbs, §3 Layer 1 `hook.dispatch`):** `.plans/pickup/perl-port-logging-events-spec.md`
- **Tabular Verification Matrix (§3.7 setup and release verbs):** `.plans/pickup/perl-port-test-matrix-tabular-check.md`
- **Single Prepared Repository Schema (Epoch E7 Companion & Test Runner, and §5.2 Group (b)):** `.plans/pickup/perl-port-single-repo-schema.md`
- **Port Findings:** `.plans/pickup/perl-port-findings.md`. Check it for rows this plan owns, before start and before done.
- **Execution Order:** Runs after P-146 (`AAPP::Rebase`): `pause` and `resume` set work aside and put it back through that module from the start (§2.3).

---

## 2. Technical Blueprint

### 2.1 Setup & Lifecycle Modules (`Init`, `Install`, `Upgrade`, `Uninstall`, `Develop`)
Each module preserves the exact behavior, arguments, failure modes, and side effects of its bash module and of the contract named below (most are core contracts in `lib/docs/core/`, tested by `t/core/*.t`; only `companion` and `test` have verb contracts today):
- **`lib/AAPP/Runner/Init.pm` (`lib/cmd_init.sh`, 1,072 lines; `lib/docs/core/template_sync.md`, `adoption.md`, `worktree_hooks.md`, `ai_attribution.md`):**
  - Scaffolds or upgrades `.plans`, `.agents` (`AGENTS.md` managed `<!-- AAPP-PROTOCOL:START -->` block, `PROJECT.MD`, `CODEMAP.md`, `.agents/skills/aapp*`, `.agents/hooks/`), and `.githooks/`.
  - Wires hook entrypoints in `.githooks/`; no Perl modules or `.sh` libraries are copied into `.githooks/` (hooks load Perl modules from the installed kit).
  - Merges `PreToolUse` (`blast-radius-guard`) into `.claude/settings.json` using `AAPP::JSON` (`decode` + `pretty`).
  - Calls `AAPP::Adoption` (`P-118`) for adoption seeding/sync.
  - Seeds the plans queue `.plans/plans_road_map.md` from `templates/plans_road_map.md` (`P-119` §2.7) beside `.plans/issues_road_map.md`; seeds no `state_matrix.md` (`.plans/pickup/perl-port-rfc.md` §3, 2026-10-31).
- **`lib/AAPP/Runner/Install.pm` (`lib/cmd_install.sh`, 187 lines; `lib/docs/core/install.md`):** Ports `cmd_install`. The install folder comes from `AAPP::Paths::kit_dir()` (the one answer to where the kit is, OS-aware, defaults in `AAPP::Constants`); the bash rule `${XDG_DATA_HOME:-$HOME/.local/share}/aapp-kit` is not carried over as a copy (decided 2026-10-21 in P-115). The install ships no tests: neither `tests/` nor `t/` is copied (the bash install copies `tests/`); the kit's tests run from a kit checkout, and `aapp test` names the checkout when the kit it runs from has no `t/` (P-125, which switches `aapp test` to the engine after this plan). The install contract and its tests change with it, by amendment requests in P-111's ledger when this member runs (decided 2026-10-23 in P-126).
- **`lib/AAPP/Runner/Upgrade.pm` (`lib/cmd_upgrade.sh`, 44 lines; no contract):** Ports `cmd_upgrade`; `update` stays its alias (`aapp` rewrites it to `upgrade`).
- **`lib/AAPP/Runner/Uninstall.pm` (`lib/cmd_uninstall.sh`, 55 lines; `lib/docs/core/install.md`):** Ports `cmd_uninstall`.
- **`lib/AAPP/Runner/Develop.pm` (`lib/cmd_develop.sh`, 123 lines; `lib/docs/core/install.md`):** Ports `cmd_develop`.

### 2.2 Synchronization & Release Modules (`Sync`, `Release`, `Companion`)
- **`lib/AAPP/Sync.pm` + `lib/AAPP/Runner/{Push,Pull,Sync}.pm` (`lib/cmd_sync.sh`, 429 lines; `lib/docs/core/sync.md`):** Ports `push`, `pull`, and `sync` (`aapp help push full`, `aapp help pull full`, `aapp help sync full`).
- **`lib/AAPP/Runner/Release.pm` (`lib/cmd_release.sh`, 896 lines; `lib/docs/core/release.md`, `kit_release_hook.md`):** Ports `release` (`aapp help release full`).
- **`lib/AAPP/Runner/Companion.pm` (`lib/cmd_companion.sh`, 337 lines; `lib/docs/verbs/companion.md`):** Ports `companion` (`aapp help companion full`).

### 2.3 Hook, Pause & Test Modules (`Hook`, `Pause`, `Test`)
- **`lib/AAPP/Hook.pm` + `lib/AAPP/Runner/{Hooks,HookStatus,Plugins,PluginStatus,HookTest,HookRun,HookHash}.pm` (`lib/cmd_hook.sh`, 402 lines; `lib/docs/core/hooks.md`; `hook-status` and `plugin-status` have no contract):** Ports `hooks`, `hook-status`, `plugins`, `plugin-status`, `hook-test`, `hook-run`, and `hook-hash` (`aapp help hooks full`, `aapp help plugins full`) over `AAPP::HookDispatcher` and `Digest::SHA`.
- **`lib/AAPP/Pause.pm` + `lib/AAPP/Runner/{Pause,Resume,Unpause}.pm` (`lib/cmd_pause.sh`, 584 lines; `lib/docs/verbs/pause.md`, written first by Task 0.1):** Ports `pause`, `resume`, and `unpause` (`aapp help pause full`, `aapp help resume full`), serializing and reading the pause snapshot via `AAPP::JSON`.
  - **Setting work aside (`AAPP::Rebase`, P-146):** `pause` sets each worktree's uncommitted work aside with `AAPP::Rebase::set_aside($worktree, "pause-<branch>")` (a named stash pinned by `refs/aapp/stash/<id>`), and `resume` puts it back with `AAPP::Rebase::put_back`, by id. The snapshot records the ids. No `git stash` runs in `AAPP::Pause`.
  - **Rollback and conflicts:** a failed `pause` puts back what it already set aside (bash's `stash apply … || true` rollback is not carried over); a `resume` whose put-back conflicts keeps the conflict markers, the stash and the pause buffer, and names `aapp resume` again as the finishing step.
- **`lib/AAPP/Runner/Test.pm` (`lib/cmd_test.sh`, 397 lines; `lib/docs/verbs/test.md`):** Ports `test` (`aapp help test full`) keeping what it runs today: the bash suites in `tests/`, the safety net of the ports (`t/` runs through `t/test-run` and the gate's second command). P-125, after this plan, switches `aapp test` to the test engine `lib/AAPP/Tests.pm` (P-126) alone.

### 2.4 Structured Logging Telemetry (`perl-port-logging-events-spec.md` §3 & §4.7)
Every verb emits structured JSONL telemetry via `AAPP::Logger::log_event`:
- **`AAPP::Runner::Companion` (`post-companion-<a>`)**: `command => "companion"`, `event => "add"|"push"|"remove"|"status"`. Data payload:
  `name`, `mode` (`"checkout"`|`"worktree"`), `path`, `dirty`, `ahead`, `behind`.
- **`AAPP::Sync` (`post-sync`)**: `command => "sync"`, `event => "sync"`. Data payload:
  `action` (`"pull_push"`|`"pull"`|`"push"`), `remote`, `worktrees` (`[...]`), `status` (`"ok"`|`"failed"`).
- **`AAPP::Runner::Test` (`post-test`)**: `command => "test"`, `event => "suite"`. Data payload:
  `mode` (`"all"`|`"verb"`|`"core"`), `jobs`, `total`, `passed`, `failed`, `duration_ms`.
- **`AAPP::HookDispatcher` (`hook.dispatch`)**: `command => "hook"`, `event => "dispatch"`. Data payload:
  `kind` (`"hook"`|`"plugin"`), `name`, `step`, `called` (`1`|`0`), `skip_reason`, `status`, `payload_keys` (`[...]`), `response` (`{...}`).
- **`AAPP::Pause` (`post-pause`, `post-resume`)**: Emits structured pause/resume events. `Release` dispatches `on-release` and `post-release` hooks via `AAPP::HookDispatcher` (`hook.dispatch`).

### 2.5 Pause Contract First
`pause`, `resume` and `unpause` have no contract and no test. Before the port, Task 0.1 writes `lib/docs/verbs/pause.md` (the three verbs: Ingress, Effects, Tests) and `t/verb/pause.t`, green against the bash verbs, with `verbs.tsv` naming the contract for `pause` and `resume`. All three files go through P-111 amendment requests. The Perl port must then pass the same test unchanged.

### 2.6 Defaults in `AAPP::Constants`
The bash defaults these modules hard-code become constants in `lib/AAPP/Constants.pm` (by a P-111 amendment request), each read through it: `aapp.protectedBranches` (`main master production`), `aapp.templateSync` (`safe`), `aapp.syncStrategy` (`builtin`), `aapp.syncWorktrees` (`plans agents githooks`), `aapp.aiAttribution` (`none`), the first `aapp.planId` (`1`), the hook timeout (`10`) and the pause reason (`developer paused project`). `lib/AAPP/HookDispatcher.pm` reads the same hook-timeout constant (amendment request), so there is one copy.

### 2.7 Group Architecture & Codemap
The runners and the shared modules `AAPP::Sync`, `AAPP::Hook`, `AAPP::Pause` go into P-111's `## Architecture & Codemap` by section requests (`aapp plan amend group P-111 request "<why>" heading "<heading>"`): the CODEMAP heading `📊 Read-Only, Review, Pickup, Commit, Note, AI, Setup & Release Modules`, the CODEMAP heading `🧱 Core State, Config, Paths, Text & JSON (lib/AAPP/)`, and the `lib/AAPP/` tree under `ARCHITECTURE.md`.

### 🔄 Migration & Compatibility Strategy
- **Transitional Coexistence (`P-121` → `P-122`):** All 11 `lib/cmd_*.sh` files are slimmed to thin shims (or retained unused once `aapp` routes every verb to `AAPP::Runner::*`) until `P-122` deletes all 30 `lib/*.sh` files in one clean break.

---

## 🔨 3. Implementation Steps & Execution Checklist

### Phase 0: Contract, Tests & Requests
- [x] Task 0.1: Request and write `lib/docs/verbs/pause.md`, `t/verb/pause.t` and the `lib/verbs.tsv` contract column for `pause`/`resume` (§2.5); the test passes against the bash verbs before any port.
- [x] Task 0.2: Request `lib/AAPP/Constants.pm` (the defaults of §2.6) and `lib/AAPP/HookDispatcher.pm` (the hook-timeout constant).
- [x] Task 0.3: Request `t/core/install.t` and `lib/docs/core/install.md`: the installed kit holds no `tests/` (§2.1).

### Phase 1: Setup & Lifecycle (`Init`, `Install`, `Upgrade`, `Uninstall`, `Develop`)
- [x] Task 1.1: Implement `lib/AAPP/Runner/Init.pm`, `Install.pm`, `Upgrade.pm`, `Uninstall.pm`, and `Develop.pm`, using `AAPP::JSON` for `.claude/settings.json` merging; no Perl modules are copied into `.githooks/` (hooks load them from the installed kit, P-116 item 5), and no legacy `.sh` copies.

### Phase 2: Sync, Release, Companion, Hook, Pause & Test (`Sync`, `Release`, `Companion`, `Hook`, `Pause`, `Test`)
- [x] Task 2.1: Implement `lib/AAPP/Sync.pm` with its runners `Push.pm`, `Pull.pm`, `Sync.pm` (emitting `post-sync`), `lib/AAPP/Runner/Release.pm` (dispatching `on-release` and `post-release` hooks via `AAPP::HookDispatcher`), and `lib/AAPP/Runner/Companion.pm` (emitting `post-companion-*`).
- [x] Task 2.2: Implement `lib/AAPP/Hook.pm` with its runners `Hooks.pm`, `HookStatus.pm`, `Plugins.pm`, `PluginStatus.pm`, `HookTest.pm`, `HookRun.pm`, `HookHash.pm`; `lib/AAPP/Pause.pm` with `Pause.pm`, `Resume.pm`, `Unpause.pm` (snapshot via `AAPP::JSON`, work set aside through `AAPP::Rebase`, emitting `post-pause`/`post-resume`); and `lib/AAPP/Runner/Test.pm` (emitting `post-test`).
- [x] Task 2.3: `aapp` routes a verb to Perl once its runner exists; add the one name left, `update` -> `upgrade`, and drop the bash `case` arms of the ported verbs.

### Phase 3: Verification & Documentation
- [x] Task 3.1: `./aapp test strict quiet` (the bash suites, `tests/verbs/companion.sh` and `test.sh` among them) and `t/test-run strict quiet` (`t/core`, with `install.t`, `sync.t`, `release.t`, `hooks.t`) green.
- [x] Task 3.2: Verify `CHANGELOG.md` updates, verify structured telemetry in `.git/aapp.log`, and run `perl -c` syntax checks on all new `.pm` files.
- [x] Task 3.3: Log every finding outside the Target Files as an issue (`aapp issue log`); none stays in chat only.
- [x] Task 3.4: Take `init`, `install`, `upgrade`, `uninstall`, `develop`, `companion`, `test`, `release`, `push`, `pull`, `sync`, `pause`, `resume`, `unpause`, `update`, `hooks`, `hook-status`, `hook-test`, `hook-run`, `hook-hash`, `plugins` and `plugin-status` off `@BASH_VERBS` in `lib/AAPP/Tests.pm` (`P-135`) via a P-111 amendment (`aapp plan amend group P-111 request "<why>" file lib/AAPP/Tests.pm`); the event checks waiting for them in `ported_events` must then pass. `aapp test` reads `aapp.testMode` and `aapp.testWorkers` as `t/test-run` does.
- [x] Task 3.5: Section requests for P-111's `## Architecture & Codemap` (§2.7).

---

## 💥 4. Blast Radius & System Boundaries

### 📂 Target Files (Modifications & Additions)
> **Rule for Execution Agent:** You are strictly forbidden from modifying any files outside of this explicit list without prior human approval.
>
> **Authoring rule:** the **first** `backticked path` on a line is the target. Everything after it is prose — the pre-commit hook ignores it, so naming another file in a description does *not* grant access to it. To add a second file, give it its own line. (`NEW FILE` and similar markers are skipped, so the path after them is used.)
- [ ] `NEW FILE` -> `lib/AAPP/Runner/Init.pm` -> `aapp init` implementation using `AAPP::JSON`.
- [ ] `NEW FILE` -> `lib/AAPP/Runner/Install.pm` -> `aapp install` implementation.
- [ ] `NEW FILE` -> `lib/AAPP/Runner/Upgrade.pm` -> `aapp upgrade` implementation.
- [ ] `NEW FILE` -> `lib/AAPP/Runner/Uninstall.pm` -> `aapp uninstall` implementation.
- [ ] `NEW FILE` -> `lib/AAPP/Runner/Develop.pm` -> `aapp develop` implementation.
- [ ] `NEW FILE` -> `lib/AAPP/Sync.pm` -> push, pull and sync logic shared by their runners.
- [ ] `NEW FILE` -> `lib/AAPP/Runner/Push.pm` -> `aapp push` runner.
- [ ] `NEW FILE` -> `lib/AAPP/Runner/Pull.pm` -> `aapp pull` runner.
- [ ] `NEW FILE` -> `lib/AAPP/Runner/Sync.pm` -> `aapp sync` runner.
- [ ] `NEW FILE` -> `lib/AAPP/Runner/Release.pm` -> `aapp release` pre-flight, condense, and release tagging implementation.
- [ ] `NEW FILE` -> `lib/AAPP/Runner/Companion.pm` -> `aapp companion` implementation.
- [ ] `NEW FILE` -> `lib/AAPP/Hook.pm` -> hook and plugin logic shared by their runners.
- [ ] `NEW FILE` -> `lib/AAPP/Runner/Hooks.pm` -> `aapp hooks` runner.
- [ ] `NEW FILE` -> `lib/AAPP/Runner/HookStatus.pm` -> `aapp hook-status` runner.
- [ ] `NEW FILE` -> `lib/AAPP/Runner/Plugins.pm` -> `aapp plugins` runner.
- [ ] `NEW FILE` -> `lib/AAPP/Runner/PluginStatus.pm` -> `aapp plugin-status` runner.
- [ ] `NEW FILE` -> `lib/AAPP/Runner/HookTest.pm` -> `aapp hook-test` runner.
- [ ] `NEW FILE` -> `lib/AAPP/Runner/HookRun.pm` -> `aapp hook-run` runner.
- [ ] `NEW FILE` -> `lib/AAPP/Runner/HookHash.pm` -> `aapp hook-hash` runner.
- [ ] `NEW FILE` -> `lib/AAPP/Pause.pm` -> pause, resume and unpause logic shared by their runners; snapshot via `AAPP::JSON`.
- [ ] `NEW FILE` -> `lib/AAPP/Runner/Pause.pm` -> `aapp pause` runner.
- [ ] `NEW FILE` -> `lib/AAPP/Runner/Resume.pm` -> `aapp resume` runner.
- [ ] `NEW FILE` -> `lib/AAPP/Runner/Unpause.pm` -> `aapp unpause` runner.
- [ ] `NEW FILE` -> `lib/AAPP/Runner/Test.pm` -> `aapp test`: runs the bash suites and `t/test-run` as today (§2.3); P-125 switches it to `lib/AAPP/Tests.pm`.
- [ ] `aapp` -> `update` -> `upgrade`; the bash `case` arms of the ported verbs go.
- [ ] `lib/cmd_init.sh` -> Transitional shim delegating to `AAPP::Runner::Init` until `P-122`.
- [ ] `lib/cmd_install.sh` -> Transitional shim delegating to `AAPP::Runner::Install` until `P-122`.
- [ ] `lib/cmd_upgrade.sh` -> Transitional shim delegating to `AAPP::Runner::Upgrade` until `P-122`.
- [ ] `lib/cmd_uninstall.sh` -> Transitional shim delegating to `AAPP::Runner::Uninstall` until `P-122`.
- [ ] `lib/cmd_develop.sh` -> Transitional shim delegating to `AAPP::Runner::Develop` until `P-122`.
- [ ] `lib/cmd_sync.sh` -> Transitional shim delegating to `AAPP::Sync` until `P-122`.
- [ ] `lib/cmd_release.sh` -> Transitional shim delegating to `AAPP::Runner::Release` until `P-122`.
- [ ] `lib/cmd_companion.sh` -> Transitional shim delegating to `AAPP::Runner::Companion` until `P-122`.
- [ ] `lib/cmd_hook.sh` -> Transitional shim delegating to `AAPP::Hook` until `P-122`.
- [ ] `lib/cmd_pause.sh` -> Transitional shim delegating to `AAPP::Pause` until `P-122`.
- [ ] `lib/cmd_test.sh` -> Transitional shim delegating to `AAPP::Runner::Test` until `P-122`.
- [x] `lib/docs/verbs/pause.md` -> R145 (by P-121)
- [x] `t/verb/pause.t` -> R146 (by P-121)
- [x] `lib/docs/core/install.md` -> R147 (by P-121)
- [x] `lib/docs/core/install.md` -> R156 (by P-121)
- [x] `lib/docs/verbs/pause.md` -> R158 (by P-121)
- [x] `t/verb/pause.t` -> R159 (by P-121)
- [x] `templates/skills/aapp-pause/SKILL.md` -> R163 (by P-121)
- [x] `docs/reference/01-lifecycle-state-machine.md` -> R164 (by P-121)
- [x] `docs/reference/13-planning-health-engine.md` -> R167 (by P-121)
- [x] `lib/AAPP/Runner/Pause/Status.pm` -> R177 (by P-121)
- [x] `lib/AAPP/Runner/Pause/Resume.pm` -> R178 (by P-121)
- [x] `lib/docs/core/install.md` -> R228 (by P-125)
- [x] `lib/docs/verbs/pause.md` -> R251 (by P-125)

### 🛑 Out of Bounds (Do Not Touch)
*(None — contracts and tests change only by amendment requests in P-111's ledger.)*

### Amendments
- **DEV-1** 2026-11-12 · `lib/AAPP/Runner/Init.pm` · init replaces a kit-made hook wrapper with its template, keeping the project's own checks and the develop block; a foreign hook is left alone with the wiring line (stale wrappers broke the Perl engines)
- **DEV-2** 2026-11-12 · `lib/AAPP/Runner/Install.pm` · install and uninstall find the share folder through AAPP::Paths::install_dir (the data-home part of kit_dir), not kit_dir: under the dispatcher kit_dir is the running kit
- **DEV-3** 2026-11-12 · `lib/AAPP/Pause.pm` · resume runs the planning health check (AAPP::Health, output hidden, one warning line on violations) in every project; bash ran it only where the project holds lib/planning_health.sh, which P-122 deletes
- R145 2026-11-12 · `lib/docs/verbs/pause.md` · pause, resume and unpause verb contract, written before the port (P-121 Task 0.1) (by P-121, landed `c8963ae`)
- R146 2026-11-12 · `t/verb/pause.t` · pause, resume and unpause tests, green against bash before the port (P-121 Task 0.1) (by P-121, landed `c8963ae`)
- R147 2026-11-12 · `lib/docs/core/install.md` · install contract: no tests/ in the installed kit (P-121 Task 0.3) (by P-121, landed `c8963ae`)
- R156 2026-11-12 · `lib/docs/core/install.md` · install contract: init copies no .sh library; a kit without its hook engines fails loudly (P-121 §2.1) (by P-121, landed `c8963ae`)
- R158 2026-11-12 · `lib/docs/verbs/pause.md` · pause CLI: aapp pause [shared] [<reason>], aapp pause status, aapp pause resume; the resume and unpause verbs go (P-121) (by P-121, landed `c8963ae`)
- R159 2026-11-12 · `t/verb/pause.t` · pause CLI: aapp pause [shared] [<reason>], aapp pause status, aapp pause resume; the resume and unpause verbs go (P-121) (by P-121, landed `c8963ae`)
- R163 2026-11-12 · `templates/skills/aapp-pause/SKILL.md` · pause CLI: aapp pause [shared] [<reason>], aapp pause status, aapp pause resume; the resume and unpause verbs go (P-121) (by P-121, landed `c8963ae`)
- R164 2026-11-12 · `docs/reference/01-lifecycle-state-machine.md` · pause CLI: aapp pause [shared] [<reason>], aapp pause status, aapp pause resume; the resume and unpause verbs go (P-121) (by P-121, landed `c8963ae`)
- R167 2026-11-12 · `docs/reference/13-planning-health-engine.md` · pause CLI: aapp pause [shared] [<reason>], aapp pause status, aapp pause resume; the resume and unpause verbs go (P-121) (by P-121, landed `c8963ae`)
- R177 2026-11-12 · `lib/AAPP/Runner/Pause/Status.pm` · pause CLI: pause becomes a noun with the words status and resume, each its own runner (P-121) (by P-121, landed `c8963ae`)
- R178 2026-11-12 · `lib/AAPP/Runner/Pause/Resume.pm` · pause CLI: pause becomes a noun with the words status and resume, each its own runner (P-121) (by P-121, landed `c8963ae`)
- R228 2026-11-16 · `lib/docs/core/install.md` · F3: replace deleted t/test-run Run: line with aapp test (by P-125, landed `8e6e9dc1`)
- R251 2026-11-16 · `lib/docs/verbs/pause.md` · F3: update Run line from t/test-run to aapp test (by P-125, landed `8e6e9dc1`)

---

## ❓ 5. Open Questions (Optional / Gate)
*(None — design is fully specified)*

---

## 📦 6. Change Log & Refinement History
* **2026-11-12:** Plan implementation completed and archived to done/.
* **2026-11-11:** Plan frozen and activated into ⚡ In Development via freeze-start.
* **2026-11-11:** Contracts named as they exist; pause contract and test first (§2.5); defaults to `AAPP::Constants` (§2.6); install test and contract requests; group Architecture & Codemap requests (§2.7).
* **2026-11-11:** One runner per verb over shared `AAPP::Sync`, `AAPP::Hook`, `AAPP::Pause`; `lib/docs/` leaves Out of Bounds; amendments through P-111's ledger; no `python3` left to retire.
* **2026-11-03:** `lib/AAPP/Tests.pm` leaves Out of Bounds (the guard vetoes an out-of-bounds file before an approved request); it is in neither list, and its change goes through a P-112 amendment.
* **2026-11-03:** `lib/AAPP/Tests.pm` moves from Target Files to Out of Bounds; its change goes through a P-112 amendment.
* **2026-11-03:** Runs after P-146: `pause` and `resume` set work aside and put it back through `AAPP::Rebase` (§2.3); no `git stash` in `Pause.pm`.
* **2026-10-31:** `init` seeds `.plans/plans_road_map.md` and no `state_matrix.md` (`perl-port-rfc.md` §3).
* **2026-10-29:** Takes the setup and release verbs off `@BASH_VERBS` (`P-135`) and reads `aapp.testMode` / `aapp.testWorkers` in `aapp test`; `lib/AAPP/Tests.pm` moves from Out of Bounds to Target Files for that line.
* **2026-10-28:** Aligned module layout with noun-first CLI hierarchy under `lib/AAPP/Runner/`.
* **2026-10-19:** Plan initialized from `pickup.md` and `.plans/pickup/perl-port-rfc.md`.
* **2026-10-19:** Refined technical blueprint and blast radius per `§5.1.4` to include all 11 setup/sync/hook/release bash modules and exact subverbs.
* **2026-10-24:** Refined technical blueprint, implementation references (D7), and execution checklist with exact structured logging telemetry per logging events spec (§4.7) and test matrix (§3.7).


