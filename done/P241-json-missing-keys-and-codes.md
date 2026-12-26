# 🗺️ Plan P-241: Json Missing Keys And Codes
* **Created:** 2026-12-26
* **Last Refined:** 2026-12-26
* **Target Issue:** #329
* **Plan ID:** P-241
* **Changelog:** Fixed: plan list json always gives worktree; group words report an unknown group as not-found
* **Commit Mode:** microcommits
* **Changelog Mode:** plan
* **Status:** ✅ Done
* **Also Closes:** #330
* **Base:** `93628c26` (develop)
* **Worktree:** .workspace/P241 (plan/P241-json-missing-keys-and-codes)
* **Commits:** `aad666a3`
<!-- AAPP-PROTOCOL:START v0.9.0 -->
<!-- AAPP-PROTOCOL:END -->

---

## 1. Context & Architectural Goal
Two json gaps the P-236 sweep found, each too wide for a fix (four files or more):
- `#329`: `plan list json` adds `worktree` to a plan only when it has one; the Shape rule of `08-output-json.md` says every listed field is always present.
- `#330`: `group info <id> json` on a plan that is not found answers `code` `failed` and exit 1; P-236 made a plan not found `not-found` and exit 3. Every group word reads its group through `AAPP::Runner::Group::group_doc`, which turns the resolver's `RETURN_NOT_FOUND` into `RETURN_FAIL`, so all of them share the gap.

---

## 2. Technical Blueprint
1. **`plan list` `worktree` always present (`#329`, `lib/AAPP/Runner/Plan/List.pm`)**
   - The lane plan's json sets `worktree` after `blocked_on` every time: the worktree, repo-relative, or `null` without one. The terminal line is unchanged.
   - `08-output-json.md`: `plan list.lanes[].plans[]` gains a `worktree` row (string or `null`) and drops the "follows `blocked_on` when the plan has one" note.
2. **Group words keep not-found (`#330`, `lib/AAPP/Runner/Group.pm`)**
   - `group_doc` returns the resolver's rc as it is (`RETURN_NOT_FOUND` for no plan); a plan that is not a group stays `RETURN_FAIL`.
   - Each caller refuses with that rc: `AAPP::Runner::refusal($message, $g_rc)` in `Add`, `Check`, `Info`, `Landing`, `Merge`, `Next`, `Order`, `Refresh`, `Remove`, `Spec`. Under `json` the error document's `code` is then `not-found` and the exit 3, as for `plan status`.
   - `08-output-json.md`: the `not-found` row names the group words too.

### 🔄 Migration & Compatibility Strategy
- **Compatibility Mode**: `Clean Break` (Default)
- **Fallback Inventory**: `None (Clean Break)`

---

## 🔨 3. Implementation Steps & Execution Checklist
*Phased progression checklist. Mark tasks completed (`[x]`) as you progress so any interrupted or resumed session knows exactly where to pick up.*

### Phase 1: plan list
- [x] Task 1.1: `worktree` always in a lane plan's json (§2.1); `test_list_json` asserts the key order with `worktree` `null`; contract line; `08-output-json.md` row.

### Phase 2: group words
- [x] Task 2.1: `group_doc` keeps the resolver's rc; the ten callers refuse with it (§2.2); `group.t` `test_unknown_group_not_found` (`group info P-999 json`: exit 3, `code` `not-found`; `group check P-999`: exit 3); contract line; `08-output-json.md` `not-found` row.

### Phase 3: Verification
- [x] Task 3.1: Run the full suite.
- [x] Task 3.2: Log every finding outside the Target Files as an issue (`aapp issue log`); none stays in chat only.

---

## 💥 4. Blast Radius & System Boundaries
*Defines exactly what files may be modified or created. Serves as a strict boundary wall for execution.*

### 📂 Target Files (Modifications & Additions)
> **Rule for Execution Agent:** You are strictly forbidden from modifying any files outside of this explicit list without prior human approval.
>
> **Authoring rule:** the **first** `backticked path` on a line is the target. Everything after it is prose — the pre-commit hook ignores it, so naming another file in a description does *not* grant access to it. To add a second file, give it its own line. (`NEW FILE` and similar markers are skipped, so the path after them is used.)
- [ ] `lib/AAPP/Runner/Plan/List.pm` -> `worktree` always in a lane plan's json (`#329`).
- [ ] `t/verb/plan/list.t` -> `test_list_json`: key order with `worktree`.
- [ ] `lib/docs/verbs/plan.md` -> Contract line of `test_list_json`.
- [ ] `docs/reference/08-output-json.md` -> `worktree` row in `plan list.lanes[].plans[]`; group words in the `not-found` row.
- [ ] `lib/AAPP/Runner/Group.pm` -> `group_doc` keeps the resolver's rc (`#330`).
- [ ] `lib/AAPP/Runner/Group/Add.pm` -> Refuses with `group_doc`'s rc.
- [ ] `lib/AAPP/Runner/Group/Check.pm` -> Refuses with `group_doc`'s rc.
- [ ] `lib/AAPP/Runner/Group/Info.pm` -> Refuses with `group_doc`'s rc.
- [ ] `lib/AAPP/Runner/Group/Landing.pm` -> Refuses with `group_doc`'s rc.
- [ ] `lib/AAPP/Runner/Group/Merge.pm` -> Refuses with `group_doc`'s rc.
- [ ] `lib/AAPP/Runner/Group/Next.pm` -> Refuses with `group_doc`'s rc.
- [ ] `lib/AAPP/Runner/Group/Order.pm` -> Refuses with `group_doc`'s rc.
- [ ] `lib/AAPP/Runner/Group/Refresh.pm` -> Refuses with `group_doc`'s rc.
- [ ] `lib/AAPP/Runner/Group/Remove.pm` -> Refuses with `group_doc`'s rc.
- [ ] `lib/AAPP/Runner/Group/Spec.pm` -> Refuses with `group_doc`'s rc.
- [ ] `t/verb/group.t` -> `test_unknown_group_not_found`.
- [ ] `lib/docs/verbs/group.md` -> Contract line of `test_unknown_group_not_found`; a group not found exits 3.

### 🛑 Out of Bounds (Do Not Touch)
- [ ] `lib/AAPP/Plan.pm` -> The resolver already returns `RETURN_NOT_FOUND` (P-236).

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
* **2026-12-26:** Drafted from `#329`, also closing `#330`: both exceed a fix's file limit.

