# 🗺️ Plan P-215: Move Review RFCs to Scratch Subfolder
* **Created:** 2026-11-23 | **Last Refined:** 2026-11-23
* **Target Issue / Milestone:** none
* **Plan ID:** P-215
* **Changelog:** Changed: Store review RFCs under `.plans/pickup/scratch/reviews/` and remove plan-bound RFCs on `done`
* **Commit Mode:** microcommits
* **Changelog Mode:** plan
* **Status:** 🟣 Under Review
* **Base:** none
* **Commits:** none
<!-- AAPP-PROTOCOL:START v0.9.0 -->
<!-- AAPP-PROTOCOL:END -->

---

## 1. Context & Architectural Goal
`aapp review draft` currently writes both plan-bound RFCs (`p<n>-<slug>-rfc.md`) and topic RFCs (`<slug>-rfc.md`) directly into `.plans/pickup/`, where they accumulate indefinitely alongside pickup inputs and `doc-hashes/`.

This plan moves all review RFCs into a dedicated subfolder under `.plans/pickup/scratch/` (declared via a single constant) so that:
1. `.plans/pickup/` stays dedicated to pickup inputs and `doc-hashes/`.
2. `.plans/pickup/scratch/` keeps `<plan-id>.md` scratchpads clean at the top level while isolating review RFCs in one subfolder.
3. Plan-bound RFCs (`p<n>-<slug>-rfc.md`) are automatically removed when `aapp plan done` archives the plan, while unattached topic RFCs (`<slug>-rfc.md`) remain for manual cleanup.

---

## 2. Technical Blueprint

### 1. Single Path Constant & Helper
- **`lib/AAPP/Constants.pm`:** Declare `REVIEW_RFC_DIR => 'pickup/scratch/reviews'` (exported in `@DEFAULTS` / `@EXPORT_OK` alongside existing folder constants). Any future path change touches this single constant.
- **`lib/AAPP/Paths.pm`:** Add `review_rfc_dir([$plans_dir])` (analogous to `scratch_path($plan_id, [$plans_dir])`), resolving `$plans //= resolve()->{plans_dir}` and returning `"$plans/" . REVIEW_RFC_DIR` (or `undef` without a plans worktree).

### 2. Review RFC Writer (`lib/AAPP/Runner/Review/Draft.pm`)
- Remove the module-local `$PICKUP_DIR = 'pickup'` constant.
- Resolve the target directory via `AAPP::Paths::review_rfc_dir($plans)` in `_write_rfc`, creating it with `File::Path::make_path` as needed.
- Output filenames remain unchanged:
  - Plan in design (`🟣 Under Review` or `📝 Refining`): `p<n>-<slug>-rfc.md`
  - Topic with no plan yet: `<slug>-rfc.md`

### 3. Lifecycle Cleanup (`lib/AAPP/Runner/Plan/Done.pm`)
- When `aapp plan done` unlinks `AAPP::Paths::scratch_path($pid)` after the archive commit succeeds, also unlink any matching plan RFC files in `AAPP::Paths::review_rfc_dir()` matching `p<num>-*-rfc.md` (where `<num>` is the plan's integer number).
- Topic RFCs (`<slug>-rfc.md` without a `p<n>-` prefix) are untouched and remain for manual cleanup.

### 🔄 Migration & Compatibility Strategy
- **Compatibility Mode**: `Clean Break` (Default)
- **Fallback Inventory**: `None (Clean Break)` — `aapp review draft` writes only to the new subfolder; pre-existing RFC files in `.plans/pickup/` are left in place as existing local files.

---

## 🔨 3. Implementation Steps & Execution Checklist

### Phase 1: Path Constant & Helper
- [ ] Task 1.1: Add `REVIEW_RFC_DIR` constant to `lib/AAPP/Constants.pm` and export it.
- [ ] Task 1.2: Add `review_rfc_dir([$plans_dir])` to `lib/AAPP/Paths.pm` and document it in `lib/docs/core/paths.md` (`t/core/paths.t::test_review_rfc_dir`).

### Phase 2: Review Draft & Done Cleanup
- [ ] Task 2.1: Update `lib/AAPP/Runner/Review/Draft.pm` to use `AAPP::Paths::review_rfc_dir` instead of `$PICKUP_DIR`.
- [ ] Task 2.2: Update `lib/AAPP/Runner/Plan/Done.pm` to unlink matching `p<num>-*-rfc.md` files in `review_rfc_dir` when cleaning up the plan's scratch file.

### Phase 3: Verification & Documentation
- [ ] Task 3.1: Update `lib/docs/verbs/review.md`, `lib/docs/verbs/plan.md`, `t/verb/review.t`, `t/verb/plan/done.t` (`test_done_removes_plan_rfc`), and `t/core/paths.t`; run `aapp test verb review`, `aapp test verb plan`, and `aapp test core paths`.
- [ ] Task 3.2: Update `.agents/CODEMAP.md` §6 to document `review_rfc_dir` and `REVIEW_RFC_DIR`.
- [ ] Task 3.3: Log every finding outside the Target Files as an issue (`aapp issue log`); none stays in chat only.

---

## 💥 4. Blast Radius & System Boundaries

### 📂 Target Files (Modifications & Additions)
- [ ] `lib/AAPP/Constants.pm` -> Declare and export `REVIEW_RFC_DIR`.
- [ ] `lib/AAPP/Paths.pm` -> Add `review_rfc_dir([$plans_dir])` helper.
- [ ] `lib/AAPP/Runner/Review/Draft.pm` -> Write RFCs into `AAPP::Paths::review_rfc_dir`.
- [ ] `lib/AAPP/Runner/Plan/Done.pm` -> Unlink matching `p<num>-*-rfc.md` files on `done`.
- [ ] `lib/docs/core/paths.md` -> Document `review_rfc_dir` contract and `t/core/paths.t::test_review_rfc_dir`.
- [ ] `lib/docs/verbs/review.md` -> Update RFC path in `review draft` contract.
- [ ] `lib/docs/verbs/plan.md` -> Document plan RFC removal on `done`.
- [ ] `t/core/paths.t` -> Add `test_review_rfc_dir`.
- [ ] `t/verb/review.t` -> Update expected RFC paths to `pickup/scratch/reviews/`.
- [ ] `t/verb/plan/done.t` -> Verify `done` removes `p<num>-*-rfc.md` while keeping topic RFCs.
- [ ] `.agents/CODEMAP.md` -> Document `REVIEW_RFC_DIR` and `review_rfc_dir` in §6.

### 🛑 Out of Bounds (Do Not Touch)
- [ ] `lib/AAPP/Runner/Pickup/Draft.pm` -> Pickup detail files copied during `aapp pickup draft` stay in `pickup/`.
- [ ] `.githooks/*` -> Self-protected; never listed in Target Files.
- [ ] `.agents/skills/aapp-*` -> Self-protected; update skill prose separately if needed.

---

## ❓ 5. Open Questions (Optional / Gate)
* [ ] **Question 1:** Should `aapp plan abort` (`lib/AAPP/Runner/Plan/Abort.pm`) also unlink `p<num>-*-rfc.md` alongside `scratch/<plan-id>.md`, or only `done`?
* [ ] **Question 2:** Confirm the subfolder name: `pickup/scratch/reviews` (default above) vs. `pickup/scratch/rfc`.

---

## 📦 6. Change Log & Refinement History
* **2026-11-23:** Plan scaffolded and initial blueprint authored.
