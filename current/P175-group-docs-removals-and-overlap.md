# 🗺️ Plan P-175: Group Docs Removals And Overlap
* **Created:** 2026-11-19
* **Last Refined:** 2026-12-20
* **Target Issue:** #248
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
- `.agents/CODEMAP.md` · `### 🧪 Unified Test Runner Orchestrator (`lib/AAPP/Runner/Test.pm`)`
```
- **The place:** inside the specification, before `<!-- AAPP-GROUP-SPEC:END -->`: members read the removals with the sections.
- **The line:** the file (`ARCHITECTURE.md` or `.agents/CODEMAP.md`), ` · `, the heading with its `#` marks. Parsed by its fixed separator and its outer backticks (a heading may hold backticks itself), in `AAPP::Doc::Group`.
- **The match:** the file's heading of the same level and name, glyph stripped (`AAPP::Doc::heading`); two such headings are refused as ambiguous. The heading found is the one `heading_section` / `heading_replace` cut, which match the whole heading line. A taken-over section is matched as today, by its whole heading line.
- **Stamping:** `aapp plan commit` (`AAPP::Plan::group_stamp` → `AAPP::GroupDocs::group_docs_stamp`) gives a removal line without a base line one, from the section's text in the parent's file (§2.2), as it does for a taken-over section. A heading the file does not hold is refused at stamping: a removal names an existing section.
- **At `done`:** `group_docs_check` checks each removal like a replacement (base equals the section's current checksum; a changed section refuses); `group_docs_apply` deletes the section with its subsections (`AAPP::Doc::heading_replace` with an empty body) and reports `removed: <heading>`. A section already gone is a notice, not a refusal.
- **A rename** is two lines of the plan: the old heading under `### Remove`, the new section under its file. No heading is guessed.
- **One section, one fate:** a heading both taken over and listed for removal in the same plan is refused at stamping → so is a removal inside a section the plan takes over (leave it out of that section's new text instead).

### 2.2 Sections held by a group in development, and their refresh
- **What a group holds:** every heading under its file subsections and its `### Remove` list, per file, from `start` until its `done` or `abort`. One function in `AAPP::GroupDocs` lists them; headings compare by name, glyph stripped.
- **The base line records its commit:** `<!-- aapp-base: <commit> <checksum> -->`, the commit the section was stamped from and the section's checksum there; a new section keeps `<!-- aapp-base: new -->`. A base line that does not parse counts as none. The commit is what lets the base text be read again (`AAPP::Git::History::show_many`, the section cut out by `heading_section`):
  - `ARCHITECTURE.md`: a commit of the group's parent branch, read as `<commit>:ARCHITECTURE.md`;
  - `.agents/CODEMAP.md`: a commit of the `agents` branch, read as `<commit>:CODEMAP.md` in `.agents`. It is stamped from that commit's text, not from the working file, so an uncommitted edit never becomes a base.
- **Refresh lines:** a series of the Amendments Ledger, `U<n>` (update), under `### Refreshes` of the group's `## 📋 Amendments Ledger`: `` - **U<n>** <date> · `<file>` · `<heading>` · changed by P-<id> (`<commit>`) — open `` (`removed by` for a removal). The line's parser and renderer are `AAPP::Doc::Ledger`'s (`refresh_parse`, `refresh_render`; `%LEDGER_SERIES` gains `U`, no ranges); `AAPP::Doc::Group` adds a line and closes one in its ledger.
- **Notification at landing:** once a group's `done` has landed (`AAPP::Plan::ig_run`, after `group_done_codemap`: a `done` that fails earlier leaves no line behind), it looks at every other group in development. A section held there that is, contains or lies inside one the landed group changed or removed, and whose base no longer matches the file, gets one `U<n>` line in that group's ledger.
  - A heading that already has an open line gets no second one, so a repeated `done` adds nothing.
  - A removal whose section the landed group removed too gets no line: nothing is left to decide.
  - The lines of one group are one plans commit. A group plan with uncommitted changes is left alone, with a notice: its own `check` and `done` still find the stale base.
  - `aapp status` shows a group's open refresh lines under it, naming `aapp group refresh <gid>`.
- **`aapp group refresh <gid>`** (a word of the `group` noun, `AAPP::Runner::Group::Refresh`; it fires `pre-group` / `post-group` like the other words without lifecycle events), for a group ⚡ In Development. It takes every held section whose base no longer matches the parent, with a `U<n>` line or without one (a section changed by a plan or by hand has none):
  - reads three texts: the base (the section at the base line's commit), the parent's text now, and the group's copy; merges them with `git merge-file` (`AAPP::Git::Tree::merge_file`, `NEW`). A removal line has no copy: it only gets its new base line;
  - **clean:** writes the merged section and the new base line into the group plan, adds a Decisions line per changed section (`D<k>`, the heading, `refreshed: changed by P-<id>`), closes the `U<n>` lines (`— refreshed`), all in one plans commit. A section changes only with its Decisions line, so the commit hook's design lock accepts the commit as it is, and the members read the decision with the specification;
  - **conflict:** writes the merged section with its conflict markers and the new base line into the group plan and commits nothing, as `aapp group merge` does. The person resolves the markers and runs `refresh` again, which commits as above; while markers are left it refuses, naming the sections;
  - **by hand:** three cases have nothing to merge: the section was removed from the file, a `new` section is in the file now, or the base commit is unreachable (history rewritten). `refresh` names the section and commits nothing. The person updates the section and deletes its base line, or deletes the section, then runs `refresh` again: it stamps the new base (`new` when the file lacks the heading) and commits as above.
- **A change no refresh explains is refused:** only a stale section gets a Decisions line from `refresh`; any other edited section goes through `aapp amend decision`, and the design lock refuses it here.
- **Gates:** a group's `done` refuses while a `U<n>` line is open or a base no longer matches, naming `aapp group refresh <gid>` (the messages of `group_docs_apply` name it in place of `aapp amend decision`). `aapp group check <gid>` reports both, read against the group's parent as `done` does, not against its feature branch.
- **Before start** nothing is refreshed: the plan is still edited directly, its base line deleted and stamped again by `aapp plan commit`. `refresh` says so and refuses.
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
- **Fallback Inventory**: `None (Clean Break)` — a group plan without `### Remove` removes nothing, as today. A base line that does not parse counts as none and is stamped again; no group in `current/` holds one today.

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
- [ ] `t/core/group_docs.t::test_removal_of_missing_heading_refused` -> stamping a removal of a heading the file lacks, or holds twice, refuses
- [ ] `t/core/group_docs.t::test_removal_matched_by_name` -> a removal line finds the heading of the same level and name whatever its glyph, and a heading holding backticks
- [ ] `t/core/group_docs.t::test_same_heading_taken_and_removed_refused` -> a heading both taken over and removed, or a removal inside a taken-over section, refuses at stamping
- [ ] `t/core/group_docs.t::test_unparsed_base_line_restamped` -> a base line that does not parse counts as none and is replaced at stamping
- [ ] `t/core/group_docs.t::test_held_headings` -> the held headings of a group are its sections' and its removals' headings, per file, glyph stripped

Task 2.1
- [ ] `t/verb/plan/commit.t::test_group_base_lines_record_their_commit` -> `plan commit` stamps `ARCHITECTURE.md` sections with a commit of the parent branch and `.agents/CODEMAP.md` sections with a commit of the `agents` branch, an uncommitted edit of the file left out; a removal of a missing heading refuses, nothing committed

Task 2.2
- [ ] `t/verb/group.t::test_done_writes_refresh_lines` -> a landed group's `done` writes a `U<n>` line into another group in development holding a heading it changed, or a section inside it, and `removed by` for a removal; a group not in development gets none
- [ ] `t/verb/group.t::test_done_refresh_lines_once` -> a heading with an open line gets no second one; a removal both groups make gets none; a group plan with uncommitted changes is left alone with a notice
- [ ] `t/verb/group.t::test_done_failed_leaves_no_refresh_line` -> a `done` refused by its `pre-done` gate writes no line into another group
- [ ] `t/verb/group.t::test_done_refused_while_refresh_open` -> a group's `done` refuses while it has an open `U<n>` line or a stale base, naming `aapp group refresh <gid>`

Task 2.3
- [ ] `t/verb/group.t::test_refresh_clean_merge` -> with the kit's hooks installed, `group refresh` merges a cleanly changed section, writes its new base line and Decisions line and closes the `U<n>` line, in one plans commit
- [ ] `t/verb/group.t::test_refresh_without_line` -> a stale section no landing announced is refreshed the same way; a stale removal line only gets its new base line
- [ ] `t/verb/group.t::test_refresh_conflict_then_resolved` -> a conflicting merge leaves the markers in the group plan uncommitted and the line open; `refresh` refuses while markers are left, and commits and closes once they are resolved
- [ ] `t/verb/group.t::test_refresh_removed_section` -> a section removed from the file is named and nothing committed; kept (its base line deleted) it is stamped `new`, deleted it leaves the plan, and either way `refresh` then closes the line
- [ ] `t/verb/group.t::test_refresh_unreachable_base_refused` -> a base commit git cannot find refuses, naming the section; with the base line deleted, `refresh` stamps and commits it
- [ ] `t/verb/group.t::test_refresh_other_edit_refused` -> an edited section that was not stale is refused, nothing committed
- [ ] `t/verb/group.t::test_refresh_before_start_refused` -> a group not in development is refused, naming `aapp plan commit`

Task 2.4
- [ ] `t/verb/group.t::test_check_reports_refresh_and_stale_base` -> `group check` reports open refresh lines and sections whose base no longer matches the parent, which its feature branch does not hold yet

Task 2.5
- [ ] `t/verb/status.t::test_status_shows_open_refresh` -> `aapp status` shows a group's open refresh line under it, naming `aapp group refresh <gid>`

Altered: the tests of `t/core/group_docs.t` and `t/verb/group.t` whose base lines hold a checksum alone (the commit is added); `t/core/group_docs.t::test_changed_section_refuses` (the refusal names `aapp group refresh`). Checked unchanged: the other tests of `t/core/group_docs.t`, `t/core/doc_group.t` and `t/verb/group.t`; `t/verb/amend.t::test_amend_decision_stamps_its_section`; `t/core/pre-commit.t`'s design-lock tests (the Architecture & Codemap fences).

### Phase 1: Libraries
- [ ] Task 1.1: `AAPP::Doc::Group`: `docs_sections`, `docs_removals`, `set_docs_base` (§2.3). Tests: Required Tests, Task 1.1; contract `lib/docs/core/doc_group.md`.
- [ ] Task 1.2: `AAPP::Doc::Ledger`: `refresh_parse`, `refresh_render`, `U` in `%LEDGER_SERIES`; `AAPP::Doc::Group` adds and closes refresh lines (§2.2). Tests: Required Tests, Task 1.2; contracts `lib/docs/core/doc_ledger.md`, `lib/docs/core/doc_group.md`.
- [ ] Task 1.3: `AAPP::Git::Tree::merge_file`. Tests: Required Tests, Task 1.3; contract `lib/docs/core/git.md`.
- [ ] Task 1.4: `AAPP::GroupDocs` through `AAPP::Doc::Group` (§2.3), its plan readers removed; the `<commit> <checksum>` base line; removals stamped, checked and applied (§2.1); the held headings; one section's three-way merge (§2.2). Tests: Required Tests, Task 1.4; contract `lib/docs/core/group_docs.md`.

### Phase 2: Commands, one task each
- [ ] Task 2.1: `aapp plan commit`: `AAPP::Plan::group_stamp` stamps removals and the commit, `.agents/CODEMAP.md` from the `agents` branch. Tests: Required Tests, Task 2.1; contract `lib/docs/verbs/plan.md`.
- [ ] Task 2.2: `aapp group done`: `AAPP::Plan::group_done_docs` / `group_done_codemap` apply removals; `ig_run` writes the refresh lines into the other groups in development once landed; `group_done_check` refuses on its own open lines and stale bases. Tests: Required Tests, Task 2.2; contract `lib/docs/verbs/group.md`.
- [ ] Task 2.3: `aapp group refresh <gid>` (`lib/AAPP/Runner/Group/Refresh.pm`, the word in `Runner/Group.pm`'s `@WORDS` and `@NOUN_EVENTS`). Tests: Required Tests, Task 2.3; contract `lib/docs/verbs/group.md`.
- [ ] Task 2.4: `aapp group check`: open refresh lines and stale bases, read against the group's parent. Tests: Required Tests, Task 2.4; contract `lib/docs/verbs/group.md`.
- [ ] Task 2.5: `aapp status`: open refresh lines under their group. Tests: Required Tests, Task 2.5; contract `lib/docs/verbs/status.md`.
- [ ] Task 2.6: `templates/documents/group-template.md`: an empty `### Remove` with a one-line explanation under `## Architecture & Codemap`, before `<!-- AAPP-GROUP-SPEC:END -->`; its base line text names `aapp group refresh`.

### Phase 3: Verification & Documentation
- [ ] Task 3.1: `docs/reference/16-group-amendments.md` (`### Remove`, held sections, refresh lines), `docs/reference/02-cli-commands-and-verbs.md` (`aapp group refresh`), `docs/reference/08-output-json.md` (its JSON), `docs/reference/09-event-telemetry.md` (`refresh` among the `pre-group` / `post-group` words), `CHEATSHEET.md`, `templates/skills/aapp-done/SKILL.md` (a stale section: `aapp group refresh` in place of `aapp amend decision`).
- [ ] Task 3.2: `ARCHITECTURE.md` (*Plan Groups*) and `.agents/CODEMAP.md` (`AAPP::GroupDocs`, `AAPP::Doc::Group`, `AAPP::Doc::Ledger`, `AAPP::Git::Tree`).
- [ ] Task 3.3: Full suite (`./aapp test strict quiet`); log every finding outside the Target Files as an issue (`aapp issue log`).

---

## 💥 4. Blast Radius & System Boundaries

### 📂 Target Files (Modifications & Additions)
- [ ] `lib/AAPP/Doc/Group.pm` -> `docs_sections`, `docs_removals`, `set_docs_base`; refresh lines added and closed.
- [ ] `lib/AAPP/Doc/Ledger.pm` -> `refresh_parse`, `refresh_render`, the `U` series.
- [ ] `lib/AAPP/Git/Tree.pm` -> `merge_file`.
- [ ] `lib/AAPP/GroupDocs.pm` -> Through `Doc::Group`; base line with its commit; removals; held headings; the three-way merge.
- [ ] `lib/AAPP/Plan.pm` -> `group_stamp`, `group_docs_drift`, `group_done_check`, `group_done_docs`, `group_done_codemap`, `ig_run`: removals, refresh lines, the open-line gate.
- [ ] `lib/AAPP/Runner/Group.pm` -> The `refresh` word.
- [ ] `NEW FILE` -> `lib/AAPP/Runner/Group/Refresh.pm` -> `aapp group refresh <gid>`.
- [ ] `lib/AAPP/Runner/Group/Check.pm` -> Open refresh lines and stale bases.
- [ ] `lib/AAPP/Runner/Status.pm` -> Open refresh lines under their group.
- [ ] `templates/documents/group-template.md` -> An empty `### Remove`.
- [ ] `templates/skills/aapp-done/SKILL.md` -> A stale section is refreshed with `aapp group refresh`.
- [ ] `lib/docs/core/doc_group.md` -> Its new tests.
- [ ] `lib/docs/core/doc_ledger.md` -> The refresh line test.
- [ ] `lib/docs/core/git.md` -> The `merge_file` test.
- [ ] `lib/docs/core/group_docs.md` -> Its new tests.
- [ ] `lib/docs/verbs/plan.md` -> The base lines' commits.
- [ ] `lib/docs/verbs/group.md` -> `refresh`, the refresh lines at `done`, `check`.
- [ ] `lib/docs/verbs/status.md` -> The refresh line of the briefing.
- [ ] `t/core/doc_group.t` -> The plan's side for GroupDocs; refresh lines.
- [ ] `t/core/doc_ledger.t` -> The refresh line.
- [ ] `t/core/git/tree.t` -> `merge_file`.
- [ ] `t/core/group_docs.t` -> Removals, held headings, the base line's commit.
- [ ] `t/verb/plan/commit.t` -> The base lines' commits.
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
- [ ] `t/verb/plan/commit.t` -> The base lines' commits.
- [ ] `t/verb/group.t` -> Refresh.
- [ ] `t/verb/status.t` -> The open refresh line.

### 🛑 Out of Bounds (Do Not Touch)
- [ ] `lib/AAPP/Hooks/WriteGuard.pm` -> The write guard is unchanged.
- [ ] `lib/AAPP/Hooks/PreCommit.pm` -> The design lock is unchanged: a refresh passes it with its Decisions lines.

---

## ❓ 5. Open Questions (Optional / Gate)
* [x] **Question 1 (heading match):** a `### Remove` line names the heading by name only, glyph stripped, as the kit finds sections today. Decided 2026-11-19.
* [x] **Question 2 (two groups holding one section):** no gate at `start`: the landing group's `done` writes a refresh line into each group holding a heading it changed or removed, and that group resolves it with `aapp group refresh <gid>` (three-way merge, markers on conflict); its `done` waits for open lines (§2.2). Decided 2026-11-19.
* [x] **Question 3 (order):** P-175 comes after P-228 and P-227 and builds on `AAPP::Doc::Group`, `AAPP::Doc::Ledger` and `heading_section` / `heading_replace`. Decided 2026-12-18.
* [x] **Question 4 (refresh series):** refresh lines are `U<n>` (update); `F<n>` stays the review findings'. Decided 2026-12-18.
* [ ] **Question 5 (how a refresh passes the design lock):** `aapp plan commit` refuses design edits of a group in development, so it cannot commit a resolved conflict. Proposed in §2.2: `aapp group refresh` is the only writer → it adds a Decisions line per changed section (no `R<n>` approval; a `pre-group` gate can refuse it), leaves a conflict uncommitted for the person, commits it when run again, and also takes stale sections without a `U<n>` line.

---

## 📦 6. Change Log & Refinement History
* **2026-12-20:** Checked against develop after P-227: refresh commits through Decisions lines and leaves a conflict uncommitted (Q5); refresh lines written after the landing; CODEMAP bases on the `agents` branch; removals matched by level and name; `check` reads the parent; the plan commit module leaves the targets, the done skill joins them.
* **2026-12-18:** Refined against develop after P-234 and the P-228 / P-227 designs: GroupDocs reads the plan through `Doc::Group` (`docs_sections`, `docs_removals`, `set_docs_base`); refresh lines `U<n>` in `Doc::Ledger`; `merge_file` in `AAPP::Git::Tree`; the done flow through `AAPP::Plan`; the template path; one task per command with its tests; the reference pages.
* **2026-11-19:** Q2: refresh lines written at a group's landing, closed by `aapp group refresh`; base lines record their parent commit.
* **2026-11-19:** Drafted for #248: `### Remove` list; sections held by a group in development; Q1–Q3 open.
<!-- An implementation review adds `## 🔍 7. Implementation Review` (findings, `aapp review flag`) and
     `## 🧩 8. Review Fixes` (the implementer's answers, `aapp review fix`) here, written on first use.
     Neither is written by hand; `aapp review check <id>` lists what is still open (exit 1), so a
     `pre-done` gate can refuse a plan with open findings or unticked fixes. -->
