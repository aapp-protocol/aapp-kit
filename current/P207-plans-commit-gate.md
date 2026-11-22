# 🗺️ Plan P-207: Plans Commit Gate
* **Created:** 2026-11-22 | **Last Refined:** 2026-11-22
* **Target Issue / Milestone:** #277
* **Plan ID:** P-207
* **Changelog:** Fixed: a kit command commits a plan only when every change in it came through the kit; hand and agent edits go in through aapp plan commit alone, past its design lock
* **Commit Mode:** microcommits
* **Changelog Mode:** plan
* **Status:** 🟣 Under Review
* **Also Closes:** #278
* **Base:** none
* **Commits:** none
<!-- AAPP-PROTOCOL:START v0.9.0 -->
<!-- AAPP-PROTOCOL:END -->

---

## 1. Context & Architectural Goal
Every commit of a plan file goes through `AAPP::CommitEngine::plans_commit`, which stages the whole file (#277). A kit command that writes a plan and commits it (`aapp commit`'s `plan(record)`, `start`, `done`, `abort`, `block`, `closes`, `join`, `tdd`, `review flag/fix`, `issue hotfix`, the post-rewrite and squash records, `offline sync`) carries along any uncommitted hand or agent edit in that file, unchecked by the design lock, which only `aapp plan commit` runs. Only `freeze`, `freeze-start` (#107), `rename` and `amend` refuse a dirty plan, each on its own.

The lease (P-180) does not cover it: its snapshot is taken when the lease starts, the edit already in it, and `lease_check` compares only size and mtime after the stamp. Doc's recorded hash store cannot serve as proof either: `write_check_report` records a stray write's hash so it warns once (#278), after which a hand edit looks like a kit write.

**Goal:** one gate in `plans_commit`, for every caller: a plan file is committed only when every change in it since its last commit came through the kit, checked against the committed version and the lock's own data. Hand and agent edits stay legitimate and have one way in, `aapp plan commit`, after its design lock and block-order checks. The hash store records only kit writes and approved commits.

---

## 2. Technical Blueprint

### 2.1 The gate (`plans_commit`, through `AAPP::Plan::commit_leases`)
For each plan path a commit names (`is_plan_path`):
1. **Clean at lease start:** the lease's snapshot (the bytes when this command first leased the file) equals the committed version of the lease's origin, `HEAD:<origin rel>` in `.plans`, read through the git accessors. The origin covers a moved plan (`done`, `abort`, `restore`, `rename`): it is compared with the path it was committed at. A file whose origin is not tracked (a new draft) has no committed version and passes.
2. **Unchanged since the kit's last write:** at commit, the file's content equals what this command's lease last wrote (§2.2).
3. Either fails: the commit refuses before staging, naming the file and `aapp plan commit <id> "<what changed>"`; nothing is staged or committed, and the caller's own undo runs as for any failed commit.

### 2.2 The lock records content, not only size and mtime
`AAPP::LockBroker::stamp` records the file's SHA-256 on the holder's line beside its size and mtime; `check`'s state test compares the hash too. The record is on the lease list (on disk), so a lent lease's write (an `on-refine` handler, another process) is seen by its lender. Check 2 of §2.1 is `lease_check` with that state test.

### 2.3 The one way in for hand edits
- `plans_commit` takes an option `approved => 1`: the gate's check 1 is skipped (check 2 still runs: nothing may change the file during the commit).
- Only `aapp plan commit` passes it (through `AAPP::Plan::edit_commit`), after `locked_change` and the block-order check.
- Every other caller keeps calling `plans_commit` unchanged and gets the gate.
- The per-verb refusals of `freeze`, `freeze-start`, `rename` and `amend` stay: they refuse before any change, with their own wording.

### 2.4 The hash store (#278)
- `write_check_report` keeps the hash it warned about in its own record (`<rel>.sha256.warned` beside the recorded hash) and leaves the recorded hash as it is: a stray write still warns once.
- After a successful `plans_commit`, the recorded hash of each plan path is set to the committed content (`AAPP::Doc::record_text`), so the store means "the last version the kit wrote or committed"; an approved hand edit no longer warns.
- The gate never reads the store.

### 🔄 Migration & Compatibility Strategy
- **Compatibility Mode**: `Clean Break`: a plan with uncommitted edits is refused by every kit command but `aapp plan commit`; nothing migrates.
- **Fallback Inventory**: `None (Clean Break)`

---

## 🔨 3. Implementation Steps & Execution Checklist

### 🧪 Test inventory
To be completed at refine (the refine checklist's check 3): every test whose fixture edits a plan by hand (`AAPP::Tests::plan_hand_edit`, `plan_change`) and then runs a kit verb other than `aapp plan commit` is altered to commit its edit first, or recorded here as checked.

**New** (names to be confirmed at refine):
- `t/core/doc_plan.t::test_kit_commit_refuses_hand_edit`: a plans commit of a plan edited by hand, without `approved`, refuses naming `aapp plan commit`; nothing staged.
- `t/core/doc_plan.t::test_moved_plan_checked_at_origin`: a plan edited by hand, then moved by the kit, refuses at the commit.
- `t/core/doc_plan.t::test_hand_edit_during_command_refused`: a hand edit landing after the kit's write, same size and mtime, refuses the commit.
- `t/core/lock_broker.t::test_check_compares_content`: same size and mtime, other content: `check` fails.
- `t/verb/commit.t::test_record_refuses_dirty_plan`: `aapp commit` with an uncommitted plan edit refuses its record step, naming `aapp plan commit`.
- `t/verb/plan/commit.t::test_plan_commit_records_hash`: an approved hand edit leaves no stray-write warning after it.
- `t/core/doc.t::test_write_check_report_keeps_recorded_hash`: a reported stray write leaves the recorded hash unchanged and warns once.

**Altered:** `t/core/doc_plan.t::test_hand_edit_commit_waits_for_holder` (commits with `approved => 1`); `t/core/doc.t::test_write_check_report_warns_once` (the warned record, not the recorded hash).

### Phase 1: The lock and the gate
- [ ] Task 1.1: `LockBroker::stamp` and `check` record and compare the content hash (§2.2). **Tests:** `t/core/lock_broker.t::test_check_compares_content`.
- [ ] Task 1.2: The gate in `commit_leases` / `plans_commit`: snapshot against `HEAD:<origin>`, content against the last stamp; the `approved` option (§2.1, §2.3). **Tests:** `t/core/doc_plan.t::test_kit_commit_refuses_hand_edit`, `::test_moved_plan_checked_at_origin`, `::test_hand_edit_during_command_refused`; `::test_hand_edit_commit_waits_for_holder` altered.
- [ ] Task 1.3: `aapp plan commit` passes `approved` through `edit_commit`. **Tests:** `t/verb/commit.t::test_record_refuses_dirty_plan`.

### Phase 2: The hash store
- [ ] Task 2.1: `write_check_report` keeps the warned hash apart; `plans_commit` records the committed content's hash (§2.4). **Tests:** `t/core/doc.t::test_write_check_report_keeps_recorded_hash`, `t/verb/plan/commit.t::test_plan_commit_records_hash`; `t/core/doc.t::test_write_check_report_warns_once` altered.

### Phase 3: Fixtures, docs, verification
- [ ] Task 3.1: The fixtures of the test inventory commit their hand edits before running a kit verb.
- [ ] Task 3.2: Contract lines: `lib/docs/core/doc_plan.md`, `lib/docs/core/doc.md`, `lib/docs/core/lock_broker.md`, `lib/docs/verbs/commit.md`, `lib/docs/verbs/plan.md` (the refusal every plan-writing verb now gives).
- [ ] Task 3.3: `ARCHITECTURE.md` and `.agents/CODEMAP.md`: the gate in `plans_commit`, the content hash in the lock, the hash store's meaning.
- [ ] Task 3.4: `./aapp test strict quiet`.
- [ ] Task 3.5: Log every finding outside the Target Files as an issue (`aapp issue log`).

---

## 💥 4. Blast Radius & System Boundaries

### 📂 Target Files (Modifications & Additions)
> **Rule for Execution Agent:** You are strictly forbidden from modifying any files outside of this explicit list without prior human approval.
>
> **Authoring rule:** the **first** `backticked path` on a line is the target. Everything after it is prose.
- [ ] `lib/AAPP/CommitEngine.pm` -> The gate; the `approved` option; the hash recorded after a commit.
- [ ] `lib/AAPP/Plan.pm` -> `commit_leases` runs the two checks; `edit_commit` passes `approved`.
- [ ] `lib/AAPP/LockBroker.pm` -> The content hash in `stamp` and `check`.
- [ ] `lib/AAPP/Runner/Plan/Commit.pm` -> `aapp plan commit` is the approved channel.
- [ ] `lib/AAPP/Doc.pm` -> `write_check_report` keeps the warned hash apart.
- [ ] `lib/AAPP/Tests.pm` -> Fixture helpers that commit their hand edits, if the inventory needs one.
- [ ] `t/core/doc_plan.t` -> The gate.
- [ ] `t/core/lock_broker.t` -> The content check.
- [ ] `t/core/doc.t` -> The hash store.
- [ ] `t/verb/commit.t` -> The record step's refusal.
- [ ] `t/verb/plan/commit.t` -> The approved channel.
- [ ] `lib/docs/core/doc_plan.md` -> Contract lines.
- [ ] `lib/docs/core/doc.md` -> Contract lines.
- [ ] `lib/docs/core/lock_broker.md` -> Contract lines.
- [ ] `lib/docs/verbs/commit.md` -> Contract lines.
- [ ] `lib/docs/verbs/plan.md` -> The refusal of plan-writing verbs.
- [ ] `ARCHITECTURE.md` -> The gate and the lock's content hash.
- [ ] `.agents/CODEMAP.md` -> `plans_commit`, `commit_leases`, `LockBroker::stamp`/`check`, the hash store.

### 🛑 Out of Bounds (Do Not Touch)
- [ ] `lib/AAPP/Runner/Plan/Freeze.pm` -> Its refusal of a dirty plan stays as it is (§2.3).

---

## ❓ 5. Open Questions (Optional / Gate)
* [ ] **Question 1:** Which test fixtures hand-edit a plan and then run a kit verb: the test inventory, from a run of the suite with the gate in place, at refine.
* [ ] **Question 2:** The refusal text: one line naming the file and `aapp plan commit <id> "<what changed>"`, or also a second line naming how to drop the edit (`git -C .plans restore`, which the kit otherwise never tells an agent to run)?

---

## 📦 6. Change Log & Refinement History
* **2026-11-22:** Drafted from #277 and #278: one gate in `plans_commit`, checked against the committed version and the lock's content hash; `aapp plan commit` the one approved channel; the hash store records only kit writes and commits.
