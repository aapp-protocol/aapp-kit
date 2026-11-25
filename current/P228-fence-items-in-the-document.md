# 🗺️ Plan P-228: Fence Items In The Document
* **Created:** 2026-11-25 | **Last Refined:** 2026-11-25
* **Target Issue / Milestone:** #292
* **Plan ID:** P-228
* **Changelog:** Fixed: a fence in a plan document ends only on its own closing marker and is held as one item, so no reader scans for fences again
* **Commit Mode:** microcommits
* **Changelog Mode:** plan
* **Status:** 🟣 Under Review
* **Base:** none
* **Commits:** none
<!-- AAPP-PROTOCOL:START v0.9.0 -->
<!-- AAPP-PROTOCOL:END -->

---

## 1. Context & Architectural Goal
`AAPP::Doc::fenced` flips between inside and outside on every line of three backticks or more (#292). An inner code block inside a longer fence (a group plan's ```` ```` ```` sections holding a ```` ``` ```` block) ends the outer fence, so its lines are read as body text: a line starting `## ` there cuts a section, and a `### ` there starts a sub-block. The lines inside a fence differ in every project, so the parse must never depend on them.

The document is also held as flat lines per section, so every walk scans its lines for fences again: nine calls outside `AAPP::Doc` (`Doc::Plan` 4, `State` 3, `Runner/Plan/Done.pm` 1, plus `Doc::Plan::cut`).

**Goal:** the document is cut once. From an opening marker to its own closing marker, a fence is pure text: one item of its section. The kinds' parsers break sections into sub-sections and lines; no module outside `AAPP::Doc` calls a fence function. Runs after group P-204 lands and before P-227, which then moves the header and line kinds over a document already cut into sections and fence items.

---

## 2. Technical Blueprint

### 2.1 The fence rule (one place, `AAPP::Doc`)
- **Opening marker:** a line of up to three spaces, then three or more backticks or three or more tildes; the rest of the line (an info string such as `markdown` or `text`) belongs to the opener.
- **Closing marker:** up to three spaces, then the opener's character, at least as many as the opener, then only spaces. Any other line, a shorter run or the other character included, is text inside the fence. So ```` ``` ```` inside ```` ```` ```` is text, and so is ```` ``` ```` inside `~~~`.
- **An unclosed fence** runs to the end of the document, as in CommonMark: the cut never reads its lines as headings.

### 2.2 The cut
- `AAPP::Doc` cuts a document into the head (the lines before the first `## ` outside a fence) and one block per `## ` heading outside a fence (the kind's `cut` keeps its own head block and custom block, as now).
- Inside every block, each fence is one item: `{ kind => 'fence', lines => [ <opener>, …, <closer> ] }`; `render_item` gives its lines unchanged, so a read and save is byte-identical.
- The fence functions become private to the cut (`_fence_open`, `_fence_closes`); `fenced` and `is_fence` leave the public interface.

### 2.3 The walks skip a fence item by its kind
- `AAPP::Doc::Plan`: `sub_blocks` (a level-3 heading is looked for in lines only; a fence item stays in the sub-block it sits in), `open_questions`, `_lines_check`, and the head cut.
- `AAPP::State::_view`: each section keeps its items; the readers that walk body lines (`_sub_lines`, `plan_has_required_test_files`, `plan_progress`) skip fence items; `plan_section` renders the whole section, fences included.
- `AAPP::Runner::Plan::Done::required_ticks`: walks the sub-block's items, skipping fences.
- The sub-section breakdown stays each kind's parser's job (`Doc::Plan::sub_blocks`, P-153's `Doc::Group` chapters).

### 🔄 Migration & Compatibility Strategy
- **Compatibility Mode**: `Clean Break` (Default)
- **Fallback Inventory**: `None (Clean Break)` — `fenced` and `is_fence` leave; no caller outside `AAPP::Doc` keeps a fence scan.

---

## 🔨 3. Implementation Steps & Execution Checklist

### 🧪 Required Tests (Failure & Boundary Assertions)
> Test assertions that must fail before implementation and pass upon completion. Format: `path::test_name -> asserts <condition>`
- [ ] `t/core/doc.t::test_fence_closes_only_on_its_own_marker` -> a four-backtick fence holding a three-backtick block, a tilde fence holding backticks and a backtick fence holding tildes each stay one fence
- [ ] `t/core/doc.t::test_heading_inside_inner_block_cuts_nothing` -> a `## ` and a `### ` line inside an inner block of a longer fence start no block and no sub-block
- [ ] `t/core/doc.t::test_unclosed_fence_runs_to_end` -> no heading after an unclosed opener is read
- [ ] `t/core/doc.t::test_fence_is_one_item_round_trip` -> each fence is one item of its block; read and save is byte-identical
- [ ] `t/core/doc_plan.t::test_sub_blocks_keep_fence_items` -> a fence item stays inside its sub-block; a heading in it opens none
- [ ] `t/core/doc_plan.t::test_open_questions_skip_fences` -> an unchecked question inside a fence is not listed

Altered: `t/core/doc.t::test_selectors_skip_fences` (the selectors see fence items). Checked unchanged: the other tests of `t/core/doc.t` and `t/core/doc_plan.t`; the full suite for `State`'s readers, `required_ticks` and every round trip.

### Phase 1: The fence rule and the cut
- [ ] Task 1.1: The fence rule (§2.1) and fence items in the cut (§2.2) in `lib/AAPP/Doc.pm`; `fenced` and `is_fence` private. Tests: the four `t/core/doc.t` tests, contract `lib/docs/core/doc.md`.

### Phase 2: The walks
- [ ] Task 2.1: `AAPP::Doc::Plan` walks skip fence items (§2.3). Tests: the two `t/core/doc_plan.t` tests, contract `lib/docs/core/doc_plan.md`.
- [ ] Task 2.2: `AAPP::State`'s view and readers, `required_ticks` in `lib/AAPP/Runner/Plan/Done.pm`; `AAPP::Doc::Group` (P-153) if it walks section lines. Suite green.

### Phase 3: Verification & Documentation
- [ ] Task 3.1: `ARCHITECTURE.md` and `.agents/CODEMAP.md`: `AAPP::Doc`'s fence items, no public fence function.
- [ ] Task 3.2: Full suite (`./aapp test strict quiet`); log every finding outside the Target Files as an issue (`aapp issue log`).

---

## 💥 4. Blast Radius & System Boundaries

### 📂 Target Files (Modifications & Additions)
- [ ] `lib/AAPP/Doc.pm` -> The fence rule; fence items in the cut; fence functions private.
- [ ] `lib/AAPP/Doc/Plan.pm` -> Its cut and walks skip fence items.
- [ ] `lib/AAPP/Doc/Group.pm` -> Its chapter walks skip fence items (P-153's module).
- [ ] `lib/AAPP/State.pm` -> The view keeps items; its readers skip fence items.
- [ ] `lib/AAPP/Runner/Plan/Done.pm` -> `required_ticks` skips fence items.
- [ ] `lib/docs/core/doc.md` -> The fence tests.
- [ ] `lib/docs/core/doc_plan.md` -> The walk tests.
- [ ] `t/core/doc.t` -> The fence rule and the cut.
- [ ] `t/core/doc_plan.t` -> The walks.
- [ ] `ARCHITECTURE.md` -> The document model's fence items.
- [ ] `.agents/CODEMAP.md` -> `AAPP::Doc`'s line.

### 🧪 Required Test Files
- [ ] `t/core/doc.t` -> The fence rule and the cut.
- [ ] `t/core/doc_plan.t` -> The walks.

### 🛑 Out of Bounds (Do Not Touch)
- [ ] `lib/AAPP/GroupDocs.pm` -> The base hashes of the Architecture & Codemap sections stay as they are.

---

## ❓ 5. Open Questions (Optional / Gate)
* [ ] **Caller scan (gate, before freeze):** after P-204 lands, list every fence scan on the development branch (`fenced`, `is_fence`, hand-written backtick checks) in `lib/` and `t/`; Target Files follow.

---

## 📦 6. Change Log & Refinement History
* **2026-11-25:** Drafted from #292: one fence rule (a fence ends only on its own closing marker, backticks or tildes), fences held as one item in the cut, every walk skipping them by kind; after P-204, before P-227.
