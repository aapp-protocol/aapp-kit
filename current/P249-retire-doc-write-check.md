# 🗺️ Plan P-249: Retire Doc Write Check
* **Created:** 2026-12-27
* **Last Refined:** 2026-12-27
* **Target Issue:** #341
* **Plan ID:** P-249
* **Changelog:** Changed: plan writes no longer leave hash files in `.plans/pickup/`; the doc write check and its hook sample are gone
* **Commit Mode:** microcommits
* **Changelog Mode:** plan
* **Status:** ⚡ In Development
* **Base:** `25aa28ef` (develop)
* **Worktree:** .workspace/P249 (plan/P249-retire-doc-write-check)
* **Commits:** `cd9a6d2b`
<!-- AAPP-PROTOCOL:START v0.9.0 -->
<!-- AAPP-INVARIANTS v0.9.0 -->
> ### ⚡ Critical Execution Invariants (Read Before Writing Code)
> 1. **Blast Radius Lock**: You are strictly confined to the files listed under `### 📂 Target Files`. If write-guard refuses an edit, **do NOT bypass it** with shell scripts or sed — ask the user to add the file to Target Files first.
> 2. **Changelog Requirement**: Every commit touching source code **must** update `CHANGELOG.md` (or `.plans/CHANGELOG.md`). Run syntax checks and automated tests *before* updating the changelog.
> 3. **Attribution Trailer**: Respect configured repo attribution (`git config aapp.aiAttribution`: `none | lax | strict | notes`). When operating in `lax` or `strict` mode, AI commits must carry standard emailless semantic trailers (`AI-Agent:`, `AI-Vendor:`, `AI-Model:`). Synthetic emails are forbidden.
> 4. **Plan-Bound Commits**: Commit implementation with `aapp commit [ note "<text>" ] [ agent <Agent> vendor <Vendor> model <Model> ] "<msg>"` (or set `AAPP_AGENT_*`) so the plan records its commits. Never stage or commit the plan file yourself — the helper commits it alone. `aapp done` archives only recorded work.
> 5. **Mid-Execution Bugs**:
>    - *Non-blocking* (a bug, gap or stale text, including outside your Target Files): do not fix it; log it as an issue (`aapp issue log <sev> <type> file <path> [ file <path> ]... "<symptom>"`) and continue your plan.
>    - *Blocking and unrelated to this plan's change* (even in one of your own Target Files): run `aapp issue hotfix file <path> [ file <path> ]... "<symptom>"` (`plan` after `hotfix` when it clearly needs its own plan) and stop; it logs the issue, queues it and blocks this plan (in a single checkout it also stashes your uncommitted work in those files). The fix runs in the main checkout (`aapp issue fix next-blocker`).
>    - *Caused by this plan's change, or in code it must rewrite anyway*: that is plan work; fix it here.
> 6. **User Documentation Sync**: If your implementation introduces or alters user-facing behavior, CLI commands/options, configuration flags, or operational workflows, you **must** update documentation in accordance with the locations and conventions defined in `.agents/PROJECT.MD` (e.g. `MANUAL.md`, `README.md`, or `docs/`). End users and adopters must never be left guessing about new or changed system behavior. Documentation files and `.agents/PROJECT.MD` are always-allowed workspace invariants.
> 7. **Architecture & Codemap Sync**: If your implementation introduces new files, functions, CLI verbs, or alters architectural boundaries, you **must** update `ARCHITECTURE.md` and `.agents/CODEMAP.md` (or repo-root `CODEMAP.md`). Both files are always-allowed workspace invariants. A group member (`* **Group:**`) leaves both to its group plan's `## Architecture & Codemap` section, which the group's `done` applies.
> 8. **Fail-Closed Invariant**: Silent fallbacks (`|| true`, `|| pwd`, unchecked defaults, empty catch blocks) are strictly prohibited. Every operation must fail closed with a clear diagnostic unless a fallback is explicitly justified in code comments and registered under §2's Fallback Inventory.
> 9. **Execution Scratchpad (Optional Helper)**: Use `.plans/pickup/scratch/<plan-id>.md` as a shared working board when a task benefits from it—jotting notes, edge cases, or breaking a large §3 task into micro-tasks to resume across sessions or delegate to subagents (tick the §3 task only once its micro-tasks are verified). Check it when resuming if non-empty, and update its `Handoff State` before yielding. Out-of-scope findings still follow Invariant 5 at once, and anything that must last goes into the plan or a commit before done/abort removes the file; never cite the scratch file in a plan, a commit or the changelog.
> 10. **Project Rules**: Apply every rule in `.agents/PROJECT.MD` while implementing: its conventions, checks and documentation targets bind this plan as much as the invariants above.
<!-- AAPP-PROTOCOL:END -->

---

## 1. Context & Architectural Goal
`AAPP::Doc::save` records a SHA-256 of every file it writes under the plans root in `.plans/pickup/doc-hashes/`; `move` carries it and `aapp plan commit` re-records it. The only reader is `write_check`, reached through the opt-in sample `examples/hooks/doc-write-check.sample`, which warns about plans written outside `save`. It served the `AAPP::Doc` migration; the plan-file lease in `save` and the pre-commit gate now guard plan writes. Every save still writes a hash file nobody reads, and orphans pile up (a removed mini plan keeps its hash).

The docs still name the retired `state_matrix.md` (removed from the `plans` branch by #342).

Goal: remove the hashing, the write check, its log path and the sample, and the last docs mention of `state_matrix.md`. Clean break.

---

## 2. Technical Blueprint
- `lib/AAPP/Doc.pm`: `save` stops recording a hash; `move` stops carrying one. Removed: `_hash_file`, `_record_hash`, `_write_hash`, `_file_sha`, `_read_hash`, `record_text`, `write_check`, `write_check_report`, and `use Digest::SHA` (no other user in the module).
- `lib/AAPP/Paths.pm`: `doc_hash_dir` and `doc_gate_log` removed.
- `lib/AAPP/CommitEngine.pm`: the `record_text` call after a plans commit removed, with its `require AAPP::Doc` (its only use there).
- `examples/hooks/doc-write-check.sample`: deleted. `aapp hooks list` lists samples from the folder, so no catalog changes.
- `docs/reference/03-configuration-matrix.md`: the `aapp.planState` tuple's `<heading>` is described as "the `state_matrix.md` section"; it becomes the `aapp plan list` lane the status is listed under (`AAPP::Config::plan_state_slugs`, read by `AAPP::Runner::Plan::List`).
- `ARCHITECTURE.md`: the plan-write paragraph's sentence "After a commit the committed files' recorded hashes follow (`AAPP::Doc::record_text`) and their leases are released" keeps only the lease release.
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

### Phase 3: Verification & Documentation
- [ ] Task 3.1: `grep -rn` the removed names (`record_text`, `write_check`, `doc_hash_dir`, `doc_gate_log`, `doc-hashes`, `doc-gate`, `AAPP_DOC_GATE_LOG`, `doc-write-check`, `state_matrix`) across `lib`, `t`, `docs`, `examples`, `templates`, `.agents`, `ARCHITECTURE.md`, `CHEATSHEET.md`: no hit left. Run `aapp test`.
- [ ] Task 3.2: `.agents/CODEMAP.md`: the `lib/AAPP/Doc.pm` line drops the hash and write-check clauses; `ARCHITECTURE.md`: the `record_text` sentence as in §2.
- [ ] Task 3.3: `docs/reference/03-configuration-matrix.md`: the `<heading>` wording as in §2.
- [ ] Task 3.4: Log every finding outside the Target Files as an issue (`aapp issue log`); none stays in chat only.

---

## 💥 4. Blast Radius & System Boundaries

### 📂 Target Files (Modifications & Additions)
- [ ] `lib/AAPP/Doc.pm` -> hashing and write check removed (Task 2.1).
- [ ] `lib/AAPP/Paths.pm` -> `doc_hash_dir`, `doc_gate_log` removed (Task 2.2).
- [ ] `lib/AAPP/CommitEngine.pm` -> `record_text` call removed (Task 2.3).
- [ ] `examples/hooks/doc-write-check.sample` -> deleted (Task 2.4).
- [ ] `lib/docs/core/doc.md` -> contract text and five test lines removed (Task 1.1).
- [ ] `t/core/doc.t` -> five tests removed (Task 1.1).
- [ ] `lib/docs/verbs/plan.md` -> one test line removed (Task 1.2).
- [ ] `t/verb/plan/commit.t` -> one test removed (Task 1.2).
- [ ] `.agents/CODEMAP.md` -> `Doc.pm` line updated (Task 3.2).
- [ ] `ARCHITECTURE.md` -> `record_text` sentence removed (Task 3.2).
- [ ] `docs/reference/03-configuration-matrix.md` -> `<heading>` names the `aapp plan list` lane (Task 3.3).
- [ ] `CHANGELOG.md` -> the plan's entry, written by `aapp commit`.

### 🛑 Out of Bounds (Do Not Touch)
- [ ] `lib/AAPP/Lease.pm` -> lease start hashes are a different mechanism and stay.

---

## ❓ 5. Open Questions (Optional / Gate)
*(None — design is fully specified)*

---

## 📦 6. Change Log & Refinement History
* **2026-12-27:** Plan activated into ⚡ In Development via start.
* **2026-12-27:** Plan locked and frozen into 🔷 Frozen via freeze.
* **2026-12-27:** Promoted from #341; callers, tests and contract lines inventoried. The docs mention of `state_matrix.md` added; the plans-branch files themselves go by #342.
