# 🗺️ Plan P-175: Group Docs Removals And Overlap
* **Created:** 2026-11-19 | **Last Refined:** 2026-12-18
* **Target Issue / Milestone:** #248
* **Plan ID:** P-175
* **Changelog:** Changed: a group plan names the ARCHITECTURE.md and CODEMAP.md sections it removes, and a group whose sections another group's landing changed is told to refresh them
* **Commit Mode:** microcommits
* **Changelog Mode:** plan
* **Status:** 🟣 Under Review
* **Base:** none
* **Commits:** none
<!-- AAPP-PROTOCOL:START v0.9.0 -->
<!-- AAPP-PROTOCOL:END -->

---

## 1. Context & Architectural Goal
A group plan's `## Architecture & Codemap` holds whole sections of `ARCHITECTURE.md` and `.agents/CODEMAP.md`; the group's `done` replaces each by its heading, guarded by a checksum base line (`AAPP::GroupDocs`, called from `AAPP::Plan`'s `group_stamp`, `group_done_check`, `group_done_docs` and `group_done_codemap`). Three gaps:
1. **Nothing can be removed (#248).** A section is matched by heading only: a renamed heading is stamped `new` and added beside the old one, and a section a group makes stale (it names a deleted module) has no way out. The kit cannot know which sections a change makes stale; the plan can say so.
2. **Two groups can take over the same section.** A group in development holds its sections only through its base lines: a second group taking over the same heading learns it at its own `done`, when the first group's landing changed the section and its base no longer matches.
3. **GroupDocs parses the group plan itself** (`_split`, its base-line read, `_group_id`), beside `AAPP::Doc::Group`.

**Goal:** the group plan names the sections it removes, checked and applied like the ones it replaces; a group whose sections another group's landing changed gets a ledger line at that landing and refreshes them with one command; and `AAPP::GroupDocs` reads the group plan only through `AAPP::Doc::Group`. Runs after P-228 (fence items, `heading_section` / `heading_replace`) and P-227 (`Doc::Head`, `Doc::Ledger`).

---

## 2. Technical Blueprint

### 2.1 The `### Remove` list
Under `## Architecture & Codemap`, after the file subsections, an optional `### Remove` subsection lists one section per line, each with its base line above it:
```markdown
### Remove
<!-- aapp-base: <commit> <checksum> -->
- `ARCHITECTURE.md` · `## Plan State: Derived, Not Maintained`
<!-- aapp-base: <commit> <checksum> -->
- `.agents/CODEMAP.md` · `### 🧪 Unified Test Runner Orchestrator (`lib/cmd_test.sh`)`
```
- **The line:** the file (`ARCHITECTURE.md` or `.agents/CODEMAP.md`), ` · `, the heading as written in that file. Parsed by its fixed separator, in `AAPP::Doc::Group`.
- **Stamping:** `aapp plan commit` (`AAPP::Plan::group_stamp` → `AAPP::GroupDocs::group_docs_stamp`) gives a removal line without a base line one, from the section's text in the parent's file (§2.2), as it does for a taken-over section. A heading the file does not hold is refused at stamping: a removal names an existing section.
- **At `done`:** `group_docs_check` checks each removal like a replacement (base equals the section's current checksum; a changed section refuses); `group_docs_apply` deletes the section with its subsections (`AAPP::Doc::heading_replace` with an empty body) and reports `removed: <heading>`. A section already gone is a notice, not a refusal.
- **A rename** is two lines of the plan: the old heading under `### Remove`, the new section under its file. No heading is guessed.
- **One section, one fate:** a heading both taken over and listed for removal in the same plan is refused at stamping.

### 2.2 Sections held by a group in development, and their refresh
- **What a group holds:** every heading under its file subsections and its `### Remove` list, per file, from `start` until its `done` or `abort`. One function in `AAPP::GroupDocs` lists them; headings compare by name, glyph stripped.
- **The base line records its parent commit:** `<!-- aapp-base: <commit> <checksum> -->`, the parent commit the section was stamped from and the section's checksum there; a new section keeps `<!-- aapp-base: new -->`. The commit is what lets the base text be read again (`AAPP::Git::History::show_many` on `<commit>:<file>`, the section cut out by `heading_section`).
- **Refresh lines:** a series of the Amendments Ledger, `U<n>` (update), under `### Refreshes` of the group's `## 📋 Amendments Ledger`: `` - **U<n>** <date> · `<file>` · `<heading>` · changed by P-<id> (`<commit>`) — open `` (`removed by` for a removal). The line's parser and renderer are `AAPP::Doc::Ledger`'s (`refresh_parse`, `refresh_render`; `%LEDGER_SERIES` gains `U`, no ranges); `AAPP::Doc::Group` adds a line and closes one in its ledger.
- **Notification at landing:** a group's `done` (`AAPP::Plan::group_done_docs`), after its sections land, finds every other group in development holding a heading it changed or removed and writes one `U<n>` line per heading into that group's ledger. `aapp status` shows a group's open refresh lines under it, naming `aapp group refresh <gid>`.
- **`aapp group refresh <gid>`** (a word of the `group` noun, `AAPP::Runner::Group::Refresh`; it fires `pre-group` / `post-group` like the other words without lifecycle events), for each open line of the group:
  - reads three texts: the base (the section at the base line's commit), the parent's text now, and the group's copy; merges them with `git merge-file` (`AAPP::Git::Tree::merge_file`, `NEW`);
  - **clean:** writes the merged section into the group plan, writes the new base line (the parent's commit now), and closes the line (`— refreshed`), in one plans commit;
  - **conflict:** writes the merged section with conflict markers and the new base line, the line stays `open`; `aapp plan commit` refuses a group plan whose `## Architecture & Codemap` holds conflict markers; once the person resolved and committed them, running `refresh` again finds the section without markers and closes the line;
  - **removed by the other group:** the line names it; the group decides by hand whether its section stays (it lands as a new section) or goes, then `refresh` closes the line;
  - **base commit unreachable** (history rewritten): refuses, naming the section; the person updates it by hand and `aapp plan commit` stamps a new base, then `refresh` closes the line.
- **Gates:** a group's `done` refuses while a `U<n>` line is open, naming `aapp group refresh <gid>`; `aapp group check <gid>` reports open lines and any section whose base no longer matches the parent.
- **One opener, one closer:** a group's `done` opens refresh lines, `aapp group refresh` closes them; `aapp plan commit` writes no ledger line.

### 2.3 GroupDocs reads the plan through `AAPP::Doc::Group`
- `AAPP::GroupDocs` keeps all the group-docs logic (stamping, checks, applying, held headings, refresh), and never parses the group plan: `_split`, its base-line read and `_group_id` leave.
- `AAPP::Doc::Group` gives it the plan's side:
  - `docs_sections($file)`: the fenced sections under `### <file>`, each `{ heading, lines, base }` (the fence item of P-228, its base line's value);
  - `docs_removals($file)`: the `### Remove` lines of that file, each `{ heading, base }`;
  - `set_docs_base($file, $heading, $base)`: writes the base line above that section or removal line.
- The group id comes from `header('Plan ID')` (P-227). The files' sections are read and written with `AAPP::Doc::heading_section` / `heading_replace` (P-228).

### 🔄 Migration & Compatibility Strategy
- **Compatibility Mode**: `Clean Break`
- **Fallback Inventory**: `None (Clean Break)` — a group plan without `### Remove` removes nothing, as today. A base line in the old form (`<checksum>` alone) is restamped by the next `aapp plan commit` of its group; no reader keeps the old form.

---

## 🔨 3. Implementation Steps & Execution Checklist

### 🧪 Required Tests (Failure & Boundary Assertions)
> Test assertions that must fail before implementation and pass upon completion. Format: `path::test_name -> asserts <condition>`

Task 1.1
- [ ] `t/core/doc_group.t::test_docs_sections_by_file` -> `docs_sections` gives each fenced section under its file with its heading and base; `No changes.` gives none
- [ ] `t/core/doc_group.t::test_docs_removals_parse` -> `docs_removals` reads each `### Remove` line by its separator, with the base line above it
- [ ] `t/core/doc_group.t::test_set_docs_base_writes_above` -> `set_docs_base` writes or replaces the base line above a section and above a removal line; a save keeps the rest byte-identical

Task 1.2
- [ ] `t/core/doc_ledger.t::test_refresh_line_round_trip` -> a `U<n>` line, open, refreshed, `changed by` and `removed by`, parses and renders back unchanged
- [ ] `t/core/doc_group.t::test_refresh_lines_added_and_closed` -> a refresh line is added under `### Refreshes` (made when missing) with the next number, and closed by its number

Task 1.3
- [ ] `t/core/git/tree.t::test_merge_file_clean_and_conflict` -> `merge_file` merges three texts, clean or with conflict markers, telling which

Task 1.4
- [ ] `t/core/group_docs.t::test_base_line_records_commit` -> stamping records `<commit> <checksum>` above a taken-over section and `new` above an added one
- [ ] `t/core/group_docs.t::test_removal_stamped_and_applied` -> a removal is stamped, then deleted with its subsections at apply, reported `removed:`
- [ ] `t/core/group_docs.t::test_removal_refused_when_changed` -> a removal whose section changed since its base refuses
- [ ] `t/core/group_docs.t::test_removal_absent_is_notice` -> a removal whose section is already gone is a notice
- [ ] `t/core/group_docs.t::test_removal_of_missing_heading_refused` -> stamping a removal of a heading the file lacks refuses
- [ ] `t/core/group_docs.t::test_same_heading_taken_and_removed_refused` -> a heading both taken over and removed refuses at stamping
- [ ] `t/core/group_docs.t::test_held_headings` -> the held headings of a group are its sections' and its removals' headings, per file, glyph stripped

Task 2.1
- [ ] `t/verb/plan/commit.t::test_group_conflict_markers_refused` -> `plan commit` refuses a group plan whose Architecture & Codemap holds conflict markers

Task 2.2
- [ ] `t/verb/group.t::test_done_writes_refresh_lines` -> a group's `done` writes a `U<n>` line into another group in development holding a heading it changed, and `removed by` for a removal
- [ ] `t/verb/group.t::test_done_refused_while_refresh_open` -> a group's `done` refuses while it has an open `U<n>` line, naming `aapp group refresh <gid>`

Task 2.3
- [ ] `t/verb/group.t::test_refresh_clean_merge` -> `group refresh` merges a cleanly changed section, writes the new base line and closes the line in one plans commit
- [ ] `t/verb/group.t::test_refresh_conflict_then_resolved` -> a conflicting merge writes markers and keeps the line open; after the markers are resolved and committed, `refresh` closes it
- [ ] `t/verb/group.t::test_refresh_removed_section` -> a `removed by` line is closed by `refresh` after the group decided by hand
- [ ] `t/verb/group.t::test_refresh_unreachable_base_refused` -> a base commit git cannot find refuses, naming the section

Task 2.4
- [ ] `t/verb/group.t::test_check_reports_refresh_and_stale_base` -> `group check` reports open refresh lines and sections whose base no longer matches the parent

Task 2.5
- [ ] `t/verb/status.t::test_status_shows_open_refresh` -> `aapp status` shows a group's open refresh line under it, naming `aapp group refresh <gid>`

Altered: the tests of `t/core/group_docs.t` and `t/verb/group.t` whose base lines hold a checksum alone (the commit is added). Checked unchanged: the other tests of `t/core/group_docs.t`, `t/core/doc_group.t` and `t/verb/group.t`; `t/verb/amend.t::test_amend_decision_stamps_its_section`; `t/core/pre-commit.t`'s design-lock tests (the Architecture & Codemap fences).

### Phase 1: Libraries
- [ ] Task 1.1: `AAPP::Doc::Group`: `docs_sections`, `docs_removals`, `set_docs_base` (§2.3). Tests: Required Tests, Task 1.1; contract `lib/docs/core/doc_group.md`.
- [ ] Task 1.2: `AAPP::Doc::Ledger`: `refresh_parse`, `refresh_render`, `U` in `%LEDGER_SERIES`; `AAPP::Doc::Group` adds and closes refresh lines (§2.2). Tests: Required Tests, Task 1.2; contracts `lib/docs/core/doc_ledger.md`, `lib/docs/core/doc_group.md`.
- [ ] Task 1.3: `AAPP::Git::Tree::merge_file`. Tests: Required Tests, Task 1.3; contract `lib/docs/core/git.md`.
- [ ] Task 1.4: `AAPP::GroupDocs` through `AAPP::Doc::Group` (§2.3), its plan readers removed; the `<commit> <checksum>` base line; removals stamped, checked and applied (§2.1); the held headings; one section's three-way merge (§2.2). Tests: Required Tests, Task 1.4; contract `lib/docs/core/group_docs.md`.

### Phase 2: Commands, one task each
- [ ] Task 2.1: `aapp plan commit`: `AAPP::Plan::group_stamp` stamps removals and the commit; `Runner/Plan/Commit.pm` refuses conflict markers in a group plan's Architecture & Codemap. Tests: Required Tests, Task 2.1; contract `lib/docs/verbs/plan.md`.
- [ ] Task 2.2: `aapp group done`: `AAPP::Plan::group_done_docs` / `group_done_codemap` apply removals and write refresh lines into the other groups in development; `group_done_check` refuses on its own open lines. Tests: Required Tests, Task 2.2; contract `lib/docs/verbs/group.md`.
- [ ] Task 2.3: `aapp group refresh <gid>` (`lib/AAPP/Runner/Group/Refresh.pm`, the word in `Runner/Group.pm`'s `@WORDS`). Tests: Required Tests, Task 2.3; contract `lib/docs/verbs/group.md`.
- [ ] Task 2.4: `aapp group check`: open refresh lines and stale bases. Tests: Required Tests, Task 2.4; contract `lib/docs/verbs/group.md`.
- [ ] Task 2.5: `aapp status`: open refresh lines under their group. Tests: Required Tests, Task 2.5; contract `lib/docs/verbs/status.md`.
- [ ] Task 2.6: `templates/documents/group-template.md`: an empty `### Remove` with a one-line explanation under `## Architecture & Codemap`.

### Phase 3: Verification & Documentation
- [ ] Task 3.1: `docs/reference/16-group-amendments.md` (`### Remove`, held sections, refresh lines), `docs/reference/02-cli-commands-and-verbs.md` (`aapp group refresh`), `docs/reference/08-output-json.md` (its JSON), `docs/reference/09-event-telemetry.md` (`refresh` among the `pre-group` / `post-group` words), `CHEATSHEET.md`.
- [ ] Task 3.2: `ARCHITECTURE.md` (*Plan Groups*) and `.agents/CODEMAP.md` (`AAPP::GroupDocs`, `AAPP::Doc::Group`, `AAPP::Doc::Ledger`, `AAPP::Git::Tree`).
- [ ] Task 3.3: Full suite (`./aapp test strict quiet`); log every finding outside the Target Files as an issue (`aapp issue log`).

---

## 💥 4. Blast Radius & System Boundaries

### 📂 Target Files (Modifications & Additions)
- [ ] `lib/AAPP/Doc/Group.pm` -> `docs_sections`, `docs_removals`, `set_docs_base`; refresh lines added and closed.
- [ ] `lib/AAPP/Doc/Ledger.pm` -> `refresh_parse`, `refresh_render`, the `U` series.
- [ ] `lib/AAPP/Git/Tree.pm` -> `merge_file`.
- [ ] `lib/AAPP/GroupDocs.pm` -> Through `Doc::Group`; base line with its commit; removals; held headings; the three-way merge.
- [ ] `lib/AAPP/Plan.pm` -> `group_stamp`, `group_done_check`, `group_done_docs`, `group_done_codemap`: removals, refresh lines, the open-line gate.
- [ ] `lib/AAPP/Runner/Plan/Commit.pm` -> Refuses conflict markers in a group plan's Architecture & Codemap.
- [ ] `lib/AAPP/Runner/Group.pm` -> The `refresh` word.
- [ ] `NEW FILE` -> `lib/AAPP/Runner/Group/Refresh.pm` -> `aapp group refresh <gid>`.
- [ ] `lib/AAPP/Runner/Group/Check.pm` -> Open refresh lines and stale bases.
- [ ] `lib/AAPP/Runner/Status.pm` -> Open refresh lines under their group.
- [ ] `templates/documents/group-template.md` -> An empty `### Remove`.
- [ ] `lib/docs/core/doc_group.md` -> Its new tests.
- [ ] `lib/docs/core/doc_ledger.md` -> The refresh line test.
- [ ] `lib/docs/core/git.md` -> The `merge_file` test.
- [ ] `lib/docs/core/group_docs.md` -> Its new tests.
- [ ] `lib/docs/verbs/plan.md` -> The conflict-marker refusal.
- [ ] `lib/docs/verbs/group.md` -> `refresh`, the refresh lines at `done`, `check`.
- [ ] `lib/docs/verbs/status.md` -> The refresh line of the briefing.
- [ ] `t/core/doc_group.t` -> The plan's side for GroupDocs; refresh lines.
- [ ] `t/core/doc_ledger.t` -> The refresh line.
- [ ] `t/core/git/tree.t` -> `merge_file`.
- [ ] `t/core/group_docs.t` -> Removals, held headings, the base line's commit.
- [ ] `t/verb/plan/commit.t` -> Conflict markers refused.
- [ ] `t/verb/group.t` -> Refresh lines at `done`, `refresh`, `check`.
- [ ] `t/verb/status.t` -> The open refresh line.
- [ ] `docs/reference/16-group-amendments.md` -> `### Remove`, held sections, refresh lines.
- [ ] `docs/reference/02-cli-commands-and-verbs.md` -> `aapp group refresh`.
- [ ] `docs/reference/08-output-json.md` -> The `refresh` JSON.
- [ ] `docs/reference/09-event-telemetry.md` -> `refresh` among the `pre-group` / `post-group` words.
- [ ] `CHEATSHEET.md` -> `aapp group refresh`.
- [ ] `ARCHITECTURE.md` -> *Plan Groups*: `### Remove`, held sections, refresh.
- [ ] `.agents/CODEMAP.md` -> The `AAPP::GroupDocs`, `AAPP::Doc::Group`, `AAPP::Doc::Ledger`, `AAPP::Git::Tree` lines.

### 🧪 Required Test Files
- [ ] `t/core/doc_group.t` -> The plan's side for GroupDocs; refresh lines.
- [ ] `t/core/doc_ledger.t` -> The refresh line.
- [ ] `t/core/git/tree.t` -> `merge_file`.
- [ ] `t/core/group_docs.t` -> Removals and held headings.
- [ ] `t/verb/plan/commit.t` -> Conflict markers.
- [ ] `t/verb/group.t` -> Refresh.
- [ ] `t/verb/status.t` -> The open refresh line.

### 🛑 Out of Bounds (Do Not Touch)
- [ ] `lib/AAPP/Hooks/WriteGuard.pm` -> The write guard is unchanged.

---

## ❓ 5. Open Questions (Optional / Gate)
* [x] **Question 1 (heading match):** a `### Remove` line names the heading by name only, glyph stripped, as the kit finds sections today. Decided 2026-11-19.
* [x] **Question 2 (two groups holding one section):** no gate at `start`: the landing group's `done` writes a refresh line into each group holding a heading it changed or removed, and that group resolves it with `aapp group refresh <gid>` (three-way merge, markers on conflict); its `done` waits for open lines (§2.2). Decided 2026-11-19.
* [x] **Question 3 (order):** P-175 comes after P-228 and P-227 and builds on `AAPP::Doc::Group`, `AAPP::Doc::Ledger` and `heading_section` / `heading_replace`. Decided 2026-12-18.
* [x] **Question 4 (refresh series):** refresh lines are `U<n>` (update); `F<n>` stays the review findings'. Decided 2026-12-18.

---

## 📦 6. Change Log & Refinement History
* **2026-12-18:** Refined against develop after P-234 and the P-228 / P-227 designs: GroupDocs reads the plan through `Doc::Group` (`docs_sections`, `docs_removals`, `set_docs_base`); refresh lines `U<n>` in `Doc::Ledger`; `merge_file` in `AAPP::Git::Tree`; the done flow through `AAPP::Plan`; the template path; one task per command with its tests; the reference pages.
* **2026-11-19:** Q2: refresh lines written at a group's landing, closed by `aapp group refresh`; base lines record their parent commit.
* **2026-11-19:** Drafted for #248: `### Remove` list; sections held by a group in development; Q1–Q3 open.
<!-- An implementation review adds `## 🔍 7. Implementation Review` (findings, `aapp review flag`) and
     `## 🧩 8. Review Fixes` (the implementer's answers, `aapp review fix`) here, written on first use.
     Neither is written by hand; `aapp review check <id>` lists what is still open (exit 1), so a
     `pre-done` gate can refuse a plan with open findings or unticked fixes. -->
