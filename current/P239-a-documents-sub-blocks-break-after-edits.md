# 🗺️ Plan P-239: A Documents Sub Blocks Break After Edits
* **Created:** 2026-12-25
* **Last Refined:** 2026-12-25
* **Target Issue:** #326
* **Plan ID:** P-239
* **Changelog:** Fixed: the document body has its own module, AAPP::Doc::Body, driven by each type's section table; an edited document, and a copy of it, read the same as its saved text read fresh
* **Commit Mode:** microcommits
* **Changelog Mode:** plan
* **Status:** ⚡ In Development
* **Base:** `e1e6ce34` (develop)
* **Worktree:** .workspace/P239 (plan/P239-a-documents-sub-blocks-break-after-edits)
* **Commits:** `9b825bc8`, `77295a3a`, `b509ef08`, `6ec3db3e`, `9ba88fce`, `add35356`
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
A document has two parts: the head (the title, the doc header, the protocol block) and the body (sections, cut by their titles into blocks and sub-blocks). The design settled for P-227 kept them apart: the header in its module, each type's body in its own. P-227's module table instead gave `AAPP::Doc::Head` "sections by name", so the body's section and sub-block code sits in the header module (964 lines), and `Doc::Plan` and `Doc::Group` each carry their own copy of the table-driven body logic (`section_key`, the section-order check) and head checks (title, protocol marker, Landing).

Two defects sit in the body code. P-228 §2.3 set the rules for a section's list: "a walk skips a fence item (a hash of kind `fence`) and descends a sub-block (an array)", and "a writer passes the list's own index (a document's `{headers}`, a section's sub-block index)". The code breaks both:
- `sub_blocks` nests a section's `###` parts into sub-lists on first use and keeps their index in `$self->{subs}{$list}`, keyed by the list's memory address. A deep copy gets new addresses: the index is lost, and the next `sub_blocks` treats the existing sub-lists as plain items, so `sub_block`, `sub_append` and `add_sub` find no sub-block.
- Four readers filter `grep { !ref }` and so skip a nested sub-block (a fifth, `open_questions`, descends one level inline). After `add_sub`, `AAPP::Amend::requests` gives 0 lines in memory and 262 on the saved text read fresh.

Every read parsed the file again, which hid both. P-238 (Document Cache) keeps a saved document as written and hands out copies, so both now break commands (`verb/amend`, `verb/group`).

**Goal:** the head and the body apart, each logic written once:
- `AAPP::Doc::Head` owns every head fact and check;
- `AAPP::Doc::Body` owns everything a section table drives, the sub-blocks and the one walk;
- `Doc::Plan` and `Doc::Group` declare their section table and keep only the lines only they have;
- an edited document, and a copy of it, read the same as its text read fresh.

---

## 2. Technical Blueprint

### 2.1 Modules
| Module | Parent | Owns |
| :--- | :--- | :--- |
| `AAPP::Doc` | — | The file: read, lines, the forms, headings, the fence rule and the cutter (`cut_sections`, by titles), save, move |
| `AAPP::Doc::Head` | `AAPP::Doc` | The head: the types and the reader by type, the doc header and every header fact, the protocol block, the custom section, the head check |
| `AAPP::Doc::Body` (`NEW`) | `AAPP::Doc::Head` | The body: everything a type's section table drives, sections by name, sub-blocks, the one walk, line edits, checkbox lines, the one block order check |
| `AAPP::Doc::Plan` | `AAPP::Doc::Body` | The plan body (also miniplan, amendment): `@HEADERS`, its structured lines (findings, fixes, required tests, TDD correspondence, task counts) and their check |
| `AAPP::Doc::Group` | `AAPP::Doc::Body` | The group body: `@SECTIONS`, chapters, members, the Architecture & Codemap entries, the spec, `group_doc` |

A type calls what it shares as a method on the document; nothing is copied between the type modules.

### 2.2 The body moves out of the head
Moved from `Doc::Head` to `Doc::Body`, names unchanged: `section`, `sections`, `section_of_line`, `section_lines`, `section_list`, `sub_lines`, `remove_section`, `sub_blocks`, `sub_block`, `sub_append`, `add_sub`, `add_section_before`, `replace_line`, `remove_line`, `_line_at`, `open_questions`, `change_log_add`, `_change_log_line`.

A document of no type stays a `Doc::Head`: a head and no body parser.

### 2.3 Body driven by the section table
- Each type declares its table, `section_table()`: rows of `[ number (undef: none), name, heading, optional ]` (`Doc::Plan`'s `@HEADERS`, `Doc::Group`'s `@SECTIONS`), and `checked_types()`: the types its order check applies to (`Doc::Plan`: `plan` and a document of no type read as a plan; `Doc::Group`: `group`).
- Written once in `Doc::Body`, over the table, replacing the copies in `Doc::Plan` and `Doc::Group`:
  - `section_key($line)`: a default section's name when the heading's name is it or starts with it, else the heading's own name;
  - `default_heading($key)`: a class method (`AAPP::Doc::Plan->default_heading('Blast Radius')`);
  - `add_section($key)`: placed by its row's place in the table;
  - `section_text($key)` (from `Doc::Plan`, now a method);
  - the section-order check: each default section once, in table order, its number as the table says (none where the table has none), a type's own sections without a number, every mandatory section present. One wording, naming the type.

### 2.4 Head facts and the head check
- Moved from `Doc::Group` to `Doc::Head`: `header_members`, `landing`, `landing_branch`, `@LANDINGS`.
- `Doc::Head::head_check()`: the title opens the document; a plan's protocol block opens with its start marker; a group's Landing value is one of `@LANDINGS`. Taken from `Doc::Plan::order_check` and `Doc::Group::order_check`.

### 2.5 One block order check
- `Doc::Body::order_check()`: nothing for a type outside `checked_types()`; else `head_check`, the section-order check (§2.3), and the type's `lines_check()` (`Doc::Plan`: Target Files entries, findings, fix tasks; `Doc::Group`: none).
- `Doc::Plan::order_check` and `Doc::Group::order_check` go.

### 2.6 The sub-block index comes from the list
- `sub_blocks($key)` keeps no memo. It builds the index from the section's list each call: an item that is an array whose first line is a level-3 heading is an existing sub-block and is indexed as it stands; a section whose `###` headings are still lines is nested first, as now.
- `$self->{subs}` goes, and with it the `delete` in `remove_section`.
- Writers keep passing the index they were given (`add_sub`, `Runner/Plan/Tdd.pm::inject`); the next call reads the same positions from the list.

### 2.7 One walk and one checkbox parser
- `Doc::Body::body_lines($list)`: the lines of a list in order, descending sub-blocks (arrays), skipping items (fence items and the other hashes); lines as they stand.
  - Its callers: `sub_lines`, `open_questions`, `Doc::Targets::has_required_test_files`, `Doc::Plan::task_counts`, the `AAPP::Amend` claims.
  - Readers by position (`Doc::Group` member slots and Architecture & Codemap entries, `Hooks/PreCommit.pm::_split_amendments`) keep their walks: they read sections `sub_blocks` never nests.
- `Doc::Body::checkbox_parse($line)`: a `- [ ]` / `* [ ]` line (`x` or `X` ticked): `{ ticked, text }`, or undef.
  - Its callers: `open_questions`, `Doc::Plan::task_counts`, `Doc::Plan::required_tests`, `Runner/Plan/Done.pm::required_ticks`.

### 2.8 Callers that name a function
Function-style calls of moved subs become method calls: `AAPP::Doc::Plan::section_text($doc, …)` → `$doc->section_text(…)` (`Review.pm`, `Runner/Plan/Freeze.pm`); `AAPP::Doc::Plan::default_heading(…)` → `AAPP::Doc::Plan->default_heading(…)` (`Tests.pm`); `@AAPP::Doc::Group::LANDINGS` → `@AAPP::Doc::Head::LANDINGS` (`Runner/Group/Landing.pm`); tests likewise.

### 🔄 Migration & Compatibility Strategy
- **Compatibility Mode**: `Clean Break`
- **Fallback Inventory**: `None (Clean Break)`

---

## 🔨 3. Implementation Steps & Execution Checklist

### 🧪 Required Tests (Failure & Boundary Assertions)
- [x] `t/core/doc_body.t::test_sub_blocks_survive_a_copy` -> after `sub_blocks` and `add_sub`, a deep copy finds the same sub-blocks by name, and `sub_append` into one of them succeeds.
- [x] `t/core/doc_body.t::test_sub_blocks_index_from_the_list` -> calling `sub_blocks` twice gives the same index; a section already nested is not nested again.
- [x] `t/core/doc_body.t::test_nested_section_reads_as_parsed` -> after `add_sub` and `sub_append` on a group plan, `sub_lines`, `open_questions`, `AAPP::Amend::requests`, `Doc::Plan::task_counts` and `Doc::Targets::has_required_test_files` give what they give on `text()` read fresh.
- [x] `t/core/doc_body.t::test_body_lines_walk` -> `body_lines` descends sub-blocks and skips fence items.
- [x] `t/core/doc_body.t::test_checkbox_parse` -> `- [ ]`, `- [x]`, `- [X]` and `* [ ]` lines parse; other lines give undef.
- [x] `t/core/doc_body.t::test_section_table_drives_both_types` -> `section_key`, `default_heading` and `add_section` answer from each type's own table, for a plan and a group.
- [x] `t/core/doc_head.t::test_head_owns_no_body` -> `AAPP::Doc::Head` defines none of the moved subs; `AAPP::Doc::Plan` and `AAPP::Doc::Group` are `AAPP::Doc::Body`s and define no `section_key` or `order_check` of their own.
- [x] `t/core/doc_head.t::test_head_check` -> a missing title, a plan's protocol block without its start marker, and a group's unknown Landing value are each named.
- Moved beside their module: `test_headings_by_name`, `test_level3_inside_their_section`, `test_sections_added_and_removed_keep_sub_blocks` (from `t/core/doc_head.t`); `test_sub_blocks_keep_fence_items`, `test_open_questions_skip_fences`, `test_missing_section_placed_by_headers` (from `t/core/doc_plan.t`); to `t/core/doc_body.t`. `test_order_check_rules` (`t/core/doc_plan.t`) and the group order tests (`t/core/doc_group.t`) stay, with the one wording.

### Phase 1: The body module
- [x] Task 1.1: `AAPP::Doc::Body` with the subs of §2.2 moved from `Doc::Head`; `Doc::Plan` and `Doc::Group` take it as parent; the moved tests go to `t/core/doc_body.t`; contracts `doc_body.md` (new), `doc_head.md`, `doc_plan.md`, `doc_group.md`.
- [x] Task 1.2: The table-driven body (§2.3): `section_table`, `checked_types`, and the one `section_key`, `default_heading`, `add_section`, `section_text`, section-order check; the copies in `Doc::Plan` and `Doc::Group` go; function-style callers (§2.8).
- [x] Task 1.3: Head facts and `head_check` (§2.4); one `order_check` (§2.5); `@LANDINGS` callers (§2.8).

### Phase 2: The fixes
- [x] Task 2.1: `sub_blocks` builds its index from the list; `{subs}` and its `delete` go (§2.6).
- [x] Task 2.2: `body_lines` and `checkbox_parse`, and their callers (§2.7).

### Phase 3: Verification & Documentation
- [x] Task 3.1: Full suite.
- [x] Task 3.2: `ARCHITECTURE.md` (the document modules paragraph) and `.agents/CODEMAP.md` (a `Doc/Body.pm` entry; `Doc/Head.pm`, `Doc/Plan.pm`, `Doc/Group.pm` entries).
- [x] Task 3.3: Log every finding outside the Target Files as an issue (`aapp issue log`).

---

## 💥 4. Blast Radius & System Boundaries

### 📂 Target Files (Modifications & Additions)
> **Rule for Execution Agent:** You are strictly forbidden from modifying any files outside of this explicit list without prior human approval.
>
> **Authoring rule:** the **first** `backticked path` on a line is the target. Everything after it is prose — the pre-commit hook ignores it, so naming another file in a description does *not* grant access to it. To add a second file, give it its own line. (`NEW FILE` and similar markers are skipped, so the path after them is used.)
- [ ] `NEW FILE` -> `lib/AAPP/Doc/Body.pm` -> the body: table-driven sections, sub-blocks, `body_lines`, `checkbox_parse`, `order_check`.
- [ ] `NEW FILE` -> `t/core/doc_body.t` -> the body's tests, moved and new.
- [ ] `NEW FILE` -> `lib/docs/core/doc_body.md` -> its contract.
- [ ] `lib/AAPP/Doc/Head.pm` -> the body leaves; head facts and `head_check` arrive.
- [ ] `lib/AAPP/Doc/Plan.pm` -> parent `AAPP::Doc::Body`; `section_table`, `checked_types`, `lines_check`; its copies leave; `task_counts` and `required_tests` on `body_lines` and `checkbox_parse`.
- [ ] `lib/AAPP/Doc/Group.pm` -> parent `AAPP::Doc::Body`; `section_table`, `checked_types`; its copies and head facts leave.
- [ ] `lib/AAPP/Doc/Targets.pm` -> `has_required_test_files` walks with `body_lines`.
- [ ] `lib/AAPP/Amend.pm` -> the claims walk with `body_lines`.
- [ ] `lib/AAPP/Review.pm` -> `section_text` as a method; its comment names `AAPP::Doc::Body::replace_line`.
- [ ] `lib/AAPP/Runner/Plan/Freeze.pm` -> `section_text` as a method.
- [ ] `lib/AAPP/Runner/Plan/Done.pm` -> `required_ticks` reads with `checkbox_parse`.
- [ ] `lib/AAPP/Runner/Group/Landing.pm` -> `@AAPP::Doc::Head::LANDINGS`.
- [ ] `lib/AAPP/Tests.pm` -> `AAPP::Doc::Plan->default_heading`.
- [ ] `t/core/doc_head.t` -> moved tests leave; `test_head_owns_no_body`, `test_head_check`.
- [ ] `t/core/doc_plan.t` -> moved tests leave; method calls; the one wording.
- [ ] `t/core/doc_group.t` -> method calls; the one wording.
- [ ] `t/verb/review.t` -> `AAPP::Doc::Plan->default_heading`.
- [ ] `t/core/install.t` -> `AAPP::Doc::Plan->default_heading`.
- [ ] `lib/docs/core/doc_head.md` -> the head only.
- [ ] `lib/docs/core/doc_plan.md` -> parent; what stays; moved tests.
- [ ] `lib/docs/core/doc_group.md` -> parent; what stays.
- [ ] `ARCHITECTURE.md` -> the document modules.

### 🛑 Out of Bounds (Do Not Touch)
- [ ] `lib/AAPP/Doc.pm` -> P-238 changes it in development; nothing here needs it.
- [ ] `lib/AAPP/Cache.pm` -> P-238's.

### Amendments
- **DEV-1** 2026-12-25 · `lib/AAPP/Doc/Head.pm` · A title of no type reads into AAPP::Doc::Body, not Doc::Head: untyped and empty documents get section calls

---

## ❓ 5. Open Questions (Optional / Gate)
* [x] **Question 1:** One walk (`body_lines`) or each reader descending sub-blocks itself? One walk: five readers repeat it and four got it wrong the same way.
* [x] **Question 2:** Where does the body code go? `AAPP::Doc::Body`, between `Doc::Head` and the type modules: the head and the body apart, as settled for P-227.
* [x] **Question 3:** What do the type modules keep? Their section table and the lines only they have; everything a table drives is `Doc::Body`'s, every head fact and check `Doc::Head`'s.

---

## 📦 6. Change Log & Refinement History
* **2026-12-25:** Plan frozen and activated into ⚡ In Development via freeze-start.
* **2026-12-25:** Drafted from #326 (hotfix of P-238): the body moves to `AAPP::Doc::Body`, driven by each type's section table; head facts and checks to `Doc::Head`; one order check; the sub-block index from the list; one walk and one checkbox parser.
