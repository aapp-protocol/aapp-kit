---
title: Lifecycle Plugin Hooks & Action Plugins Engine
description: Architecture, the machine's and the team's hook registry, dual delivery protocol, exit codes, and lifecycle event matrix.
---

# 🔌 Lifecycle Plugin Hooks & Action Plugins Engine

AAPP provides an extensible, zero-dependency lifecycle hook and action plugin engine. It allows external scripts, linters, quality ratchets (e.g. fallback detectors), remote sync transports, and issue trackers (Jira, Linear, GitHub Issues) to intercept planning events via standard POSIX stdio contracts.

```text
┌────────────────────────────────────────────────────────────────────────┐
│                        AAPP LIFECYCLE ENGINE                           │
│  (pre-freeze, on-freeze, post-freeze, pre-start, on-start,            │
│   post-start, pre-done, on-done, post-done, on-sync, on-pickup, ...)   │
└──────────────────────────────────┬─────────────────────────────────────┘
                                   │
                                   ▼
┌────────────────────────────────────────────────────────────────────────┐
│                     FAIL-CLOSED INTEGRITY CHECK                        │
│   • Read this machine's registry, outside the project (5 columns)      │
│   • Compute the SHA-256 of the script                                  │
│   • Refuse the step when it is not the registered one                  │
└──────────────────────────────────┬─────────────────────────────────────┘
                                   │
                                   ▼
┌────────────────────────────────────────────────────────────────────────┐
│                        DUAL DELIVERY DISPATCH                          │
│   • STDIN: Stream full JSON envelope (event, plan metadata, actor)     │
│   • POSIX ENV: Export AAPP_EVENT, AAPP_PLAN_ID, AAPP_ACTION, etc.      │
│   • Watchdog: Enforce timeout (default 10s) with POSIX subshell timer  │
│   • Mode: 'gate' (exit 1 aborts) vs. 'notify' (exit 1 warns)           │
└────────────────────────────────────────────────────────────────────────┘
```

---

## 1. System Architecture & The Pure Planning Invariant

1. **Pure Planning Invariant**: `.plans/` is reserved strictly for human-readable planning markdown (blueprints, issues, pickup queue, archive ledgers). Executable hook scripts and registry files **never live in `.plans/`**.
2. **The project decides nothing alone**: an agent that meets a gate could rewrite the script, or a registry in the project, to pass. So the registry that runs hooks lies outside the project, and the SHA-256 of each script is compared with it before every run: a changed script does not run, and the step is refused, until a person registers it again.

---

## 2. The Two Hook Registries

| | The machine's registry | The team's registry |
| :--- | :--- | :--- |
| **Where** | `~/.config/aapp/hooks/<project>.tsv`; with a machine install `/etc/aapp/hooks/<project>.tsv`, owned by the user `aapp` | `.agents/hooks/registry.tsv`, in Git |
| **What it does** | Runs the hooks | Runs nothing: it tells the others what to register |
| **Who writes it** | `aapp hooks add` and `remove`; with a machine install through `sudo` | The same commands, which also commit it |

`<project>` is the main checkout's folder name and 12 characters of a hash of its path; linked worktrees share the file, and a moved project needs its hooks registered again. The settings folders of other systems: [15](15-configuration-hierarchy.md#2-system-and-user-policy-files-mainconf).

### Registering a hook
```bash
aapp hooks add .agents/hooks/test-gate.sh event pre-done timeout 900
```
- **It takes the script's hash,** writes the line in the team's registry, commits it in `.agents` with the script when that lies there, then writes this machine's. Push it with `aapp push`.
- **Defaults:** `timeout 10`; `mode notify` for a `post-*` event and `on-pickup`, else `gate`.
- **After every change of the script** run it again; until then the hook is refused.
- **A script on the code branch** that is not committed gives a warning: the others get its hash, not the script. Keep handlers in `.agents/hooks/`: every checkout shares that folder.
- **Removing:** `aapp hooks remove <path> event <event>` takes it out of both registries. Removing a line from the team's registry alone switches nothing off.

With a machine install both need root: `sudo /usr/local/bin/aapp hooks add …`. The project's part runs as the owner of the project's `.git` folder, and the registry is written by the user `aapp`.

### Hooks that arrive with a pull
A change in the team's registry waits for a person:
- **`aapp pull` and `aapp sync`** name each hook that is new, changed or gone, with its command; **`aapp status`** shows a line while the registries differ.
- **Review the script, then** `aapp hooks add` alone registers what this machine lacks or has otherwise: the one command for a new clone, for CI, or after a pull. A script that is not the team's is refused.
- **A step** with a team hook that this machine has not registered is refused; a `post-*` event only warns.
- **`aapp push`** names the hooks the push adds, changes or removes, and a script that was changed and not registered again. It pushes all the same.

### The five columns
Both files are lines of five columns, separated by tabs:

```tsv
# event<TAB>path<TAB>sha256:<hash><TAB>timeout<TAB>mode
pre-freeze	.agents/hooks/migration-guard.sh	sha256:9f3c8e4...	30	gate
post-done	.agents/hooks/archiver.sh	sha256:1a7e2b8...	60	notify
on-sync	.agents/hooks/team-transport.sh	sha256:4d8a1c3...	45	gate
```

1. `event`: a lifecycle event (`pre-freeze`, `post-done`, `on-sync`, …).
2. `path`: the script, relative to the repository, read from the checkout that runs the verb (for `aapp done`, the main checkout, not the plan's worktree).
3. `sha256:<hash>`: the script's checksum; a line without one is refused.
4. `timeout`: seconds, a whole number above 0.
5. `mode`: `gate` (a failure or timeout stops the step), `notify` (it only warns), or, in the machine's registry only, `local` (§11).

Several hooks may be registered for one event; they run in the order of their lines. A malformed line refuses, naming the file and the line.

### Letting reviewers decide
Whoever may push the `agents` branch may propose hooks to the team. To have changes reviewed, keep the kit's branches (`plans`, `agents`, `githooks`) in a repository of their own where only reviewers may push, and name it in [`aapp.remote`](03-configuration-matrix.md#branches-remote--sync). A registry change an agent commits in its clone then stays there.

---

## 3. The Dual Delivery Contract (STDIN JSON + POSIX Environment)

To accommodate both zero-dependency shell scripts and rich polyglot webhook integrations, AAPP dispatches events via **Dual Delivery**:

### 1. JSON Envelope on `stdin`
Handlers receive a structured JSON payload on standard input containing metadata and event-specific context:
```json
{
  "event": "post-done",
  "timestamp": "2026-09-19T21:30:00Z",
  "pid": 12345,
  "actor": "user",
  "repo_root": "/path/to/project",
  "plan": {
    "id": "P-12",
    "file": ".plans/current/P12-lifecycle-hooks.md",
    "status": "⚡ In Development"
  },
  "data": {
    "archive_file": ".plans/done/P12-lifecycle-hooks.md"
  }
}
```

### 2. Exported POSIX Environment Variables
For shell scripts that avoid parsing JSON, standard variables are exported into the handler's execution environment:
* `AAPP_EVENT`: Name of the triggering lifecycle event (e.g. `post-done`).
* `AAPP_PLAN_ID`: Identifier of the associated plan (e.g. `P-12`).
* `AAPP_PLAN_FILE`: Path to the plan blueprint.
* `AAPP_ACTION`: Specific sub-action for composite events (e.g. `push`, `pull`, `sync`).
* `AAPP_REMOTE`: Target remote repository (e.g. `origin`).
* `AAPP_MODE`: Handler mode (`gate` or `notify`).
* `AAPP_TIMEOUT`: Execution timeout in seconds.
* `AAPP_ACTOR`: Current system user executing the command.
* `AAPP_LOCK_LEASES`: Set only while the verb holds plan locks (below): the same records as the payload's `locks`, as JSON, for an `aapp` the handler runs.

### 3. Lent Locks (P-180)
A verb holds a lock on every plan file it writes, from its first write to its commit (`aapp.lockWait` is the wait for another holder). Whenever it calls a hook while holding locks, it lends them to the hook and keeps them:
* **`locks` in the payload:** one record per lock: `domain` (`plans`), `identity` (`<dev>:<ino>` of the file), `token`, `path`, `size`, `mtime`, `lender` (the verb's PID).
* **`AAPP_LOCK_LEASES`:** the same records, on the hook's process only, never in the verb's own environment.
* **An `aapp` the hook runs** writes a lent file at once, as the verb's delegate, without waiting; its commit takes the file as it stands, and it never releases the lock. A file it was not lent is locked as its own. A lent lock that has ended (the verb committed, or is gone) is refused, never replaced by a lock of its own.
* **A direct edit** by the hook is no foreign write: while a lock is lent, every change to its file is the hook's.
* **No third process** can write or commit a lent file while the hook runs; it waits for the verb.
* **After the hook,** the verb reads every locked file fresh and goes on: to its commit, or, when the hook refused, to its rollback.
* **The timeout** of a hook holding lent locks is capped below the locks' maximum age (`AAPP::Paths::lock_max_age` minus a margin); a higher configured timeout is lowered, with a notice.

#### Git hooks of a `.plans` commit (P-254)
Commands that commit in `.plans` take turns through one lock, `plans-index`. Git runs your git hooks (`.githooks/post-commit` and the others) while that lock is held, so an `aapp` in such a hook borrows the locks instead of waiting for them:
* **What it borrows:** the index lock (`AAPP_PLANS_INDEX_LENDER`, the PID of the command that commits) and that command's file locks (`AAPP_LOCK_LEASES`, as above). It commits at once and never releases them. Do not set these variables yourself.
* **It waits for nothing else.** A file or lock held by a third command is refused at once, since that command may itself be waiting for your commit. Run the hook's command again later.
* **Background commands** (`… &`): once the outer command has ended the loan is over, and they queue like any other.
* **Everyone else** waits, up to [`aapp.lockWait`](03-configuration-matrix.md#aapplockwait).
* **A plain `git commit`** is not restricted; it asks for no kit lock and meets only git's own.

| Git hook | A commit in `.plans` made by the hook |
| :--- | :--- |
| `post-commit` | Lands, after the outer commit. |
| `pre-commit`, `commit-msg` | Lands, and git then refuses the outer commit (`cannot lock ref 'HEAD'`), because the branch moved. The hook's file stays staged until `git -C .plans reset -q`. Commit from `post-commit` instead. |

An example for `.githooks/post-commit`, which adds an idea for every new plan. The hook's own commit runs the hook again, so it needs the guard variable:
```bash
if [ -z "$MY_POST_COMMIT" ] && [ "${PWD##*/}" = .plans ]; then
    export MY_POST_COMMIT=1    # the commit below runs this hook again
    case "$(git log -1 --format=%s)" in
        'plan(draft): '*) aapp pickup add "Tell the team" "$(git log -1 --format=%s)" ;;
    esac
fi
```

---

## 4. Exit Code Semantics & Watchdog Timeouts

Handlers communicate their results through standard POSIX process exit codes:

| Exit Code | Gate Mode (`gate`) | Notify Mode (`notify`) | Semantic Meaning |
| :---: | :--- | :--- | :--- |
| `0` | **Pass**: Operation proceeds. | **Pass**: Operation proceeds. | Success / Validated |
| `1` | **Hard Abort**: Lifecycle operation cancelled immediately; stderr streamed. | **Warning**: Diagnostic logged; operation proceeds. | Validation failure or fatal error |
| `2` | **Advisory Warning**: Diagnostic logged; operation proceeds. | **Advisory Warning**: Diagnostic logged; operation proceeds. | Non-fatal check warning |
| `124` | **Hard Abort**: Process terminated by watchdog timeout; operation cancelled. | **Warning**: Timeout logged; operation proceeds. | Watchdog timeout exceeded |
| Other | **Hard Abort**: Treated as Exit Code 1. | **Warning**: Treated as Exit Code 1. | Non-standard failure |

### Subprocess Watchdog
Every handler executes under an automated watchdog timer running in an isolated subshell. If the handler exceeds its configured `timeout`, the watchdog terminates the handler process with `SIGTERM` (followed by `SIGKILL` if unresponsive) and returns exit code 124.

---

## 5. Lifecycle Event Matrix (Unified Lifecycle Taxonomy, P-23)

AAPP wires symmetric pre-mutation quality gates, in-transaction action delegates, and post-mutation observers across all planning and workflow operations:

| Event | Type | Timing | Default Mode | Authority to Stop | Delivered Context (`data`) |
| :--- | :---: | :---: | :---: | :---: | :--- |
| `pre-freeze` | Gate | Pre-mutation | `gate` | **YES** | Plan ID, declared Target Files, proposed blueprint path. |
| `on-freeze` | Action Delegate | In-transaction | `gate` | **YES** | Plan ID, plan file, declared Target Files, as `pre-freeze`; runs after the freeze writes and before the freeze commit (in `freeze-start` before `on-start`). Its plan edits land in the freeze commit; a refusal puts the plan back. |
| `post-freeze` | Observer | Post-commit | `notify` | No | Plan ID, declared Target Files, locked blueprint path. |
| `pre-start` | Gate | Pre-mutation | `gate` | **YES** | Plan ID, declared Target Files, blueprint path. |
| `on-start` | Action Delegate | In-transaction | `gate` | **YES** | Plan ID, declared Target Files, worktree path, branch. Rolls back on non-zero exit (P-54). |
| `post-start` | Observer | Post-commit | `notify` | No | Plan ID, declared Target Files, active buffer / worktree path. |
| `pre-done` | Gate | Pre-mutation | `gate` | **YES** | Plan/mini-plan ID, blueprint path, `type` (`plan`, `group`, `miniplan`, `amendment`, `correction`), commit SHA, recorded commits array, `worktree` (worktree path, empty without one), `files` (changed repo-relative paths). Fires for `aapp done`, `aapp issue close` (mini-plan fix), `land-now` amendment landings and the landing of a correction to an archived plan (`type` `correction`). A gate that treats `amendment` specially should treat `correction` the same way. |
| `on-done` | Action Delegate | In-transaction | `gate` | **YES** | The `pre-done` data plus `integrate` (`squash`, `ff`, `hook`, `manual` or `direct`); runs after the branch lands and before the archive, ledger and issue writes. It may do any of that work itself; tracked plans-worktree files it changes join the done commit. A refusal restores the plan and ledgers and takes the landing back. |
| `post-done` | Observer | Post-commit | `notify` | No | Plan ID, destination archive path in `.plans/done/`, commit SHA, recorded commits array. |
| `post-implemented` / `post-reopened` | Observer | Post-commit | `notify` | No | Plan ID and trigger (`plan commit`, `commit`, `review flag`, `review fix`, `done`, `group add`, `group remove`, `amend deviation`, `amend withdraw`), after the commit that turned the plan `🏁 Implemented` or took it back `⚡ In Development`. |
| `post-abort` | Observer | Post-commit | `notify` | No | Plan ID, archive path in `.plans/aborted/`, reason, worktree, branch, recorded commits array (P-69). |
| `on-integrate` | Action Delegate | In-transaction | `gate` | **YES** | Action delegate (P-55): replaces built-in squash / fast-forward; `plan_id`, `plan_file`, `plan_branch`, `target_branch`, `worktree`. A refusal leaves plan archived; `aapp done <id>` retries. |
| `pre-refine` | Gate | Pre-commit | `gate` | **YES** | Every plan edit, a new plan's `aapp draft` included (kind `draft`): `plan_id` (empty for `pickup` / `issues`), `kind`, `args`, `files` (empty), `r_num`, `why`. A refusal commits nothing; a refused draft writes no plan. |
| `on-refine` | Action Delegate | In-transaction | `gate` | **YES** | Just before the plans commit of a plan edit or draft: `plan_id`, `kind`, `args`, `files`, `r_num`, `why`. It may edit the plan (through `aapp`, with the verb's leases): its edits land in the same commit. A refusal commits nothing (a remote record that must succeed); a refused draft's writes are put back. |
| `post-refine` | Observer | Post-commit | `notify` | No | After the plans commit of a plan edit or draft: `plan_id`, `kind`, `args`, `files`, `r_num`, `why`, `commit`. `r_num` and `why` name the R-line a strict-mode join wrote (`""` when none). Logging, notifications, remote records. |
| `post-pause` | Observer | Post-stash | `notify` | No | Pause reason, dirty worktree inventory, pause buffer path. |
| `post-resume` | Observer | Post-restore | `notify` | No | Restored plan ID, restored worktree count, drift detected. |
| `pre-sync` | Gate | Pre-network | `gate` | **YES** | Action (`push`/`pull`/`sync`), remote, worktrees. |
| `on-sync` | Action Delegate | In-transport | `gate` | **YES** | Action, remote, worktrees (transports remote state). |
| `post-sync` | Observer | Post-transport | `notify` | No | Action, remote, worktrees, transport result. |
| `pre-pickup`, `post-pickup` | Gate, Observer | Around a pickup command | `gate`, `notify` | `pre-pickup` only | The pickup command and its arguments ([09](09-event-telemetry.md)). |
| `on-pickup` | Action Delegate | Before a pickup commit and before `pickup list` | `notify` | No | `command`, `event` (the pickup command). Its handlers bring ideas into `pickup.md` (from a web form, a tracker, private material in `.plans/pickup/`); the lines join the command's commit, or on `list` a `pickup(pull): <n> ideas` commit. A failure, or a line `pickup commit`'s checks refuse, puts the file back with one warning; the command goes on. |
| `pre-release`, `on-release`, `post-release` | Gate, Action Delegate, Observer | Around `aapp release` | `gate`, `gate`, `notify` | `pre-release`, `on-release` | Tag, version, previous version, bump; `on-release` changes the version files and rolls back on failure. |
| `post-restore` | Observer | Post-commit | `notify` | No | The restored plan ([09](09-event-telemetry.md)). |
| `post-ai-mode` | Observer | Post-config | `notify` | No | The AI attribution settings as they now are. |
| `post-note-<status\|stage\|push\|pull>` | Observer | After the note command | `notify` | No | Message hash, buffer path, ref, remote. |
| `post-companion-<add\|remove\|status\|push>` | Observer | After the companion command | `notify` | No | Companion name, mode, path. |

`aapp hooks events` prints the whole catalog; `hooks add`, `hooks remove` and `hooks test` accept only its events.

### Shaping New Plans
The plan template is the kit's own (`templates/documents/plan-template.md`, read in place and replaced by every `aapp install`); a project never edits it. To give every new plan a project's own shape, such as an extra section, register an `on-refine` handler and act when `kind` is `draft`: `files[0]` is the new plan, and the handler edits it through `aapp` with the leases the draft lends it. The edit lands in the draft's commit. A project's own rules for agents belong in `.agents/PROJECT.MD`.

---

## 6. Reference Samples & CLI Discovery

AAPP ships browsable, production-grade reference examples for action plugins and lifecycle hooks under `examples/` (`examples/plugins/`, `examples/hooks/`).

### 1. The `.sample` Invariant
Mirroring Git's canonical `.git/hooks/*.sample` pattern, all reference scripts and provider mocks strictly carry the `.sample` extension (e.g. `run.sample`, `on-done-sync.sh.sample`).
- **Resolver Filtering**: `resolve_plugin_entrypoint` explicitly ignores `*.sample` files, ensuring that reference samples cannot be executed by accident even if marked executable.
- **Hook Registry Audit**: If a `.sample` script is registered, `aapp hooks list` audits it with an advisory `⚠️  INERT SAMPLE` badge.

### 2. Centralized Storage & Project Isolation
Samples are preserved centrally in `~/.local/share/aapp-kit/examples/` (`$SHARE_DIR/examples/`) and refreshed on each upgrade via `aapp upgrade`. Samples are never extracted into adopter projects by default during `aapp init`, protecting AI agent context windows from token bloat.

### 3. Dynamic CLI Discovery
Run `aapp plugins list` and `aapp hooks list` to discover available samples:
- `aapp plugins list`: Lists kit plugins and local plugins in `.agents/skills/`.
- `aapp hooks list`: Displays registered lifecycle hooks (the timing taxonomy when none is registered) and available reference hook samples.

### The Shipped Samples

| Sample | Kind | What it does |
| :--- | :--- | :--- |
| `examples/hooks/test-gate.sh.sample` | `pre-done` gate | Refuses `aapp done` unless your test command passes (§7) |
| `examples/hooks/fallback-ratchet.sh.sample` | `pre-freeze` gate | Refuses a freeze when the plan's code adds legacy fallbacks (deprecated aliases, dual-syntax patterns) not listed in its §2 Fallback Inventory |
| `examples/hooks/on-done-sync.sh.sample` | `post-done` observer | Pushes the planning worktrees after a plan is archived |
| `examples/hooks/on-release.sh.sample` | `on-release` handler | Writes the new version into your project's files during `aapp release`; receives `AAPP_RELEASE_VERSION`, `AAPP_RAW_VERSION`, `AAPP_PREVIOUS_VERSION`, `AAPP_VERSION_BUMP` and the same as JSON |
| `examples/hooks/event-logger.sample` | observer for any event | Appends every event to a JSON Lines log (§8) |
| `examples/hooks/registry.tsv.sample` | registry | A team's registry (§2) with lines for the hooks above |
| `examples/plugins/hello-tool/` | action plugin | The smallest plugin: a command `aapp hello-tool` (§10) |
| `examples/plugins/aapp-planid/` | provider | Hands Plan ID allocation to a program outside the repository ([18. Plan ID Allocation](18-plan-id-allocation.md)) |
| `examples/plugins/aapp-issue-tracker/` | provider | A local issue tracker showing the tracker protocol ([07. Issue Protocol](07-issue-protocol.md)) |
| `examples/plugins/aapp-issue-branch/` | plugin | Says on which branch an issue's fix lands ([07](07-issue-protocol.md)) |
| `examples/plugins/aapp-issue-note-filter/` | plugin | Filters an issue's description and notes before they are shown ([07](07-issue-protocol.md)) |

### 4. Adopting a Sample
To activate a sample, copy it into place and strip the `.sample` suffix:
```bash
# Adopt custom action plugin:
cp -r ~/.local/share/aapp-kit/examples/plugins/hello-tool .agents/skills/hello-tool
mv .agents/skills/hello-tool/run.sample .agents/skills/hello-tool/run
chmod +x .agents/skills/hello-tool/run

# Adopt lifecycle hook:
cp ~/.local/share/aapp-kit/examples/hooks/on-done-sync.sh.sample .agents/hooks/on-done-sync.sh
chmod +x .agents/hooks/on-done-sync.sh
aapp hooks add .agents/hooks/on-done-sync.sh event post-done timeout 30
```

---

## 7. Requiring Green Tests on `done` (Test Gate)

`examples/hooks/test-gate.sh.sample` is a `pre-done` gate that runs your test command and refuses `aapp done` unless it passes:
```bash
cp ~/.local/share/aapp-kit/examples/hooks/test-gate.sh.sample .agents/hooks/test-gate.sh
chmod +x .agents/hooks/test-gate.sh
# Set TEST_CMD in the script (npm test, pytest -q, cargo test, …), then:
aapp hooks add .agents/hooks/test-gate.sh event pre-done timeout 900
```
- **Where it runs:** a handler starts in the folder of the command that triggered it. The sample `cd`s to the plan's worktree when it has one (the payload's `worktree`), else to the repository root, so it tests the plan's code. A single checkout with uncommitted tracked changes is refused: the tests must run on committed code.
- **Which tools it calls:** `TEST_CMD` runs the project's own tools from that checkout (`npm test`, `./gradlew test`, `./scripts/test.sh`), never a globally installed copy of them: a global copy tests its own code, not the plan's.
- **A gate of your own:** follow the same rule: the handler lives in `.agents/hooks/`, reads `worktree` from the payload, `cd`s there (the repository root when it is empty) before any check, and calls the project's tools from there.
- **Docs-only plans:** set `DOCS_PATHS` to the patterns naming your documentation, and `DOCS_TEST_CMD` to a shorter command (link and path checks, say). When every file the plan's recorded commits change matches, the gate runs `DOCS_TEST_CMD` instead of `TEST_CMD`. A pattern ending in `/` matches every file below that folder from the repository root (`docs/` matches `docs/a.md`, not `lib/docs/a.md`); one without `/` matches top-level files only, as a glob (`*.md`); one with `/` inside names that one file (`templates/seeds/AGENTS.md`). When the files can't be listed, the gate runs `TEST_CMD` and says why. Empty `DOCS_PATHS` (the default) always runs `TEST_CMD`.
- **Refusals:** a failing command, an empty `TEST_CMD`, `DOCS_PATHS` set with an empty `DOCS_TEST_CMD`, or the registered timeout.
- **Changing the command** changes the script's SHA-256: run the same `aapp hooks add` line again; until then `aapp done` is refused.

---

## 8. Lifecycle Event Telemetry & Logging

`examples/hooks/event-logger.sample` provides a zero-dependency reference observer hook that logs structured JSON envelopes across all kit lifecycle events to an out-of-repo append-only JSONL file.

```bash
cp ~/.local/share/aapp-kit/examples/hooks/event-logger.sample .agents/hooks/event-logger
chmod +x .agents/hooks/event-logger

# Register event-logger as an observer (a post-* event runs in notify mode)
aapp hooks add .agents/hooks/event-logger event post-done
```

- **Out-of-Repo Storage Guarantee**: By default, logs write to `aapp_events.jsonl` in the common Git directory, remaining completely out of the working tree so file writes never dirty the workspace or trip blast-radius guards.
- **Configurable Destination**: the `AAPP_LOG_FILE` environment variable names another file.
- **Not the kit's log**: the kit logs every handler run itself, in `/var/log/aapp/kit.log` with a machine install, else in `aapp.log` in the Git directory, set on the first run ([`aapp.logFile`](03-configuration-matrix.md#aapplogfile)).
- **Universal 2-Key Invariant**: Every event payload under `data` consistently carries `command` and `event` keys.
- **Contract Reference**: For the formal envelope schema, field definitions, and payloads across all 14 lifecycle events, see [Event Telemetry Specification](09-event-telemetry.md).

---

## 9. Hook and Plugin Commands

| Command | What it does |
| :--- | :--- |
| `aapp hooks list` | The hooks registered on this machine: event, path, mode and timeout, and whether each script exists, is executable and still has the registered SHA-256. Then the reference samples. |
| `aapp hooks events` | The catalog of lifecycle events (§5). |
| `aapp hooks test <event> [ <plan-id> ]` | A dry run of the handlers registered for `<event>` (§9.1), showing their output, exit codes and timeouts. The event must be in the catalog. |
| `aapp hooks add <path> event <event> [ timeout <seconds> ] [ mode <gate\|notify> \| local ]` | Registers a script, or registers it again after a change (§2); `local` for yourself alone (§11). |
| `aapp hooks add` | Registers what the team's registry has and this machine lacks or has otherwise (§2). |
| `aapp hooks remove <path> event <event>` | Takes the hook out of both registries; the script stays. |
| `aapp plugins list` | The kit's reserved plugin names (installed or not), then your own plugins in `.agents/skills/` with the entrypoint each one resolves to. |

`aapp hooks` or `aapp plugins` alone answers one line: its words and `see 'aapp help hooks'` (or `plugins`). During a plugin step, `hooks list`, `hooks events` and `plugins list` run; the other words are refused.

Example audit:
```text
🪝 AAPP Lifecycle Hooks (~/.config/aapp/hooks/my-app.3fa91c0b72de.tsv)
  • pre-freeze   -> .agents/skills/migration-guard/scripts/check.sh      [gate, 30s] (✅ VALID)
  • post-done    -> .agents/skills/archiver/scripts/push.sh              [notify, 60s] (✅ VALID)
```

### 9.1 Dry runs: `aapp hooks test`

`aapp hooks test <event>` runs the event's handlers as a dry run. Only this command sets the two signals; a real lifecycle event never carries them:
- `"dry_run": true` in the payload's `data`;
- `AAPP_DRY_RUN=1` in the handler's environment.

The handler contract on a dry run:
- **Change nothing:** no file writes, commits, network calls or notifications.
- **Say what it would do:** one line is enough.
- **Exit as it would for real:** 0 passes, non-zero vetoes, so the test shows the gate's real decision. A check that only reads runs as usual.

A handler that ignores the signals acts for real; the command says so after every run.

Shell:
```bash
#!/usr/bin/env bash
payload="$(cat)"
if [ "${AAPP_DRY_RUN:-}" = "1" ]; then
    echo "[deploy] Dry run: would deploy ${AAPP_PLAN_ID:-the plan}."
    exit 0
fi
./scripts/deploy.sh
```

Perl:
```perl
#!/usr/bin/env perl
use strict; use warnings;
my $payload = do { local $/; <STDIN> };
if ( ( $ENV{AAPP_DRY_RUN} // '' ) eq '1' ) {
    print "[notify] Dry run: would post the event to the team channel.\n";
    exit 0;
}
system( 'curl', '-fsS', '--data-binary', $payload, $ENV{TEAM_HOOK_URL} ) == 0 or exit 1;
```

The shipped samples (§6) honour `AAPP_DRY_RUN`.

---

## 10. Plugins as Commands

An action plugin in `.agents/skills/<name>/` is also a command: `aapp <name> [args…]` runs it when `<name>` is not one of the kit's verbs. The entrypoint is found in this order, whatever the language:
1. `run` or `<name>` (an executable without extension)
2. `scripts/run` or `scripts/<name>`
3. `<name>.*` or `run.*` (`.py`, `.sh`, `.js`, `.rb`, …)
4. the same names under `scripts/`

`.sample` files are never run. The kit hands over with `exec`: arguments, input, output and the exit code are the plugin's own. Plugin protocol: [06. Action Plugin Protocol](06-plugin-protocol.md).

---

## 11. Hooks of Your Own (`local`)

A hook for yourself, which the team neither sees nor gets:

```bash
aapp hooks add ~/bin/desktop-notify.sh event post-done local
```

- **On this machine only:** nothing is committed, and the script may lie outside the project. It needs `sudo` with a machine install, like every hook.
- **It observes:** it can log, notify or play a sound, but never stops a step. `on-*` events are refused, `on-pickup` apart.
- **Its hash counts too:** after a change it does not run until you add it again; the step goes on with a warning.
- **Switching them off:** with [`aapp.allowLocalHooks`](03-configuration-matrix.md#aappallowlocalhooks) `false` they stay registered and do not run, as `aapp hooks list` says. With a machine install only the system `main.conf` sets it.

### On a build runner
A fresh runner has no registry, so a team hook is refused there until it is registered: run `aapp hooks add` once after the checkout.

---

## 🧭 Continuous Navigation
- 📖 [Technical Manual](../../MANUAL.md)
- 🍳 [Cookbook Catalog](../../COOKBOOK.md)
- 🏠 [Repository Overview](../../README.md)
