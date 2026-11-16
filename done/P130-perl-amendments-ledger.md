# 🗺️ Plan P-130: Perl Amendments Ledger
* **Created:** 2026-10-23 | **Last Refined:** 2026-11-06
* **Target Issue / Milestone:** none
* **Plan ID:** P-130
* **Changelog:** Changed: the amendments ledger enforces each request's owner plan and reason, checks every claim on a file across plans and ledgers, emits structured telemetry, and keeps no worktree of its own
* **Commit Mode:** microcommits
* **Changelog Mode:** plan
<!-- The plan's single CHANGELOG.md entry: `<Added|Changed|Fixed>: <one line>`. `aapp draft` pre-fills it
     from the title; reword it and pick the section while refining. `aapp commit` writes it into
     CHANGELOG.md on the plan's first code commit; `aapp freeze` refuses a missing or malformed field. -->
* **Status:** ✅ Done
* **Base:** `5ca2cbb` (feature/perl-port-of-the-kit)
* **Worktree:** .workspace/P130 (plan/P130-perl-amendments-ledger)
* **Group:** P-111
* **Commits:** `3590970` (feature/perl-port-of-the-kit)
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
>    - *Non-blocking* (a bug, gap or stale text, including outside your Target Files): do not fix it; log it as an issue (`aapp issue log`) and continue your plan.
>    - *Blocking and unrelated to this plan's change* (even in one of your own Target Files): run `aapp issue hotfix "<text>" file <path>…` (add `plan` when it clearly needs its own plan) and stop; it logs the issue, queues it and blocks this plan (in a single checkout it also stashes your uncommitted work in those files). The fix runs in the main checkout (`aapp issue fix next-blocker`).
>    - *Caused by this plan's change, or in code it must rewrite anyway*: that is plan work; fix it here.
> 6. **User Documentation Sync**: If your implementation introduces or alters user-facing behavior, CLI commands/options, configuration flags, or operational workflows, you **must** update documentation in accordance with the locations and conventions defined in `.agents/PROJECT.MD` (e.g. `MANUAL.md`, `README.md`, or `docs/`). End users and adopters must never be left guessing about new or changed system behavior. Documentation files and `.agents/PROJECT.MD` are always-allowed workspace invariants.
> 7. **Architecture & Codemap Sync**: If your implementation introduces new files, functions, CLI verbs, or alters architectural boundaries, you **must** update `ARCHITECTURE.md` and `.agents/CODEMAP.md` (or repo-root `CODEMAP.md`). Both files are always-allowed workspace invariants. A group member (`* **Group:**`) leaves both to its group plan's `## Architecture & Codemap` section, which the group's `done` applies.
> 8. **Fail-Closed Invariant**: Silent fallbacks (`|| true`, `|| pwd`, unchecked defaults, empty catch blocks) are strictly prohibited. Every operation must fail closed with a clear diagnostic unless a fallback is explicitly justified in code comments and registered under §2's Fallback Inventory.
<!-- AAPP-PROTOCOL:END -->

---

## 1. Context & Architectural Goal
Amendments provide deterministic change governance across two distinct architectural scopes:
1. **Plan-Level Amendments (`aapp plan amend <plan-id>`):** Serves as the immutable **Decision Bank** audit trail for individual blueprints (both standalone plans and group members). When implementation constraints force an implementer to diverge from Section 2's approved design within declared Target Files, `deviation "<why>"` records the exact reasoning directly into the plan's own `### Amendments` section. This prevents toxic "silent drift" without requiring disruptive plan unfreezing. A plan in no group also requests files outside its Target Files here, in its own ledger (§2.2.4).
2. **Group-Level Amendments (`aapp plan amend group <group-id>`):** Coordinates cross-cutting changes, file claims, and architecture modifications across concurrent plans in a group.

**Embedded Group Ledger (Retiring the Pseudo-Plan):**
Previously, every group drafted a separate pseudo-plan (`P<N>-<slug>-amendments.md`) that burned a Plan ID, required boilerplate template headers, and mounted an idle phantom worktree. In this plan, the group amendments ledger is embedded directly inside the group plan (`.plans/current/P<group>-<slug>.md`) under `## 📋 Amendments Ledger`. A group has zero separate amendment branches and zero phantom worktrees.

**Neutral Transport Layer & Safe Propagation (P-146):**
The parent branch (`feature/<slug>`) serves as the neutral shared trunk for the group. Approved cross-plan amendment commits land on the parent branch tip under the `integrate/<parent>` lock (`aapp commit amendment <n>`). The requester is rebased onto the parent at once through `AAPP::Rebase` (P-146, wired by P-120); sibling members pick the landed commit up with `aapp plan rebase <id>`, their uncommitted work set aside under `refs/aapp/stash/<id>` and put back by id.

**Strict Implementation References (`D7`):**
- **Logging Events Spec (§4.5 `draft`, `refine`, `start`, `done`, `abort` amendment telemetry):** `.plans/pickup/perl-port-logging-events-spec.md`
- **Tabular Verification Matrix (§3.5 Lifecycle Verbs & Amendments):** `.plans/pickup/perl-port-test-matrix-tabular-check.md`
- **Single Prepared Repository Schema (Epoch E4 Actions A072–A081, Pool G):** `.plans/pickup/perl-port-single-repo-schema.md`
- **Port Findings:** `.plans/pickup/perl-port-findings.md`. Check it for rows this plan owns, before start and before done.

---

## 2. Technical Blueprint

### 2.0 Dual-Scope Command Hierarchy (`lib/AAPP/Runner/Plan/Amend.pm`)
Commands are unified under `aapp plan amend` with explicit scope routing:

```text
# 1. Plan-Level Scope (Local Decision Bank audit trail; standalone or member plans)
aapp plan amend <plan-id> deviation "<why>" [file <path>]
aapp plan amend <plan-id> note "<why>"
# A plan in no group: its own file requests (§2.2.4)
aapp plan amend <plan-id> request "<why>" file <path> [land now]
aapp plan amend <plan-id> approve <n|range|all> [land now]
aapp plan amend <plan-id> refuse <n> "<reason>"

# 2. Group-Level Scope (Cross-plan claims & group architecture coordination)
aapp plan amend group <group-id> request "<why>" file <path> [for <owner-id>] [land now]
aapp plan amend group <group-id> request "<why>" heading "<heading>"
aapp plan amend group <group-id> approve <n|range|all> [land now]
aapp plan amend group <group-id> refuse <n> "<reason>"
aapp plan amend group <group-id> decision <n> "<reason>"
aapp plan amend group <group-id> status [json]
```

**Tolerant Parsing & Batch Approvals:**
- Request identifiers accept `73`, `R73`, or `r73` interchangeably.
- Group approvals support single numbers, ranges, and `all` (e.g. `approve <group-id> 73..78 80..92` or `approve <group-id> all`), executing all approvals in a single atomic plans commit.
- The legacy bash forms (`aapp refine <amend-id> ...`) leave the kit entirely (clean break).

### 2.1 Plan-Level Deviation as the Decision Bank Audit Trail
1. A deviation records, while the plan is in development, an implementation departure from Section 2's approved design: when and why, without rewriting §2. It may name a file, which must be one of the plan's Target Files; a design departure names none:
   ```bash
   aapp plan amend <plan-id> deviation "<why>" [file <path>]
   ```
2. It creates no file claim, so it needs no approval under `hitl`, `lax` and `autonomous`; under `strict` it goes through `AAPP::Governance::check_gate` (`verify_amendment`, §2.6.3). The `"<why>"` is required.
3. The entry is recorded directly in `.plans/current/P<plan-id>.md` under `### Amendments`:
   ```markdown
   ### Amendments
   - **DEV-1** 2026-11-01 · `lib/AAPP/Config.pm` · switched from in-memory cache to atomic flock buffer because child workers lost memory state
   ```
4. When the plan archives via `aapp plan done`, this audit record is permanently preserved in `.plans/done/` as part of the immutable Decision Bank.

### 2.2 Group-Level Requests & Claim Enforcement
1. `aapp plan amend group <group-id> request "<why>" file <path> [for <owner-id>]`:
   - Requires a checkout bound to a member of `<group-id>`.
   - Mandatory `"<why>"` explaining why the file is needed.
   - The owner is enforced from group records:
     - If one plan declares the path in §4, that plan is the owner (`for` is optional and auto-filled; contradictory `for` is refused).
     - If multiple plans declare it (shared document), `for` is required.
     - If no plan declares it (new file), owner is the requester unless `for` names another group member.
     - If a plan outside the group declares it, the request is refused.
2. The next `R<n>` number is allocated inside the plans commit lock, ensuring deterministic numbering under concurrent multi-agent requests.
3. Entries are recorded under `## 📋 Amendments Ledger` in `.plans/current/P<group>-<slug>.md`.
4. **A plan in no group** requests a file at plan scope (`aapp plan amend <plan-id> request "<why>" file <path> [land now]`, `approve`, `refuse`). Its R lines go in its own `### Amendments`, numbered per plan, beside its deviations. The lease rules of §2.4 apply, with its `* **Base:**` branch as the parent; a `land now` mini plan is keyed by the plan (`amend-P<plan>-R<n>`). A group member requests at group scope; a plan-scope request from a member is refused. `heading` and `decision` are group words only: a plan in no group changes its §2 by unfreezing, and logs a departure as a deviation.

### 2.3 One Reader of Claims (`AAPP::State`)
`AAPP::State` exposes a single authoritative method (`claims_for_path($path)`). It replaces the four copies of the check: the inline scans in `AAPP::Hooks::WriteGuard` and `AAPP::Hooks::PreCommit`, the bash `_amend_check_file`, and the `start` / `freeze-start` disjointness gate. It:
- Queries design targets (§4) of all active plans across all worktrees.
- Queries all approved, uncommitted requests in `## 📋 Amendments Ledger` of all active group plans in `current/`, and in the `### Amendments` of every plan in no group.
- `approve`, `start` / `freeze-start` (disjointness gate), `WriteGuard`, and `PreCommit` all consult this single reader. A request holds its file against every other plan and group until it is `closed` (§2.4); while held, the requester's own plan may request the file again. Claims are read from the ledger states (`approved`, `committed`, `landed`), never from Target Files lines.

### 2.4 A File Request Is a One-Time Lease
1. **`with done` (the default):** the requester's one commit `aapp commit "<msg>" amendment <n>` stays on its branch (`committed`) and lands with `aapp plan done`, which closes R<n> (`closed · landed \`<sha>\``). The file is held from approval until then.
2. **`land now` (deliberate):** chosen by the developer, an orchestrator, or agents that agree. The requester may ask for it (`request … land now`); only the approval sets it (`approve <n> land now`; under `strict`, through the handler). The change is made in an amendment mini plan (`AAPP::MiniPlan`, P-150): its worktree `.workspace/amend-<group>-R<n>`, cut from the parent's tip, R<n>'s file its only declared file. Its one commit lands on the parent under the `integrate/<parent>` lock; the mini plan closes R<n> (`closed · landed \`<sha>\``) and the owner's `### Amendments` gains its line in one plans commit; the requester is rebased through `AAPP::Rebase`, and the members whose branch lacks the new tip are named with `aapp plan rebase <id>`. The file is free again. Made from the parent's tip, the change can only depend on what the parent has.
3. **One landing path:** P-129's replay of the requester's commit onto the parent leaves; every landing on the parent goes through `AAPP::MiniPlan`.
4. **A held file:** a request for it is recorded pending and names its holder (`waits for R<n> (P-<id>)`); `aapp status` shows it to both plans and the developer. When the holder's `done` or landing frees the file, the waiting request with the lowest R number is told it can be approved.
5. No word lands a held `with done` change early.

### 2.5 Embedded Group Ledger & Retirement of Pseudo-Plans
1. The group plan (`group-template.md`) seeds `## 📋 Amendments Ledger` with sections for `### Scope Requests` and `### Decisions`.
2. `templates/amendments-template.md` is retired and deleted.
3. `aapp plan start <group-id>` provisions branches and worktrees for code-writing members only. The group plan and its amendments require zero worktrees.
4. P-111 itself is in development when this lands: its amendments member's rows (`P112-perl-port-of-the-kit-amendments.md`) move by hand into P-111's `## 📋 Amendments Ledger` in one plans commit, and P-112 is archived. No code detects, names or migrates an amendments member (clean break).
5. The kit's readers of the amendments member move to the group plan's ledger: `AAPP::Plan` (`amendments_member`, `set_member`), `plan draft` (a group gets no member), `plan status`, `plan done` and `plan abort` (no `bash_call` into the bash ledger helpers), `aapp status` (its approval hint names `aapp plan amend group <id> approve <n>`), `AAPP::Review::amendment_landed`, and `AAPP::TestRepo`'s fixtures.

### 2.6 Group Decisions Across Sections
1. `aapp plan amend group <group-id> decision <n> "<reason>"` applies an approved heading request to any section of the group plan except §4 (which remains governed by file requests).
2. The design lock (`AAPP::Hooks::PreCommit`) permits changes to the group plan when accompanied by its matching `D<k>` decision record in the same commit.
3. P-130 has no gate code of its own: `approve` and `decision` call P-131's `AAPP::Governance::check_gate` with action `verify_amendment`. With `aapp.governanceHandler` set, that runs the external script under the standard protocol (the JSON payload on stdin, exit 0 approves); without one, the human approval recorded in the ledger stands.

### 2.7 Recording Members Joining a Group in Development
Under `aapp.governance` `strict` (P-131), `aapp plan draft <slug> group <id>` or `aapp plan join <plan-id> <group-id>` for a group in development appends an R-line to `## 📋 Amendments Ledger` in the same commit, and a `why "<text>"` token is required:
```markdown
- **R<n>** 2026-11-01 · <group-id> · — · new member <plan-id> (<title>): <why> — applied
```
Under `hitl`, `lax` and `autonomous` the join is free: the group plan edit alone, no R-line, no why.

### 2.8 Unified Status Inspection
`aapp plan amend group <group-id> status [json]` outputs a complete audit ledger of all requests, owners, reasons, states, and landed commit SHAs.

### 2.9 Structured Logging Telemetry (`perl-port-logging-events-spec.md` §4.5)
Amendments actions follow the kit's event pattern (as `plan.restore` / `post-restore`):
- `log_event('plan', 'amend', {...})` and the `post-amend` hook: `scope` (`"plan"`|`"group"`), `subaction` (`"deviation"`|`"request"`|`"approve"`|`"refuse"`|`"decision"`), `target_id`, `r_num`, `owner`, `why`, `file`.
- `plan.draft` / `post-draft`: `r_num`, `why` (a strict-mode join).
- `plan.done` / `post-done`: `closed_requests`; `plan.abort` / `post-abort`: `withdrawn_requests`.
- `commit.amendment` and `commit.land` stay as P-120 emits them.

### 2.10 The Bash Amendment Words Leave
The amendment words of the bash `refine` (`request`, `approve`, `refuse`, `decision`) and `plan-status <amend-id>` leave `lib/cmd_plan.sh` in this plan, so one writer keeps the ledger. The rest of the bash kit stays until P-122.

### 🔄 Migration & Compatibility Strategy
- **Compatibility Mode**: `Clean Break` (Default)
- **Fallback Inventory**: `None (Clean Break)`: a request or deviation without a why, or with an owner the records contradict, is refused; separate amendments pseudo-plans and worktrees are retired.

---

## 🔨 3. Implementation Steps & Execution Checklist

### Phase 1: The safety net
- [x] Task 1.1: Run the bash suites against the ported Perl verbs and list the assertions §2.0–2.7 contradict; each is adapted in the commit of the change that contradicts it (§2.8), no test added.

### Phase 2: Dual-Scope Runner & Claims
- [x] Task 2.0: Implement `aapp plan amend` CLI router in `lib/AAPP/Runner/Plan/Amend.pm` supporting both `aapp plan amend <plan-id>` (plan scope) and `aapp plan amend group <group-id>` (group scope) with tolerant ID parsing (`73`, `R73`, `r73`) and batch approvals (`73..78`, `all`).
- [x] Task 2.1: Plan-level deviations (`deviation "<why>" [file <path>]`), group-level requests, and the file requests of a plan in no group in its own `### Amendments`; mandatory why enforcement (§2.1, §2.2).
- [x] Task 2.2: The one reader of claims in `AAPP::State` (`claims_for_path`), consulted by `approve`, `start`/`freeze-start`, `WriteGuard`, and `PreCommit` (§2.3).
- [x] Task 2.3: `commit … amendment <n>` in `AAPP::Runner::Commit` with no `bash_call`: `with done` on the requester's branch, `land now` through an amendment mini plan (`AAPP::MiniPlan`); P-129's replay path leaves (§2.4).
- [x] Task 2.5: A request for a held file waits, named in `aapp status`; the freeing `done` or landing tells the lowest waiting R (§2.4.4).
- [x] Task 2.4: The bash `refine` amendment words and `plan-status <amend-id>` leave `lib/cmd_plan.sh` (§2.10).

### Phase 3: Embedded Group Ledger & Parent Rebase
- [x] Task 3.1: Embed `## 📋 Amendments Ledger` into `templates/group-template.md` and retire `templates/amendments-template.md`; zero worktrees provisioned for the group plan or its amendments (§2.5).
- [x] Task 3.2: A member drafted or moved into a group in development writes its R line with its why into the group plan's ledger (§2.7).
- [x] Task 3.3: `decision` applies approved group plan corrections to any section except §4, verified by the design lock (`PreCommit`) with its matching D-line (§2.6).
- [x] Task 3.4: The kit's readers of the amendments member read the group plan's ledger (§2.5.5).
- [x] Task 3.5: Governance through P-131's `check_gate` (`verify_amendment`); the strict-mode join R-line (§2.6.3, §2.7).
- [x] Task 3.6: Last: P-112's rows move into P-111's ledger in one plans commit, and P-112 is archived (§2.5.4). Rows still `approved` for plans already done (R26–R38, R57–R58, R65–R69, R112) are settled first, closed or refused with the developer, so no stale claim moves.

### Phase 4: Verification & Documentation
- [x] Task 4.1: `./aapp test strict quiet` and `t/test-run strict quiet` green; adapt bash assertions in `tests/verbs/refine.sh` (lines 421–504) and `tests/verbs/done.sh`.
- [x] Task 4.2: Contracts (`lib/docs/verbs/plan.md`, `commit.md`), `templates/group-template.md`, and `templates/AGENTS.md`.
- [x] Task 4.3: Log every finding outside the Target Files as an issue (`aapp issue log`); none stays in chat only.

---

## 💥 4. Blast Radius & System Boundaries

### 📂 Target Files (Modifications & Additions)
- [ ] `lib/AAPP/State.pm` -> The one reader of claims (`claims_for_path`); request line and deviation readers (owner, why).
- [ ] `lib/AAPP/Plan.pm` -> `start`/`freeze-start` disjointness by claims; group start provisions zero amendments worktrees; `amendments_member` and `set_member` read the group ledger.
- [ ] `lib/AAPP/Runner/Plan/Draft.pm` -> A group gets no amendments member; the strict-mode join R-line.
- [ ] `lib/AAPP/Runner/Plan/Join.pm` -> The strict-mode join R-line.
- [ ] `lib/AAPP/Runner/Plan/Status.pm` -> Requests and decisions from the group ledger, no `bash_call`.
- [ ] `lib/AAPP/Runner/Plan/Done.pm` -> Closes the group ledger's requests, no `bash_call`.
- [ ] `lib/AAPP/Runner/Plan/Abort.pm` -> Withdraws the group ledger's requests, no `bash_call`.
- [ ] `lib/AAPP/Runner/Status.pm` -> Pending requests from the group ledger; the hint names `aapp plan amend group <id> approve <n>`.
- [ ] `lib/AAPP/Review.pm` -> `amendment_landed` reads the group ledger.
- [ ] `lib/AAPP/TestRepo.pm` -> Fixtures: the group plan carries its ledger, no amendments member.
- [ ] `lib/cmd_plan.sh` -> Only the `refine` amendment words and `plan-status <amend-id>` leave (§2.10).
- [ ] `lib/AAPP/Runner/Plan/Amend.pm` -> `aapp plan amend` router for `<plan-id>` (deviation) and `group <group-id>` (request, approve, refuse, decision, status).
- [ ] `lib/AAPP/Runner/Commit.pm` -> `commit … amendment <n>` over the claims reader and parent-landing engine.
- [ ] `lib/AAPP/MiniPlan.pm` -> The amendment kind's landing for `land now`, where P-150's module needs it.
- [ ] `lib/docs/core/miniplan.md` -> The amendment kind's contract lines, when the module changes.
- [ ] `t/core/miniplan.t` -> The amendment kind's tests, when the module changes.
- [ ] `lib/AAPP/Hooks/WriteGuard.pm` -> Claims from the one reader.
- [ ] `lib/AAPP/Hooks/PreCommit.pm` -> Claims from the one reader; owner's amendment lines and D-line decision accepted by the design lock.
- [ ] `templates/group-template.md` -> Seed `## 📋 Amendments Ledger` heading (`### Scope Requests`, `### Decisions`).
- [ ] `templates/amendments-template.md` -> Delete/retire: group ledger embedded in group plan.
- [ ] `templates/AGENTS.md` -> Plan-level deviations and group-level amendments protocol.
- [ ] `lib/docs/verbs/plan.md` -> Contract for `plan amend` (both plan and group scopes).
- [ ] `lib/docs/verbs/commit.md` -> Contract for `commit ... amendment <n>`.
- [ ] `lib/docs/verbs/done.md` -> Contract.
- [ ] `lib/docs/verbs/start.md` -> Contract.
- [ ] `lib/docs/verbs/freeze-start.md` -> Contract.
- [ ] `lib/docs/verbs/refine.md` -> The amendment words leave.
- [ ] `lib/docs/verbs/plan-status.md` -> `plan-status <amend-id>` leaves.
- [ ] `lib/docs/core/write-guard.md` -> Claims from the one reader.
- [ ] `lib/docs/core/pre-commit.md` -> Claims from the one reader.
- [ ] `tests/verbs/refine.sh` -> Adapt amendment assertions (lines 421–504) to `aapp plan amend`; no test added.
- [ ] `tests/verbs/done.sh` -> Assertions §2.3 contradicts, adapted; no test added.
- [ ] `tests/verbs/status.sh` -> Assertions §2.0 contradicts (the request form), adapted; no test added.
- [ ] `tests/verbs/start.group.sh` -> Assertions §2.4 contradicts (the amendments member's worktree), adapted; no test added.
- [ ] `tests/verbs/commit.sh` -> Assertions §2.3 contradicts, adapted; no test added.
- [ ] `tests/verbs/draft.sh` -> Assertions §2.7 contradicts, adapted; no test added.
- [ ] `CHEATSHEET.md` -> Dual-scope `plan amend` forms.
- [x] `t/core/pre-commit.t` -> R131 (by P-130)
- [x] `t/core/output_json.t` -> R132 (by P-130)
- [x] `lib/docs/core/output_json.md` -> R133 (by P-130)
- [x] `t/core/test_repo.t` -> R134 (by P-130)
- [x] `t/verb/review.t` -> R135 (by P-130)
- [x] `lib/docs/verbs/review.md` -> R136 (by P-130)
- [x] `tests/verbs/plan-status.sh` -> R137 (by P-130)
- [x] `lib/docs/verbs/status.md` -> R139 (by P-130)
- [x] `lib/docs/verbs/draft.md` -> R140 (by P-130)
- [x] `t/core/integrate.t` -> R141 (by P-130)
- [x] `lib/docs/core/test_repo.md` -> R142 (by P-130)
- [x] `lib/docs/verbs/draft.md` -> R143 (by P-130)
- [x] `lib/docs/core/output_json.md` -> R235 (by P-125)
- [x] `lib/docs/core/write-guard.md` -> R249 (by P-125)

### 🛑 Out of Bounds (Do Not Touch)
- [ ] `lib/cmd_commit.sh` -> Its bash amendment functions stay unused until P-122 removes them.
- [ ] `lib/aapp-lib.sh` -> The bash ledger helpers stay until P-122.

### Amendments
- R131 2026-11-11 · `t/core/pre-commit.t` · the lock test's decision line moves into the group ledger (P-130) (by P-130, landed `3590970`)
- R132 2026-11-11 · `t/core/output_json.t` · a group lists its members without an amendments member (P-130) (by P-130, landed `3590970`)
- R133 2026-11-11 · `lib/docs/core/output_json.md` · test line: a group's members without an amendments member (P-130) (by P-130, landed `3590970`)
- R134 2026-11-11 · `t/core/test_repo.t` · the fixture group carries its ledger, no amendments member (P-130) (by P-130, landed `3590970`)
- R135 2026-11-11 · `t/verb/review.t` · fix done reads the group ledger's requests (P-130) (by P-130, landed `3590970`)
- R136 2026-11-11 · `lib/docs/verbs/review.md` · fix done reads the group ledger (P-130) (by P-130, landed `3590970`)
- R137 2026-11-11 · `tests/verbs/plan-status.sh` · plan-status <amend-id> leaves; requests via plan amend group status (P-130) (by P-130, landed `3590970`)
- R139 2026-11-11 · `lib/docs/verbs/status.md` · the waiting-requests line names the group ledger (P-130) (by P-130, landed `3590970`)
- R140 2026-11-11 · `lib/docs/verbs/draft.md` · a group is drafted with its ledger, no amendments member (P-130) (by P-130, landed `3590970`)
- R141 2026-11-11 · `t/core/integrate.t` · the group done fixture drops its amendments member step (P-130) (by P-130, landed `3590970`)
- R142 2026-11-11 · `lib/docs/core/test_repo.md` · test_repo contract: 36 seeded plans, groups carry their ledger (P-130) (by P-130, landed `3590970`)
- R143 2026-11-11 · `lib/docs/verbs/draft.md` · draft contract: the strict-mode join test line (P-130) (by P-130, landed `3590970`)
- R235 2026-11-16 · `lib/docs/core/output_json.md` · F3: replace deleted t/test-run Run: line with aapp test (by P-125, landed `8e6e9dc1`)
- R249 2026-11-16 · `lib/docs/core/write-guard.md` · F3: replace deleted t/test-run Run: line with aapp test (by P-125, landed `8e6e9dc1`)

---

## ❓ 5. Open Questions (Optional / Gate)
* [x] **Question 1:** A deviation is an implementation change on files the plan already declares: its own word, `deviation`, no approval, why required, copied at once into the plan's `### Amendments` (§2.1.3). Decided 2026-10-23.
* [x] **Question 2:** After P-120, before P-121. Decided 2026-10-23.
* [x] **Question 3:** Group amendments ledger embedded directly in group plan (`group-template.md`), eliminating separate pseudo-plan and phantom worktrees; safe propagation to active worktrees via P-146 named-stash rebase. Decided 2026-11-01.
* [x] **Question 4:** A file request is a one-time lease (§2.4): `with done` by default; `land now` set at approval and run through an amendment mini plan (`AAPP::MiniPlan`, P-150, before this plan); a request for a held file waits, shown in status; no early-landing word. Decided 2026-11-06.

---

## 📦 6. Change Log & Refinement History
* **2026-11-11:** Plan implementation completed and archived to done/.
* **2026-11-11:** Deviations, with the developer: `aapp.amendmentApprovalRequired` kept (its default in `Amend.pm`, moving to `AAPP::Constants` later); a request for the requester's own Target File refused at request; "outside the group" counts plans in development; a group drafts offline; an unused `land now` closes with its mini plan removed; the waiting line is `aapp status` text only.
* **2026-11-06:** Deviation: `aapp plan amend <plan-id> note` is dropped; `deviation` without a file covers a design note.
* **2026-11-06:** Deviation: a waiting request stays `pending`; its holder is worked out when read, not written into the line.
* **2026-11-06:** Plan activated into ⚡ In Development via start.
* **2026-11-06:** Plan locked and frozen into 🔷 Frozen via freeze.
* **2026-11-06:** With the developer: a claim lasts until `closed` (the requester's `done`, or the `land now` mini plan's landing), read from ledger states.
* **2026-11-06:** With the developer: a plan in no group requests files in its own ledger; `deviation` logs a departure without rewriting §2, its file optional.
* **2026-11-06:** Q4 decided with the developer: file requests are leases, `land now` through P-150's mini plan.
* **2026-11-06:** Aligned with P-119, P-120 and P-146; scope, governance and join rule settled with the developer; Q4 open.
* **2026-11-01:** Established dual-scope amendments: plan-level deviation (immutable Decision Bank audit trail) and group-level coordination; embedded group ledger in group plan, retiring pseudo-plan and phantom worktrees; parent branch rebase via P-146.
* **2026-10-28:** Aligned syntax and modules with noun-first CLI: `aapp plan amend` under `lib/AAPP/Runner/Plan/Amend.pm`.
* **2026-10-24:** Refined technical blueprint, D7 references, and checklist with exact structured logging telemetry for amendments actions per logging events spec (§4.5).
* **2026-10-24:** No tests of its own (§2.8, with the developer): its checks go into P-134 and P-125's Perl verb files; the bash assertions it contradicts are adapted; its place stays after P-120, before P-121.
* **2026-10-24:** §2.7 added with the developer: a member drafted or moved into a group in development writes its own R line with a required why (P-131 and P-132 were recorded by hand as R39 and R40); before the group starts nothing is written.
* **2026-10-23:** The ledger is addressed by its group (`refine amends <group-id> …`, `plan-status <group-id> amends`); deviation defined; both questions decided with the developer.
* **2026-10-23:** Drafted from the review of P-129 with the developer: the owner enforced, the why required, claims checked across plans and ledgers, the ledger without a worktree, built in Perl only.
