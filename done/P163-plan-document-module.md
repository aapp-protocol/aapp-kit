# 🗺️ Plan P-163: Plan Document Module
* **Created:** 2026-11-15 | **Last Refined:** 2026-11-15
* **Target Issue / Milestone:** none
* **Plan ID:** P-163
* **Changelog:** Changed: one module reads, writes and edits plan documents; sections are found by name, every line format is defined once
* **Commit Mode:** microcommits
* **Changelog Mode:** plan
* **Status:** ✅ Done
* **Also Closes:** #86
* **Base:** `8e6e9dc1` (feature/perl-port-of-the-kit)
* **Worktree:** .workspace/P163 (plan/P163-plan-document-module)
* **Group:** P-111
* **Commits:** `e17df672`, `533b8d8a`, `7e422d0a`, `47fb2dfa`, `510116e4`, `ff43f72a`, `9c08e01f`, `2b09f225`, `7829d487`, `3d4d4343`, `a9a447bc`, `b1102cfb`, `85407435`, `5210e5c6`, `3fbae51a`, `e8b1518e`, `fb122810`, `8980dbc9`, `7e595fd9`, `0f23ff06`, `7483d3be`, `22f6f9b0`, `cb04c6e4`, `5211bea6`, `55516565`, `9c89e8a0`, `f8f5b49b`
<!-- AAPP-PROTOCOL:START v0.9.0 -->
<!-- DO NOT EDIT THIS BLOCK DIRECTLY - IT IS MANAGED BY AAPP INIT. PLACE CUSTOMIZATIONS OUTSIDE. -->
<!-- Status must be exactly ONE of: 🟣 Under Review | 📝 Refining | 🔷 Frozen | ⚡ In Development | 🟥 BLOCKED | ✅ Done
     The pre-commit hook and write-guard read this line. A 🔷 Frozen plan is an approved backlog
     specification. A ⚡ In Development plan enforces the locked blast radius during implementation.
     A plan whose Status says BLOCKED grants no commit rights at all. A ✅ Done plan is archived in
     .plans/done/ and records terminal completion in the archive ledger. -->
<!-- * **Blocked On:** #<num>        <- written by verbs: 'aapp issue hotfix' or 'aapp refine <id> blocked <num>' adds it; 'aapp issue close' removes it -->
<!-- * **Emergency Hotfixes:** #<num> <- append-only, written by 'aapp issue hotfix'; more than aapp.maxEmergencyHotfixes blocks the plan for good -->
<!-- * **Also Closes:** #<n>, #<m>  <- written by 'aapp refine <id> closes <num> [remove]': further issues this plan sorts; 'aapp done' closes them with the plan's commit -->

> ### ⚡ Critical Execution Invariants (Read Before Writing Code)
> 1. **Blast Radius Lock**: You are strictly confined to the files listed under `### 📂 Target Files`. If write-guard refuses an edit, **do NOT bypass it** with shell scripts or sed — ask the user to add the file to Target Files first.
> 2. **Changelog Requirement**: Every commit touching source code **must** update `CHANGELOG.md` (or `.plans/CHANGELOG.md`). Run syntax checks and automated tests *before* updating the changelog.
> 3. **Attribution Trailer**: Respect configured repo attribution (`git config aapp.aiAttribution`: `none | lax | strict | notes`). When operating in `lax` or `strict` mode, AI commits must carry standard emailless semantic trailers (`AI-Agent:`, `AI-Vendor:`, `AI-Model:`). Synthetic emails are forbidden.
> 4. **Plan-Bound Commits**: Commit implementation with `aapp commit "<msg>" [agent <Agent> vendor <Vendor> model <Model>] [note "<text>"]` (or set `AAPP_AGENT_*`) so the plan records its commits. Never stage or commit the plan file yourself — the helper commits it alone. `aapp done` archives only recorded work.
> 5. **Mid-Execution Bugs**:
>    - *Non-blocking* (a bug, gap or stale text, including outside your Target Files): do not fix it; log it as an issue (`aapp issue log <sev> <type> "<symptom>" file <path>…`) and continue your plan.
>    - *Blocking and unrelated to this plan's change* (even in one of your own Target Files): run `aapp issue hotfix "<text>" file <path>…` (add `plan` when it clearly needs its own plan) and stop; it logs the issue, queues it and blocks this plan (in a single checkout it also stashes your uncommitted work in those files). The fix runs in the main checkout (`aapp issue fix next-blocker`).
>    - *Caused by this plan's change, or in code it must rewrite anyway*: that is plan work; fix it here.
> 6. **User Documentation Sync**: If your implementation introduces or alters user-facing behavior, CLI commands/options, configuration flags, or operational workflows, you **must** update documentation in accordance with the locations and conventions defined in `.agents/PROJECT.MD` (e.g. `MANUAL.md`, `README.md`, or `docs/`). End users and adopters must never be left guessing about new or changed system behavior. Documentation files and `.agents/PROJECT.MD` are always-allowed workspace invariants.
> 7. **Architecture & Codemap Sync**: If your implementation introduces new files, functions, CLI verbs, or alters architectural boundaries, you **must** update `ARCHITECTURE.md` and `.agents/CODEMAP.md` (or repo-root `CODEMAP.md`). Both files are always-allowed workspace invariants. A group member (`* **Group:**`) leaves both to its group plan's `## Architecture & Codemap` section, which the group's `done` applies.
> 8. **Fail-Closed Invariant**: Silent fallbacks (`|| true`, `|| pwd`, unchecked defaults, empty catch blocks) are strictly prohibited. Every operation must fail closed with a clear diagnostic unless a fallback is explicitly justified in code comments and registered under §2's Fallback Inventory.
<!-- AAPP-PROTOCOL:END -->

---

## 1. Context & Architectural Goal
- **Scope:** every read, write and edit of a plan document (plan, group plan, mini plan) goes through one generic block layer; this plan adds the plan layout on top of it. P-153 adds the group layout on the same layer. No other kit code opens a plan file or parses its text. Ledgers (`ISSUES.md`, the road maps, `pickup.md`) are not in scope; they get the same treatment in a later plan.
- **Why:** plan text is read and written ad hoc today:
  - section-heading regexes in 16 modules, with at least three different versions of the numbered-heading match (`State.pm`, `Review.pm`, `PreCommit.pm`, `Done.pm`, `Tdd.pm`);
  - 23 hand-written header-field regexes in 7 modules, beside `AAPP::State::plan_field` and `AAPP::Plan::write_plan_field`;
  - two section parsers that disagree: `AAPP::State::plan_section` skips code fences and ends a section at the next numbered heading; `AAPP::Review::_append_to` does neither;
  - sections found by number only: `aapp review flag` wrote P-125's findings into its own `## 📊 7. Test Rewrite Reference`.
- **Aim:** one place to change or maintain the plan format; every caller sees the same parts with the same bounds.
- **Order:** after P-125, before P-147 in P-111's §3; P-152 (template lifecycle) and P-153 (group noun) build on it.
- **Reference:** P-160 (`AAPP::Git`) is the proven pattern: one family, one sub per operation, callers import, a source scan keeps it the only way.

---

## 2. Technical Blueprint

### 2.0 Blocks as lists, and the kinds
- **Lists, not text:** a document is held as blocks, each block its own list of lines; every write and edit is a splice on one block's list. Splicing a list is faster than parsing raw text or `substr`, costs as much as the block (not the file), and leaves every other block as it was.
- **`AAPP::Doc` (parent):** knows nothing of what the lines say. It owns:
  - `read`: slurps the file into a raw list local to `read`; the kind cuts it into blocks by splicing lines off its front (each line moves, none is copied), so the raw list ends empty and is gone when `read` returns; no field keeps it;
  - the forms (§2.1) on a list and its index hash, at any depth;
  - `index_move(\%index, $at, $delta)`: the one headless index mover; it adds `$delta` to every value of the hash at or above `$at` (`>= $at`), knowing nothing of what the keys or values stand for; a delete removes the deleted keys first;
  - `save`: writes the blocks back in order, depth first, to a temporary file renamed over the document (one atomic write; never written in place);
  - `move`: renames a document to a new path and carries its recorded hash (§2.4a);
  - the few basic markdown selectors, with no knowledge of the text inside: heading (level and name), list line, code fence (a line inside a fence matches no selector).
- **`AAPP::Doc::Plan` (`use parent 'AAPP::Doc'`):** the only place that knows what a plan holds:
  - `@headers`: the default headings in their standard order (text and number);
  - `%headers`: each heading found, by name, to its block's order (its position among the blocks of this file, a plan's own sections included); `@blocks[order]` is that block's list;
  - where to cut: the head block and the level-2 blocks; within a block, smaller lists where it pays (a `###` subsection, a list of findings, Target Files entries), each with its own index hash;
  - what each block may hold (header fields, Target Files entries, findings, fix tasks, amendment lines, Commits, Blocked On, Also Closes), each line kind with one parser and one renderer.
- **Later kinds:** P-153's group plan as `AAPP::Doc::Group` (reusing the amendment line kinds); ledgers (`ISSUES.md`, the road maps, `pickup.md`) may follow the same way in a later plan. Until P-153 lands, the group code (`AAPP::GroupDocs`, `Join`, `Amend`) uses `AAPP::Doc` and its selectors directly, with no regex of its own.
- **No cached documents:** a document lives from `read` to `save`; no module keeps one in a package-level cache.

### 2.1 The forms (`AAPP::Doc`)
1. **Read:** `AAPP::Doc::Plan->read($file)` (any kind's `read`) slurps the file and the kind cuts it into blocks (§2.2).
2. **Write:** insert a list (a block, a sub-block, lines) at a position, or append lines at the end of a list.
3. **Edit:** replace a range of a list with new lines, or delete a range.
- **Every form works on one list and its index hash.** After the splice, `index_move` shifts the index hash of that list by the change in length; the lists before and around it are untouched. Inserting or deleting a whole block is the same form one level up: a splice on `@blocks` and `index_move` on `%headers` by one.
- No line numbers across blocks are kept; a line number for a message is counted when needed (the line within its block plus the lengths of the blocks before it).
- A standard document (no field outside the definition in its head block) read and saved with no change is byte-identical, a file without a final newline or with CRLF line endings included.

### 2.2 Indexing and blocks (`AAPP::Doc::Plan`)
- **Headings by name.** `%headers` keys a heading by its name: the text with the decorative glyph and the number removed (`AAPP::Doc`'s heading selector: the glyph through `AAPP::Text::strip_leading_emoji`, then a leading `<n>.`; `AAPP::Text::heading_name` stays as it is for the ledgers). The number is presentation, like the status glyphs. `Implementation Review` and `Review Fixes` are found by name, so a plan's own `## 7.` no longer collides.
- **Every heading found.** `%headers` indexes every level-2 heading actually in the file, defaults and a plan's own; `@headers` gives the order for placing a missing default section. Level-3 names repeat across sections (`Phase 1`), so they are found inside their level-2 block, never in the top-level hash.
- **Blocks.** A section is a level-2 heading and its lines up to the next level-2 heading, cut into its own list at `read`. Every level-2 heading starts a section, a default one or the plan's own; a heading inside a code fence is text (the parent's selector skips it).
- **The title decides the kind.** The name of the level-1 heading, glyph removed, compared by its start (`index`): `Plan P-` (a plan), `Group Plan P-` (P-153's kind), `Issue Fix #` and `Amendment ` (the mini plans). `AAPP::Doc::Plan` holds a field definition for the plan and one for each mini plan kind, so a mini plan's own fields (`Amendment`) are never taken as custom.
- **The head block.** The level-1 heading and every line after it up to the first level-2 heading. It is held as a list of field hashes, `{ name, values, type }`, always in the definition's order, with `%head` (name to position); the protocol block is the last entry, its version as its value.
  - **The definition** (`AAPP::Doc::Plan`, fixed): each field's name (written in bold), type and value kind (one parser and one renderer each). `type` says when a field is printed: `default` always, `group` when the plan is in a group, `when-set` only with a value (Blocked On, Emergency Hotfixes, Also Closes, Worktree).
  - **Parsing with `index` and `substr`, no regexes:** after the level-1 heading, every line with `*` at index 0 is a field line; the name runs from after `* **` to the first `:**`, the value is the rest after it, trimmed (a value may hold `**`). From the first line without `*` at index 0 to the end of the head block is the protocol block.
  - **Created and Last Refined** are two entries; their shared line is cut at the index of ` | `, each part parsed as a field, and the writer joins them with ` | ` instead of a newline. Only this line, marked in the definition, is cut at ` | `. The only such exception.
  - **No comments among the fields:** the Changelog guidance comment leaves the template and every plan (§ Migration); its content is in the refusal of a malformed field and in the rules. The protocol block's body is carried as raw lines; its structure is P-152's.
  - **A field outside the definition** (an adopter's own) leaves the head block: it is kept as raw text, never rewritten, in the custom block.
- **The custom block.** Always last in the document, opened by the marker line `<!-- AAPP-CUSTOM -->`; when its first lines carry no level-2 heading, the writer adds `## Custom project additions`. A field moved there from the head block is appended to it on save. Sections the kit adds (a review's §7/§8, a missing default) are placed before it.
- **Line kinds.** Each kind's parser and renderer come from one definition, so what is written can always be read back. Every fixed form (findings, fixes, amendment lines, Target Files entries, Commits, the head block's fields) is parsed with `index` and `substr` on its fixed separators (` · `, ` — `, ` -> `, ` | `); a regex only where the text needs one (the heading glyph, `AAPP::Text::strip_leading_emoji`). A finding's state is matched from the known states at the end of the line and its file from the slot the verb writes, so a decline reason may contain ` — ` and text may quote `` · `x` · `` without being misread.

### 2.3 Callers
- Every function that reads or writes plan text moves into the family or calls it: the plan accessors in `AAPP::State` (`plan_field`, `header_lines`, `plan_section`, `plan_target_paths`, `amend_requests`, `group_members`, …), the plan writers in `AAPP::Plan` (`write_plan_field`, `change_log_add`, `set_status`, `set_member`, `target_line_add`, `request_set_state`, …), `AAPP::Review`'s section and line handling, `AAPP::MiniPlan`, and the hand-written regexes in the hooks and runners.
- `AAPP::State` reads a plan through `AAPP::Doc::Plan->read` once per process and keeps the values it extracts, not the document. Plan files no longer go through `file_lines`. `save` drops State's entry for the file it wrote, so the next read in the same process sees the change.
- `Done`, `Rename` and `Abort` move plan files through `AAPP::Doc`'s `move`, never `rename()`.
- Group code (`AAPP::GroupDocs`, `Join`, `Amend`) uses `AAPP::Doc`; the group kind itself is P-153's.
- Domain logic stays where it is (what a request means, when a plan is held); only the text handling moves.
- The final list of moved functions comes from Task 1.1's inventory.

### 2.4 Guard
- `t/core/plan_calls.t` scans `lib/`: outside `lib/AAPP/Doc.pm` and `lib/AAPP/Doc/*.pm` (every kind lives there), no module opens a plan file for writing, renames one, or matches plan structure (a `^## ` heading pattern, a `* **Field:**` pattern, a finding, fix, amendment or Target Files line pattern).
- Test fixtures (`lib/AAPP/Tests.pm`, `lib/AAPP/TestRepo.pm`) are outside the scan.

### 2.4a Write check (a local hook handler)
- `AAPP::Doc::save` records a hash of the text it wrote, after the rename, under the `AAPP::Paths` accessor for `.plans/pickup/doc-hashes/` (local, never committed), only for a file under `plans_root()`; a file outside it (the fixtures of `t/core/doc.t`) records none. `move` carries the record to the new path.
- `AAPP::Doc`'s write check hashes each plan file and compares it with the recorded hash; a mismatch means a write outside `save`. One implementation, called by the handler and by the sandbox teardown.
- `examples/hooks/doc-write-check.sample` is a thin handler around it. Registered as a local hook (`git config --add aapp.hook.<event> <script>`), it runs in notify mode on the observers (`post-refine`, `post-start`, `post-done`, `post-draft`, `post-tdd`, `post-abort`, `post-commit`, `post-issue`, `post-land`), after the verb's commit lands; the warning names the verb from `AAPP_EVENT` and the plan from `AAPP_PLAN_FILE`, which every handler receives. No gate: a gate and the observer of the same verb would warn twice. A mismatch is a loud warning, never a refusal. Registering it is the switch; `git config --unset-all aapp.hook.<event>` mutes it, and the script stays in the kit for later work.
- A warning names the plan and, in the kit sandbox, the test file and test, and is appended to `.plans/pickup/doc-gate.log`.
- The kit sandbox registers the handler while this plan is in development and runs the check at teardown (a stray write that is never committed). Until the fixtures go through `save` (Task 3.2) and Task 3.3 removes it, `AAPP::Tests::write_text` records the hash of what it writes under `.plans/`, so every warning left names a `lib/` writer.
- `aapp test file <name>…` runs the named test files and nothing else: a core file when it is named, never the whole core (D9 does not apply). Names match as the `<file>` selector does (`module_matches`). A quick run of one small test at any time; the hunt runs one file per run.

### 2.4b Block order check (`pre-refine` and `freeze`)
- `AAPP::Doc::Plan` holds the rules and the check; `AAPP::Health` runs it as a plan Pair on the plan being committed. `aapp plan commit` runs it at `pre-refine` and `aapp freeze` before it locks; a violation refuses, naming the heading or field and its line. Kit writes pass by construction (`save` renders); the check catches hand edits.
- It runs on the `Plan` kind only: a group plan gets its rules with P-153's kind; a mini plan is not checked (the kit writes it whole).
- **What each line is.** Every line of a plan falls in exactly one class:
  - *Kit field:* in the head block, `*` at index 0, the form `* **<name>:** <value>`, and `<name>` in the kind's definition.
  - *Custom field:* the same form, `<name>` not in the definition.
  - *Stray line:* any other line in the head block between the level-1 heading and the protocol block's marker: a blank line, prose, a comment, a `*` line not of the field form.
  - *Section heading:* a level-2 heading; a default one (its name in `@headers`) or the plan's own (any other name).
  - *Prose:* every other line inside a section (level-3 and deeper headings included); it is the section's content and never classified, except the structured line kinds of known sections, which are parsed.
- The document opens with exactly one level-1 heading, nothing above it.
- Kit fields follow the definition's order, and every `default` field is present; a kit field out of order or missing fails. A misspelled kit field reads as a custom field, so the kit field is missing and the check fails.
- A custom field is not refused: `save` moves it to the custom block.
- A stray line fails. The protocol block's first line is its `AAPP-PROTOCOL:START` marker; a blank line or prose before it is a stray line.
- Default sections appear once each, in `@headers` order; optional ones may be missing. A numbered level-2 heading carries the default name for its number; a plan's own sections carry no number. The custom block is last.
- Structured lines read back through their parsers.

### 2.5 Tests
- `t/core/doc.t`, named by `lib/docs/core/doc.md`: each form on fixture lines, in-process, no repository (§2.1); `index_move` shifts only values at or above its point, at every depth (top-level orders, a sub-block's positions); after every form (inside a block, a sub-block, a section inserted, a section deleted) the index hashes equal a fresh scan and the other lists are untouched; `read` keeps no raw list; `save` writes through a temporary file and a rename; `move` carries the hash record; the selectors skip lines inside code fences; a document read and saved with no change is byte-identical, fixtures without a final newline and with CRLF line endings included.
- `t/core/doc_plan.t`, named by `lib/docs/core/doc_plan.md`: the plan kind (§2.2): a heading found by name whatever its number, a `## 7.` of the plan's own beside `Implementation Review`, level-3 names found inside their block, a missing default section placed by `@headers`, header fields and the protocol block in the head block; the head block as field hashes in definition order, `group` and `when-set` fields printed only when they apply, Created and Last Refined split and joined on ` | `; a field outside the definition moved to the custom block unchanged, `## Custom project additions` added after the marker when no heading follows, kit sections placed before it; the kind taken from the title for each of the four titles, a mini plan's own fields kept in its head block; each rule of the block order check (§2.4b) refusing its fixture and passing a standard plan, a group plan and a mini plan not checked; every plan line kind rendered and parsed back unchanged.
- `t/verb/plan/commit.t` and `t/verb/plan/freeze.t`: a hand edit out of order (a default section moved, a numbered own section, a kit field out of place) is refused, naming it; a standard plan commits and freezes.
- `t/verb/review.t`: the two review misbehaviours fixed by the move get their contract lines in `lib/docs/verbs/review.md`: `flag` on a plan with its own `## 7.` writes under `Implementation Review` and leaves that section untouched; a finding declined with a reason containing ` — ` is still listed by `check`.
- **Libraries first, tests after; the tests are the gate.**
  - While the libraries move (Phase 2), the existing tests keep their assertions; a full green run proves the move changed no output. A test that calls a moved function changes only that call.
  - Then (Phase 3) the tests that assert plan text the kit writes (`t/verb/plan.t`, `t/verb/plan/*.t`, `t/verb/issue.t`, `t/verb/commit.t`, `t/core/plan_states.t`, `t/core/pre-commit.t`, `t/actions/E1.pm`, `E2.pm`, `E6.pm`) build their expected lines and plan fixtures through `AAPP::Doc::Plan`'s renderers, never as literal text, so a layout change is one edit in `AAPP::Doc::Plan`.
  - Every test and test helper that reads, writes or edits a plan file itself (slurp and regex, literal fixture writes, substitutions written back) does it through `AAPP::Doc::Plan`: `read`, the forms, `save`. Besides the files above: `lib/AAPP/TestRepo.pm`, `t/actions/E4.pm`, `t/core/hooks.t`, `t/core/install.t`, `t/core/release.t`, `t/core/write-guard.t`, `t/core/event_telemetry.t`, `t/core/test_repo.t`, `t/verb/companion.t`.
  - `t/core/doc_plan.t` alone keeps literal expectations: it pins the format, so a renderer fault or an unintended layout change still fails.

### 🔄 Migration & Compatibility Strategy
- **Compatibility Mode**: `Clean Break` (Default): every old helper and regex leaves; the known misbehaviours (review sections by number, the two section parsers, decline reasons with ` — `) are fixed in the move.
- **Fallback Inventory**: `None (Clean Break)`
- Plan files on disk keep their format, with one exception: the Changelog guidance comment between the header fields is removed from `templates/plan-template.md` and once from this repository's plans (`current/`, `done/` and `aborted/`) before the reader lands. The reader knows only fields followed by the protocol block.

---

## 🔨 3. Implementation Steps & Execution Checklist

### Phase 1: The module
- [x] Task 1.1: Inventory every plan-text read, write and regex in `lib/` (module, function, part, line kind); settle the moved functions and the export list.
- [x] Task 1.2: The parent, `AAPP::Doc`: read (raw list cut into blocks, then gone), the forms on a list and its index hash, headless `index_move`, atomic `save`, `move`, markdown selectors (§2.0, §2.1); `lib/docs/core/doc.md`; `t/core/doc.t`.
- [x] Task 1.3: The plan kind, `AAPP::Doc::Plan`: `@headers`, `%headers`, the head block as field hashes and its definition, the custom block, where to cut blocks and sub-blocks, line kinds, the block order check (§2.2, §2.4b); `lib/docs/core/doc_plan.md`; `t/core/doc_plan.t` (§2.5).
- [x] Task 1.3a: Remove the Changelog guidance comment from `templates/plan-template.md` and from every plan in this repository's `.plans/current/`, `.plans/done/` and `.plans/aborted/` (§ Migration), before any caller reads through `AAPP::Doc::Plan`. The plans: one `sed` over the three folders, one manual commit in the plans worktree with `--no-verify` (the developer's one-off authorization for this cleanup only).
- [x] Task 1.4: The write check (§2.4a): hash record in `save`, the check in `AAPP::Doc`, `examples/hooks/doc-write-check.sample` registered as a local hook in the kit sandbox, the check at sandbox teardown, `write_text` recording its plan writes; contract lines in `lib/docs/core/doc.md`, tests in `t/core/doc.t` (a write outside `save` warns, never refuses; unregistered, silent).
- [x] Task 1.5: `aapp test file <name>…`: only the named files (a core file when named), never the whole core (§2.4a); contract lines in `lib/docs/verbs/test.md`, tests in `t/verb/test.t`; the `CHEATSHEET.md` row.

### Phase 2: Callers
- [x] Task 2.1: `AAPP::State` and `AAPP::Plan` plan accessors and writers onto the family.
- [x] Task 2.2: Hooks (`PreCommit`, `PostRewrite`) onto the family; `_extract_plan_section` leaves.
- [x] Task 2.3: `AAPP::Review` (sections by name), `AAPP::GroupDocs`, `AAPP::MiniPlan`, `AAPP::Issue`, `AAPP::Pause`, `AAPP::Adoption`.
- [x] Task 2.4: The plan runners, the issue runners, `Commit`, `Offline`, `Status`, `Release`, `Review/Flag`.
- [x] Task 2.5: The tests that call a moved function change that call only, no assertion; `AAPP::Doc` and `AAPP::Doc::Plan` registered in `%LIBRARIES` (`lib/AAPP/Tests.pm`); the review tests of §2.5.
- [x] Task 2.6: `t/core/plan_calls.t` (§2.4).
- [x] Task 2.6a: The block order check wired (§2.4b): the `AAPP::Health` plan Pair, `aapp plan commit` at `pre-refine`, `aapp freeze`; contract lines in `lib/docs/verbs/plan.md` and `lib/docs/verbs/freeze.md`, tests in `t/verb/plan/commit.t` and `t/verb/plan/freeze.t`.
- [x] Task 2.7: The gate: full run green with the existing assertions unchanged; `.plans/pickup/doc-gate.log` names no `lib/` writer; every plan in this repository's `.plans/current/`, `.plans/done/` and `.plans/aborted/` read and saved unchanged byte for byte.

### Phase 3: Tests through the renderers
- [x] Task 3.1: The tests that assert plan text the kit writes build their expected lines and fixtures through `AAPP::Doc::Plan`'s renderers (§2.5); `t/core/doc_plan.t` keeps its literal expectations.
- [x] Task 3.2: The tests and test helpers that read, write or edit plan files themselves do it through `AAPP::Doc::Plan` (`read`, the forms, `save`), never by slurp and regex or literal writes (§2.5).
- [x] Task 3.3: Remove the fixture hash recording from `AAPP::Tests::write_text` (§2.4a): the code, its contract lines and its tests; a search of `lib/AAPP/Tests.pm` finds no hash record outside `AAPP::Doc`.
- [x] Task 3.4: Full run green with the recording gone and no write-check warning: every fixture plan write goes through `save`. The full run's time is recorded before Phase 2 and here, and both go in the Change Log.

### Phase 4: Verification & Documentation
- [x] Task 4.1: Request P-111's `## Architecture & Codemap` lines (`aapp plan amend group P-111 request "<why>" heading "Architecture & Codemap"`): `AAPP::Doc` and its forms, `AAPP::Doc::Plan`, the moved functions.
- [x] Task 4.2: Verify `CHANGELOG.md` updates and run syntax/build checks.
- [x] Task 4.3: Log every finding outside the Target Files as an issue (`aapp issue log`); none stays in chat only.
- [x] Task 4.4: Unregister the handler in the kit sandbox and drop the teardown check; the check and the sample handler stay.

---

## 💥 4. Blast Radius & System Boundaries

### 📂 Target Files (Modifications & Additions)
> **Rule for Execution Agent:** You are strictly forbidden from modifying any files outside of this explicit list without prior human approval.
>
> **Authoring rule:** the **first** `backticked path` on a line is the target. Everything after it is prose — the pre-commit hook ignores it, so naming another file in a description does *not* grant access to it. To add a second file, give it its own line. (`NEW FILE` and similar markers are skipped, so the path after them is used.)
- [ ] `NEW FILE` -> `lib/AAPP/Doc.pm` -> The parent: blocks as lists, the forms, headless `index_move`, atomic `save`, `move`, markdown selectors.
- [ ] `NEW FILE` -> `lib/docs/core/doc.md` -> Contract of the parent; names the `t/core/doc.t` tests.
- [ ] `NEW FILE` -> `t/core/doc.t` -> The forms and rules on fixture text.
- [ ] `NEW FILE` -> `lib/AAPP/Doc/Plan.pm` -> The plan kind: `@headers`, `%headers`, where to cut, plan line kinds.
- [ ] `NEW FILE` -> `lib/docs/core/doc_plan.md` -> Contract of the plan kind; names the `t/core/doc_plan.t` tests.
- [ ] `NEW FILE` -> `t/core/doc_plan.t` -> The plan kind on fixture text.
- [ ] `NEW FILE` -> `lib/docs/core/plan_calls.md` -> Contract of the guard.
- [ ] `NEW FILE` -> `t/core/plan_calls.t` -> Source scan: plan text only in the document modules.
- [ ] `NEW FILE` -> `examples/hooks/doc-write-check.sample` -> Local hook handler around `AAPP::Doc`'s write check (notify mode).
- [ ] `lib/AAPP/Paths.pm` -> Accessor for the hash store and the write-check log.
- [ ] `lib/docs/verbs/test.md` -> `file <name>…` selector and its test lines.
- [ ] `t/verb/test.t` -> `file <name>…` runs the named files only, no core suites.
- [ ] `CHEATSHEET.md` -> `aapp test file <name>…` row.
- [ ] `lib/AAPP/State.pm` -> Plan accessors onto the family.
- [ ] `lib/AAPP/Plan.pm` -> Plan writers onto the family.
- [ ] `lib/AAPP/Review.pm` -> Sections by name; line handling from the family.
- [ ] `lib/AAPP/GroupDocs.pm` -> Group sections through the family.
- [ ] `lib/AAPP/MiniPlan.pm` -> Mini plan text through the family.
- [ ] `lib/AAPP/Issue.pm` -> Plan text through the family.
- [ ] `lib/AAPP/Pause.pm` -> Plan text through the family.
- [ ] `lib/AAPP/Adoption.pm` -> Protocol block through the family.
- [ ] `templates/plan-template.md` -> The Changelog guidance comment between the header fields removed (Task 1.3a); nothing else changes.
- [ ] `lib/AAPP/Health.pm` -> The block order check as a plan Pair (§2.4b); Pair 4's header read through the family.
- [ ] `lib/docs/verbs/plan.md` -> `plan commit` refuses a plan out of order: its test lines.
- [ ] `lib/docs/verbs/freeze.md` -> `freeze` refuses a plan out of order: its test lines.
- [ ] `lib/AAPP/Hooks/PreCommit.pm` -> Section reads through the family; `_extract_plan_section` leaves.
- [ ] `lib/AAPP/Hooks/PostRewrite.pm` -> Plan text through the family.
- [ ] `lib/AAPP/Runner/Commit.pm` -> Plan fields through the family.
- [ ] `lib/AAPP/Runner/Offline.pm` -> Change log through the family.
- [ ] `lib/AAPP/Runner/Status.pm` -> Plan fields and protocol block through the family.
- [ ] `lib/AAPP/Runner/Release.pm` -> Plan fields through the family.
- [ ] `lib/AAPP/Runner/Issue/Fix.pm` -> Plan text through the family.
- [ ] `lib/AAPP/Runner/Issue/Hotfix.pm` -> Plan fields through the family.
- [ ] `lib/AAPP/Runner/Review/Flag.pm` -> Findings through the family.
- [ ] `lib/AAPP/Runner/Plan/Abort.pm` -> Plan text and the move through the family.
- [ ] `lib/AAPP/Runner/Plan/Amend.pm` -> Ledger lines through the family.
- [ ] `lib/AAPP/Runner/Plan/Block.pm` -> Plan fields through the family.
- [ ] `lib/AAPP/Runner/Plan/Closes.pm` -> Plan fields through the family.
- [ ] `lib/AAPP/Runner/Plan/Commit.pm` -> Section diff through the family.
- [ ] `lib/AAPP/Runner/Plan/ConflictCheck.pm` -> Plan fields through the family.
- [ ] `lib/AAPP/Runner/Plan/ConflictFree.pm` -> Plan fields through the family.
- [ ] `lib/AAPP/Runner/Plan/Done.pm` -> Sections and the move through the family.
- [ ] `lib/AAPP/Runner/Plan/Draft.pm` -> Plan text through the family.
- [ ] `lib/AAPP/Runner/Plan/Freeze.pm` -> Plan text through the family.
- [ ] `lib/AAPP/Runner/Plan/FreezeStart.pm` -> Plan text through the family.
- [ ] `lib/AAPP/Runner/Plan/Join.pm` -> Group fields and members through the family.
- [ ] `lib/AAPP/Runner/Plan/Rename.pm` -> Plan text and the move through the family.
- [ ] `lib/AAPP/Runner/Plan/Start.pm` -> Plan fields through the family.
- [ ] `lib/AAPP/Runner/Plan/Status.pm` -> Plan fields through the family.
- [ ] `lib/AAPP/Runner/Plan/Tdd.pm` -> Sections through the family.
- [ ] `lib/AAPP/Runner/Plan/Unblock.pm` -> Plan fields through the family.
- [ ] `t/core/aapp_lib.t` -> Follows the moved accessors.
- [ ] `lib/docs/core/aapp_lib.md` -> Its test lines.
- [ ] `t/core/group_docs.t` -> Follows the moved functions.
- [ ] `lib/docs/core/group_docs.md` -> Its test lines.
- [ ] `t/core/miniplan.t` -> Follows the moved functions.
- [ ] `lib/docs/core/miniplan.md` -> Its test lines.
- [ ] `t/core/plan_resolver.t` -> Follows the moved functions.
- [ ] `lib/docs/core/plan_resolver.md` -> Its test lines.
- [ ] `t/actions/E0.pm` -> Follows the moved functions.
- [ ] `lib/AAPP/Tests.pm` -> `%LIBRARIES` registers `AAPP::Doc` and `AAPP::Doc::Plan` for `lib_call`; the sandbox registers the write-check handler and checks at teardown (Task 1.4), both dropped in Task 4.4; `write_text` records plan hashes until Task 3.3 removes it; the `file` selector runs the named files only, without D9's whole core (Task 1.5).
- [ ] `t/verb/review.t` -> `flag` on a plan with its own `## 7.` writes under `Implementation Review`; a decline reason with ` — ` stays readable.
- [ ] `lib/docs/verbs/review.md` -> Their test lines.
- [ ] `t/verb/plan.t` -> Expected lines, fixtures, plan reads and edits through `AAPP::Doc::Plan` (Tasks 3.1, 3.2).
- [ ] `t/verb/plan/abort.t` -> Expected lines, fixtures, plan reads and edits through `AAPP::Doc::Plan` (Tasks 3.1, 3.2).
- [ ] `t/verb/plan/active.t` -> Expected lines, fixtures, plan reads and edits through `AAPP::Doc::Plan` (Tasks 3.1, 3.2).
- [ ] `t/verb/plan/amend.t` -> Expected lines, fixtures, plan reads and edits through `AAPP::Doc::Plan` (Tasks 3.1, 3.2).
- [ ] `t/verb/plan/block.t` -> Expected lines, fixtures, plan reads and edits through `AAPP::Doc::Plan` (Tasks 3.1, 3.2).
- [ ] `t/verb/plan/closes.t` -> Expected lines, fixtures, plan reads and edits through `AAPP::Doc::Plan` (Tasks 3.1, 3.2).
- [ ] `t/verb/plan/commit.t` -> Expected lines, fixtures, plan reads and edits through `AAPP::Doc::Plan` (Tasks 3.1, 3.2).
- [ ] `t/verb/plan/conflict-check.t` -> Expected lines, fixtures, plan reads and edits through `AAPP::Doc::Plan` (Tasks 3.1, 3.2).
- [ ] `t/verb/plan/conflict-free.t` -> Expected lines, fixtures, plan reads and edits through `AAPP::Doc::Plan` (Tasks 3.1, 3.2).
- [ ] `t/verb/plan/done.t` -> Expected lines, fixtures, plan reads and edits through `AAPP::Doc::Plan` (Tasks 3.1, 3.2).
- [ ] `t/verb/plan/draft.t` -> Expected lines, fixtures, plan reads and edits through `AAPP::Doc::Plan` (Tasks 3.1, 3.2).
- [ ] `t/verb/plan/freeze-start.t` -> Expected lines, fixtures, plan reads and edits through `AAPP::Doc::Plan` (Tasks 3.1, 3.2).
- [ ] `t/verb/plan/freeze.t` -> Expected lines, fixtures, plan reads and edits through `AAPP::Doc::Plan` (Tasks 3.1, 3.2).
- [ ] `t/verb/plan/join.t` -> Expected lines, fixtures, plan reads and edits through `AAPP::Doc::Plan` (Tasks 3.1, 3.2).
- [ ] `t/verb/plan/leave.t` -> Expected lines, fixtures, plan reads and edits through `AAPP::Doc::Plan` (Tasks 3.1, 3.2).
- [ ] `t/verb/plan/queue.t` -> Expected lines, fixtures, plan reads and edits through `AAPP::Doc::Plan` (Tasks 3.1, 3.2).
- [ ] `t/verb/plan/rebase.t` -> Expected lines, fixtures, plan reads and edits through `AAPP::Doc::Plan` (Tasks 3.1, 3.2).
- [ ] `t/verb/plan/rename.t` -> Expected lines, fixtures, plan reads and edits through `AAPP::Doc::Plan` (Tasks 3.1, 3.2).
- [ ] `t/verb/plan/start.t` -> Expected lines, fixtures, plan reads and edits through `AAPP::Doc::Plan` (Tasks 3.1, 3.2).
- [ ] `t/verb/plan/status.t` -> Expected lines, fixtures, plan reads and edits through `AAPP::Doc::Plan` (Tasks 3.1, 3.2).
- [ ] `t/verb/plan/tdd.t` -> Expected lines, fixtures, plan reads and edits through `AAPP::Doc::Plan` (Tasks 3.1, 3.2).
- [ ] `t/verb/plan/unblock.t` -> Expected lines, fixtures, plan reads and edits through `AAPP::Doc::Plan` (Tasks 3.1, 3.2).
- [ ] `t/verb/issue.t` -> Expected lines, fixtures, plan reads and edits through `AAPP::Doc::Plan` (Tasks 3.1, 3.2).
- [ ] `t/verb/commit.t` -> Expected lines, fixtures, plan reads and edits through `AAPP::Doc::Plan` (Tasks 3.1, 3.2).
- [ ] `t/core/plan_states.t` -> Expected lines, fixtures, plan reads and edits through `AAPP::Doc::Plan` (Tasks 3.1, 3.2).
- [ ] `t/core/pre-commit.t` -> Expected lines, fixtures, plan reads and edits through `AAPP::Doc::Plan` (Tasks 3.1, 3.2).
- [ ] `t/actions/E1.pm` -> Expected lines, fixtures, plan reads and edits through `AAPP::Doc::Plan` (Tasks 3.1, 3.2).
- [ ] `t/actions/E2.pm` -> Expected lines, fixtures, plan reads and edits through `AAPP::Doc::Plan` (Tasks 3.1, 3.2).
- [ ] `t/actions/E6.pm` -> Expected lines, fixtures, plan reads and edits through `AAPP::Doc::Plan` (Tasks 3.1, 3.2).
- [ ] `lib/AAPP/TestRepo.pm` -> Seeded plans written through `AAPP::Doc::Plan` (Task 3.2).
- [ ] `t/actions/E4.pm` -> Plan reads through `AAPP::Doc::Plan` (Task 3.2).
- [ ] `t/core/hooks.t` -> Plan reads and fixtures through `AAPP::Doc::Plan` (Task 3.2).
- [ ] `t/core/install.t` -> Plan fixtures through `AAPP::Doc::Plan` (Task 3.2).
- [ ] `t/core/release.t` -> Plan fixtures through `AAPP::Doc::Plan` (Task 3.2).
- [ ] `t/core/write-guard.t` -> Plan fixtures through `AAPP::Doc::Plan` (Task 3.2).
- [ ] `t/core/event_telemetry.t` -> Plan reads and edits through `AAPP::Doc::Plan` (Task 3.2).
- [ ] `t/core/test_repo.t` -> Plan reads through `AAPP::Doc::Plan` (Task 3.2).
- [ ] `t/verb/companion.t` -> Plan fixtures through `AAPP::Doc::Plan` (Task 3.2).
- [x] `examples/hooks/plan-calls-check.sample` -> R254 (by P-163)
- [x] `t/core/issue_id.t` -> R262 (by P-163)
- [x] `t/verb/plan/abort.t` -> R271 (by P-147)
- [x] `t/core/hooks.t` -> R272 (by P-122)

### 🛑 Out of Bounds (Do Not Touch)
- [ ] `lib/AAPP/Git.pm` -> With `lib/AAPP/Git/*.pm`: git stays where P-160 put it.
- [ ] `lib/AAPP/Runner/Init.pm` -> Only places template files; it edits no plan (Q3).

### Amendments
- **DEV-1** 2026-11-16 · §2.4: no t/core/plan_calls.t or its contract; a local pre-done gate handler (examples/hooks/plan-calls-check.sample) scans lib/ once at done, matching plan field and section names from AAPP::Doc::Plan, not bare ^##
- **DEV-2** 2026-11-16 · Task 1.3a: the one-off sed removes every comment among the header fields (the Changelog comment, the group umbrella comment, the amendments-member comment) from current/, done/ and aborted/ plans; P-11 and P-15 left as they are
- **DEV-3** 2026-11-16 · Names and header kinds: AAPP::Doc reads with doc_read and AAPP::Doc::Plan with plan_read (read is a Perl built-in); Aborted and Reason are a second joined pair on one line, cut and joined at ' | ' like Created and Last Refined; AAPP::Doc::Plan holds a header-only definition for group plans until P-153; legacy header orders and the old Kind field are read in file order, saved unchanged, and listed outside Task 2.7's round trip
- **DEV-4** 2026-11-16 · pre-commit.t, write-guard.t, aapp_lib.t keep their hand-edit inputs literal (the shapes the hook, guard and readers must read); standard fixtures go through the renderers (§2.5)
- **DEV-5** 2026-11-17 · Commits field holds shas only: commits_render in AAPP::Doc::Plan is its one writer (Commit, PostRewrite, Done, Plan squash records), the branch dropped from the value and from commits_parse; existing plans' Commits lines lose the branch once; Base keeps its branch (read by plan_base_branch)
- R254 2026-11-17 · `examples/hooks/plan-calls-check.sample` · P-163 §2.4 pre-done scan: the local gate handler scanning lib/ for plan parsing outside AAPP::Doc (by P-163, landed `a040c740`)
- R262 2026-11-17 · `t/core/issue_id.t` · builds a Blocked On line by hand; through field_render and blocked_on_render (Task 3.1) (by P-163, landed `1e248e91`)
- R271 2026-11-18 · `t/verb/plan/abort.t` · Rename test_abort_draft_moves_to_aborted_and_cleans_matrix (F2) (by P-147, landed `0eea67a2`)
- R272 2026-11-19 · `t/core/hooks.t` · Unset aapp.logFile before default test and restore it in test_event_logger_sample (P-122 fallout) (by P-122, landed `12ddb0a5`)

---

## ❓ 5. Open Questions (Optional / Gate)
* [x] **Question 1 (Test scan, before freeze):** scan `t/` for every test that calls a function Task 1.1 moves or parses plan text itself; each file found goes into Target Files, so the move never needs an amendment. **Answer:** yes; scanned 2026-11-15: the tests that call a plan-text function of `AAPP::State`, `AAPP::Plan`, `AAPP::Review`, `AAPP::GroupDocs` or `AAPP::MiniPlan` are `t/core/aapp_lib.t`, `t/core/group_docs.t`, `t/core/miniplan.t`, `t/core/plan_resolver.t` and `t/actions/E0.pm`, all in Target Files; `lib/AAPP/Tests.pm` (`%LIBRARIES`) and `t/verb/review.t` (the fixed review misbehaviours) added; every test asserting plan text the kit writes added as well, for the switch to the renderers (§2.5); `t/core/issue_id.t`, `issue_ledger.t` and `paths.t` call ledger and branch functions only (out of scope).
* [x] **Question 2 (P-153 overlap):** P-153 plans `AAPP::Plan::GroupDoc`, a chapter parser and writer for group plans. Does P-153 build on this family instead, keeping only the group-noun logic? **Answer:** P-153 keeps the group; plans and group plans have different main sections, and only headings, sections and amendments overlap. Both use one parent class, `AAPP::Doc` (read, write, append, replace, delete), each kind inheriting it (§2.0).
* [x] **Question 3 (Template blocks):** `aapp init`'s protocol-block sync (`lib/AAPP/Runner/Init.pm`) edits templates (`plan-template.md`, `AGENTS.md`), not plans. Through the family's protocol-block form as well, or left to the ledger and template plan? **Answer:** no; `aapp init` edits nothing, it only places template files; it stays out of scope.

---

## 📦 6. Change Log & Refinement History
* **2026-11-17:** Plan implementation completed and archived to done/.
* **2026-11-17:** DEV-5: Commits holds hashes only (commits_render its one writer; Base keeps its branch through base_parse/base_render); post-rewrite drops a commit only when it was in the rebased history (ORIG_HEAD); existing plans cleaned once (aebc1f7d); R266–R268 landed; full run 1016 green, 277.2 s wall / 651.6 s cpu.
* **2026-11-16:** R265 applied as D41; #237 logged: the design lock's refusal for a group decision misnames what it wants.
* **2026-11-16:** Phase 4: R265 requests P-111's Architecture & Codemap lines; syntax clean; CHANGELOG.md carries the entry; #236 the only finding outside Target Files.
* **2026-11-16:** Task 4.4: sandbox drops the write-check handler and teardown; full run 322.4 s wall / 720.6 s cpu. Back to back: 288.5 / 681.5 against perl-port's 270.5 / 651.5; the rest is AAPP::Doc::Plan's compile, about 7.5 ms per aapp process.
* **2026-11-16:** Phase 3 gate: R259–R264 bring E3, plan_restore, offline, issue_id, worktree_hooks and integrate through AAPP::Doc::Plan; full run 1016 green with no write-check warning, 350.7 s wall / 775.3 s cpu, the handler still registered until Task 4.4 (228.4 / 587.8 before Phase 2). DEV-4: hand-edit inputs stay literal. #236 logged: an amendment as a plan's first commit is refused for its CHANGELOG entry.
* **2026-11-16:** Phase 3: the Target Files tests and helpers build plans through AAPP::Tests (plan_fixture, plan_write, plan_hand_edit, plan_change, plan_set, plan_value, plan_entries) on AAPP::Doc::Plan's renderers and forms; restores by git replaced by save; write_text records no hash (Task 3.3). Doc::Plan gains default_heading and remove_section; sub-blocks indexed by their list, so adding or removing a section keeps them; Tdd inject indexes the sub-blocks it adds. Full run 1016 green, 353.4 s wall / 778.9 s cpu with the write-check handler still registered (228.4 / 587.8 before Phase 2); one warning left, t/actions/E3.pm (outside Target Files).
* **2026-11-16:** Phase 2: hooks, Review, GroupDocs, MiniPlan, Issue and the runners read and write plans through AAPP::Doc::Plan; Task 2.6 is the pre-done scan (DEV-1, R254), clean; the block order check runs at plan commit and freeze. Gate: 1015 tests green; the write check names no lib writer (the offline id rewrite was the last; the 11 left are test helpers restoring plans by git, Task 3.2); 57 of 59 plans save unchanged, P-112 and P-141 move their old Kind field (DEV-3).
* **2026-11-16:** Plan activated into ⚡ In Development via start.
* **2026-11-16:** Plan locked and frozen into 🔷 Frozen via freeze.
* **2026-11-15:** Drafted: one module family for plan documents in three forms (read, write, edit), sections by name, one format per line kind, a source-scan guard; member of P-111 after P-125.
* **2026-11-15:** Q2 answered: `AAPP::Doc` holds the raw line list, splices, `index_move` and the markdown selectors; `AAPP::Doc::Plan` holds `@headers`, `%headers` and the blocks; P-153 adds `AAPP::Doc::Group`, ledgers may follow (§2.0–2.2).
* **2026-11-15:** `%headers` holds line index and order; `index_move` by block order; Q1 scanned, Q3 out of scope; the heading selector drops the number, `Text.pm` unchanged.
* **2026-11-15:** Libraries first with the existing tests as the gate, then the tests switch to `AAPP::Doc::Plan`'s renderers; `doc_plan.t` pins the format.
* **2026-11-15:** Blocks held as their own lists (the raw list gone after `read`); `index_move` headless over any index hash, at any depth; `save` through a temporary file and a rename; no cached documents.
* **2026-11-16:** Task 3.2: tests and test helpers read, write and edit plan files through `AAPP::Doc::Plan`; the test files that do so added to Target Files.
* **2026-11-16:** Write check (§2.4a): `save` records a hash; a local hook handler (`examples/hooks/doc-write-check.sample`, notify mode) and the sandbox teardown warn on a plan written outside it; registering the handler is the switch; `aapp test file <name>` runs one file without the core suites.
* **2026-11-16:** Write check on the observers only, the verb named from `AAPP_EVENT`; `write_text` records fixture plan hashes until Task 3.3 removes it.
* **2026-11-16:** `index_move` shifts `>= $at`; `move` carries the hash; hashes only under `plans_root()`; round trip covers no final newline and CRLF; State keeps extracted values, `save` drops its entry; `aapp test file` runs the named files only, a core file when named.
* **2026-11-16:** Head block as field hashes in definition order (Created and Last Refined joined by ` | `); fields outside the definition go to the custom block (`<!-- AAPP-CUSTOM -->`, `## Custom project additions`); block order check at `pre-refine` and `freeze` (§2.4b); header comments and the protocol body structured by P-152.
* **2026-11-16:** Header parsed with `index` and `substr`: lines with `*` at index 0 are fields, the first other line starts the protocol block; the Changelog guidance comment removed from the template and the plans (Task 1.3a).
* **2026-11-16:** Every fixed line form parsed with `index` and `substr` on its separators, a regex only where the text needs one; full-run time recorded before and after (Task 3.4).
* **2026-11-16:** The title decides the kind (plan, group plan, issue fix, amendment); mini plan field definitions; the block order check on the plan kind only.
* **2026-11-16:** Line classes defined (kit field, custom field, stray line, section heading, prose); a stray line fails, the protocol block opens with its START marker; `aborted/` plans cleaned and read too.
* **2026-11-16:** Task 1.1: 181 plan-text functions in 41 modules; outside Target Files only `Config.pm`'s Status line (R255). The State, Plan, Review, MiniPlan and Config accessors keep their names and call `AAPP::Doc::Plan`; only the text handling moves. Full run before Phase 2: 1008 tests, 228.4 s wall, 587.8 s CPU.
* **2026-11-16:** Task 2.1: State reads plans through a per-process view of `AAPP::Doc::Plan` (no document kept), Plan.pm writes through `plan_edit`, Config's Status line through the family (R255). Fixtures corrected, assertions unchanged: P-3 in `t/actions/E0.pm` names its §3 by its default name; a plan's own requests in `t/verb/commit.t` sit under §4, where `plan amend` writes them; `aapp_lib.t` calls `plan_section` by name. Lines are cut by `index` (a lookbehind split cost 2.3 ms per large plan).
<!-- An implementation review adds `## 🔍 7. Implementation Review` (findings, `aapp review flag`) and
     `## 🧩 8. Review Fixes` (the implementer's answers, `aapp review fix`) here, written on first use.
     Neither is written by hand; `aapp review check <id>` lists what is still open (exit 1), so a
     `pre-done` gate can refuse a plan with open findings or unticked fixes. -->
