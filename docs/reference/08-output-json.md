---
title: JSON Output
description: The JSON documents `aapp status json` and `aapp issue list json` print, field by field, for scripts and web pages built on them.
category: reference
---

# JSON Output

`aapp status` and `aapp issue list` print a terminal layout for people. With the bare token `json` they print the same records as one JSON document for scripts: a web CMS building its pages, a dashboard, a bot. Every command answers the same way through one renderer ([A command's document](#a-commands-document)), and a failed run, an unknown command included, prints the [error document](#error-document). `json` is read only as the last argument (or before `quiet`). The fields on this page are a contract. A test keeps this page equal to the code.

```bash
aapp status json
aapp issue list json          # the first 20 issues
aapp issue list all json      # every open issue
```

## The rules

- **Stream.** Standard output always holds exactly one JSON object and nothing else: the document, or, when the run fails, the [error document](#error-document). The exit code says which: 0, or non-zero. The run never waits for input. Standard error carries only the steps and progress a command prints as it runs; a failed run's message is in the error document, not repeated there.
- **Warnings.** Whatever a run says on the way, a tracker that did not answer, a drifted template, a file a pickup idea names that is not here, is a line on standard error (`[ WARN ]` for a warning), as `aapp.verbosity` lets it print. A run that warned still exits 0: its `state` is `warning`, so a reader checks `state` every time.
- **Shape.** UTF-8, indented by 2 spaces, the keys in the order of the tables below. Every field listed is always present: an unknown or absent value is `null`, an empty list `[]`.
- **Values.** Field names are `snake_case`. Enumerations are lowercase slugs (`under-review`, `medium`, `urgent`). Dates are `YYYY-MM-DD`; times are UTC ISO 8601 (`2026-10-16T12:04:11Z`). Ids keep their prefix (`#155`, `P-88`). Text fields hold the source text verbatim: inline Markdown as written, never wrapped or cut, no emoji added by the kit.
- **Paths.** Every path is relative to the repository root, except `repository.root` and the folders that may live outside the repository: `hooks list` (`samples.dir`) and `plugins list` (`skills`, `samples.dir`) give their absolute paths. Set `aapp.jsonLocalPath false` to write `repository.root` as `null`, so that a published document names no local path.
- **Limits.** `aapp status json` lists the items the briefing lists (`aapp.statusItemsMax`, default 5, for Shipped and Pickup), their text whole; `more`, `unqueued` and `total` count the rest. `aapp issue list json` keeps the verb's own cap: `<n>`, `all`, default 20.
- **Versions.** `version` is the contract's version. Adding a field keeps it; renaming, removing or retyping a field raises it.

## The objects

Each table lists an object's fields in their order. The heading names where the object is found.

### `envelope`
The top of both documents.

| Field | Type | Holds |
| :--- | :--- | :--- |
| `version` | string | `"2.0"` |
| `command` | string | `"status"` or `"issue list"` |
| `generated_at` | time | when the document was made |
| `repository` | object | the project, below |
| `state` | string | how the run ended: `notice` (a clean success), `warning` (a step warned and the command went on; exit 0) or `error` (the error document) |

### `repository`

| Field | Type | Holds |
| :--- | :--- | :--- |
| `remote` | object or `null` | the remote `aapp.remote` names (default `origin`); `null` without one |
| `branch` | string or `null` | the checkout's branch; `null` when detached |
| `root` | string or `null` | the checkout's absolute path; `null` with `aapp.jsonLocalPath false` |

### `repository.remote`
What identifies the project on every machine.

| Field | Type | Holds |
| :--- | :--- | :--- |
| `name` | string | the remote's name |
| `url` | string | its URL, any credentials removed |

### `issue`
One issue, the same in both documents.

| Field | Type | Holds |
| :--- | :--- | :--- |
| `id` | string | `"#155"`; a tracker's key: `"#PROJ-101"` |
| `severity` | string | `critical`, `high`, `medium`, `low` |
| `type` | string | the type token, as written (`"CLI"`) |
| `status` | string | `incubated`, `planned`, `in-progress` |
| `logged` | date | when it was logged |
| `location` | string | the Location cell, as written |
| `symptom` | string | the symptom, verbatim |
| `plan` | string or `null` | the plan that fixes it |
| `blocks` | string or `null` | the plan it blocks (a hotfix's) |
| `queue` | object or `null` | its place on the work queue, below; `null` when not queued |
| `branch` | string or `null` | the branch its fix lands on; `null` for the development branch |
| `offline` | boolean | `true` when staged in `.offline` |
| `tracker` | object or `null` | what a provider calls it, below |
| `notes` | number or `null` | how many entries (the description and each note) it has; `null` where a provider keeps them. Their text is never in a document |

### `issue.queue`

| Field | Type | Holds |
| :--- | :--- | :--- |
| `section` | string | `blockers` or `queued` |
| `level` | string or `null` | `urgent`, `normal`, `low`; `null` for a plan blocker |
| `queued` | date or `null` | when it was queued |

### `issue.tracker`

| Field | Type | Holds |
| :--- | :--- | :--- |
| `name` | string or `null` | the tracker's name |
| `url` | string or `null` | the issue's address there |
| `release` | string or `null` | the release it is planned for |

### `issue list`
`aapp issue list json`: the envelope, then (the other issue commands return the issue they touched with its `id`, and `fix` its `mini_plan` and `worktree`, under the same envelope):

| Field | Type | Holds |
| :--- | :--- | :--- |
| `issues` | list | the issues listed, in the order listed (this branch's first, once an issue names a branch) |
| `shown` | number | how many are listed |
| `total` | number | how many are open |

`aapp issue list queue json` lists the work queue instead: [`issue list queue`](#issue-list-queue).

### `status`
`aapp status json`: the envelope, then:

| Field | Type | Holds |
| :--- | :--- | :--- |
| `overview` | object | the counts of `aapp status short` |
| `templates` | object | whether the rules and templates are current |
| `pause` | object or `null` | the pause, when the project is paused |
| `shipped` | object | what landed last |
| `issues` | object | the work queue |
| `plans` | object | the active plans |
| `corrections` | array | the open corrections to archived plans, from the plans queue's `## 🔧 Corrections`, each `{plan_id, correction, by, in_work}`: the archived plan, the C number, the requester (`P-<n>` or `—`), and whether its amendment mini plan is open (P-208); `[]` when none |
| `pickup` | object | the ideas waiting |
| `adoption` | object | the open adoption tasks |
| `offline` | object or `null` | what waits in `.offline` for the provider |
| `companions` | list | the companions registered in this clone; `[]` when none |
| `parents` | list | the projects this repository is a companion of; `[]` when none |
| `next_action` | object | the suggested next step |

### `status.overview`

| Field | Type | Holds |
| :--- | :--- | :--- |
| `issues` | number | open issues |
| `next_issues` | list | the first three ids on the work queue |
| `plans` | number | plans in `.plans/current/` |
| `roadmap_plans` | list | the first three plan ids of the plans roadmap |
| `pickup` | number | unworked ideas |
| `adoption` | number | open adoption tasks |

### `status.templates`

| Field | Type | Holds |
| :--- | :--- | :--- |
| `synced` | boolean | `true` when nothing drifted |
| `version` | string | the kit's version the templates are compared with |
| `drifted` | list | each drifted template, below |

### `status.templates.drifted[]`

| Field | Type | Holds |
| :--- | :--- | :--- |
| `file` | string | the template |
| `reason` | string | how it drifted |

### `status.pause`

| Field | Type | Holds |
| :--- | :--- | :--- |
| `scope` | string | `local` (this clone) or `team` (`.plans/PAUSED.md`) |
| `reason` | string or `null` | why |
| `paused_at` | string or `null` | when, as recorded |
| `stashes` | list | the work set aside, below |

### `status.pause.stashes[]`

| Field | Type | Holds |
| :--- | :--- | :--- |
| `worktree` | string | the worktree, relative to the repository root (`.` for the main checkout) |
| `branch` | string or `null` | its branch |

### `status.shipped`

| Field | Type | Holds |
| :--- | :--- | :--- |
| `source` | string or `null` | the changelog read |
| `entries` | list | the entries, newest first, below |
| `more` | number | entries under `## [Unreleased]` not listed |

### `status.shipped.entries[]`

| Field | Type | Holds |
| :--- | :--- | :--- |
| `section` | string or `null` | `added`, `changed`, `fixed`, … |
| `text` | string | the entry as written |
| `plan` | string or `null` | the plan it is tagged with |
| `issue` | string or `null` | the issue it is tagged with |
| `commit` | string or `null` | the commit that added it; `null` without history |
| `date` | date or `null` | that commit's date |

### `status.issues`

| Field | Type | Holds |
| :--- | :--- | :--- |
| `queue` | list | the work queue as `issue` objects: the plan blockers, then the queued issues by level, then those staged in `.offline` |
| `unqueued` | number | the other open issues |

### `status.plans`

| Field | Type | Holds |
| :--- | :--- | :--- |
| `items` | list | the plans as `plan` objects, in the briefing's order |

### `plan`
A plan in `status.plans.items`, or a member in a group's `members`.

| Field | Type | Holds |
| :--- | :--- | :--- |
| `id` | string or `null` | `"P-88"` |
| `file` | string | its file in `.plans/current/` |
| `title` | string | its title |
| `type` | string | `plan` or `group` |
| `status` | string or `null` | `under-review`, `refining`, `frozen`, `in-development`, `implemented`, `blocked`, … |
| `status_label` | string | the status as named, without its emoji (`"In Development"`) |
| `group` | string or `null` | the group it belongs to |
| `target_issue` | string or `null` | the issue it was made for |
| `blocked_on` | list | the issues it waits for |
| `worktree` | string or `null` | its worktree, relative to the repository root |
| `branch` | string or `null` | its worktree's branch |
| `feature_branch` | string or `null` | a group's feature branch; `null` for a `parent` group |
| `landing` | string or `null` | a group's landing: `feature` (its members land on its feature branch) or `parent` (on its parent); `null` for a plan |
| `members` | list | a group's member plans, as `plan` objects, in the group's order; `[]` for a plan |
| `requests` | object or `null` | the requests of a group's Amendments Ledger (or a plan in no group's own) by state, below; `null` for a plan without a ledger of requests |
| `must_rebase` | list or `null` | a group's: its members in development whose branch lacks the feature branch's tip; `null` for a plan |
| `refreshes` | number or `null` | a group's open refresh lines ([16. Group Amendments](16-group-amendments.md#sections-changed-elsewhere)); `null` for a plan |
| `progress` | object or `null` | task progress for a plan or member progress for a group, below; `null` when no tasks or members (P-98) |

### Plan Progress

| Field | Type | Holds |
| :--- | :--- | :--- |
| `done` | number | tasks ticked in §3 (`tasks`), or archived group members (`members`) |
| `total` | number | total tasks in §3, or total group members |
| `unit` | string | `"tasks"` for a plan, `"members"` for a group |

### `plan.requests`

| Field | Type | Holds |
| :--- | :--- | :--- |
| `pending` | number | requests waiting for approval (or for the owner, when approval is not required) |
| `approved` | number | approved, not yet landed or applied |
| `refused` | number | refused |
| `landed` | number | files landed on the feature branch |
| `applied` | number | corrections written into the group plan |

### `status.pickup`

| Field | Type | Holds |
| :--- | :--- | :--- |
| `source` | string or `null` | `".plans/pickup.md"` |
| `items` | list | the ideas listed, below |
| `total` | number | unworked ideas |

### `status.pickup.items[]`

| Field | Type | Holds |
| :--- | :--- | :--- |
| `title` | string or `null` | what stands before the first `: ` outside backticks |
| `text` | string | the rest, verbatim |
| `files` | list | the `.plans/pickup/` files it names that exist |

### `status.adoption`

| Field | Type | Holds |
| :--- | :--- | :--- |
| `source` | string | `".plans/adoption.md"` |
| `open` | number | open tasks |

### `status.offline`

| Field | Type | Holds |
| :--- | :--- | :--- |
| `issues` | list | ids of the issues staged |
| `archived` | list | ids of the issues closed while staged |
| `plans` | list | the draft plans staged |
| `outbox` | number | steps not yet sent to the provider |

### `status.companions[]`

| Field | Type | Holds |
| :--- | :--- | :--- |
| `name` | string | the companion's name |
| `mode` | string | `checkout`, `worktree` or `clone` |
| `path` | string | its folder |
| `missing` | boolean | `true` when no repository is at that folder; the fields below are then empty or `0` |
| `branch` | string | the branch it has checked out |
| `dirty` | number | its uncommitted entries |
| `ahead` | number | its commits that its upstream does not hold; for a hosted AAPP companion, that its development branch does not |
| `behind` | number | the commits there that it lacks |
| `plans` | list | its plans in flight; `[]` when none, or without the kit |

### `status.companions[].plans[]`

| Field | Type | Holds |
| :--- | :--- | :--- |
| `id` | string | `"P-4"` |
| `title` | string | the plan's title |
| `status` | string | the status slug: `in-development`, `implemented`, `blocked`, … |
| `worktree` | string or `null` | its worktree, as the plan records it, relative to the companion's primary checkout |

### `status.parents[]`

| Field | Type | Holds |
| :--- | :--- | :--- |
| `name` | string | the name this repository knows the parent by |
| `path` | string | the parent's primary checkout |
| `missing` | boolean | `true` when no repository is at that path |

### `status.next_action`

| Field | Type | Holds |
| :--- | :--- | :--- |
| `kind` | string | `paused`, `init`, `approve`, `digest`, `in-development`, `start`, `issue`, `freeze`, `plan` |
| `text` | string | the suggestion |
| `command` | string | the command it suggests |

### `pickup list`
`aapp pickup list json` ([02. CLI](02-cli-commands-and-verbs.md#aapp-pickup)): the envelope, then:

| Field | Type | Holds |
| :--- | :--- | :--- |
| `total` | number | the ideas that match |
| `shown` | number | how many are listed |
| `fingerprint` | string | the listing's fingerprint, which a `<key>` given as an index is checked against |
| `items` | list | the ideas listed, below |

### `pickup list.items[]`

| Field | Type | Holds |
| :--- | :--- | :--- |
| `index` | number | its index, a `<key>` |
| `date` | string | when it was added |
| `age` | string | how long ago |
| `title` | string | its title |
| `file` | string | its detail file under `.plans/pickup/`, `""` when none |
| `category` | string | its category, `""` when none |
| `description` | string | its description |
| `file_missing` | boolean | the detail file named is gone |

### `pickup categories`
`aapp pickup categories json`: the envelope, then:

| Field | Type | Holds |
| :--- | :--- | :--- |
| `total` | number | how many categories |
| `categories` | list | the categories, below |

### `pickup categories.categories[]`

| Field | Type | Holds |
| :--- | :--- | :--- |
| `category` | string | its name, a folder under `.plans/pickup/sort/` |
| `count` | number | the ideas in it |

### `pickup add`
`aapp pickup add … json`: the envelope, then:

| Field | Type | Holds |
| :--- | :--- | :--- |
| `commit` | string | the plans commit made |
| `ideas` | list | the ideas added, each a [`pickup idea`](#pickup-idea) |

### `pickup edit`
`aapp pickup edit … json`: the envelope, then:

| Field | Type | Holds |
| :--- | :--- | :--- |
| `commit` | string | the plans commit made |
| `idea` | object | the idea as it now is, a [`pickup idea`](#pickup-idea) |

### `pickup delete`
`aapp pickup delete … json`: the envelope, then:

| Field | Type | Holds |
| :--- | :--- | :--- |
| `commit` | string | the plans commit made |
| `idea` | object | the idea removed, a [`pickup idea`](#pickup-idea) |

### `pickup draft`
`aapp pickup draft … json`: the envelope, then:

| Field | Type | Holds |
| :--- | :--- | :--- |
| `commit` | string | the plans commit made |
| `idea` | object | the idea promoted, a [`pickup idea`](#pickup-idea) |
| `plan` | object or `null` | the plan drafted, below; `null` for an issue |
| `issue` | string or `null` | the issue logged, `#<num>`; `null` for a plan |

### `pickup draft.plan`

| Field | Type | Holds |
| :--- | :--- | :--- |
| `id` | string | `P-<num>` |
| `slug` | string | its slug |
| `file` | string | its file, under `.plans/` |

### `pickup commit`
`aapp pickup commit "<msg>" json`: the envelope, then:

| Field | Type | Holds |
| :--- | :--- | :--- |
| `commit` | string | the plans commit made |
| `paths` | list | the paths committed |

### `pickup idea`

| Field | Type | Holds |
| :--- | :--- | :--- |
| `date` | string | when it was added |
| `title` | string | its title |
| `file` | string | its detail file under `.plans/pickup/`, `""` when none |
| `description` | string | its description |

### `plan status`
`aapp plan status <id> json` ([02. CLI](02-cli-commands-and-verbs.md#aapp-plan)): the envelope, then the plan's fields and its sections. Without a token every section is present; with tokens only theirs. A section is `null` when the plan has none of it.

| Field | Type | Holds |
| :--- | :--- | :--- |
| `plan_id` | string | `P-<n>` |
| `title` | string | its title, without emoji |
| `status` | string | the registry slug; `done` or `aborted` for an archived plan |
| `status_label` | string | the status's name, plain |
| `file` | string | its file, repo-relative |
| `archived` | object or `null` | where an archived plan is, below; `null` for a live plan |
| `group` | object or `null` | a member's place in its group, below |
| `branch` | object or `null` | its branch and worktree, below; a live plan only |
| `commits` | object or `null` | its recorded commits, below |
| `issues` | object or `null` | the issues it targets, closes or waits on, below |
| `tasks` | object or `null` | its §3 tasks, below; `null` for a group plan |
| `questions` | object or `null` | its open questions, below |
| `amendments` | object or `null` | its requests, decisions and deviations, below |
| `review` | object or `null` | its review findings and fixes, below |
| `targets` | list or `null` | its target files, below |
| `members` | list or `null` | a group plan's members, below |

### `plan status.archived`

| Field | Type | Holds |
| :--- | :--- | :--- |
| `where` | string | `done`, `aborted` or `release` |
| `date` | string | the ledger row's date |
| `commit` | string or `null` | the row's commit |
| `release` | string or `null` | the release folder's tag; `null` outside one |
| `reason` | string or `null` | an aborted plan's reason; `null` otherwise |

### `plan status.group`

| Field | Type | Holds |
| :--- | :--- | :--- |
| `id` | string | the group plan |
| `order` | number | the member's place |
| `of` | number | how many members |

### `plan status.branch`

| Field | Type | Holds |
| :--- | :--- | :--- |
| `branch` | string or `null` | the plan branch; `null` without a worktree |
| `worktree` | string or `null` | its worktree, repo-relative |
| `base` | string or `null` | the Base commit |
| `base_branch` | string or `null` | the branch it started from |

### `plan status.commits`

| Field | Type | Holds |
| :--- | :--- | :--- |
| `mode` | string | how the plan lands its commits |
| `count` | number | how many are recorded |
| `commits` | list | each `{sha, subject}`, below |

### `plan status.commits.commits[]`

| Field | Type | Holds |
| :--- | :--- | :--- |
| `sha` | string | the hash recorded |
| `subject` | string or `null` | its subject; `null` for a hash git cannot find |

### `plan status.issues`

| Field | Type | Holds |
| :--- | :--- | :--- |
| `target` | string or `null` | its Target Issue |
| `milestone` | string or `null` | its milestone |
| `also_closes` | list | the other issues it closes |
| `blocked_on` | list | what it waits for |
| `hotfixes` | list | the hotfixes it raised |

### `plan status.tasks`

| Field | Type | Holds |
| :--- | :--- | :--- |
| `done` | number | the ticked tasks |
| `total` | number | all tasks |
| `next` | string or `null` | the next unticked task; `null` when none or archived |
| `tasks` | list | each `{done, text}`, below |

### `plan status.tasks.tasks[]`

| Field | Type | Holds |
| :--- | :--- | :--- |
| `done` | boolean | ticked |
| `text` | string | the task's line |

### `plan status.questions`

| Field | Type | Holds |
| :--- | :--- | :--- |
| `open` | list | the unresolved lines |

### `plan status.amendments`

| Field | Type | Holds |
| :--- | :--- | :--- |
| `requests` | list | the request lines; a member's from its group's ledger |
| `decisions` | list | the decision lines |
| `deviations` | list | the deviation lines, a withdrawn one ending ` — withdrawn: <reason>` |

### `plan status.review`

| Field | Type | Holds |
| :--- | :--- | :--- |
| `open` | number | the open findings |
| `findings` | list | the finding lines |
| `fixes` | list | the fix lines |

### `plan status.targets[]`

| Field | Type | Holds |
| :--- | :--- | :--- |
| `path` | string | the file |
| `source` | string | `plan` for a Target Files line; `amendment` for a file of the plan's approved, committed or landed request not in its Target Files, listed after them |
| `request` | string or `null` | `R<n>` for a file added by an amendment |
| `request_state` | string or `null` | the request's state, for an `amendment` entry |
| `shared_with` | list | the plans in development, or with an open request, that hold it |

### `plan status.members[]`

| Field | Type | Holds |
| :--- | :--- | :--- |
| `order` | number | the member's place |
| `id` | string | the member |
| `status` | string | its status's name |

### `plan list`
`aapp plan list json`: the envelope, then:

| Field | Type | Holds |
| :--- | :--- | :--- |
| `lanes` | list | the lanes of the status registry, in its order, below |
| `unrecognized` | list | the plans whose Status names no registry entry, as `plans[]` |
| `active` | string | the active plan buffer's value, `""` when empty |

### `plan list.lanes[]`

| Field | Type | Holds |
| :--- | :--- | :--- |
| `heading` | string | the lane's heading, plain |
| `statuses` | list | the lane's status slugs |
| `plans` | list | its plans, below |

### `plan list.lanes[].plans[]`

| Field | Type | Holds |
| :--- | :--- | :--- |
| `id` | string | `P-<n>` |
| `file` | string | its file, repo-relative |
| `status` | string | the registry slug |
| `status_label` | string | the status's name, plain |
| `queue` | object or `null` | its place in the plans queue, below |
| `blocked_on` | list | what it waits for, `[]` when nothing |
| `worktree` | string or `null` | its worktree, repo-relative; `null` without one |
| `type` | string | `plan`, `member` (a plan in a group), `group`, or the document's own type (`miniplan`, `amendment`) |
| `group` | string or `null` | a member's group plan; `null` otherwise |
| `branch` | string or `null` | its own branch: its worktree's, a group plan's feature branch; `null` before start |
| `base_branch` | string or `null` | the branch it was cut from (its Base); `null` before start |
| `landing_branch` | string or `null` | where it lands: a member, its group's landing branch (the feature branch, or the group's parent under `Landing: parent`); any other plan, its `base_branch` |

### `plan list.lanes[].plans[].queue`

| Field | Type | Holds |
| :--- | :--- | :--- |
| `level` | string | `top`, `normal` or `low` |
| `queued` | string | when it was queued |

### `plan list queue`
`aapp plan list queue json`: the envelope, then:

| Field | Type | Holds |
| :--- | :--- | :--- |
| `levels` | list | `top`, `normal` and `low` in that order, below |

### `plan list queue.levels[]`

| Field | Type | Holds |
| :--- | :--- | :--- |
| `level` | string | `top`, `normal` or `low` |
| `plans` | list | its plans in queue order, below; `[]` for an empty level |

### `plan list queue.levels[].plans[]`

| Field | Type | Holds |
| :--- | :--- | :--- |
| `id` | string | `P-<n>` |
| `title` | string | its title |
| `file` | string or `null` | its file, repo-relative; `null` for a queued plan not in `current/` |
| `status` | string or `null` | the registry slug; `null` for a queued plan not in `current/` |
| `status_label` | string | the status's name, plain |
| `queued` | string | when it was queued |

### `issue list queue`
`aapp issue list queue json` lists the work queue (P-240): the envelope, then the lists below. No cap applies.

| Field | Type | Holds |
| :--- | :--- | :--- |
| `blockers` | list | the Plan Blockers in file order, below; an issue once per plan it blocks |
| `levels` | list | `urgent`, `normal` and `low` in that order, below |

### `issue list queue.blockers[]`

| Field | Type | Holds |
| :--- | :--- | :--- |
| `plan` | string | the plan its line names |
| `issue` | object | the [`issue`](#issue) |

### `issue list queue.levels[]`

| Field | Type | Holds |
| :--- | :--- | :--- |
| `level` | string | `urgent`, `normal` or `low` |
| `issues` | list | the [`issue`](#issue) objects in queue order; `[]` for an empty level |

### `offline status`
`aapp offline status json` ([02. CLI](02-cli-commands-and-verbs.md#aapp-offline)): the envelope, then:

| Field | Type | Holds |
| :--- | :--- | :--- |
| `word` | string | `status` |
| `mounted` | boolean | `.offline` is mounted |
| `mode` | string | `off` (`aapp.offlineEnabled false`), `only` (`aapp.offlineOnly true`) or `on` |
| `staged` | list | what waits in `.offline`, one text each (`issue #<n>`, `closed #<n>`, `plan <file>`, `step <step> #<n>`); `[]` when not mounted |

### A command's document
A command answers through one renderer: with the trailing `json` its result is one document, the envelope (its `repository` is `null` when the project cannot be read) followed by the command's own fields at the top level, named on this page under the command. A command without fields of its own (a rebase, a rename) adds one field, `message`: the line a person reads at the terminal, without its emoji. `aapp status` and `aapp issue list` keep the documents above. A failed run prints the [error document](#error-document) instead; a failed result with fields of its own (a test run with failures) adds them after `error`.

`aapp amend status <pid> json` adds the ledger of the plan named ([16. Group Amendments](16-group-amendments.md)): `id`, the ledger's plan (the group plan for a member or a group, else the plan itself); `requests`, a list of `{date, requester, path, heading, summary, state, n, land_now, waits_for}` (`path` empty for a heading request, `heading` empty for a file request, `n` a number, `land_now` a boolean, `waits_for` the plans or requests a pending file request waits for); `decisions`, a list of `{k, date, heading, r, reason}`, empty for a plan in no group; and `deviations`, the plan's own, a list of `{n, date, path, why, state}` (`path` empty when the line names no file, `state` `""` while in force or `withdrawn: <reason>`).

`aapp group … json` ([02. CLI](02-cli-commands-and-verbs.md#aapp-group)) adds: for `info` (and `aapp group <gid>`), `group`, `title`, `status`, `feature_branch`, `landing` (`feature` or `parent`), `landing_branch` (the branch its members start from and land on, `none` before start), `done`, `total`, `members` (a list of `{order, id, number, slug, title, status, location, description, tail}`, the status by its name, `location` `current`, `done` or `release/<tag>`) and `next` (the next member's id, `""` when none); for `next`, `group` and `next` (`{id, slug, title, status}`, or `""`); for `check`, `group` and `findings` (a list of `{kind, text}`, `kind` `members`, `orphan`, `lease`, `open`, `branch`, `drift` or `refresh`); for `spec`, `group`, `goal`, `shared_decisions`, `members` (a list of `{order, id, file, description}`), `architecture_and_codemap` and `decisions` (a list of `{k, date, heading, r, reason}`); for `list`, `groups` (a list of `{id, title, status, landing, location, release, done, total}`); for `add`, `order` and `remove`, `group`, `plan_id` (and `position`, and for `add` `r_num` and `text`) and `order`, the new §3 order; for `draft`, `plan_id`, `file`, `title`, `slug`, `kind`, `issue`; for `start`, `group`, `branch`, `parent`, `base_sha`; for `done`, `group`; for `refresh`, `group`, `refreshed` (a list of `{file, heading}`), `closed` (a list of `U<n>`) and `commit` (`""` when nothing changed), and while a section waits, the error document with `group` and `waiting` (a list of `{file, heading}`).

`aapp plan … json` ([02. CLI](02-cli-commands-and-verbs.md#aapp-plan)), and its short forms (`aapp freeze`, `start`, `freeze-start`, `done`, `active`, `tdd`), adds: for the switchboard (`aapp plan [ <id> ]`), `plan_id` (`""` without one); for `status <id>`, `list` and `list queue`, the tables [`plan status`](#plan-status), [`plan list`](#plan-list) and [`plan list queue`](#plan-list-queue); for `active`, `active`, `previous` (`""` when none) and `buffer` (the buffer file); for `freeze`, `start`, `freeze-start`, `done` and `abort`, `plan_id`, `file` (under `.plans/`, where the plan now is), `status`, `branch` (the plan branch, `""` without a worktree) and `commit` (the plans commit made); for `tdd`, `plan_id` and `file`; for `commit`, `plan_id` and `commit`; for `rename`, `plan_id`, `file`, `commit` and `links` (a number, the issue links repaired); for `block`, `plan_id`, `issue` and `commit` (`""` when already blocked on it); for `unblock`, `plan_id`, `issue`, `commit` and `blocked_on` (what still blocks it, `""` when nothing); for `closes`, `plan_id`, `also_closes` (a list of `#<num>`) and `commit` (`""` when already listed); for `queue`, `plan_id`, `level` (`top`, `normal`, `low`, or `remove`), `before` and `commit`; for `rebase`, `plan_id`, `branch`, `parent`, `head` and `commit` (the plans commit of a new Base, `""` when none); for `conflict-check`, `clean` (a boolean), `plans`, `collisions` (a list of `{plan_a, plan_b, target}`) and `shared_docs`, the error document with these fields on a collision; for `conflict-free` without an id or with a plan id, `conflict_free` (a list of ids) and `conflicting` (a list of `{plan, collides_with, target}`); with a group id, `group`, `in_flight` and `waves` (a list of `{wave, plans, held_back}`, `held_back` only when a member was held back).

`aapp review … json` ([02. CLI](02-cli-commands-and-verbs.md#aapp-review)) adds: for `draft`, `target` and `rfc` (the RFC's path); for `flag`, `plan_id`, `finding` (`F<n>`), `file` (`""` without one) and `outside_targets` (a boolean); for `fix`, `plan_id`, `finding` and `state` (`planned`, `done` or `declined`); for `check`, `plan_id` and `open` (a list of the open items), the error document with these fields while any is open.

`aapp pause … json` ([02. CLI](02-cli-commands-and-verbs.md#aapp-pause)) adds: for `hold`, `already_paused` (a boolean: the project was paused before, nothing changed and the fields describe that pause), `reason`, `shared` (a boolean), `paused_at`, `user` and `stashes` (a list of `{worktree, branch, sha, tag}`, `worktree` relative to the checkout, `.` for the checkout itself); for `status`, `paused` and `shared` (booleans), `reason`, `paused_at` and `user` (`null` when not paused or not recorded), `stashes` (as for `hold`) and `worktrees` (a list of `{name, head, staged, unstaged}`, the worktrees the pause monitors, their staged and unstaged files as lists); for `resume`, `resumed` (a boolean, `false` when the project was not paused), `drift` (a list of `{worktree, expected, current}`, the worktrees whose HEAD moved while paused), `restored` (the entries put back, as `stashes`), `staged` (a list of `{worktree, files}`, the files that were staged and came back unstaged) and `health_violations` (a number).

`aapp help … json` ([02. CLI](02-cli-commands-and-verbs.md#aapp-help)) adds: for the catalog, `legend` (the notation's legend, plain) and `tiers` (a list of `{tier, title, verbs}`, `verbs` a list of `{verb, description}`); for a verb, `verb`, `kit_version` (for `version` only), `synopsis` (the contract's first line, `aapp` first), `forms` (a list: each form of it, `aapp <verb>` first; empty for a verb without a contract), `full` (a boolean) and `text` (its arguments, or the whole contract with `full`, as plain lines, unwrapped).

`aapp test … json` ([02. CLI](02-cli-commands-and-verbs.md#aapp-test)) prints the run's lines on standard error and adds: `files`, `files_passed`, `passed`, `failed` and `skipped` (numbers), `failed_tests` (a list of `{file, name, message}`) and `skipped_tests` (a list of `{file, name, reason}`); with failures it is the error document followed by these fields; with `list`, `listed` (the tests, `t/<area>/<name>.t::test_<name>`).

`aapp release <version-or-bump> … json` ([02. CLI](02-cli-commands-and-verbs.md#aapp-release)) adds the release document (`schemaVersion`, `tag`, `version`, `rawVersion`, `previousVersion`, `bump`, `releaseDate`, `devBranch`, `releaseBranch`, `commitSha`, `signedTag`, `unverified`, `metrics`, `plans`, `issues`; `metrics.inFlightPlansCount` until the release is made), then `outcome` (`simulated` for `check`, `not-confirmed` without `yes` or an answer, `released`) and `pushed` (a boolean).

`aapp develop json` ([02. CLI](02-cli-commands-and-verbs.md#aapp-develop)) prints its progress on standard error and adds `links`, a list of `{link, target}`: the command on the path and the share folder, each to this clone.

`aapp push`, `pull` and `sync … json` ([02. CLI](02-cli-commands-and-verbs.md#aapp-push-aapp-pull-aapp-sync)) print their progress and git's own lines on standard error and add: `action` (`push`, `pull` or `sync`), `remote`, `strategy` (`builtin` or `hook`) and `worktrees`, a list of `{name, outcome}` (`outcome` `pushed`, `synced`, `updated`, `up to date`, `through the hook`, `skipped: no active branch`, `failed`, or `not reached` when the run stopped before it); a failed run is the error document followed by these fields.

`aapp note … json` ([02. CLI](02-cli-commands-and-verbs.md#aapp-note)) adds: for `status`, `remote`, `guard`, `merge_strategies` (`{commits, ai}`), `rewrite_refs` (a list), `rewrite_mode`, `findings` (a list of texts) and `pending` (a list of `{hash, kind}`, `kind` `General` or `AI Trace`); for `stage`, `msg_sha`, `ref` and `buffer`; for `push` and `pull`, `remote` and `refs` (the refs pushed or merged).

`aapp commit … json` ([02. CLI](02-cli-commands-and-verbs.md#aapp-commit)) prints git's own lines on standard error and adds: for a commit and for `amend`, `plan_id`, `sha` and `branch`; for `request`, also `record` (`R<n>` or `C<n>`) and `landed_on` (the branch it landed on, `""` when it lands with the requester's `done`); for `adopt` and `record`, `plan_id` and `commits` (the plan's `* **Commits:**` afterwards).

`aapp companion … json` ([02. CLI](02-cli-commands-and-verbs.md#aapp-companion)) adds: for `add` and `push`, `name`, `mode` (`checkout`, `worktree` or `clone`) and `path`; for `list`, `companions` (a list of `{name, mode, branch, path}`); for `status`, `companions` (a list of `{name, mode, path, missing, branch, ahead, behind, dirty, fetched}`, `missing` a boolean, `fetched` `""` when it never fetched); for `remove`, `name`, `mode`, `path` and `kept` (a boolean: the folder stays, as for a checkout).

`aapp config … json` ([02. CLI](02-cli-commands-and-verbs.md#aapp-config)) adds: for `set`, `add` and `unset`, `key`, `place` (`system`, `user` or `project`), `repo` (the main checkout, `""` for every repository), `file` and `changed` (a boolean: `false` when `unset` finds nothing); for `get`, `key`, `values` (a list), `source` (`system:repo`, `system:global`, `user:repo`, `user:global` or `repository`, `null` when it is not set), `default` (`null` without one) and `unread` (a list of `{source, values}`: values that are set and do not count); for `list`, `settings` (a list, each as `get` gives it).

`aapp hooks … json` ([02. CLI](02-cli-commands-and-verbs.md#4-hooks--plugins)) adds: for `list`, `registry` (the absolute path of this machine's registry), `hooks` (a list of `{event, path, mode, timeout, state}`, `state` `valid`, `inert_sample`, `missing`, `not_executable` or `sha_mismatch`; `mode` `gate`, `notify` or `local`), `local_disabled` (a boolean: `aapp.allowLocalHooks` is `false`) and `samples` (`{dir, location, names, url}`: the samples folder and its names, or `url` where they are documented); for `events`, `groups` (a list of `{key, title, events}`, `events` a list of `{event, description}`); for `test`, which prints the handlers' output on standard error, `event`, `plan_id` and `handlers` (a list of `{handler, source, mode, status}`, `source` `registry`, `status` `ok`, `veto`, `timeout` or `failed`), the error document with these fields when a handler refused; for `add`, `registered`, and for `remove`, `removed` (each a list of `{event, path, sha256, timeout, mode}`), both with `committed` (a boolean: the team's registry was changed).

`aapp plugins list json` ([02. CLI](02-cli-commands-and-verbs.md#4-hooks--plugins)) adds `skills` (the skills folder), `kit` (a list of `{name, role, state, path, planned, installed, sample_location, counter, counter_value}`, `state` `active`, `configured`, `reserved`, `sample_available` or `not_installed`; `counter_value` the counter setting's value, a number when it holds one, `unset` when it is not set, empty for a plugin without a counter), `own` (a list of `{name, path, reserved_prefix}`) and `samples` (as for `hooks list`).

`aapp init`, `install`, `upgrade`, `uninstall` and `version … json` ([02. CLI](02-cli-commands-and-verbs.md)) print their progress on standard error and add: for `init`, `root`, `kit_version` and `paths` (the paths it wrote, changed or removed); for `install`, `kit_version`, `binary` and `share`; for `upgrade`, `url` and `kit_version`; for `uninstall`, `removed` (the paths) and `develop_hook` (a boolean); for `version`, `kit_version`.

`aapp ai … json` ([02. CLI](02-cli-commands-and-verbs.md#aapp-ai)) adds `mode`, `ai_notes` and `credits` (the settings as they now are); for `status`, also `subject_max_len` (a number) and `pending` (a list of `{hash, age_minutes}`); for `credits`, also `roster` (the contributors, sorted) and `updated` (a boolean: `README.md` changed).

### `error document`
What a failed run prints: the envelope (its `repository` is `null` when the project cannot be read), then:

| Field | Type | Holds |
| :--- | :--- | :--- |
| `error` | object | what went wrong, below |

### `error`

| Field | Type | Holds |
| :--- | :--- | :--- |
| `code` | string | what kind of failure, from the list below |
| `message` | string | the kit's message, without its emoji, on one line |
| `aapp_config` | string or `null` | the `aapp.*` setting at fault (`"aapp.statusItemsMax"`), when one is |

### Error codes
The values of `error.code`:

| Code | When |
| :--- | :--- |
| `usage` | a token, or a combination of tokens, the command refuses (`aapp status short json`); every refusal that ends `see 'aapp help <verb>'`, an unknown command (`aapp bogus json`) included |
| `not-found` | the plan named does not exist (`aapp plan status P-999 json`, a group word's `<gid>`: `aapp group info P-999 json`); the command exits 3 |
| `invalid-setting` | an `aapp.*` setting holds a value it cannot have; `aapp_config` names it |
| `confirm-needed` | the tracker's sync asks a question (letting the tracker keep the record): run again with `confirm` |
| `sync-failed` | the tracker's sync refuses (it does not know issues open here) |
| `failed` | any other failure; `message` says what |

## Examples

`aapp issue list 1 json`:

```json
{
  "version": "2.0",
  "command": "issue list",
  "generated_at": "2026-10-16T12:04:11Z",
  "repository": {
    "remote": {
      "name": "origin",
      "url": "ssh://git@github.com/aapp-protocol/aapp-kit.git"
    },
    "branch": "develop",
    "root": null
  },
  "state": "notice",
  "issues": [
    {
      "id": "#155",
      "severity": "low",
      "type": "CLI",
      "status": "planned",
      "logged": "2026-10-16",
      "location": "`lib/AAPP/Output.pm`",
      "symptom": "`aapp issue list` prints each issue as one line of up to ~350 characters.",
      "plan": "P-93",
      "blocks": null,
      "queue": null,
      "branch": null,
      "offline": false,
      "tracker": null,
      "notes": 0
    }
  ],
  "shown": 1,
  "total": 24
}
```

`aapp status json` with `aapp.statusItemsMax` set to `none`, a failed run:

```json
{
  "version": "2.0",
  "command": "status",
  "generated_at": "2026-10-16T17:40:02Z",
  "repository": {
    "remote": null,
    "branch": "develop",
    "root": null
  },
  "state": "error",
  "error": {
    "code": "invalid-setting",
    "message": "[Status] aapp.statusItemsMax is 'none'; it must be a whole number of at least 1.",
    "aapp_config": "aapp.statusItemsMax"
  }
}
```

`aapp status json` holds the same envelope, then `overview`, `templates`, `pause`, `shipped`, `issues`, `plans`, `corrections`, `pickup`, `adoption`, `offline` and `next_action`, as the tables above list them.

**Settings on this page:** [Branches, Remote & Sync](03-configuration-matrix.md#branches-remote--sync) · [Status & Output](03-configuration-matrix.md#status--output)

---

## 🧭 Continuous Navigation
- 📖 [Technical Manual](../../MANUAL.md)
- 🍳 [Cookbook Catalog](../../COOKBOOK.md)
- 🏠 [Repository Overview](../../README.md)
