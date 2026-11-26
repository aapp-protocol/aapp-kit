# 🗺️ Plan P-206: Group Landing Switch
* **Created:** 2026-11-22 | **Last Refined:** 2026-11-23
* **Target Issue / Milestone:** none
* **Plan ID:** P-206
* **Changelog:** Added: a group's Landing field (feature or parent), set with aapp group landing before freeze; parent groups land each member on the group's parent and cut no feature branch
* **Commit Mode:** microcommits
* **Changelog Mode:** plan
* **Status:** ⚡ In Development
* **Emergency Hotfixes:** #294
* **Base:** `21016cfb` (feature/cli-grammar-standardization)
* **Worktree:** .workspace/P206 (plan/P206-group-landing-switch)
* **Group:** P-204
* **Commits:** `87369270`, `dcc6f590`, `1a158e62`, `7bd847d3`
<!-- AAPP-PROTOCOL:START v0.9.0 -->
<!-- AAPP-INVARIANTS v0.9.0 -->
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
> 9. **Execution Scratchpad (Optional Helper)**: Use `.plans/pickup/scratch/<plan-id>.md` as a shared working board when a task benefits from it—jotting notes, edge cases, or breaking a large §3 task into micro-tasks to resume across sessions or delegate to subagents (tick the §3 task only once its micro-tasks are verified). Check it when resuming if non-empty, and update its `Handoff State` before yielding. Out-of-scope findings still follow Invariant 5 at once, and anything that must last goes into the plan or a commit before done/abort removes the file; never cite the scratch file in a plan, a commit or the changelog.
> 10. **Project Rules**: Apply every rule in `.agents/PROJECT.MD` while implementing: its conventions, checks and documentation targets bind this plan as much as the invariants above.
<!-- AAPP-PROTOCOL:END -->

---

## 1. Context & Architectural Goal
Since P-64 a group cuts `feature/<slug>` from its parent; its members start from it and land on it, and the group's `done` merges it into the parent. P-179 removed `aapp.integrateTarget`, the repository-wide override that let members land on the parent instead. The feature branch is right for entangled members (P-204 splits the plan and amend commands: either landed early breaks the workflow), but wrong for a group that only joins independent plans under one architecture: their code waits on the feature branch, the kit run from the development branch lags, and plans outside the group drift.

**Goal:** each group chooses where its members land, in its header, before it is frozen:
- `* **Landing:** feature` (the default the group template writes): today's behaviour.
- `* **Landing:** parent`: no feature branch; members are cut from the group's parent and land there one by one; the group's `done` archives the group and writes its Architecture & Codemap sections and umbrella changelog entry, merging nothing.

The field is never edited by hand: one command writes it, `aapp group landing <gid> ( feature | parent )`.

---

## 2. Technical Blueprint

### 2.1 The field
- The group template (`templates/documents/group-template.md`) writes `* **Landing:** feature` among its header fields.
- Values: `feature` | `parent`, an allow-list at the top of `AAPP::Doc::Group`; matched by name only. The group block check (P-153; `aapp plan commit`, `aapp freeze`) refuses any other value, naming both, so no reader meets one.
- The field is one of the group kind's head fields, `AAPP::Doc::Group` (P-153), after `Feature Branch`.
- One accessor reads it, `AAPP::State::group_landing($group_file)`: the value, or `feature` when the field is missing (a group drafted before this plan).

### 2.2 `aapp group landing <gid> ( feature | parent )`
A word of P-153's `aapp group` noun, `lib/AAPP/Runner/Group/Landing.pm`, built on P-156 from the start (P-204 §2): its spec takes the two values as tokens, it reads through `AAPP::Util::args_read` and returns `{ rc, message, data, notices }` (`data`: the group and its landing value). `landing` joins `AAPP::Runner::Group`'s words, so `pre-group`, `post-group` and the log event carry `event => 'landing'`; its contract lines go in `lib/docs/verbs/group.md`, its form in the help notation.
- Allowed while the group is 🟣 Under Review or 📝 Refining.
- Refused from 🔷 Frozen on, naming the way back: send the group back to Refining, then run it again.
- Refused for a plan that is not a group, and for a value not in the allow-list, naming both values.
- Writes the field through `AAPP::Doc::Group` under the plan's lock (`AAPP::Plan::plan_edit`), inserting it when missing, and commits the group plan alone as `group(landing): <gid> <value>` (the `<noun>(<event>)` subjects of P-204 §2).
- The value already set: nothing changes, and it says so.

### 2.3 The landing branch, one accessor
`AAPP::State::group_branch($group_file)` names the branch a group's members start from and land on:
- `feature`: the group's `* **Feature Branch:**`.
- `parent`: the group's parent, the branch its `* **Base:**` records.

The readers of a group's `Feature Branch` that mean "where members go" switch to it:
- member start: the worktree base in `AAPP::Plan` (`start_in_worktree`);
- group-caused fixes: the group check of `aapp issue fix <num> group <gid>` (`lib/AAPP/Runner/Issue/Fix.pm`) and `AAPP::Issue::fix_target_branch` (`issue close` lands there);
- `land-now`: the branch of a group ledger in `lib/AAPP/Runner/Amend.pm` (P-205);
- the group board (`aapp group <gid>`, `Group/Info.pm`) names the landing mode and branch; `group list` shows each group's mode; `group check` expects a feature branch only for `feature`;
- status: the branch shown for a group (`lib/AAPP/Runner/Status.pm`); its JSON gains `landing` (`feature` | `parent`), and `feature_branch` stays `null` for a `parent` group (`docs/reference/08-output-json.md`).

The readers that find a group by its branch stay on `Feature Branch`; a `parent` group has none, so they never match the shared parent: `AAPP::Plan::group_owning_branch` (groups do not nest), the fix owner found from the fix branch (`Issue/Fix.pm`), `AAPP::Issue::group_hint` and the group-member blocker check in `AAPP::Issue`. A `parent` group's fix names the group (`fix <num> group <gid>`); its blocked members are treated as lone plans there.

### 2.4 Lifecycle with `parent`
- **Group `start`** (`lib/AAPP/Runner/Group/Start.pm` and `AAPP::Plan::group_start`, P-153): records Base as today; cuts no branch; `* **Feature Branch:** none` stays.
- **Member `start`**: its worktree is cut from the group's parent; its Base records that branch, so its `done` lands there (P-179).
- **Group-caused fix**: lands on the group's parent.
- **Group `done`** (`lib/AAPP/Runner/Group/Done.pm` and `AAPP::Plan::group_done`, P-153): refuses while a member is open (as today); returns the requests to their plans (P-205) as for `feature`; skips the feature-branch steps (merge of the parent, gate on the feature branch, merge into the parent, feature-branch cleanup); commits the group's `ARCHITECTURE.md` sections and the umbrella changelog entry in `.workspace/P<n>`, a temporary worktree on a branch cut from the parent, and lands that commit on the parent through the integration a `feature` group's `done` uses (`aapp.integrate`, its preconditions: a dirty primary checkout is refused); `.agents/CODEMAP.md` sections land in `.agents` after it, as today; the worktree and its branch are removed, after a refusal too; archives the group. The docs reach the parent only at the group's `done` (accepted lag).
- **Group `abort`** (`lib/AAPP/Runner/Plan/Abort.pm`): no feature branch to drop; members already landed stay on the parent, as archived members stay today.

### 🔄 Migration & Compatibility Strategy
- **Compatibility Mode**: `Clean Break`.
- A group without the field reads as `feature` through `group_landing`, the one accessor; no migration writes the field into existing groups.
- **Fallback Inventory**: the missing field reading `feature` (the template's default, so groups drafted before this plan keep today's behaviour).

---

## 🔨 3. Implementation Steps & Execution Checklist

### 🧪 Required Tests (Failure & Boundary Assertions)
> Test assertions that must fail before implementation and pass upon completion. Format: `path::test_name -> asserts <condition>`
Task 1.1, the field:
- [x] `t/core/doc_group.t::test_landing_field_parses_and_renders` -> `* **Landing:** parent` reads back as a head field after `Feature Branch`; a round trip writes the same bytes
- [x] `t/core/doc_group.t::test_landing_field_missing_stays_missing` -> a group without the field round-trips unchanged; nothing inserts it
- [x] `t/core/doc_group.t::test_landing_unknown_value_refused` -> the group block check refuses a Landing value outside the allow-list, naming both values
- [x] `t/verb/group.t::test_draft_writes_landing_feature` -> `group draft` writes `* **Landing:** feature`
- [x] `t/core/doc_group.t::test_head_fields_in_definition_order` -> altered (P-153's): `Members`, `Feature Branch`, then `Landing`, the protocol block last

Task 1.2, `aapp group landing`:
- [x] `t/verb/group.t::test_landing_sets_parent_and_commits` -> on a group Under Review the field becomes `parent` in one commit `group(landing): P-<n> parent` holding the group plan alone
- [x] `t/verb/group.t::test_landing_allowed_while_refining` -> a group 📝 Refining is accepted
- [x] `t/verb/group.t::test_landing_refused_from_frozen` -> Frozen and In Development: exit 1, plan unchanged, the message names going back to Refining
- [x] `t/verb/group.t::test_landing_refuses_non_group` -> a lone plan or a member: exit 1, nothing changes
- [x] `t/verb/group.t::test_landing_refuses_unknown_value` -> an unknown or missing value: exit 1, both values named, nothing changes
- [x] `t/verb/group.t::test_landing_inserts_missing_field` -> a group without the field gets it after `Feature Branch`
- [x] `t/verb/group.t::test_landing_same_value_no_commit` -> the value already set: a notice, exit 0, no commit
- [x] `t/verb/group.t::test_landing_fires_noun_events` -> a `pre-group` veto writes nothing; `post-group` and the log event carry `landing`, the group and the value

Task 2.2, the lifecycle under `parent`:
- [x] `t/verb/group.t::test_group_without_landing_starts_as_feature` -> a group without the field cuts `feature/<slug>` at start
- [x] `t/verb/group.t::test_parent_group_start_cuts_no_branch` -> Base records the parent; no `feature/<slug>` ref, `Feature Branch: none`, no worktree
- [x] `t/verb/group.t::test_parent_group_start_refuses_missing_parent` -> a missing parent branch is refused, as for `feature`
- [x] `t/verb/group.t::test_group_starts_beside_parent_group` -> with a `parent` group in development on the development branch, another group starts from it
- [x] `t/verb/group.t::test_short_start_parent_group` -> `aapp start <gid>` on a `parent` group cuts no branch, as `group start` does
- [x] `t/verb/plan/start.t::test_parent_member_start_branches_from_parent` -> the member's worktree is cut from the parent's tip; its Base records the parent
- [x] `t/verb/plan/start.t::test_parent_member_start_refuses_unstarted_group` -> a member of an unstarted `parent` group is refused
- [x] `t/core/integrate.t::test_parent_member_integrates_into_parent` -> a member's `done` lands on the parent; the next member starts with it
- [x] `t/core/integrate.t::test_parent_group_done_writes_docs_on_parent` -> the parent gains the ARCHITECTURE.md and changelog commit, CODEMAP.md lands in `.agents`, the group is archived; no feature-branch merge
- [x] `t/core/integrate.t::test_parent_group_done_leaves_no_worktree` -> no temporary worktree or branch remains, after success and after a refusal
- [x] `t/core/integrate.t::test_parent_group_done_refuses_open_member` -> an open member is refused, nothing committed
- [x] `t/core/integrate.t::test_parent_group_done_drift_commits_nothing` -> a drifted section is refused; the parent unchanged, the group not archived
- [x] `t/core/integrate.t::test_parent_group_done_dirty_primary_refused` -> the integration's preconditions apply: a dirty primary checkout is refused, the parent unchanged
- [x] `t/core/integrate.t::test_parent_group_done_returns_requests` -> P-205's return of requests runs before the archive, as for `feature`
- [x] `t/verb/plan/abort.t::test_abort_parent_group_drops_no_branch` -> no branch is deleted; members' landed commits stay on the parent

Task 2.1, the landing branch and its readers:
- [x] `t/verb/group.t::test_info_shows_landing_branch` -> the board header names the landing mode and its branch: `feature/<slug>` or the parent
- [x] `t/verb/group.t::test_check_parent_group_has_no_branch_finding` -> `group check` reports no missing feature branch for a `parent` group
- [x] `t/verb/group.t::test_list_shows_landing` -> `group list` shows each group's landing mode
- [x] `t/verb/issue.t::test_fix_group_parent_cuts_from_parent` -> `fix <n> group <gid>` cuts `fix/<n>` from the parent; the mini plan's Group names the group
- [x] `t/verb/issue.t::test_fix_group_parent_close_lands_on_parent` -> `close` lands the fix on the parent, no feature-branch step
- [x] `t/verb/issue.t::test_fix_group_parent_refuses_not_in_development` -> a group not in development is refused; the message names no feature branch
- [x] `t/verb/issue.t::test_fix_without_group_not_owned_by_parent_group` -> a plain fix gets no Group field while a `parent` group is in development
- [x] `t/verb/issue.t::test_fix_hint_skips_parent_group` -> touching a `parent` group's files gives no `group <gid>` hint
- [x] `t/verb/issue.t::test_parent_member_blocker_as_lone_plan` -> a blocked member of a `parent` group is handled as a lone plan
- [x] `t/verb/issue.t::test_close_merges_nothing_for_parent_group` -> a fix's `close` merges nothing for a `parent` group
- [x] `t/verb/issue.t::test_done_merges_nothing_for_parent_group` -> a plan's `done` merges nothing for a `parent` group
- [x] `t/verb/issue.t::test_parent_group_done_moves_no_issues` -> a `parent` group's `done` moves no issue branch
- [x] `t/verb/status.t::test_status_group_shows_landing_branch` -> the group line names its feature branch or its parent
- [x] `t/core/output_json.t::test_json_group_landing` -> a group carries `landing`; `feature_branch` is `null` for a `parent` group
- [x] `t/verb/amend.t::test_land_now_parent_group_lands_on_parent` -> `land-now` on a `parent` group's ledger lands on the parent

### Phase 1: The field and the command
- [x] Task 1.1: The group template writes `* **Landing:** feature`; `AAPP::State::group_landing`. Tests: Required Tests, Task 1.1. Checked unchanged: `t/verb/group.t::test_draft_group_scaffolds_group_plan`, `t/verb/group.t::test_template_delimiter_and_commands`; the group fixtures written without the field (`t/verb/commit.t`'s amendment tests, `t/verb/amend.t`'s group) read as `feature`.
- [x] Task 1.2: `aapp group landing <gid> ( feature | parent )` (§2.2): the spec, `args_read` and the result; the status gate, the refusals, the write under lock, the commit, the no-change case. Tests: Required Tests, Task 1.2.

### Phase 2: The landing branch
- [x] Task 2.1: `AAPP::State::group_branch`; the readers that switch and the ones that stay (§2.3), status JSON `landing`. Tests: Required Tests, Task 2.1. Checked unchanged, a `feature` group as before:
  - `t/verb/issue.t::test_fix_group_opens_worktree_and_close_integrates`, `test_fix_hints_group_for_group_files`, `test_close_merges_group_parent_into_feature`, `test_done_merges_group_parent_into_feature`, `test_group_done_moves_issues_to_parent`
  - `t/verb/amend.t::test_land_now_branch_from_ledger_plan`, `t/verb/amend.t::test_amend_land_now_worktree_and_lease`
  - `t/verb/status.t::test_members_listed_under_group`; `t/core/output_json.t::test_group_nests_members`, `t/core/output_json.t::test_fields_match_reference` (the 08 page gains `landing` with the key)
- [x] Task 2.2: Group `start`, member `start`, group-caused fixes, group `done` and `abort` under `parent` (§2.4). Tests: Required Tests, Task 2.2. Checked unchanged, a `feature` group as before:
  - `t/verb/group.t::test_group_start_cuts_feature_branch_from_parent`, `test_group_start_refuses_missing_branch`, `test_group_start_provisions_no_worktree`, `test_groups_do_not_nest`
  - `t/verb/plan/start.t::test_member_start_branches_from_feature_branch`, `t/verb/plan/start.t::test_member_start_refuses_unstarted_group`
  - the group tests of `t/core/integrate.t` (`test_member_integrates_into_feature_branch`, the `test_group_done_*` tests, `test_target_refused_for_group_and_member`) and of `t/verb/plan/abort.t` (`test_abort_group_removes_feature_branch` and the other A122 tests)

### Phase 3: Verification & Documentation
- [x] Task 3.1: Contract lines for every new test; full suite (`aapp test strict quiet`).
- [x] Task 3.2: `CHEATSHEET.md` and the group reference page: the field, the command, the two landing modes.
- [x] Task 3.3: Nothing in `ARCHITECTURE.md` or `.agents/CODEMAP.md`: P-204's `## Architecture & Codemap` holds `Runner/Group/Landing.pm`, `group_landing` and `group_branch`.
- [x] Task 3.4: Log every finding outside the Target Files as an issue (`aapp issue log`).


### Phase 4: User documentation
- [x] Task 4.1: The user pages this plan's change touches, in its own Target Files (P-204 §2): `docs/reference/02-cli-commands-and-verbs.md`, `docs/reference/10-integration-and-rebase.md`, `docs/reference/16-group-amendments.md`, `docs/recipes/workflows/planning-a-plan-group.md`, `MANUAL.md`; each re-checked against the code at refine.
---

## 💥 4. Blast Radius & System Boundaries

### 📂 Target Files (Modifications & Additions)
> **Rule for Execution Agent:** You are strictly forbidden from modifying any files outside of this explicit list without prior human approval.
>
> **Authoring rule:** the **first** `backticked path` on a line is the target. Everything after it is prose.
- [ ] `templates/documents/group-template.md` -> The Landing field.
- [ ] `lib/AAPP/Doc/Group.pm` -> `Landing` in the group kind's head fields.
- [ ] `lib/docs/core/doc_group.md` -> The field's contract line.
- [ ] `t/core/doc_group.t` -> The field parses and renders.
- [ ] `NEW FILE` -> `lib/AAPP/Runner/Group/Landing.pm` -> `aapp group landing`.
- [ ] `lib/AAPP/Runner/Group.pm` -> `landing` in the noun's words.
- [ ] `lib/docs/verbs/group.md` -> `group landing` and the two landing modes.
- [ ] `t/verb/group.t` -> `group landing`; group draft and start under `parent`.
- [ ] `t/verb/plan/start.t` -> Member start under `parent`.
- [ ] `lib/docs/verbs/plan.md` -> Contract lines for the start and abort tests.
- [ ] `t/core/integrate.t` -> Member and group `done` under `parent`.
- [ ] `lib/docs/core/integrate.md` -> Contract lines for its tests.
- [ ] `lib/AAPP/State.pm` -> `group_landing`, `group_branch`.
- [ ] `lib/AAPP/Plan.pm` -> Member start reads the landing branch; `group_start` and `group_done` under `parent`.
- [ ] `lib/AAPP/Runner/Group/Start.pm` -> A `parent` group cuts no branch.
- [ ] `lib/AAPP/Runner/Group/Info.pm` -> The board header names the landing mode and branch.
- [ ] `lib/AAPP/Runner/Group/Check.pm` -> No feature-branch finding for a `parent` group.
- [ ] `lib/AAPP/Runner/Group/List.pm` -> Each group's landing mode.
- [ ] `lib/AAPP/Runner/Group/Done.pm` -> A `parent` group merges nothing and writes its sections on the parent.
- [ ] `lib/AAPP/Issue.pm` -> `fix_target_branch` reads the landing branch.
- [ ] `lib/AAPP/Runner/Issue/Fix.pm` -> `fix <num> group <gid>` takes a `parent` group.
- [ ] `t/verb/issue.t` -> A `parent` group's fix lands on the parent; branch lookups skip it.
- [ ] `lib/docs/verbs/issue.md` -> `fix <num> group <gid>` names the landing branch; contract lines.
- [ ] `lib/AAPP/Runner/Plan/Abort.pm` -> A `parent` group's abort drops no branch.
- [ ] `t/verb/plan/abort.t` -> Same.
- [ ] `lib/AAPP/Runner/Status.pm` -> Shows the landing branch.
- [ ] `t/verb/status.t` -> Same.
- [ ] `lib/docs/verbs/status.md` -> The landing branch; contract line.
- [ ] `t/core/output_json.t` -> The `landing` key.
- [ ] `lib/docs/core/output_json.md` -> Contract line.
- [ ] `docs/reference/08-output-json.md` -> The `landing` key.
- [ ] `lib/AAPP/Runner/Amend.pm` -> `land-now` on a group ledger reads the landing branch.
- [ ] `t/verb/amend.t` -> Same.
- [ ] `lib/docs/verbs/amend.md` -> Contract line.
- [ ] `CHEATSHEET.md` -> The command.
- [ ] `docs/reference/02-cli-commands-and-verbs.md` -> `aapp group landing`.
- [ ] `docs/reference/10-integration-and-rebase.md` -> Where members land under `feature` and `parent`.
- [ ] `docs/reference/16-group-amendments.md` -> The Landing field and the two modes.
- [ ] `docs/recipes/workflows/planning-a-plan-group.md` -> Choosing a group's landing.
- [ ] `MANUAL.md` -> The landing switch.
- [x] `lib/docs/verbs/status.md` -> R18 (by P-153)

### 🧪 Required Test Files
> Test files that must prove this plan's failure cases. Frozen with the blast radius.
- [ ] `t/core/doc_group.t` -> The field and its block check.
- [ ] `t/verb/group.t` -> `group landing`, group draft and start.
- [ ] `t/verb/plan/start.t` -> Member start under `parent`.
- [ ] `t/core/integrate.t` -> Member and group `done` under `parent`.
- [ ] `t/verb/issue.t` -> Group-caused fixes and branch lookups.
- [ ] `t/verb/plan/abort.t` -> Group abort under `parent`.
- [ ] `t/verb/status.t` -> The landing branch shown.
- [ ] `t/core/output_json.t` -> The `landing` key.
- [ ] `t/verb/amend.t` -> `land-now` under `parent`.

### 🛑 Out of Bounds (Do Not Touch)
- [ ] `lib/AAPP/Runner/Plan/Done.pm` -> A plan's own done is unchanged; its Base already names where it lands (P-179).

### Amendments
- R18 2026-11-26 · `lib/docs/verbs/status.md` · The member guide now names 'aapp group spec <gid>' (P-153 Task 3.5): the Plans pillar's guide line (by P-153, landed `3e560551`)
- **DEV-1** 2026-11-26 · Landing is defined in Doc::Plan's %FIELDS{group}, where the group kind's head fields live until P-227 (R21), not in Doc::Group; its allow-list and value check are in Doc::Group

---

## ❓ 5. Open Questions (Optional / Gate)
* [x] **Question 1:** A `parent` group's `done` commits its docs in a temporary worktree on a branch cut from the parent, lands it through the same integration as a `feature` group (its preconditions apply), and removes the worktree (§2.4). Decided 2026-11-22.
* [x] **Question 2:** Target Files after P-153 and P-205: they name the layout those plans leave (`Runner/Group/*.pm`, `Doc::Group`, `Runner/Amend.pm`). Aligned 2026-11-22.

---

## 📦 6. Change Log & Refinement History
* **2026-11-26:** Plan frozen and activated into ⚡ In Development via freeze-start.
* **2026-11-25:** Test inventory: Required Tests grouped by task; P-153's head-field order test altered for `Landing`; each task names the `feature` group tests it keeps green, the fixtures without the field reading `feature`.
* **2026-11-24:** Aligned with P-204 §2: `group landing` built on P-156's reader and result, its form in the help notation, its tests named in its task; `land-now`; the subject rule from P-204 §2. `Plan/Abort` keeps its command here (only its internals change); P-214 moves it.
* **2026-11-23:** The user documentation its change touches is this plan's own work: the pages join the Target Files, with a task (P-204 §2).
* **2026-11-23:** After P-153's later decisions: the board, `group check` and `group list` show or respect the landing mode; `aapp start <gid>` on a `parent` group; four tests (42 in 9 files), `Group/Info.pm`, `Check.pm`, `List.pm` join the Target Files.
* **2026-11-23:** Failure tests declared (38 in 9 files); the block check refuses an unknown Landing value; status JSON gains `landing`; a `parent` group's `done` lands its docs commit through the same integration as `feature` (its preconditions apply); contract and JSON reference pages join the Target Files.
* **2026-11-22:** Q1: a `parent` group's `done` writes its docs in a temporary worktree of the parent and fast-forwards the parent.
* **2026-11-22:** Aligned to the layout after P-153 and P-205: the field in `AAPP::Doc::Group`, `landing` a word of `Runner/Group.pm` with subject `group(landing):`, `land now` in `Runner/Amend.pm`; the readers split into those that switch to `group_branch` and those that find a group by its branch; test files named; the group's sections live in P-204.
* **2026-11-22:** Plan drafted from the chat on the removal of `aapp.integrateTarget` (P-179): a per-group Landing field, set only by `aapp group landing` before freeze; a member of group P-204, after P-153.
