# 🗺️ Plan P-249: Retire Doc Write Check
* **Created:** 2026-12-27
* **Last Refined:** 2026-12-27
* **Target Issue:** #341
* **Plan ID:** P-249
* **Changelog:** Changed: plan writes no longer leave hash files in `.plans/pickup/`; the doc write check and its hook sample are gone
* **Commit Mode:** microcommits
* **Changelog Mode:** plan
* **Status:** 🟣 Under Review
* **Base:** none
* **Commits:** none
<!-- AAPP-PROTOCOL:START v0.9.0 -->
<!-- AAPP-PROTOCOL:END -->

---

## 1. Context & Architectural Goal
`AAPP::Doc::save` records a SHA-256 of every file it writes under the plans root in `.plans/pickup/doc-hashes/`; `move` carries it and `aapp plan commit` re-records it. The only reader is `write_check`, reached through the opt-in sample `examples/hooks/doc-write-check.sample`, which warns about plans written outside `save`. It served the `AAPP::Doc` migration; the plan-file lease in `save` and the pre-commit gate now guard plan writes. Every save still writes a hash file nobody reads, and orphans pile up (a removed mini plan keeps its hash).

Two more leftovers sit on the `plans` branch: `.plans/plan-template.md` (the kit reads its template from `templates/documents/` in place) and `.plans/state_matrix.md` (the old board, replaced by `aapp status`). Nothing reads either.

Goal: remove the hashing, the write check, its log path, the sample and the two leftover plans files. Clean break.

---

## 2. Technical Blueprint
- `lib/AAPP/Doc.pm`: `save` stops recording a hash; `move` stops carrying one. Removed: `_hash_file`, `_record_hash`, `_write_hash`, `_file_sha`, `_read_hash`, `record_text`, `write_check`, `write_check_report`, and `use Digest::SHA` (no other user in the module).
- `lib/AAPP/Paths.pm`: `doc_hash_dir` and `doc_gate_log` removed.
- `lib/AAPP/CommitEngine.pm`: the `record_text` call after a plans commit removed, with its `require AAPP::Doc` (its only use there).
- `examples/hooks/doc-write-check.sample`: deleted. `aapp hooks list` lists samples from the folder, so no catalog changes.
- `.plans/plan-template.md`, `.plans/state_matrix.md`: deleted on the `plans` branch, in the `.plans` worktree, as one commit of their own (the code landing does not carry `plans` branch files). `t/core/template_sync.t::test_status_reports_no_template_drift` builds its own leftover `.plans/plan-template.md` and stays.
- `docs/reference/03-configuration-matrix.md`: the `aapp.planState` tuple's `<heading>` is described as "the `state_matrix.md` section"; it becomes the `aapp plan list` lane the status is listed under (`AAPP::Config::plan_state_slugs`, read by `AAPP::Runner::Plan::List`).
- Unchanged: the plan-file lease (`AAPP::Lease`, its own start hashes), `GroupDocs` section checksums, hook registry hashes.

### 🔄 Migration & Compatibility Strategy
- **Compatibility Mode**: `Clean Break`
- **Fallback Inventory**: `None (Clean Break)`. Existing `.plans/pickup/doc-hashes/` folders in other clones are left as they are: the kit neither reads nor removes them (gitignored, local).

---

## 🔨 3. Implementation Steps & Execution Checklist

### Phase 1: Tests and contracts
- [ ] Task 1.1: `t/core/doc.t`: remove `test_hash_recorded_and_moved`, `test_write_check_names_outside_writes`, `test_write_check_report_warns_once`, `test_write_check_report_keeps_recorded_hash`, `test_handler_warns_never_refuses`; `lib/docs/core/doc.md`: remove their five contract lines and the hash text of `save`, `move`, `write_check`, `write_check_report`. The moved plan's inode stays tested by `test_move_keeps_inode`.
- [ ] Task 1.2: `t/verb/plan/commit.t`: remove `test_plan_commit_records_hash`; `lib/docs/verbs/plan.md`: remove its contract line.

### Phase 2: Code
- [ ] Task 2.1: `lib/AAPP/Doc.pm`: remove the hashing from `save` and `move` and the subs listed in §2.
- [ ] Task 2.2: `lib/AAPP/Paths.pm`: remove `doc_hash_dir` and `doc_gate_log`.
- [ ] Task 2.3: `lib/AAPP/CommitEngine.pm`: remove the `record_text` call.
- [ ] Task 2.4: delete `examples/hooks/doc-write-check.sample`.
- [ ] Task 2.5: delete `.plans/plan-template.md` and `.plans/state_matrix.md` in the `.plans` worktree, one commit on the `plans` branch.

### Phase 3: Verification & Documentation
- [ ] Task 3.1: `grep -rn` the removed names (`record_text`, `write_check`, `doc_hash_dir`, `doc_gate_log`, `doc-hashes`, `doc-gate`, `AAPP_DOC_GATE_LOG`, `doc-write-check`, `state_matrix`) across `lib`, `t`, `docs`, `examples`, `templates`, `.agents`: no hit left. Run `aapp test`.
- [ ] Task 3.2: `.agents/CODEMAP.md`: the `lib/AAPP/Doc.pm` line drops the hash and write-check clauses.
- [ ] Task 3.3: `docs/reference/03-configuration-matrix.md`: the `<heading>` wording as in §2.
- [ ] Task 3.4: Log every finding outside the Target Files as an issue (`aapp issue log`); none stays in chat only.

---

## 💥 4. Blast Radius & System Boundaries

### 📂 Target Files (Modifications & Additions)
- [ ] `lib/AAPP/Doc.pm` -> hashing and write check removed (Task 2.1).
- [ ] `lib/AAPP/Paths.pm` -> `doc_hash_dir`, `doc_gate_log` removed (Task 2.2).
- [ ] `lib/AAPP/CommitEngine.pm` -> `record_text` call removed (Task 2.3).
- [ ] `examples/hooks/doc-write-check.sample` -> deleted (Task 2.4).
- [ ] `.plans/plan-template.md` -> deleted, `plans` branch (Task 2.5).
- [ ] `.plans/state_matrix.md` -> deleted, `plans` branch (Task 2.5).
- [ ] `lib/docs/core/doc.md` -> contract text and five test lines removed (Task 1.1).
- [ ] `t/core/doc.t` -> five tests removed (Task 1.1).
- [ ] `lib/docs/verbs/plan.md` -> one test line removed (Task 1.2).
- [ ] `t/verb/plan/commit.t` -> one test removed (Task 1.2).
- [ ] `.agents/CODEMAP.md` -> `Doc.pm` line updated (Task 3.2).
- [ ] `docs/reference/03-configuration-matrix.md` -> `<heading>` names the `aapp plan list` lane (Task 3.3).
- [ ] `CHANGELOG.md` -> the plan's entry, written by `aapp commit`.

### 🛑 Out of Bounds (Do Not Touch)
- [ ] `lib/AAPP/Lease.pm` -> lease start hashes are a different mechanism and stay.
- [ ] `ARCHITECTURE.md` -> its hash mentions are the lease's; no change.

---

## ❓ 5. Open Questions (Optional / Gate)
*(None — design is fully specified)*

---

## 📦 6. Change Log & Refinement History
* **2026-12-27:** Promoted from #341; callers, tests and contract lines inventoried. Added the leftover `.plans/plan-template.md` and `.plans/state_matrix.md`.
