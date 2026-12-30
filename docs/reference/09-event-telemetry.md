---
title: Event Telemetry
description: The event envelopes and payloads emitted to registered observer hooks on lifecycle mutations, field by field.
category: reference
---

# Event Telemetry

The kit emits structured telemetry to registered observer hooks (mode `notify` or `local`) whenever lifecycle mutations occur. Telemetry is pumped to standard input of registered hooks as a uniform JSON envelope containing repository context and action data.

Observer hooks allow teams to track planning progress, audit commit attribution, ship real-time event logs to centralized collectors, or update external dashboards without polluting the Git workspace or interfering with git pre-commit quality gates.

## The rules

- **Standard Input Delivery.** Handlers receive standard input holding exactly one JSON envelope containing the event metadata and payload. The hook execution runs under the timeout it was registered with (default 10 seconds).
- **Non-Blocking Observers.** Observer hooks run in `notify` or `local` mode; non-zero exit codes log an advisory notice but never block or roll back kit operations.
- **Universal 2-Key Invariant.** Every event's `data` payload consistently carries `command` (the subsystem) and `event` (the lifecycle action), enabling uniform ingestion, filtering, and indexing across downstream log processors.
- **Out-of-Repo Logging.** Observer hooks should record events strictly outside the Git-tracked workspace (for example, in `.git/aapp_events.jsonl` or an external logging directory) to preserve repository portability and prevent write-guard refusals.
- **Shapes & Values.** All strings are UTF-8. Times are UTC ISO-8601 (`YYYY-MM-DDTHH:MM:SSZ`). Repository paths are relative to repository root, except `repository.root` which names the absolute path of the checkout.
- **Unified Issue Telemetry.** All issue state transitions emit a single observer event, `post-issue`, using the `command: "issue"` and `event: "<action>"` model aligned with kit plugins.
- **Dry Runs.** `aapp hooks test <event>` adds `"dry_run": true` to `data` and sets `AAPP_DRY_RUN=1` in the handler's environment; nothing else sets them. A handler on a dry run changes nothing, says what it would do and exits as it would for real ([04 §9.1](04-plugin-and-hook-engine.md#91-dry-runs-aapp-hooks-test)). A logging observer prints the line it would write instead of writing it.

## The objects

### `envelope`
The outer wrapper delivered to `stdin` on every lifecycle hook dispatch.

| Field | Type | Holds |
| :--- | :--- | :--- |
| `version` | string | `"1.0"` |
| `event` | string | the dispatched hook name (e.g. `"post-commit"`, `"post-issue"`) |
| `timestamp` | time | UTC ISO-8601 timestamp of the dispatch |
| `actor` | string | author identity, defaults to `"developer"` or `$AAPP_ACTOR` |
| `repository` | object | project repository context, below |
| `data` | object | event-specific data payload, below |
| `extra` | object | reserved extensible metadata object, always `{}` |

### `repository`
Context describing the local repository checkout.

| Field | Type | Holds |
| :--- | :--- | :--- |
| `root` | string | absolute path of the repository root |
| `branch` | string | current Git branch name or `"detached"` |
| `remote` | object or `null` | remote origin information, below; `null` without a remote |

### `repository.remote`

| Field | Type | Holds |
| :--- | :--- | :--- |
| `name` | string | the remote's name (e.g. `"origin"`) |
| `url` | string | the remote URL, credentials stripped |

---

## Lifecycle Observer Payloads (`data`)

### 1. `post-freeze`
Dispatched when a blueprint's design and blast radius are locked.

| Field | Type | Holds |
| :--- | :--- | :--- |
| `command` | string | `"plan"` |
| `event` | string | `"freeze"` |
| `plan_id` | string | the frozen Plan ID |
| `plan_file` | string | relative path to the blueprint |

### 2. `post-start`
Dispatched when a plan is activated into active development (`⚡ In Development`).

| Field | Type | Holds |
| :--- | :--- | :--- |
| `command` | string | `"plan"` |
| `event` | string | `"start"` |
| `plan_id` | string | the activated Plan ID |
| `plan_file` | string | relative path to the blueprint |
| `worktree` | string | path to the dedicated worktree, or `"none"` |
| `branch` | string | branch name cut for development, or `"none"` |

### 3. `post-refine`
Dispatched after the plans commit of a plan edit, a new plan's draft included (kind `draft`). One payload for every kind.

| Field | Type | Holds |
| :--- | :--- | :--- |
| `command` | string | `"plan"` |
| `event` | string | `"refine"` |
| `plan_id` | string | the refined Plan ID (for a draft, the new plan's) |
| `kind` | string | refinement kind (e.g. `"draft"`, `"message"`, `"slug"`, `"group"`) |
| `args` | list | arguments passed to the refine operation (for a draft, its arguments as given) |
| `files` | list | every path the commit holds |
| `r_num` | string | the R-line a strict-mode `group add` wrote into its group's ledger (`"R7"`); `""` when none (a draft never writes one) |
| `why` | string | that addition's text; `""` when no R-line was written |
| `commit` | string | short SHA of the refinement commit |

### 4. `post-done`
Dispatched after an implemented plan is archived to `.plans/done/`.

| Field | Type | Holds |
| :--- | :--- | :--- |
| `command` | string | `"plan"` |
| `event` | string | `"done"` |
| `plan_id` | string | the archived Plan ID |
| `plan_file` | string | relative path to the archived blueprint |
| `commit_hash` | string | final commit SHA recorded for the plan |
| `commits` | list | list of commit SHAs belonging to this plan |
| `worktree` | string | relative worktree path, or `"none"` |

### 5. `post-abort`
Dispatched when an active plan is abandoned and relocated to `.plans/aborted/`.

| Field | Type | Holds |
| :--- | :--- | :--- |
| `command` | string | `"plan"` |
| `event` | string | `"abort"` |
| `plan_id` | string | the aborted Plan ID |
| `plan_file` | string | relative path in `aborted/` |
| `reason` | string | explanation recorded for the abort |
| `worktree` | string | worktree path removed, or `""` |
| `branch` | string | branch removed, or `""` |
| `commits` | list | unmerged commits recorded in the plan |

### 6. `post-active`
Dispatched when the active plan execution pointer buffer is updated.

| Field | Type | Holds |
| :--- | :--- | :--- |
| `command` | string | `"plan"` |
| `event` | string | `"active"` |
| `action` | string | `"set"`, `"swap"`, or `"clear"` |
| `active_plan` | string | newly designated Plan ID, or `"none"` |
| `previous_plan` | string | previously active Plan ID, or `"none"` |

### 7. `post-tdd`
Dispatched when test-driven development failure sections are injected into a blueprint.

| Field | Type | Holds |
| :--- | :--- | :--- |
| `command` | string | `"plan"` |
| `event` | string | `"tdd"` |
| `plan_id` | string | the target Plan ID |
| `plan_file` | string | relative path to the blueprint |

### 8. `post-commit`
Dispatched after `aapp commit` records a code commit in the active plan.

| Field | Type | Holds |
| :--- | :--- | :--- |
| `command` | string | `"commit"` |
| `event` | string | `"record"` |
| `plan_id` | string | Plan ID the commit was bound to |
| `commit_sha` | string | short SHA of the code commit |
| `subject` | string | commit subject line |
| `worktree` | string | checkout or worktree path where commit was created |
| `agent` | string | AI agent name, or `""` |
| `vendor` | string | AI vendor name, or `""` |
| `model` | string | AI model ID, or `""` |

### 9. `post-issue`
Unified observer hook dispatched across all issue operations and transitions.

| Operation | `event` | Additional Fields in `data` |
| :--- | :--- | :--- |
| Log | `"log"` | `issue_id` (string), `sev` (string), `type` (string), `symptom` (string), `files` (list) |
| Queue | `"queue"` | `issue_id` (string), `level` (string: `"urgent"`, `"normal"`, `"low"`) |
| Unqueue | `"unqueue"` | `issue_id` (string) |
| Fix | `"fix"` | `issue_id` (string), `worktree` (string), `branch` (string) |
| Close | `"close"` | `issue_id` (string), `commit_sha` (string), `summary` (string) |
| Hotfix | `"hotfix"` | `issue_id` (string), `blocked_plan` (string), `files` (list) |
| Abort | `"abort"` | `issue_id` (string), `reason` (string) |
| Commit | `"commit"` | `issue_ids` (list), `commit_sha` (string) |
| Branch | `"branch"` | `issue_id` (string), `branch` (string), `commit_sha` (string) |
| Note | `"note"` | `issue_id` (string), `author` (string), `date` (string) |

### 10. `post-pause`
Dispatched after `aapp pause hold` pauses the project.

| Field | Type | Holds |
| :--- | :--- | :--- |
| `command` | string | `"pause"` |
| `event` | string | `"pause"` |
| `reason` | string | pause reason or description |
| `shared` | boolean | `true` if paused with shared lock file |

### 11. `post-resume`
Dispatched after normal velocity is restored by `aapp pause resume`.

| Field | Type | Holds |
| :--- | :--- | :--- |
| `command` | string | `"pause"` |
| `event` | string | `"resume"` |
| `restored_count` | number | count of worktree stashes restored |
| `drift_found` | number | count of worktrees with detected drift |

### 12. `post-sync`
Dispatched after worktree synchronization completes with remote.

| Field | Type | Holds |
| :--- | :--- | :--- |
| `command` | string | `"sync"` |
| `event` | string | `"sync"` |
| `action` | string | transport action (e.g. `"pull_push"`, `"pull"`, `"push"`) |
| `remote` | string | remote repository name |
| `worktrees` | list | list of worktrees synchronized |

### 13. `pre-pickup` and `post-pickup`
Observer and gate lifecycle hooks dispatched across pickup operations (`list`, `categories`, `add`, `edit`, `delete`, `draft`, `commit`).

#### `pre-pickup` (Gate)
Dispatched before mutating operations (`add`, `edit`, `delete`, `draft`, `commit`). Non-zero exit vetoes the operation.

| Field | Type | Holds |
| :--- | :--- | :--- |
| `command` | string | `"pickup"` |
| `event` | string | action name (`"add"`, `"edit"`, `"delete"`, `"draft"`, `"commit"`) |
| `args` | list | command line arguments passed to the action |

#### `post-pickup` (Observer)
Dispatched after any pickup operation completes.

| Operation | `event` | Additional Fields in `data` |
| :--- | :--- | :--- |
| List | `"list"` | `shown` (number), `total` (number) |
| Categories | `"categories"` | `total_categories` (number) |
| Add | `"add"` | `commit` (string SHA), `idea` (object: `date`, `title`, `file`, `description`) |
| Edit | `"edit"` | `commit` (string SHA), `idea` (object) |
| Delete | `"delete"` | `commit` (string SHA), `idea` (object) |
| Draft | `"draft"` | `target` (string: `"plan"` or `"issue"`), `commit` (string SHA), `plan_id` or `issue_id` |
| Commit | `"commit"` | `commit` (string SHA), `message` (string) |

### 14. `post-amend`
Dispatched after each step of the amend lifecycle: an `aapp amend` action's plans commit (`request`, `archived`, `approve`, `refuse`, `withdraw`, `decision`, `deviation`), and an amendment's landing (`land`: an R request's `land-now`, or a correction to an archived plan). The log records the same fields as the event `amend` with the step as its name.

| Field | Type | Holds |
| :--- | :--- | :--- |
| `command` | string | `"amend"` |
| `event` | string | the step (`"request"`, `"archived"`, `"approve"`, `"refuse"`, `"withdraw"`, `"decision"`, `"deviation"`, `"land"`) |
| `plan_id` | string | the plan named in the command (for a landing, the requester of an R, the archived plan of a C) |
| `ledger` | string | the plan whose ledger holds the line (the group plan, the plan itself, or the archived plan) |
| `record` | string | the kind of the line acted on: `"request"`, `"decision"`, `"deviation"`, `"correction"` |
| `record_id` | string | its number as the ledger writes it: `"R7"`, `"R7..R9"` for a range approval, `"D4"`, `"DEV-2"`, `"C1"` |
| `answers` | string | on `decision` only: the request it applies (`"R70"`), or `""` |
| `by` | string | the requester, or the approver for `approve` and `refuse` |
| `reason` | string | the reason given (`"land-now"` or `"with done"` for a request's `approve`) |
| `file` | string | the file requested or named (a correction's paths, `", "`-separated), or `""` |
| `branch` | string | on `land` only: where it landed (the ledger plan's parent for an R, the development branch for a C) |
| `landed` | string | on `land` only: the landed code commit's short SHA |
| `commit` | string | the plans commit's short SHA (on `land`, the commit that records the landing) |

### 15. `pre-group` and `post-group`
Dispatched around the `aapp group` words without lifecycle events of their own (`info`, `next`, `check`, `spec`, `refresh`, `list`, `add`, `order`, `remove`): `pre-group` is a gate (a refusing handler stops the word before any write), `post-group` an observer after it succeeded. The log records the event `group` with the word as its name. `group draft`, `start` and `done` keep their own events (`post-refine` of kind `draft`, `pre-start` / `post-start`, `pre-done` / `post-done`).

| Field | Type | Holds |
| :--- | :--- | :--- |
| `command` | string | `"group"` |
| `event` | string | the word (`"info"`, `"add"`, …) |
| `args` | list | the word's arguments as given |
| `group`, `plan_id`, `position`, `r_num`, `text` | string | `post-group` for `add`: the group, the plan added, its position (`"top"`, `"before P-12"`, …), the R-line a strict-mode addition wrote (`""` when none) and its text; `order` carries `group`, `plan_id`, `position`, `remove` `group`, `plan_id`, `refresh` `group`, `commit` (`""` when nothing changed) |

### 16. `post-implemented` and `post-reopened`
Dispatched after the commit that turned a plan `🏁 Implemented` (`post-implemented`) or took it back `⚡ In Development` (`post-reopened`). The log records `plan.implemented` and `plan.reopened` with `plan_id` and `trigger`.

| Field | Type | Holds |
| :--- | :--- | :--- |
| `command` | string | `"plan"` |
| `event` | string | `"implemented"` or `"reopened"` |
| `plan_id` | string | the plan that switched (a group, for a member's `done`) |
| `trigger` | string | the command that switched it: `"plan commit"`, `"commit"`, `"review flag"`, `"review fix"`, `"done"`, `"group add"`, `"group remove"`, `"amend deviation"`, `"amend withdraw"` |

---

## The Kit's Log

The kit logs its own messages and events, apart from any handler: in `/var/log/aapp/kit.log` with a machine install, one file for all repositories and users, else in `aapp.log` in the repository's Git directory ([`aapp.logFile`](03-configuration-matrix.md#aapplogfile)).

```text
2026-12-29T22:32:33Z agent-planning-kit.3fa91c0b72de lorand 2240878 [ NOTICE ] [ plan:commit ] P-268 committed (451f0070)
2026-12-29T22:32:33Z agent-planning-kit.3fa91c0b72de lorand 2240878 [ EVENT  ] {"timestamp":"2026-12-29T22:32:33Z", …}
```

- **The first four fields** hold no space: the time (UTC), the repository, the user, the process.
- **The repository** is the main checkout's folder name and 12 characters of a hash of its path, so two copies of one name differ; linked worktrees share it. `-` outside a repository.
- **The rest** is the tag, then the command and message as printed, without emoji, or an event's JSON.
- **One entry is one line:** a line break in a message is written as `\n`. Each is written at once under a lock (`flock`), so many processes can log at the same time.

### A hook's entry
Each hook of a step is logged as an event with `command` `hook` and `event` `dispatch`: `name` (the script), `step` (the lifecycle event), `mode` (`gate`, `notify` or `local`), `status`, and `called`. One that ran has `called` 1 and its `exit`; one that did not has `called` 0 and a `skip_reason`:

| `skip_reason` | Why it did not run |
| :--- | :--- |
| `sha_mismatch` | the script changed after it was registered |
| `missing` | the script is not there |
| `not_executable` | the script is not executable |
| `not_registered` | the team's registry has it, this machine has not registered it |
| `local_disabled` | `aapp.allowLocalHooks` is `false` |
| `none_registered` | the step has no hook; `name` is empty |

### On a machine install
- **Who writes it:** the members of the group `aapp`; `sudo ./aapp install` adds you, which counts from your next login. For another user: `sudo usermod -aG aapp <user>`. Anyone else gets one warning per command, and nothing is logged.
- **What it proves:** `aapp` writes with the rights of the user who runs it, so a member's shell can write the file too. For a log that can only grow: `sudo chattr +a /var/log/aapp/kit.log` (then rotation must lift it).
- **Rotation**, in `/etc/logrotate.d/aapp`; the file is opened for each entry, so nothing needs a restart:
  ```text
  /var/log/aapp/kit.log {
      weekly
      rotate 12
      compress
      missingok
      create 0660 root aapp
  }
  ```

**Settings on this page:** [Hooks & Plugins](03-configuration-matrix.md#hooks--plugins) · [Logging](03-configuration-matrix.md#logging)

---

## 🧭 Continuous Navigation
- 📖 [Technical Manual](../../MANUAL.md)
- 🍳 [Cookbook Catalog](../../COOKBOOK.md)
- 🏠 [Repository Overview](../../README.md)
