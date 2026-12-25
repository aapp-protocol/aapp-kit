# 🗺️ Plan P-239: A Documents Sub Blocks Break After Edits
* **Created:** 2026-12-25
* **Last Refined:** 2026-12-25
* **Target Issue:** #326
* **Plan ID:** P-239
* **Changelog:** Fixed: a document reads the same after an edit as its saved text read fresh: readers descend sub-blocks, and the sub-block index survives a copy
* **Commit Mode:** microcommits
* **Changelog Mode:** plan
* **Status:** 🟣 Under Review
* **Base:** none
* **Commits:** none
<!-- AAPP-PROTOCOL:START v0.9.0 -->
<!-- AAPP-PROTOCOL:END -->

---

## 1. Context & Architectural Goal
P-228 §2.3 set the rules for a section's list: "a walk skips a fence item (a hash of kind `fence`) and descends a sub-block (an array)", and "a writer passes the list's own index (a document's `{headers}`, a section's sub-block index)". The code breaks both:
- `AAPP::Doc::Head::sub_blocks` nests a section's `###` parts into sub-lists on first use and keeps their index in `$self->{subs}{$list}`, keyed by the list's memory address. A deep copy gets new addresses: the index is lost, and the next `sub_blocks` treats the existing sub-lists as plain items, so `sub_block`, `sub_append` and `add_sub` find no sub-block.
- Four readers filter `grep { !ref }` and so skip a nested sub-block (a fifth, `open_questions`, descends one level inline): they read nothing in a section `sub_blocks` has nested. After `add_sub`, `AAPP::Amend::requests` gives 0 lines in memory and 262 on the saved text read fresh.

Every read parsed the file again, which hid both. P-238 (Document Cache) keeps a saved document as written and hands out copies, so both now break commands (`verb/amend`, `verb/group`).

**Goal:** an edited document, and a copy of it, read the same as its text read fresh.

---

## 2. Technical Blueprint

### 2.1 The sub-block index comes from the list
- `sub_blocks($key)` keeps no memo. It builds the index from the section's list each call: an item that is an array whose first line is a level-3 heading is an existing sub-block and is indexed as it stands; a section whose `###` headings are still lines is nested first, as now.
- `$self->{subs}` goes, and with it the `delete` in `remove_section`.
- Writers keep passing the index they were given (`add_sub`, `Runner/Plan/Tdd.pm::inject`); the next call reads the same positions from the list.

### 2.2 One walk over a list
- `AAPP::Doc::Head::body_lines($list)`: the lines of a list in order, descending sub-blocks (arrays), skipping items (fence items and the other hashes); lines as they stand (callers make them bare).
- Its callers, each now reading a nested section as a flat one:
  - `Doc::Head::sub_lines` (every section before the custom one, or the one named);
  - `Doc::Head::open_questions` (today descends one level inline);
  - `Doc::Targets::has_required_test_files` (Blast Radius);
  - `Doc::Plan::task_counts` (Implementation Steps);
  - `AAPP::Amend` claims: the landed `R<n> (by …)` Target Files lines of every section.
- Readers by position (`Doc::Group` member slots and Architecture & Codemap entries, `Hooks/PreCommit.pm::_split_amendments`, `Runner/Plan/Done.pm::required_ticks` on one sub-block) keep their walks: they read sections `sub_blocks` never nests, or one sub-block's own lines.

### 🔄 Migration & Compatibility Strategy
- **Compatibility Mode**: `Clean Break`
- **Fallback Inventory**: `None (Clean Break)`

---

## 🔨 3. Implementation Steps & Execution Checklist

### 🧪 Required Tests (Failure & Boundary Assertions)
- [ ] `t/core/doc_head.t::test_sub_blocks_survive_a_copy` -> after `sub_blocks` and `add_sub`, a deep copy finds the same sub-blocks by name, and `sub_append` into one of them succeeds.
- [ ] `t/core/doc_head.t::test_sub_blocks_index_from_the_list` -> calling `sub_blocks` twice gives the same index; a section already nested is not nested again.
- [ ] `t/core/doc_head.t::test_nested_section_reads_as_parsed` -> after `add_sub` and `sub_append` on a group plan, `sub_lines`, `open_questions`, `AAPP::Amend::requests`, `Doc::Plan::task_counts` and `Doc::Targets::has_required_test_files` give what they give on `text()` read fresh.
- [ ] `t/core/doc_head.t::test_body_lines_walk` -> `body_lines` descends sub-blocks and skips fence items.

### Phase 1: The index
- [ ] Task 1.1: `sub_blocks` builds its index from the list; `{subs}` and its `delete` go (§2.1).

### Phase 2: The walk
- [ ] Task 2.1: `body_lines` in `Doc::Head`; `sub_lines` and `open_questions` use it.
- [ ] Task 2.2: `Doc::Targets::has_required_test_files`, `Doc::Plan::task_counts` and the `AAPP::Amend` claims use it.

### Phase 3: Verification & Documentation
- [ ] Task 3.1: Full suite.
- [ ] Task 3.2: Contracts: `doc_head.md` (`sub_blocks`, `body_lines`, the new tests).
- [ ] Task 3.3: `ARCHITECTURE.md` and `.agents/CODEMAP.md` where they describe sub-blocks.
- [ ] Task 3.4: Log every finding outside the Target Files as an issue (`aapp issue log`).

---

## 💥 4. Blast Radius & System Boundaries

### 📂 Target Files (Modifications & Additions)
> **Rule for Execution Agent:** You are strictly forbidden from modifying any files outside of this explicit list without prior human approval.
>
> **Authoring rule:** the **first** `backticked path` on a line is the target. Everything after it is prose — the pre-commit hook ignores it, so naming another file in a description does *not* grant access to it. To add a second file, give it its own line. (`NEW FILE` and similar markers are skipped, so the path after them is used.)
- [ ] `lib/AAPP/Doc/Head.pm` -> `sub_blocks` from the list; `body_lines`; `sub_lines`, `open_questions`, `remove_section`.
- [ ] `lib/AAPP/Doc/Targets.pm` -> `has_required_test_files` walks with `body_lines`.
- [ ] `lib/AAPP/Doc/Plan.pm` -> `task_counts` walks with `body_lines`.
- [ ] `lib/AAPP/Amend.pm` -> the claims walk with `body_lines`.
- [ ] `t/core/doc_head.t` -> the required tests.
- [ ] `lib/docs/core/doc_head.md` -> `sub_blocks`, `body_lines`, the tests.
- [ ] `ARCHITECTURE.md` -> sub-blocks, if described.

### 🛑 Out of Bounds (Do Not Touch)
- [ ] `lib/AAPP/Doc.pm` -> P-238 changes it in development; nothing here needs it.
- [ ] `lib/AAPP/Cache.pm` -> P-238's.

---

## ❓ 5. Open Questions (Optional / Gate)
* [ ] **Question 1:** P-228 said readers walk `section_list` with "no new function". Five readers repeat the same walk, and four got it wrong the same way. One walk (`body_lines`, §2.2), or each reader descends sub-blocks itself?

---

## 📦 6. Change Log & Refinement History
* **2026-12-25:** Drafted from #326 (hotfix of P-238): the sub-block index from the list, one walk that descends sub-blocks.
