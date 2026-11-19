# 🗺️ Plan P-175: Group Docs Removals And Overlap
* **Created:** 2026-11-19 | **Last Refined:** 2026-11-19
* **Target Issue / Milestone:** #248
* **Plan ID:** P-175
* **Changelog:** Changed: a group plan names the ARCHITECTURE.md and CODEMAP.md sections it removes, and two groups in development cannot take over the same section
* **Commit Mode:** microcommits
* **Changelog Mode:** plan
* **Status:** 🟣 Under Review
* **Base:** none
* **Commits:** none
<!-- AAPP-PROTOCOL:START v0.9.0 -->
<!-- DO NOT EDIT THIS BLOCK DIRECTLY - IT IS MANAGED BY AAPP INIT. PLACE CUSTOMIZATIONS OUTSIDE. -->
<!-- Status must be exactly ONE of: 🟣 Under Review | 📝 Refining | 🔷 Frozen | ⚡ In Development | 🟥 BLOCKED | ✅ Done
     The pre-commit hook and write-guard read this line. A 🔷 Frozen plan is an approved backlog
     specification. A ⚡ In Development plan enforces the locked blast radius during implementation.
     A plan whose Status says BLOCKED grants no commit rights at all. A ✅ Done plan is archived in
     .plans/done/ and records terminal completion in the archive ledger. -->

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
A group plan's `## Architecture & Codemap` holds whole sections of `ARCHITECTURE.md` and `.agents/CODEMAP.md`; the group's `done` replaces each by its heading, guarded by a checksum base line (`AAPP::GroupDocs`). Two gaps:
1. **Nothing can be removed (#248).** A section is matched by heading only: a renamed heading is stamped `new` and added beside the old one, and a section a group makes stale (it names a deleted module) has no way out. The kit cannot know which sections a change makes stale; the plan can say so.
2. **Two groups can take over the same section.** A group in development holds its sections only through its base lines: a second group taking over the same heading learns it at its own `done`, when the first group's landing changed the section and its base no longer matches.

**Goal:** the group plan names the sections it removes, checked and applied like the ones it replaces; and a section taken over by a group in development is held, so a second group is told at once, not at its `done`.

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
- **The line:** the file (`ARCHITECTURE.md` or `.agents/CODEMAP.md`), ` · `, the heading as written in that file. Parsed by its fixed separator.
- **Stamping:** `aapp plan commit` (`AAPP::Plan::group_stamp` → `AAPP::GroupDocs::group_docs_stamp`) gives a removal line without a base line one, from the section's text in the parent's file (the parent's commit and the section's checksum, §2.2), as it does for a taken-over section. A heading the file does not hold is refused at stamping: a removal names an existing section.
- **At `done`:** `group_docs_check` checks each removal like a replacement (base equals the section's current checksum; a changed section refuses); `group_docs_apply` deletes the section with its subsections, as a replacement does, and reports `removed: <heading>`. A section already gone is a notice, not a refusal.
- **A rename** is two lines of the plan: the old heading under `### Remove`, the new section under its file. No heading is guessed.
- **One section, one fate:** a heading both taken over and listed for removal in the same plan is refused at stamping.

### 2.2 Sections held by a group in development, and their refresh
- **What a group holds:** every heading under its file subsections and its `### Remove` list, per file, from `start` until its `done` or `abort`. One function in `AAPP::GroupDocs` lists them; headings compare by name, glyph stripped.
- **The base line records its parent commit:** `<!-- aapp-base: <commit> <checksum> -->`, the parent commit the section was stamped from and the section's checksum there. The commit is what lets the base text be read again (`git show <commit>:<file>`, the section cut out by its heading).
- **Notification at landing:** a group's `done`, after its sections land, finds every other group in development holding a heading it changed or removed, and writes one line per heading into that group's `## 📋 Amendments Ledger`, under `### Refreshes`: `` - **F<n>** <date> · `<file>` · `<heading>` · changed by P-<id> (`<commit>`) — open `` (`removed by` for a removal). `aapp status` shows a group's open refresh lines under it, naming `aapp group refresh <gid>`.
- **`aapp group refresh <gid>`** (a word of P-153's `group` noun, `AAPP::Runner::Group::Refresh`), for each open line of the group:
  - reads three texts: the base (the section at the base line's commit), the parent's text now, and the group's copy; merges them with `git merge-file`;
  - **clean:** writes the merged section into the group plan, writes the new base line (the parent's commit now), and closes the line (`— refreshed`), in one plans commit;
  - **conflict:** writes the merged section with conflict markers and the new base line, the line stays `open`; `aapp plan commit` refuses a group plan whose `## Architecture & Codemap` holds conflict markers; once the person resolved and committed them, running `refresh` again finds the section without markers and closes the line;
  - **removed by the other group:** the line names it; the group decides by hand whether its section stays (it lands as a new section) or goes, then `refresh` closes the line;
  - **base commit unreachable** (history rewritten): refuses, naming the section; the person updates it by hand and `aapp plan commit` stamps a new base, then `refresh` closes the line.
- **Gates:** a group's `done` refuses while a `### Refreshes` line is open, naming `aapp group refresh <gid>`; `aapp group check <gid>` reports open lines and any section whose base no longer matches the parent.
- **One opener, one closer:** a group's `done` opens refresh lines, `aapp group refresh` closes them; `aapp plan commit` writes no ledger line.

### 🔄 Migration & Compatibility Strategy
- **Compatibility Mode**: `Clean Break`
- **Fallback Inventory**: `None (Clean Break)` — a group plan without `### Remove` removes nothing, as today; no old form is read differently.

---

## 🔨 3. Implementation Steps & Execution Checklist
*Phased progression checklist. Mark tasks completed (`[x]`) as you progress so any interrupted or resumed session knows exactly where to pick up.*

### Phase 1: The `### Remove` list (#248)
- [ ] Task 1.1: `AAPP::GroupDocs`: parse `### Remove` lines; stamp them (`group_docs_stamp`), refusing a heading the file lacks and a heading both taken over and removed; check them (`group_docs_check`); delete them (`group_docs_apply`), reporting `removed:`; an already absent section is a notice.
- [ ] Task 1.2: `templates/group-template.md`: an empty `### Remove` with a one-line explanation under `## Architecture & Codemap`.
- [ ] Task 1.3: Contract `lib/docs/core/group_docs.md` and tests `t/core/group_docs.t`: removal stamped, applied, refused when changed, notice when absent; rename as remove + add; the same heading taken over and removed refused.

### Phase 2: Held sections and their refresh
- [ ] Task 2.1: `AAPP::GroupDocs`: the base line records `<commit> <checksum>` (stamp, check and apply read both); the headings a group plan holds, per file; the three-way merge of one section (`git merge-file` through `AAPP::Git`).
- [ ] Task 2.2: `AAPP::Doc::Group`: the ledger's `### Refreshes` lines (`F<n>`), parsed and written on their fixed separators.
- [ ] Task 2.3: The group's `done` (`AAPP::Runner::Group::Done`): after landing, writes a refresh line into each other group in development holding a changed or removed heading; refuses while its own refresh lines are open.
- [ ] Task 2.4: `aapp group refresh <gid>` (`AAPP::Runner::Group::Refresh`, `NEW FILE`): clean merge, conflict with markers, removal, unreachable base, as §2.2.
- [ ] Task 2.5: `aapp plan commit` refuses a group plan whose `## Architecture & Codemap` holds conflict markers.
- [ ] Task 2.6: `aapp group check` reports open refresh lines and stale bases; `aapp status` shows open refresh lines under their group.
- [ ] Task 2.7: Contracts (`lib/docs/core/group_docs.md`, `lib/docs/core/doc_group.md`, `lib/docs/verbs/group.md`, `lib/docs/verbs/plan.md`, `lib/docs/verbs/status.md`) and tests (`t/core/group_docs.t`, `t/core/doc_group.t`, `t/verb/group.t`, `t/verb/plan/commit.t`, `t/verb/status.t`): two groups holding one section, landing of one, clean refresh, conflict and second refresh, removal, unreachable base, `done` refused while open.

### Phase 3: Verification & Documentation
- [ ] Task 3.1: `./aapp test strict quiet` passes.
- [ ] Task 3.2: `docs/reference/16-group-amendments.md` describes `### Remove` and the held sections.
- [ ] Task 3.3: `ARCHITECTURE.md` (*Plan Groups*) and `.agents/CODEMAP.md` name `### Remove` and the overlap check.
- [ ] Task 3.4: Log every finding outside the Target Files as an issue (`aapp issue log`); none stays in chat only.

---

## 💥 4. Blast Radius & System Boundaries
*Defines exactly what files may be modified or created. Serves as a strict boundary wall for execution.*

### 📂 Target Files (Modifications & Additions)
> **Rule for Execution Agent:** You are strictly forbidden from modifying any files outside of this explicit list without prior human approval.
>
> **Authoring rule:** the **first** `backticked path` on a line is the target. Everything after it is prose — the pre-commit hook ignores it, so naming another file in a description does *not* grant access to it. To add a second file, give it its own line. (`NEW FILE` and similar markers are skipped, so the path after them is used.)
- [ ] `lib/AAPP/GroupDocs.pm` -> `### Remove` parsing, stamping, check and apply; the headings a group holds.
- [ ] `lib/docs/core/group_docs.md` -> Contract lines for removals and held headings.
- [ ] `t/core/group_docs.t` -> Removal and overlap cases.
- [ ] `lib/AAPP/Plan.pm` -> `group_stamp` stamps removals and the `<commit> <checksum>` base.
- [ ] `lib/AAPP/Doc/Group.pm` -> The ledger's `### Refreshes` lines.
- [ ] `lib/docs/core/doc_group.md` -> Contract lines for `### Refreshes`.
- [ ] `t/core/doc_group.t` -> `### Refreshes` parse and write.
- [ ] `lib/AAPP/Runner/Group/Done.pm` -> Applies removals; writes refresh lines into other groups; refuses on open ones.
- [ ] `NEW FILE` -> `lib/AAPP/Runner/Group/Refresh.pm` -> `aapp group refresh <gid>`.
- [ ] `lib/AAPP/Runner/Group/Check.pm` -> Reports open refresh lines and stale bases.
- [ ] `lib/AAPP/Runner/Group.pm` -> Registers the `refresh` word.
- [ ] `lib/docs/verbs/group.md` -> `refresh`, the refresh lines at `done`, `check`.
- [ ] `t/verb/group.t` -> Two groups, landing, refresh cases, `done` refused while open.
- [ ] `lib/AAPP/Runner/Plan/Commit.pm` -> Refuses conflict markers in a group plan's `## Architecture & Codemap`.
- [ ] `lib/docs/verbs/plan.md` -> The conflict-marker refusal of `plan commit`.
- [ ] `t/verb/plan/commit.t` -> Conflict markers refused.
- [ ] `lib/AAPP/Runner/Status.pm` -> Open refresh lines under their group.
- [ ] `lib/docs/verbs/status.md` -> The refresh line of the briefing.
- [ ] `t/verb/status.t` -> Open refresh line shown.
- [ ] `CHEATSHEET.md` -> `aapp group refresh`.
- [ ] `templates/group-template.md` -> An empty `### Remove` under `## Architecture & Codemap`.
- [ ] `ARCHITECTURE.md` -> *Plan Groups* names `### Remove` and held sections.
- [ ] `.agents/CODEMAP.md` -> `AAPP::GroupDocs` entry.

### 🛑 Out of Bounds (Do Not Touch)
- [ ] `lib/AAPP/Hooks/WriteGuard.pm` -> The write guard is unchanged.

---

## ❓ 5. Open Questions (Optional / Gate)
*Use this section ONLY for genuine, unresolved decisions requiring human input. If the design is fully determined, write `*(None — design is fully specified)*`.*
*Do NOT populate with already-decided choices or answer questions yourself.*
* [x] **Question 1 (heading match):** a `### Remove` line names the heading by name only, glyph stripped, as the kit finds sections today. Decided 2026-11-19.
* [x] **Question 2 (two groups holding one section):** no gate at `start`: the landing group's `done` writes a refresh line into each group holding a heading it changed or removed, and that group resolves it with `aapp group refresh <gid>` (three-way merge, markers on conflict); its `done` waits for open lines (§2.2). Decided 2026-11-19.
* [x] **Question 3 (order with P-153):** P-175 comes after P-153 and builds on `AAPP::Doc::Group`. Decided 2026-11-19.

---

## 📦 6. Change Log & Refinement History
*Tracks how the plan evolved across sessions.*
* **2026-11-19:** Q2: refresh lines written at a group's landing, closed by `aapp group refresh`; base lines record their parent commit.
* **2026-11-19:** Drafted for #248: `### Remove` list; sections held by a group in development; Q1–Q3 open.
<!-- An implementation review adds `## 🔍 7. Implementation Review` (findings, `aapp review flag`) and
     `## 🧩 8. Review Fixes` (the implementer's answers, `aapp review fix`) here, written on first use.
     Neither is written by hand; `aapp review check <id>` lists what is still open (exit 1), so a
     `pre-done` gate can refuse a plan with open findings or unticked fixes. -->

