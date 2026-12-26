# 🗺️ Plan P-243: Plan List Branches And Types
* **Created:** 2026-12-26
* **Last Refined:** 2026-12-26
* **Target Issue:** none
* **Plan ID:** P-243
* **Changelog:** Added: plan list json gives each plan's type, group and branches
* **Commit Mode:** microcommits
* **Changelog Mode:** plan
* **Status:** ✅ Done
* **Base:** `aad666a3` (develop)
* **Worktree:** .workspace/P243 (plan/P243-plan-list-branches-and-types)
* **Commits:** `cbd7c1aa`
<!-- AAPP-PROTOCOL:START v0.9.0 -->
<!-- AAPP-PROTOCOL:END -->

---

## 1. Context & Architectural Goal
`plan list json` is the one document that lists every plan in `current/`, so a script, a UI or an agent planning next work reads it first. It tells a plan's status and worktree, but not what kind of plan it is, which group it belongs to, or which branches it works on and lands in. All of that is in each plan's header already; this plan reads it there (`AAPP::Doc::Head`), with no git call, and adds it to each plan of the listing. The terminal view is unchanged.

---

## 2. Technical Blueprint
1. **Fields of a lane plan (`lib/AAPP/Runner/Plan/List.pm`)**, after `worktree`, in this order:
   - `type`: `plan`, `member` (a plan with a `Group` header), `group`, or the document's own type for the others (`miniplan`, `amendment`), from `$doc->type()`.
   - `group`: a member's group id (its `Group` header); `null` otherwise.
   - `branch`: the plan's own branch: its `Worktree` branch (`$doc->worktree()`); for a group plan its `Feature Branch` (`none` or empty is `null`, as `landing_branch()` reads it); `null` before start or without one.
   - `base_branch`: the branch it was cut from, its `Base` branch (`$doc->base()`); `null` before start.
   - `landing_branch`: where the plan itself lands: for a member, its group's landing branch (the group plan's `landing_branch()`: its feature branch, or its parent under `Landing: parent`); for every other plan, its `base_branch`; `null` before start.
2. **Reference (`docs/reference/08-output-json.md`)**: the `plan list.lanes[].plans[]` table gains the five rows; `t/core/output_json.t`'s plan project (a group, a member, a plan with a Base) already checks the keys and their order against it.

### 🔄 Migration & Compatibility Strategy
- **Compatibility Mode**: `Clean Break` (Default)
- **Fallback Inventory**: `None (Clean Break)`

---

## 🔨 3. Implementation Steps & Execution Checklist
*Phased progression checklist. Mark tasks completed (`[x]`) as you progress so any interrupted or resumed session knows exactly where to pick up.*

### Phase 1: The fields
- [x] Task 1.1: The five fields (§2.1); `plan/list.t` `test_list_json_types_and_branches`: a plan, a member and a group plan, before and after start (a Base and a Worktree written in the header), a member of a `Landing: parent` group; contract line.
- [x] Task 1.2: The table rows (§2.2); `output_json.t` passes on them.

### Phase 2: Verification
- [x] Task 2.1: Run the full suite.
- [x] Task 2.2: Log every finding outside the Target Files as an issue (`aapp issue log`); none stays in chat only.

---

## 💥 4. Blast Radius & System Boundaries
*Defines exactly what files may be modified or created. Serves as a strict boundary wall for execution.*

### 📂 Target Files (Modifications & Additions)
> **Rule for Execution Agent:** You are strictly forbidden from modifying any files outside of this explicit list without prior human approval.
>
> **Authoring rule:** the **first** `backticked path` on a line is the target. Everything after it is prose — the pre-commit hook ignores it, so naming another file in a description does *not* grant access to it. To add a second file, give it its own line. (`NEW FILE` and similar markers are skipped, so the path after them is used.)
- [ ] `lib/AAPP/Runner/Plan/List.pm` -> `type`, `group`, `branch`, `base_branch`, `landing_branch` in a lane plan's json.
- [ ] `t/verb/plan/list.t` -> `test_list_json_types_and_branches`.
- [ ] `lib/docs/verbs/plan.md` -> Contract line; the `list` result names the fields.
- [ ] `docs/reference/08-output-json.md` -> The five rows of `plan list.lanes[].plans[]`.
- [ ] `t/core/output_json.t` -> Only if its plan project needs a started plan for the new rows.

### 🛑 Out of Bounds (Do Not Touch)
- [ ] `lib/AAPP/Doc/Head.pm` -> Its readers (`type`, `worktree`, `base`, `header`, `landing_branch`) are used as they are.

---

## ❓ 5. Open Questions (Optional / Gate)
*Use this section ONLY for genuine, unresolved decisions requiring human input. If the design is fully determined, write `*(None — design is fully specified)*`.*
*Do NOT populate with already-decided choices or answer questions yourself.*
*(None — design is fully specified)*

---

## 📦 6. Change Log & Refinement History
* **2026-12-26:** Plan implementation completed and archived to done/.
* **2026-12-26:** Plan frozen and activated into ⚡ In Development via freeze-start.
*Tracks how the plan evolved across sessions.*
* **2026-12-26:** Drafted from the chat decisions: five header-read fields; `landing_branch` is where the plan itself lands. Starts after `P-241` and `P-242` land (shared `Plan/List.pm`, `08-output-json.md`).
