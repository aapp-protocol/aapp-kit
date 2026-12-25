# 🗺️ Plan P-238: Document Cache
* **Created:** 2026-12-25
* **Last Refined:** 2026-12-25
* **Target Issue:** none
* **Plan ID:** P-238
* **Changelog:** Changed: a document unchanged on disk is parsed once per aapp call, and a saved one is kept as written
* **Commit Mode:** microcommits
* **Changelog Mode:** plan
* **Status:** 🟣 Under Review
* **Base:** none
* **Commits:** none
<!-- AAPP-PROTOCOL:START v0.9.0 -->
<!-- AAPP-PROTOCOL:END -->

---

## 1. Context & Architectural Goal
Every `AAPP::Doc::doc_read` reads the file and parses it again, so one `aapp` call parses the same plan many times. Parsing costs about 2 ms per plan, reading the file about 0.07 ms, and a deep copy of a parsed document about 0.05 ms (16 plans, measured 2026-12-25). After `save` the next read parses the text just written. `aapp status` still reads each plan twice per pass.

**Goal:** a small module, `AAPP::Cache`, that keeps per `aapp` call:
- each document as parsed, reused while its file's text is unchanged, and stored as written on save;
- each document as first read in the call, never replaced, for comparisons against load time;
- the raw file lines (`file_lines`, `forget`), moved from `AAPP::Util`.

Reads stay fresh: each read still reads the file and compares its text, so a change by git, a hook, a child `aapp` or another session is seen at once. Only the parse is skipped. Runs after P-229 (`plan_doc`, the file cache in `AAPP::Util`).

---

## 2. Technical Blueprint

### 2.1 `AAPP::Cache`
- Loads only `AAPP::LockBroker` (which loads only `AAPP::Constants`), so `Doc`, `State` and every other module can use it without a loop.
- **Parsed documents:** keyed by reader class and file, holding the text and the document.
  - `doc_cached($class, $file, $text)`: a deep copy of the stored document when the stored text equals `$text`; else undef.
  - `doc_keep($class, $file, $text, $doc)`: stores the text and a deep copy of the document.
  - Callers always get a copy, so a change made in memory and never saved does not leak into the next read.
- **First read:** recorded once by the first `doc_keep` for a file; a save or `forget` never replaces it.
  - `as_loaded($file)`: a deep copy of the document as first read in this call, or undef; for comparing what this call changed in memory (any item, or the whole text).
  - `as_loaded_state($file)`: the file's identity (device:inode), size, mtime and content hash at that read, taken with `AAPP::LockBroker::file_state` and `file_hash` (the lock's own facts, one implementation).
  - `changed_on_disk($file)`: whether the file changed since its first read, checked as the lock checks: identity, size and mtime first, the hash only when those agree.
- **File lines:** `file_lines($path)` and `forget($path)`, moved from `AAPP::Util` as they are. `forget` drops the file's lines and its parsed document, never its first read.

### 2.2 `AAPP::Doc`
- `doc_read`: reads the text (`_slurp`), asks `doc_cached`; on a miss parses (`from_text`) and calls `doc_keep`.
- `save`: after a successful write, calls `doc_keep` with the text it wrote and itself, so the next read reuses the document as written (write-through). A failed write calls `forget`.
- `_saved` goes: `save` talks to `AAPP::Cache` directly.
- `move`: forgets the old path.

### 2.3 Callers
- Every `AAPP::Util::file_lines` and `AAPP::Util::forget` caller switches to `AAPP::Cache::`. A `forget` that only followed a `save` goes; one that follows a change outside `save` stays.
- `AAPP::Tests` resets the cache between tests.

### 2.4 Comparisons against load time
- `as_loaded` answers "what did this file say when this call first read it"; `changed_on_disk` answers "did it change on disk since". Status alone is not enough: any item can matter. Which checks use them is §5 Q1.

### 🔄 Migration & Compatibility Strategy
- **Compatibility Mode**: `Clean Break`
- **Fallback Inventory**: `None (Clean Break)`

---

## 🔨 3. Implementation Steps & Execution Checklist

### 🧪 Required Tests (Failure & Boundary Assertions)
- [ ] `t/core/cache.t`: `test_doc_reused_while_text_unchanged`: a second read of an unchanged file returns an equal document without parsing.
- [ ] `t/core/cache.t`: `test_doc_reparsed_after_outside_change`: a file changed outside `save` is parsed again.
- [ ] `t/core/cache.t`: `test_doc_copy_isolated`: a change in memory to a returned document does not reach the next read.
- [ ] `t/core/cache.t`: `test_save_writes_through`: after `save`, the next read returns the document as written without parsing.
- [ ] `t/core/cache.t`: `test_as_loaded_survives_save`: after a save that changes Status, `as_loaded` still gives the first-read Status.
- [ ] `t/core/cache.t`: `test_changed_on_disk`: false for an untouched file; true after an outside edit of the same size and mtime (hash decides), after a size change, and after the file is replaced (new inode).
- [ ] `t/core/cache.t`: `test_forget_keeps_first_read`: `forget` drops lines and document but not the first read.
- [ ] `t/core/cache.t`: `test_file_lines_cached`: `file_lines` reads once until `forget`.

### Phase 1: The module
- [ ] Task 1.1: `AAPP::Cache` with the file lines moved from `AAPP::Util`; callers switched.
- [ ] Task 1.2: Parsed documents and first read in `AAPP::Cache`; `AAPP::Doc` `doc_read`, `save` and `move` use them.

### Phase 2: Callers
- [ ] Task 2.1: `forget` calls that only followed a `save` go; the rest stay (grep listed in the commit).
- [ ] Task 2.2: The checks settled in §5 Q1 read `as_loaded`.

### Phase 3: Verification & Documentation
- [ ] Task 3.1: Full suite; time `aapp status` and the suite before and after, numbers in the commit.
- [ ] Task 3.2: Contracts: `cache.md` new; `util.md`, `doc.md` updated.
- [ ] Task 3.3: `ARCHITECTURE.md` and `.agents/CODEMAP.md`: the new module.
- [ ] Task 3.4: Log every finding outside the Target Files as an issue (`aapp issue log`).

---

## 💥 4. Blast Radius & System Boundaries

### 📂 Target Files (Modifications & Additions)
> **Rule for Execution Agent:** You are strictly forbidden from modifying any files outside of this explicit list without prior human approval.
>
> **Authoring rule:** the **first** `backticked path` on a line is the target. Everything after it is prose — the pre-commit hook ignores it, so naming another file in a description does *not* grant access to it. To add a second file, give it its own line. (`NEW FILE` and similar markers are skipped, so the path after them is used.)
- [ ] `NEW FILE` -> `lib/AAPP/Cache.pm` -> parsed documents, first reads, file lines.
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

---

## ❓ 5. Open Questions (Optional / Gate)
* [ ] **Question 1:** Which checks compare against the first read (`as_loaded`, `changed_on_disk`)? Settled: what is recorded (the whole document, and identity, size, mtime, hash checked in the lock's order).
* [ ] **Question 2:** `file_lines` skips the read entirely and trusts `forget`, unlike the document cache, which compares the text. Keep it as is, or check it the same way?

---

## 📦 6. Change Log & Refinement History
* **2026-12-25:** Drafted: content-checked document cache with write-through on save, first reads, file lines from `AAPP::Util`.
* **2026-12-25:** First read records the whole document and the lock's file facts (identity, size, mtime, hash last); Status alone is not enough.
