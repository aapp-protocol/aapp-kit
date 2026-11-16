# 🗺️ Plan P-147: Perl Port Leftover Cleanup
* **Created:** 2026-11-04 | **Last Refined:** 2026-11-04
* **Target Issue / Milestone:** P-111 (Perl Port Of The Kit)
* **Plan ID:** P-147
* **Changelog:** Changed: the plan board leaves the code, and messages name the successor words of `refine`
* **Commit Mode:** microcommits
* **Changelog Mode:** plan
<!-- The plan's single CHANGELOG.md entry: `<Added|Changed|Fixed>: <one line>`. `aapp draft` pre-fills it
     from the title; reword it and pick the section while refining. `aapp commit` writes it into
     CHANGELOG.md on the plan's first code commit; `aapp freeze` refuses a missing or malformed field. -->
* **Status:** 🟣 Under Review
* **Base:** none
* **Group:** P-111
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
A member of group P-111 (Perl Port Of The Kit). The port leaves code, tests and templates that name what it retired: the plan board (`state_matrix.md`, `aapp matrix`; P-118, P-119) and `aapp refine` (P-111 §2: replaced by `aapp plan <word>`, `aapp plan amend`, `aapp issue commit|branch|note` and `aapp pickup commit`). This plan removes them, after P-130 and P-142 (the last successor words) and P-125 (bash suites removed), and before P-122.

It is the port's one leftover list: a leftover found while working another member is added to §2 here, not fixed in place. Bash files (`lib/*.sh`), `refine`, `matrix` and their tests are not listed: P-160 deletes them; user docs are P-137's.

---

## 2. Technical Blueprint

### 2.1 Plan board
- `lib/AAPP/Runner/Status.pm`: the roadmap read falls back to `state_matrix.md`; the fallback goes.
- `lib/AAPP/TestRepo.pm`: the `unlink` of `.plans/state_matrix.md` goes.
- `templates/AGENTS.md`: the legacy `aapp matrix` row goes; the `plan status` row stops naming `aapp plan-status`.
- `templates/architecture.md`: the `state_matrix.md` line goes.
- `t/core/write-guard.t`: the two `.plans/state_matrix.md` cases use another `.plans` file.
- `t/core/test_repo.t`: `test_matrix_in_sync_and_plans_committed` is renamed to what it checks, with its line in `lib/docs/core/test_repo.md`.
- `templates/state_matrix.md`: deleted; nothing seeds or reads it (the kit's own `.plans/state_matrix.md` is removed once by hand).

### 2.3 Plan contracts
- `lib/docs/verbs/plan.md` takes the contracts of the moved verbs (`draft.md`, `tdd.md`, `freeze.md`, `start.md`, `freeze-start.md`, `done.md`, `active.md`, `plan-status.md`), once their bash suites are gone (P-125); the eight files and their `lib/verbs.tsv` rows are deleted (P-119 §2.6).
- `tests/verbs/done.sh::test_matrix_row_removed_exactly` checks the archive, not the board; its line leaves with the suite.
- Contract lines that name retired bash words: `lib/docs/core/integrate.md` (`test_named_lock_acquire_and_release` checks `AAPP::Paths::lock_acquire` and `lock_release`, not `aapp_lock_acquire`), `lib/docs/verbs/issue.md` (the plugin-failure line and `test_refine_sets_branch` name `aapp issue branch <num> <name>`).
- The `done` part of `plan.md` says what `done <id>` does with no token: it archives and keeps the branch, integration being chosen per plan; `integrate` with no strategy takes `aapp.integrate` (`squash` when unset or `manual`); `aapp.integrate` set to a strategy makes `done <id>` integrate every time.

### 2.2 `refine` in messages
- Messages that tell the user to run `aapp refine` name its successor word instead: `lib/AAPP/GroupDocs.pm`, `lib/AAPP/Hooks/PostRewrite.pm`, `lib/AAPP/Issue.pm`, `lib/AAPP/Runner/Issue/Close.pm`, `lib/AAPP/Plan.pm`; comments in `lib/AAPP/Health.pm` and `lib/AAPP/TestRepo.pm` follow.

### 🔄 Migration & Compatibility Strategy
- **Compatibility Mode**: `Clean Break` (Default) | `Backwards Compatible`
- **Fallback Inventory**: `None (Clean Break)`
  <!-- If Backwards Compatible, list every legacy alias, schema shim, or fallback retained, along with its explicit deprecation/retirement date. Unlisted fallbacks are forbidden. -->

---

## 🔨 3. Implementation Steps & Execution Checklist
*Phased progression checklist. Mark tasks completed (`[x]`) as you progress so any interrupted or resumed session knows exactly where to pick up.*

### Phase 1: Plan board
- [ ] Task 1.1: `Status.pm` and `TestRepo.pm` (§2.1).
- [ ] Task 1.2: `templates/AGENTS.md` and `templates/architecture.md` (§2.1).
- [ ] Task 1.3: The tests and contracts of §2.1.

### Phase 2: `refine` in messages
- [ ] Task 2.1: Messages and comments name the successor words (§2.2).

### Phase 3: Contracts
- [ ] Task 3.1: The moved verbs' contracts merged into `plan.md` (§2.3).
- [ ] Task 3.2: The contract lines naming retired bash words (§2.3).

### Phase 4: Verification
- [ ] Task 4.1: `./aapp test strict quiet` and `t/test-run strict quiet` green; no `state_matrix`, `aapp matrix` or `aapp refine` is left outside user docs and `CHANGELOG.md`.
- [ ] Task 4.2: Verify `CHANGELOG.md` updates.
- [ ] Task 4.3: Log every finding outside the Target Files as an issue (`aapp issue log`); none stays in chat only.

---

## 💥 4. Blast Radius & System Boundaries
*Defines exactly what files may be modified or created. Serves as a strict boundary wall for execution.*

### 📂 Target Files (Modifications & Additions)
> **Rule for Execution Agent:** You are strictly forbidden from modifying any files outside of this explicit list without prior human approval.
>
> **Authoring rule:** the **first** `backticked path` on a line is the target. Everything after it is prose — the pre-commit hook ignores it, so naming another file in a description does *not* grant access to it. To add a second file, give it its own line. (`NEW FILE` and similar markers are skipped, so the path after them is used.)
- [ ] `lib/AAPP/Runner/Status.pm` -> No `state_matrix.md` fallback.
- [ ] `lib/AAPP/TestRepo.pm` -> No `state_matrix.md` unlink.
- [ ] `templates/AGENTS.md` -> No `aapp matrix` row, no `aapp plan-status`.
- [ ] `templates/architecture.md` -> No `state_matrix.md` line.
- [ ] `t/core/write-guard.t` -> Cases on another `.plans` file.
- [ ] `t/core/test_repo.t` -> Test renamed.
- [ ] `lib/docs/core/test_repo.md` -> Its line renamed.
- [ ] `lib/docs/verbs/plan.md` -> Takes the moved verbs' contracts.
- [ ] `lib/docs/verbs/draft.md` -> Delete, merged into plan.md.
- [ ] `lib/docs/verbs/tdd.md` -> Delete, merged into plan.md.
- [ ] `lib/docs/verbs/freeze.md` -> Delete, merged into plan.md.
- [ ] `lib/docs/verbs/start.md` -> Delete, merged into plan.md.
- [ ] `lib/docs/verbs/freeze-start.md` -> Delete, merged into plan.md.
- [ ] `lib/docs/verbs/done.md` -> Delete, merged into plan.md.
- [ ] `lib/docs/verbs/active.md` -> Delete, merged into plan.md.
- [ ] `lib/docs/verbs/plan-status.md` -> Delete, merged into plan.md.
- [ ] `lib/verbs.tsv` -> The rows of the deleted contracts go.
- [ ] `templates/state_matrix.md` -> Delete.
- [ ] `lib/AAPP/GroupDocs.pm` -> Message names the successor word.
- [ ] `lib/AAPP/Hooks/PostRewrite.pm` -> Message names the successor word.
- [ ] `lib/AAPP/Issue.pm` -> Messages name the successor words.
- [ ] `lib/AAPP/Runner/Issue/Close.pm` -> Message names the successor word.
- [ ] `lib/AAPP/Plan.pm` -> Messages name the successor words.
- [ ] `lib/AAPP/Health.pm` -> Comment follows.
- [x] `lib/docs/core/matrix.md` -> R160 (by P-121)
- [x] `t/core/matrix.t` -> R161 (by P-121)
- [x] `t/core/hooks.t` -> R189 (by P-155)
- [ ] `lib/docs/core/integrate.md` -> The lock test line names the Perl lock.
- [ ] `lib/docs/verbs/issue.md` -> Lines naming `refine issues … branch` name `aapp issue branch`.
- [x] `lib/docs/core/integrate.md` -> R229 (by P-125)
- [x] `lib/docs/core/test_repo.md` -> R247 (by P-125)

### 🛑 Out of Bounds (Do Not Touch)
- [ ] `lib/*.sh` -> Deleted by P-160.
- [ ] `CHANGELOG.md` -> Past entries stay.

### Amendments
- R160 2026-11-12 · `lib/docs/core/matrix.md` · pause CLI: aapp pause [shared] [<reason>], aapp pause status, aapp pause resume; the resume and unpause verbs go (P-121) (by P-121, landed `c8963ae`)
- R161 2026-11-12 · `t/core/matrix.t` · pause CLI: aapp pause [shared] [<reason>], aapp pause status, aapp pause resume; the resume and unpause verbs go (P-121) (by P-121, landed `c8963ae`)
- R189 2026-11-12 · `t/core/hooks.t` · P-155 fallout: test_event_envelope removes a remote in-process; Config's cache keeps it, so the test resets Config as a new process would (by P-155, landed `6b42dc3`)
- R229 2026-11-16 · `lib/docs/core/integrate.md` · F3: replace deleted t/test-run Run: line with aapp test (by P-125, landed `8e6e9dc1`)
- R247 2026-11-16 · `lib/docs/core/test_repo.md` · F3: replace deleted t/test-run Run: line with aapp test (by P-125, landed `8e6e9dc1`)

---

## ❓ 5. Open Questions (Optional / Gate)
*Use this section ONLY for genuine, unresolved decisions requiring human input. If the design is fully determined, write `*(None — design is fully specified)*`.*
*Do NOT populate with already-decided choices or answer questions yourself.*
*(None — design is fully specified)*

---

## 📦 6. Change Log & Refinement History
*Tracks how the plan evolved across sessions.*
* **2026-11-14:** `refine`, `matrix`, their tests and the short forms move to P-160; `templates/state_matrix.md` comes from P-122; messages naming `aapp refine` added.
* **2026-11-04:** Port leftovers: the plan board and `refine` (§2.1, §2.2); runs after P-125, P-130 and P-142, before P-122.
<!-- An implementation review adds `## 🔍 7. Implementation Review` (findings, `aapp review flag`) and
     `## 🧩 8. Review Fixes` (the implementer's answers, `aapp review fix`) here, written on first use.
     Neither is written by hand; `aapp review check <id>` lists what is still open (exit 1), so a
     `pre-done` gate can refuse a plan with open findings or unticked fixes. -->

