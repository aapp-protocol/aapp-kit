# 🗺️ Plan P-238: Document Cache
* **Created:** 2026-12-25
* **Last Refined:** 2026-12-25
* **Target Issue:** none
* **Plan ID:** P-238
* **Changelog:** Changed: a document unchanged on disk is parsed once per aapp call, and a saved one is kept as written
* **Commit Mode:** microcommits
* **Changelog Mode:** plan
* **Status:** ⚡ In Development
* **Emergency Hotfixes:** #326
* **Base:** `9d11476c` (develop)
* **Worktree:** .workspace/P238 (plan/P238-document-cache)
* **Commits:** `2e33afaf`, `1024abfd`, `6689d624`, `51e97854`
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
Every `AAPP::Doc::doc_read` reads the file and parses it again, so one `aapp` call parses the same plan many times. Parsing costs about 2 ms per plan, reading the file about 0.07 ms, and a deep copy of a parsed document about 0.05 ms (16 plans, measured 2026-12-25). After `save` the next read parses the text just written. `aapp status` still reads each plan twice per pass.

**Goal:** a small module, `AAPP::Cache`, that keeps per `aapp` call:
- each document as parsed, reused while its file's text is unchanged, and stored as written on save;
- the raw file lines (`file_lines`, `forget`), moved from `AAPP::Util`.

Reads stay fresh: each read still reads the file and compares its text, so a change by git, a hook, a child `aapp` or another session is seen at once. Only the parse is skipped. Runs after P-229 (`plan_doc`, the file cache in `AAPP::Util`).

---

## 2. Technical Blueprint

### 2.1 `AAPP::Cache`
- Loads no other `AAPP::` module, so `Doc`, `State` and every other module can use it without a loop.
- **Parsed documents:** keyed by reader class and file, holding the text and the document.
  - `doc_cached($class, $file, $text)`: a deep copy of the stored document when the stored text equals `$text`; else undef.
  - `doc_keep($class, $file, $text, $doc)`: stores the text and a deep copy of the document.
  - Callers always get a copy, so a change made in memory and never saved does not leak into the next read.
- **File lines:** `file_lines($path)` and `forget($path)`, moved from `AAPP::Util` as they are. `forget` drops the file's lines and its parsed document.

### 2.2 `AAPP::Doc`
- `doc_read`: reads the text (`_slurp`), asks `doc_cached`; on a miss parses (`from_text`) and calls `doc_keep`.
- `save`: after a successful write, calls `doc_keep` with the text it wrote and itself, so the next read reuses the document as written (write-through). A failed write calls `forget`.
- `_saved` goes: `save` talks to `AAPP::Cache` directly.
- `move`: forgets the old path.

### 2.3 Callers
- Every `AAPP::Util::file_lines` and `AAPP::Util::forget` caller switches to `AAPP::Cache::`. A `forget` that only followed a `save` goes; one that follows a change outside `save` stays.
- `AAPP::Tests` resets the cache between tests.


### 🔄 Migration & Compatibility Strategy
- **Compatibility Mode**: `Clean Break`
- **Fallback Inventory**: `None (Clean Break)`

---

## 🔨 3. Implementation Steps & Execution Checklist

### 🧪 Required Tests (Failure & Boundary Assertions)
- [x] `t/core/cache.t`: `test_doc_reused_while_text_unchanged`: a second read of an unchanged file returns an equal document without parsing.
- [x] `t/core/cache.t`: `test_doc_reparsed_after_outside_change`: a file changed outside `save` is parsed again.
- [x] `t/core/cache.t`: `test_doc_copy_isolated`: a change in memory to a returned document does not reach the next read.
- [x] `t/core/cache.t`: `test_save_writes_through`: after `save`, the next read returns the document as written without parsing.
- [x] `t/core/cache.t`: `test_forget_drops_document`: after `forget`, the next read parses again.
- [x] `t/core/cache.t`: `test_file_lines_cached`: `file_lines` reads once until `forget`.

### Phase 1: The module
- [x] Task 1.1: `AAPP::Cache` with the file lines moved from `AAPP::Util`; callers switched.
- [x] Task 1.2: Parsed documents in `AAPP::Cache`; `AAPP::Doc` `doc_read`, `save` and `move` use them.

### Phase 2: Callers
- [x] Task 2.1: `forget` calls that only followed a `save` go; the rest stay (grep listed in the commit).
### Phase 3: Verification & Documentation
- [x] Task 3.1: Full suite; time `aapp status` and the suite before and after, numbers in the commit.
- [x] Task 3.2: Contracts: `cache.md` new; `util.md`, `doc.md` updated.
- [x] Task 3.3: `ARCHITECTURE.md` and `.agents/CODEMAP.md`: the new module.
- [x] Task 3.4: Log every finding outside the Target Files as an issue (`aapp issue log`).

---

## 💥 4. Blast Radius & System Boundaries

### 📂 Target Files (Modifications & Additions)
> **Rule for Execution Agent:** You are strictly forbidden from modifying any files outside of this explicit list without prior human approval.
>
> **Authoring rule:** the **first** `backticked path` on a line is the target. Everything after it is prose — the pre-commit hook ignores it, so naming another file in a description does *not* grant access to it. To add a second file, give it its own line. (`NEW FILE` and similar markers are skipped, so the path after them is used.)
- [ ] `NEW FILE` -> `lib/AAPP/Cache.pm` -> parsed documents, file lines.
- [ ] `NEW FILE` -> `t/core/cache.t` -> the required tests.
- [ ] `NEW FILE` -> `lib/docs/core/cache.md` -> its contract.
- [ ] `lib/AAPP/Util.pm` -> the file cache leaves.
- [ ] `lib/AAPP/Doc.pm` -> `doc_read`, `save`, `move` use the cache; `_saved` goes.
- [ ] `lib/AAPP/Tests.pm` -> resets the cache.
- [ ] `lib/AAPP/Plan.pm` -> callers.
- [ ] `lib/AAPP/Issue.pm` -> callers.
- [ ] `lib/AAPP/Health.pm` -> callers.
- [ ] `lib/AAPP/Lease.pm` -> callers.
- [ ] `lib/AAPP/Ledger.pm` -> callers.
- [ ] `lib/AAPP/Pickup.pm` -> callers.
- [ ] `lib/AAPP/CommitEngine.pm` -> callers.
- [ ] `lib/AAPP/Runner/Amend.pm` -> callers.
- [ ] `lib/AAPP/Runner/Plan.pm` -> callers.
- [ ] `lib/AAPP/Runner/Review/Draft.pm` -> callers.
- [ ] `lib/AAPP/Runner/Group/Start.pm` -> callers.
- [ ] `lib/AAPP/Runner/Group/Done.pm` -> callers.
- [ ] `lib/AAPP/Runner/Plan/Freeze.pm` -> callers.
- [ ] `lib/AAPP/Runner/Plan/Block.pm` -> callers.
- [ ] `lib/AAPP/Runner/Plan/Unblock.pm` -> callers.
- [ ] `lib/AAPP/Runner/Plan/Done.pm` -> callers.
- [ ] `lib/AAPP/Runner/Plan/Start.pm` -> callers.
- [ ] `lib/docs/core/util.md` -> the file cache leaves.
- [ ] `lib/docs/core/doc.md` -> reads and saves through the cache.
- [ ] `ARCHITECTURE.md` -> the new module.

### 🛑 Out of Bounds (Do Not Touch)
- [ ] `lib/AAPP/State.pm` -> keeps repository facts; it reads documents through `plan_doc`, nothing else.

### Amendments
- **DEV-1** 2026-12-25 · `lib/AAPP/Cache.pm` · Documents keyed by file, not reader class: save does not know its reader; doc_read reuses a kept document only when it is of the module its reader gives
- **DEV-2** 2026-12-25 · `lib/AAPP/Plan.pm` · plan_edit's forget before its read goes too: doc_read reads the file fresh and reuses a kept document only for the same text, so the forget only forced a reparse

---

## ❓ 5. Open Questions (Optional / Gate)
* [x] **Question 1:** A first-read record per file? No: no check needs it (the lock already refuses outside changes while held, and hooks change plans under a lent lock); hooks would be served by the lock's snapshot, not the cache.
* [x] **Question 2:** `file_lines` checked like documents? No: it parses nothing, so its only saving is the read a text check would repeat; it moves as is and trusts `forget` from every writer of its files.

---

## 📦 6. Change Log & Refinement History
* **2026-12-25:** Plan frozen and activated into ⚡ In Development via freeze-start.
* **2026-12-25:** Drafted: content-checked document cache with write-through on save, file lines from `AAPP::Util`; no first-read record (Q1); `file_lines` moves unchecked (Q2).
