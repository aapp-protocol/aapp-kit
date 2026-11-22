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
- One accessor reads it, `AAPP::State::group_landing($group_file)`: the value, or `feature` when the field is missing (a group drafted before this plan).

### 2.2 `aapp group landing <gid> feature|parent`
An action of P-153's `aapp group` noun (`lib/AAPP/Runner/Group/Landing.pm`):
- Allowed while the group is 🟣 Under Review or 📝 Refining.
- Refused from 🔷 Frozen on, naming the way back: send the group back to Refining, then run it again.
- Refused for a plan that is not a group, and for a value not in the allow-list, naming both values.
- Writes the field under the plan's lock (`AAPP::Plan::plan_edit`), inserting it when missing, and commits the group plan alone as `group(refine): <gid> landing <value>`.
- The value already set: nothing changes, and it says so.

### 2.3 The landing branch, one accessor
`AAPP::State::group_branch($group_file)` names the branch a group's members start from and land on:
- `feature`: the group's `* **Feature Branch:**`.
- `parent`: the group's parent, the branch its `* **Base:**` records.

Every reader of a group's `Feature Branch` that means "where members go" switches to it: member start (`start_in_worktree`), group-caused fixes (`aapp issue fix <num> group <gid>`, `issue close`), status, abort, amend.

### 2.4 Lifecycle with `parent`
- **Group `start`**: records Base as today; cuts no branch; `* **Feature Branch:** none` stays.
- **Member `start`**: its worktree is cut from the group's parent; its Base records that branch, so its `done` lands there (P-179).
- **Group-caused fix**: lands on the group's parent.
- **Group `done`**: refuses while a member is open (as today); skips the feature-branch steps (merge of the parent, gate on the feature branch, merge into the parent, feature-branch cleanup); writes the group's `## Architecture & Codemap` sections into the parent's `ARCHITECTURE.md` and `.agents/CODEMAP.md` and the umbrella changelog entry; archives the group. The docs reach the parent only at the group's `done` (accepted lag).
- **Group `abort`**: no feature branch to drop; members already landed stay on the parent, as archived members stay today.

### 🔄 Migration & Compatibility Strategy
- **Compatibility Mode**: `Clean Break`.
- A group without the field reads as `feature` through `group_landing`, the one accessor; no migration writes the field into existing groups.
- **Fallback Inventory**: the missing field reading `feature` (the template's default, so groups drafted before this plan keep today's behaviour).

---

## 🔨 3. Implementation Steps & Execution Checklist

### Phase 1: The field and the command
- [ ] Task 1.1: The group template writes `* **Landing:** feature`; `AAPP::State::group_landing`. **Tests:** (declared at refine, `aapp tdd`).
- [ ] Task 1.2: `aapp group landing <gid> feature|parent` (§2.2): the status gate, the refusals, the write under lock, the commit, the no-change case. **Tests:** (declared at refine).

### Phase 2: The landing branch
- [ ] Task 2.1: `AAPP::State::group_branch`; every reader of a group's members' branch switches to it (§2.3). **Tests:** (declared at refine).
- [ ] Task 2.2: Group `start`, member `start`, group-caused fixes, group `done` and `abort` under `parent` (§2.4). **Tests:** (declared at refine).

### Phase 3: Verification & Documentation
- [ ] Task 3.1: Contract lines for every new test; full suite (`aapp test strict quiet`).
- [ ] Task 3.2: `CHEATSHEET.md` and the group reference page: the field, the command, the two landing modes.
- [ ] Task 3.3: The group's `## Architecture & Codemap` section: `Runner/Group/Landing.pm`, `group_landing`, `group_branch`.
- [ ] Task 3.4: Log every finding outside the Target Files as an issue (`aapp issue log`).

---

## 💥 4. Blast Radius & System Boundaries

### 📂 Target Files (Modifications & Additions)
> **Rule for Execution Agent:** You are strictly forbidden from modifying any files outside of this explicit list without prior human approval.
>
> **Authoring rule:** the **first** `backticked path` on a line is the target. Everything after it is prose.
- [ ] `templates/documents/group-template.md` -> The Landing field.
- [ ] `NEW FILE` -> `lib/AAPP/Runner/Group/Landing.pm` -> `aapp group landing`.
- [ ] `lib/AAPP/State.pm` -> `group_landing`, `group_branch`.
- [ ] `lib/AAPP/Plan.pm` -> Group and member start, group done and the parent merge read the landing branch.
- [ ] `lib/AAPP/Issue.pm` -> Group-caused fixes read the landing branch.
- [ ] `lib/AAPP/Runner/Issue/Fix.pm` -> Same.
- [ ] `lib/AAPP/Runner/Plan/Abort.pm` -> A parent group's abort drops no branch.
- [ ] `lib/AAPP/Runner/Status.pm` -> Shows the landing branch.
- [ ] `lib/AAPP/Runner/Plan/Amend.pm` -> Reads the landing branch.
- [ ] `CHEATSHEET.md` -> The command.

### 🛑 Out of Bounds (Do Not Touch)
- [ ] `lib/AAPP/Runner/Plan/Done.pm` -> A plan's own done is unchanged; its Base already names where it lands (P-179).

---

## ❓ 5. Open Questions (Optional / Gate)
* [ ] **Question 1:** Where does a `parent` group's `done` commit its docs onto the parent? A `feature` group commits them in `.workspace/<id>` on the feature branch. Options: a temporary worktree of the parent (clean, works when the parent is checked out elsewhere), or the checkout that has the parent checked out (refused when dirty).
* [ ] **Question 2:** Target Files after P-153: its move of group code into `lib/AAPP/Runner/Group/<Word>.pm` renames several readers listed above; the list is re-checked when P-153 has landed.

---

## 📦 6. Change Log & Refinement History
* **2026-11-22:** Plan drafted from the chat on the removal of `aapp.integrateTarget` (P-179): a per-group Landing field, set only by `aapp group landing` before freeze; a member of group P-204, after P-153.
