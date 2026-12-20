# 🗺️ Plan P-175: Group Docs Removals And Overlap
* **Created:** 2026-11-19
* **Last Refined:** 2026-12-20
* **Target Issue:** #248
* **Plan ID:** P-175
* **Changelog:** Changed: a group plan names the ARCHITECTURE.md and CODEMAP.md sections it removes, and a group whose sections another group's landing changed is told to refresh them
* **Commit Mode:** microcommits
* **Changelog Mode:** plan
* **Status:** ⚡ In Development
* **Base:** `4f74a7f1` (develop)
* **Worktree:** .workspace/P175 (plan/P175-group-docs-removals-and-overlap)
* **Commits:** `8e4a31d3`, `e80ad960`, `bd0fcd2b`, `a6c1e1ba`, `3c127dfb`, `636dddba`, `463fa861`, `fd178c7f`, `415c129e`, `9242d012`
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
A group plan's `## Architecture & Codemap` holds whole sections of `ARCHITECTURE.md` and `.agents/CODEMAP.md`; the group's `done` replaces each by its heading, guarded by a checksum base line (`AAPP::GroupDocs`, called from `AAPP::Plan`'s `group_stamp`, `group_done_check`, `group_done_docs` and `group_done_codemap`). Three gaps:
1. **Nothing can be removed (#248).** A section is matched by heading only: a renamed heading is stamped `new` and added beside the old one, and a section a group makes stale (it names a deleted module) has no way out. The kit cannot know which sections a change makes stale; the plan can say so.
2. **Two groups can take over the same section.** A group in development holds its sections only through its base lines: a second group taking over the same heading learns it at its own `done`, when the first group's landing changed the section and its base no longer matches.
3. **GroupDocs parses the group plan itself** (`_split`, its base-line read, `_group_id`), beside `AAPP::Doc::Group`.

**Goal:** the group plan names the sections it removes, checked and applied like the ones it replaces; a group whose sections another group's landing changed gets a ledger line at that landing and refreshes them with one command; and `AAPP::GroupDocs` reads the group plan only through `AAPP::Doc::Group`. Runs after P-228 (fence items, `heading_section` / `heading_replace`) and P-227 (`Doc::Head`, `Doc::Ledger`).

---

## 2. Technical Blueprint

### 2.1 The `### Remove` list
Under `## Architecture & Codemap`, after the file subsections and before `<!-- AAPP-GROUP-SPEC:END -->` (members read the removals with the sections), an optional `### Remove` subsection lists one section per line, each with its base line above it:
```markdown
### Remove
<!-- aapp-base: <commit> <checksum> -->
- `ARCHITECTURE.md` · § ## Plan State: Derived, Not Maintained
<!-- aapp-base: <commit> <checksum> -->
- `.agents/CODEMAP.md` · § ### 🧪 Unified Test Runner Orchestrator (`lib/AAPP/Runner/Test.pm`)
```
- **The line:** the file in backticks, ` · § `, then the rest of the line: the heading with its `#` marks, as the ledger writes headings (no backticks around it: CODEMAP headings hold their own). Parsed by its first separator, in `AAPP::Doc::Group`.
- **A line it cannot read** (another file name, no heading) is refused at stamping, naming the line; nothing is skipped silently.
- **The match:** the file's heading line equal to the one given, else the one of the same level and name (glyph and number stripped, `AAPP::Doc::heading`); two of those are refused as ambiguous. A heading line the plan itself takes over is never a removal's match, so a repeated `done` does not delete what it just wrote. A taken-over section is matched as today, by its whole heading line.
- **Stamping:** `aapp plan commit` (`AAPP::Plan::group_stamp` → `AAPP::GroupDocs::group_docs_stamp`) gives a removal line without a base line one, as it does a taken-over section (§2.2). A heading the file does not hold is refused: a removal names an existing section.
- **At `done`:** `group_docs_check` checks each removal like a replacement (a changed section refuses). `group_docs_apply` runs the removals first, then the replacements and additions; a removal deletes the section with its subsections (`AAPP::Doc::heading_replace` with an empty body) and reports `removed: <heading>`. A section already gone is a notice, not a refusal. A file with removals only (`No changes.` under its heading) is applied too.
- **A rename** is two lines of the plan: the old heading under `### Remove`, the new section under its file; a new glyph or number is a rename too. No heading is guessed.
- **One section, one fate**, checked at stamping against the parent's file. Refused: the same heading line taken over and removed; a removal inside a taken-over section; a taken-over section inside a removed one; a taken-over section inside another.

### 2.2 Sections held by a group in development, and their refresh
**Held sections.** Every heading under the group's file subsections and its `### Remove` list, from `start` until its `done` or `abort`. One function in `AAPP::GroupDocs` lists them, keyed by file, level and name.

**The base line** records its commit: `<!-- aapp-base: <commit> <checksum> -->`, the full id of the commit the section was read from and its checksum there; a new section keeps `<!-- aapp-base: new -->`. A base line that does not parse counts as none.
- `ARCHITECTURE.md` is read at the group's parent branch (`<commit>:ARCHITECTURE.md`).
- `.agents/CODEMAP.md` is read at the tip of the `agents` branch (`<commit>:CODEMAP.md` in `.agents`), never from the working file: stamping, `check`, `done`'s check and `refresh` all read the same text. A group's `done` refuses while `.agents/CODEMAP.md` has uncommitted changes, before anything lands.
- `group_docs_stamp($plan, $key, $doc, $commit)` is given the commit of the text it stamps from.

**Stale** is one rule, used by `check`, `done` and `refresh`: in the group plan as committed (`HEAD` of `.plans`), the section's base no longer matches the file at the parent (the checksum differs, a `new` heading exists now, or a based one is gone). A removal whose section is gone is not stale. The commit only serves to read the base text again.

**Refresh lines** are a series of the Amendments Ledger, `U<n>` (update), under `### Refreshes`: `` - **U<n>** <date> · `<file>` · § <heading> · changed by P-<id> (`<commit>`) — open `` (`removed by` when the section is gone).
- Parser and renderer are `AAPP::Doc::Ledger`'s (`refresh_parse`, `refresh_render`; `%LEDGER_SERIES` gains `U`, no ranges). The file is read from the left, the state (last ` — `) and the cause (last ` · `) from the right: a heading may hold both signs.
- They are written, numbered and closed by the kit's ledger functions (`AAPP::Plan::ledger_append`, `ledger_next`, `AAPP::State::amend_refreshes`), which make a missing ledger section. `### Refreshes` is made with the first refresh line only: no other ledger write adds it.

**Notification at landing.** Once a group's `done` has landed (`AAPP::Plan::ig_run`, after `group_done_codemap`), every other group in development gets one `U<n>` line per held section that is stale now and whose text this landing changed:
- Changed is read by comparing the section before and after: `ARCHITECTURE.md` at the parent's old tip (`parent_old`) and its new one, for the groups with the same parent branch only; `.agents/CODEMAP.md` at the tip of the `agents` branch before and after `group_done_codemap`, for every group. A section inside a replaced or removed one is found the same way; a CODEMAP landing that failed, an unchanged section and older drift give no line.
- `<commit>` is the file's own: the parent's new tip, or the `agents` commit.
- A section with an open line gets no second one. A retry that lands nothing writes none: the stale rule still finds the section.
- The lines of one group are one plans commit, under that group's ledger lock. A group plan with uncommitted changes, a held lock or a failed commit is a notice; the landed `done` never fails for it.

**`aapp group refresh <gid>`** (`AAPP::Runner::Group::Refresh`, a word of the `group` noun between `pre-group` and `post-group`), for a group ⚡ In Development, from a checkout bound to the group or a member (`owner_check`, as `aapp amend decision`) and under the same ledger lock (`amend/<group plan>`). Before start it refuses, naming `aapp plan commit`.
1. The stale sections are listed from the committed plan. Any change of the plan on disk against the committed one outside their entries (the section or `### Remove` line, its base line, `No changes.` under its file) is refused before anything is written, naming where it is: another section, the header, §1, §3, §5 or the ledger would otherwise slip into this commit. A design edit goes through `aapp amend decision`. Deleting a base line opens nothing.
2. Each stale section is then read in the plan as it is on disk:
   - **conflict markers are left:** it waits for the person, also when the parent moved meanwhile: nothing is merged on top of markers;
   - **its base line is older than the parent, without markers:** a three-way merge (`git merge-file` through `AAPP::Git::Tree::merge_file`, `NEW`) of the text at its base line's commit, the parent's text and the plan's text. The result and the new base line go into the plan, with conflict markers when it does not merge;
   - **its base line is the parent's, without markers:** it is settled (a merge made by an earlier run);
   - **its base line, or the whole entry, was deleted by the person:** it is settled by hand; a section still there gets its new base (`new` when the file lacks the heading).
3. **By hand** are the cases a merge cannot decide: the section is gone from the file, a `new` section is there now, the base commit is unreachable, or the section of a `### Remove` line changed (its new text would be deleted unread). `refresh` names each with what to do: update the section and delete its base line, or delete the entry; for a removal, deleting the base line confirms it.
4. While one section waits, nothing is committed: the merged texts stay in the group plan, as `aapp group merge` leaves its conflict, and the refusal names every waiting section. The person settles them and runs `refresh` again. Until then the kit refuses other ledger writes to that group plan, as it does for any uncommitted edit.
5. With every section settled, one plans commit holds the texts, their base lines, one Decisions line per section or `### Remove` line changed or deleted against the committed plan, and the closed `U<n>` lines (`— refreshed`). The Decisions line carries the heading with its glyph, as the design lock compares it; its reason is `refreshed: changed by P-<id>`, or `refreshed from <branch> (<commit>)` without a `U<n>` line. The commit passes `{ approved => 1 }`, as `aapp amend decision`.
6. Every open `U<n>` line whose section is no longer stale, or no longer held, is closed, also when nothing needed a merge (the change was reverted, or `aapp amend decision` updated the section): no line can keep `done` waiting for good.

**`AAPP::Git::Tree::merge_file`** tells clean (exit 0), conflict (1 to 127) and error (above) apart, and labels the sides with the group's id, `base` and the parent's branch.

**The design lock** (`AAPP::Hooks::PreCommit`) compares a group's Architecture & Codemap per entry: each fenced section and each `### Remove` line, keyed by file and heading, changes, appears or goes only with a Decisions line naming its heading. `No changes.` and the `### Remove` heading appearing or going with the entries of their subsection is no violation; other text outside the entries stays refused. Today every `### Remove` edit would be refused, and the same heading in both files counts once.

**Gates.** A group's `done` refuses while a `U<n>` line is open or a section is stale. `aapp group check <gid>` reports both (kinds `refresh` and `drift`), read against the group's parent as `done` does, not against its feature branch. The messages of `group_docs_apply` name `aapp group refresh <gid>` for a group in development, and before start: delete the base line, then `aapp plan commit` (a frozen group goes back to Refining first). A section without a base line gives that one message only.

**Shown and reported.**
- `aapp status` shows a group's open refresh lines under it, naming `aapp group refresh <gid>`; its JSON plan record gets `refreshes`, the number of open lines (`null` for a plan that is no group). The next action does not change.
- `aapp group refresh` JSON: `group`, `refreshed`, `waiting` (lists of `{file, heading}`; `waiting` is in the error document while one waits), `closed` (a list of `U<n>`) and `commit` (`""` when nothing changed). `payload_keys`: `group`, `commit`.

**One opener, one closer:** a group's `done` opens refresh lines, `aapp group refresh` closes them; `aapp plan commit` writes no ledger line.

### 2.3 GroupDocs reads the plan through `AAPP::Doc::Group`
- `AAPP::GroupDocs` keeps all the group-docs logic (stamping, checks, applying, held sections, the stale rule, refresh), and never parses the group plan: `_split`, its base-line read and `_group_id` leave.
- `AAPP::Doc::Group` gives it the plan's side:
  - `docs_sections($file)`: the fenced sections under `### <file>`, each `{ heading, lines, base }` (the fence item of P-228, its base line's value);
  - `docs_removals()`: the `### Remove` lines, each `{ file, heading, base }`, and the lines it cannot read;
  - `set_docs_section($file, $heading, \@lines)`: a section's text inside its fence;
  - `set_docs_base($file, $heading, $base)`: the base line above that section or removal line.
- The group id comes from `header('Plan ID')` (P-227). The files' sections are read and written with `AAPP::Doc::heading_section` / `heading_replace` (P-228).
- `group_done_codemap` commits only when something is staged, as `group_done_docs` does: a removal already gone, or unchanged sections on a retry, leave nothing to commit.

### 🔄 Migration & Compatibility Strategy
- **Compatibility Mode**: `Clean Break`
- **Fallback Inventory**: `None (Clean Break)` — a group plan without `### Remove` removes nothing, as today. A base line that does not parse counts as none and is stamped again; no group in `current/` holds one today.

---

## 🔨 3. Implementation Steps & Execution Checklist

### 🧪 Required Tests (Failure & Boundary Assertions)
> Test assertions that must fail before implementation and pass upon completion. Format: `path::test_name -> asserts <condition>`

Task 1.1
- [x] `t/core/doc_group.t::test_docs_sections_by_file` -> `docs_sections` gives each fenced section under its file with its heading and base; `No changes.` gives none
- [x] `t/core/doc_group.t::test_docs_removals_parse` -> `docs_removals` reads each `### Remove` line with its file, its heading (backticks and ` · ` in it kept) and its base; an unknown file or a line without a heading is given as unreadable
- [x] `t/core/doc_group.t::test_set_docs_base_writes_above` -> `set_docs_base` writes or replaces the base line above a section and above a removal line; a save keeps the rest byte-identical
- [x] `t/core/doc_group.t::test_set_docs_section_replaces_fence_body` -> `set_docs_section` writes the text inside the fence; fence, base line and other sections stay byte-identical

Task 1.2
- [x] `t/core/doc_ledger.t::test_refresh_line_round_trip` -> a `U<n>` line, open, refreshed, `changed by` and `removed by`, a heading holding backticks, ` · ` and ` — `, parses and renders back unchanged
- [x] `t/verb/group.t::test_refresh_line_makes_missing_ledger` -> a refresh line written to a group plan without an Amendments Ledger makes the section and `### Refreshes`, numbered `U1`; the next is `U2`; a request or a decision never adds `### Refreshes`

Task 1.3
- [x] `t/core/git/tree.t::test_merge_file_clean_and_conflict` -> `merge_file` merges three texts, clean or with labelled conflict markers, and tells clean, conflict and a git error apart

Task 1.4
- [x] `t/core/group_docs.t::test_base_line_records_commit` -> stamping records `<commit> <checksum>` above a taken-over section and `new` above an added one
- [x] `t/core/group_docs.t::test_removal_stamped_and_applied` -> a removal is stamped, then deleted with its subsections at apply, reported `removed:`
- [x] `t/core/group_docs.t::test_removal_refused_when_changed` -> a removal whose section changed since its base refuses
- [x] `t/core/group_docs.t::test_removal_absent_is_notice` -> a removal whose section is already gone is a notice
- [x] `t/core/group_docs.t::test_removal_of_missing_heading_refused` -> stamping a removal of a heading the file lacks, or holds twice, refuses
- [x] `t/core/group_docs.t::test_removal_matched_by_name` -> a removal finds the exact heading line first, else the one of the same level and name; `## X` never finds `### X`; a heading the plan takes over is never matched
- [x] `t/core/group_docs.t::test_unreadable_removal_refused` -> stamping refuses a `### Remove` line with an unknown file, naming the line
- [x] `t/core/group_docs.t::test_rename_by_glyph_or_number` -> the old heading removed and the new one added in one plan apply in order, and applying again changes nothing
- [x] `t/core/group_docs.t::test_removals_only_file_applied` -> a file marked `No changes.` with a `### Remove` line is applied
- [x] `t/core/group_docs.t::test_one_section_one_fate` -> stamping refuses the same heading line taken over and removed, a removal inside a taken-over section, a taken-over section inside a removed one, and one inside another
- [x] `t/core/group_docs.t::test_unparsed_base_line_restamped` -> a base line that does not parse counts as none and is replaced at stamping
- [x] `t/core/group_docs.t::test_held_headings` -> the held sections of a group are its sections and its removals, keyed by file, level and name
- [x] `t/core/group_docs.t::test_refusal_names_command_by_status` -> a stale section names `aapp group refresh <gid>` in development and `aapp plan commit` before start; a section without a base line gives one message

Task 1.5
- [x] `t/core/pre-commit.t::test_remove_lines_lock` -> in a group in development a `### Remove` line changes or goes only with a Decisions line naming its heading; a deleted fenced section too
- [x] `t/core/pre-commit.t::test_lock_keys_sections_by_file` -> the same heading under both files is compared per file
- [x] `t/core/pre-commit.t::test_no_changes_line_follows_entries` -> `No changes.` replacing a deleted last section passes with its Decisions line; other text outside the entries is refused

Task 2.1
- [x] `t/verb/plan/commit.t::test_group_base_lines_record_their_commit` -> `plan commit` stamps `ARCHITECTURE.md` sections with a commit of the parent branch and `.agents/CODEMAP.md` sections with a commit of the `agents` branch, an uncommitted edit of the file left out; a removal of a missing heading refuses, nothing committed

Task 2.2
- [x] `t/verb/group.t::test_done_writes_refresh_lines` -> a landed group's `done` writes a `U<n>` line into another group in development whose held section it changed, also one inside a replaced or removed section; `removed by` when it is gone; each with its file's own commit; a group not in development gets none
- [x] `t/verb/group.t::test_done_refresh_lines_same_parent_only` -> a changed `ARCHITECTURE.md` section gives no line to a group with another parent branch; a changed `.agents/CODEMAP.md` section does
- [x] `t/verb/group.t::test_done_no_line_for_older_drift` -> a section stale before the landing, or CODEMAP sections that did not apply, give no line
- [x] `t/verb/group.t::test_done_refresh_lines_once` -> a section with an open line gets no second one; a removal both groups make gets none
- [x] `t/verb/group.t::test_done_stands_when_other_group_is_busy` -> a group plan with uncommitted changes or a held ledger lock gives a notice; the landed `done` succeeds
- [x] `t/verb/group.t::test_done_failed_leaves_no_refresh_line` -> a `done` refused by its `pre-done` gate writes no line into another group
- [x] `t/verb/group.t::test_done_refused_while_refresh_open` -> a group's `done` refuses while it has an open `U<n>` line or a stale section, naming `aapp group refresh <gid>`
- [x] `t/verb/group.t::test_done_refused_on_uncommitted_codemap` -> uncommitted changes of `.agents/CODEMAP.md` refuse the `done`, nothing landed
- [x] `t/verb/group.t::test_done_codemap_nothing_to_commit` -> a CODEMAP removal already gone lands without a commit and without an error

Task 2.3
- [x] `t/verb/group.t::test_refresh_clean_merge` -> with the kit's hooks installed, `group refresh` merges a cleanly changed section, writes its new base line and Decisions line and closes the `U<n>` line, in one plans commit
- [x] `t/verb/group.t::test_refresh_without_line` -> a stale section no landing announced is refreshed the same way, its Decisions line naming the branch and commit
- [x] `t/verb/group.t::test_refresh_conflict_then_resolved` -> a conflict leaves its markers in the group plan, nothing committed, a clean section merged beside it; `refresh` refuses while markers are left, and commits both once they are resolved
- [x] `t/verb/group.t::test_refresh_parent_moves_meanwhile` -> the parent changing the section again between two runs is merged in, not skipped; with conflict markers still left, nothing is merged on top of them
- [x] `t/verb/group.t::test_refresh_removed_section` -> a section removed from the file is named, nothing committed; kept (its base line deleted) it is stamped `new`, deleted it leaves the plan with its Decisions line, and either way the `U<n>` line closes
- [x] `t/verb/group.t::test_refresh_stale_removal_confirmed` -> a `### Remove` line whose section changed is named and not stamped; its base line deleted confirms it, the line deleted keeps the section
- [x] `t/verb/group.t::test_refresh_unreachable_base_refused` -> a base commit git cannot find refuses, naming the section; with the base line deleted, `refresh` stamps and commits it
- [x] `t/verb/group.t::test_refresh_other_edit_refused` -> an edited section that is not stale in the committed plan is refused, also with its base line deleted; so is an edit of the header, §1, §3 or §5; nothing written
- [x] `t/verb/group.t::test_refresh_closes_settled_lines` -> an open line whose section matches again, or is no longer held, is closed with nothing to merge
- [x] `t/verb/group.t::test_refresh_owner_and_lock` -> `refresh` refuses from a checkout not bound to the group, and while the group's ledger lock is held
- [x] `t/verb/group.t::test_refresh_before_start_refused` -> a group not in development is refused, naming `aapp plan commit`
- [x] `t/verb/group.t::test_refresh_json_and_events` -> the JSON fields, the error document with `waiting`, and the `pre-group` / `post-group` payload of `refresh`

Task 2.4
- [x] `t/verb/group.t::test_check_reports_refresh_and_stale_base` -> `group check` reports open refresh lines (kind `refresh`) and sections (kind `drift`) whose base no longer matches the parent, which its feature branch does not hold yet

Task 2.5
- [x] `t/verb/status.t::test_status_shows_open_refresh` -> `aapp status` shows a group's open refresh line under it, naming `aapp group refresh <gid>`; the JSON record has `refreshes`, `null` for a plan

Altered: the tests of `t/core/group_docs.t` and `t/verb/group.t` whose base lines hold a checksum alone (the commit is added); `t/core/group_docs.t::test_changed_section_refuses` (the refusal names `aapp group refresh`); `t/verb/group.t::test_template_delimiter_and_commands` (`### Remove` before the delimiter). Checked unchanged: the other tests of `t/core/group_docs.t`, `t/core/doc_group.t` and `t/verb/group.t`; `t/verb/amend.t::test_amend_decision_stamps_its_section`; `t/core/pre-commit.t`'s design-lock tests (the Architecture & Codemap fences).

### Phase 1: Libraries
- [x] Task 1.1: `AAPP::Doc::Group`: `docs_sections`, `docs_removals`, `set_docs_section`, `set_docs_base` (§2.3). Tests: Required Tests, Task 1.1; contract `lib/docs/core/doc_group.md`.
- [x] Task 1.2: `AAPP::Doc::Ledger`: `refresh_parse`, `refresh_render`, `U` in `%LEDGER_SERIES`; `AAPP::State::amend_refreshes`; `U` in `AAPP::Plan`'s `ledger_append` and `ledger_next`, and a line closed (§2.2). Tests: Required Tests, Task 1.2; contracts `lib/docs/core/doc_ledger.md`, `lib/docs/verbs/group.md`.
- [x] Task 1.3: `AAPP::Git::Tree::merge_file`. Tests: Required Tests, Task 1.3; contract `lib/docs/core/git.md`.
- [x] Task 1.4: `AAPP::GroupDocs` through `AAPP::Doc::Group` (§2.3), its plan readers removed; the `<commit> <checksum>` base line; removals stamped, checked and applied (§2.1); the held sections, the stale rule and one section's three-way merge (§2.2). Tests: Required Tests, Task 1.4; contract `lib/docs/core/group_docs.md`.
- [x] Task 1.5: `AAPP::Hooks::PreCommit`: the design lock per entry, `### Remove` lines included (§2.2). Tests: Required Tests, Task 1.5; contract `lib/docs/core/pre-commit.md`.

### Phase 2: Commands, one task each
- [x] Task 2.1: `aapp plan commit`: `AAPP::Plan::group_stamp` stamps removals and the commit, `.agents/CODEMAP.md` from the `agents` branch. Tests: Required Tests, Task 2.1; contract `lib/docs/verbs/plan.md`.
- [x] Task 2.2: `aapp group done`: `AAPP::Plan::group_done_docs` / `group_done_codemap` apply removals; `ig_run` writes the refresh lines into the other groups in development once landed; `group_done_check` refuses on its own open lines, stale sections and an uncommitted `.agents/CODEMAP.md`. Tests: Required Tests, Task 2.2; contract `lib/docs/verbs/group.md`.
- [x] Task 2.3: `aapp group refresh <gid>` (`lib/AAPP/Runner/Group/Refresh.pm`, the word in `Runner/Group.pm`'s `@WORDS` and `@NOUN_EVENTS`). Tests: Required Tests, Task 2.3; contract `lib/docs/verbs/group.md`.
- [x] Task 2.4: `aapp group check`: open refresh lines and stale bases, read against the group's parent. Tests: Required Tests, Task 2.4; contract `lib/docs/verbs/group.md`.
- [x] Task 2.5: `aapp status`: open refresh lines under their group, `refreshes` in its JSON. Tests: Required Tests, Task 2.5; contract `lib/docs/verbs/status.md`.
- [x] Task 2.6: `templates/documents/group-template.md`: an empty `### Remove` with a one-line explanation under `## Architecture & Codemap`, before `<!-- AAPP-GROUP-SPEC:END -->`; its base line text names `aapp group refresh`.

### Phase 3: Verification & Documentation
- [x] Task 3.1: `docs/reference/16-group-amendments.md` (`### Remove`, held sections, refresh lines), `docs/reference/02-cli-commands-and-verbs.md` (`aapp group refresh`), `docs/reference/08-output-json.md` (its JSON, the `refresh` finding, `plan.refreshes`), `docs/reference/09-event-telemetry.md` (`refresh` among the `pre-group` / `post-group` words), `CHEATSHEET.md`, `templates/skills/aapp-done/SKILL.md` (a stale section: `aapp group refresh` in place of `aapp amend decision`).
- [x] Task 3.2: `ARCHITECTURE.md` (*Plan Groups*) and `.agents/CODEMAP.md` (`AAPP::GroupDocs`, `AAPP::Doc::Group`, `AAPP::Doc::Ledger`, `AAPP::Git::Tree`, `AAPP::Hooks::PreCommit`).
- [x] Task 3.3: Full suite (`./aapp test strict quiet`); log every finding outside the Target Files as an issue (`aapp issue log`).

---

## 💥 4. Blast Radius & System Boundaries

### 📂 Target Files (Modifications & Additions)
- [ ] `lib/AAPP/Doc/Group.pm` -> `docs_sections`, `docs_removals`, `set_docs_section`, `set_docs_base`.
- [ ] `lib/AAPP/Doc/Ledger.pm` -> `refresh_parse`, `refresh_render`, the `U` series.
- [ ] `lib/AAPP/State.pm` -> `amend_refreshes`, the `### Refreshes` heading.
- [ ] `lib/AAPP/Git/Tree.pm` -> `merge_file`.
- [ ] `lib/AAPP/GroupDocs.pm` -> Through `Doc::Group`; base line with its commit; removals; held sections; the stale rule; the three-way merge.
- [ ] `lib/AAPP/Plan.pm` -> `group_stamp`, `group_docs_drift`, `group_done_check`, `group_done_docs`, `group_done_codemap`, `ig_run`, the ledger functions: removals, refresh lines, the gates.
- [ ] `lib/AAPP/Hooks/PreCommit.pm` -> The design lock per entry, `### Remove` lines included.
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
- [ ] `lib/docs/core/pre-commit.md` -> Its new tests.
- [ ] `lib/docs/verbs/plan.md` -> The base lines' commits.
- [ ] `lib/docs/verbs/group.md` -> `refresh` (its usage line too), the refresh lines at `done`, `check`.
- [ ] `lib/docs/verbs/status.md` -> The refresh line of the briefing.
- [ ] `t/core/doc_group.t` -> The plan's side for GroupDocs.
- [ ] `t/core/doc_ledger.t` -> The refresh line.
- [ ] `t/core/git/tree.t` -> `merge_file`.
- [ ] `t/core/group_docs.t` -> Removals, held headings, the base line's commit.
- [ ] `t/core/pre-commit.t` -> The design lock per entry.
- [ ] `t/verb/plan/commit.t` -> The base lines' commits.
- [ ] `t/verb/group.t` -> Refresh lines at `done`, `refresh`, `check`.
- [ ] `t/verb/status.t` -> The open refresh line.
- [ ] `docs/reference/16-group-amendments.md` -> `### Remove`, held sections, refresh lines.
- [ ] `docs/reference/02-cli-commands-and-verbs.md` -> `aapp group refresh`.
- [ ] `docs/reference/08-output-json.md` -> The `refresh` JSON, the `refresh` finding, `plan.refreshes`.
- [ ] `docs/reference/09-event-telemetry.md` -> `refresh` among the `pre-group` / `post-group` words.
- [ ] `CHEATSHEET.md` -> `aapp group refresh`.
- [ ] `ARCHITECTURE.md` -> *Plan Groups*: `### Remove`, held sections, refresh.
- [ ] `.agents/CODEMAP.md` -> The `AAPP::GroupDocs`, `AAPP::Doc::Group`, `AAPP::Doc::Ledger`, `AAPP::Git::Tree` lines.

### 🧪 Required Test Files
- [ ] `t/core/doc_group.t` -> The plan's side for GroupDocs.
- [ ] `t/core/doc_ledger.t` -> The refresh line.
- [ ] `t/core/git/tree.t` -> `merge_file`.
- [ ] `t/core/group_docs.t` -> Removals and held headings.
- [ ] `t/core/pre-commit.t` -> The design lock per entry.
- [ ] `t/verb/plan/commit.t` -> The base lines' commits.
- [ ] `t/verb/group.t` -> Refresh.
- [ ] `t/verb/status.t` -> The open refresh line.

### 🛑 Out of Bounds (Do Not Touch)
- [ ] `lib/AAPP/Hooks/WriteGuard.pm` -> The write guard is unchanged.

### Amendments
- **R1** 2026-12-20 · P-175 · `lib/AAPP/Runner/Amend.pm` · the ledger lock's name comes from AAPP::Plan, shared by amend, done and group refresh — committed

---

## ❓ 5. Open Questions (Optional / Gate)
* [x] **Question 1 (heading match):** a `### Remove` line names the heading by name only, glyph stripped, as the kit finds sections today. Decided 2026-11-19.
* [x] **Question 2 (two groups holding one section):** no gate at `start`: the landing group's `done` writes a refresh line into each group holding a heading it changed or removed, and that group resolves it with `aapp group refresh <gid>` (three-way merge, markers on conflict); its `done` waits for open lines (§2.2). Decided 2026-11-19.
* [x] **Question 3 (order):** P-175 comes after P-228 and P-227 and builds on `AAPP::Doc::Group`, `AAPP::Doc::Ledger` and `heading_section` / `heading_replace`. Decided 2026-12-18.
* [x] **Question 4 (refresh series):** refresh lines are `U<n>` (update); `F<n>` stays the review findings'. Decided 2026-12-18.
* [x] **Question 5 (how a refresh passes the design lock):** `aapp plan commit` refuses design edits of a group in development, so it cannot commit a resolved conflict. `aapp group refresh` is the only writer → it adds a Decisions line per changed section without an `R<n>` approval, for sections stale in the committed plan only; a conflict, and any case a merge cannot decide, waits uncommitted for the person (§2.2). Decided 2026-12-20.

---

## 📦 6. Change Log & Refinement History
* **2026-12-20:** Implemented; R1: `aapp amend` takes the ledger lock through `AAPP::Plan::ledger_lock`.
* **2026-12-20:** Plan activated into ⚡ In Development via start.
* **2026-12-20:** Plan locked and frozen into 🔷 Frozen via freeze.
* **2026-12-20:** Q5 decided; `refresh` looks for conflict markers before any merge and refuses every edit outside the stale sections; `### Refreshes` is made with its first line only.
* **2026-12-20:** Second check, from a design audit: stale is read from the committed plan; stale removals are confirmed by hand; settled refresh lines always close; landings compare sections before and after; the design lock works per entry and joins the targets; headings written with `§`; CODEMAP read from the `agents` branch everywhere; locks, JSON fields and tests added.
* **2026-12-20:** Checked against develop after P-227: refresh commits through Decisions lines and leaves a conflict uncommitted (Q5); refresh lines written after the landing; CODEMAP bases on the `agents` branch; `check` reads the parent; the plan commit module leaves the targets, the done skill joins them.
* **2026-12-18:** Refined against develop after P-234 and the P-228 / P-227 designs: GroupDocs reads the plan through `Doc::Group` (`docs_sections`, `docs_removals`, `set_docs_base`); refresh lines `U<n>` in `Doc::Ledger`; `merge_file` in `AAPP::Git::Tree`; the done flow through `AAPP::Plan`; the template path; one task per command with its tests; the reference pages.
* **2026-11-19:** Q2: refresh lines written at a group's landing, closed by `aapp group refresh`; base lines record their parent commit.
* **2026-11-19:** Drafted for #248: `### Remove` list; sections held by a group in development; Q1–Q3 open.
<!-- An implementation review adds `## 🔍 7. Implementation Review` (findings, `aapp review flag`) and
     `## 🧩 8. Review Fixes` (the implementer's answers, `aapp review fix`) here, written on first use.
     Neither is written by hand; `aapp review check <id>` lists what is still open (exit 1), so a
     `pre-done` gate can refuse a plan with open findings or unticked fixes. -->
