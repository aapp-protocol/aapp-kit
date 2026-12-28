---
title: Lifecycle State Machine & Execution Transitions
description: Complete specification of blueprint status taxonomy, state machine transitions, failure branches, and lifecycle commands.
---

# 🔄 Lifecycle State Machine & Execution Transitions

AAPP blueprints progress through a deterministic, version-controlled state machine designed to eliminate agent drift, hallucinated scope, and silent codebase corruption.

---

## 1. The Lifecycle Pipeline

```text
  ┌────────────┐        ┌─────────────┐        ┌──────────────┐        ┌───────────┐
  │  Idea /    │ /digest│  Incubator  │ /freeze│  Greenlight  │ /done  │  Archive  │
  │  pickup.md ├───────►│ 🟣 Under    ├───────►│  🔷 Frozen   ├───────►│  .plans/  │
  │            │        │    Review   │        │  (Locked)    │        │  done/    │
  └────────────┘        └─────────────┘        └──────────────┘        └───────────┘
                               │                      │
                        /pause │               /abort │
                               ▼                      ▼
                        ┌─────────────┐        ┌──────────────┐
                        │ ⏸️ Paused    │        │ ❌ Aborted   │
                        └─────────────┘        └──────────────┘
```

---

## 2. Status Taxonomy

Every blueprint in `.plans/current/` records its exact lifecycle state in its header (`* **Status:** <badge>`). The status badge is the authoritative single source of truth; `aapp status plans` (or `aapp plan status`) derives the board directly from `.plans/current/*.md`.

| Status Badge | Phase | Allowed Operations | Blast Radius |
| :--- | :--- | :--- | :--- |
| `🟣 Under Review` | Incubator (Draft) | Collaborative refinement, open questions, schema authoring | Unlocked (`OPEN`) |
| `📝 Refining` | Incubator (Active) | Iterative drafting, section additions, TDD declarations | Unlocked (`OPEN`) |
| `🔷 Frozen` | Backlog (Frozen) | Task checkbox updates (`[ ]` → `[x]`), status transitions | **LOCKED** (Design & files immutable) |
| `⚡ In Development` | Active Implementation | Task checklist ticks, git commits within target files | **LOCKED** (Pre-commit enforced) |
| `🏁 Implemented` | Ready for Review or Done | Task unticks, review findings, `aapp done`; no code writes or commits | **LOCKED** (Target Files held, nothing written) |
| `⏸️ Paused` | Emergency Brake / Pause | `aapp pause hold`, `aapp pause status`, `aapp pause resume` | **LOCKED** |
| `🟥 BLOCKED` | Blocked on Issue / Dep | Issue resolution, unblocking via `aapp plan unblock` / `aapp issue close` | **LOCKED** (Zero tool writes allowed) |
| `❌ Aborted` | Abandoned | Read-only historical audit in `.plans/aborted/` | Sealed |
| `✅ Done` | Archived Milestone | Read-only historical audit in `.plans/done/` or `release/` | Sealed |

---

## 3. Transition Rules & Preconditions

### 3.1 Scaffolding (`/aapp-digest` or `aapp draft`)
- **Source**: Idea in `.plans/pickup.md`, issue in `.plans/ISSUES.md`, or raw user prompt.
- **Target**: `🟣 Under Review` in `.plans/current/P<num>-<slug>.md`.
- **Preconditions**:
  - Valid alphanumeric slug (`^[a-z0-9-]+$`).
  - Next monotonic Plan ID allocated via `aapp.planId` (or the `aapp-planid` plugin).
  - Stamped with ISO 8601 date, target issue (if promoted), and default modes; writes the refine checklist to `.plans/pickup/scratch/<plan-id>.md`.
- **Commit**: Automatic atomic commit to `.plans` worktree (`plan(draft): scaffold <slug>`).

### 3.2 Freezing (`/aapp-freeze` or `aapp freeze`)
- **Source**: `🟣 Under Review` or `📝 Refining`.
- **Target**: `🔷 Frozen`.
- **Preconditions**:
  - All items under `## 5. Open Questions` must be answered or marked resolved.
  - Section `## 2. Technical Blueprint` must be populated.
  - Section `### 📂 Target Files` must declare explicit, repository-relative file paths.
  - No Target File may be one the plan's own `### 🛑 Out of Bounds` covers (`lib/docs/x.md` under `lib/`): the write guard applies Out of Bounds first and would refuse it. A broad Target with a narrower Out of Bounds (`src/` with `src/secret.py`) is fine.
  - Pair 5 Self-Protection Gate: Target files must NOT touch `.githooks/*`, `.agents/skills/aapp-*`, `.claude/settings*`, or `.cursor/rules/*`.
  - Mode records (`* **Commit Mode:**` and `* **Changelog Mode:**`) and `* **Changelog:**` line must be valid.
- **Design Lock**: Once frozen, `Header`, `§1`, `§2`, `§3` task prose, `§4`, and `§5` become immutable (`aapp plan commit` allows only checkbox ticks and appended `## 6. Change Log` lines unless explicitly unfrozen back to `📝 Refining`).

### 3.3 Activation (`/aapp-start` or `aapp start`)
- **Source**: `🔷 Frozen`. A `🟥 BLOCKED` plan whose `Blocked On` names only closed issues is unblocked first.
- **Target**: `⚡ In Development`. On a plan already there, `aapp start` is a restart: the buffer bound, a missing scratch file written; the plan untouched, no commit, no hooks.
- **Preconditions**:
  - Blueprint must be frozen.
  - Disjointness Gate: Declared target files must not overlap with another plan currently marked `⚡ In Development` (except registered shared documentation files).
  - Active Plan Buffer: Binds the local execution buffer (`.git/aapp_active_plan`) and replaces `.plans/pickup/scratch/<plan-id>.md` with the execution-invariants checklist.

### 3.4 Committing Plan Edits (`aapp plan commit`)
Lifecycle verbs commit their own changes; `aapp plan commit` commits hand/agent edits to a blueprint. Nobody, agent or person, needs raw `git` in the plans worktree.

- **Content:** `aapp plan commit <id> "<what changed>"` commits only that plan file, with the configured attribution, as `plan(refine): <id> <what changed>`, and prints `📝 [Plan] <id> committed (<sha>): <what changed>`. It refuses a missing message, an unknown plan and a plan with no changes.
- **One line, within the limit:** the message becomes the commit subject, so `plan(refine): <id> <msg>` must fit `aapp.subjectMaxLen` (default 72). The overrun is named before any Git work: `Commit subject is 81 characters; the limit is 72 (aapp.subjectMaxLen).` and `Shorten the message by 9 characters`.
- **Owner only:** a plan in development, or an in-development group plan itself, is amended only from its owning checkout (its recorded worktree, else a bound checkout). Unstarted members of an in-development group may still be refined from any checkout. Elsewhere the refusal names what to do instead: tell the developer, log an issue, or add a pickup line.
- **Design lock:** on a frozen, in-development or implemented plan, `aapp plan commit` refuses changes outside checkbox ticks (`[ ]` ↔ `[x]`) and lines appended to `## 6. Change Log`. A task is dropped (`[-]`) only through `aapp amend deviation <id> task <n.m>`.
- **Blocking:** `aapp plan block <id> <num>` sets the Status to `🟥 BLOCKED` and adds `#<num>` to `* **Blocked On:**` (the first block records the previous status, e.g. `#41 (was ⚡ In Development)`), committed as `plan(block): <id> on #<num>`; an unknown or archived issue is refused. `aapp plan unblock <id> <num>` takes a closed issue off (`plan(unblock): <id> from #<num>`), for a fix that reached the plan's parent branch as another commit (squash, cherry-pick, rebase), which `aapp issue close` and `aapp status` cannot recognise.
- **Renaming:** `aapp plan rename <id> <new-slug>` renames `current/P<N>-<old>.md` (the `P<N>-` prefix and Plan ID never change). In one commit, `plan(rename): <id> file renamed` with the new name in the body, it repairs every issue and work-queue link to the file, follows the active buffer and logs `File renamed from <old> to <new>` in the plan's §6. It refuses an empty slug, an existing target and a plan with uncommitted edits. The title line is content: reword it with `aapp plan commit`.
- **Also closes:** `aapp plan closes <id> ( add | remove ) <num>` updates `* **Also Closes:**`; `aapp done` closes those issues with the plan's commit.
- **Groups:** `aapp group add <gid> <pid> <position> "<text>"` / `aapp group remove <gid> <pid>` moves an unstarted plan into a group or out of it; `aapp group start` and `aapp group done` start and archive a group (`aapp start` and `aapp done` on a group run them); group amendments are `aapp amend` ([16. Group Amendments](16-group-amendments.md)).
- **Ledgers:** `aapp pickup commit "<msg>"` commits a hand edit of `pickup.md`; `aapp issue commit "<msg>"` commits changes to existing rows of `ISSUES.md` and `issues_road_map.md` (new rows come only from `aapp issue log`). Each edit is checked first and nothing is committed on a failure; each message names the line to fix ([13. Planning Health](13-planning-health-engine.md)).

### 3.4a One Changelog Entry per Plan (`aapp.changelogMode`)
A tool cannot know which commit completes a plan, but the plan knows what it delivers, so it declares its release note once, in its header:

```markdown
* **Changelog:** Added: Shared docs never block concurrent plans
```

- `aapp draft` pre-fills it as `Changed: <Title>`; reword it and pick `Added:`, `Changed:` or `Fixed:` while refining. `aapp freeze` refuses a missing, malformed or over-long declaration (`aapp.changelogMaxLen`).
- In `plan` mode (the default), `aapp commit` writes `- <text> (\`P-xx\`)` under `## [Unreleased]` on the plan's first commit, and replaces that line if the declaration is reworded later. Every later commit for the plan passes without touching `CHANGELOG.md`: a plan with five commits ships one bullet.
- A code commit with no active plan (a direct fix) must change `CHANGELOG.md` itself, and so must every code commit in `commit` mode.
- `aapp init` adds `CHANGELOG.md merge=union` to `.gitattributes`, so entries added on two branches are both kept when they merge.

**The entry lands with the plan's first commit.** No tool can know which commit is a plan's last, so the line is written when the plan starts committing. Its wording follows the plan's current declaration; its position reflects the start:

| Day | Commit | `## [Unreleased]` → `### Fixed` |
| :--- | :--- | :--- |
| 1 | P-60's first commit (on `develop`) | `- Parser handles empty input (P-60)` |
| 2 | a direct fix, no plan | `- Guard no longer crashes on symlinks` ← new line on top<br>`- Parser handles empty input (P-60)` |
| 3 | P-60's last commit | unchanged: the plan's line stays below the fix |

- Working on the development branch directly, a plan's line sits below anything committed after the plan started, and `git log CHANGELOG.md` shows it in the plan's first commit.
- A plan worktree integrated with `squash` arrives as one commit carrying its one line, so the question does not arise.
- To change the wording, edit the `**Changelog:**` line, commit it with `aapp plan commit`, and the next `aapp commit` updates the bullet in place.

Settings: [Commits & Changelog](03-configuration-matrix.md#commits--changelog).

### 3.4b Implemented (`🏁 Implemented`)
No verb sets it: the switch runs inside the commit of the change that triggers it, both ways.

- **Ready:** a plan or member with at least one §3 task, every one closed (ticked, or `- [-] … (DEV-<k>)` with that deviation in force), in atomic commit mode its commit recorded (`* **Commits:**`), and no review item open (no §7 finding `open` or `planned`, no §8 fix unticked); a group plan with at least one member, every member archived. A mini plan never turns implemented.
- **Triggers:** `aapp plan commit`, `aapp commit` (its `plan(record):` commit, also for `amend`, `adopt` and `record`), `aapp review flag`, `aapp review fix`, a member's `aapp done` (on its group), `aapp group add`, `aapp group remove`, `aapp amend deviation` and `aapp amend withdraw` (of a deviation). The command's message names the switch: `P-3 is now 🏁 Implemented.` or `P-3 is back ⚡ In Development.`
- **Last item after the last commit:** the tick, deviation or review answer that would close a plan's last open item is refused while a Target File, or an approved request's file, is uncommitted in the plan's checkout. The message names the files and nothing is recorded. After a refused tick: untick it, commit the files, tick it again. An uncommitted file in `.agents` only gives a warning when the plan turns implemented: every session shares that checkout, so commit it only if the change is yours. An edit made later never takes an implemented plan back.
- **Back:** an unticked task, a withdrawn deviation that closed a task, or a new finding takes the plan back `⚡ In Development`.
- **Held, not writable:** the plan keeps its Target Files from other plans (start, conflict checks, claims, the write guard's held scan) but the write guard, the pre-commit gate and `aapp commit` refuse its code, and `aapp amend request` refuses new requests.
- **Events:** `plan.implemented` and `plan.reopened` (`plan_id`, `trigger`); hooks `post-implemented` and `post-reopened`.

### 3.5 Archival (`/aapp-done` or `aapp done`)
- **Source**: `⚡ In Development` or `🏁 Implemented`.
- **Target**: Relocated to `.plans/done/` and recorded in `.plans/done/000-archive-ledger.md`.
- **Preconditions**:
  - At least one valid commit SHA must be recorded in `* **Commits:**` header.
  - Recorded commits must be reachable from git references.
  - All TDD failure assertions (if declared) must be completed (`[x]`).
  - Every §3 task of a plan or member must be closed: ticked, or dropped by `aapp amend deviation <id> task <n.m>`; `done` lists each open one.
  - Uncommitted Target Files in `.agents`, or of a plan without its own worktree, are named in a warning; `done` goes on. Uncommitted changes in the plan's own worktree refuse it.
  - Pre-done hook dispatch must exit 0.
- **Mutations**:
  - Moves blueprint file to `.plans/done/`.
  - Appends 1-line completion record to archive ledger.
  - Removes `.plans/pickup/scratch/<plan-id>.md` and prunes the plan from `.plans/plans_road_map.md` (done and abort).
  - Relocates resolved target issues from `ISSUES.md` to `000-issues-archive.md`.
  - Dispatches `post-done` lifecycle event.

### 3.6 Abandonment (`aapp plan abort`)
- **Source**: Any active blueprint in `.plans/current/`.
- **Target**: Relocated to `.plans/aborted/` as `❌ Aborted`.
- **Preconditions**:
  - Run from main checkout.
  - Worktree must be clean (or passed with `force`).
- **Mutations**:
  - Records reason in `.plans/aborted/000-aborted-ledger.md`.
  - Restores Target Issue back to `🟡 Incubated` in `ISSUES.md`.
  - Deletes plan worktree and branch (unless `keep-branch` specified).

---

## 4. Repository Onboarding (The Day 1 Loop)

When adopting AAPP in an existing codebase, onboarding is executed as a **real AAPP blueprint** under a locked Blast Radius:

1. **Initial Seed**: Running `aapp init` pre-seeds `.plans/pickup.md` with:
   ```markdown
   - [ ] Onboarding: Inspect repository codebase to populate .agents/CODEMAP.md, ARCHITECTURE.md, and .agents/PROJECT.MD
   ```
2. **Context Discovery**: Opening your AI assistant and running `/aapp-status` reports the queued `Onboarding` item in Pillar 4 (Pickup).
3. **Blueprint Scaffolding**: Running `/aapp-digest Onboarding` drafts a blueprint whose Target Files are strictly confined to `.agents/CODEMAP.md`, `ARCHITECTURE.md`, and `.agents/PROJECT.MD`.
4. **Execution & Self-Cleanup**: Running `aapp plan freeze-start <plan>` (or `/aapp-freeze` then `/aapp-start`) greenlights the agent to inspect the codebase and replace generic template placeholders with real project context.
5. **Archival**: Running `/aapp-done <plan>` archives the completed plan to `.plans/done/000-archive-ledger.md`.

---

## 🧭 Continuous Navigation
- 📖 [Technical Manual](../../MANUAL.md)
- 🍳 [Cookbook Catalog](../../COOKBOOK.md)
- 🏠 [Repository Overview](../../README.md)
