# 🗺️ Plan P-228: Fence Items In The Document
* **Created:** 2026-11-25 | **Last Refined:** 2026-12-18
* **Target Issue / Milestone:** #292
* **Plan ID:** P-228
* **Changelog:** Fixed: a fence in a plan document ends only on its own closing marker and is held as one item, so no reader scans for fences again
* **Commit Mode:** microcommits
* **Changelog Mode:** plan
* **Status:** ⚡ In Development
* **Base:** `266091ae` (develop)
* **Worktree:** .workspace/P228 (plan/P228-fence-items-in-the-document)
* **Commits:** `fd5768ad`, `a8348184`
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
`AAPP::Doc::fenced` flips between inside and outside on every line of three backticks or more (#292). An inner code block inside a longer fence (a group plan's ```` ```` ```` sections holding a ```` ``` ```` block) ends the outer fence, so its lines are read as body text: a line starting `## ` there cuts a section, and a `### ` there starts a sub-block. The lines inside a fence differ in every project, so the parse must never depend on them.

The document is also held as flat lines per section, so every walk scans its lines for fences again: nine calls outside `AAPP::Doc` (`Doc::Plan` 4, `Doc::Group` 1, `State` 3, `Runner/Plan/Done.pm` 1), and two modules read fences by hand with their own rule (`Hooks/PreCommit.pm`, `GroupDocs.pm`: four backticks only). `GroupDocs.pm` also reads and replaces sections of `ARCHITECTURE.md` and `.agents/CODEMAP.md` (`_section`, `_replace`) with the same flip on every line of three backticks.

**Goal:** the document is cut once, by one section cutter in `AAPP::Doc` that holds the fence rule. From an opening marker to its own closing marker, a fence is pure text: one item of its section. Readers walk the document's own lists and skip fence items; writers splice into the same lists. No module outside `AAPP::Doc` calls a fence function. Runs after group P-204 lands and before P-227, which then moves the header and line kinds over a document already cut into sections and fence items.

---

## 2. Technical Blueprint

### 2.1 The fence rule (one place, `AAPP::Doc`)
- **Opening marker:** a line of up to three spaces, then three or more backticks or three or more tildes; the rest of the line (an info string such as `markdown` or `text`) belongs to the opener.
- **Closing marker:** up to three spaces, then the opener's character, at least as many as the opener, then only spaces. Any other line, a shorter run or the other character included, is text inside the fence. So ```` ``` ```` inside ```` ```` ```` is text, and so is ```` ``` ```` inside `~~~`.
- **An unclosed fence** runs to the end of the document, as in CommonMark: the cut never reads its lines as headings.
- `$FENCE_CHAR` becomes `@FENCE_CHARS` (`` ` ``, `~`); `$FENCE_MIN` stays 3. `_fence_open` and `_fence_closes` are private to the cutter; `fenced` and `is_fence` leave.

### 2.2 The section cutter (`AAPP::Doc`)
- **One cutter for every type:** `$doc->cut_sections(\@raw, $stop)` traverses the list it is given and moves the lines from one part to another by reference (spliced off the raw list into the blocks, no copies): the head lines (up to the first `## ` outside a fence), then one block per `## ` heading outside a fence.
- **Fence items:** inside every block, each fence is one item, `{ kind => 'fence', lines => [ <opener>, …, <closer> ] }`. `AAPP::Doc::render_item` renders it (its lines unchanged), so a read and save is byte-identical; a type's `render_item` passes a fence item to it.
- **The stop line:** `$stop`, checked only outside fences, ends the cut: from it to the end is one block, uncut. The type's cut passes its custom marker, so `AAPP::Doc` never knows the custom block.
- **Section keys:** each block's key comes from `$self->section_key($heading)`. The default, in `AAPP::Doc`, is the heading's own name (glyph and number removed); `Doc::Plan` overrides it with `@HEADERS`, `Doc::Group` with `@SECTIONS` (method dispatch, no callback).
- **The type's cut** (`Doc::Plan::cut`, inherited by `Doc::Group`): `cut_sections` with `$CUSTOM_MARKER`, then `_cut_head` on block 0 and the custom block's order, as now.
- **Line numbers:** `line_number($order, $i)` counts the flattened lines of the blocks before `$order` and of the first `$i` items of block `$order` (a fence item or a sub-block stands for many lines), so `order_check` (`Doc::Plan`, `Doc::Group`) and `_lines_check` report true file lines.

### 2.3 Readers walk the document's own lists
- `section_list($key)` gives a section's own list by reference; a walk skips a fence item (a hash of kind `fence`) and descends a sub-block (an array). No new function.
- `section_lines($key)` (a flat copy, fences included) stays for readers that want the text as written (`State::plan_section`).
- `sub_blocks` looks for a level-3 heading in lines only; a fence item stays in the sub-block it sits in.
- The walks: `Doc::Plan::open_questions`, `_lines_check`, `sub_blocks`; `Doc::Group::_spec_lines`; `Runner/Plan/Done.pm::required_ticks`.
- The hand-written fence readers outside `AAPP::Doc` use the one fence reader: `Hooks/PreCommit.pm` (`_lock_group_fences` reads the Architecture & Codemap fence items; `_split_amendments` reads `### Amendments` by `sub_block`; its two reads, HEAD and the index, each through the reader) and `GroupDocs.pm` (in place of its own `$FENCE` check; nothing else changes there, its redesign is P-175's).
- `AAPP::State`: its view keeps each section's items (no flattening of fence items), and its readers that scan for fences today (`_sub_lines`, the Required Test Files reader, `plan_progress`) skip fence items. State stays a caller only: its plan readers leave in P-229.

### 2.4 Sections of any markdown file (`AAPP::Doc`)
- A group stamps and writes sections of `ARCHITECTURE.md` and `.agents/CODEMAP.md`, whose headings sit at any level (`##` to `####`). `AAPP::Doc` reads them on the same fence rule:
  - `heading_section(\@lines, $heading)`: the lines under that exact heading, outside fences, up to the next heading of the same or a higher level; undef when the heading is absent.
  - `heading_replace(\@lines, $heading, \@body)`: splices `@body` in place of the first such section (its heading line included, as `_replace` does today); 1, or 0 when the heading is absent.
- `GroupDocs.pm` calls them; its `_section` and `_replace` leave. Where those calls sit in GroupDocs is P-175's.

### 2.5 Writers work in the same lists
- A writer returns a list reference, which is spliced into the document's own list where it belongs (`AAPP::Doc::insert` / `append`); deleting a line takes its reference out of its list (`remove`). A writer passes the list's own index (a document's `{headers}`, a section's sub-block index), so positions stay true.
- Everything stays in memory in file order: body sections and their lines keep the order of the file. No duplicate list of the document exists anywhere; save writes the one structure.

### 🔄 Migration & Compatibility Strategy
- **Compatibility Mode**: `Clean Break` (Default)
- **Fallback Inventory**: `None (Clean Break)` — `fenced`, `is_fence` and `$FENCE_CHAR` leave; no caller outside `AAPP::Doc` keeps a fence scan.

---

## 🔨 3. Implementation Steps & Execution Checklist

### 🧪 Required Tests (Failure & Boundary Assertions)
> Test assertions that must fail before implementation and pass upon completion. Format: `path::test_name -> asserts <condition>`

Task 1.1
- [x] `t/core/doc.t::test_fence_closes_only_on_its_own_marker` -> a four-backtick fence holding a three-backtick block, a tilde fence holding backticks and a backtick fence holding tildes each stay one fence
- [x] `t/core/doc.t::test_heading_inside_inner_block_cuts_nothing` -> a `## ` and a `### ` line inside an inner block of a longer fence start no block and no sub-block
- [x] `t/core/doc.t::test_unclosed_fence_runs_to_end` -> no heading after an unclosed opener is read
- [x] `t/core/doc.t::test_fence_is_one_item_round_trip` -> each fence is one item of its block; read and save is byte-identical
- [x] `t/core/doc.t::test_cut_stops_at_stop_line` -> from the stop line (outside a fence) to the end is one block; a `## ` after it cuts nothing; a stop line inside a fence stops nothing
- [x] `t/core/doc.t::test_default_section_key` -> without a type's override, a block's key is the heading's own name
- [x] `t/core/doc.t::test_line_number_counts_items` -> a line after a fence item and inside a sub-block gets its file line number

Task 1.2
- [x] `t/core/doc.t::test_heading_section_any_level` -> a `###` and a `####` section end at the next heading of the same or a higher level; an absent heading gives undef
- [x] `t/core/doc.t::test_heading_section_skips_fences` -> a heading line inside a fence (a four-backtick fence holding a three-backtick block included) neither starts nor ends a section
- [x] `t/core/doc.t::test_heading_replace_in_place` -> the first section under the heading is replaced, the lines around it unchanged; an absent heading changes nothing and gives 0

Task 2.1
- [x] `t/core/doc_plan.t::test_sub_blocks_keep_fence_items` -> a fence item stays inside its sub-block; a heading in it opens none
- [x] `t/core/doc_plan.t::test_open_questions_skip_fences` -> an unchecked question inside a fence is not listed
- [x] `t/core/doc_group.t::test_nested_fences` -> a four-backtick fence holding a three-backtick block stays one fence in a group's Architecture & Codemap

Altered: `t/core/doc.t::test_selectors_skip_fences` (the selectors see fence items, not `fenced`). Checked unchanged: the other tests of `t/core/doc.t`, `t/core/doc_plan.t` and `t/core/doc_group.t`; `t/core/pre-commit.t::test_spec_delimiter_passes_fence_lock` and the other design-lock tests; `t/core/group_docs.t` (base hashes unchanged, stamping and writing through `heading_section` / `heading_replace`); `t/core/aapp_lib.t::test_fenced_example_not_parsed` and `test_extract_plan_section` (`plan_section` through `State`); the full suite for `State`'s readers, `required_ticks` and every round trip.

### Phase 1: The fence rule and the cutter
- [x] Task 1.1: The fence rule (§2.1), `cut_sections` with fence items, the stop line, the default `section_key` and `line_number` (§2.2) in `lib/AAPP/Doc.pm`; `Doc::Plan::cut` calls `cut_sections`. Tests: Required Tests, Task 1.1; contract `lib/docs/core/doc.md`.
- [x] Task 1.2: `heading_section` and `heading_replace` (§2.4) in `lib/AAPP/Doc.pm`; `lib/AAPP/GroupDocs.pm` calls them, its `_section` and `_replace` leave. Tests: Required Tests, Task 1.2; contract `lib/docs/core/doc.md`.

### Phase 2: The walks
- [x] Task 2.1: `Doc::Plan`'s and `Doc::Group`'s walks over `section_list`, skipping fence items (§2.3). Tests: Required Tests, Task 2.1; contracts `lib/docs/core/doc_plan.md`, `lib/docs/core/doc_group.md`.
- [x] Task 2.2: `AAPP::State`'s view keeps items and its readers skip fence items; `required_ticks` in `lib/AAPP/Runner/Plan/Done.pm`; the design lock in `lib/AAPP/Hooks/PreCommit.pm` and `lib/AAPP/GroupDocs.pm` on the one fence reader. Suite green.

### Phase 3: Verification & Documentation
- [x] Task 3.1: `ARCHITECTURE.md` and `.agents/CODEMAP.md`: `AAPP::Doc`'s cutter and fence items, no public fence function.
- [x] Task 3.2: Full suite (`./aapp test strict quiet`); log every finding outside the Target Files as an issue (`aapp issue log`).

---

## 💥 4. Blast Radius & System Boundaries

### 📂 Target Files (Modifications & Additions)
- [ ] `lib/AAPP/Doc.pm` -> The fence rule; `cut_sections`, fence items, the stop line, the default `section_key`, `line_number`, `heading_section`, `heading_replace`; fence functions private.
- [ ] `lib/AAPP/Doc/Plan.pm` -> Its cut calls `cut_sections`; its walks skip fence items.
- [ ] `lib/AAPP/Doc/Group.pm` -> `_spec_lines` skips fence items.
- [ ] `lib/AAPP/State.pm` -> The view keeps items; its readers skip fence items.
- [ ] `lib/AAPP/Runner/Plan/Done.pm` -> `required_ticks` skips fence items.
- [ ] `lib/AAPP/Hooks/PreCommit.pm` -> The design lock reads fence items and `### Amendments` through the reader.
- [ ] `lib/AAPP/GroupDocs.pm` -> The one fence reader in place of its own `$FENCE` check (Task 2.2); `heading_section` / `heading_replace` in place of `_section` / `_replace` (Task 1.2).
- [ ] `lib/docs/core/doc.md` -> The fence, cutter and markdown section tests.
- [ ] `lib/docs/core/doc_plan.md` -> The walk tests.
- [ ] `lib/docs/core/doc_group.md` -> The nested fence test.
- [ ] `t/core/doc.t` -> The fence rule and the cutter.
- [ ] `t/core/doc_plan.t` -> The walks.
- [ ] `t/core/doc_group.t` -> The nested fence.
- [ ] `ARCHITECTURE.md` -> The document model's cutter and fence items.
- [ ] `.agents/CODEMAP.md` -> `AAPP::Doc`'s line.

### 🧪 Required Test Files
- [ ] `t/core/doc.t` -> The fence rule and the cutter.
- [ ] `t/core/doc_plan.t` -> The walks.
- [ ] `t/core/doc_group.t` -> The nested fence.

### 🛑 Out of Bounds (Do Not Touch)
- [ ] `lib/AAPP/Ledger.pm` -> Ledger files have no `Doc` layer.

### Amendments
- **R1** 2026-12-18 · P-228 · `t/core/test_repo.t` · Its sub_lines helper reads a sub-block's raw items; a fence is now one item, so it renders items to lines. — committed
- **DEV-1** 2026-12-18 · `t/core/doc_plan.t` · test_level3_inside_their_section checks its sub-block's fence item opener; the plan listed it as unchanged.

---

## ❓ 5. Open Questions (Optional / Gate)
* [x] **Caller scan (gate, before freeze):** done on develop after P-234. `fenced` callers are the nine of §1; hand-written checks in `Hooks/PreCommit.pm` and `GroupDocs.pm` (`$FENCE`, and `_section` / `_replace`, now §2.4); `line_number` callers are `order_check` (`Doc::Plan`, `Doc::Group`) and `_lines_check`, none in `t/`; `t/core/doc.t`'s `fenced` use is in `test_selectors_skip_fences` (Altered). Target Files as listed.

---

## 📦 6. Change Log & Refinement History
* **2026-12-18:** Plan frozen and activated into ⚡ In Development via freeze-start.
* **2026-12-18:** Refined after the caller scan: `AAPP::Doc` gains `heading_section` / `heading_replace` for any markdown file, in place of `GroupDocs.pm`'s `_section` / `_replace` (Task 1.2); the gate is closed.
* **2026-11-26:** Refined: the pre-commit design lock and `GroupDocs.pm` on the one fence reader; one by-reference section cutter in `AAPP::Doc` with a stop line and the default section key; readers walk `section_list`; writers splice into the same lists; `line_number` counts items.
* **2026-11-25:** Drafted from #292: one fence rule (a fence ends only on its own closing marker, backticks or tildes), fences held as one item in the cut, every walk skipping them by kind; after P-204, before P-227.
