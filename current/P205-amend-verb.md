# 🗺️ Plan P-205: Amend Verb
* **Created:** 2026-11-22 | **Last Refined:** 2026-11-22
* **Target Issue / Milestone:** none
* **Plan ID:** P-205
* **Changelog:** Changed: one `aapp amend` verb for every plan's amendments, its ledger found from the plan named; a request belongs to the plan that makes it; requests return to their plans at a group's done
* **Commit Mode:** microcommits
* **Changelog Mode:** plan
* **Status:** 🟣 Under Review
* **Base:** none
* **Group:** P-204
* **Commits:** none
<!-- AAPP-PROTOCOL:START v0.9.0 -->
<!-- DO NOT EDIT THIS BLOCK DIRECTLY - IT IS MANAGED BY AAPP INIT. PLACE CUSTOMIZATIONS OUTSIDE. -->
<!-- Status must be exactly ONE of: 🟣 Under Review | 📝 Refining | 🔷 Frozen | ⚡ In Development | 🟥 BLOCKED | ✅ Done
     The pre-commit hook and write-guard read this line. A 🔷 Frozen plan is an approved backlog
     specification. A ⚡ In Development plan enforces the locked blast radius during implementation.
     A plan whose Status says BLOCKED grants no commit rights at all. A ✅ Done plan is archived in
     .plans/done/ and records terminal completion in the archive ledger. -->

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
Amendments are made today through `aapp plan amend`, in two scopes: `aapp plan amend <plan-id> …` for a plan in no group and `aapp plan amend group <group-id> …` for a group's ledger, where a member names the group, not itself, and `for <owner-id>` names whose change a request is. The caller has to know which ledger an entry belongs to, and a request can be filed under a plan that did not make it.

**Goal:** one verb, `aapp amend <action> <pid> …`, for every plan (P-204 §2). `<pid>` is the plan you work on; the kit finds the ledger from that plan. A request belongs to the plan that makes it: `for` and the `group` scope token leave the kit. At a group's `done` the file requests return to the plans that made them, so a plan's file holds its own history.

---

## 2. Technical Blueprint

### 2.1 Command line
Free text comes last (P-204 §2).
```text
aapp amend request   <pid> file <path> [land now] "<why>"
aapp amend request   <pid> heading "<heading>" "<why>"
aapp amend approve   <pid> <n|a..b|all>… [land now]
aapp amend refuse    <pid> <n> "<reason>"
aapp amend withdraw  <pid> <n> "<why>"
aapp amend decision  <pid> <n> "<reason>"
aapp amend decision  <pid> heading "<heading>" "<reason>"    # aapp.amendmentApprovalRequired false
aapp amend deviation <pid> [file <path>] "<why>"
aapp amend status    <pid> [json]
```
A request number is `73`, `R73` or `r73`, as today.

### 2.2 The ledger follows the plan named
`AAPP::State::ledger_file($plan_file)` is the one resolver, reused as it is: a group plan (`is_group_plan`, by its title) keeps its own `## 📋 Amendments Ledger`; a plan whose header names a group (`plan_field($file, 'Group')`) uses its group's; any other plan its own `### Amendments`. A member id and its group id therefore name the same ledger. A `deviation` is the exception: it departs from its plan's own §2, so it is always written to that plan's `### Amendments`, never to a group ledger. A plan whose group is not in `current/` is refused, naming the group.

### 2.3 Who acts
- **`request`, `deviation`:** `<pid>` is the requester, from its own checkout (`AAPP::Plan::owner_check`), in development. `heading` is refused for a plan in no group: heading requests are the only requests against a group plan, and they change its `## Architecture & Codemap` sections.
- **`approve`, `refuse`:** any plan whose ledger holds R<n>, member or group; a person's or managing agent's step, through the governance gate as today.
- **`withdraw`:** the requester, from its own checkout; a request whose requester is archived, by an approver through the governance gate (P-177, unchanged).
- **`decision`:** from a checkout bound to a plan of the group, as today.
- **`status`:** any plan, in any status.
- **`land now`:** lands on the ledger plan's branch: a group ledger's `* **Feature Branch:**`, otherwise the parent in the plan's Base (`_parent` reads `ledger_file`, no scope).

### 2.4 A request belongs to the plan that makes it
- The owner is the requester. `for <owner-id>` leaves `request`; the request line loses its `· for P-<n>` part (`AAPP::Doc::Plan` request render and parse); the two refusals that asked for `for` go. A file that a plan outside the group in development declares is still refused.
- Every reader of a request's owner reads its requester: `AAPP::Runner::Commit` (an amendment commit carries the requester's changelog entry; a landing records in the requester's plan), `AAPP::Plan::close_requests` (records in the requester at its `done`), the amendment mini plan's head (`by <requester>`), `status`.
- `AAPP_AMENDMENT_OWNER` (set by the amendment commit for the pre-commit changelog check) becomes `AAPP_AMENDMENT`, holding `R<n>`.

### 2.5 Requests return to their plans at a group's done
- `AAPP::Runner::Amend::return_requests($group_file)`, called by the group's `done` once every member is archived and before the group is archived; its writes ride in the group's archive commit.
- Each file request line leaves the group's `### Scope Requests`. A landed request is already recorded in its plan (`AAPP::Plan::record_in_owner`, at landing); any other closed request (refused, withdrawn, unused) is appended to its requester's `### Amendments`, as its line reads.
- The requester's file is found in `done/` or `release/*/plans/` by one resolver, `AAPP::Plan::archived_file($id)`; `record_in_owner`'s callers reuse it for an archived requester. This is the one kit write into a plan file in `done/` or `release/*/plans/`.
- Heading requests, decisions and the `new member` lines (`AAPP::Plan::join_record`: requester the group, no file) stay on the group plan.

### 2.6 Commit subjects, hook and event
- Subjects `amend(<action>): <ledger-id> …` (P-156 §2.4): `amend(request): P-204 R7 from P-205`, `amend(approve): P-204 R7..R9 land now`, `amend(refuse): P-204 R7`, `amend(withdraw): P-204 R7`, `amend(decision): P-204 D3 (R7)`, `amend(deviation): P-205 DEV-2`. They replace `plan(amend): …`.
- `post-amend` and the log event: command `amend`, event the action; payload `plan_id` (the plan named), `ledger` (the ledger's plan), `r_num`, `by` (the requester, or the approver), `why`, `file`. `scope`, `subaction`, `target_id` and `owner` leave.

### 2.7 Module and catalog
`lib/AAPP/Runner/Amend.pm` is `AAPP::Runner::Plan::Amend` moved, one module; `amend` leaves `AAPP::Runner::Plan`'s words; `lib/verbs.tsv` gains the `amend` row and contract `lib/docs/verbs/amend.md`. The ledger lock stays `amend/<ledger plan>`.

### 2.8 Current groups
Every group plan in `.plans/current/` is brought to the new form once: its request lines lose `· for P-<n>`, by `aapp plan commit`; a group in development is edited by the session that owns it. Archived groups stay as they are.

### 🔄 Migration & Compatibility Strategy
- **Compatibility Mode**: `Clean Break`
- **Fallback Inventory**: `None (Clean Break)` — `aapp plan amend`, its `group <id>` scope, `for <owner-id>` and the `· for P-<n>` line part leave the kit; nothing detects or names them.

---

## 🔨 3. Implementation Steps & Execution Checklist
Order: after P-152 (it changes `lib/AAPP/Runner/Plan/Done.pm`); before P-153 (it takes the ledger words P-153 drops; both change group `done`). `ARCHITECTURE.md` and `.agents/CODEMAP.md` changes are written in P-204's `## Architecture & Codemap`.

### Phase 1: The verb
- [ ] Task 1.1: Move `lib/AAPP/Runner/Plan/Amend.pm` to `lib/AAPP/Runner/Amend.pm` with the §2.1 command line, the ledger from `AAPP::State::ledger_file`, the §2.3 checks and the §2.6 subjects, hook and event; remove `amend` from `AAPP::Runner::Plan`'s words; add the `amend` row to `lib/verbs.tsv`.
- [ ] Task 1.2: Owner = requester (§2.4) in `lib/AAPP/Doc/Plan.pm`, `lib/AAPP/Plan.pm` (`close_requests`, `freed_notice`'s hint), `lib/AAPP/Runner/Commit.pm` and `lib/AAPP/Hooks/PreCommit.pm` (`AAPP_AMENDMENT`).
- [ ] Task 1.3: `lib/AAPP/Runner/Status.pm` hints name `aapp amend status <id>` and `aapp amend approve <id> <n>`.

### Phase 2: Requests return to their plans
- [ ] Task 2.1: `AAPP::Plan::archived_file($id)` (`done/`, then `release/*/plans/`), reused by the callers of `record_in_owner`.
- [ ] Task 2.2: `AAPP::Runner::Amend::return_requests($group_file)` (§2.5), called by the group's `done` in `lib/AAPP/Runner/Plan/Done.pm` before the archive.
- [ ] Task 2.3: Bring the group plans in `.plans/current/` to the new form (§2.8).

### Phase 3: Tests and contracts
- [ ] Task 3.1: `t/verb/amend.t` from `t/verb/plan/amend.t` (deleted): both ledgers through one command, member id and group id naming one ledger, heading refused for a lone plan, no `for`, free text last, the subjects and the event payload.
- [ ] Task 3.2: A group `done` returns its requests to archived members in `done/` and `release/*/plans/` and keeps heading requests (`t/verb/plan/done.t`); request lines without `for` (`t/core/doc_plan.t`); callers updated in `t/verb/commit.t`, `t/verb/status.t`, `t/actions/E0.pm`, `t/actions/E6.pm`.
- [ ] Task 3.3: Contract `lib/docs/verbs/amend.md`; `lib/docs/verbs/plan.md` loses `amend`; `lib/docs/verbs/status.md` and `lib/docs/verbs/commit.md` follow; `CHEATSHEET.md`, `templates/seeds/AGENTS.md`, `templates/documents/group-template.md`; the always-allowed pages `MANUAL.md`, `docs/reference/16-group-amendments.md`, `docs/reference/09-event-telemetry.md`.
- [ ] Task 3.4: `./aapp test strict quiet` passes.
- [ ] Task 3.5: Log every finding outside the Target Files as an issue (`aapp issue log`); none stays in chat only.

---

## 💥 4. Blast Radius & System Boundaries

### 📂 Target Files (Modifications & Additions)
- [ ] `NEW FILE` -> `lib/AAPP/Runner/Amend.pm` -> The `amend` verb, moved from `Plan/Amend.pm`; `return_requests`.
- [ ] `lib/AAPP/Runner/Plan/Amend.pm` -> Deleted (moved to `Runner/Amend.pm`).
- [ ] `lib/AAPP/Runner/Plan.pm` -> `amend` leaves its words.
- [ ] `lib/verbs.tsv` -> The `amend` row.
- [ ] `NEW FILE` -> `lib/docs/verbs/amend.md` -> The `amend` contract.
- [ ] `lib/docs/verbs/plan.md` -> `amend` lines leave.
- [ ] `lib/docs/verbs/status.md` -> Hints name `aapp amend`.
- [ ] `lib/docs/verbs/commit.md` -> Amendment commit and landing record in the requester.
- [ ] `lib/AAPP/Doc/Plan.pm` -> Request line without `· for P-<n>`.
- [ ] `lib/AAPP/Plan.pm` -> `close_requests` records in the requester; `freed_notice` hint; `archived_file`.
- [ ] `lib/AAPP/Runner/Commit.pm` -> Owner reads requester; `AAPP_AMENDMENT`.
- [ ] `lib/AAPP/Hooks/PreCommit.pm` -> `AAPP_AMENDMENT` in the changelog check.
- [ ] `lib/AAPP/Runner/Status.pm` -> Hints name `aapp amend`.
- [ ] `lib/AAPP/Runner/Plan/Done.pm` -> The group's `done` calls `return_requests` before the archive.
- [ ] `NEW FILE` -> `t/verb/amend.t` -> The `amend` verb tests, moved from `t/verb/plan/amend.t`.
- [ ] `t/verb/plan/amend.t` -> Deleted (moved to `t/verb/amend.t`).
- [ ] `t/verb/plan/done.t` -> A group `done` returns its requests.
- [ ] `t/core/doc_plan.t` -> Request lines without `for`.
- [ ] `t/verb/commit.t` -> `aapp amend` calls; owner = requester.
- [ ] `t/verb/status.t` -> Hint assertions name `aapp amend`.
- [ ] `t/actions/E0.pm` -> `aapp amend` calls.
- [ ] `t/actions/E6.pm` -> `aapp amend` calls; no `for`.
- [ ] `CHEATSHEET.md` -> The `amend` rows.
- [ ] `templates/seeds/AGENTS.md` -> Amendment commands name `aapp amend`.
- [ ] `templates/documents/group-template.md` -> Its comment names `aapp amend`.

### 🛑 Out of Bounds (Do Not Touch)
- [ ] `lib/AAPP/Hooks/WriteGuard.pm` -> Grants of approved requests read the ledger as today.
- [ ] `lib/AAPP/MiniPlan.pm` -> The amendment mini plan stays as it is.

---

## ❓ 5. Open Questions (Optional / Gate)
* [x] **Question 1 (Deviations of a member):** A member's `deviation` stays in its own `### Amendments`: it departs from that plan's §2, not the group's. No `### Deviations` subsection in the group ledger (§2.2). Decided 2026-11-22.
* [x] **Question 2 (Landed requests at return):** §2.5's default stands: a landed request's group line leaves, since `record_in_owner` recorded it in its plan at landing; only refused, withdrawn and unused lines are appended to their plans. Decided 2026-11-22.

---

## 📦 6. Change Log & Refinement History
* **2026-11-22:** Q1: a member's deviation stays in its own `### Amendments`. Q2: landed lines leave the group at return; the rest are appended to their plans.
* **2026-11-22:** `land now` picks its branch from the ledger plan, not a scope; `new member` lines stay on the group at return.
* **2026-11-22:** Template paths as group P-173 declares them (`templates/seeds/AGENTS.md`, `templates/documents/group-template.md`); P-153 follows it for the ledger words and group `done`, not the amend module.
*Tracks how the plan evolved across sessions.*
* **2026-11-22:** Drafted from P-204 §2: one `aapp amend` verb, the ledger from `ledger_file`, owner = requester, requests return at a group's `done`.
<!-- An implementation review adds `## 🔍 7. Implementation Review` (findings, `aapp review flag`) and
     `## 🧩 8. Review Fixes` (the implementer's answers, `aapp review fix`) here, written on first use.
     Neither is written by hand; `aapp review check <id>` lists what is still open (exit 1), so a
     `pre-done` gate can refuse a plan with open findings or unticked fixes. -->

