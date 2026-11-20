# 🗺️ Plan P-177: Amendment Request Lifecycle
* **Created:** 2026-11-19 | **Last Refined:** 2026-11-19
* **Target Issue / Milestone:** #243
* **Plan ID:** P-177
* **Changelog:** Fixed: done and abort close heading requests; a requester withdraws its own unused request; one open file request per requester
* **Commit Mode:** microcommits
* **Changelog Mode:** plan
* **Status:** ✅ Done
* **Also Closes:** #244, #187
* **Base:** `9a29301f` (develop)
* **Worktree:** .workspace/P177 (plan/P177-amendment-request-lifecycle)
* **Commits:** `43660c2d`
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
An amendment request is a file request (a `path`) or a heading request (a heading of the group plan, applied by a decision). Three gaps leave requests open with no way out:
- **#243** `AAPP::Plan::close_requests` and `AAPP::Runner::Plan::Done` select `path ne ''`: a member's `done` or `abort` never closes its heading requests, although `lib/docs/verbs/plan.md` says *an approved one never used `closed · unused`, a pending one `closed · withdrawn`*. P-111's R269 stayed `approved` and blocked the group's `done`.
- **#187** `decision` on an approved heading request refuses when the group plan has no change (*it has no changes*): a second request for a section an earlier decision already corrected can never close.
- **#244** a requester cannot withdraw its own approved but unused request (`refuse` takes pending only), and a second request for a file it already holds is accepted and approved too (`request_holders` skips the requester's own claims), so a change can be committed under an approval describing another intent.

**Goal:** every request has a way to close, by the verb that ends its reason to exist, and one file has one open request per requester.

---

## 2. Technical Blueprint

### 2.1 `done` and `abort` close heading requests (#243)
`close_requests` takes the requester's requests of both kinds. A heading request: `approved` and never applied → `closed · unused` at `done`, `closed · withdrawn` at `abort`; `pending` → `closed · withdrawn`. The file-only branches (`land now`, `committed`) stay as they are. `Done.pm`'s `closed_requests` payload lists both kinds.

### 2.2 `withdraw` (#244, the stranded case of #187)
A word of `plan amend` (both scopes): `aapp plan amend [group] <id> withdraw <n> "<why>"`. The requester withdraws its own `pending` or `approved` request not yet committed → `closed · withdrawn: <why>`; a `land now` request's mini plan is removed as at `done`. A request whose requester is archived (R269's case) is withdrawn by an approver (a person or managing agent), through the governance gate as for `approve`.

### 2.3 One open request per file and requester (#244)
`request` refuses a file request when the same requester has an open request (`pending`, `approved`, `committed`) for the same path: *R<n> holds `<path>`; use it, or withdraw it first*.

### 2.4 A decision that changes nothing (#187)
`decision` keeps refusing when the group plan has no change: a decision means the group plan changed. An approved request an earlier decision already satisfied is closed with `withdraw` (§2.2); the refusal names it.

### Order with P-153
P-153 moves the group words of `plan amend` to `aapp group`. P-177 comes first and fixes them in `AAPP::Runner::Plan::Amend`; P-153 carries `withdraw` over as `aapp group withdraw <gid> <n> "<why>"` (a refine of P-153 adds it).

### 🔄 Migration & Compatibility Strategy
- **Compatibility Mode**: `Clean Break`
- **Fallback Inventory**: `None (Clean Break)`

---

## 🔨 3. Implementation Steps & Execution Checklist

### Phase 1: Closing at `done` and `abort` (#243)
- [x] Task 1.1: `close_requests` closes heading requests; `Done.pm` reports both kinds.

### Phase 2: `withdraw` and one request per file (#244)
- [x] Task 2.1: `withdraw <n> "<why>"` in `AAPP::Runner::Plan::Amend` (`%WORDS`, `%run`, usage), with the governance gate (`_verify`) as `refuse` has.
- [x] Task 2.2: `request` refuses a second open file request of the same requester for the same path.

### Phase 3: A decision that changes nothing (#187)
- [x] Task 3.1: `decision`'s change-less refusal names `withdraw <n> "<why>"`.

### Phase 4: Verification & Documentation
- [x] Task 4.1: Tests: heading request closed at `done` (approved → unused, pending → withdrawn) and at `abort`; `withdraw` of a pending, an approved, a `land now` request; withdrawal of a committed one refused; a second request for a held file refused; the #187 case.
- [x] Task 4.2: `lib/docs/verbs/plan.md`: `withdraw`, the refusal, the states; `docs/reference/16-group-amendments.md`; `CHEATSHEET.md`.
- [x] Task 4.3: `./aapp test strict quiet` passes.
- [x] Task 4.4: Log every finding outside the Target Files as an issue (`aapp issue log`); none stays in chat only.

---

## 💥 4. Blast Radius & System Boundaries
*Defines exactly what files may be modified or created. Serves as a strict boundary wall for execution.*

### 📂 Target Files (Modifications & Additions)
> **Rule for Execution Agent:** You are strictly forbidden from modifying any files outside of this explicit list without prior human approval.
>
> **Authoring rule:** the **first** `backticked path` on a line is the target. Everything after it is prose — the pre-commit hook ignores it, so naming another file in a description does *not* grant access to it. To add a second file, give it its own line. (`NEW FILE` and similar markers are skipped, so the path after them is used.)
- [ ] `lib/AAPP/Plan.pm` -> `close_requests` closes heading requests.
- [ ] `lib/AAPP/Runner/Plan/Done.pm` -> `closed_requests` lists both kinds.
- [ ] `lib/AAPP/Runner/Plan/Amend.pm` -> `withdraw`; one open file request per requester; the #187 decision case.
- [ ] `t/verb/plan/done.t` -> Heading requests closed at `done`.
- [ ] `t/verb/plan/abort.t` -> Heading requests withdrawn at `abort`.
- [ ] `t/verb/plan/amend.t` -> `withdraw`, the duplicate refusal, the #187 case.
- [ ] `lib/docs/verbs/plan.md` -> `withdraw`, refusal, states, test names.
- [ ] `CHEATSHEET.md` -> `plan amend … withdraw`.
- [x] `t/actions/E6.pm` -> R1 (by P-177)

### 🛑 Out of Bounds (Do Not Touch)
- [ ] `lib/AAPP/State.pm` -> `request_holders` keeps skipping the requester's own claims; the duplicate check lives in `request`.

### Amendments
- **R1** 2026-11-20 · P-177 · `t/actions/E6.pm` · heading requests at done (A106) and abort (A122): done.t and abort.t read E6 action snapshots only — closed · landed `43660c2d`
- R1 2026-11-20 · `t/actions/E6.pm` · heading requests at done (A106) and abort (A122): done.t and abort.t read E6 action snapshots only (by P-177, landed `43660c2d`)

---

## ❓ 5. Open Questions (Optional / Gate)
*Use this section ONLY for genuine, unresolved decisions requiring human input. If the design is fully determined, write `*(None — design is fully specified)*`.*
*Do NOT populate with already-decided choices or answer questions yourself.*
* [x] **Question 1 (who withdraws):** the requester, from its checkout; an approver (a person or managing agent, the governance gate as for `approve`) when the requester is archived. Decided 2026-11-19.
* [x] **Question 2 (#187, a decision that changes nothing):** `decision` keeps refusing a change-less decision; the unused request is closed with `withdraw` (§2.2). Decided 2026-11-19.

---

## 📦 6. Change Log & Refinement History
* **2026-11-20:** Plan implementation completed and archived to done/.
* **2026-11-20:** Plan activated into ⚡ In Development via start.
* **2026-11-20:** Plan locked and frozen into 🔷 Frozen via freeze.
*Tracks how the plan evolved across sessions.*
* **2026-11-19:** Drafted for #243 with #244, #187 from the P-111 done run; Q1, Q2 open.
<!-- An implementation review adds `## 🔍 7. Implementation Review` (findings, `aapp review flag`) and
     `## 🧩 8. Review Fixes` (the implementer's answers, `aapp review fix`) here, written on first use.
     Neither is written by hand; `aapp review check <id>` lists what is still open (exit 1), so a
     `pre-done` gate can refuse a plan with open findings or unticked fixes. -->

