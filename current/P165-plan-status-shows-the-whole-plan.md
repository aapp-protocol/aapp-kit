# 🗺️ Plan P-165: Plan Status Shows The Whole Plan
* **Created:** 2026-11-17 | **Last Refined:** 2026-11-17
* **Target Issue / Milestone:** none
* **Plan ID:** P-165
* **Changelog:** Changed: `aapp plan status <id>` shows the plan's amendments, tasks, review, branch and issues; the switchboard hints name working commands only
* **Commit Mode:** microcommits
* **Changelog Mode:** plan
* **Status:** 🟣 Under Review
* **Base:** none
* **Commits:** none
<!-- AAPP-PROTOCOL:START v0.9.0 -->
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
>    - *Non-blocking* (a bug, gap or stale text, including outside your Target Files): do not fix it; log it as an issue (`aapp issue log <sev> <type> "<symptom>" file <path>…`) and continue your plan.
>    - *Blocking and unrelated to this plan's change* (even in one of your own Target Files): run `aapp issue hotfix "<text>" file <path>…` (add `plan` when it clearly needs its own plan) and stop; it logs the issue, queues it and blocks this plan (in a single checkout it also stashes your uncommitted work in those files). The fix runs in the main checkout (`aapp issue fix next-blocker`).
>    - *Caused by this plan's change, or in code it must rewrite anyway*: that is plan work; fix it here.
> 6. **User Documentation Sync**: If your implementation introduces or alters user-facing behavior, CLI commands/options, configuration flags, or operational workflows, you **must** update documentation in accordance with the locations and conventions defined in `.agents/PROJECT.MD` (e.g. `MANUAL.md`, `README.md`, or `docs/`). End users and adopters must never be left guessing about new or changed system behavior. Documentation files and `.agents/PROJECT.MD` are always-allowed workspace invariants.
> 7. **Architecture & Codemap Sync**: If your implementation introduces new files, functions, CLI verbs, or alters architectural boundaries, you **must** update `ARCHITECTURE.md` and `.agents/CODEMAP.md` (or repo-root `CODEMAP.md`). Both files are always-allowed workspace invariants. A group member (`* **Group:**`) leaves both to its group plan's `## Architecture & Codemap` section, which the group's `done` applies.
> 8. **Fail-Closed Invariant**: Silent fallbacks (`|| true`, `|| pwd`, unchecked defaults, empty catch blocks) are strictly prohibited. Every operation must fail closed with a clear diagnostic unless a fallback is explicitly justified in code comments and registered under §2's Fallback Inventory.
<!-- AAPP-PROTOCOL:END -->

---

## 1. Context & Architectural Goal
`aapp plan status <id>` is the one command that shows a plan, but it leaves out most of it:
- **A group member** shows its deviations, not its requests: they sit in the group's ledger.
- **A group plan** lists every request of its ledger, one line each (P-111: 268 lines, about 300 in all).
- **Task progress, review, branch, commits and issues** are not shown; the plan file must be opened.

The switchboard (`aapp plan <query>`) echoes any query into `plan status <query>` and `plan active <query>` hints, so `aapp plan amendment list` suggests `aapp plan status amendment`, a command that fails.

`plan status` finds plans in `current/` only; an archived plan (`done/`, `aborted/`, `release/<version>/plans/`) must be opened by hand.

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

- **Group:** the member's place in the group plan's `## 3. Members & Order`.
- **Branch:** from `* **Worktree:**` and `* **Base:**`; for a plan without a worktree, the base only.
- **Commits:** the count of `* **Commits:**`, and the Commit Mode.
- **Issues:** `Target Issue / Milestone`, `Also Closes`, `Blocked On`, `Emergency Hotfixes` against `aapp.maxEmergencyHotfixes`.
- **Tasks:** ticked of all `Task` lines in §3, and the first unticked one.
- **Questions:** unresolved count, or `all resolved`.
- **Amendments:**
    - a member: its requests in the group's ledger (requester or owner), counted by state, and its deviations counted.
    - a plan in no group: the same from its own `### Amendments`.
    - a group plan: requests counted by state, decisions counted; `Members : 34 (28 done, 2 in development, …)`.
- **Review:** open findings and `AAPP::Review::counts` (fixes done of total), when §7 or §8 exist.
- **Targets:** the count, those added by an amendment, and the ones another plan in development or frozen also lists (the overlap that refuses a start or calls for a rebase).

### 2.2 Detail tokens, `all` and `json`
`aapp plan status <id> [tasks | questions | amendments | review | targets | members | all] [json]`:
- **A token** prints its full list after the summary's line for it: `tasks` every task with its tick; `questions` the unresolved ones; `amendments` the requests, decisions (group) and deviations, whole lines; `review` findings and fixes; `targets` every target, `(R<n>)` marking one added by an amendment and `shared with P-<n>` an overlap; `members` (group) each member with its Status, in order.
- **`all`:** every list.
- **`json`:** the kit's envelope with the plan's facts; without a token every section is in it, with a token only that one. The fields go in `docs/reference/08-output-json.md`.
- A token the plan has no data for prints `(none)`; a token for another kind (`members` on a plan in no group) is refused, exit 1, naming the tokens that fit.

### 2.3 Archived plans
The plan is looked up in `current/`, then `done/`, then `aborted/`, then `release/<version>/plans/`: the resolver's `all` scope (`AAPP::State::resolve_plan_path`), which gains `aborted/`; no second lookup.
- **Releases:** ordered by version number, newest first (today a text sort, which puts `v0.10.0` before `v0.9.0`).
- **Matching:** as today, folder by folder: a path or file name, then `P-12` / `12` by file name and `Plan ID`, then a slug part. The first match wins.
- **Read-only:** only `plan status` and the switchboard use `all`; every verb that changes a plan keeps `current`.
- **Status line:** `✅ Done 2026-11-17, landed f8f5b49b` from the ledger of the plan's folder (`done/000-archive-ledger.md`, `aborted/000-aborted-ledger.md` with its reason, or `release/<v>/000-archive-ledger.md` with `in v0.9.0`), its row found by the plan's file link.
- **Kept:** commits (still reachable, DEV-5 of P-163), tasks, questions, amendments (`closed · landed <sha>`, `unused`, `withdrawn`), review, targets, group.
- **Dropped:** the next task, overlaps, branch and worktree (removed at `done`).
- Tokens and `json` work as for a live plan.

Every reader exists: `AAPP::State` (`plan_field`, `plan_commits`, `amend_requests`, `amend_decisions`, `amend_deviations`, `ledger_file`, `plan_target_paths`), `AAPP::Review` (`counts`, findings), `AAPP::Doc::Plan` for sections and lines. A reader missing for tasks or members is added to `AAPP::Doc::Plan`, never as a regex in the runner.

### 2.4 The switchboard
`aapp plan <query>`: the query is resolved through `AAPP::Plan::plan_file` without its error line.
- Resolves to a plan: the hints name its id (`aapp plan status P-147`, and `aapp plan active P-147` for a plan in `current/`; an archived plan gets the status hint only).
- Resolves to none: `ℹ️  No plan or plan word '<query>'.`, then the list of plan words; exit 1. A query close to one word (one edit, or a prefix) adds `Did you mean '<word>'?`.
- Tokens after the query are named in the same refusal, never dropped.

### 🔄 Migration & Compatibility Strategy
- **Compatibility Mode**: `Clean Break` (Default)
- **Fallback Inventory**: `None (Clean Break)`. The full lists leave the default `plan status <id>`: the targets list and a group's request list are printed by their tokens.

---

## 🔨 3. Implementation Steps & Execution Checklist
*Phased progression checklist. Mark tasks completed (`[x]`) as you progress so any interrupted or resumed session knows exactly where to pick up.*

### Phase 1: Readers
- [ ] Task 1.1: Tasks (ticked, total, first unticked) and a group's members in order through `AAPP::Doc::Plan`, where no reader exists; contract lines and tests in `doc_plan`.
- [ ] Task 1.2: The resolver's `all` scope searches `aborted/` after `done/`, and the release folders newest first by version number; contract line and test in `aapp_lib`.

### Phase 2: The report
- [ ] Task 2.1: `plan_report` prints the summary of §2.1, each line with detail naming its token; a member's requests from its ledger, counted by state; a group plan's counts.
- [ ] Task 2.2: The detail tokens, `all` and `json` (§2.2); the JSON fields in `08-output-json.md`.
- [ ] Task 2.3: Archived plans (§2.3): lookup through the `all` scope; the Status line from the archive ledger that lists the plan; live-only lines dropped.
- [ ] Task 2.4: Tests in `t/verb/plan/status.t`: a member with requests and a deviation, a plan in no group, a group plan (counts, `members`), a plan with review fixes, a blocked plan, an overlap, each token, `all`, `json` with and without a token, a token of the wrong kind refused, a plan in `done/`, `aborted/` and a release folder; contract lines in `plan.md`.

### Phase 3: The switchboard
- [ ] Task 3.1: `switchboard` resolves the query (§2.4); an unknown query or extra tokens exit 1 with the plan words.
- [ ] Task 3.2: Tests in `t/verb/plan.t` (a plan, an unknown word, a near word, extra tokens); contract line in `plan.md` (the query is resolved, not echoed).

### Phase 4: Verification & Documentation
- [ ] Task 4.1: Run automated test suites and verify edge cases.
- [ ] Task 4.2: `CHEATSHEET.md` and `docs/reference/02-cli-commands-and-verbs.md`: what `plan status <id>` shows, its tokens, `json`, archived plans; the switchboard's refusal.
- [ ] Task 4.3: Update `ARCHITECTURE.md` and `.agents/CODEMAP.md` if new readers were added.
- [ ] Task 4.4: Verify `CHANGELOG.md` updates and run syntax/build checks.
- [ ] Task 4.5: Log every finding outside the Target Files as an issue (`aapp issue log`); none stays in chat only.

---

## 💥 4. Blast Radius & System Boundaries
*Defines exactly what files may be modified or created. Serves as a strict boundary wall for execution.*

### 📂 Target Files (Modifications & Additions)
> **Rule for Execution Agent:** You are strictly forbidden from modifying any files outside of this explicit list without prior human approval.
>
> **Authoring rule:** the **first** `backticked path` on a line is the target. Everything after it is prose — the pre-commit hook ignores it, so naming another file in a description does *not* grant access to it. To add a second file, give it its own line. (`NEW FILE` and similar markers are skipped, so the path after them is used.)
- [ ] `lib/AAPP/Runner/Plan/Status.pm` -> The report of §2.1.
- [ ] `lib/AAPP/Runner/Plan.pm` -> The switchboard resolves its query (§2.4).
- [ ] `lib/AAPP/Doc/Plan.pm` -> Readers for tasks and a group's members, where none exists.
- [ ] `lib/docs/core/doc_plan.md` -> Their contract lines.
- [ ] `t/core/doc_plan.t` -> Their tests.
- [ ] `lib/docs/verbs/plan.md` -> `plan status` and switchboard contract lines.
- [ ] `t/verb/plan/status.t` -> The report's tests.
- [ ] `t/verb/plan.t` -> The switchboard's tests.
- [ ] `lib/AAPP/State.pm` -> The resolver's `all` scope gains `aborted/`, releases newest first.
- [ ] `lib/docs/core/aapp_lib.md` -> Its contract line.
- [ ] `t/core/aapp_lib.t` -> Its test.
- [ ] `docs/reference/08-output-json.md` -> The `plan status json` fields.
- [ ] `CHEATSHEET.md` -> `plan status <id>` row.
- [ ] `docs/reference/02-cli-commands-and-verbs.md` -> `plan status` and the switchboard.
- [ ] `ARCHITECTURE.md` -> New readers, if any.
- [ ] `.agents/CODEMAP.md` -> New readers, if any.

### 🛑 Out of Bounds (Do Not Touch)
- [ ] `lib/AAPP/Runner/Plan/Amend.pm` -> `plan amend … status` keeps its full listing.

---

## ❓ 5. Open Questions (Optional / Gate)
*Use this section ONLY for genuine, unresolved decisions requiring human input. If the design is fully determined, write `*(None — design is fully specified)*`.*
*Do NOT populate with already-decided choices or answer questions yourself.*
* [x] **Question 1:** Targets: a count and the overlaps in the summary; `targets` lists them (§2.2).
* [x] **Question 2:** `json` now, every section or one, for a later web interface (§2.2).
* [ ] **Question 3:** #239 (blank title and Status for an unreadable plan) is in the same reader: close it here (`aapp plan closes`), or leave it to the issue lane?

---

## 📦 6. Change Log & Refinement History
*Tracks how the plan evolved across sessions.*
* **2026-11-17:** Drafted: `plan status <id>` shows the whole plan; the switchboard resolves its query.
* **2026-11-17:** Summary with detail tokens, `all` and `json`; archived plans in `done/`, `aborted/` and the release folders (Q1, Q2).
<!-- An implementation review adds `## 🔍 7. Implementation Review` (findings, `aapp review flag`) and
     `## 🧩 8. Review Fixes` (the implementer's answers, `aapp review fix`) here, written on first use.
     Neither is written by hand; `aapp review check <id>` lists what is still open (exit 1), so a
     `pre-done` gate can refuse a plan with open findings or unticked fixes. -->

