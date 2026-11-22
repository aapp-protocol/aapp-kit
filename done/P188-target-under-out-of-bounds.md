# 🗺️ Plan P-188: Target Under Out Of Bounds
* **Created:** 2026-11-22 | **Last Refined:** 2026-11-22
* **Target Issue / Milestone:** #216
* **Plan ID:** P-188
* **Changelog:** Fixed: freeze refuses a Target File that the plan's Out of Bounds covers, and an amendment request refuses such a file, naming the line (#216)
* **Commit Mode:** microcommits
* **Changelog Mode:** plan
* **Status:** ✅ Done
* **Base:** `e0eb2ac7` (develop)
* **Worktree:** .workspace/P188 (plan/P188-target-under-out-of-bounds)
* **Commits:** `e31d0aac`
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
A plan can list a Target File that its own Out of Bounds covers, for example Target `lib/docs/core/hooks.md` with Out of Bounds `lib/`. Nothing refuses this before the plan starts. The write guard then vetoes the file, because it applies Out of Bounds before Target Files (`AAPP::Hooks::WriteGuard`, the Out of Bounds veto first).

Once the plan is in development there is no way out:
- §4 is design-locked: `aapp plan commit` refuses edits outside task ticks and the change log.
- The only way to add a file is an approved amendment request. But a granted file is checked after the same Out of Bounds veto, so an approved request for a file under Out of Bounds is still refused.

The only escape is to abort, restore and re-freeze, and that path has its own defect (#271). This happened in P-186. #216 recorded the first half on 2026-11-04.

This plan closes both doors with the matcher the guard already uses, so what freeze and amend accept is exactly what the guard allows.

---

## 2. Technical Blueprint

### 2.1 One check, the guard's matcher
- A new function in `AAPP::State`, next to `plan_target_paths` and `plan_oob_paths`:
  `oob_covered($plan_file, @paths)` returns, for each path an Out of Bounds entry covers, the pair (path, entry).
- It matches with `AAPP::Paths::match_pattern_list($path, $entry)`, the one the write guard calls. There is no second matcher.
- **Direction:** an entry covers a path when the path matches the entry.
  - Target `lib/docs/x.md` under Out of Bounds `lib/`: covered.
  - The deliberate narrowing pattern, a broad Target `src/` with an Out of Bounds file `src/secret.py`: not covered, because `src/` doesn't match `src/secret.py`. It stays allowed. `t/core/pre-commit.t` ("own Out of Bounds over a broad target") relies on it.

### 2.2 Freeze refuses
- `AAPP::Runner::Plan::Freeze::checks` gains one step, after the "no Target Files" check: `oob_covered($pf, plan_target_paths($pf))`.
- When any path is covered, it refuses (exit 1) with one line per pair:
  `[Freeze Refusal] Target File 'lib/docs/x.md' is under Out of Bounds 'lib/'; the write guard would refuse it. Narrow the Out of Bounds entry or drop the Target File.`
- `freeze-start` runs `Freeze->run`, so it refuses the same way, before anything starts.
- A group member is frozen through the same `checks`, so members are covered too.

### 2.3 An amendment request refuses
- `AAPP::Runner::Plan::Amend::request`, for a file request, after the "already one of the Target Files" check: if the requester's plan's Out of Bounds covers the file, refuse:
  `` `lib/docs/x.md` is under P-<n>'s Out of Bounds 'lib/'; the write guard refuses it even when granted. ``
- **Why the requester's plan:** the guard checks the active plan's Out of Bounds, and the requester is the one who writes the file. This holds for a plan in no group and for a group request (`for <owner>` names who owns the decision, not who writes).
- Nothing changes in the write guard: Out of Bounds stays a veto. The two checks above make sure no plan reaches development with a Target File, or gets a grant, that the veto would refuse.

### 2.4 What is not in this plan
- **#271** (`restore` keeps `Base` and `Worktree`) is its own issue.
- **Plans already in development** with an overlap: none today. The fix acts at freeze and at request time; it doesn't migrate anything.

### 🔄 Migration & Compatibility Strategy
- **Compatibility Mode**: `Clean Break` (Default)
- **Fallback Inventory**: `None (Clean Break)`

### 🧪 Test inventory
Both new tests use their own fixtures. Adding a case to the shared freeze action (A037 in `t/actions/E1.pm`) would draft one more plan and shift the plan ids of every later action, so it is not used.

| Test | Kind | Proves |
| :--- | :--- | :--- |
| `t/verb/plan/freeze.t::test_refuses_target_under_out_of_bounds` | new | Target `lib/docs/x.md` with Out of Bounds `lib/` is refused, naming both, and the plan stays 🟣; Target `src/` with Out of Bounds `src/secret.py` freezes |
| `t/verb/plan/amend.t::test_amend_request_refuses_out_of_bounds_file` | new | a file request for a path under the requester's Out of Bounds is refused, naming the entry, and no request is recorded; a path outside it is recorded |
| `t/core/write-guard.t`, `t/core/pre-commit.t` | kept | their plans are written directly, not frozen, and the guard is unchanged; the narrowing case (broad target, specific Out of Bounds) stays allowed by §2.1's direction |
| `t/verb/plan/freeze.t` (A037, A038 cases) | kept | their plans hold no Out of Bounds entries (`AAPP::TestRepo` drops the template's examples) |
| `t/verb/plan/amend.t` (existing tests) | kept | `seed_solo_and_group`'s plans hold no Out of Bounds entries |

---

## 🔨 3. Implementation Steps & Execution Checklist
Each test is written with its task, together with its contract line in `lib/docs/verbs/plan.md`.

### Phase 1: The check
- [x] Task 1.1: Add `AAPP::State::oob_covered` (§2.1), with its header comment; name it in the `State` line of `.agents/CODEMAP.md`.

### Phase 2: Freeze
- [x] Task 2.1: Add the step to `AAPP::Runner::Plan::Freeze::checks` (§2.2).
  **Tests:** `test_refuses_target_under_out_of_bounds`.
- [x] Task 2.2: Add "a Target File under its own Out of Bounds" to the `freeze` refusals line in `lib/docs/verbs/plan.md`.

### Phase 3: Amendment requests
- [x] Task 3.1: Add the refusal to `AAPP::Runner::Plan::Amend::request` (§2.3).
  **Tests:** `test_amend_request_refuses_out_of_bounds_file`.
- [x] Task 3.2: Add the refusal to the `amend` refusals in `lib/docs/verbs/plan.md`.

### Phase 4: Docs and verification
- [x] Task 4.1: `docs/reference/01-lifecycle-state-machine.md` §3.2 (Freezing): one line on the new refusal. `docs/reference/16-group-amendments.md`: one line on the request refusal.
- [x] Task 4.2: Run `./aapp test strict quiet`; all green.
- [x] Task 4.3: Log every finding outside the Target Files as an issue (`aapp issue log`); none stays in chat only.

---

## 💥 4. Blast Radius & System Boundaries

### 📂 Target Files (Modifications & Additions)
> **Rule for Execution Agent:** You are strictly forbidden from modifying any files outside of this explicit list without prior human approval.
>
> **Authoring rule:** the **first** `backticked path` on a line is the target. Everything after it is prose — the pre-commit hook ignores it, so naming another file in a description does *not* grant access to it. To add a second file, give it its own line. (`NEW FILE` and similar markers are skipped, so the path after them is used.)
- [ ] `lib/AAPP/State.pm` -> `oob_covered`.
- [ ] `lib/AAPP/Runner/Plan/Freeze.pm` -> the freeze step.
- [ ] `lib/AAPP/Runner/Plan/Amend.pm` -> the request refusal.
- [ ] `lib/docs/verbs/plan.md` -> refusal lines and the two contract lines.
- [ ] `t/verb/plan/freeze.t` -> `test_refuses_target_under_out_of_bounds`.
- [ ] `t/verb/plan/amend.t` -> `test_amend_request_refuses_out_of_bounds_file`.
- [ ] `docs/reference/01-lifecycle-state-machine.md` -> the freeze refusal line.
- [ ] `docs/reference/16-group-amendments.md` -> the request refusal line.
- [ ] `.agents/CODEMAP.md` -> `oob_covered` in the `State` line.

### 🛑 Out of Bounds (Do Not Touch)
- [ ] `lib/AAPP/Hooks/WriteGuard.pm` -> the veto order stays; this plan only keeps plans from reaching it.
- [ ] `t/actions/E1.pm` -> no new A037 case (plan ids of later actions would shift).

---

## ❓ 5. Open Questions (Optional / Gate)
*(None — design is fully specified)*

---

## 📦 6. Change Log & Refinement History
* **2026-11-22:** Plan implementation completed and archived to done/.
* **2026-11-22:** Plan frozen and activated into ⚡ In Development via freeze-start.
*Tracks how the plan evolved across sessions.*
* **2026-11-22:** Drafted from #216: freeze and amendment requests refuse a file the plan's Out of Bounds covers, with the write guard's matcher.
<!-- An implementation review adds `## 🔍 7. Implementation Review` (findings, `aapp review flag`) and
     `## 🧩 8. Review Fixes` (the implementer's answers, `aapp review fix`) here, written on first use.
     Neither is written by hand; `aapp review check <id>` lists what is still open (exit 1), so a
     `pre-done` gate can refuse a plan with open findings or unticked fixes. -->

