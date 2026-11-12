# 🗺️ Plan P-119: Perl Plan Lifecycle
* **Created:** 2026-10-19 | **Last Refined:** 2026-11-03
* **Target Issue / Milestone:** none
* **Plan ID:** P-119
* **Changelog:** Changed: Port plan lifecycle and query commands directly under noun-first 'aapp plan' (lib/AAPP/Runner/Plan/) with reserved words, one module per word, and structured log event telemetry, absorbing P-139
* **Commit Mode:** microcommits
* **Changelog Mode:** plan
<!-- The plan's single CHANGELOG.md entry: `<Added|Changed|Fixed>: <one line>`. `aapp draft` pre-fills it
     from the title; reword it and pick the section while refining. `aapp commit` writes it into
     CHANGELOG.md on the plan's first code commit; `aapp freeze` refuses a missing or malformed field. -->
* **Status:** ✅ Done
* **Base:** `e04770b` (feature/perl-port-of-the-kit)
* **Worktree:** .workspace/P119 (plan/P119-perl-plan-lifecycle)
* **Group:** P-111
* **Commits:** `f6cf3eb` (feature/perl-port-of-the-kit)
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
Plan `P-119` is the fourteenth member of group `P-111` (*Perl Port Of The Kit*), absorbing `P-139` (*Plan Noun*). It ports the entire Plan Lane (`lib/cmd_plan.sh`, 4,495 lines — the largest file in the repository) and group documentation stamper/applier (`lib/group_docs.sh`, 139 lines) directly into the noun-first CLI command hierarchy under `lib/AAPP/Runner/Plan.pm` and `lib/AAPP/Runner/Plan/<Word>.pm`, supported by core modules `lib/AAPP/Plan.pm` and `lib/AAPP/GroupDocs.pm`.

In bash, every lifecycle transition (`draft -> refine -> tdd -> freeze -> start -> done`) re-runs multi-pass `awk` over `state_matrix.md`, `ISSUES.md`, and every `.plans/current/P*.md` file, and `cmd_plan.sh` embeds the entire worktree (`_wt_*`), squash (`_sq_*`), and lock-based parent branch integration (`_ig_*`) engines. In Perl, `AAPP::GroupDocs`, `AAPP::Plan`, and `AAPP::Runner::Plan::*` mutate the parsed plan AST in memory via `AAPP::State`, run `AAPP::Health` in-process, and commit `.plans` atomically via `AAPP::CommitEngine`. No word writes a plan board: `state_matrix.md` leaves the kit, the board is built only by `aapp status` (`P-118`), and the human priority order is the plans queue `.plans/plans_road_map.md` (§2.7; `.plans/pickup/perl-port-rfc.md` §3, 2026-10-31).

**Strict Noun-First Clean Break:** All legacy top-level verbs (`aapp draft`, `aapp tdd`, `aapp freeze`, `aapp start`, `aapp freeze-start`, `aapp done`, `aapp active`, `aapp plan-status`) and plan-editing forms of `aapp refine` leave the kit; each command is ported directly as `aapp plan <word>` under `lib/AAPP/Runner/Plan/<Word>.pm` with a single public `run` method. `aapp matrix` leaves with no successor word (`aapp status plans` prints the board).

**Strict Tests-vs-Code Boundary:** This plan touches **only** kit code (`lib/AAPP/GroupDocs.pm`, `lib/AAPP/Plan.pm`, `lib/AAPP/Runner/Plan.pm`, `lib/AAPP/Runner/Plan/*.pm`, `lib/cmd_plan.sh`, `lib/group_docs.sh`, `aapp`, the plans queue and board texts in `templates/`) plus `AAPP::TestRepo`'s seed of the plans queue, and switching `t/core/group_docs.t` from bash `source` wrappers to direct `AAPP::GroupDocs` calls per `P-111`'s core-wrapper rule. (`t/core/integrate.t` redesign is owned exclusively by `P-135`).

**Strict Implementation References (`D7`):**
- **Logging Events Spec (§4.5 `plan` lifecycle verbs):** `.plans/pickup/perl-port-logging-events-spec.md`
- **Tabular Verification Matrix (Epochs E1, E2, E4, E6 lifecycle verbs):** `.plans/pickup/perl-port-test-matrix-tabular-check.md`
- **Single Prepared Repository Schema (Epochs E1, E2, E4, E6, Actions A010–A039, A051–A084):** `.plans/pickup/perl-port-single-repo-schema.md`
- **Port Findings:** `.plans/pickup/perl-port-findings.md`. Check it for rows this plan owns, before start and before done.
- **Execution Order:** Runs after P-146 (`AAPP::Rebase`): `aapp plan rebase` and `done`'s automatic rebase are written against that module from the start (§2.8).

---

## 2. Technical Blueprint

### 2.1 The Noun Runner (`lib/AAPP/Runner/Plan.pm`)
- `lib/AAPP/Runner/Plan.pm` (`AAPP::Runner::Plan`): reads one parameter, the word, and calls `AAPP::Runner::Plan::<Word>->run(@rest)` through the delegate step in `AAPP::Runner`; a hyphenated word joins its parts (`freeze-start` → `FreezeStart`).
- Bare `aapp plan [query]`: the planning switchboard, keeping its query. The first parameter is a word when it is one of §2.2 (they are reserved, §2.3); anything else is the query.
- An unknown word is refused, naming every registered word of §2.2.
- `aapp help plan` lists the words; `aapp help plan <word>` prints one word's arguments, `full` its refusals and effects.

### 2.2 The Words & Module Layout (`lib/AAPP/Runner/Plan/<Word>.pm`)
Each word module implements a single public `sub run`:

| Word | Syntax | Module (`lib/AAPP/Runner/Plan/…`) | Purpose |
|---|---|---|---|
| `draft` | `aapp plan draft [slug] [issue <num> \| group [<id>]]` | `Draft.pm` | Scaffolds plan/group/member, commits `plan(draft):`. |
| `tdd` | `aapp plan tdd <id>` | `Tdd.pm` | Failure-first tests validation (§3 IDs, §4 files) and `plan(tdd):` commit. |
| `freeze` | `aapp plan freeze <id>` | `Freeze.pm` | Locks blast radius, validates §5, moves to Greenlight Zone, commits `plan(freeze):`. |
| `start` | `aapp plan start <id> [worktree <path> [branch <name>]] \| <group> [base <branch>]` | `Start.pm` | Provisions worktree/branch, binds `aapp_active_plan`, sets `⚡ In Development`. |
| `freeze-start` | `aapp plan freeze-start <id> [worktree <path> [branch <name>]]` | `FreezeStart.pm` | Atomic freeze and start combination. |
| `done` | `aapp plan done <id> [integrate … \| no-integrate]` | `Done.pm` | Verifies checklist, squashes, CAS fast-forward merges, archives to `done/`, removes the plan from `plans_road_map.md` in the same commit. |
| `active` | `aapp plan active [<id> \| swap \| clear]` | `Active.pm` | Inspects, sets, swaps, or clears the active plan buffer. |
| `status` | `aapp plan status [<id>]` | `Status.pm` | Detailed plan inspection (formerly top-level `plan-status`). |
| `queue` | `aapp plan queue <id> [top \| normal \| low \| before <id> \| remove]` | `Queue.pm` | Places or removes a plan in the plans queue `.plans/plans_road_map.md` and commits `roadmap: queue <id>` (§2.7). |
| `commit` | `aapp plan commit <id> "<what changed>"` | `Commit.pm` | Commits plan text edits with `plan(refine): <id> <what changed>` (distinguished from `aapp commit`). |
| `rename` | `aapp plan rename <id> <new-slug>` | `Rename.pm` | Renames plan slug and updates all cross-references in ledgers. |
| `block` | `aapp plan block <id> <num>` | `Block.pm` | Marks plan blocked on issue `#<num>`. |
| `unblock` | `aapp plan unblock <id> <num>` | `Unblock.pm` | Unblocks plan from issue `#<num>`. |
| `closes` | `aapp plan closes add <id> <num>` / `closes remove <id> <num>` | `Closes.pm` | Adds or removes secondary closed issues (`* **Also Closes:**`). |
| `join` | `aapp plan join <id> <group>` | `Join.pm` | Enrolls plan into group's `* **Members:**`. |
| `leave` | `aapp plan leave <id>` | `Leave.pm` | Removes plan from its group. |
| `amend` | `aapp plan amend <request\|approve\|refuse\|decision> <amend-id> …` | `Amend.pm` | Group amendment ledger management (delivered in `P-130`). |
| `abort` | `aapp plan abort <id> [reason "<text>"] [keep-branch] [force] [force-cleanup] [confirm]` | `Abort.pm` | Abandons plan, moves to `aborted/`, logs to `000-aborted-ledger.md`, removes the plan from `plans_road_map.md` in the same commit. |
| `restore` | `aapp plan restore <id> [reason "<text>"] [group <group-id>]` | `Restore.pm` | Recovers aborted plan back to `current/` (delivered in `P-145`). |
| `rebase` | `aapp plan rebase <id>` | `Rebase.pm` | Rebases a plan in `⚡ In Development` onto its parent through `AAPP::Rebase`; run again, finishes a kept stash (§2.8). |
| `conflict-check` | `aapp plan conflict-check <id> <id>… [json]` | `ConflictCheck.pm` | Detects pairwise Target Files overlaps across plans. |
| `conflict-free` | `aapp plan conflict-free [<id> \| <group>] [json]` | `ConflictFree.pm` | Computes conflict-free execution waves. |

### 2.3 Reserved Words & Disambiguation
- Every word listed in §2.2 (including `restore` delivered in `P-145`) is reserved following `aapp plan`.
- The plan resolver refuses a slug matching any reserved word (`a plan named like a plan word is named by its id: P-<n>`), ensuring `aapp plan status` is never parsed as a plan titled `status`.
- Disambiguation between `aapp plan commit` (plan text commit, prefix `plan(refine):`) and `aapp commit` (workspace code commit) is enforced in command parsing and error messages.
- On a frozen or in-development plan, `plan commit` takes only task ticks and Change Log lines; any other change is refused, naming the section.

### 2.4 Shared Core Engines in `lib/AAPP/`
- **`AAPP::Plan` (`lib/AAPP/Plan.pm`):**
  - Plan ID allocation & scaffolding via `AAPP::State::allocate_plan_id`.
  - Worktree management (`_wt_*`), squashing (`_sq_*`), CAS headless parent-locked integration (`_ig_*`).
  - Target files conflict calculation.
  - No `git rebase` or `git stash`: integrate rebases through `AAPP::Rebase` (§2.8).
  - `* **Commits:**` keeps its form, each record `` `<sha>` (<branch>) `` as the bash kit writes it: the squash records `` `<sha>` (<target branch>) ``, a rebase keeps the plan branch (`post-rewrite`, P-116). No writer drops the branch; readers take the hash (`AAPP::State::plan_commits`).
- **`AAPP::GroupDocs` (`lib/AAPP/GroupDocs.pm`):**
  - Section hashing (`Digest::SHA::sha256_hex`), stamping `<!-- aapp-base: <sha256> -->`, verification on freeze, and section replacement on group completion.

### 2.5 Logging Telemetry (`AAPP::Logger::log_event`)
Per `.plans/pickup/perl-port-logging-events-spec.md` §4.5, all plan lifecycle actions emit structured telemetry to `.git/aapp.log`:
- `post-draft`, `post-refine`, `post-tdd`, `post-freeze`, `post-start`, `post-done`, `post-active`, `post-abort`, `group.docs`.

### 2.6 Contract Consolidation (`lib/docs/verbs/plan.md`)
One single contract for the noun and all its words, `lib/docs/verbs/plan.md` (as P-138 does for `review`). Today's individual `lib/docs/verbs/<verb>.md` contracts for each moved verb (`draft.md`, `tdd.md`, `freeze.md`, `start.md`, `freeze-start.md`, `done.md`, `active.md`, `plan-status.md`, and plan forms of `refine.md`) are consolidated into `lib/docs/verbs/plan.md`. `matrix.md` is deleted: `matrix` has no successor word.

### 2.7 The Plans Queue (`.plans/plans_road_map.md`)
The human priority order of plans, mirroring the issue work queue `.plans/issues_road_map.md`:
- **Written by verbs only.** `aapp plan queue <id> [top | normal | low | before <id> | remove]` (a person's decision) places or removes a plan and commits the file alone (`roadmap: queue <id>`); `aapp plan done` and `aapp plan abort` remove their plan's line in their own commit. No hand edits, so the queue never holds a plan that left `current/`.
- **Read by** `aapp status` (`P-118`), which orders the board by it and notes a queued ID missing from `current/`.
- **Seeded** from `templates/plans_road_map.md` (by `aapp init`, `P-121`), which states the rule for agents: never queue a plan yourself.
- `templates/AGENTS.md` and the skill templates name `aapp status` for the board and the plans queue for the order, in place of `state_matrix.md` and `aapp matrix`.

### 2.8 The Rebase Word (`AAPP::Rebase`, P-146)
- **Rebase:** `aapp plan rebase <id>` (`Rebase.pm`) rebases a plan in `⚡ In Development` onto its `* **Base:**` parent with `AAPP::Rebase::rebase_onto` (work set aside as a named stash pinned by `refs/aapp/stash/<id>`, put back by id). Run again after an apply conflict was resolved, it finishes with `AAPP::Rebase::put_back`, which drops the kept stash and its ref.
- **Integrate:** `done` with `aapp.autoRebase true` rebases with `rebase_onto`. A plan behind its parent with `false`, or a rebase that stops, is refused with "rebase it first: aapp plan rebase <id>", never a git command.
- **Recorded commits:** the `post-rewrite` hook (P-116) updates the plan's `* **Commits:**` after the rebase; `done` adds no commit of its own for it (bash's `plan(rebase): … --no-verify … || true` is not carried over).
- **Hints:** `AAPP::Issue::report_unblocked` ("Next: …"), `templates/AGENTS.md`, the `aapp-start` and `aapp-done` skills, `docs/reference/10-integration-and-rebase.md` and `docs/reference/03-configuration-matrix.md` name `aapp plan rebase <id>`; no `git rebase --autostash` is left in them.
- **Abort:** `abort` of a plan blocked by hotfixes deletes `refs/aapp/stash/hotfix-<n>` for each of them; the stash stays in the list, and `aapp issue close <n>` no longer puts it back. `lib/docs/verbs/plan.md` says so in place of the `aapp_hotfix_stash` line.

### 🔄 Migration & Compatibility Strategy
- **Compatibility Mode**: `Clean Break` (Default)
- **Fallback Inventory**: `None (Clean Break)`

---

## 🔨 3. Implementation Steps & Execution Checklist

### Phase 1: GroupDocs & Shared Plan Engine (`AAPP::GroupDocs`, `AAPP::Plan`)
- [x] Task 1.1: Implement `lib/AAPP/GroupDocs.pm` (`lib/group_docs.sh`) with `group.docs` event telemetry, and switch `t/core/group_docs.t` to direct `AAPP::GroupDocs` calls.
- [x] Task 1.2: Implement `lib/AAPP/Plan.pm` covering template rendering (`plan-template.md`, `group-template.md`, `amendments-template.md`), `_wt_*` worktree management, `_sq_*` branch squashing, `_ig_*` parent-locked integration, and conflict analysis.

### Phase 2: Noun Runner & Word Modules (`lib/AAPP/Runner/Plan/`)
- [x] Task 2.1: Implement `lib/AAPP/Runner/Plan.pm` (bare switchboard, word dispatch, reserved-word guard).
- [x] Task 2.2: Implement read-only words: `Status.pm`, `ConflictCheck.pm`, `ConflictFree.pm`.
- [x] Task 2.3: Implement lifecycle words: `Draft.pm`, `Tdd.pm`, `Freeze.pm`, `Start.pm`, `FreezeStart.pm`, `Done.pm`, `Active.pm`, `Abort.pm`.
- [x] Task 2.4: Implement plan-editing words: `Commit.pm`, `Rename.pm`, `Block.pm`, `Unblock.pm`, `Closes.pm`, `Join.pm`, `Leave.pm`, `Queue.pm` (`Amend.pm` delivered in `P-130`).
- [x] Task 2.5: Wire `aapp plan` in CLI entrypoint `./aapp`.
- [x] Task 2.6: The plans queue (§2.7): `templates/plans_road_map.md`, `done`/`abort` removing their line, `templates/AGENTS.md` and the skill templates naming `aapp status` and the queue; `AAPP::TestRepo` seeds `plans_road_map.md` in place of `state_matrix.md` and its `aapp matrix` call.
- [x] Task 2.7: The rebase word (§2.8): `Rebase.pm`, `done`'s automatic rebase and refusals through `AAPP::Rebase`; the hints and documents name `aapp plan rebase`.

### Phase 3: Verification, Contract & Clean Break
- [x] Task 3.1: Run `prove -l t/core/group_docs.t` and syntax check `perl -c` across all new `lib/AAPP/Runner/Plan/*.pm` modules.
- [x] Task 3.2: Verify `./aapp plan status` and `./aapp plan queue` over current repository state.
- [x] Task 3.3: Consolidate individual lifecycle verb contracts into `lib/docs/verbs/plan.md`.
- [x] Task 3.4: Verify `CHANGELOG.md` updates.
- [x] Task 3.5: Take `draft`, `refine`, `tdd`, `plan`, `plan-status`, `matrix`, `freeze`, `start`, `freeze-start`, `done` and `active` off `@BASH_VERBS` in `lib/AAPP/Tests.pm` (`P-135`) via P-112 amendment (`aapp refine P-112 request … file lib/AAPP/Tests.pm`); the event checks waiting for them in `ported_events` must then pass.

---

## 💥 4. Blast Radius & System Boundaries

### 📂 Target Files (Modifications & Additions)
> **Rule for Execution Agent:** You are strictly forbidden from modifying any files outside of this explicit list without prior human approval.
>
> **Authoring rule:** the **first** `backticked path` on a line is the target. Everything after it is prose — the pre-commit hook ignores it, so naming another file in a description does *not* grant access to it. To add a second file, give it its own line. (`NEW FILE` and similar markers are skipped, so the path after them is used.)
- [ ] `NEW FILE` -> `lib/AAPP/GroupDocs.pm` -> Group `ARCHITECTURE.md` and `CODEMAP.md` base hash stamping, checking, and replacement with `group.docs` telemetry.
- [ ] `lib/AAPP/Plan.pm` -> Extend shared plan scaffolding, worktree (`_wt_*`), squash (`_sq_*`), parent-locked integration (`_ig_*`), and conflict analysis engine.
- [ ] `NEW FILE` -> `lib/AAPP/Runner/Plan.pm` -> Noun dispatcher, bare switchboard, and reserved words guard.
- [ ] `NEW FILE` -> `lib/AAPP/Runner/Plan/Draft.pm` -> `aapp plan draft` word runner.
- [ ] `NEW FILE` -> `lib/AAPP/Runner/Plan/Tdd.pm` -> `aapp plan tdd` word runner.
- [ ] `NEW FILE` -> `lib/AAPP/Runner/Plan/Freeze.pm` -> `aapp plan freeze` word runner.
- [ ] `NEW FILE` -> `lib/AAPP/Runner/Plan/Start.pm` -> `aapp plan start` word runner.
- [ ] `NEW FILE` -> `lib/AAPP/Runner/Plan/FreezeStart.pm` -> `aapp plan freeze-start` word runner.
- [ ] `NEW FILE` -> `lib/AAPP/Runner/Plan/Done.pm` -> `aapp plan done` word runner.
- [ ] `NEW FILE` -> `lib/AAPP/Runner/Plan/Active.pm` -> `aapp plan active` word runner.
- [ ] `NEW FILE` -> `lib/AAPP/Runner/Plan/Status.pm` -> `aapp plan status` word runner.
- [ ] `NEW FILE` -> `lib/AAPP/Runner/Plan/Queue.pm` -> `aapp plan queue` word runner.
- [ ] `NEW FILE` -> `lib/AAPP/Runner/Plan/Commit.pm` -> `aapp plan commit` word runner.
- [ ] `NEW FILE` -> `lib/AAPP/Runner/Plan/Rename.pm` -> `aapp plan rename` word runner.
- [ ] `NEW FILE` -> `lib/AAPP/Runner/Plan/Block.pm` -> `aapp plan block` word runner.
- [ ] `NEW FILE` -> `lib/AAPP/Runner/Plan/Unblock.pm` -> `aapp plan unblock` word runner.
- [ ] `NEW FILE` -> `lib/AAPP/Runner/Plan/Closes.pm` -> `aapp plan closes` word runner.
- [ ] `NEW FILE` -> `lib/AAPP/Runner/Plan/Join.pm` -> `aapp plan join` word runner.
- [ ] `NEW FILE` -> `lib/AAPP/Runner/Plan/Leave.pm` -> `aapp plan leave` word runner.
- [ ] `NEW FILE` -> `lib/AAPP/Runner/Plan/Abort.pm` -> `aapp plan abort` word runner.
- [ ] `NEW FILE` -> `lib/AAPP/Runner/Plan/ConflictCheck.pm` -> `aapp plan conflict-check` word runner.
- [ ] `NEW FILE` -> `lib/AAPP/Runner/Plan/ConflictFree.pm` -> `aapp plan conflict-free` word runner.
- [ ] `aapp` -> Dispatch `plan` and plan lifecycle words directly to `AAPP::Runner::Plan`.
- [ ] `lib/cmd_plan.sh` -> Retained for remaining callers until `P-120` or delegated to `AAPP::Plan` until `P-122`.
- [ ] `lib/group_docs.sh` -> Transitional shim delegating to `AAPP::GroupDocs` until `P-122`.
- [ ] `lib/docs/verbs/plan.md` -> Consolidated specification contract for `aapp plan` and all its lifecycle words.
- [ ] `lib/docs/verbs/matrix.md` -> Delete: `matrix` has no successor word.
- [ ] `NEW FILE` -> `templates/plans_road_map.md` -> The plans queue seed: levels and the rule for agents.
- [ ] `templates/AGENTS.md` -> Name `aapp status` for the board and the plans queue for the order (no `state_matrix.md`, no `aapp matrix`).
- [ ] `templates/skills/aapp-plan/SKILL.md` -> Read the board from `aapp status`, not `state_matrix.md`.
- [ ] `templates/skills/aapp-status/SKILL.md` -> Plan Lane from `aapp status`, not `state_matrix.md`.
- [ ] `templates/skills/aapp-start/SKILL.md` -> Drop "updated `state_matrix.md`" from the exit text.
- [ ] `templates/skills/aapp-freeze/SKILL.md` -> Drop the matrix move from the exit text.
- [ ] `templates/skills/aapp-done/SKILL.md` -> The plans queue line removed in place of the matrix update.
- [ ] `templates/skills/aapp-digest/SKILL.md` -> Drop the matrix registration from the draft text.
- [ ] `lib/AAPP/TestRepo.pm` -> Seed `.plans/plans_road_map.md` in place of `state_matrix.md` and its `aapp matrix` call.
- [ ] `t/core/group_docs.t` -> Switch from bash `source` wrappers to direct `AAPP::GroupDocs` calls.
- [ ] `NEW FILE` -> `lib/AAPP/Runner/Plan/Rebase.pm` -> `aapp plan rebase` word runner (§2.8).
- [ ] `lib/AAPP/Issue.pm` -> `report_unblocked` names `aapp plan rebase` (§2.8).
- [ ] `docs/reference/10-integration-and-rebase.md` -> Examples use `aapp plan rebase` (§2.8).
- [ ] `docs/reference/03-configuration-matrix.md` -> `aapp.autoRebase` text names `aapp plan rebase` (§2.8).
- [x] `lib/AAPP/Tests.pm` -> R101 (by P-119)
- [x] `lib/AAPP/Constants.pm` -> R102 (by P-119)
- [x] `t/core/integrate.t` -> R103 (by P-119)
- [x] `t/core/test_repo.t` -> R104 (by P-119)
- [x] `t/core/test_repo.t` -> R105 (by P-119)
- [x] `tests/verbs/plan.sh` -> R106 (by P-119)
- [x] `tests/verbs/draft.sh` -> R107 (by P-119)
- [x] `tests/verbs/freeze.sh` -> R108 (by P-119)
- [x] `tests/verbs/freeze-start.sh` -> R109 (by P-119)
- [x] `tests/verbs/done.sh` -> R110 (by P-119)
- [x] `t/core/integrate.t` -> R111 (by P-119)
- [x] `lib/AAPP/Tests.pm` -> R113 (by P-119)
- [x] `t/core/integrate.t` -> R114 (by P-119)
- [x] `lib/AAPP/HookDispatcher.pm` -> R115 (by P-119)
- [x] `lib/docs/verbs/matrix.md` -> R170 (by P-121)
- [x] `templates/AGENTS.md` -> R176 (by P-121)

### 🛑 Out of Bounds (Do Not Touch)
- [ ] `lib/AAPP/Runner/Plan/Amend.pm` -> Delivered in P-130 (*Perl Amendments Ledger*).
- [ ] `tests/verbs/refine.sh` -> Amendment assertions (lines 421–504) adapted in P-130.
- [ ] `lib/docs/verbs/draft.md` -> Merged into plan.md by P-147.
- [ ] `lib/docs/verbs/tdd.md` -> Merged into plan.md by P-147.
- [ ] `lib/docs/verbs/freeze.md` -> Merged into plan.md by P-147.
- [ ] `lib/docs/verbs/start.md` -> Merged into plan.md by P-147.
- [ ] `lib/docs/verbs/freeze-start.md` -> Merged into plan.md by P-147.
- [ ] `lib/docs/verbs/done.md` -> Merged into plan.md by P-147.
- [ ] `lib/docs/verbs/active.md` -> Merged into plan.md by P-147.
- [ ] `lib/docs/verbs/plan-status.md` -> Merged into plan.md by P-147.
- [ ] `lib/docs/verbs/refine.md` -> Leaves with refine (P-147).

### Amendments
- R101 2026-11-05 · `lib/AAPP/Tests.pm` · %LIBRARIES group_docs names AAPP::GroupDocs (by P-119, landed `f6cf3eb`)
- R102 2026-11-05 · `lib/AAPP/Constants.pm` · P-119 plan defaults: plan branch and worktree templates, integrate mode, slug cap (by P-119, landed `f6cf3eb`)
- R103 2026-11-05 · `t/core/integrate.t` · integrate.t A538: a read-only .plans/done fails the archive (bash and Perl) (by P-119, landed `f6cf3eb`)
- R104 2026-11-05 · `t/core/test_repo.t` · test_repo.t: the prepared repository seeds the plans queue, not a board (P-119 Task 2.6) (by P-119, landed `f6cf3eb`)
- R105 2026-11-05 · `t/core/test_repo.t` · test_repo.t pool D: no matrix check; a seeded plans queue holds no plan (P-119 Task 2.6) (by P-119, landed `f6cf3eb`)
- R106 2026-11-05 · `tests/verbs/plan.sh` · switchboard test accepts the noun-first names (aapp plan status, aapp plan active) (by P-119, landed `f6cf3eb`)
- R107 2026-11-05 · `tests/verbs/draft.sh` · draft test drops the state_matrix.md check; no plan word writes a board (by P-119, landed `f6cf3eb`)
- R108 2026-11-05 · `tests/verbs/freeze.sh` · freeze tests drop the state_matrix.md check; the uncommitted-edit hint may name aapp plan commit (by P-119, landed `f6cf3eb`)
- R109 2026-11-05 · `tests/verbs/freeze-start.sh` · freeze-start test: the uncommitted-edit hint may name aapp plan commit (by P-119, landed `f6cf3eb`)
- R110 2026-11-05 · `tests/verbs/done.sh` · done test: the matrix-row check leaves; done prunes the plans queue instead (by P-119, landed `f6cf3eb`)
- R111 2026-11-05 · `t/core/integrate.t` · integrate tests accept 'aapp plan done P-54 integrate' and match 'held by PID' (by P-119, landed `f6cf3eb`)
- R113 2026-11-05 · `lib/AAPP/Tests.pm` · verb_call runs a plan short form (draft, tdd, freeze, start, freeze-start, done, active, plan-status) through AAPP::Runner::Plan; they and plan leave @BASH_VERBS (by P-119, landed `f6cf3eb`)
- R114 2026-11-05 · `t/core/integrate.t` · integrate.t hook.dispatch checks name the event as step, not name (name is the handler) (by P-119, landed `f6cf3eb`)
- R115 2026-11-05 · `lib/AAPP/HookDispatcher.pm` · hook.dispatch status: a failing gate handler is veto for pre-* and failed for on-* (the handler did the step and failed) (by P-119, landed `f6cf3eb`)
- R170 2026-11-12 · `lib/docs/verbs/matrix.md` · pause CLI: aapp pause [shared] [<reason>], aapp pause status, aapp pause resume; the resume and unpause verbs go (P-121) (by P-121, landed `c8963ae`)
- R176 2026-11-12 · `templates/AGENTS.md` · pause CLI: aapp pause [shared] [<reason>], aapp pause status, aapp pause resume; the resume and unpause verbs go (P-121) (by P-121, landed `c8963ae`)

---

## ❓ 5. Open Questions (Optional / Gate)
* [x] **Question 1:** Which command rebases a plan onto its parent (§2.8)? Decided: the `rebase` word, `aapp plan rebase <id>` (`Rebase.pm`, reserved by §2.3); `start` does not rebase, and there is no alias.

---

## 📦 6. Change Log & Refinement History
* **2026-11-05:** Plan implementation completed and archived to done/.
* **2026-11-04:** Deviation (§2.6, Task 3.3): `lib/docs/verbs/plan.md` covers the new words; the moved verbs' contracts merge into it and `matrix.md` goes in P-147, once their bash suites are gone (`tests/verb_contracts_test.sh` ties each suite to its own contract).
* **2026-11-04:** Deviation (Task 3.5): `refine` and `matrix` stay on `@BASH_VERBS` until P-147; `refine` is never ported (P-111 §2: plan words here, `plan amend` P-130, `issue` words P-117, `pickup commit` P-142). `verb_call` runs the short forms through `AAPP::Runner::Plan` (R113).
* **2026-11-04:** Deviation: `done` and `abort` call the bash amendments ledger until P-130; the archive subject is `plan(done): archive <id> to done/`; the retry `done <id> integrate` logs `done.done`; `AAPP::TestRepo` deletes `state_matrix.md` (P-147).
* **2026-11-03:** `lib/AAPP/Tests.pm` leaves Out of Bounds (the guard vetoes an out-of-bounds file before an approved request); it is in neither list, and its change goes through a P-112 amendment.
* **2026-11-03:** Plan frozen and activated into ⚡ In Development via freeze-start.
* **2026-11-03:** `lib/AAPP/Tests.pm` moves from Target Files to Out of Bounds; its change goes through a P-112 amendment.
* **2026-11-03:** `abort` drops a blocked plan's kept hotfix refs (§2.8).
* **2026-11-03:** `* **Commits:**` records keep `` `<sha>` (<branch>) `` (§2.4).
* **2026-11-03:** Runs after P-146: `aapp plan rebase` (`Rebase.pm`) and `done`'s automatic rebase use `AAPP::Rebase` (§2.8); `AAPP::Plan` runs no `git rebase` or `git stash`; hints and docs name `aapp plan rebase`; `Rebase.pm`, `Issue.pm` and two `docs/reference/` pages added to Target Files; Question 1 decided.
* **2026-11-01:** Moved `Amend.pm` and amendment test suite adaptation to P-130; updated `lib/AAPP/Plan.pm` target from new file to extension.
* **2026-10-31:** No word writes a plan board; `matrix` and `Matrix.pm` go without successor; `aapp plan queue` and `.plans/plans_road_map.md`, pruned by `done`/`abort` (§2.7, `perl-port-rfc.md` §3); templates, skills and `AAPP::TestRepo` added to Target Files.
* **2026-10-29:** Takes the plan lifecycle verbs off `@BASH_VERBS` (`P-135`); `lib/AAPP/Tests.pm` moves from Out of Bounds to Target Files for that line.
* **2026-10-28:** Absorbed P-139 (Plan Noun) into P-119; restructured CLI implementation directly under `lib/AAPP/Runner/Plan.pm` and `lib/AAPP/Runner/Plan/<Word>.pm` with clean-break noun-first syntax.
* **2026-10-24:** Aligned technical blueprint, logging telemetry (`post-*` lifecycle events, `group.docs`), and execution checklist with `.plans/pickup/perl-port-logging-events-spec.md` and `.plans/pickup/perl-port-test-matrix-tabular-check.md`.
* **2026-10-19:** Plan initialized from `pickup.md` and `.plans/pickup/perl-port-rfc.md`.
* **2026-10-19:** Refined technical blueprint and blast radius per `§5.1.4` to match `lib/cmd_plan.sh` (4,495 lines) and `lib/group_docs.sh` (139 lines) contracts.
