# 🗺️ Plan P-147: Perl Port Leftover Cleanup
* **Created:** 2026-11-04
* **Last Refined:** 2026-11-16
* **Target Issue:** none
* **Milestone:** P-111 (Perl Port Of The Kit)
* **Plan ID:** P-147
* **Changelog:** Changed: the plan board leaves the code, and messages name the successor words of `refine`
* **Commit Mode:** microcommits
* **Changelog Mode:** plan
* **Status:** ✅ Done
* **Base:** `f8f5b49b` (feature/perl-port-of-the-kit)
* **Worktree:** .workspace/P147 (plan/P147-perl-port-leftover-cleanup)
* **Group:** P-111
* **Commits:** `0eea67a2`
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
- `lib/AAPP/Runner/Pickup/Draft.pm`: remove the `# Update state_matrix.md` block that reads, updates and stages `state_matrix.md`.
- `lib/AAPP/TestRepo.pm`: the `unlink` of `.plans/state_matrix.md` goes.
- `templates/AGENTS.md`: the `plan status` row stops naming `aapp plan-status`.
- `templates/architecture.md`: the `state_matrix.md` line goes.
- `templates/skills/aapp-fix/SKILL.md`: the `Fail Closed` line stops naming `the state matrix`.
- `t/core/write-guard.t`: the two `.plans/state_matrix.md` cases use another `.plans` file.
- `t/core/test_repo.t`: `test_matrix_in_sync_and_plans_committed` is renamed to what it checks, with its line and the `test_seeds_one_pool_only` matrix phrase in `lib/docs/core/test_repo.md`.
- `templates/state_matrix.md`: deleted; nothing seeds or reads it (the kit's own `.plans/state_matrix.md` is removed once by hand).

### 2.2 `refine` and bash leftovers in messages, templates and scripts
- Messages that tell the user to run `aapp refine` name its successor word instead: `lib/AAPP/GroupDocs.pm`, `lib/AAPP/Hooks/PostRewrite.pm`, `lib/AAPP/Hooks/PreCommit.pm`, `lib/AAPP/Issue.pm`, `lib/AAPP/Runner/Commit.pm` (and `t/verb/commit.t`), `lib/AAPP/Plan.pm`; comments in `lib/AAPP/Health.pm` and `lib/AAPP/TestRepo.pm` follow; `t/verb/plan/freeze.t` and `t/verb/plan/freeze-start.t` drop the `refine|` branch in their commit-verb assertions.
- Templates, skills and sample plugins naming `aapp refine`, `aapp plan-status` or deleted bash suites: `templates/plan-template.md` (`aapp refine <id> blocked|closes`), `templates/group-template.md` (`aapp refine <id> group`, `aapp refine`), `templates/issues.md` (`aapp refine issues`), `templates/skills/aapp-review/SKILL.md` (`aapp plan-status` -> `aapp plan status`), `templates/skills/aapp-tdd/SKILL.md` (`tests/verbs/<verb>.sh` -> `t/verb/<verb>.t`), and `examples/plugins/aapp-issue-branch/run.sample` (`aapp refine issues … branch` -> `aapp issue branch`).
- Scripts naming retired bash libraries: `scripts/scrub-attribution.sh` (`lib/planning_health.sh`).

### 2.3 Contracts and short-form help
- `lib/docs/verbs/plan.md` takes the contracts of the moved verbs (`draft.md`, `tdd.md`, `freeze.md`, `start.md`, `freeze-start.md`, `done.md`, `active.md`, `plan-status.md`), once their bash suites are gone (P-125); the eight files and their `lib/verbs.tsv` rows are deleted (P-119 §2.6). `aapp` (`known_topic`) and `lib/AAPP/Runner/Help.pm` resolve `AAPP::Runner::Plan::short_form` to `plan`, so `aapp help <short>` and `aapp <short> help` print `plan`'s help without running the word; `t/core/install.t` (`test_manifest_and_help_tiers`) updates its row-count floor (`28`) and matches a remaining verb line. Update `lib/docs/verbs/commit.md` (reference to `done.md`) and the header comments in the eight `t/verb/plan/*.t` files (`active.t`, `done.t`, `draft.t`, `freeze-start.t`, `freeze.t`, `start.t`, `status.t`, `tdd.t`). Drop `state_matrix.md`, `aapp refine`, and `lib/aapp-lib.sh` lines from the merged text.
- Contract lines that name retired bash words, `state_matrix.md` or `aapp refine`: `lib/docs/core/aapp_lib.md` (`parse_plan_*` and `aapp_subject_max_len` -> `AAPP::State` accessors), `lib/docs/core/integrate.md` (`test_named_lock_acquire_and_release` checks `AAPP::Paths::lock_acquire` and `lock_release`, not `aapp_lock_acquire`), `lib/docs/core/pre-commit.md` (`aapp-lib.sh` / `plan_states.sh` -> Perl core), `lib/docs/verbs/issue.md` (`aapp refine` -> `aapp issue commit|branch` / `aapp plan block|unblock`, `lib/aapp-lib.sh` -> `AAPP::State`, drop matrix re-derivation), `lib/docs/verbs/commit.md` (`aapp refine` -> `aapp plan commit`), `lib/docs/verbs/offline.md` (`aapp refine` -> `aapp plan block`, drop matrix re-derivation), and `lib/docs/verbs/status.md` (`aapp refine` -> `aapp plan unblock`, drop `state_matrix.md` and `matrix`).
- The `done` part of `plan.md` says what `done <id>` does with no token: it archives and keeps the branch, integration being chosen per plan; `integrate` with no strategy takes `aapp.integrate` (`squash` when unset or `manual`); `aapp.integrate` set to a strategy makes `done <id>` integrate every time.

### 🔄 Migration & Compatibility Strategy
- **Compatibility Mode**: `Clean Break` (Default) | `Backwards Compatible`
- **Fallback Inventory**: `None (Clean Break)`
  <!-- If Backwards Compatible, list every legacy alias, schema shim, or fallback retained, along with its explicit deprecation/retirement date. Unlisted fallbacks are forbidden. -->

---

## 🔨 3. Implementation Steps & Execution Checklist
*Phased progression checklist. Mark tasks completed (`[x]`) as you progress so any interrupted or resumed session knows exactly where to pick up.*

### Phase 1: Plan board
- [x] Task 1.1: Remove `state_matrix.md` fallback from `lib/AAPP/Runner/Status.pm` and `state_matrix.md` update block from `lib/AAPP/Runner/Pickup/Draft.pm`.
- [x] Task 1.2: Remove `unlink('.plans/state_matrix.md')` from `lib/AAPP/TestRepo.pm` and delete `templates/state_matrix.md`.
- [x] Task 1.3: Update `templates/AGENTS.md` (drop `aapp plan-status` alias), `templates/architecture.md` (remove `state_matrix.md` line), and `templates/skills/aapp-fix/SKILL.md` (remove `state matrix` mention).
- [x] Task 1.4: Update `t/core/write-guard.t` (switch `.plans/state_matrix.md` cases to another `.plans/` file) and rename `test_matrix_in_sync_and_plans_committed` in `t/core/test_repo.t` and `lib/docs/core/test_repo.md` (including `test_seeds_one_pool_only`).

### Phase 2: `refine` and bash leftovers in messages, templates and scripts
- [x] Task 2.1: Replace `aapp refine` with its successor words in `lib/AAPP/GroupDocs.pm`, `lib/AAPP/Hooks/PostRewrite.pm`, `lib/AAPP/Hooks/PreCommit.pm`, `lib/AAPP/Issue.pm`, `lib/AAPP/Runner/Commit.pm` (and `t/verb/commit.t`), and `lib/AAPP/Plan.pm`; drop the `refine|` branch in `t/verb/plan/freeze.t` and `t/verb/plan/freeze-start.t`.
- [x] Task 2.2: Update `aapp refine` comments in `lib/AAPP/Health.pm` and `lib/AAPP/TestRepo.pm`.
- [x] Task 2.3: Replace `aapp refine`, `aapp plan-status`, and `tests/verbs/` in `templates/plan-template.md`, `templates/group-template.md`, `templates/issues.md`, `templates/skills/aapp-review/SKILL.md`, `templates/skills/aapp-tdd/SKILL.md`, and `examples/plugins/aapp-issue-branch/run.sample`.
- [x] Task 2.4: Remove the `lib/planning_health.sh` reference in `scripts/scrub-attribution.sh`.

### Phase 3: Contracts and short-form help
- [x] Task 3.1: Merge the 8 moved verb contracts (`draft.md`, `tdd.md`, `freeze.md`, `start.md`, `freeze-start.md`, `done.md`, `active.md`, `plan-status.md`) into `lib/docs/verbs/plan.md` (dropping `state_matrix.md`, `aapp refine`, and `lib/aapp-lib.sh` lines, and stating `done <id>` / `aapp.integrate` behaviour), delete the 8 files and their `lib/verbs.tsv` rows; resolve `AAPP::Runner::Plan::short_form` to `plan` in `aapp` (`known_topic`) and `lib/AAPP/Runner/Help.pm`, and update `t/core/install.t` (`test_manifest_and_help_tiers`).
- [x] Task 3.2: Update `lib/docs/verbs/commit.md` (`done.md` reference) and the header comments in the 8 `t/verb/plan/*.t` files (`active.t`, `done.t`, `draft.t`, `freeze-start.t`, `freeze.t`, `start.t`, `status.t`, `tdd.t`) to point to `lib/docs/verbs/plan.md`.
- [x] Task 3.3: Update contract lines naming retired bash words, `state_matrix.md`, or `aapp refine` in `lib/docs/core/aapp_lib.md`, `lib/docs/core/integrate.md`, `lib/docs/core/pre-commit.md`, `lib/docs/verbs/issue.md`, `lib/docs/verbs/commit.md`, `lib/docs/verbs/offline.md`, and `lib/docs/verbs/status.md`.

### Phase 4: Verification
- [x] Task 4.1: `./aapp test strict quiet` green; no `state_matrix`, `aapp matrix`, `aapp refine`, or `aapp-lib.sh` is left outside user docs, `CHANGELOG.md`, and `.plans/`.
- [x] Task 4.2: Request P-111's `## Architecture & Codemap` update (`aapp plan amend group P-111 request "<why>" heading "Architecture & Codemap"`) to remove `templates/state_matrix.md` from `## 📂 3. Global Structural Mapping`.
- [x] Task 4.3: Verify `CHANGELOG.md` updates.
- [x] Task 4.4: Log every finding outside the Target Files as an issue (`aapp issue log`); none stays in chat only.

---

## 💥 4. Blast Radius & System Boundaries
*Defines exactly what files may be modified or created. Serves as a strict boundary wall for execution.*

### 📂 Target Files (Modifications & Additions)
> **Rule for Execution Agent:** You are strictly forbidden from modifying any files outside of this explicit list without prior human approval.
>
> **Authoring rule:** the **first** `backticked path` on a line is the target. Everything after it is prose — the pre-commit hook ignores it, so naming another file in a description does *not* grant access to it. To add a second file, give it its own line. (`NEW FILE` and similar markers are skipped, so the path after them is used.)
- [ ] `aapp` -> `known_topic` recognizes `AAPP::Runner::Plan::short_form`.
- [ ] `lib/AAPP/Runner/Help.pm` -> Resolves `AAPP::Runner::Plan::short_form` to `plan`.
- [ ] `lib/AAPP/Runner/Status.pm` -> No `state_matrix.md` fallback.
- [ ] `lib/AAPP/Runner/Pickup/Draft.pm` -> Remove `state_matrix.md` update block.
- [ ] `lib/AAPP/TestRepo.pm` -> No `state_matrix.md` unlink; comment follows.
- [ ] `templates/AGENTS.md` -> Drop `aapp plan-status` alias.
- [ ] `templates/architecture.md` -> No `state_matrix.md` line.
- [ ] `templates/plan-template.md` -> Comments name `aapp plan block|closes`.
- [ ] `templates/group-template.md` -> Comments name `aapp plan join` and `aapp plan commit`.
- [ ] `templates/issues.md` -> Guide names `aapp issue commit|note|branch`.
- [ ] `templates/skills/aapp-fix/SKILL.md` -> Remove `state matrix` mention.
- [ ] `templates/skills/aapp-review/SKILL.md` -> `aapp plan-status` -> `aapp plan status`.
- [ ] `templates/skills/aapp-tdd/SKILL.md` -> Example names `t/verb/<verb>.t`.
- [ ] `examples/plugins/aapp-issue-branch/run.sample` -> Comment names `aapp issue branch`.
- [ ] `scripts/scrub-attribution.sh` -> Remove `lib/planning_health.sh` reference.
- [ ] `t/core/write-guard.t` -> Cases on another `.plans` file.
- [ ] `t/core/install.t` -> `test_manifest_and_help_tiers` row count and verb line match `lib/verbs.tsv`.
- [ ] `t/core/test_repo.t` -> Test renamed.
- [ ] `lib/docs/core/test_repo.md` -> Its line and `test_seeds_one_pool_only` updated.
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
- [ ] `lib/AAPP/Hooks/PreCommit.pm` -> Message names `aapp plan commit`.
- [ ] `lib/AAPP/Issue.pm` -> Messages name the successor words.
- [ ] `lib/AAPP/Runner/Commit.pm` -> Messages name `aapp plan commit`.
- [ ] `t/verb/commit.t` -> Assertion follows `aapp plan commit` message.
- [ ] `lib/AAPP/Plan.pm` -> Messages name the successor words.
- [ ] `lib/AAPP/Health.pm` -> Comment follows.
- [x] `lib/docs/core/matrix.md` -> R160 (by P-121)
- [x] `t/core/matrix.t` -> R161 (by P-121)
- [x] `t/core/hooks.t` -> R189 (by P-155)
- [ ] `lib/docs/core/aapp_lib.md` -> Function names follow `AAPP::State`.
- [ ] `lib/docs/core/integrate.md` -> The lock test line names the Perl lock.
- [ ] `lib/docs/core/pre-commit.md` -> `aapp-lib.sh` / `plan_states.sh` -> Perl modules.
- [ ] `lib/docs/verbs/issue.md` -> Lines naming `refine`, `lib/aapp-lib.sh`, and matrix updated.
- [ ] `lib/docs/verbs/commit.md` -> `aapp refine` -> `aapp plan commit`; update `done.md` link.
- [ ] `lib/docs/verbs/offline.md` -> `aapp refine` -> `aapp plan block`; drop matrix re-derivation.
- [ ] `lib/docs/verbs/status.md` -> `aapp refine` -> `aapp plan unblock`; drop `state_matrix.md` and `matrix`.
- [ ] `t/verb/plan/active.t` -> Header comment points to `lib/docs/verbs/plan.md`.
- [ ] `t/verb/plan/done.t` -> Header comment points to `lib/docs/verbs/plan.md`.
- [ ] `t/verb/plan/draft.t` -> Header comment points to `lib/docs/verbs/plan.md`.
- [ ] `t/verb/plan/freeze-start.t` -> Header comment points to `lib/docs/verbs/plan.md`; drop `refine|` in assertion.
- [ ] `t/verb/plan/freeze.t` -> Header comment points to `lib/docs/verbs/plan.md`; drop `refine|` in assertion.
- [ ] `t/verb/plan/start.t` -> Header comment points to `lib/docs/verbs/plan.md`.
- [ ] `t/verb/plan/status.t` -> Header comment points to `lib/docs/verbs/plan.md`.
- [ ] `t/verb/plan/tdd.t` -> Header comment points to `lib/docs/verbs/plan.md`.
- [x] `lib/docs/core/integrate.md` -> R229 (by P-125)
- [x] `lib/docs/core/test_repo.md` -> R247 (by P-125)
- [x] `templates/plan-template.md` -> R273 (by P-122)

### 🛑 Out of Bounds (Do Not Touch)
- [ ] `lib/*.sh` -> Deleted by P-160.
- [ ] `CHANGELOG.md` -> Past entries stay.

### Amendments
- R160 2026-11-12 · `lib/docs/core/matrix.md` · pause CLI: aapp pause [shared] [<reason>], aapp pause status, aapp pause resume; the resume and unpause verbs go (P-121) (by P-121, landed `c8963ae`)
- R161 2026-11-12 · `t/core/matrix.t` · pause CLI: aapp pause [shared] [<reason>], aapp pause status, aapp pause resume; the resume and unpause verbs go (P-121) (by P-121, landed `c8963ae`)
- R189 2026-11-12 · `t/core/hooks.t` · P-155 fallout: test_event_envelope removes a remote in-process; Config's cache keeps it, so the test resets Config as a new process would (by P-155, landed `6b42dc3`)
- R229 2026-11-16 · `lib/docs/core/integrate.md` · F3: replace deleted t/test-run Run: line with aapp test (by P-125, landed `8e6e9dc1`)
- R247 2026-11-16 · `lib/docs/core/test_repo.md` · F3: replace deleted t/test-run Run: line with aapp test (by P-125, landed `8e6e9dc1`)
- R273 2026-11-19 · `templates/plan-template.md` · Remove hidden Blocked On / Emergency Hotfixes / Also Closes HTML comments from plan-template.md (by P-122, landed `12ddb0a5`)

---

## ❓ 5. Open Questions (Optional / Gate)
*Use this section ONLY for genuine, unresolved decisions requiring human input. If the design is fully determined, write `*(None — design is fully specified)*`.*
*Do NOT populate with already-decided choices or answer questions yourself.*
*(None — design is fully specified)*

---

## 📦 6. Change Log & Refinement History
* **2026-11-18:** Plan implementation completed and archived to done/.
* **2026-11-17:** Plan activated into ⚡ In Development via start.
* **2026-11-17:** Plan locked and frozen into 🔷 Frozen via freeze.
*Tracks how the plan evolved across sessions.*
* **2026-11-17:** Audit before freeze: dropped already-fixed `lib/AAPP/Runner/Issue/Close.pm` (F22 in P-160); resolved `lib/verbs.tsv` contradiction (deleting the 8 moved verb rows removes `draft`, so `aapp` and `Help.pm` resolve short forms to `plan` and `t/core/install.t` updates its row count and verb check); added `templates/skills/aapp-fix/SKILL.md`, `templates/skills/aapp-review/SKILL.md`, `examples/plugins/aapp-issue-branch/run.sample`, `lib/docs/core/aapp_lib.md`, `freeze.t`/`freeze-start.t` `refine|` regex cleanup, `status.md`/`offline.md`/`issue.md`/`test_repo.md` matrix leftovers, and Task 4.2 for P-111's `## Architecture & Codemap`.
* **2026-11-16:** Refined from repo-wide leftover scan: added `Pickup/Draft.pm`, `PreCommit.pm`, `Commit.pm` (`t/verb/commit.t`), `install.t`, templates/skills (`plan-template.md`, `group-template.md`, `issues.md`, `aapp-tdd/SKILL.md`), `scrub-attribution.sh`, contract files (`commit.md`, `offline.md`, `status.md`, `pre-commit.md`), and the 8 `t/verb/plan/*.t` header comments; itemized §3 tasks and dropped deleted `t/test-run`.
* **2026-11-14:** `refine`, `matrix`, their tests and the short forms move to P-160; `templates/state_matrix.md` comes from P-122; messages naming `aapp refine` added.
* **2026-11-04:** Port leftovers: the plan board and `refine` (§2.1, §2.2); runs after P-125, P-130 and P-142, before P-122.
<!-- An implementation review adds `## 🔍 7. Implementation Review` (findings, `aapp review flag`) and
     `## 🧩 8. Review Fixes` (the implementer's answers, `aapp review fix`) here, written on first use.
     Neither is written by hand; `aapp review check <id>` lists what is still open (exit 1), so a
     `pre-done` gate can refuse a plan with open findings or unticked fixes. -->

## 🔍 7. Implementation Review
- **F1** 2026-11-18 · Claude · `lib/docs/verbs/issue.md` · issue.md: the records line swaps lib/aapp-lib.sh for AAPP::State but keeps the bash name ledger_issue_records; the Perl function is AAPP::State::issue_records (§2.3: lib/aapp-lib.sh -> AAPP::State) — done
- **F2** 2026-11-18 · Claude · `lib/docs/verbs/plan.md` · plan.md: the abort.t line still says 'no matrix row' (and its name ..._and_cleans_matrix); the test checks no matrix (§2.3: drop matrix lines from the merged text); renaming the sub touches t/verb/plan/abort.t — done
- **F3** 2026-11-18 · Claude · P-111 ledger: R269 (heading Architecture & Codemap, remove templates/state_matrix.md) is still approved, though R270 already applied the same change; close R269 as unused so no open request is left for the group's done — done

## 🧩 8. Review Fixes
- [x] F1: replace ledger_issue_records with AAPP::State::issue_records in lib/docs/verbs/issue.md
- [x] F2: rename test_abort_draft_moves_to_aborted_and_cleans_matrix in t/verb/plan/abort.t and lib/docs/verbs/plan.md (R271)
- [x] F3: aapp done P-147 closes R269 as closed · unused

