# 🗺️ Plan P-206: Group Landing Switch
* **Created:** 2026-11-22 | **Last Refined:** 2026-11-22
* **Target Issue / Milestone:** none
* **Plan ID:** P-206
* **Changelog:** Added: a group's Landing field (feature or parent), set with aapp group landing before freeze; parent groups land each member on the group's parent and cut no feature branch
* **Commit Mode:** microcommits
* **Changelog Mode:** plan
* **Status:** 🟣 Under Review
* **Base:** none
* **Group:** P-204
* **Commits:** none
<!-- AAPP-PROTOCOL:START v0.9.0 -->
<!-- AAPP-PROTOCOL:END -->

---

## 1. Context & Architectural Goal
Since P-64 a group cuts `feature/<slug>` from its parent; its members start from it and land on it, and the group's `done` merges it into the parent. P-179 removed `aapp.integrateTarget`, the repository-wide override that let members land on the parent instead. The feature branch is right for entangled members (P-204 splits the plan and amend commands: either landed early breaks the workflow), but wrong for a group that only joins independent plans under one architecture: their code waits on the feature branch, the kit run from the development branch lags, and plans outside the group drift.

**Goal:** each group chooses where its members land, in its header, before it is frozen:
- `* **Landing:** feature` (the default the group template writes): today's behaviour.
- `* **Landing:** parent`: no feature branch; members are cut from the group's parent and land there one by one; the group's `done` archives the group and writes its Architecture & Codemap sections and umbrella changelog entry, merging nothing.

The field is never edited by hand: one command writes it, `aapp group landing <gid> feature|parent`.

---

## 2. Technical Blueprint

### 2.1 The field
- The group template (`templates/documents/group-template.md`) writes `* **Landing:** feature` among its header fields.
- Values: `feature` | `parent`, an allow-list at the top of the module that reads it; matched by name only.
- The field is one of the group kind's head fields, `AAPP::Doc::Group` (P-153), after `Feature Branch`.
- One accessor reads it, `AAPP::State::group_landing($group_file)`: the value, or `feature` when the field is missing (a group drafted before this plan).

### 2.2 `aapp group landing <gid> feature|parent`
A word of P-153's `aapp group` noun, `lib/AAPP/Runner/Group/Landing.pm`: `landing` joins `AAPP::Runner::Group`'s words, so `pre-group`, `post-group` and the log event carry `event => 'landing'`; its contract lines go in `lib/docs/verbs/group.md`.
- Allowed while the group is 🟣 Under Review or 📝 Refining.
- Refused from 🔷 Frozen on, naming the way back: send the group back to Refining, then run it again.
- Refused for a plan that is not a group, and for a value not in the allow-list, naming both values.
- Writes the field through `AAPP::Doc::Group` under the plan's lock (`AAPP::Plan::plan_edit`), inserting it when missing, and commits the group plan alone as `group(landing): <gid> <value>` (P-153's `<noun>(<event>)` subjects).
- The value already set: nothing changes, and it says so.

### 2.3 The landing branch, one accessor
`AAPP::State::group_branch($group_file)` names the branch a group's members start from and land on:
- `feature`: the group's `* **Feature Branch:**`.
- `parent`: the group's parent, the branch its `* **Base:**` records.

The readers of a group's `Feature Branch` that mean "where members go" switch to it:
- member start: the worktree base in `AAPP::Plan` (`start_in_worktree`);
- group-caused fixes: the group check of `aapp issue fix <num> group <gid>` (`lib/AAPP/Runner/Issue/Fix.pm`) and `AAPP::Issue::fix_target_branch` (`issue close` lands there);
- `land now`: the branch of a group ledger in `lib/AAPP/Runner/Amend.pm` (P-205);
- status: the branch shown for a group (`lib/AAPP/Runner/Status.pm`).

The readers that find a group by its branch stay on `Feature Branch`; a `parent` group has none, so they never match the shared parent: `AAPP::Plan::group_owning_branch` (groups do not nest), the fix owner found from the fix branch (`Issue/Fix.pm`), `AAPP::Issue::group_hint` and the group-member blocker check in `AAPP::Issue`. A `parent` group's fix names the group (`fix <num> group <gid>`); its blocked members are treated as lone plans there.

### 2.4 Lifecycle with `parent`
- **Group `start`** (`lib/AAPP/Runner/Group/Start.pm` and `AAPP::Plan::group_start`, P-153): records Base as today; cuts no branch; `* **Feature Branch:** none` stays.
- **Member `start`**: its worktree is cut from the group's parent; its Base records that branch, so its `done` lands there (P-179).
- **Group-caused fix**: lands on the group's parent.
- **Group `done`** (`lib/AAPP/Runner/Group/Done.pm` and `AAPP::Plan::group_done`, P-153): refuses while a member is open (as today); returns the requests to their plans (P-205) as for `feature`; skips the feature-branch steps (merge of the parent, gate on the feature branch, merge into the parent, feature-branch cleanup); writes the group's `## Architecture & Codemap` sections into the parent's `ARCHITECTURE.md` and `.agents/CODEMAP.md` and the umbrella changelog entry in a temporary worktree cut from the parent, fast-forwards the parent to that commit (the step a `feature` group's `done` uses) and removes the worktree; archives the group. The docs reach the parent only at the group's `done` (accepted lag).
- **Group `abort`** (`lib/AAPP/Runner/Plan/Abort.pm`): no feature branch to drop; members already landed stay on the parent, as archived members stay today.

### 🔄 Migration & Compatibility Strategy
- **Compatibility Mode**: `Clean Break`.
- A group without the field reads as `feature` through `group_landing`, the one accessor; no migration writes the field into existing groups.
- **Fallback Inventory**: the missing field reading `feature` (the template's default, so groups drafted before this plan keep today's behaviour).

---

## 🔨 3. Implementation Steps & Execution Checklist

### 🧪 Required Tests (Failure & Boundary Assertions)
> Test assertions that must fail before implementation and pass upon completion. Format: `path::test_name -> asserts <condition>`

### Phase 1: The field and the command
- [ ] Task 1.1: The group template writes `* **Landing:** feature`; `AAPP::State::group_landing`. **Tests:** (declared at refine, `aapp tdd`).
- [ ] Task 1.2: `aapp group landing <gid> feature|parent` (§2.2): the status gate, the refusals, the write under lock, the commit, the no-change case. **Tests:** (declared at refine).

### Phase 2: The landing branch
- [ ] Task 2.1: `AAPP::State::group_branch`; every reader of a group's members' branch switches to it (§2.3). **Tests:** (declared at refine).
- [ ] Task 2.2: Group `start`, member `start`, group-caused fixes, group `done` and `abort` under `parent` (§2.4). **Tests:** (declared at refine).

### Phase 3: Verification & Documentation
- [ ] Task 3.1: Contract lines for every new test; full suite (`aapp test strict quiet`).
- [ ] Task 3.2: `CHEATSHEET.md` and the group reference page: the field, the command, the two landing modes.
- [ ] Task 3.3: Nothing in `ARCHITECTURE.md` or `.agents/CODEMAP.md`: P-204's `## Architecture & Codemap` holds `Runner/Group/Landing.pm`, `group_landing` and `group_branch`.
- [ ] Task 3.4: Log every finding outside the Target Files as an issue (`aapp issue log`).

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
- [ ] `t/verb/group.t` -> `group landing`; group start, done and member start under `parent`.
- [ ] `lib/AAPP/State.pm` -> `group_landing`, `group_branch`.
- [ ] `lib/AAPP/Plan.pm` -> Member start reads the landing branch; `group_start` and `group_done` under `parent`.
- [ ] `lib/AAPP/Runner/Group/Start.pm` -> A `parent` group cuts no branch.
- [ ] `lib/AAPP/Runner/Group/Done.pm` -> A `parent` group merges nothing and writes its sections on the parent.
- [ ] `lib/AAPP/Issue.pm` -> `fix_target_branch` reads the landing branch.
- [ ] `lib/AAPP/Runner/Issue/Fix.pm` -> `fix <num> group <gid>` takes a `parent` group.
- [ ] `t/verb/issue.t` -> A `parent` group's fix lands on the parent.
- [ ] `lib/AAPP/Runner/Plan/Abort.pm` -> A `parent` group's abort drops no branch.
- [ ] `t/verb/plan/abort.t` -> Same.
- [ ] `lib/AAPP/Runner/Status.pm` -> Shows the landing branch.
- [ ] `t/verb/status.t` -> Same.
- [ ] `lib/AAPP/Runner/Amend.pm` -> `land now` on a group ledger reads the landing branch.
- [ ] `t/verb/amend.t` -> Same.
- [ ] `CHEATSHEET.md` -> The command.

### 🧪 Required Test Files
> Test files that must prove this plan's failure cases. Frozen with the blast radius.

### 🛑 Out of Bounds (Do Not Touch)
- [ ] `lib/AAPP/Runner/Plan/Done.pm` -> A plan's own done is unchanged; its Base already names where it lands (P-179).

---

## ❓ 5. Open Questions (Optional / Gate)
* [x] **Question 1:** A `parent` group's `done` commits its docs in a temporary worktree cut from the parent, then fast-forwards the parent and removes the worktree (§2.4): it works whichever checkout has the parent and however dirty it is. Decided 2026-11-22.
* [x] **Question 2:** Target Files after P-153 and P-205: they name the layout those plans leave (`Runner/Group/*.pm`, `Doc::Group`, `Runner/Amend.pm`). Aligned 2026-11-22.

---

## 📦 6. Change Log & Refinement History
* **2026-11-22:** Q1: a `parent` group's `done` writes its docs in a temporary worktree of the parent and fast-forwards the parent.
* **2026-11-22:** Aligned to the layout after P-153 and P-205: the field in `AAPP::Doc::Group`, `landing` a word of `Runner/Group.pm` with subject `group(landing):`, `land now` in `Runner/Amend.pm`; the readers split into those that switch to `group_branch` and those that find a group by its branch; test files named; the group's sections live in P-204.
* **2026-11-22:** Plan drafted from the chat on the removal of `aapp.integrateTarget` (P-179): a per-group Landing field, set only by `aapp group landing` before freeze; a member of group P-204, after P-153.
