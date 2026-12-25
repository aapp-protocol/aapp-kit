# 🗺️ Plan P-165: Plan Status Shows The Whole Plan
* **Created:** 2026-11-17
* **Last Refined:** 2026-12-25
* **Target Issue:** none
* **Plan ID:** P-165
* **Changelog:** Changed: `aapp plan status <id>` shows the plan's amendments, tasks, review, branch and issues; `aapp plan list` lists the plans in lanes from the status registry, in queue order, and `aapp plan list queue` the plans queue; the switchboard hints name working commands only
* **Commit Mode:** microcommits
* **Changelog Mode:** plan
* **Status:** ⚡ In Development
* **Also Closes:** #322
* **Base:** `337ad492` (develop)
* **Worktree:** .workspace/P165 (plan/P165-plan-status-shows-the-whole-plan)
* **Commits:** `8d9ba410`, `636034d3`, `bc83034b`, `c4f2915f`, `c7fafb9d`
<!-- AAPP-PROTOCOL:START v0.9.0 -->
<!-- AAPP-INVARIANTS v0.9.0 -->
> ### ⚡ Critical Execution Invariants (Read Before Writing Code)
> 1. **Blast Radius Lock**: You are strictly confined to the files listed under `### 📂 Target Files`. If write-guard refuses an edit, **do NOT bypass it** with shell scripts or sed — ask the user to add the file to Target Files first.
> 2. **Changelog Requirement**: Every commit touching source code **must** update `CHANGELOG.md` (or `.plans/CHANGELOG.md`). Run syntax checks and automated tests *before* updating the changelog.
> 3. **Attribution Trailer**: Respect configured repo attribution (`git config aapp.aiAttribution`: `none | lax | strict | notes`). When operating in `lax` or `strict` mode, AI commits must carry standard emailless semantic trailers (`AI-Agent:`, `AI-Vendor:`, `AI-Model:`). Synthetic emails are forbidden.
> 4. **Plan-Bound Commits**: Commit implementation with `aapp commit [ note "<text>" ] [ agent <Agent> vendor <Vendor> model <Model> ] "<msg>"` (or set `AAPP_AGENT_*`) so the plan records its commits. Never stage or commit the plan file yourself — the helper commits it alone. `aapp done` archives only recorded work.
> 5. **Mid-Execution Bugs**:
>    - *Non-blocking* (a bug, gap or stale text, including outside your Target Files): do not fix it; log it as an issue (`aapp issue log <sev> <type> file <path> [ file <path> ]... "<symptom>"`) and continue your plan.
>    - *Blocking and unrelated to this plan's change* (even in one of your own Target Files): run `aapp issue hotfix file <path> [ file <path> ]... "<symptom>"` (`plan` after `hotfix` when it clearly needs its own plan) and stop; it logs the issue, queues it and blocks this plan (in a single checkout it also stashes your uncommitted work in those files). The fix runs in the main checkout (`aapp issue fix next-blocker`).
>    - *Caused by this plan's change, or in code it must rewrite anyway*: that is plan work; fix it here.
> 6. **User Documentation Sync**: If your implementation introduces or alters user-facing behavior, CLI commands/options, configuration flags, or operational workflows, you **must** update documentation in accordance with the locations and conventions defined in `.agents/PROJECT.MD` (e.g. `MANUAL.md`, `README.md`, or `docs/`). End users and adopters must never be left guessing about new or changed system behavior. Documentation files and `.agents/PROJECT.MD` are always-allowed workspace invariants.
> 7. **Architecture & Codemap Sync**: If your implementation introduces new files, functions, CLI verbs, or alters architectural boundaries, you **must** update `ARCHITECTURE.md` and `.agents/CODEMAP.md` (or repo-root `CODEMAP.md`). Both files are always-allowed workspace invariants. A group member (`* **Group:**`) leaves both to its group plan's `## Architecture & Codemap` section, which the group's `done` applies.
> 8. **Fail-Closed Invariant**: Silent fallbacks (`|| true`, `|| pwd`, unchecked defaults, empty catch blocks) are strictly prohibited. Every operation must fail closed with a clear diagnostic unless a fallback is explicitly justified in code comments and registered under §2's Fallback Inventory.
> 9. **Execution Scratchpad (Optional Helper)**: Use `.plans/pickup/scratch/<plan-id>.md` as a shared working board when a task benefits from it—jotting notes, edge cases, or breaking a large §3 task into micro-tasks to resume across sessions or delegate to subagents (tick the §3 task only once its micro-tasks are verified). Check it when resuming if non-empty, and update its `Handoff State` before yielding. Out-of-scope findings still follow Invariant 5 at once, and anything that must last goes into the plan or a commit before done/abort removes the file; never cite the scratch file in a plan, a commit or the changelog.
> 10. **Project Rules**: Apply every rule in `.agents/PROJECT.MD` while implementing: its conventions, checks and documentation targets bind this plan as much as the invariants above.
<!-- AAPP-PROTOCOL:END -->

---

## 1. Context & Architectural Goal
`aapp plan status <id>` is the one command that shows a plan, but it leaves out most of it:
- **A group member** shows its deviations, not its requests: they sit in the group's ledger.
- **A group plan** lists every request of its ledger, one line each (P-111: 268 lines, about 300 in all).
- **Task progress, review, branch, commits and issues** are not shown; the plan file must be opened.

The switchboard (`aapp plan <query>`) refuses an unknown plan word and a query that names no plan in `current/`, but its refusal names neither the plan words nor a near one, and an archived plan is not found.

`plan status` finds plans in `current/` only; an archived plan (`done/`, `aborted/`, `release/<version>/plans/`) must be opened by hand.

The `json` view keeps emoji in `status` and `title` (`#322`) and gives `file` as an absolute path (the `plan status` half of `#323`).

`aapp plan status` without an id prints the lane view, so listing plans and reporting on one share a command, while issues are listed by `aapp issue list`. Its lanes are fixed in the runner: a blocked plan or a declared `aapp.planState` status lands in the Incubator, and `json` has no blocked issues. The plans queue (`plans_road_map.md`) is shown nowhere: the lanes ignore it, and its levels and dates are read only by opening the file.

**Goal:** `plan status <id>` gives any plan, live or archived, in one screen: counts and the next step, each with the token that lists its detail. Every hint names a command that works. `json` gives the same facts to tools (a later web interface). `aapp plan list` lists the plans in lanes from the status registry, in queue order, and `aapp plan list queue` the plans queue.

---

## 2. Technical Blueprint

### 2.1 The report
A summary: one line per fact, each shown only when the plan has it, no lists. A line with detail names its token:

```text
📄 Plan: P-147 — Perl Port Leftover Cleanup
   Status      : ⚡ In Development
   Group       : P-111, member 29 of 34
   Branch      : plan/P147-perl-port-leftover-cleanup (.workspace/P147), base f8f5b49b on feature/perl-port-of-the-kit
   Commits     : 3 (microcommits)
   Issues      : closes #86, #220; blocked on #239; hotfixes 1 of 2
   Tasks       : 14/22 done; next: Task 3.3 …                → aapp plan status P-147 tasks
   Questions   : all resolved
   Amendments  : 4 requests (3 committed, 1 pending); 1 deviation → aapp plan status P-147 amendments
   Review      : 2 findings open; fixes 1/3                 → aapp plan status P-147 review
   Targets     : 61 (3 by amendment); 2 shared with P-165   → aapp plan status P-147 targets
```

- **Group:** the member's place in the group plan's `## 3. Members & Order` (`AAPP::Doc::Group::members_order`).
- **Branch:** the document's `worktree` and `base`; for a plan without a worktree, the base only.
- **Commits:** the count of the document's `commits`, and the Commit Mode.
- **Issues:** `Target Issue`, `Milestone`, `also_closes`, `Blocked On`, `emergency_hotfixes` against `aapp.maxEmergencyHotfixes`.
- **Tasks:** `AAPP::State::plan_progress`, the count `aapp status` shows (every §3 checkbox), and the first unticked `Task` line (a new reader, §2.4).
- **Questions:** the document's `open_questions` count, or `all resolved`.
- **Amendments:**
    - a member: its requests in the group's ledger (`AAPP::Amend::ledger_file`, then `requests`, the member as requester or owner), counted by state, and its `deviations` counted.
    - a plan in no group: the same from its own `### Amendments`.
    - a group plan: requests counted by state, `decisions` counted; `Members : 34 (28 done, 2 in development, …)`, the done count from `plan_progress`, the rest from each member's Status.
- **Review:** open findings (`AAPP::Review::findings`) and `AAPP::Review::counts` (fixes done of total), when §7 or §8 exist.
- **Targets:** the count (`AAPP::Doc::Targets::paths`), those added by an amendment (`(R<n> (by …))` in the entry), and those another plan holds by the start gate's own check (`AAPP::Amend::claims_for_path`: a plan in development, or an open request); a shared doc is not counted as held.

### 2.2 Detail tokens, `all` and `json`
`aapp plan status <id> [tasks | questions | amendments | review | targets | commits | members | all] [json]`:
- **A token** prints its full list after the summary's line for it: `tasks` every task with its tick; `questions` the unresolved ones; `amendments` the requests, decisions (group) and deviations, whole lines; `review` findings and fixes; `targets` every target, `(R<n>)` marking one added by an amendment and `shared with P-<n>` an overlap; `commits` each recorded commit as `<sha> <subject>`, in the Commits order (`(not found)` for a hash git cannot find); `members` (group) each member with its Status, in order.
- **`all`:** every list.
- **`json`:** the kit's envelope with the plan's facts; without a token every section is in it, with a token only that one. Emit `status` (slug) + `status_label` (plain text without emoji, matching `aapp status json`), strip emoji from `title` (`#322`), and emit repo-relative `file` (the `plan status` half of `#323`; `plan active`'s `buffer` stays in `P-236`). The fields go in `docs/reference/08-output-json.md`.
- A token the plan has no data for prints `(none)`; a token for another kind (`members` on a plan in no group) is refused, exit 1, naming the tokens that fit.

### 2.3 Archived plans
The plan is looked up through the resolver's `all` scope (`AAPP::Plan::plan_file($query, 'status', 'all')`): `current/`, then the `done`, `aborted` and `release` ledgers, by id or slug. Only `plan status` and the switchboard use `all`; every verb that changes a plan keeps `current`.
- **Status line:** `✅ Done 2026-11-17, landed f8f5b49b` from the plan's ledger row (`AAPP::Ledger::Archive` or `AAPP::Ledger::Aborted`), with its release (`in v0.9.0`, the release folder the row is in) or its abort reason.
- **Kept:** commits (still reachable), tasks, questions, amendments (`closed · landed <sha>`, `unused`, `withdrawn`), review, targets, group.
- **Dropped:** the next task, overlaps, branch and worktree (removed at `done`).
- Tokens and `json` work as for a live plan.

### 2.4 Readers
The report asks the document and the module that owns each fact; the runner holds no plan regex.
- **Head facts** (`AAPP::Doc::Head`): `header`, `type`, `plan_id`, `status_slug`, `commits`, `worktree`, `base`, `also_closes`, `emergency_hotfixes`, `header_members`.
- **Body** (`AAPP::Doc::Body`): `open_questions`, `section_lines`, `body_lines`, `checkbox_parse`.
- **Lines:** `AAPP::Doc::Targets::paths` and `target_parse`; `AAPP::Amend` (`requests`, `decisions`, `deviations`, `ledger_file`, `claims_for_path`); `AAPP::Review` (`findings`, `counts`); `AAPP::Doc::Group::members_order`.
- **Numbers:** `AAPP::State::plan_progress` (tasks, a group's members done).
- **Commit subjects:** `AAPP::Git::History::log_lines` with a new `no_walk` option: `revs` (the hashes of `commits`) read as given, no history walked, one git call (`log --no-walk=unsorted --format='%h %s'`); a hash git cannot find is named by `missing_commits` first and left out of the call.
- **Archived rows:** `AAPP::Ledger::Archive::find_by_id` and `AAPP::Ledger::Aborted::find_by_id`.
- **New:** `AAPP::Doc::Plan::next_task($doc)`: the first unticked `Task` checkbox of §3, through `body_lines` and `checkbox_parse`; undef when every task is ticked.

### 2.5 The switchboard
`aapp plan <query>` already resolves its query (`AAPP::Plan::plan_file`), names the resolved plan in its hints and refuses an unknown plan word with the known words. It changes in four places:
- **Listing hints:** `To inspect plans` names `aapp plan list` and `aapp plan list queue` (§2.6), then `aapp plan status <plan-id>`.
- **Archived plans:** the query is resolved in the `all` scope; a plan in `current/` gets both hints, an archived plan the `plan status` hint only.
- **No plan:** `No plan or plan word '<query>'.`, then the plan words; exit 1. A query close to one word (one edit, or a prefix) adds `Did you mean '<word>'?`.
- **Tokens after a plan:** `aapp plan P-165 extra` names the plan and the token not taken (today it reads `P-165` as an unknown plan word); exit 1.

### 2.6 `aapp plan list`: the lane view and the queue
Plan listings live under `list`, as issue listings do (`aapp issue list`); `plan status` reports on one plan only. `list` is a new plan word in a new runner, `AAPP::Runner::Plan::List`; the lane view leaves `AAPP::Runner::Plan::Status`.

`aapp plan list [queue] [json]`

**`aapp plan list`** groups the plans in `current/` into lanes taken from the status registry (`AAPP::Config`): one lane per registry heading, in rank order (the kit's Incubator, Frozen, In Development, BLOCKED, then each `aapp.planState.<slug>` status by its own heading and rank), then Unrecognized, shown only when a Status names no entry. No lane is hard-coded in the runner.

```text
📊 Plans (.plans/current/)

🧠 Human Thought & Refinement (The Incubator) : 14
   • P-165 (P165-plan-status-shows-the-whole-plan.md)  🟣 Under Review — Normal, queued 2026-12-25
   • P-236 (P236-json-output-conformance.md)           🟣 Under Review — Normal, queued 2026-12-25
   • P-11  (P11-airgapped-pickup.md)                   🟣 Under Review
   …
🔷 Frozen : 0
⚡ In Development : 1
   • P-238 (P238-document-cache.md) → .workspace/P238
🟥 BLOCKED : 1
   • P-151 (P151-governance-path-scope-analysis.md) — blocked on #310
```

- **Order in a lane:** the queued plans first, by level (Top, Normal, Low) and their order in the plans queue (`AAPP::Plan::queue_entries`), then the rest by id.
- **Each plan:** its file, its Status (a lane may hold several), its queue level and date when queued, its worktree when in development, its `Blocked On` issues when blocked.

`json`:
```json
{
  "lanes": [
    {
      "heading": "Human Thought & Refinement (The Incubator)",
      "statuses": ["under-review", "refining"],
      "plans": [
        { "id": "P-165", "file": ".plans/current/P165-plan-status-shows-the-whole-plan.md",
          "status": "under-review", "status_label": "Under Review",
          "queue": { "level": "normal", "queued": "2026-12-25" }, "blocked_on": [] }
      ]
    },
    { "heading": "Frozen", "statuses": ["frozen"], "plans": [] },
    { "heading": "In Development", "statuses": ["in-development"],
      "plans": [ { "id": "P-238", "file": ".plans/current/P238-document-cache.md",
                   "status": "in-development", "status_label": "In Development",
                   "queue": null, "blocked_on": [], "worktree": ".workspace/P238" } ] },
    { "heading": "BLOCKED", "statuses": ["blocked"],
      "plans": [ { "id": "P-151", "file": ".plans/current/P151-governance-path-scope-analysis.md",
                   "status": "blocked", "status_label": "BLOCKED", "queue": null, "blocked_on": ["#310"] } ] }
  ],
  "unrecognized": [],
  "active": "P-238"
}
```
- `heading` and `status_label` are plain text without emoji (as `aapp status json`); `file` is repo-relative; every plan has the same keys, `worktree` only when it has one. The kit's envelope wraps it.

**`aapp plan list queue`** lists the plans queue alone, by level, in order:

```text
🗺️ Plans queue
🔺 Top
   (none)
Normal
   • P-165 Plan Status Shows The Whole Plan     🟣 Under Review   queued 2026-12-25
   • P-236 Json Output Conformance              🟣 Under Review   queued 2026-12-25
   • P-237 Issue Archive Keeps The Observation  🟣 Under Review   queued 2026-12-25
Low
   (none)
```
- The order is the order of development: levels top to bottom, lines in their queue order.
- `json`: `levels`, a list of `{ level, plans: [ { id, title, file, status, status_label, queued } ] }`.
- `done`, `abort` and `plan queue <id> remove` take a plan off the queue; a queued plan missing from `current/` (a hand edit) is `aapp status`'s notice, not this listing's.

### 🔄 Migration & Compatibility Strategy
- **Compatibility Mode**: `Clean Break` (Default)
- **Fallback Inventory**: `None (Clean Break)`. The full lists leave the default `plan status <id>`: the targets list and a group's request list are printed by their tokens. `aapp plan status` without an id leaves the kit: it is refused as a missing `<id>`, like every plan word that takes one; the lane view is `aapp plan list`, whose `json` has `lanes` in place of the keys `in_development`, `frozen` and `incubator`.

---

## 🔨 3. Implementation Steps & Execution Checklist
*Phased progression checklist. Mark tasks completed (`[x]`) as you progress so any interrupted or resumed session knows exactly where to pick up.*

### Test inventory
- **New**, `t/core/doc_plan.t`: `test_next_task` (the first unticked `Task` line; undef when all are ticked; a Required Tests box is no task).
- **New**, `t/verb/plan/status.t`: `test_member_summary` (place in group, requests from the group ledger counted by state, a deviation), `test_plan_in_no_group_summary`, `test_group_summary_and_members`, `test_review_counts`, `test_blocked_plan_issues_line`, `test_target_held_by_another_plan`, `test_detail_tokens` (each token; `(none)`), `test_commits_token` (sha and subject in Commits order; a hash git cannot find), `test_all_token`, `test_token_of_another_kind_refused`, `test_json_sections` (with and without a token; `status` slug, `status_label`, plain `title`, repo-relative `file`), `test_archived_plans` (`done/`, `aborted/`, a release folder), `test_status_needs_a_plan` (`plan status` without an id refused as a missing `<id>`).
- **New**, `t/verb/plan/list.t`: `test_lanes_from_the_registry` (a blocked plan in the BLOCKED lane with its issues; a declared `aapp.planState` status in its own lane by rank; Unrecognized only when needed), `test_lanes_in_queue_order` (queued plans first by level and queue order, with level and date; the rest by id), `test_list_json` (`lanes`, plain `heading` and `status_label`, repo-relative `file`, `queue`, `blocked_on`, `worktree`, `active`), `test_list_queue` (levels in order, lines in queue order, `(none)` for an empty level), `test_list_queue_json`.
- **Moved:** `status.t::test_overview_buckets_by_status` to `list.t::test_lanes_by_status` (the lanes of `aapp plan list`).
- **New**, `t/verb/plan.t`: `test_switchboard_archived_plan`, `test_switchboard_near_word`, `test_switchboard_tokens_after_plan`.
- **Altered:** `t/core/git/history.t::test_log_reads` (`no_walk` with `revs`: the given commits in the given order, no history walked), `plan.t::test_plan_status_and_draft_alias` renamed `test_plan_list_and_draft_alias` (`aapp plan list` runs), `plan.t::test_prints_switchboard` (names `plan list`), `plugin_protocol.t::test_write_verb_refused_inside_plugin` (its reading verb is `aapp plan list`), `status.t::test_single_plan_lists_targets` (the list moves to the `targets` token; the summary shows the count), `status.t::test_plan_status_lists_requests` (the summary counts; the lines under `amendments`), `plan.t::test_plan_unknown_id_refused` (the new refusal with the plan words).
- **Unchanged, run:** `status.t::test_refuses_unknown_plan`, `status.t::test_status_unreadable_header_refused`, `plan.t::test_changes_nothing`, `queue.t` (the queue verb, unchanged).
- **Fixture:** A002 (`t/actions/E0.pm`) takes its overview with `aapp plan list` in place of `aapp plan status`.

### Phase 1: Readers
- [x] Task 1.1: `AAPP::Doc::Plan::next_task` (§2.4); its contract line and `test_next_task` in `doc_plan`.
- [x] Task 1.2: `log_lines` `no_walk` with `revs` (§2.4); its contract line in `git.md` and the `test_log_reads` case.

### Phase 2: The report
- [x] Task 2.1: `plan_report` prints the summary of §2.1 from the readers of §2.4, each line with detail naming its token; a member's requests from its group's ledger, counted by state; a group plan's counts.
- [x] Task 2.2: The detail tokens, `all` and `json` (§2.2); the JSON fields in `08-output-json.md`.
- [x] Task 2.3: Archived plans (§2.3): lookup through the `all` scope; the Status line from the ledger row that lists the plan; live-only lines dropped.
- [x] Task 2.4: The `status.t` tests of the inventory, `plan status` without an id refused; contract lines in `plan.md`.

### Phase 3: `aapp plan list`
- [x] Task 3.1: `list` a plan word; `AAPP::Runner::Plan::List` prints the lanes from the registry in queue order (§2.6), text and `json`; the lane view leaves `Status.pm`; A002 lists with `plan list`; `list.t` lane tests (`test_lanes_by_status`, `test_lanes_from_the_registry`, `test_lanes_in_queue_order`, `test_list_json`); contract lines in `plan.md`; the fields in `08-output-json.md`.
- [x] Task 3.2: `aapp plan list queue` (§2.6), text and `json`; `test_list_queue`, `test_list_queue_json`; contract lines in `plan.md`; the fields in `08-output-json.md`.

### Phase 4: The switchboard
- [x] Task 4.1: The switchboard's four changes (§2.5).
- [x] Task 4.2: The `plan.t` tests of the inventory, the `plugin_protocol.t` reading verb; contract lines in `plan.md` and `plugin_protocol.md`.

### Phase 5: Verification & Documentation
- [x] Task 5.1: Full suite.
- [x] Task 5.2: `CHEATSHEET.md` and `docs/reference/02-cli-commands-and-verbs.md`: what `plan status <id>` shows, its tokens, `json`, archived plans; `plan list` and `plan list queue`; the switchboard's refusal. `docs/reference/16-group-amendments.md`: `plan status <id>` counts the requests, `amendments` lists them. `AGENTS.md` (`.agents/` and `templates/seeds/`), `docs/guides/01-troubleshooting.md` and the plans queue seed's header: `plan list` for the lanes, `plan list queue` for the queue.
- [x] Task 5.3: `.agents/CODEMAP.md`: `next_task` in the `Doc/Plan.pm` entry; the `Runner/Plan/List.pm` entry.
- [x] Task 5.4: Log every finding outside the Target Files as an issue (`aapp issue log`).

---

## 💥 4. Blast Radius & System Boundaries
*Defines exactly what files may be modified or created. Serves as a strict boundary wall for execution.*

### 📂 Target Files (Modifications & Additions)
> **Rule for Execution Agent:** You are strictly forbidden from modifying any files outside of this explicit list without prior human approval.
>
> **Authoring rule:** the **first** `backticked path` on a line is the target. Everything after it is prose — the pre-commit hook ignores it, so naming another file in a description does *not* grant access to it. To add a second file, give it its own line. (`NEW FILE` and similar markers are skipped, so the path after them is used.)
- [ ] `lib/AAPP/Runner/Plan/Status.pm` -> The report of §2.1; the lane view leaves it; an id required.
- [ ] NEW FILE `lib/AAPP/Runner/Plan/List.pm` -> `aapp plan list [queue] [json]` (§2.6).
- [ ] NEW FILE `t/verb/plan/list.t` -> The `plan list` tests.
- [ ] `lib/AAPP/Runner/Plan.pm` -> `list` a plan word; the switchboard's four changes (§2.5).
- [ ] `t/actions/E0.pm` -> A002's overview through `plan list`.
- [ ] `t/core/plugin_protocol.t` -> Its reading verb is `plan list`.
- [ ] `lib/docs/core/plugin_protocol.md` -> Its contract line.
- [ ] `.agents/AGENTS.md` -> The `plan status` row splits: `plan list` lists, `plan status <id>` reports.
- [ ] `templates/seeds/AGENTS.md` -> The same row.
- [ ] `docs/guides/01-troubleshooting.md` -> `aapp plan list`.
- [ ] `templates/seeds/plans_road_map.md` -> Header: read it with `aapp plan list queue`.
- [ ] `lib/AAPP/Doc/Plan.pm` -> `next_task`.
- [ ] `lib/docs/core/doc_plan.md` -> Its contract line.
- [ ] `t/core/doc_plan.t` -> `test_next_task`.
- [ ] `lib/docs/verbs/plan.md` -> `plan status`, `plan list` and switchboard contract lines.
- [ ] `t/verb/plan/status.t` -> The report's tests; the lane test moves out.
- [ ] `t/verb/plan.t` -> The switchboard's tests.
- [ ] `docs/reference/08-output-json.md` -> The `plan status json` fields; `plan list json` and `plan list queue json`.
- [ ] `CHEATSHEET.md` -> `plan status <id>`, `plan list` and `plan list queue` rows.
- [ ] `docs/reference/02-cli-commands-and-verbs.md` -> `plan status`, `plan list` and the switchboard.
- [ ] `docs/reference/16-group-amendments.md` -> `plan status <id>` counts the requests; `amendments` lists them.
- [ ] `.agents/CODEMAP.md` -> `next_task` in the `Doc/Plan.pm` entry; the `Runner/Plan/List.pm` entry.
- [ ] `lib/AAPP/Git/History.pm` -> `log_lines` `no_walk` with `revs`.
- [ ] `lib/docs/core/git.md` -> Its contract line.
- [ ] `t/core/git/history.t` -> The `test_log_reads` case.

### 🛑 Out of Bounds (Do Not Touch)
- [ ] `lib/AAPP/Runner/Amend.pm` -> `aapp amend status` keeps its full listing.
- [ ] `lib/AAPP/State.pm` -> `plan_progress` is read, not changed.
- [ ] `lib/AAPP/Plan.pm` -> The resolver's `all` scope and `queue_entries` are used as they are.
- [ ] `lib/AAPP/Runner/Plan/Queue.pm` -> `aapp plan queue` still places plans; listing is `plan list queue`.
- [ ] `lib/AAPP/Runner/Status.pm` -> `aapp status` and its plan board keep their output.

### Amendments
- **R1** 2026-12-25 · P-165 · `lib/AAPP/Config.pm` · plan_state_slugs($heading): the registry's slugs under a heading, for the lanes of plan list (§2.6) — committed
- **R2** 2026-12-25 · P-165 · `lib/docs/core/plan_states.md` · contract line for plan_state_slugs — committed
- **R3** 2026-12-25 · P-165 · `t/core/plan_states.t` · test_sections_in_rank_order covers plan_state_slugs — committed
- **R4** 2026-12-25 · P-165 · `aapp` · plan list joins @PLUGIN_STEP_READS: a reading word, as plan status is — committed
- **DEV-1** 2026-12-25 · `lib/AAPP/Runner/Plan/List.pm` · repo_rel lives in Plan::List; Plan::Status reuses it for the json file path
- **DEV-2** 2026-12-25 · `lib/AAPP/Runner/Plan/Status.pm` · Review line reads 'N findings (M open); fixes d/t'; Target Issue read via AAPP::IssueId::issue_id_refs, so a template placeholder gives none
- **DEV-3** 2026-12-25 · `lib/AAPP/Runner/Plan.pm` · Switchboard 'To inspect plans' drops the 'aapp status plans' line for plan list, plan list queue and plan status <plan-id>
- **DEV-4** 2026-12-25 · `lib/AAPP/Runner/Plan/Status.pm` · An aborted plan's Status line starts with the 🚫 glyph: '🚫 Aborted <date>: <reason>'
- **DEV-5** 2026-12-25 · `lib/AAPP/Runner/Plan/Status.pm` · Targets adds the files of the plan's approved, committed or landed requests apart ('N + M by amendment', listed under 'by amendment:'); json targets gain source and request_state

---

## ❓ 5. Open Questions (Optional / Gate)
*Use this section ONLY for genuine, unresolved decisions requiring human input. If the design is fully determined, write `*(None — design is fully specified)*`.*
*Do NOT populate with already-decided choices or answer questions yourself.*
* [x] **Question 1:** Targets: a count and the overlaps in the summary; `targets` lists them (§2.2).
* [x] **Question 2:** `json` now, every section or one, for a later web interface (§2.2).
* [x] **Question 3:** #239 was already fixed (the unreadable header refused, `status.t::test_status_unreadable_header_refused`) and is closed on its own; not this plan's.
* [x] **Reader names (gate):** §2–§4 name the readers as the code has them (§2.4); the caller scan is redone.

---

## 📦 6. Change Log & Refinement History
* **2026-12-25:** Plan frozen and activated into ⚡ In Development via freeze-start.
*Tracks how the plan evolved across sessions.*
* **2026-11-17:** Drafted: `plan status <id>` shows the whole plan; the switchboard resolves its query.
* **2026-11-17:** Summary with detail tokens, `all` and `json`; archived plans in `done/`, `aborted/` and the release folders (Q1, Q2).
* **2026-11-17:** Waits for group `P-166`; the lookup is its `P-170`, the resolver leaves this plan's targets.
* **2026-12-25:** Refined against the code: readers by their current names (§2.4, `next_task` the one new reader), overlaps by the start gate's check, the switchboard's remaining changes (§2.5), test inventory, `16-group-amendments.md` in the targets.
* **2026-12-25:** Absorbed `#322` (`status` slug + `status_label`, strip emoji from `title`) and `plan status` repo-relative `file` (half of `#323`) from `P-236`; noted `P-229` prerequisite (`P-229` → `P-165` → `P-236`).
* **2026-12-25:** The lane view takes its lanes from the status registry; a blocked plan has its lane and its issues (§2.6).
* **2026-12-25:** The `commits` token lists each recorded commit with its subject (§2.2), read through `log_lines` `no_walk` (§2.4), as the review skill expects.
* **2026-12-25:** Plan listings move to `aapp plan list`, as issues have `aapp issue list`: the lane view in queue order and `plan list queue` (§2.6); `plan status` needs an id.
<!-- An implementation review adds `## 🔍 7. Implementation Review` (findings, `aapp review flag`) and
     `## 🧩 8. Review Fixes` (the implementer's answers, `aapp review fix`) here, written on first use.
     Neither is written by hand; `aapp review check <id>` lists what is still open (exit 1), so a
     `pre-done` gate can refuse a plan with open findings or unticked fixes. -->

