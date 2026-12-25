# 🗺️ Plan P-239: A Documents Sub Blocks Break After Edits
* **Created:** 2026-12-25
* **Last Refined:** 2026-12-25
* **Target Issue:** #326
* **Plan ID:** P-239
* **Changelog:** Fixed: the document body has its own module, AAPP::Doc::Body; an edited document, and a copy of it, read the same as its saved text read fresh
* **Commit Mode:** microcommits
* **Changelog Mode:** plan
* **Status:** 🟣 Under Review
* **Base:** none
* **Commits:** none
<!-- AAPP-PROTOCOL:START v0.9.0 -->
<!-- AAPP-PROTOCOL:END -->

---

## 1. Context & Architectural Goal
A document has two parts: the head (the title, the doc header, the protocol block) and the body (sections, cut by their titles into blocks and sub-blocks). The design settled for P-227 kept them apart: the header in its module, each type's body in its own. P-227's module table instead gave `AAPP::Doc::Head` "sections by name", so the body's section and sub-block code sits in the header module.

Two defects sit in that code. P-228 §2.3 set the rules for a section's list: "a walk skips a fence item (a hash of kind `fence`) and descends a sub-block (an array)", and "a writer passes the list's own index (a document's `{headers}`, a section's sub-block index)". The code breaks both:
- `sub_blocks` nests a section's `###` parts into sub-lists on first use and keeps their index in `$self->{subs}{$list}`, keyed by the list's memory address. A deep copy gets new addresses: the index is lost, and the next `sub_blocks` treats the existing sub-lists as plain items, so `sub_block`, `sub_append` and `add_sub` find no sub-block.
- Four readers filter `grep { !ref }` and so skip a nested sub-block (a fifth, `open_questions`, descends one level inline). After `add_sub`, `AAPP::Amend::requests` gives 0 lines in memory and 262 on the saved text read fresh.

Every read parsed the file again, which hid both. P-238 (Document Cache) keeps a saved document as written and hands out copies, so both now break commands (`verb/amend`, `verb/group`).

**Goal:** the body in its own module, `AAPP::Doc::Body`; an edited document, and a copy of it, read the same as its text read fresh.

---

## 2. Technical Blueprint

### 2.1 Modules
| Module | Parent | Owns |
| :--- | :--- | :--- |
| `AAPP::Doc` | — | The file: read, lines, the forms, headings, the fence rule and the cutter (`cut_sections`, by titles), save, move |
| `AAPP::Doc::Head` | `AAPP::Doc` | The head: the types and the reader by type, the doc header, the protocol block, the custom section |
| `AAPP::Doc::Body` (`NEW`) | `AAPP::Doc::Head` | The body: sections by name, sub-blocks, the one walk, line edits in the body, and the sections every type has (Open Questions, Change Log) |
| `AAPP::Doc::Plan` | `AAPP::Doc::Body` | The plan body (also miniplan, amendment): its section table and parsers |
| `AAPP::Doc::Group` | `AAPP::Doc::Body` | The group body: its section table and parsers |

- Moved from `Doc::Head` to `Doc::Body`, names unchanged: `section`, `sections`, `section_of_line`, `section_lines`, `section_list`, `sub_lines`, `remove_section`, `sub_blocks`, `sub_block`, `sub_append`, `add_sub`, `add_section_before`, `replace_line`, `remove_line`, `_line_at`, `open_questions`, `change_log_add`, `_change_log_line`.
- Callers call these as methods on a document, so none changes. A document of no type stays a `Doc::Head`: it has a head and no body parser.

### 2.2 The sub-block index comes from the list
- `sub_blocks($key)` keeps no memo. It builds the index from the section's list each call: an item that is an array whose first line is a level-3 heading is an existing sub-block and is indexed as it stands; a section whose `###` headings are still lines is nested first, as now.
- `$self->{subs}` goes, and with it the `delete` in `remove_section`.
- Writers keep passing the index they were given (`add_sub`, `Runner/Plan/Tdd.pm::inject`); the next call reads the same positions from the list.

### 2.3 One walk over a list
- `AAPP::Doc::Body::body_lines($list)`: the lines of a list in order, descending sub-blocks (arrays), skipping items (fence items and the other hashes); lines as they stand (callers make them bare).
- Its callers, each now reading a nested section as a flat one: `sub_lines`; `open_questions`; `Doc::Targets::has_required_test_files` (Blast Radius); `Doc::Plan::task_counts` (Implementation Steps); the `AAPP::Amend` claims (landed `R<n> (by …)` Target Files lines of every section).
- Readers by position (`Doc::Group` member slots and Architecture & Codemap entries, `Hooks/PreCommit.pm::_split_amendments`, `Runner/Plan/Done.pm::required_ticks` on one sub-block) keep their walks: they read sections `sub_blocks` never nests, or one sub-block's own lines.

### 🔄 Migration & Compatibility Strategy
- **Compatibility Mode**: `Clean Break`
- **Fallback Inventory**: `None (Clean Break)`

---

## 🔨 3. Implementation Steps & Execution Checklist

### 🧪 Required Tests (Failure & Boundary Assertions)
- [ ] `t/core/doc_body.t::test_sub_blocks_survive_a_copy` -> after `sub_blocks` and `add_sub`, a deep copy finds the same sub-blocks by name, and `sub_append` into one of them succeeds.
- [ ] `t/core/doc_body.t::test_sub_blocks_index_from_the_list` -> calling `sub_blocks` twice gives the same index; a section already nested is not nested again.
- [ ] `t/core/doc_body.t::test_nested_section_reads_as_parsed` -> after `add_sub` and `sub_append` on a group plan, `sub_lines`, `open_questions`, `AAPP::Amend::requests`, `Doc::Plan::task_counts` and `Doc::Targets::has_required_test_files` give what they give on `text()` read fresh.
- [ ] `t/core/doc_body.t::test_body_lines_walk` -> `body_lines` descends sub-blocks and skips fence items.
- [ ] `t/core/doc_head.t::test_head_owns_no_body` -> `AAPP::Doc::Head` defines none of the moved subs; `AAPP::Doc::Plan` and `AAPP::Doc::Group` are `AAPP::Doc::Body`s.
- Moved beside their module, unchanged: `test_headings_by_name`, `test_level3_inside_their_section`, `test_sections_added_and_removed_keep_sub_blocks` (from `t/core/doc_head.t`); `test_sub_blocks_keep_fence_items`, `test_open_questions_skip_fences` (from `t/core/doc_plan.t`); to `t/core/doc_body.t`.

### Phase 1: The body module
- [ ] Task 1.1: `AAPP::Doc::Body` with the subs of §2.1 moved from `Doc::Head`; `Doc::Plan` and `Doc::Group` take it as parent; the five tests move to `t/core/doc_body.t`; contracts `doc_body.md` (new), `doc_head.md`, `doc_plan.md`, `doc_group.md`.

### Phase 2: The fixes
- [ ] Task 2.1: `sub_blocks` builds its index from the list; `{subs}` and its `delete` go (§2.2).
- [ ] Task 2.2: `body_lines`; `sub_lines`, `open_questions`, `Doc::Targets::has_required_test_files`, `Doc::Plan::task_counts` and the `AAPP::Amend` claims use it (§2.3).

### Phase 3: Verification & Documentation
- [ ] Task 3.1: Full suite.
- [ ] Task 3.2: `ARCHITECTURE.md` (the document modules paragraph) and `.agents/CODEMAP.md` (a `Doc/Body.pm` entry; `Doc/Plan.pm` and `Doc/Group.pm` under `AAPP::Doc::Body`).
- [ ] Task 3.3: Log every finding outside the Target Files as an issue (`aapp issue log`).

---

## 💥 4. Blast Radius & System Boundaries

### 📂 Target Files (Modifications & Additions)
> **Rule for Execution Agent:** You are strictly forbidden from modifying any files outside of this explicit list without prior human approval.
>
> **Authoring rule:** the **first** `backticked path` on a line is the target. Everything after it is prose — the pre-commit hook ignores it, so naming another file in a description does *not* grant access to it. To add a second file, give it its own line. (`NEW FILE` and similar markers are skipped, so the path after them is used.)
- [ ] `NEW FILE` -> `lib/AAPP/Doc/Body.pm` -> the body: sections, sub-blocks, `body_lines`.
- [ ] `NEW FILE` -> `t/core/doc_body.t` -> the body's tests, moved and new.
- [ ] `NEW FILE` -> `lib/docs/core/doc_body.md` -> its contract.
- [ ] `lib/AAPP/Doc/Head.pm` -> the body subs leave.
- [ ] `lib/AAPP/Doc/Plan.pm` -> parent `AAPP::Doc::Body`; `task_counts` walks with `body_lines`.
- [ ] `lib/AAPP/Doc/Group.pm` -> parent `AAPP::Doc::Body`.
- [ ] `lib/AAPP/Doc/Targets.pm` -> `has_required_test_files` walks with `body_lines`.
- [ ] `lib/AAPP/Amend.pm` -> the claims walk with `body_lines`.
- [ ] `lib/AAPP/Review.pm` -> its comment names `AAPP::Doc::Body::replace_line`.
- [ ] `t/core/doc_head.t` -> moved tests leave; `test_head_owns_no_body`.
- [ ] `t/core/doc_plan.t` -> moved tests leave.
- [ ] `lib/docs/core/doc_head.md` -> the head only.
- [ ] `lib/docs/core/doc_plan.md` -> parent; moved tests.
- [ ] `lib/docs/core/doc_group.md` -> parent.
- [ ] `ARCHITECTURE.md` -> the document modules.

### 🛑 Out of Bounds (Do Not Touch)
- [ ] `lib/AAPP/Doc.pm` -> P-238 changes it in development; nothing here needs it.
- [ ] `lib/AAPP/Cache.pm` -> P-238's.

---

## ❓ 5. Open Questions (Optional / Gate)
* [x] **Question 1:** One walk (`body_lines`) or each reader descending sub-blocks itself? One walk: five readers repeat it and four got it wrong the same way.
* [x] **Question 2:** Where does the body code go? `AAPP::Doc::Body`, between `Doc::Head` and the type modules: the head and the body apart, as settled for P-227.

---

## 📦 6. Change Log & Refinement History
* **2026-12-25:** Drafted from #326 (hotfix of P-238): the body moves to `AAPP::Doc::Body`; the sub-block index from the list; one walk that descends sub-blocks.
