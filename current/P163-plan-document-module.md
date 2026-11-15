# 🗺️ Plan P-163: Plan Document Module
* **Created:** 2026-11-15 | **Last Refined:** 2026-11-15
* **Target Issue / Milestone:** none
* **Plan ID:** P-163
* **Changelog:** Changed: one module reads, writes and edits plan documents; sections are found by name, every line format is defined once
* **Commit Mode:** microcommits
* **Changelog Mode:** plan
<!-- The plan's single CHANGELOG.md entry: `<Added|Changed|Fixed>: <one line>`. `aapp draft` pre-fills it
     from the title; reword it and pick the section while refining. `aapp commit` writes it into
     CHANGELOG.md on the plan's first code commit; `aapp freeze` refuses a missing or malformed field. -->
* **Status:** 🟣 Under Review
* **Base:** none
* **Group:** P-111
* **Commits:** none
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
- **Scope:** every read, write and edit of a plan document (plan, group plan, mini plan) goes through one module family. No other kit code opens a plan file or parses its text. Ledgers (`ISSUES.md`, the road maps, `pickup.md`) are not in scope; they get the same treatment in a later plan.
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

### 2.1 The three forms
1. **Read:** slurp the file once, split it, parse its parts.
   - `read($file)` returns one document: the header (an ordered list of `* **Field:**` lines with a lookup by field name), the protocol block (its markers and contents), and an ordered array of sections, each with its level, its name, its heading line and its body lines.
   - Line-kind parsers work on a part: finding, fix task, amendment `R<n>`/`D<k>`/`DEV-<n>` line, Target Files and Out of Bounds entry, required test, task checkbox, Commits, Blocked On, Also Closes, Members.
2. **Write:** a full block, or an append.
   - Set a header field (added after the last field when missing); write a whole section; write the protocol block's contents.
   - Append a line or a block to the end of a named section; a missing section is written with its standard heading, at its standard place.
3. **Edit:** replace or delete.
   - Replace a line or block inside a part, found by line kind and key (field `Status`, finding `F3`, task `F3`, request `R12`), never by a caller's regex.
   - Delete a line, a block, or a whole part (a section, a field, the protocol block's contents).
- A change is made on the document and written back once (`save`); every byte outside the changed part stays as it was.

### 2.2 Parsing rules (one of each)
- **Sections by name.** A section is known by its name: the heading text with the decorative glyph and the number removed (`AAPP::Text::heading_name`, extended to drop a leading `<n>.`). The number is presentation, like the status glyphs. `Implementation Review` and `Review Fixes` are found by name, so a plan's own `## 7.` no longer collides.
- **Code fences.** A heading or field inside a fenced block is text, never structure, in every form.
- **Section end.** A level-2 section ends at the next level-2 heading outside a fence; level-3 subsections nest inside it. One rule, read and write alike.
- **Line formats.** Each line kind has one parser and one renderer in `AAPP::PlanDoc::Format`, built from the same definition, so what is written can always be read back. Headings are defined there too (the standard heading text and number of each known section).
- **Findings and fixes.** A finding's state is matched from the known states at the end of the line, and its file from the slot the verb writes; a decline reason may contain ` — ` and text may quote `` · `x` · `` without being misread.

### 2.3 Callers
- Every function that reads or writes plan text moves into the family or calls it: the plan accessors in `AAPP::State` (`plan_field`, `header_lines`, `plan_section`, `plan_target_paths`, `amend_requests`, `group_members`, …), the plan writers in `AAPP::Plan` (`write_plan_field`, `change_log_add`, `set_status`, `set_member`, `target_line_add`, `request_set_state`, …), `AAPP::Review`'s section and line handling, `AAPP::GroupDocs`, `AAPP::MiniPlan`, and the hand-written regexes in the hooks and runners.
- Domain logic stays where it is (what a request means, when a plan is held); only the text handling moves.
- The final list of moved functions comes from Task 1.1's inventory.

### 2.4 Guard
- `t/core/plan_calls.t` scans `lib/`: outside `lib/AAPP/PlanDoc.pm` and `lib/AAPP/PlanDoc/*.pm`, no module opens a plan file for writing or matches plan structure (a `^## ` heading pattern, a `* **Field:**` pattern, a finding, fix, amendment or Target Files line pattern).
- Test fixtures (`lib/AAPP/Tests.pm`, `lib/AAPP/TestRepo.pm`) are outside the scan.

### 2.5 Tests
- `t/core/plan_doc.t`, named by `lib/docs/core/plan_doc.md`: each form on fixture text, in-process, no repository (§2.1); the rules of §2.2 (a section found by name whatever its number, a `## 7.` of the plan's own beside `Implementation Review`, headings inside fences ignored, one section end for read and write); every line kind rendered and parsed back unchanged; a document read and saved with no change is byte-identical.
- Tests that call a moved function follow it.

### 🔄 Migration & Compatibility Strategy
- **Compatibility Mode**: `Clean Break` (Default): every old helper and regex leaves; the known misbehaviours (review sections by number, the two section parsers, decline reasons with ` — `) are fixed in the move.
- **Fallback Inventory**: `None (Clean Break)`
- Plan files on disk keep their format; nothing is migrated.

---

## 🔨 3. Implementation Steps & Execution Checklist

### Phase 1: The module
- [ ] Task 1.1: Inventory every plan-text read, write and regex in `lib/` (module, function, part, line kind); settle the moved functions and the export list.
- [ ] Task 1.2: `AAPP::PlanDoc` (read, write, edit, save) and `AAPP::PlanDoc::Format` (headings and line kinds); `lib/docs/core/plan_doc.md`.
- [ ] Task 1.3: `t/core/plan_doc.t` (§2.5).

### Phase 2: Callers
- [ ] Task 2.1: `AAPP::State` and `AAPP::Plan` plan accessors and writers onto the family.
- [ ] Task 2.2: Hooks (`PreCommit`, `PostRewrite`) onto the family; `_extract_plan_section` leaves.
- [ ] Task 2.3: `AAPP::Review` (sections by name), `AAPP::GroupDocs`, `AAPP::MiniPlan`, `AAPP::Issue`, `AAPP::Pause`, `AAPP::Adoption`.
- [ ] Task 2.4: The plan runners, the issue runners, `Commit`, `Offline`, `Status`, `Release`, `Review/Flag`.
- [ ] Task 2.5: The tests that call a moved function follow it.
- [ ] Task 2.6: `t/core/plan_calls.t` (§2.4).

### Phase 3: Verification & Documentation
- [ ] Task 3.1: Full run green; every plan in this repository's `.plans/current/` and `.plans/done/` read and saved unchanged byte for byte.
- [ ] Task 3.2: Request P-111's `## Architecture & Codemap` lines (`aapp plan amend group P-111 request "<why>" heading "Architecture & Codemap"`): `AAPP::PlanDoc` and its forms, the moved functions.
- [ ] Task 3.3: Verify `CHANGELOG.md` updates and run syntax/build checks.
- [ ] Task 3.4: Log every finding outside the Target Files as an issue (`aapp issue log`); none stays in chat only.

---

## 💥 4. Blast Radius & System Boundaries

### 📂 Target Files (Modifications & Additions)
> **Rule for Execution Agent:** You are strictly forbidden from modifying any files outside of this explicit list without prior human approval.
>
> **Authoring rule:** the **first** `backticked path` on a line is the target. Everything after it is prose — the pre-commit hook ignores it, so naming another file in a description does *not* grant access to it. To add a second file, give it its own line. (`NEW FILE` and similar markers are skipped, so the path after them is used.)
- [ ] `NEW FILE` -> `lib/AAPP/PlanDoc.pm` -> The document: read, write, edit, save.
- [ ] `NEW FILE` -> `lib/AAPP/PlanDoc/Format.pm` -> Headings and line kinds, one parser and one renderer each.
- [ ] `NEW FILE` -> `lib/docs/core/plan_doc.md` -> Contract of the family; names the `t/core/plan_doc.t` tests.
- [ ] `NEW FILE` -> `t/core/plan_doc.t` -> The forms and rules on fixture text.
- [ ] `NEW FILE` -> `lib/docs/core/plan_calls.md` -> Contract of the guard.
- [ ] `NEW FILE` -> `t/core/plan_calls.t` -> Source scan: plan text only in `AAPP::PlanDoc`.
- [ ] `lib/AAPP/Text.pm` -> `heading_name` drops a leading section number.
- [ ] `lib/AAPP/State.pm` -> Plan accessors onto the family.
- [ ] `lib/AAPP/Plan.pm` -> Plan writers onto the family.
- [ ] `lib/AAPP/Review.pm` -> Sections by name; line handling from the family.
- [ ] `lib/AAPP/GroupDocs.pm` -> Group sections through the family.
- [ ] `lib/AAPP/MiniPlan.pm` -> Mini plan text through the family.
- [ ] `lib/AAPP/Issue.pm` -> Plan text through the family.
- [ ] `lib/AAPP/Pause.pm` -> Plan text through the family.
- [ ] `lib/AAPP/Adoption.pm` -> Protocol block through the family.
- [ ] `lib/AAPP/Hooks/PreCommit.pm` -> Section reads through the family; `_extract_plan_section` leaves.
- [ ] `lib/AAPP/Hooks/PostRewrite.pm` -> Plan text through the family.
- [ ] `lib/AAPP/Runner/Commit.pm` -> Plan fields through the family.
- [ ] `lib/AAPP/Runner/Offline.pm` -> Change log through the family.
- [ ] `lib/AAPP/Runner/Status.pm` -> Plan fields and protocol block through the family.
- [ ] `lib/AAPP/Runner/Release.pm` -> Plan fields through the family.
- [ ] `lib/AAPP/Runner/Issue/Fix.pm` -> Plan text through the family.
- [ ] `lib/AAPP/Runner/Issue/Hotfix.pm` -> Plan fields through the family.
- [ ] `lib/AAPP/Runner/Review/Flag.pm` -> Findings through the family.
- [ ] `lib/AAPP/Runner/Plan/Abort.pm` -> Plan text through the family.
- [ ] `lib/AAPP/Runner/Plan/Amend.pm` -> Ledger lines through the family.
- [ ] `lib/AAPP/Runner/Plan/Block.pm` -> Plan fields through the family.
- [ ] `lib/AAPP/Runner/Plan/Closes.pm` -> Plan fields through the family.
- [ ] `lib/AAPP/Runner/Plan/Commit.pm` -> Section diff through the family.
- [ ] `lib/AAPP/Runner/Plan/ConflictCheck.pm` -> Plan fields through the family.
- [ ] `lib/AAPP/Runner/Plan/ConflictFree.pm` -> Plan fields through the family.
- [ ] `lib/AAPP/Runner/Plan/Done.pm` -> Sections through the family.
- [ ] `lib/AAPP/Runner/Plan/Draft.pm` -> Plan text through the family.
- [ ] `lib/AAPP/Runner/Plan/Freeze.pm` -> Plan text through the family.
- [ ] `lib/AAPP/Runner/Plan/FreezeStart.pm` -> Plan text through the family.
- [ ] `lib/AAPP/Runner/Plan/Join.pm` -> Group fields and members through the family.
- [ ] `lib/AAPP/Runner/Plan/Rename.pm` -> Plan text through the family.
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

### 🛑 Out of Bounds (Do Not Touch)
- [ ] `lib/AAPP/Git.pm` -> With `lib/AAPP/Git/*.pm`: git stays where P-160 put it.
- [ ] `templates/plan-template.md` -> The plan format does not change here.

---

## ❓ 5. Open Questions (Optional / Gate)
* [ ] **Question 1 (Test scan, before freeze):** scan `t/` for every test that calls a function Task 1.1 moves or parses plan text itself; each file found goes into Target Files, so the move never needs an amendment.
* [ ] **Question 2 (P-153 overlap):** P-153 plans `AAPP::Plan::GroupDoc`, a chapter parser and writer for group plans. Does P-153 build on this family instead, keeping only the group-noun logic?
* [ ] **Question 3 (Template blocks):** `aapp init`'s protocol-block sync (`lib/AAPP/Runner/Init.pm`) edits templates (`plan-template.md`, `AGENTS.md`), not plans. Through the family's protocol-block form as well, or left to the ledger and template plan?

---

## 📦 6. Change Log & Refinement History
* **2026-11-15:** Drafted: one module family for plan documents in three forms (read, write, edit), sections by name, one format per line kind, a source-scan guard; member of P-111 after P-125.
<!-- An implementation review adds `## 🔍 7. Implementation Review` (findings, `aapp review flag`) and
     `## 🧩 8. Review Fixes` (the implementer's answers, `aapp review fix`) here, written on first use.
     Neither is written by hand; `aapp review check <id>` lists what is still open (exit 1), so a
     `pre-done` gate can refuse a plan with open findings or unticked fixes. -->
