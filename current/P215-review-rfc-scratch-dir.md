# 🗺️ Plan P-215: Move Review RFCs to Scratch Subfolder
* **Created:** 2026-11-23 | **Last Refined:** 2026-11-23
* **Target Issue / Milestone:** none
* **Plan ID:** P-215
* **Changelog:** Changed: Store review RFCs under `.plans/pickup/scratch/review/` and remove plan-bound RFCs on `done` and `abort`
* **Commit Mode:** microcommits
* **Changelog Mode:** plan
* **Status:** ⚡ In Development
* **Base:** `1e6e732b` (develop)
* **Worktree:** .workspace/P215 (plan/P215-review-rfc-scratch-dir)
* **Commits:** `9259fdf3`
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
`aapp review draft` currently writes both plan-bound RFCs (`p<n>-<slug>-rfc.md`) and topic RFCs (`<slug>-rfc.md`) directly into `.plans/pickup/`, where they accumulate indefinitely alongside pickup inputs and `doc-hashes/`.

This plan moves all review RFCs into a dedicated subfolder under `.plans/pickup/scratch/` (declared via a single constant) so that:
1. `.plans/pickup/` stays dedicated to pickup inputs and `doc-hashes/`.
2. `.plans/pickup/scratch/` keeps `<plan-id>.md` scratchpads clean at the top level while isolating review RFCs in `review/`.
3. Plan-bound RFCs (`p<n>-<slug>-rfc.md`) are automatically removed when `aapp plan done` archives the plan or `aapp plan abort` aborts it (unless `keep-review` is passed to `abort`), while unattached topic RFCs (`<slug>-rfc.md`) remain for manual cleanup.

---

## 2. Technical Blueprint

### 1. Single Path Constant & Helpers
- **`lib/AAPP/Constants.pm`:** Declare `REVIEW_RFC_DIR => 'pickup/scratch/review'` (exported in `@DEFAULTS` alongside existing folder constants). Any future path change touches this single constant.
- **`lib/AAPP/Paths.pm`:**
  - Add `review_rfc_dir([$plans_dir])` (analogous to `scratch_path($plan_id, [$plans_dir])`), resolving `$plans //= resolve()->{plans_dir}` and returning `"$plans/" . REVIEW_RFC_DIR` (or `undef` without a plans worktree).
  - Add `remove_plan_rfcs($num [, $plans_dir])` to unlink any `p<num>-*-rfc.md` files inside `review_rfc_dir($plans_dir)` without duplicating glob/unlink logic across callers.

### 2. Review RFC Writer (`lib/AAPP/Runner/Review/Draft.pm`)
- Remove the module-local `$PICKUP_DIR = 'pickup'` constant.
- Resolve the target directory via `AAPP::Paths::review_rfc_dir($plans)` in `_write_rfc`, creating it with `File::Path::make_path` as needed.
- Output filenames remain unchanged:
  - Plan in design (`🟣 Under Review` or `📝 Refining`): `p<n>-<slug>-rfc.md`
  - Topic with no plan yet: `<slug>-rfc.md`

### 3. Lifecycle Cleanup (`lib/AAPP/Runner/Plan/Done.pm` & `lib/AAPP/Runner/Plan/Abort.pm`)
- **`done` (`Done.pm`):** When `aapp plan done` unlinks `AAPP::Paths::scratch_path($pid)` after the archive commit succeeds, call `AAPP::Paths::remove_plan_rfcs($num)` (where `<num>` is the plan's integer number).
- **`abort` (`Abort.pm`):** Add `keep-review` to `%FLAGS` (`'keep-review' => 'keep_review'`) and `$USAGE`. Inside the `@{ $ab->{dests} }` loop (covering both single-plan and group/member aborts), call `AAPP::Paths::remove_plan_rfcs($num)` alongside `unlink($scratch)` unless `$ab->{keep_review}` is set.
- Topic RFCs (`<slug>-rfc.md` without a `p<n>-` prefix) are untouched by both `done` and `abort` and remain for manual cleanup.

### 🔄 Migration & Compatibility Strategy
- **Compatibility Mode**: `Clean Break` (Default)
- **Fallback Inventory**: `None (Clean Break)` — `aapp review draft` writes only to `pickup/scratch/review/`; pre-existing RFC files in `.plans/pickup/` are left in place for manual retention/cleanup.

---

## 🔨 3. Implementation Steps & Execution Checklist

### Phase 1: Path Constant & Helpers
- [ ] Task 1.1: Add `REVIEW_RFC_DIR` constant to `lib/AAPP/Constants.pm` and export it.
  - Verified by `t/core/paths.t::test_review_rfc_dir` (constant resolves to `pickup/scratch/review`).
- [ ] Task 1.2: Add `review_rfc_dir([$plans_dir])` and `remove_plan_rfcs($num [, $plans_dir])` to `lib/AAPP/Paths.pm` and document them in `lib/docs/core/paths.md`.
  - `t/core/paths.t::test_review_rfc_dir` -> `undef` outside a plans worktree; `"$plans/pickup/scratch/review"` for the repo's or a given plans worktree.
  - `t/core/paths.t::test_remove_plan_rfcs` -> no-op when worktree/dir is missing; removes `p<num>-*-rfc.md` (including multiple slugs); leaves prefix-adjacent plans (`p120-*-rfc.md` vs `p12`), topic RFCs (`<slug>-rfc.md`), and other files untouched.

### Phase 2: Review Draft & Lifecycle Cleanup
- [ ] Task 2.1: Update `lib/AAPP/Runner/Review/Draft.pm` to use `AAPP::Paths::review_rfc_dir` instead of `$PICKUP_DIR`.
  - `t/verb/review.t::test_draft_by_id_writes_rfc` -> creates `pickup/scratch/review/` when missing, writes `p3-draft-me-rfc.md` there, stdout names the new path.
  - `t/verb/review.t::test_draft_by_slug_quotes_pickup_line` -> writes `pickup/scratch/review/review-topic-rfc.md` and quotes the pickup line.
  - `t/verb/review.t::test_draft_refusals` -> refuses when `pickup/scratch/review/p3-draft-me-rfc.md` already exists, naming the new path.
  - `t/verb/review.t::test_events_are_logged` -> `review.draft` event `file` matches `pickup/scratch/review/p3-draft-me-rfc\.md$`.
- [ ] Task 2.2: Update `lib/AAPP/Runner/Plan/Done.pm` to call `AAPP::Paths::remove_plan_rfcs` when cleaning up the plan's scratch file.
  - `t/verb/plan/done.t::test_done_removes_plan_rfc` -> `done` removes `p<num>-<slug>-rfc.md` from `pickup/scratch/review/`, leaves other plans' RFCs and topic RFCs untouched, and a refused `done` leaves the RFC untouched.
- [ ] Task 2.3: Update `lib/AAPP/Runner/Plan/Abort.pm` to add the `keep-review` flag and call `AAPP::Paths::remove_plan_rfcs` inside the `dests` loop unless `keep-review` is set.
  - `t/verb/plan/abort.t::test_abort_removes_plan_rfc` -> default `abort` removes `p<num>-<slug>-rfc.md`, leaves other plans' and topic RFCs untouched, and a refused `abort` leaves the RFC untouched.
  - `t/verb/plan/abort.t::test_abort_keep_review_preserves_rfc` -> `abort <id> keep-review` preserves `p<num>-<slug>-rfc.md` while removing `scratch/<plan-id>.md`.
  - `t/verb/plan/abort.t::test_abort_group_rfcs` -> group `abort` removes both the group's and open members' `p<num>-*-rfc.md` files by default, and preserves both with `keep-review`.

### Phase 3: Verification & Documentation
- [ ] Task 3.1: Update `lib/docs/verbs/review.md`, `lib/docs/verbs/plan.md`, `t/core/paths.t`, `t/verb/review.t`, `t/verb/plan/done.t`, and `t/verb/plan/abort.t`; run `aapp test verb review`, `aapp test verb plan`, `aapp test core paths`, and `aapp test core verb_contracts` (verifying bidirectional correspondence between `lib/docs/verbs/*.md` and `t/verb/*.t`).
- [ ] Task 3.2: Update `templates/skills/aapp-review/SKILL.md` (synced to `.agents/skills/aapp-review/SKILL.md` via `aapp init`) and `.agents/CODEMAP.md` §6 (`REVIEW_RFC_DIR`, `review_rfc_dir`, `remove_plan_rfcs`).
- [ ] Task 3.3: Log every finding outside the Target Files as an issue (`aapp issue log`); none stays in chat only.

---

## 💥 4. Blast Radius & System Boundaries

### 📂 Target Files (Modifications & Additions)
- [ ] `lib/AAPP/Constants.pm` -> Declare and export `REVIEW_RFC_DIR`.
- [ ] `lib/AAPP/Paths.pm` -> Add `review_rfc_dir([$plans_dir])` and `remove_plan_rfcs($num [, $plans_dir])`.
- [ ] `lib/AAPP/Runner/Review/Draft.pm` -> Write RFCs into `AAPP::Paths::review_rfc_dir`.
- [ ] `lib/AAPP/Runner/Plan/Done.pm` -> Call `AAPP::Paths::remove_plan_rfcs` on `done`.
- [ ] `lib/AAPP/Runner/Plan/Abort.pm` -> Add `keep-review` flag; call `AAPP::Paths::remove_plan_rfcs` in `dests` loop unless `keep-review` is set.
- [ ] `lib/docs/core/paths.md` -> Document `review_rfc_dir` and `remove_plan_rfcs` contracts and tests.
- [ ] `lib/docs/verbs/review.md` -> Update RFC path in `review draft` contract.
- [ ] `lib/docs/verbs/plan.md` -> Document plan RFC removal on `done` and `abort` (`keep-review`).
- [ ] `templates/skills/aapp-review/SKILL.md` -> Update RFC directory path in Step 2 (synced via `aapp init`).
- [ ] `t/core/paths.t` -> Add `test_review_rfc_dir` and `test_remove_plan_rfcs`.
- [ ] `t/verb/review.t` -> Update expected RFC paths to `pickup/scratch/review/`.
- [ ] `t/verb/plan/done.t` -> Verify `done` removes `p<num>-*-rfc.md` while keeping topic RFCs.
- [ ] `t/verb/plan/abort.t` -> Verify `abort` removes `p<num>-*-rfc.md` by default (including group aborts) and keeps it with `keep-review`.
- [ ] `.agents/CODEMAP.md` -> Document `REVIEW_RFC_DIR`, `review_rfc_dir`, and `remove_plan_rfcs` in §6.

### 🛑 Out of Bounds (Do Not Touch)
- [ ] `lib/AAPP/Runner/Pickup/Draft.pm` -> Pickup detail files copied during `aapp pickup draft` stay in `pickup/`.
- [ ] `.githooks/*` -> Self-protected; never listed in Target Files.
- [ ] `.agents/skills/aapp-*` -> Self-protected; updated via `aapp init` from `templates/skills/`.

### Amendments
- **R1** 2026-11-23 · P-215 · `t/actions/E6.pm` · add t/actions/E6.pm for done and abort RFC snapshot checks — approved (Lorand Veres)

---

## ❓ 5. Open Questions (Optional / Gate)
*(None — design is fully specified)*

---

## 📦 6. Change Log & Refinement History
* **2026-11-23:** Plan activated into ⚡ In Development via start.
* **2026-11-23:** Plan locked and frozen into 🔷 Frozen via freeze.
* **2026-11-23:** Plan scaffolded and initial blueprint authored.
* **2026-11-23:** Resolved open questions: subfolder set to `pickup/scratch/review`; `abort` deletes plan RFCs by default and preserves them with `keep-review`.
* **2026-11-23:** Added `AAPP::Paths::remove_plan_rfcs` helper, group `abort` `keep-review` coverage, and `templates/skills/aapp-review/SKILL.md` to Target Files.
* **2026-11-23:** Added per-task test assertions under §3 and verified all test files are in §4 Target Files (no new files introduced).
