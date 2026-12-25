# 🗺️ Plan P-165: Plan Status Shows The Whole Plan
* **Created:** 2026-11-17
* **Last Refined:** 2026-12-25
* **Target Issue:** none
* **Plan ID:** P-165
* **Changelog:** Changed: `aapp plan status <id>` shows the plan's amendments, tasks, review, branch and issues; `aapp plan status` lanes follow the status registry, a blocked plan with its issues; the switchboard hints name working commands only
* **Commit Mode:** microcommits
* **Changelog Mode:** plan
* **Status:** 🟣 Under Review
* **Also Closes:** #322
* **Base:** none
* **Commits:** none
<!-- AAPP-PROTOCOL:START v0.9.0 -->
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

**Goal:** `plan status <id>` gives any plan, live or archived, in one screen: counts and the next step, each with the token that lists its detail. Every hint names a command that works. `json` gives the same facts to tools (a later web interface).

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
- **Tasks:** `AAPP::State::plan_progress`, the count `aapp status` shows (every §3 checkbox), and the first unticked `Task` line (a new reader, §2.3).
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
`aapp plan <query>` already resolves its query (`AAPP::Plan::plan_file`), names the resolved plan in its hints and refuses an unknown plan word with the known words. It changes in three places:
- **Archived plans:** the query is resolved in the `all` scope; a plan in `current/` gets both hints, an archived plan the `plan status` hint only.
- **No plan:** `No plan or plan word '<query>'.`, then the plan words; exit 1. A query close to one word (one edit, or a prefix) adds `Did you mean '<word>'?`.
- **Tokens after a plan:** `aapp plan P-165 extra` names the plan and the token not taken (today it reads `P-165` as an unknown plan word); exit 1.

### 2.6 The lane view
`aapp plan status` without an id groups the plans in `current/` into lanes taken from the status registry (`AAPP::Config`): one lane per registry heading, in rank order (the kit's Incubator, Frozen, In Development, Blocked, then each `aapp.planState.<slug>` status by its own heading and rank), then Unrecognized for a Status no entry names.
- **Text:** each lane with its count and plans; a blocked plan names its `Blocked On` issues (`• P-12 (P12-x.md) — blocked on #239`). No lane is hard-coded in the runner.
- **`json`:** `lanes`, a list of `{ heading, statuses (slugs), plans }`, each plan `{ id, file (repo-relative), status (slug), blocked_on (ids) }`; `unrecognized` (plans as above) and `active` as now. Clean break: the fixed keys `in_development`, `frozen` and `incubator` go.

### 🔄 Migration & Compatibility Strategy
- **Compatibility Mode**: `Clean Break` (Default)
- **Fallback Inventory**: `None (Clean Break)`. The full lists leave the default `plan status <id>`: the targets list and a group's request list are printed by their tokens. The lane view's `json` keys `in_development`, `frozen` and `incubator` give way to `lanes`.

---

## 🔨 3. Implementation Steps & Execution Checklist
*Phased progression checklist. Mark tasks completed (`[x]`) as you progress so any interrupted or resumed session knows exactly where to pick up.*

### Test inventory
- **New**, `t/core/doc_plan.t`: `test_next_task` (the first unticked `Task` line; undef when all are ticked; a Required Tests box is no task).
- **New**, `t/verb/plan/status.t`: `test_member_summary` (place in group, requests from the group ledger counted by state, a deviation), `test_plan_in_no_group_summary`, `test_group_summary_and_members`, `test_review_counts`, `test_blocked_plan_issues_line`, `test_target_held_by_another_plan`, `test_detail_tokens` (each token; `(none)`), `test_commits_token` (sha and subject in Commits order; a hash git cannot find), `test_all_token`, `test_token_of_another_kind_refused`, `test_json_sections` (with and without a token; `status` slug, `status_label`, plain `title`, repo-relative `file`), `test_archived_plans` (`done/`, `aborted/`, a release folder), `test_lanes_from_the_registry` (a blocked plan in the Blocked lane with its issues; a declared `aapp.planState` status in its own lane by rank; `json` `lanes`).
- **New**, `t/verb/plan.t`: `test_switchboard_archived_plan`, `test_switchboard_near_word`, `test_switchboard_tokens_after_plan`.
- **Altered:** `t/core/git/history.t::test_log_reads` (`no_walk` with `revs`: the given commits in the given order, no history walked), `status.t::test_overview_buckets_by_status` (lanes from the registry; `json` `lanes`), `status.t::test_single_plan_lists_targets` (the list moves to the `targets` token; the summary shows the count), `status.t::test_plan_status_lists_requests` (the summary counts; the lines under `amendments`), `plan.t::test_plan_unknown_id_refused` (the new refusal with the plan words).
- **Unchanged, run:** `status.t::test_refuses_unknown_plan`, `status.t::test_status_unreadable_header_refused`, `plan.t::test_prints_switchboard`, `plan.t::test_changes_nothing`, `plan.t::test_plan_status_and_draft_alias`.

### Phase 1: Readers
- [ ] Task 1.1: `AAPP::Doc::Plan::next_task` (§2.4); its contract line and `test_next_task` in `doc_plan`.
- [ ] Task 1.2: `log_lines` `no_walk` with `revs` (§2.4); its contract line in `git.md` and the `test_log_reads` case.

### Phase 2: The report
- [ ] Task 2.1: `plan_report` prints the summary of §2.1 from the readers of §2.4, each line with detail naming its token; a member's requests from its group's ledger, counted by state; a group plan's counts.
- [ ] Task 2.2: The detail tokens, `all` and `json` (§2.2); the JSON fields in `08-output-json.md`.
- [ ] Task 2.3: Archived plans (§2.3): lookup through the `all` scope; the Status line from the ledger row that lists the plan; live-only lines dropped.
- [ ] Task 2.4: The lane view from the registry (§2.6), text and `json`; its fields in `08-output-json.md`.
- [ ] Task 2.5: The `status.t` tests of the inventory; contract lines in `plan.md`.

### Phase 3: The switchboard
- [ ] Task 3.1: The switchboard's three changes (§2.5).
- [ ] Task 3.2: The `plan.t` tests of the inventory; contract lines in `plan.md`.

### Phase 4: Verification & Documentation
- [ ] Task 4.1: Full suite.
- [ ] Task 4.2: `CHEATSHEET.md` and `docs/reference/02-cli-commands-and-verbs.md`: what `plan status <id>` shows, its tokens, `json`, archived plans; the switchboard's refusal. `docs/reference/16-group-amendments.md`: `plan status <id>` counts the requests, `amendments` lists them.
- [ ] Task 4.3: `.agents/CODEMAP.md`: `next_task` in the `Doc/Plan.pm` entry.
- [ ] Task 4.4: Log every finding outside the Target Files as an issue (`aapp issue log`).

---

## 💥 4. Blast Radius & System Boundaries
*Defines exactly what files may be modified or created. Serves as a strict boundary wall for execution.*

### 📂 Target Files (Modifications & Additions)
> **Rule for Execution Agent:** You are strictly forbidden from modifying any files outside of this explicit list without prior human approval.
>
> **Authoring rule:** the **first** `backticked path` on a line is the target. Everything after it is prose — the pre-commit hook ignores it, so naming another file in a description does *not* grant access to it. To add a second file, give it its own line. (`NEW FILE` and similar markers are skipped, so the path after them is used.)
- [ ] `lib/AAPP/Runner/Plan/Status.pm` -> The report of §2.1 and the lane view of §2.6.
- [ ] `lib/AAPP/Runner/Plan.pm` -> The switchboard's three changes (§2.5).
- [ ] `lib/AAPP/Doc/Plan.pm` -> `next_task`.
- [ ] `lib/docs/core/doc_plan.md` -> Its contract line.
- [ ] `t/core/doc_plan.t` -> `test_next_task`.
- [ ] `lib/docs/verbs/plan.md` -> `plan status` and switchboard contract lines.
- [ ] `t/verb/plan/status.t` -> The report's tests.
- [ ] `t/verb/plan.t` -> The switchboard's tests.
- [ ] `docs/reference/08-output-json.md` -> The `plan status json` fields; the lane view's `lanes`.
- [ ] `CHEATSHEET.md` -> `plan status <id>` row.
- [ ] `docs/reference/02-cli-commands-and-verbs.md` -> `plan status` and the switchboard.
- [ ] `docs/reference/16-group-amendments.md` -> `plan status <id>` counts the requests; `amendments` lists them.
- [ ] `.agents/CODEMAP.md` -> `next_task` in the `Doc/Plan.pm` entry.
- [ ] `lib/AAPP/Git/History.pm` -> `log_lines` `no_walk` with `revs`.
- [ ] `lib/docs/core/git.md` -> Its contract line.
- [ ] `t/core/git/history.t` -> The `test_log_reads` case.

### 🛑 Out of Bounds (Do Not Touch)
- [ ] `lib/AAPP/Runner/Amend.pm` -> `aapp amend status` keeps its full listing.
- [ ] `lib/AAPP/State.pm` -> `plan_progress` is read, not changed.
- [ ] `lib/AAPP/Plan.pm` -> The resolver's `all` scope is used as it is.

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
*Tracks how the plan evolved across sessions.*
* **2026-11-17:** Drafted: `plan status <id>` shows the whole plan; the switchboard resolves its query.
* **2026-11-17:** Summary with detail tokens, `all` and `json`; archived plans in `done/`, `aborted/` and the release folders (Q1, Q2).
* **2026-11-17:** Waits for group `P-166`; the lookup is its `P-170`, the resolver leaves this plan's targets.
* **2026-12-25:** Refined against the code: readers by their current names (§2.4, `next_task` the one new reader), overlaps by the start gate's check, the switchboard's remaining changes (§2.5), test inventory, `16-group-amendments.md` in the targets.
* **2026-12-25:** Absorbed `#322` (`status` slug + `status_label`, strip emoji from `title`) and `plan status` repo-relative `file` (half of `#323`) from `P-236`; noted `P-229` prerequisite (`P-229` → `P-165` → `P-236`).
* **2026-12-25:** The lane view takes its lanes from the status registry; a blocked plan has its lane and its issues (§2.6).
* **2026-12-25:** The `commits` token lists each recorded commit with its subject (§2.2), read through `log_lines` `no_walk` (§2.4), as the review skill expects.
<!-- An implementation review adds `## 🔍 7. Implementation Review` (findings, `aapp review flag`) and
     `## 🧩 8. Review Fixes` (the implementer's answers, `aapp review fix`) here, written on first use.
     Neither is written by hand; `aapp review check <id>` lists what is still open (exit 1), so a
     `pre-done` gate can refuse a plan with open findings or unticked fixes. -->

