# 🧩 Group Plan P-204: CLI Grammar Standardization
* **Created:** 2026-11-22 | **Last Refined:** 2026-11-22
* **Plan ID:** P-204
* **Changelog:** Changed: one command grammar, action before target and free text last; `aapp amend` for every plan's ledger; an `aapp group` noun
* **Commit Mode:** microcommits
* **Changelog Mode:** plan
* **Status:** 🟣 Under Review
* **Base:** none
* **Feature Branch:** none
* **Members:** P-205, P-206, P-153
* **Commits:** none
<!-- A group plan writes no code. `aapp start <group> [base <branch>]` cuts `feature/<slug>` from the parent
     branch; members are planned with `aapp draft <slug> group P-204` (or `aapp plan join <id> P-204`) and
     start from the feature branch. `aapp done <group>` refuses while a member is open, applies the sections
     below, runs the pre-done gate on the feature branch and merges it into the parent. -->

> **Read this whole plan before starting or resuming any member.** §1 says why the group exists and how its success is measured; §2 holds the decisions every member keeps; `## Architecture & Codemap` is the target architecture. A member's own plan is read against them.

---

## 1. Goal
The kit's commands follow one grammar, `aapp <noun> <action> <target> [<keyword> <value>]… ["free text"]`, built in small member plans that land on the group's feature branch. Develop keeps today's commands, rules and skills until the group merges, so no one meets half-changed arguments: the group is run with develop's `aapp`, and each member tests with `./aapp` in its own worktree.

Merge criterion: every member archived and the pre-done gate green on the feature branch.

## 2. Shared Decisions
- **Grammar:** `aapp <noun> <action> <target> [<keyword> <value>]… ["free text"]`; verbs and modifiers are bare tokens; free text comes last.
- **Clean break:** an old form leaves the kit; nothing detects, names or migrates it.
- **One amendments verb:** `aapp amend <action> <pid> …` for every plan and every action, `heading` and `decision` included; `<pid>` is the plan you work on, which links the entry to it. No `for <owner-id>`, no `group` scope token.
- **The ledger follows the plan named:** found by the one resolver, `AAPP::State::ledger_file`, on the one plan reader: its kind from its title (`is_group_plan`), its group from its header (`plan_field($file, 'Group')`). A group plan's entries go to its own `## 📋 Amendments Ledger`; a plan's go to its group's ledger when it has a group (where the other members see them), else to its own `### Amendments`. A group id therefore names the group's ledger.
- **A request belongs to the plan that makes it:** its owner is the requester, the plan its line already records; the line's `· for P-<n>` part leaves.
- **Heading requests are the only requests against the group plan:** they change its `## Architecture & Codemap` sections.
- **Requests return to their plans:** at a group's `done` the amend module moves each file request from the group's ledger into the plan it belongs to; heading requests stay on the group plan. The group's `done` calls it before it archives the group. Members are mostly archived by then: this move is the one kit write into a plan file in `done/` or `release/*/plans/`, which are otherwise terminal.
- **Group commands live under `aapp group`** (P-153); `aapp plan` keeps the words for plans.
- **Existing groups:** every group plan in `.plans/current/` is brought to the new form once (its request lines lose `· for P-<n>`), and its `done` moves its requests like any other group's. Archived groups stay as they are.

## 3. Members & Order
Members run one after another; each lands on the feature branch before the next starts.

1. **P-205** (`P205-amend-verb.md`): `aapp amend request | approve | refuse | withdraw | decision | deviation | status`, the ledger from the plan's header, and the move of requests into their plans at a group's `done`. First: it takes the ledger words P-153 drops, and both change group `done`; after P-152 (`Plan/Done.pm`).
2. **P-153** (`P153-group-noun-and-architecture-spec.md`): the `aapp group` noun without the ledger words. After the amend verb, and after P-152 (`Plan/Done.pm`); to be refined before freeze.
3. **P-206** (`P206-group-landing-switch.md`): a group's `* **Landing:** feature | parent`, set only by `aapp group landing <gid> feature|parent` before freeze; `parent` lands each member on the group's parent. After P-153 (the `aapp group` noun).
4. **Small plans cut from P-156** (`P156-argument-order.md`): one per command family (issue lane, commit, pause, pickup, commit subjects).

## Architecture & Codemap
*Every changed section of `ARCHITECTURE.md` and `.agents/CODEMAP.md`, written out whole in a ```` fence, under the exact heading it has (or will have) in the file. Members do not edit these files; read the sections here as the target architecture. At the group's `done` a section replaces the file's section with the same heading, or is added at the end. `aapp plan commit` records a base line above each fence: `done` refuses a section the file changed meanwhile. Write `No changes.` under a file that keeps its content.*

### ARCHITECTURE.md
No changes.

### .agents/CODEMAP.md
No changes.

---

## 💥 4. Blast Radius & System Boundaries

### 📂 Target Files (Modifications & Additions)
- [ ] `ARCHITECTURE.md` -> Sections from `## Architecture & Codemap`, applied at the group's `done`.
- [ ] `.agents/CODEMAP.md` -> Sections from `## Architecture & Codemap`, applied after the merge.

### 🛑 Out of Bounds (Do Not Touch)

---

## ❓ 5. Open Questions (Optional / Gate)
* [ ] **Architecture & Codemap (gate):** write the sections after group P-173 merges, on its text (it replaces `## 📂 3. Global Structural Mapping`): the `aapp group` noun, `AAPP::Doc::Group`, `lib/AAPP/Runner/Group.pm` and `lib/AAPP/Runner/Group/<Word>.pm`, the `<!-- AAPP-GROUP-SPEC:END -->` delimiter, `Plan/Join.pm` and `Plan/Leave.pm` gone (P-153); `lib/AAPP/Runner/Amend.pm` and the amend verb, requests returning at a group's `done` (P-205); the Landing field, `lib/AAPP/Runner/Group/Landing.pm`, `AAPP::State::group_landing` and `group_branch` (P-206); `## Group Lifecycle: Ownership, Amendments, Done (P-103)` and `#### Plan Groups (P-64)` follow.
* [x] **Question 1 (Released members):** a member bundled into `release/*/plans/` by a release during the group gets its requests in its file there: they belong to its implementation and are looked up with it. Decided 2026-11-22.

---

## 📋 Amendments Ledger

### Scope Requests

### Decisions

---

## 📦 6. Change Log & Refinement History
* **2026-11-22:** Group drafted: goal, shared decisions, member order.
