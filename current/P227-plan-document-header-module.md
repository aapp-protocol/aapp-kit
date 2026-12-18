# 🗺️ Plan P-227: Plan Document Header Module
* **Created:** 2026-11-25 | **Last Refined:** 2026-12-18
* **Target Issue / Milestone:** none
* **Plan ID:** P-227
* **Changelog:** Changed: plan documents are read by one reader that takes the type from the title; the doc header is owned by Doc::Head with one getter and one setter; Blast Radius and ledger lines get shared modules; each type has its body module
* **Commit Mode:** microcommits
* **Changelog Mode:** plan
* **Status:** ⚡ In Development
* **Base:** `080c1150` (develop)
* **Worktree:** .workspace/P227 (plan/P227-plan-document-header-module)
* **Commits:** `a59a5043`, `865be7ba`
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
A plan document is read today as one kind, `AAPP::Doc::Plan`, whatever its title: a group plan read by `AAPP::State` gets the plan's section keys. The header has no owner: `%FIELDS`, the shared-line code (`partner`, `joined`, `_dirty`) and the slot search live in `Doc::Plan`, five modules build header lines as text (`field_render`, 14 calls), and others reach into the header block. About 23 of `Doc::Plan`'s functions are header or generic work, so reading a group loads the whole plan body.

**Goal:** one reader; line 1 gives the document's **type** and the module that reads it. The **doc header** is owned by `AAPP::Doc::Head`: one declared list, one getter, one setter, one function that puts its lines in a list; `save` only writes. The Blast Radius lines and the ledger lines are shared modules; each type's body is its module. Runs after group P-204 lands and after P-228 (the document is already cut into sections and fence items).

---

## 2. Technical Blueprint

### 2.1 Words
- A document has a **type**, read from its title, and is read by a **module**: never "class" or "kind" for a document. "kind" stays only for an item inside a block (header, protocol, fence).
- Four types, each with its own job and doc header: **plan**, **group**, **miniplan** (an issue fix, `# 🩹 Issue Fix #<n>`), **amendment** (`# 🧩 Amendment <label>: <summary>`, written by `aapp plan amend` for a land-now amendment; it cuts its own branch and worktree). The Amendments Ledger is a section of a plan or group body, not a document.
- The lines under the title are the **doc header**.

### 2.2 Modules
| Module | Parent | Owns |
| :--- | :--- | :--- |
| `AAPP::Doc` | — | Read, lines, the forms (`insert`, `append`, `remove`, `replace`, and `content_end` from `Doc::Plan::_content_end`), headings, the cutter (P-228), save, move, the hash record; the title: `title`, `set_title($text)`, `title_name`; `type_module($first_line)` (default: the module called) |
| `AAPP::Doc::Head` (`NEW`) | `AAPP::Doc` | The types (`@TYPES`, `type_of_title`, `type`, `type_module`), the doc header (§2.4), the protocol block, the custom section, sections by name |
| `AAPP::Doc::Targets` (`NEW`) | functions | Target Files and Out of Bounds lines: `target_path`, `target_parse`, `target_render`, `owner_target_parse`, `$TARGETS_HEADING`, `$OOB_HEADING`, `@TARGET_MARKERS` |
| `AAPP::Doc::Ledger` (`NEW`) | functions | Amendment lines: `request_parse`, `request_render`, `%LEDGER_SERIES`, `ledger_number`, `decision_parse`, `decision_render`, `deviation_parse`, `deviation_render`, `owner_record_parse`, and any line kind P-204's members add (P-208's correction lines) |
| `AAPP::Doc::Plan` | `AAPP::Doc::Head` | The plan body, read also for miniplan and amendment: `@HEADERS`, `section_key`, `default_heading`, `add_section`, `order_check`, `_lines_check`, `finding_*`, `fix_*`, `@FINDING_STATES` |
| `AAPP::Doc::Group` | `AAPP::Doc::Head` | The group body (P-153); adjusted to this design at implementation (§2.7) |

Constants stay package constants, read straight from their owning module; callers change only their package prefix.

### 2.3 The reader
In the order of the file:
1. `AAPP::Doc::doc_read` / `from_text` read the file and cut it into lines; line 1 is the title. `$class->type_module($first_line)` gives the module: `Doc::Head` maps the title by `@TYPES` to `Doc::Plan` (plan, miniplan, amendment) or `Doc::Group`, else `Doc::Head`; the type is set there. The document is then blessed and cut. Every reader calls `AAPP::Doc::Head->plan_read` / `from_text` (`read` is a Perl built-in).
2. The next lines, while they start with `* **` (by `index` / `substr`), are the doc-header lines, handed to the doc-header parser (§2.4).
3. The next line must be the protocol marker, a line starting `<!-- AAPP-PROTOCOL`: the plan's START/END pair, or the version line `<!-- AAPP-PROTOCOL v<version> -->` of group, miniplan and amendment. A document without it is malformed, outside the standard: the read fails with an `[ ERROR ]` line, as for malformed UTF-8. Any line between the last `* **` line and the marker goes to the custom section; empty lines there are dropped.
4. After the marker is the body: the type's cut calls P-228's `cut_sections` (stop line: the custom marker) and its `section_key` names the sections from the type's own list.

### 2.4 The doc header
- **The definition**, hardcoded in `Doc::Head`: `@DOC_HEADER`, one ordered list for all four types. Each item is `{ name, value, plan => { set, part }, group => { set, part }, issue => { set, part }, amend => { set, part } }`: `part` 1 = the item belongs to the type, `set` 1 = mandatory, 0 = optional. `value` is undef in the list and while reading until the document gives it one.

| # | name | plan | group | issue | amend |
| :--- | :--- | :--- | :--- | :--- | :--- |
| 1 | Created | M | M | – | – |
| 2 | Last Refined | M | M | – | – |
| 3 | Target Issue | M | – | M | – |
| 4 | Milestone | O | O | – | – |
| 5 | Plan ID | M | M | M | M |
| 6 | Amendment | – | – | – | M |
| 7 | Changelog | M | M | M | – |
| 8 | Commit Mode | M | M | – | – |
| 9 | Changelog Mode | M | M | – | – |
| 10 | Status | M | M | M | M |
| 11 | Aborted | O | O | – | – |
| 12 | Abort Reason | O | O | – | – |
| 13 | Emergency Hotfixes | O | O | – | – |
| 14 | Blocked On | O | O | – | – |
| 15 | Also Closes | O | O | – | – |
| 16 | Base | M | M | O | O |
| 17 | Worktree | O | O | O | O |
| 18 | Group | O | – | O | – |
| 19 | Feature Branch | – | O | – | – |
| 20 | Landing | – | M | – | – |
| 21 | Members | – | M | – | – |
| 22 | Commits | M | M | M | M |

(M: `set` 1, `part` 1; O: `set` 0, `part` 1; –: `part` 0.)
- **Ownership:** the list and each document's header values (`{doc_header}`, name to value) stay inside `Doc::Head`; no other module imports, reads or writes them.
- **The public interface, nothing else:** the getter `header($name)` gives a value; `header()` without a name gives the names present in the declared order, never file order. The setter `set_header($name, $value)` only sets a value.
- **Reading:** each doc-header line is read once; a known item's value goes into `{doc_header}`; every unknown line (a name not part of the type, or no doc-header line) goes into a list that is put at the beginning of the custom section (unshift, after its heading, in the order found; the section is made when missing), at read time.
- **Writing:** `doc_header_lines` puts the doc header's lines in a list for save: each item part of the type, in declared order; `set` 1 is always written, an undef value as an empty string (`* **<name>:**`); `set` 0 only with a value; then the protocol item's lines. `lines()` is the title, then `doc_header_lines`, then the body blocks. `save` only writes that list: no text is computed from hashes at save, and `Doc::Plan::save` (`_move_custom_fields`) goes.
- **One line per item:** `Created | Last Refined` and `Aborted | Reason` become two lines each; `Reason` is renamed `Abort Reason`; the shared-line code goes. `Target Issue / Milestone` becomes two items, Target Issue and Milestone (Milestone not used yet).
- **Values from config** (Status, Commit Mode, Changelog Mode): the code creating a document reads config and calls `set_header`; `Doc::Head` never reads config.
- **Value forms** stay with the header: `blocked_on_*`, `commits_*`, `base_*`, `_sha_entry`. The line parser and renderer are private; the Change Log line (`* **<date>:** <text>`) gets its own private renderer in `change_log_add`.

### 2.5 Writers and readers outside `Doc::Head`
- **No outside header text:** `Issue.pm` (the miniplan head, Blocked On, Status), `MiniPlan.pm`, `Runner/Amend.pm`, `Config.pm` (the Status line built to match a status), `Tests.pm`, `Runner/Plan/Abort.pm` stop building or setting header text by hand; values go in through `set_header`, out through `header`.
- **Templates:** `templates/documents/miniplan-template.md` and `amendment-template.md` (`NEW`: title, doc header in declared order, the version line, the note line, the Blast Radius section with Target Files and Out of Bounds); `AAPP::MiniPlan::write_file` (the one writer of both) reads them and fills them with `set_title` / `set_header`. `plan-template.md` and `group-template.md` follow the one-line-per-item rule; the group template stops writing `Feature Branch: none` (the line comes when the branch is cut). The kit release hook bumps the two new version lines as it does the group template's.
- **The title:** `title()` / `set_title()` in `AAPP::Doc`: `Runner/Plan/Rename.pm`, `Doc::Group::chapter('header')` and two tests stop touching block 0.
- **Type values:** `kind()` -> `type()`, `{kind}` -> `{type}`, `@KINDS` -> `@TYPES`, `kind_of_title` -> `type_of_title`; the type value `fix` -> `miniplan` (the header list key, `Runner/Plan/Start.pm`, the pre-done payload's `type` in `AAPP::Plan`).
- **`AAPP::MiniPlan`'s names** follow the same words: its `%KINDS` (issue, amendment) -> `%TYPES`, a mini plan's `{kind}` -> `{type}`, the `$kind` parameters -> `$type`; its readers (`State.pm`, `Issue.pm`, `Runner/Commit/Amend.pm`, `Runner/Commit/Request.pm`, `Runner/Plan/Abort.pm`, `t/core/miniplan.t`) read `{type}`.
- **Output fields, a clean break:** the field naming a document's type is `type` in every output: the status JSON's plan items (`Runner/Status.pm`, its own `{kind}` reads included), the `draft` JSON (`Runner/Plan/Draft.pm`), and the `freeze`, `start`, `done` and `abort` events (`Runner/Plan/Freeze.pm`, `AAPP::Plan`'s freeze event, `Runner/Plan/Start.pm`, `Runner/Plan/Done.pm`, `Runner/Plan/Abort.pm`). Fields that name something else keep `kind`: a refine's edit (`post-refine`), the next action, a group check's findings, a note's pending entry.
- **`AAPP::State`** changes only as a caller (the reader, prefixes, `header()`, `type()`); its per-process copy and its plan readers leave in P-229.

### 2.6 Removed
- The PROPOSED/LOCKED note: the Status doc-header line locks a plan for edits, so the note only repeats it. `Doc::Plan::lock_marked`, `AAPP::Plan::lock_marked` and its three calls (`Runner/Plan/Freeze.pm`, `Runner/Plan/Start.pm`, `AAPP::Plan`'s worktree start); the "Mark it **PROPOSED**" sentence in `templates/skills/aapp-digest/SKILL.md`; "locks `PROPOSED` marker" in `lib/docs/verbs/plan.md`.

### 2.7 `AAPP::Doc::Group`
Adjusted at implementation, as the design above says: parent `Doc::Head`; its `section_key` overrides `AAPP::Doc`'s default; `chapter('header')` reads through `header()` / `title()`; `content_end` from `AAPP::Doc`; `decision_parse` from `Doc::Ledger`. The caller scan before freeze lists its subs as they are then.

### 2.8 Out of scope
- `AAPP::State`'s plan readers: P-229.
- The doc-header updater is the first plan of the `aapp-adm` companion, an administrative tool outside the kit. Over every plan document of the repository (`current/`, `done/`, `aborted/`, `release/*/plans/`) it brings the doc header to this standard: splits `Created | Last Refined`, `Aborted | Reason` and `Target Issue / Milestone` into one line per item (`Reason` -> `Abort Reason`), puts the lines in the declared order (§2.4), and adds missing protocol markers and mandatory doc-header lines. It reuses this plan's `AAPP::Doc::Head`, so it is built once this plan's reader exists, and it runs right after this plan lands, before any other plan work: until the landing, the installed kit (its `done` included) still reads with today's code.
- `AAPP::Ledger` (P-167, ledger files) is unrelated: no `Doc` layer.

### 🔄 Migration & Compatibility Strategy
- **Compatibility Mode**: `Clean Break` (Default)
- **Fallback Inventory**: `None (Clean Break)` — no forwarding subs, package aliases or old names (`kind`, `fix`, `field*`, `Target Issue / Milestone`, `Reason`, shared lines); every caller names the new module and the new names. Existing documents are brought to the standard by the `aapp-adm` updater (§2.8), never by the kit.

---

## 🔨 3. Implementation Steps & Execution Checklist

### 🧪 Required Tests (Failure & Boundary Assertions)
> Test assertions that must fail before implementation and pass upon completion. Format: `path::test_name -> asserts <condition>`

Task 1.1
- [ ] `t/core/miniplan.t::test_writer_writes_protocol_line` -> a miniplan and an amendment written by `write_file` carry `<!-- AAPP-PROTOCOL v<version> -->` after their doc header

Task 2.1
- [ ] `t/core/doc_head.t::test_reader_blesses_by_type` -> a plan, miniplan and amendment read as `AAPP::Doc::Plan`, a group as `AAPP::Doc::Group`, an unknown title as `AAPP::Doc::Head`
- [ ] `t/core/doc_head.t::test_group_read_loads_no_plan_body` -> after reading a group in a fresh process, `AAPP/Doc/Plan.pm` is not in `%INC`
- [ ] `t/core/doc_head.t::test_missing_marker_is_malformed` -> a document without a protocol marker after its doc header is refused with an `[ ERROR ]` line
- [ ] `t/core/doc_head.t::test_stray_lines_go_to_custom` -> unknown doc-header lines and lines before the marker go first into the custom section, in order; empty lines there are dropped

Task 2.2
- [ ] `t/core/doc_head.t::test_header_getter_and_setter` -> `header($name)` gives a value, `header()` the names present in declared order, `set_header` sets a value
- [ ] `t/core/doc_head.t::test_doc_header_lines_write_rule` -> a mandatory item without a value is written empty, an optional one is left out, one line per item, in declared order
- [ ] `t/core/doc_head.t::test_save_writes_only` -> a standard plan, group, miniplan and amendment save byte-identical after a read

Task 2.3
- [ ] `t/core/doc.t::test_title_getter_and_setter` -> `title()` gives line 1's text, `set_title` rewrites it

Task 3.1
- [ ] `t/core/doc_targets.t::test_target_lines_round_trip` -> through `AAPP::Doc::Targets`, Target Files and Out of Bounds lines parse and render back unchanged, and an owner's landed target line parses

Task 3.2
- [ ] `t/core/doc_ledger.t::test_amendment_lines_round_trip` -> through `AAPP::Doc::Ledger`, request, decision, deviation and correction lines parse and render back unchanged, and an owner record line parses

Moved with their functions, names unchanged: from `t/core/doc_plan.t` to `t/core/doc_head.t`: `test_headings_by_name`, `test_level3_inside_their_section`, `test_sections_added_and_removed_keep_sub_blocks`, `test_custom_block`, `test_protocol_fill_replaces_exactly`, `test_protocol_fill_writes_version_line`, `test_protocol_fill_is_idempotent`, `test_protocol_refuses_missing_duplicate_or_misordered_markers`, `test_protocol_empty_keeps_markers`; to `t/core/doc_ledger.t`: `test_ledger_number_forms`, `test_request_line_has_no_owner_part` and P-208's correction tests. Altered: `test_head_block_fields` and `test_kind_from_the_title` (to `t/core/doc_head.t`, one line per item, the type); `test_line_kinds_round_trip` is cut into one per module (`doc_head.t` header values, `doc_targets.t` Target Files lines, `doc_ledger.t` amendment lines, `doc_plan.t` findings and fixes); the output field `type` in `t/core/output_json.t::test_group_nests_members` and `test_json_group_landing`, `t/verb/plan/start.t::test_plan_start_switches_group`, `t/verb/plan/done.t::test_plan_done_switches_group`, `t/verb/group.t::test_short_done_resolves_group`. Checked unchanged: the other tests of `t/core/doc_plan.t` and `t/core/doc_group.t`, `t/core/doc.t`, and every test file whose change is a package prefix or a renamed header item (the full suite).

### Phase 1: The marker and the templates
- [ ] Task 1.1: `AAPP::MiniPlan::write_file` writes the version line after the doc header; `templates/documents/miniplan-template.md` and `amendment-template.md`; `plan-template.md` and `group-template.md` one line per item. Tests: Required Tests, Task 1.1; contract `lib/docs/core/miniplan.md`.
### Phase 2: `AAPP::Doc::Head`
- [ ] Task 2.1: The reader and the types (§2.3) in `lib/AAPP/Doc/Head.pm` and `lib/AAPP/Doc.pm`; `Doc::Plan` and `Doc::Group` take `Doc::Head` as parent; every reader call to `AAPP::Doc::Head`. Tests: Required Tests, Task 2.1; contract `lib/docs/core/doc_head.md`.
- [ ] Task 2.2: The doc header (§2.4): `@DOC_HEADER`, `header`, `set_header`, `doc_header_lines`; the protocol block, the custom section and sections by name moved from `Doc::Plan`; `kind` and field names to `type` and `header` (§2.5) in every caller. Tests: Required Tests, Task 2.2; contract `lib/docs/core/doc_head.md`.
- [ ] Task 2.3: The title getter and setter and `content_end` in `AAPP::Doc`; `Rename.pm`, `Doc::Group` and the tests through them. Tests: Required Tests, Task 2.3; contract `lib/docs/core/doc.md`.
- [ ] Task 2.4: The writers outside `Doc::Head` (§2.5) through `header` / `set_header` and the templates; the renamed items in every caller; `AAPP::MiniPlan`'s `type`; the output field `type`. Suite green.

### Phase 3: `AAPP::Doc::Targets` and `AAPP::Doc::Ledger`
- [ ] Task 3.1: Move the Blast Radius lines; every caller's prefix. Tests: `t/core/doc_targets.t`, contract `lib/docs/core/doc_targets.md`. Suite green.
- [ ] Task 3.2: Move the amendment lines (P-208's included); every caller's prefix. Tests: `t/core/doc_ledger.t`, contract `lib/docs/core/doc_ledger.md`. Suite green.

### Phase 4: Removal, verification and documentation
- [ ] Task 4.1: Remove the PROPOSED/LOCKED note (§2.6).
- [ ] Task 4.2: `lib/docs/core/doc_plan.md`, `lib/docs/core/doc_group.md` and `lib/docs/core/doc.md` follow the moved tests; `lib/docs/verbs/plan.md`, `lib/docs/verbs/amend.md` and `lib/docs/verbs/group.md` their names; the pre-done payload's `type` in `lib/docs/core/hooks.md` and `docs/reference/04-plugin-and-hook-engine.md`; the output field `type` in `docs/reference/08-output-json.md`.
- [ ] Task 4.3: `ARCHITECTURE.md` (structure tree, the plan text owner) and `.agents/CODEMAP.md` (`Doc`, `Doc::Head`, `Doc::Targets`, `Doc::Ledger`, `Doc::Plan`, `Doc::Group` lines).
- [ ] Task 4.4: Full suite (`./aapp test strict quiet`); log every finding outside the Target Files as an issue (`aapp issue log`).

---

## 💥 4. Blast Radius & System Boundaries

### 📂 Target Files (Modifications & Additions)
> Caller scan of 2026-12-18 (develop, after P-234).
- [ ] `NEW FILE` -> `lib/AAPP/Doc/Head.pm` -> The types, the reader, the doc header, the protocol block, the custom section, sections by name.
- [ ] `NEW FILE` -> `lib/AAPP/Doc/Targets.pm` -> The Blast Radius lines.
- [ ] `NEW FILE` -> `lib/AAPP/Doc/Ledger.pm` -> The amendment lines.
- [ ] `NEW FILE` -> `lib/docs/core/doc_head.md` -> Its contract.
- [ ] `NEW FILE` -> `lib/docs/core/doc_targets.md` -> Its contract.
- [ ] `NEW FILE` -> `lib/docs/core/doc_ledger.md` -> Its contract.
- [ ] `NEW FILE` -> `t/core/doc_head.t` -> Its tests.
- [ ] `NEW FILE` -> `t/core/doc_targets.t` -> Its tests.
- [ ] `NEW FILE` -> `t/core/doc_ledger.t` -> Its tests.
- [ ] `NEW FILE` -> `templates/documents/miniplan-template.md` -> The miniplan's starting document.
- [ ] `NEW FILE` -> `templates/documents/amendment-template.md` -> The amendment's starting document.
- [ ] `templates/documents/plan-template.md` -> One line per item; Target Issue and Milestone.
- [ ] `templates/documents/group-template.md` -> One line per item; no `Feature Branch: none`.
- [ ] `templates/skills/aapp-digest/SKILL.md` -> The PROPOSED sentence leaves.
- [ ] `lib/AAPP/Doc.pm` -> `type_module`, the title getter and setter, `content_end`.
- [ ] `lib/AAPP/Doc/Plan.pm` -> The plan body only.
- [ ] `lib/AAPP/Doc/Group.pm` -> Parent `Doc::Head`; §2.7.
- [ ] `lib/AAPP/State.pm` -> Reader, prefixes, `header()`, `type()`.
- [ ] `lib/AAPP/Plan.pm` -> Reader, prefixes, `header()`; `lock_marked` leaves; the pre-done payload's `type`.
- [ ] `lib/AAPP/Config.pm` -> The Status value through `header`.
- [ ] `lib/AAPP/Health.pm` -> Reader and prefixes.
- [ ] `lib/AAPP/GroupDocs.pm` -> Reader.
- [ ] `lib/AAPP/Issue.pm` -> The miniplan head through the template and `set_header`; prefixes.
- [ ] `lib/AAPP/MiniPlan.pm` -> `write_file` reads the templates; the version line; `%TYPES`, `{type}`.
- [ ] `lib/AAPP/Review.pm` -> Prefixes.
- [ ] `lib/AAPP/TestRepo.pm` -> Reader, prefixes, renamed items.
- [ ] `lib/AAPP/Tests.pm` -> Reader, prefixes; the header line helper through `header`; `%LIBRARIES` gains `doc_head`, `doc_targets`, `doc_ledger`.
- [ ] `lib/AAPP/Hooks/PreCommit.pm` -> Reader, prefixes, `type()`.
- [ ] `lib/AAPP/Hooks/PostRewrite.pm` -> Reader and prefixes.
- [ ] `lib/AAPP/Runner/Amend.pm` -> The amendment head through the template and `set_header`; prefixes.
- [ ] `lib/AAPP/Runner/Offline.pm` -> Reader.
- [ ] `lib/AAPP/Runner/Release.pm` -> Reader, renamed items.
- [ ] `lib/AAPP/Runner/Status.pm` -> Renamed items.
- [ ] `lib/AAPP/Runner/Plan/Abort.pm` -> Aborted and Abort Reason through `set_header`; a mini plan's `{type}`.
- [ ] `lib/AAPP/Runner/Commit/Amend.pm` -> A mini plan's `{type}`.
- [ ] `lib/AAPP/Runner/Commit/Request.pm` -> Prefixes (`base_parse`, `correction_render`); a mini plan's `{type}`.
- [ ] `lib/AAPP/Runner/Group.pm` -> Reader, prefixes.
- [ ] `lib/AAPP/Runner/Group/List.pm` -> Reader.
- [ ] `lib/AAPP/Runner/Group/Landing.pm` -> Landing through `set_header`.
- [ ] `lib/AAPP/Runner/Group/Check.pm` -> `header()`.
- [ ] `lib/AAPP/Runner/Group/Info.pm` -> `header()`.
- [ ] `lib/AAPP/Runner/Group/Merge.pm` -> `header()`.
- [ ] `lib/AAPP/Runner/Group/Next.pm` -> `header()`.
- [ ] `lib/AAPP/Runner/Group/Spec.pm` -> `header()`.
- [ ] `lib/AAPP/Runner/Plan/Tdd.pm` -> Prefixes.
- [ ] `lib/AAPP/Runner/Plan/Commit.pm` -> Reader.
- [ ] `lib/AAPP/Runner/Plan/Done.pm` -> Reader and prefixes.
- [ ] `lib/AAPP/Runner/Plan/Draft.pm` -> Renamed items.
- [ ] `lib/AAPP/Runner/Plan/Freeze.pm` -> Prefixes; `lock_marked` call leaves.
- [ ] `lib/AAPP/Runner/Plan/Rebase.pm` -> Prefixes.
- [ ] `lib/AAPP/Runner/Plan/Rename.pm` -> The title through `set_title`.
- [ ] `lib/AAPP/Runner/Plan/Start.pm` -> Reader, `type()`; `lock_marked` call leaves.
- [ ] `lib/docs/core/doc.md` -> Moved test lines; the title.
- [ ] `lib/docs/core/doc_plan.md` -> Moved test lines.
- [ ] `lib/docs/core/doc_group.md` -> Parent and names.
- [ ] `lib/docs/core/miniplan.md` -> The version line and the templates.
- [ ] `lib/docs/core/hooks.md` -> The pre-done payload's `type`.
- [ ] `lib/docs/verbs/plan.md` -> Renamed items; the PROPOSED note leaves.
- [ ] `lib/docs/verbs/amend.md` -> Module name.
- [ ] `docs/reference/04-plugin-and-hook-engine.md` -> The pre-done payload's `type`.
- [ ] `docs/reference/08-output-json.md` -> The plan item's and the `draft` JSON's `type`.
- [ ] `lib/docs/verbs/group.md` -> The done event's `type`.
- [ ] `docs/concepts/03-two-lane-governance.md` -> Target Issue.
- [ ] `t/core/doc.t` -> The title.
- [ ] `t/core/doc_plan.t` -> Tests moved out.
- [ ] `t/core/doc_group.t` -> Type and header names.
- [ ] `t/core/miniplan.t` -> The version line; prefixes.
- [ ] `t/core/pre-commit.t` -> Prefixes.
- [ ] `t/core/plan_resolver.t` -> Prefixes, renamed items.
- [ ] `t/core/write-guard.t` -> Prefixes.
- [ ] `t/core/test_repo.t` -> Reader, prefixes, renamed items.
- [ ] `t/core/install.t` -> Reader and prefixes.
- [ ] `t/core/issue_id.t` -> Prefixes.
- [ ] `t/core/hooks.t` -> Prefixes.
- [ ] `t/core/event_telemetry.t` -> Prefixes.
- [ ] `t/core/worktree_hooks.t` -> Prefixes.
- [ ] `t/core/kit_release_hook.t` -> Renamed items; the new version lines.
- [ ] `t/core/release.t` -> Renamed items.
- [ ] `t/actions/E0.pm` -> Prefixes.
- [ ] `t/actions/E1.pm` -> Prefixes.
- [ ] `t/actions/E2.pm` -> `set_header`, prefixes.
- [ ] `t/actions/E6.pm` -> Prefixes, renamed items.
- [ ] `t/core/integrate.t` -> Renamed items, prefixes.
- [ ] `t/core/output_json.t` -> Renamed items, prefixes.
- [ ] `t/verb/status.t` -> Renamed items, prefixes.
- [ ] `t/verb/commit.t` -> Reader, prefixes, renamed items.
- [ ] `t/verb/review.t` -> Reader and prefixes.
- [ ] `t/verb/plan_restore.t` -> Reader and prefixes.
- [ ] `t/verb/amend.t` -> Prefixes, renamed items.
- [ ] `t/verb/group.t` -> Renamed items.
- [ ] `t/verb/issue.t` -> Prefixes, renamed items; the title.
- [ ] `t/verb/offline.t` -> Prefixes.
- [ ] `t/verb/companion.t` -> Prefixes.
- [ ] `t/verb/plan/commit.t` -> Reader, prefixes, renamed items; the header block.
- [ ] `t/verb/plan/done.t` -> Prefixes.
- [ ] `t/verb/plan/start.t` -> Reader and prefixes.
- [ ] `t/verb/plan/draft.t` -> Reader, prefixes, renamed items.
- [ ] `t/verb/plan/freeze-start.t` -> Reader and prefixes.
- [ ] `t/verb/plan/rename.t` -> Reader, renamed items.
- [ ] `t/verb/plan/tdd.t` -> Reader.
- [ ] `t/verb/plan/rebase.t` -> Prefixes.
- [ ] `t/verb/plan/abort.t` -> Abort Reason.
- [ ] `t/verb/plan/block.t` -> Prefixes, renamed items.
- [ ] `t/verb/plan/unblock.t` -> Prefixes, renamed items.
- [ ] `t/verb/plan/closes.t` -> Renamed items.
- [ ] `ARCHITECTURE.md` -> Structure tree and the plan text owner.
- [ ] `.agents/CODEMAP.md` -> The document modules' lines.

### 🧪 Required Test Files
- [ ] `t/core/doc_head.t` -> The reader, the types, the doc header.
- [ ] `t/core/doc_targets.t` -> The Blast Radius lines.
- [ ] `t/core/doc_ledger.t` -> The amendment lines.
- [ ] `t/core/doc.t` -> The title.
- [ ] `t/core/miniplan.t` -> The version line.

### 🛑 Out of Bounds (Do Not Touch)
- [ ] `lib/AAPP/Ledger.pm` -> Ledger files (P-167) have no `Doc` layer.

### Amendments
- **R1** 2026-12-18 · P-227 · `lib/AAPP/Runner/Plan.pm` · kind_switch passes on the resolver's unreadable-plan lines (reader errors) — approved (Lorand Veres)
- **R2** 2026-12-18 · P-227 · `t/core/aapp_lib.t` · fixtures need a typed title and protocol marker — approved (Lorand Veres)
- **R3** 2026-12-18 · P-227 · `t/core/plan_states.t` · fixtures need a typed title and protocol marker — approved (Lorand Veres)
- **R4** 2026-12-18 · P-227 · `t/core/group_docs.t` · group fixture needs its protocol version line — approved (Lorand Veres)
- **R5** 2026-12-18 · P-227 · `t/core/template_sync.t` · every document template holds its protocol marker — approved (Lorand Veres)
- **R6** 2026-12-18 · P-227 · `lib/docs/verbs/issue.md` · pre-done payload type for an issue fix is miniplan — approved (Lorand Veres)
- **R7** 2026-12-18 · P-227 · `lib/docs/core/template_sync.md` · contract line: every document template holds its protocol lines — approved (Lorand Veres)
- **DEV-1** 2026-12-18 · `lib/AAPP/Doc/Plan.pm` · order_check drops its head rules (stray line, item order, missing item): the reader orders the doc header; a document of no type read as a plan is checked too
- **DEV-2** 2026-12-18 · `t/core/doc_group.t` · tests renamed: test_type_from_title, test_landing_missing_written_empty (Landing is mandatory: written empty)
- **DEV-3** 2026-12-18 · `t/core/doc_head.t` · test_type_from_the_title moved here from doc_plan.t (was test_kind_from_the_title)
- **DEV-4** 2026-12-18 · `lib/AAPP/Tests.pm` · field_line is a literal test-side formatter, not the header renderer

---

## ❓ 5. Open Questions (Optional / Gate)
* [x] **Caller scan (gate, before freeze):** redone on develop after P-234; Target Files follow it. P-204's members added `correction_parse` / `correction_render` (to `Doc::Ledger`), the group's Landing and the miniplan's Group (§2.4). P-165, P-172 and P-168 carry a gate to come to these names when they are prepared for freeze.
* [x] **Ledger columns (before freeze):** the archive and aborted ledgers keep their `Target Issue / Milestone` column; its writers (`Runner/Plan/Abort.pm`, `Runner/Release.pm`) fill it from `header('Target Issue')`. The ledger documents plans alter the column and rewrite the old rows to be parsable.
* [x] **The updater:** the `aapp-adm` updater (§2.8), built on this plan's `AAPP::Doc::Head`, brings every plan document to the standard right after this plan lands.

---

## 📦 6. Change Log & Refinement History
* **2026-12-18:** Plan frozen and activated into ⚡ In Development via freeze-start.
* **2026-12-18:** Refined after the caller scan: Landing and the miniplan's Group in the doc header; `AAPP::MiniPlan` and the output fields say `type`; the ledger column stays for the ledger plans; the updater's job spelled out; it reuses `Doc::Head` and runs right after the landing.
* **2026-11-26:** Refined: one reader by type, the doc header owned by `Doc::Head` (one declared list, one getter, one setter, `doc_header_lines`), one line per item, the protocol marker as the header's hard stop for every type, miniplan and amendment templates, the PROPOSED note removed; `AAPP::State` only as a caller (P-229).
* **2026-11-25:** Runs after P-228 (fence items in the cut).
* **2026-11-25:** Drafted while P-153 builds `AAPP::Doc::Group` on `AAPP::Doc::Plan`: the header to `AAPP::Doc::Head`, the Blast Radius lines to `AAPP::Doc::Targets`, the amendment lines to `AAPP::Doc::Ledger`, the bodies in their kind modules.
