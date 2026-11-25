# 🗺️ Plan P-226: Pre Done Miniplan And Payload
* **Created:** 2026-11-25 | **Last Refined:** 2026-11-25
* **Target Issue / Milestone:** #286
* **Plan ID:** P-226
* **Changelog:** Changed: Pre Done Miniplan And Payload
* **Commit Mode:** microcommits
* **Changelog Mode:** plan
* **Status:** ⚡ In Development
* **Base:** `fdeb9018` (develop)
* **Worktree:** .workspace/P226 (plan/P226-pre-done-miniplan-and-payload)
* **Commits:** `75bc09cf`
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
`aapp plan done` dispatches `pre-done` before landing, which is where projects wire their test gate (`examples/hooks/test-gate.sh.sample`) and review gate. However, mini-plan landings — `aapp issue close <num>` (`Issue::land_fix`) and `land now` amendment commits (`Commit::land_now`), both via `AAPP::MiniPlan::land` — never fire `pre-done`, so the project's test gate is bypassed. Furthermore, the `pre-done` payload carries neither a `type` (`plan`, `group`, `fix`, `amendment`) nor the changed `files` list.

**Goal:** Dispatch `pre-done` in `AAPP::MiniPlan::_land_locked` after rebase and before squash/fast-forward, and enrich every `pre-done` payload (`Done.pm` and `MiniPlan.pm`) with `type` (`plan`, `group`, `fix`, `amendment`) and `files` (list of changed file paths). Update `test-gate.sh.sample`, the `review-gate.sh` recipe example, and `04-plugin-and-hook-engine.md` to use them.

---

## 2. Technical Blueprint

### 2.1 Unified `pre-done` payload (`lib/AAPP/Plan.pm`, `lib/AAPP/Runner/Plan/Done.pm`, `lib/AAPP/MiniPlan.pm`)
Add a shared helper `AAPP::Plan::pre_done_data(%args)` used by `Done::archive`, `Done::standalone` (on `auto_rebased`), and `MiniPlan::_land_locked`:
- Fields: `plan_id`, `plan_file`, `type` (`plan` | `group` | `fix` | `amendment`), `commit_hash`, `commits` (JSON array), `worktree`, and `files` (JSON array of repo-relative changed file paths).
- Computing `files`:
  - In `MiniPlan::_land_locked`: `AAPP::Git::Index::diff_paths($ref, $br)` after `rebase_onto`.
  - In `Done.pm`: `diff_paths` against the integration target (or union of changed paths across `@{$d->{commits}}` when there is no target branch), deduplicated and sorted.

### 2.2 `pre-done` in `MiniPlan::_land_locked` (`lib/AAPP/MiniPlan.pm`)
- After `AAPP::Rebase::rebase_onto($wt, $ref, ...)` succeeds and before `squash(...)`:
  - Compute `@files` (`diff_paths($ref, $br)`), tip short SHA (`HEAD` in `$wt`), and `type` (`fix` for issue fixes, `amendment` for `land now` amendments, passed via `$m`).
  - Call `AAPP::Plan::hook('pre-done', $data)`.
  - If non-`RETURN_OK`, print `[ ERROR ]` naming `pre-done` veto and return `(RETURN_FAIL)` (leaving the rebased branch in `$m->{wt_rel}`, the parent branch untouched, and `integrate/$fb` released by `land`).

### 2.3 Hook samples & documentation
- **`examples/hooks/test-gate.sh.sample`:** When `DOCS_PATHS` is set, read `files` from the `pre-done` payload first (falling back to `commits` when `files` is empty/absent).
- **`docs/recipes/workflows/plan-and-code-review.md`:** Update `review-gate.sh` to read `type` from `pre-done` and skip `aapp review check` when `type` is `fix` or `amendment`.
- **`docs/reference/04-plugin-and-hook-engine.md`:** Document `type` (`plan`, `group`, `fix`, `amendment`), `files`, and mini-plan landing triggers under `pre-done`.

### 🔄 Migration & Compatibility Strategy
- **Compatibility Mode**: `Clean Break`
- **Fallback Inventory**: `None (Clean Break)`

---

## 🔨 3. Implementation Steps & Execution Checklist

### 🧪 Required Tests (Failure & Boundary Assertions)
- [x] `t/core/hooks.t::test_pre_done_payload_carries_type_and_files` -> `pre-done` payload carries `type` (`plan`, `group`) and `files`, and `test-gate.sh.sample` uses `files` for `DOCS_PATHS`
- [x] `t/verb/issue.t::test_close_runs_pre_done_after_rebase` -> `aapp issue close` fires `pre-done` with `type: "fix"` and `files` after rebase; a veto leaves the issue open and parent branch untouched
- [x] `t/verb/commit.t::test_land_now_runs_pre_done_gate` -> `land now` amendment commit fires `pre-done` with `type: "amendment"` and `files`; a veto leaves the commit in the mini-plan worktree

### Phase 1: Payload helper and `MiniPlan` gate
- [x] Task 1.1: Add `pre_done_data` in `lib/AAPP/Plan.pm` and wire `type` and `files` in `lib/AAPP/Runner/Plan/Done.pm`.
- [x] Task 1.2: Dispatch `pre-done` after `rebase_onto` in `lib/AAPP/MiniPlan.pm`, passing `type` (`fix` / `amendment`) from `lib/AAPP/Issue.pm` and `lib/AAPP/Runner/Commit.pm`.

### Phase 2: Samples, docs, and tests
- [x] Task 2.1: Update `examples/hooks/test-gate.sh.sample`, `docs/recipes/workflows/plan-and-code-review.md`, and `docs/reference/04-plugin-and-hook-engine.md`.
- [x] Task 2.2: Add the three required tests in `t/core/hooks.t`, `t/verb/issue.t`, and `t/verb/commit.t` and register them in `lib/docs/core/hooks.md`, `lib/docs/verbs/issue.md`, and `lib/docs/verbs/commit.md`.
- [x] Task 2.3: Run `./aapp test file hooks issue commit` and `./aapp test strict quiet`.
- [x] Task 2.4: Log every finding outside the Target Files as an issue (`aapp issue log`); none stays in chat only.

---

## 💥 4. Blast Radius & System Boundaries

### 📂 Target Files (Modifications & Additions)
- [ ] `lib/AAPP/Plan.pm` -> Add `pre_done_data` helper for `pre-done` payloads (`type`, `files`).
- [ ] `lib/AAPP/Runner/Plan/Done.pm` -> Pass `type` (`plan`/`group`) and `files` via `pre_done_data`.
- [ ] `lib/AAPP/MiniPlan.pm` -> Dispatch `pre-done` after `rebase_onto` in `_land_locked` with `type` and `files`.
- [ ] `lib/AAPP/Issue.pm` -> Pass `type => 'fix'` metadata to `MiniPlan::land`.
- [ ] `lib/AAPP/Runner/Commit.pm` -> Pass `type => 'amendment'` metadata to `MiniPlan::land`.
- [ ] `examples/hooks/test-gate.sh.sample` -> Read `files` from `pre-done` payload for `DOCS_PATHS`.
- [ ] `docs/recipes/workflows/plan-and-code-review.md` -> Skip `aapp review check` for `fix`/`amendment` in `review-gate.sh`.
- [ ] `docs/reference/04-plugin-and-hook-engine.md` -> Document `type`, `files`, and mini-plan `pre-done` triggers.
- [ ] `lib/docs/core/hooks.md` -> Document `test_pre_done_payload_carries_type_and_files`.
- [ ] `lib/docs/verbs/issue.md` -> Document `test_close_runs_pre_done_after_rebase`.
- [ ] `lib/docs/verbs/commit.md` -> Document `test_land_now_runs_pre_done_gate`.
- [ ] `t/core/hooks.t` -> Add `test_pre_done_payload_carries_type_and_files`.
- [ ] `t/verb/issue.t` -> Add `test_close_runs_pre_done_after_rebase`.
- [ ] `t/verb/commit.t` -> Add `test_land_now_runs_pre_done_gate`.

### 🛑 Out of Bounds (Do Not Touch)
- [ ] `lib/AAPP/HookDispatcher.pm` -> Envelope format is unchanged.

---

## ❓ 5. Open Questions (Optional / Gate)
*(None — design is fully specified)*

---

## 📦 6. Change Log & Refinement History
* **2026-11-25:** Plan activated into ⚡ In Development via start.
* **2026-11-25:** Plan locked and frozen into 🔷 Frozen via freeze.
* **2026-11-25:** Plan initialized from `#286`.
* **2026-11-25:** Refined §1–§4: added `pre-done` on mini-plan landings after rebase and `type` + `files` in `pre-done` payloads, plus sample/recipe/reference updates.
* **2026-11-25:** Implemented §3 tasks; `./aapp test strict quiet` passed (79/79 files, 1154/1154 tests).

