---
title: CLI Command Reference
description: Every aapp verb and every form it accepts, grouped as aapp help groups them, with what each form does and links to the settings and pages that explain it.
---

# 💻 CLI Command Reference

Every chore has a verb. Arguments are bare tokens (`aapp done P-7 squash`), never `--flags`. The verbs and their groups come from `lib/verbs.tsv`; `aapp help` prints the catalog, `aapp help <verb>` one verb's arguments, and `aapp help <verb> full` its refusals and effects, from the verb's contract in `lib/docs/verbs/<verb>.md`.

A plan is named by `P-<N>`, a bare `<N>`, its file name, or a slug prefix. An issue is named by its number (`79`, `#79`) or a tracker's key (`PROJ-101`); quote a `#` form, which the shell otherwise treats as a comment.

**Groups:** [How to read a command line](#how-to-read-a-command-line) · [Daily](#1-daily-working-loop) · [Setup & Maintenance](#2-setup--maintenance) · [Sync & Emergency Brake](#3-sync--emergency-brake) · [Hooks & Plugins](#4-hooks--plugins) · [A Terminal-Only Day](#5-a-terminal-only-day)

---

## How to read a command line

A command is written in one order:

```text
aapp <noun> <action> <target> [ <keyword> <value> ]... [ <token> ]... "<text>" [ json ] [ quiet ]
```

1. The noun and its action (`aapp issue log`, `aapp plan freeze`); some commands are one word (`aapp status`).
2. The targets: what the command acts on (a plan id, an issue number, a commit), in their fixed order.
3. Keywords with their values (`reason "<text>"`, `file <path>`) and one-word tokens (`force`, `keep-branch`), in any order.
4. The texts, last.
5. The flags `json` and `quiet`, at the very end.

**Messages.** Every line a command says is `[ TAG ] [ <command>:<word> ] <message>`: each step's as it returns (`INFO`, `WARN`, `ERROR`), then the command's final message (`NOTICE`, `WARN` or `ERROR`). `ERROR` and `WARN` go to standard error, the others to standard output; under `json` every line goes to standard error. `quiet` is [`aapp.verbosity`](03-configuration-matrix.md#aappverbosity) `0` for that run: the final message alone. A command's view (the status board, a list, a help page) prints as it is, without a tag.

**The notation.** Each command's form in `aapp help <verb>` and on this page uses one notation:

| Written | Means | Example |
| :--- | :--- | :--- |
| no brackets | required | `aapp plan freeze <id>` |
| `[ … ]` | optional | `aapp plan abort <id> [ reason "<text>" ]` |
| `( a \| b )` | one of these | `aapp plan closes <id> ( add \| remove ) <num>` |
| `[ x [ x ]... ]` | zero, one or more | `[ file <path> [ file <path> ]... ]` |
| `x [ x ]...` | one or more | `aapp commit adopt <sha> [ <sha> ]...` |

A target or keyword is taken by one of four counts: `one` (exactly one), `optional` (zero or one), `one-plus` (one or more), `optional-plus` (zero, one or more). Only a command's last target can be optional or repeated.

**Texts.** A command takes a fixed number of texts (none, one or two), each required and not empty. An optional text is always a keyword's value (`reason "<text>"`), never a text on its own.

**Quotes.** The shell removes quotes before `aapp` sees the arguments, so the kit cannot tell a quoted text from a word: an argument equal to a word of the command is that word, and a trailing `json` or `quiet` is the flag. `json` and `quiet` are read only from the end, each at most once; anywhere else they are ordinary arguments.

**Help.** `aapp help <command>` prints a command's help, and `help full` adds the refusals and effects; `aapp -h` and `aapp --help` are `aapp help`. After a command, `help` is an argument like any other. A noun given without an action answers one line, its actions and its help: `aapp issue <word>: log, list, …; see 'aapp help issue'`.

**Refusals.** An argument the command does not know refuses the whole command before anything is written, even when every other argument is valid; each refusal ends with `see 'aapp help <verb>'`. Under `json` a refusal is the error document with the code `usage` ([08. JSON Output](08-output-json.md)).

**Aliases.** A command has one name. The conventional aliases are lines of `lib/aliases.tsv`, each with its reason; `aapp` looks a name up there after the commands themselves. Among them: `update` for `upgrade` (the usual name of a self-update), `-v` and `--version` for `version`, `-h` and `--help` for `help` (the Unix convention).

---

## 1. Daily Working Loop

### `aapp status`
```text
aapp status [ short | plans ]
```
- *(no argument)*: the four-pillar briefing: Shipped (unreleased changelog), Issues (work queue, then the count of the rest), Plans (the plans queue, active plans, groups with their members, the queued members first in the queue's order) and Pickup (ideas), then the adoption tasks, the companions with their plans in flight and the next action. In a companion the header names each parent; a link the project rules name and this clone lacks, or a folder that is gone, is reported ([17. Companion Development](17-companion-development.md#6-status-and-push)). The Overview's Roadmap names the first three plans of the queue.
- `short`: one line.
- `plans`: the plan board and queue.
- `json` (last): the briefing as one JSON document ([08. JSON Output](08-output-json.md)); not with `short` or `plans`.

Settings: [Status & Output](03-configuration-matrix.md#status--output), [Issues & Fixes](03-configuration-matrix.md#issues--fixes) (`aapp.issueSyncWindow`).

### `aapp draft`
```text
aapp draft [ <slug> ] [ issue <num> ]
```
The alias of `aapp plan draft`; a group plan is `aapp group draft`, a member a plan placed by `aapp group add`.
- `<slug>`: takes the next Plan ID, writes `.plans/current/P<N>-<slug>.md` from the plan template (title from the slug), writes the refine checklist to `.plans/pickup/scratch/P-<N>.md`, and commits. The plan is `🟣 Under Review`.
- *(no slug)*: offers the open pickup ideas and issues to draft from.
- `issue <num>`: the plan is made for an issue: its `Target Issue` is set, the issue's row links the plan and becomes `🔵 Planned` (promotion, [03. Two Lanes](../concepts/03-two-lane-governance.md)).

Plan IDs: [18. Plan ID Allocation](18-plan-id-allocation.md). A provider that cannot be reached stages the draft offline ([Offline](03-configuration-matrix.md#offline)).

### `aapp tdd`
```text
aapp tdd ( <id> | <slug> )
```
- Adds a plan's failure-first test sections, `### 🧪 Required Tests` in §3 and `### 🧪 Required Test Files` in §4, before freeze; with a new slug, drafts the plan first. Skill: `/aapp-tdd`.
- It declares tests only: it writes no test code and runs nothing. When the plan starts, the agent writes the declared tests first and confirms they fail (red) before writing the feature.
- Files listed under `### 🧪 Required Test Files` may be written during development without a second line under `### 📂 Target Files`.

### `aapp review`
```text
aapp review draft ( <id> | <slug> )
aapp review flag <id> [ file <path> ] "<finding>"
aapp review fix <id> F<n> "<task>"
aapp review fix done <id> F<n>
aapp review fix decline <id> F<n> "<reason>"
aapp review check <id>
```
The kind of review follows the plan's Status. Reference: [21. Review Process](21-review-process.md). Skill: `/aapp-review`. A bare `aapp review` names its words and points to `aapp help review`.
- `draft <id>`: a design review of a plan `🟣 Under Review` or `📝 Refining`: writes its RFC, `.plans/pickup/p<n>-<slug>-rfc.md`, with five sections (scope, current state, a signed findings log, the user's decisions, the plans it was carried into). `draft <slug>`: the same for a topic with no plan yet, quoting the pickup idea with that title. Local, never committed; an existing RFC is not overwritten.
- `flag <id> [ file <path> ] "<finding>"`: an implementation review of a `⚡ In Development` or `🏁 Implemented` plan (a finding takes an implemented plan back `⚡ In Development`), from any checkout: appends a signed finding `F<n>` (date, reviewer, text, state `open`) to the plan's `## 🔍 7. Implementation Review`. `file <path>` names the file; one outside the Target Files is marked as needing an amendment, which the implementer requests, never the reviewer.
- `fix <id> F<n> "<task>"`, from the plan's own checkout: the answer, a task in `## 🧩 8. Review Fixes`; the finding becomes `planned`. `fix done`: the task ticked, the finding `done` (for a file outside the targets, once its amendment request, named in the task as `(R<n>)`, has landed). `fix decline … "<reason>"`: the finding `declined: <reason>`. The answer that settles the last open item is refused while a Target File is uncommitted.
- `check <id>`: read-only; lists open and planned findings and unticked tasks; exit 1 while any is open, so a `pre-done` gate can refuse `done`.
- Each `flag` and `fix` is one commit of the plan file. Design findings go in the RFC: `flag` and `fix` refuse a plan in design, and every form refuses `🔷`, `🟥` and `✅` plans.

### `aapp plan`
```text
aapp plan [ <id> ]
aapp plan commit <id> "<what changed>"
aapp plan rename <id> <new-slug>
aapp plan block <id> <num>
aapp plan unblock <id> <num>
aapp plan closes <id> ( add | remove ) <num>
aapp plan queue <id> [ top | normal | low | before <id> | remove ]
aapp plan rebase <id> [ abort ]
aapp plan conflict-check <id> [ <id> ]...
aapp plan conflict-free [ <id> ]
aapp plan abort <id> [ keep-branch ] [ keep-review ] [ force ] [ force-cleanup ] [ confirm ] [ reason "<text>" ]
aapp plan restore <id> [ reason "<text>" ]
aapp plan status <id> [ tasks | questions | amendments | review | targets | commits | members | all ]
aapp plan list [ queue ]
```
- *(no argument)* / `<id>`: the planning switchboard: how to plan; with a plan, its commands first. A query that names no plan and no plan word is refused with the plan words, and `Did you mean '<word>'?` when it begins one or is one letter from one; anything after the plan is refused, pointing to `aapp plan status <id>`. (`draft`, `tdd`, `freeze`, `start`, `freeze-start`, `done`, `active`, `status`, `list` are also words under `aapp plan`; `aapp draft`, `tdd`, `freeze`, `start`, `freeze-start`, `done` and `active` are their aliases, in `lib/aliases.tsv`.)
- `commit "<what changed>"`: commits hand/agent edits to that plan file alone in `.plans/` (`plan(refine): <id> <what changed>`). The last §3 task ticked (no review finding open; in atomic commit mode, its commit recorded) turns the plan `🏁 Implemented`; a task unticked takes it back `⚡ In Development`. That last tick is refused while a Target File is uncommitted: commit them first. Uncommitted files in the shared `.agents` only give a warning. **Not to be confused with `aapp commit`, which commits staged code in the code worktree.** Details: [01. Lifecycle §3.4](01-lifecycle-state-machine.md#34-committing-plan-edits-aapp-plan-commit).
- `rename <id> <new-slug>`: renames the plan file and repairs every link to it (`plan(rename): <id> file renamed`, the new name in the body).
- `block <id> <num>` / `unblock <id> <num>`: blocks the plan on an active issue (`plan(block): <id> on #<num>`), or takes a closed issue off by hand (`plan(unblock): <id> from #<num>`).
- `closes <id> ( add | remove ) <num>`: updates `* **Also Closes:**`; `done` closes those issues with the plan's commit.
- `queue <id>`: orders `.plans/plans_road_map.md` (a person's decision); one of `top`, `normal` (the default), `low`, `before <id>`, `remove`; its commit is `plan(queue): <id> …`.
- `rebase <id> [ abort ]`: rebases an in-development or implemented worktree plan onto its parent branch. A conflict waits in the plan's worktree: resolve and stage the files it names, no conflict marker left in them, then run it again to go on, or with `abort` to undo the rebase ([10. Integration & Rebase](10-integration-and-rebase.md#resolving-a-conflict)).
- `conflict-check <id> [ <id> ]...`: can these plans be in development at the same time? It compares the Target Files of the plans named, any status; folders and patterns count by what they can match, so `src/*.sh` collides with `src/a.sh` ([Target Files entries](../concepts/02-blast-radius-engine.md#target-files-entries)). A group id counts as its members: the command first replaces every group id by the group's members, then needs two or more plans in all, so one group id with two members is enough and one plain plan id alone is refused (`needs two or more plans`). Exit 0 when disjoint (shared docs are noted, not counted), 1 naming each colliding file.
- `conflict-free [ <id> ]`: which plans can start now, in three scopes. With no id, every pending plan against the plans in development. With a plan id, every other plan against that plan. With a group id, the group's members placed in waves: the members of a wave can run side by side, and each wave waits for the one before.
- `json` (last, on every word): the word's result as one JSON document ([08. Output JSON](08-output-json.md)).
- `abort <id>`: abandons a plan, any status: archived to `.plans/aborted/`, its worktree and branch removed (`keep-branch` keeps the branch), its issue back to `🟡 Incubated`. `force` discards uncommitted work in its worktree; `force-cleanup` deletes ignored files there too; `confirm` skips the prompt for a group. Run it from the main checkout, and only when a person asks.
- `restore <id>`: brings an aborted plan back from `.plans/aborted/`, in no group (it rejoins one with `aapp group add`).
- `status <id>`: one plan, live or archived (found in `current/`, then the `done`, `aborted` and release ledgers). A summary: title, Status (for an archived plan, its ledger row), then one line per part: group, branch, commits, issues (target, milestone, also closes, blocked on, hotfixes), tasks (with the next one on a live plan), questions, amendments (a member's requests from its group's ledger, counted by state), review (findings and fixes), targets (the Target Files, then apart the files of the plan's approved or committed requests, and those shared with other plans), and a group's members by status. A line with a list names its token: `tasks`, `questions`, `amendments`, `review`, `targets`, `commits`, `members` lists that part under its line; `all` lists every part. `members` is refused on a plan that is not a group. Without an id it is refused. Read-only.
- `list`: the plans in `.plans/current/` in one lane per status of the registry, in rank order; queued plans first in queue order, each with its level and date, its blockers and worktree. `list queue`: the plans queue (`.plans/plans_road_map.md`) by level, in the order they are meant to be developed. Read-only. Custom statuses: `aapp.planState.<slug>` ([Plans & Worktrees](03-configuration-matrix.md#plans--worktrees)).

### `aapp amend`
```text
aapp amend request <pid> file <path> [ land-now ] "<reason>"
aapp amend request <pid> heading "<heading>" "<reason>"
aapp amend archived <pid> file <path> [ file <path> ]... "<reason>"
aapp amend approve <pid> <n> [ <n> ]... [ land-now ]
aapp amend refuse <pid> <n> "<reason>"
aapp amend withdraw <pid> R<n> "<reason>"
aapp amend withdraw <pid> DEV-<n> "<reason>"
aapp amend decision <pid> <n> "<reason>"
aapp amend decision <pid> heading "<heading>" "<reason>"
aapp amend deviation <pid> [ file <path> ] [ task <n.m> ] "<reason>"
aapp amend status <pid> [ json ]
```
Every plan's amendments ([16. Group Amendments](16-group-amendments.md)). `<pid>` is the plan you work on; the ledger follows it: a member's and a group's own go to the group plan's `## 📋 Amendments Ledger` (a member id and its group id name one ledger), a plan in no group's to its own `### Amendments`. A request belongs to the plan that makes it.
- `request`: the plan, from its own checkout, asks for a file outside its Target Files, or (in a group) for a correction of a group heading; `land-now` asks for the file to land at once.
- `archived`: a small correction to an archived plan (in `done/` or `release/*/plans/`): a `C<k>` line in that plan's own `### Amendments` and a line in the plans queue's `## 🔧 Corrections`. Approved, it is made in a mini plan cut from the development branch and lands there as one commit with its own changelog line. On an archived plan, `approve`, `refuse`, `withdraw` and `status` act on its corrections (`1`, `C1` or `c1`; `withdraw` takes `C1` or `c1` only). A change that needs new modules, a design change or a refactor is a new plan.
- `approve` / `refuse`: a person or a managing agent decides; `<n>` is `73`, `R73` or `r73`, `approve` also takes ranges (`73..75`) and `all`.
- `withdraw`: the requester closes its own unused request (`R<n>`); an approver, an archived requester's. `withdraw` names its line by its prefix (`R<n>`, `DEV-<n>`, `C<n>`); a bare number is refused, so a request and a deviation of one number cannot be confused. With `DEV-<n>` (any case) the plan's own checkout withdraws a deviation while the plan is in development or implemented: its line stays, ` — withdrawn: <reason>`, and a §3 task it closed opens again; never on an archived plan.
- `deviation`: logs a departure from the plan's own §2; `task <n.m>` also closes that open §3 task as dropped (`- [-] Task <n.m>: … (DEV-<k>)`), in the same commit: `aapp done` refuses open tasks, and closing the last one can turn the plan `🏁 Implemented`, and is refused while a Target File is uncommitted.
- `decision`: applies an approved heading request after the section is written into the group plan; `heading` without a request only while `aapp.amendmentApprovalRequired` is `false`.
- `deviation`: logs a departure from the plan's own §2, always in its own `### Amendments`.
- `status`: the ledger's requests and decisions, and the plan's own deviations, for any plan in any status.
- The reason is always last. At a group's `done` its file requests return to the plans that made them.

### `aapp group`
```text
aapp group [ info ] <gid> [ verbose ]
aapp group next <gid>
aapp group check <gid>
aapp group spec <gid>
aapp group refresh <gid>
aapp group list [ all ]
aapp group add <gid> <pid> ( top | last | before <id> | after <id> ) "<text>"
aapp group order <gid> <pid> ( top | last | before <id> | after <id> )
aapp group remove <gid> <pid>
aapp group landing <gid> ( feature | parent )
aapp group merge <gid>
aapp group draft <slug>
aapp group start <gid> [ base <branch> ]
aapp group done <gid>
```
Group plans and their members ([16. Group Amendments](16-group-amendments.md)).
- `<gid>` (or `info <gid>`): the group's landing and its branch, then the member pipeline in `## 3. Members & Order` order: each member's status (read by its name), where it is (`current/`, `done/`, a release) and its tail (its worktree, its last commit, the issue blocking it), the progress and the next member; `verbose` adds each description.
- `next`: the first member not started and not blocked. `check`: `* **Members:**` against §3, plans naming the group outside its roster, open file requests of archived members, members not done, sections the parent or the `agents` branch changed (`drift`), open refresh lines (`refresh`) and a `feature` group in development without its feature branch, each a warning. `spec`: the group's specification, everything above `<!-- AAPP-GROUP-SPEC:END -->`, then the ledger's decisions: what a member reads at start and at every resume. `list`: the groups in `current/`, each with its landing; `all` adds `done/` and the releases.
- `refresh`: for a group in development, from a checkout bound to it or a member: merges the sections the files changed since their base lines into the group plan, closes its open refresh lines, one plans commit; a conflict waits in the group plan, named, until it is resolved and `refresh` runs again ([16. Group Amendments](16-group-amendments.md#sections-changed-elsewhere)).
- `add`: an existing plan not started (never a slug) joins at a place in §3, the text its description (one line, no ` — `): a new member is `aapp draft <slug>`, then `aapp group add`. `order` moves a member; `remove` takes a member not started out. Each is one `group(<word>):` commit of the group (and the plan).
- `landing`: where the group's members start and land, its `* **Landing:**` field, set only before freeze (🟣 Under Review or 📝 Refining; later it names the way back to Refining), one `group(landing): <gid> <value>` commit. `feature`, the template's default: its own feature branch. `parent`: the group's parent; no feature branch is cut, and each member lands there with its own `done`. A group without the field is `feature`.
- `merge`: brings the parent into a `feature` group's feature branch, in `.workspace/P<n>` (made when missing, the kit linked into it), with no hooks; the members in development are named, each to rebase. A conflict waits there with its files named; run `merge` again once they are resolved and staged, and it commits the merge; a file staged with its conflict markers is refused. Refused for a group not in development, a `parent` group, the feature branch checked out elsewhere, or uncommitted changes in `.workspace/P<n>`.
- `draft`: a group plan from the kit's group template, with its Amendments Ledger. `start`: cuts `feature/<slug>` from the development branch (or `base`), no worktree; a `parent` group records its parent only. `done`: every member archived, the requests returned to their plans, the gate on the feature branch, the sections applied and the `### Remove` sections deleted, the feature branch fast-forwarded into the parent, then a refresh line in every other group in development whose held section it changed; a `parent` group commits its sections and changelog entry on a temporary branch cut from the parent and fast-forwards the parent to it, the branch and its worktree removed after. `aapp start`, `aapp freeze-start` and `aapp done` on a group run these.
- The words without events of their own run between `pre-group` and `post-group` ([09. Event Telemetry](09-event-telemetry.md)).

### `aapp freeze`
```text
aapp freeze <id>
```
- Locks the plan's design (§2) and Blast Radius (§4): Status `🔷 Frozen`. Refused while an open question is unticked, or the `* **Changelog:**` line is missing or malformed. Skill: `/aapp-freeze`.
- `freeze` and `tdd` take a plan in the incubator (`🟣 Under Review` or `📝 Refining`); their refusal names the word that refused.

### `aapp start`
```text
aapp start <id> [ worktree <path> [ branch <name> ] ]
```
- `<id>`: a frozen plan becomes `⚡ In Development`; the commit and changelog modes are recorded in its header. With `aapp.planWorktrees on` (and always for a group member or a plan made for an issue) it gets its own branch and worktree; otherwise the active-plan buffer of this checkout is bound to it. A plan whose Target Files overlap another plan in development is refused.
- A `🟥 BLOCKED` plan whose `Blocked On` names only closed issues is unblocked first (put back when the start is refused).
- On a plan already `⚡ In Development`, `start` is a restart: it binds the buffer and writes the scratch file when it is missing; it does not touch the plan, commits nothing and fires no hooks. Continue the plan's work.
- `worktree <path>`: a worktree at `<path>` for this start, whatever the setting says; `branch <name>`: the plan branch's name.
- A group id runs `aapp group start <gid> [ base <branch> ]`; a mini plan is refused, naming the command that lands it.

Settings: [Plans & Worktrees](03-configuration-matrix.md#plans--worktrees) (`aapp.planWorktrees`, `aapp.planBranch`, `aapp.planWorktreePath`, `aapp.planSession`). Skill: `/aapp-start`.

### `aapp freeze-start`
```text
aapp freeze-start <id> [ worktree <path> [ branch <name> ] ]
```
- `freeze` then `start`, in one step, with the same keywords as `start`.

### `aapp done`
```text
aapp done <id> [ squash | ff | hook | no-integrate ] [ target <branch> ] [ no-cleanup ] [ force-cleanup ] [ override-hotfix-cap ]
```
- One landing word at most (`squash`, `ff`, `hook` or `no-integrate`), and `no-integrate` without `target`: anything else is refused before any check.
- Archives an implemented plan: moves it to `.plans/done/`, appends the archive ledger, removes it from `.plans/plans_road_map.md` and `.plans/pickup/scratch/`, closes its Target Issue and the issues it lists under `Also Closes`, and fires `pre-done` (a gate, e.g. green tests) and `post-done`.
- For a plan with its own worktree, lands its branch in the parent its `Base:` names: by `aapp.integrate`, or the strategy named (`squash`, `ff`, `hook`); `no-integrate` archives only. Under `manual` it asks how to land on a terminal and refuses without one, naming the words.
- Refuses a plan or group with a commit that did not pass the kit's checks in this clone, naming it and the command that checks and records it: `aapp commit adopt <sha>... plan <id>`.
- On an archived plan, `done <id>` retries its landing, with the same check.
- `target <branch>` lands a plan in no group elsewhere when the branch it was cut from is gone (the plan branch must contain `<branch>`); refused for a group and for a member.
- `no-cleanup` keeps the worktree and branch; `force-cleanup` removes them even with ignored files inside; `override-hotfix-cap` is a person's sign-off past `aapp.maxEmergencyHotfixes`.
- A group id runs `aapp group done <gid>`: its feature branch fast-forwarded into its parent once every member is archived. A mini plan is refused, naming the command that lands it (`aapp issue close <num>`, an amendment's commit).

Settings: [Integration](03-configuration-matrix.md#integration). Background: [10. Integration & Rebase](10-integration-and-rebase.md). Skill: `/aapp-done`.

### `aapp commit`
```text
aapp commit [ changelog "<text>" ] [ note "<text>" ] [ agent <A> vendor <V> model <M> ] "<msg>"
aapp commit request <n> [ note "<text>" ] [ agent <A> vendor <V> model <M> ] "<msg>"
aapp commit amend [ msg "<msg>" ] [ changelog "<text>" ] [ note "<text>" ] [ agent <A> vendor <V> model <M> ]
aapp commit adopt <sha> [ <sha> ]... [ plan <id> ]
aapp commit record ( <sha> [ <sha> ]... | none )
```
- The message is the one text, last; the keywords come before it, in any order.
- A `🏁 Implemented` plan writes and commits no code: every form is refused, naming how to take it back `⚡ In Development`.
- `"<msg>"`: commits the staged code for the active plan in the code worktree with the attribution the repository asks for, records its hash in the plan's `Commits:`, and on the plan's first commit writes its changelog entry. **Not to be confused with `aapp plan commit`, which commits hand/agent edits to a blueprint in `.plans/`.**
- `agent`/`vendor`/`model`: the AI identity for the trailers, all three or none (or `AAPP_AGENT_*`, or `aapp.aiAgent`/`aiVendor`/`aiModel`).
- `note "<text>"`: attaches a Git note to the commit.
- `changelog "<text>"`: the entry for a fix's mini plan.
- `amend`: folds staged changes into the plan's last commit and replaces the recorded hash (the way to change an `atomic` plan after its first commit); its message is kept unless `msg` gives one.
- `adopt <sha>…`: checks commits that did not pass the kit's checks (`--no-verify`, a clean `git cherry-pick` or `git revert`) against the plan's Target Files, records them ([the commit record](12-git-plumbing.md#the-commit-record)) and lists them in the plan's `Commits:`. A file outside refuses, and none of the commits given is recorded. With `plan <id>` it checks and records only, for any plan, archived too, and leaves the plan's file as it is.
- `record`: replaces the plan's `Commits:` with the given hashes, or `none` (after a history rewrite).
- `request <n>`: the one commit of an approved group amendment request, or, in its mini plan, of an approved correction to an archived plan ([16](16-group-amendments.md)).
- `amend` in an amendment's mini plan (a correction, or a `land-now` request) whose commit did not land (a `pre-done` veto): folds the staged fix into that one commit and lands it again.

Settings: [Commits & Changelog](03-configuration-matrix.md#commits--changelog), [Attribution & Notes](03-configuration-matrix.md#attribution--notes).

### `aapp active`
```text
aapp active [ <id> | swap | clear ]
```
- *(no argument)*: shows the active-plan buffer of this checkout, or binds the single plan in development no other worktree holds.
- `<id>`: binds that plan. `swap`: back to the previous value. `clear`: empties the buffer.

### `aapp note`
```text
aapp note status
aapp note stage ( msg "<msg>" | msg-file <path> ) [ text "<text>" ] [ agent <A> vendor <V> model <M> ]
aapp note push [ <remote> ]
aapp note pull [ <remote> ]
```
- `status`: the notes remote, merge and rewrite settings, guard level and pending note buffers. A bare `aapp note` answers one line: its words and `see 'aapp help note'`.
- `stage`: prepares a note for a commit you are about to make, keyed by its message; the `post-commit` hook attaches it. `text` is the note's text (without it, the identity alone, or the text piped on standard input). With `agent`, `vendor` and `model` (all three), the note goes to `refs/notes/ai`, else `refs/notes/commits`.
- `push` / `pull`: notes to and from a remote (`aapp.notesRemote` by default; a remote named must exist); pulls merge as a union.

Settings: [Attribution & Notes](03-configuration-matrix.md#attribution--notes). Background: [05. AI Attribution](05-ai-attribution-and-notes.md).

### `aapp issue`
```text
aapp issue log <sev> <type> [ file <path> [ file <path> ]... ] [ branch <name> ] [ note "<text>" ] "<symptom>"
aapp issue hotfix [ plan ] [ file <path> [ file <path> ]... ] [ branch <name> ] [ note "<text>" ] "<symptom>"
aapp issue fix ( <num> | next-blocker ) [ file <path> [ file <path> ]... ] [ group <gid> ] [ force ] [ reason "<text>" ]
aapp issue queue <num> [ urgent | low | remove ]
aapp issue close <id> [ sha <sha> ] [ summary "<text>" ]
aapp issue abort <num> [ keep-branch ] [ force ] [ force-cleanup ] [ confirm ] [ reason "<text>" ]
aapp issue list [ <n> | all | queue ] [ confirm ]
aapp issue list note <num>
aapp issue commit "<msg>"
aapp issue branch <num> <name>
aapp issue note <num> "<text>"
```
- `log`: logs an issue: takes its id, writes the row and commits. `<sev>` is one of the kit's `Critical`, `High`, `Medium` or `Low`, in these letters; `<type>` is one word of the project's `aapp.issueTypes` (default `CORE`), in the list's letters: the area, the where, or what the issue is, a short hint and never a description. `file` fills its Location; `branch` names where its fix must land; `note` is its description, kept outside Git; the symptom comes last.
- `hotfix`: from a plan's worktree, logs a bug that blocks the plan, queues it as a plan blocker and blocks the plan, in one commit; `plan` drafts a plan for it instead of queueing; the symptom comes last.
- `fix <num>` / `fix next-blocker`: from the main checkout, opens a temporary mini plan for one queued issue in `.workspace/fix-<num>`, one fix at a time. `file <path>` declares a file beyond the issue's Location, with one `reason "<text>"` for the files declared; `group <gid>` makes the fix land on a group's feature branch; `force` overrides a `refuse` collision setting.
- `queue <num>`: clears an issue for work, at Normal, `urgent` or `low` level; `remove` takes it off. **A person's decision: agents never run it.**
- `close <id>`: closes a fixed issue: its fix lands as one commit and the row moves to the archive. `sha` and `summary` set what the archive records.
- `abort <num>`: by the issue's state. With an open fix, the fix ends (its mini plan, worktree and branch) and the issue stays queued; only `force` is taken, for a fix with recorded commits. Without one, the issue is withdrawn as wrong or unwanted, with its plan; only when a person asks. The tokens pass to `aapp plan abort`.
- `list`: the open issues (20 by default; `<n>` or `all`); with the trailing `json`, one document. `list queue`: the work queue in the order of work: the Plan Blockers (an issue once per plan it blocks), then the Urgent, Normal and Low levels, in queue order, uncapped (the pair of `aapp plan list queue`). `list note <num>`: one issue with its description and notes.
- `commit "<msg>"`: commits hand edits to existing rows of `ISSUES.md` and `issues_road_map.md` (new rows come only from `aapp issue log`).
- `branch <num> <name>`: names the branch an issue's fix must land on.
- `note <num> "<text>"`: adds a dated, signed note kept outside Git.

Settings: [Issues & Fixes](03-configuration-matrix.md#issues--fixes). Background: [03. Two Lanes](../concepts/03-two-lane-governance.md), [07. Issue Protocol](07-issue-protocol.md). Skill: `/aapp-fix`.

### `aapp pickup`
```text
aapp pickup list [ <n> | all ] [ category <cat> ] [ older-than <N>d ] [ sort age ] [ search <text> [ search <text> ]... ]
aapp pickup categories
aapp pickup add [ file <path> ] "<title>" "<description>"
aapp pickup add stdin
aapp pickup edit <key> [ file <path> ] "<title>" "<description>"
aapp pickup delete <key>
aapp pickup draft <key> [ plan <slug> | issue <sev> <type> ]
aapp pickup commit "<msg>"
```
- `list` / `categories`: lists ideas in `.plans/pickup.md` and categories under `.plans/pickup/sort/`; `search <text>` keeps the ideas whose title or description holds every text given.
- `add` / `edit` / `delete`: manages ideas in `pickup.md`; `file <path>` names an idea's detail file under `.plans/pickup/` (`file none` on `edit` removes it). `edit` replaces the title and the description; without `file` the file stays.
- `<key>`: an idea's exact title, or its index from the last `list`.
- `draft`: promotes an idea to a draft plan, or to an issue: `<sev>` one of `Critical`, `High`, `Medium`, `Low` and `<type>` one of the project's `aapp.issueTypes` (default `CORE`), each exactly as its list writes it.
- `commit "<msg>"`: validates and commits hand edits to `pickup.md`.
- Each command is one commit in `.plans`, its subject `pickup(<command>): …`; the commit holds `pickup.md` (and the plan or ledgers a `draft` writes), never a file under `.plans/pickup/`.
- `.plans/pickup/` is the private store beside the idea list: detail files, `sort/` categories, scratch files and review RFCs, and any private material (transcripts, chat dumps, customer data) an idea is drawn from. It is ignored by Git, and the pre-commit hook refuses any file staged there but its `.gitignore` and `.gitkeep`, so it never reaches the remote. What may be published goes into `pickup.md` as an idea; `delete` removes an idea's detail file only after its commit lands, and `draft` keeps the plan's copy of it local.
- `on-pickup` feeds ideas: before each command commits `pickup.md`, and before `list`, its handlers may add lines (from a web form, a tracker, or private material in `.plans/pickup/`). The lines join the command's commit; on `list` they are committed alone as `pickup(pull): <n> ideas`. A failing handler, or a line `pickup commit`'s checks refuse, puts `pickup.md` back with one warning, and the command goes on ([04](04-plugin-and-hook-engine.md)).

### `aapp offline`
```text
aapp offline ( mount | unmount [ force ] | on | off | status | sync )
```
- `status`: what is staged in `.offline` while the team's provider is unreachable.
- `mount` / `unmount [force]`: creates or removes the `.offline` worktree (`force` when something is still staged).
- `on` / `off`: offline-only: the provider is not asked at all, until `off`.
- `sync`: publishes what is staged, giving each item its real id, once the provider answers.

Settings: [Offline](03-configuration-matrix.md#offline).

### `aapp companion`
```text
aapp companion add <name> ( <path> [ worktree ] | <url> ) [ track ] [ parent <parent-name> ]
aapp companion list
aapp companion status [ <name> ]
aapp companion push <name>
aapp companion remove <name> [ force ]
```
- `add`: hosts an AAPP repository under `.workspace/companion/<name>`, with its own rules, plans and guard; registers any other repository where it is, as a worktree, or as a clone. `track` also names the link in `.agents/PROJECT.MD`; `parent <parent-name>` sets the name an AAPP companion knows this project by.
- `status`: branch, uncommitted files, ahead and behind, offline; `push`: to the companion's upstream; `remove`: refuses work that would be lost, unless `force`.

Registers other repositories worked on together with this one: [17. Companion Development](17-companion-development.md). A bare `aapp companion` answers one line: its words and `see 'aapp help companion'`.

### `aapp test`
```text
aapp test [ <selector> [ <selector> ]... ] [ list ] [ strict ] [ bail ] [ jobs <n> ]
aapp test verb [ <name> [ <name> ]... ] [ list ] [ strict ] [ bail ] [ jobs <n> ]
aapp test file <name> [ <name> ]... [ list ] [ strict ] [ bail ] [ jobs <n> ]
```
- Runs the **kit's own** Perl test suites (`t/core/*.t` and `t/verb/*.t`), never your project's tests ([CONTRIBUTING.md](../../CONTRIBUTING.md)). A selector names an area, a file, a list number or a text; `verb` runs the verb suites, `file` the named files only. The modifiers come after the names: `list`, `strict`, `bail`, `jobs <n>`, then the flags `json` and `quiet`.
- Each file's lines print as it ends; the counts come last. With `json` the run's lines go to standard error and standard output holds one document: the counts, the failed tests (with their messages) and the skipped ones, also when tests fail ([08. JSON Output](08-output-json.md#a-commands-document)).

### `aapp help`
```text
aapp help [ <verb> [ full ] ]
```
- The catalog of verbs, after the legend of the notation; `<verb>` each of its forms and its arguments; `full` its refusals, effects and tests; an unknown verb is refused. The text is wrapped to `aapp.statusOutputWidth`. With `json`: the verb, its synopsis, its forms and the text ([08. JSON Output](08-output-json.md#a-commands-document)). `aapp -h` and `aapp --help` print the catalog too.

### `aapp ai`
```text
aapp ai ( status | none | lax | strict | credits )
aapp ai notes [ on | off ]
```
- `status`: the attribution mode, notes and credits settings. A bare `aapp ai` answers one line: its words and `see 'aapp help ai'`.
- `none` / `lax` / `strict` / `notes`: sets `aapp.aiAttribution`. `notes on|off`: turns parallel notes on or off (`aapp.aiNotes`) without changing the mode.
- `credits`: writes the `AI Contributors` block into `README.md`.

Settings: [Attribution & Notes](03-configuration-matrix.md#attribution--notes). Background: [05. AI Attribution](05-ai-attribution-and-notes.md).

---

## 2. Setup & Maintenance

### `aapp init`
- Sets up the repository, or brings it to the installed kit's protocol: the `.plans`, `.agents` and `.githooks` worktrees (mounted from the remote's branches when they exist), the rules and starter files, hooks, agent wiring, default settings, the Plan ID counter and the adoption checklist. Safe to run again. Walk-through: [Adopting an Existing Repository](../recipes/getting-started/adopt-existing-repo.md). It links the hook engines and the kit's skills to the installed kit (the links are ignored by Git: run `aapp init` once in each clone), copies no template into the project (templates are read from the kit) and always refreshes the kit's block in the managed documents ([Document Governance](11-document-governance.md)).

### `aapp install`
- Installs the kit for your user: `aapp` in `~/.local/bin`, its files in `${XDG_DATA_HOME:-~/.local/share}/aapp-kit/`; offers to add `~/.local/bin` to `PATH`. It then deletes the clone it ran from, unless that is a development clone ([CONTRIBUTING.md](../../CONTRIBUTING.md)).
- **`sudo ./aapp install`** (or `doas`) installs for the whole machine: the kit in `/usr/local/share/aapp-kit/`, owned by a user `aapp` without a login (created when missing), a link in `/usr/local/bin`, and the log `/var/log/aapp/kit.log`, written by the members of the group `aapp`; you become one, from your next login. No shell file is edited. It refuses, changing nothing, where a folder above the kit can be written by you (Homebrew's `/usr/local`), where the disk keeps no owners, and where the user `aapp` cannot be created: create it by hand there.
- **Root without `sudo`** (a container, CI) installs into its own home; `aapp install system` installs for the machine.
- A machine install is used in place of one in your home; what is left of that is named, to be removed by hand.
- Under `sudo` only `install`, `upgrade`, `uninstall`, `version`, `help`, `hooks add`, `hooks remove`, `config set`, `config add` and `config unset` run; any other command is refused, as it would run the project's hooks and plugins as root.

### `aapp config`
```text
aapp config set <key> <value> [ system | user | project ] [ repo <path> | all ]
aapp config add <key> <value> [ system | user | project ] [ repo <path> | all ]
aapp config unset <key> [ system | user | project ] [ repo <path> | all ]
aapp config get <key>
aapp config list [ all ]
```
- `set`: gives a setting one value, checked first; `add`: one more value of a key that takes several; `unset`: takes it out.
- `<key>`: with `aapp.` or without it. Every key: [03. Configuration Reference](03-configuration-matrix.md).
- `system`, `user`, `project`: the system's `main.conf`, your own, or the repository's Git configuration. Left out: the place the setting belongs in ([15. Configuration Hierarchy](15-configuration-hierarchy.md)).
- `repo <path>`: another repository, by its main checkout; `all`: every repository, in a `main.conf` only.
- Only root writes the system's file: otherwise the command changes nothing and prints the `sudo` line to run.
- `get`: the value, where it comes from, and values that are set but not read; `list`: the settings that are set, with `all` the defaults too.

### `aapp upgrade`
- Fetches the latest kit (`AAPP_UPSTREAM_URL`, default the public repository) and installs it; then run `aapp init` in each project. `aapp update` is the same command.
- With a machine install: `sudo /usr/local/bin/aapp upgrade`, or `aapp upgrade system` as root. The new kit is fetched and copied as you (as `aapp` without `sudo`), never as root; when that fails the installed kit stays as it was.

### `aapp develop`
- Makes this clone the installed kit, through links, so edits are live everywhere ([CONTRIBUTING.md](../../CONTRIBUTING.md)). It refuses beside a machine install, which would be used in its place. Takes no argument; with `json` the document names the links it made ([08. JSON Output](08-output-json.md#a-commands-document)).

### `aapp uninstall`
- Removes the installed kit (`~/.local/bin/aapp` and its files). Projects keep their `.plans`, `.agents` and `.githooks`.
- Without the kit those projects are inspection-only: every commit is refused until it is installed again ([Adopting an Existing Repository](../recipes/getting-started/adopt-existing-repo.md)).
- A machine install: `sudo /usr/local/bin/aapp uninstall`, or `aapp uninstall system` as root. The logs and the user `aapp` stay.

### `aapp version`
- The installed version (also `-v`, `--version`).

### `aapp release`
```text
aapp release <version-or-bump> [ check ] [ yes ] [ push ] [ unverified ] [ no-archive ] [ no-changelog ]
```
- `<version-or-bump>`: an explicit version (`1.2.0`, `v1.0.1.alpha`) or `patch`, `minor`, `major`.
- Phase A, pre-flight (read-only): clean worktrees (plan worktrees in flight excepted), the test gate (`aapp.testCommand`), the `pre-release` gate hook, whether tags can be signed (`tag.gpgSign`), the changelog, that each commit the archive ledger records for a plan is reachable (an ancestor of the release, or carried by a `Plan-ID:` trailer), that every plan in `.plans/done/` has its archive row, and that the branches fast-forward.
- Phase B: `on-release` handlers (the kit itself uses one, `scripts/kit-on-release.sh`, to stamp its version), the changelog rolled up under the version, the plans the archive ledger lists, in completion order, moved from `.plans/done/` to `.plans/release/<tag>/plans/` with the archived issues (a plan a hook already moved out is released with a notice, its link kept as written), the release's own ledger plus `manifest.md` and `manifest.json`, a one-line summary left in the master ledger, the merge to the release branch and the tag. Any failure rolls everything back. Then `post-release` fires and the publication commands are printed (or run, with `push`).
- `check`: Phase A only, nothing changed. `yes`: no confirmation prompt. `push`: pushes the release branch, tags and plans branch afterwards. `json` (last): the release document, with its `outcome` and whether it was `pushed` ([08. JSON Output](08-output-json.md#a-commands-document)). `unverified`: records the release as unverified instead of refusing unreachable commits. `no-archive`: no bundling. `no-changelog`: no changelog check or rollup.

Settings: [Release & Templates](03-configuration-matrix.md#release--templates). Skill: `/aapp-release`.

---

## 3. Sync & Emergency Brake

### `aapp push`, `aapp pull`, `aapp sync`
```text
aapp push [ <remote> ] [ builtin | hook ]
aapp pull [ <remote> ] [ builtin | hook ]
aapp sync [ <remote> ] [ builtin | hook ]
```
- `push`: the planning worktrees to the remote; `pull`: from it, fast-forward only; `sync`: pull, then push. Every worktree must be clean first.
- `<remote>`: overrides `aapp.remote`; it must be one of the repository's remotes, else the command is refused before any fetch. `builtin` / `hook`: overrides `aapp.syncStrategy` for this run; they are words of the command, so a remote named `hook` is never meant.
- **Hooks:** a pull names each hook of the team's registry that is new, changed or gone, a push each one it adds, changes or removes; both go on ([04 §2](04-plugin-and-hook-engine.md#hooks-that-arrive-with-a-pull)).
- The progress prints as the run goes (to standard error with `json`); the result names the remote, the strategy and each worktree's outcome ([08. JSON Output](08-output-json.md#a-commands-document)).

Details: [12. Git Plumbing](12-git-plumbing.md#push-pull-and-sync). Settings: [Branches, Remote & Sync](03-configuration-matrix.md#branches-remote--sync).

### `aapp pause`
```text
aapp pause hold [ shared ] [ reason "<text>" ]
aapp pause status
aapp pause resume
```
- `pause hold`: the emergency brake. In-flight changes in every mounted worktree are set aside into named stashes, leaving the trees clean, and writes to code, rules, templates and hooks are refused until `pause resume`. Running it again while paused prints one line (since when, why) and changes nothing. `reason "<text>"` is the one text, taken whole (default `developer paused project`).
  - It refuses while a merge, rebase or cherry-pick is unfinished in any worktree.
  - Stashes include untracked files but never ignored ones (`git stash push --include-untracked`, never `--all`), so private files such as `.plans/pickup/` stay where they are. Which files were staged is recorded, and restored as unstaged.
  - All or nothing: if one worktree cannot be stashed, every stash made by that run is undone.
  - The pause is recorded in `$(git rev-parse --git-common-dir)/aapp_paused`, shared by all worktrees of the clone. While paused, only `.plans/` pickup, issue and `current/` files may change.
- `shared`: also commits `.plans/PAUSED.md`, so the pause reaches the team through `aapp push`.
- `pause status` (no arguments): whether the project is paused; when it is, the reason, time and user, the stashes and the worktrees.
- `pause resume` (no arguments): checks for commits made since the pause, restores the stashes, runs the planning health check and lifts the brake.
- `aapp pause` alone changes nothing. With `json` each command answers with one document ([08. JSON Output](08-output-json.md#a-commands-document)).

Skill: `/aapp-pause`.

---

## 4. Hooks & Plugins

```text
aapp hooks list | hooks events | hooks test <event> [ <plan-id> ]
aapp hooks add [ <path> event <event> [ timeout <seconds> ] [ mode <gate|notify> | local ] ]
aapp hooks remove <path> event <event>
aapp plugins list
```
- `hooks list`: the hooks registered on this machine with their mode, timeout and state, and the samples.
- `hooks events`: the lifecycle events catalog.
- `hooks test <event> [ <plan-id> ]`: a dry run of the event's handlers; `<event>` must be in the catalog.
- `hooks add <path> event <event>`: registers a script for the team and on this machine, or again after a change; `timeout` defaults to 10, `mode` to `notify` for a `post-*` event and `on-pickup`, else `gate`. `local`: for yourself, on this machine only.
- `hooks add` alone: registers the team's hooks that this machine lacks or has otherwise.
- `hooks remove <path> event <event>`: takes the hook out of both registries.
- With a machine install `add` and `remove` need `sudo`.
- `plugins list`: the kit's reserved plugins, then your own.

What each does: [04. Plugin & Hook Engine §9](04-plugin-and-hook-engine.md#9-hook-and-plugin-commands). Any other word that names a plugin in `.agents/skills/<name>/` runs that plugin: `aapp <name> [args…]` ([§10](04-plugin-and-hook-engine.md#10-plugins-as-commands)).

---

## 5. A Terminal-Only Day

Everything an agent does through skills, a person can do from the terminal:

```bash
aapp status                         # the briefing
aapp draft my-feature               # P-20, in .plans/current/P20-my-feature.md
#   edit §2 (design) and §4 (Target Files), answer §5, then:
aapp plan commit P-20 "design and targets"
aapp freeze-start P-20              # lock and start (own worktree with aapp.planWorktrees on)
#   work inside the Target Files, then:
git add src/
aapp commit "feat(core): add my-feature"
aapp done P-20                      # archive, integrate, close its issue
```

---

## 🧭 Continuous Navigation
- 📖 [Technical Manual](../../MANUAL.md)
- ⚙️ [Configuration Reference](03-configuration-matrix.md)
- 🍳 [Cookbook Catalog](../../COOKBOOK.md)
- 🏠 [Repository Overview](../../README.md)
