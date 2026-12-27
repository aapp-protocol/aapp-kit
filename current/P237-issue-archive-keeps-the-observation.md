# 🗺️ Plan P-237: Issue Archive Keeps The Observation
* **Created:** 2026-12-25
* **Last Refined:** 2026-12-25
* **Target Issue:** none
* **Plan ID:** P-237
* **Changelog:** Changed: the issue archive keeps an issue's Location and Symptom / Problem
* **Commit Mode:** microcommits
* **Changelog Mode:** plan
* **Status:** ⚡ In Development
* **Base:** `7575ec41` (develop)
* **Worktree:** .workspace/P237 (plan/P237-issue-archive-keeps-the-observation)
* **Commits:** `8dbeb6ce`, `0fe55b1b`, `acc3548d`, `09f0ba7f`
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
An active issue row records what was observed: its `Location` and its `Symptom / Problem`. These cells never change while the issue is open. When the issue is archived (`aapp issue close`, a plan's `done`, a tracker sync, an offline sync), the archive row keeps `#`, `Sev`, `Type`, the dates, the commit and a resolution summary, and drops both observation cells. The archive then says how an issue was fixed but not what was wrong or where; the observation survives only in the git history of `ISSUES.md`. That is a gap in the project's history.

The archive row carries both observation cells, verbatim from the active row. The resolution summary stays what it is: how the issue was resolved.

---

## 2. Technical Blueprint

### 2.1 The archive row
`@ARCHIVE_COLUMNS` in `AAPP::Ledger::Issues` becomes, observation first, then resolution:

`#`, `Sev`, `Type`, `Date Opened`, `Location`, `Symptom / Problem`, `Date Resolved`, `Target Commit / Release`, `Plan / Resolution Summary` (and the optional `Branch`, last, as today).

- `archive_parse` gives `location` and `symptom` too, the symptom with its escaped pipes back to `|` (as `active_parse` does).
- `archive_render` writes them with the active row's cell forms: the location as written, the symptom with its pipes escaped. One cell form for both tables: the active row's renderer and the archive's share it (no second copy).
- `row_check` requires the two columns: an archive without them is refused like any malformed ledger (§2.4).

### 2.2 Every way into the archive
All of them build the archive row from the active row's fields, so the observation travels with it:
- `AAPP::Ledger::Issues::archive` (`aapp issue close`, a plan's `done` and its `Also Closes`, a tracker sync's `closed`): passes `location` and `symptom` from `active_parse`.
- `AAPP::Issue::archive_add_row` (an offline issue published under its real id, `AAPP::Runner::Offline`): its issue hash comes from the offline archive row, which carries `location` and `symptom` once that archive has the new columns; no change there.
- The `issue.log` hand-off of an issue closed offline (`AAPP::Runner::Offline`, publishing it to a provider): when its original active row (`closed.rows`) is gone, it sends today `location` `—` and the resolution summary as `symptom`. It sends the archive row's `location` and `symptom` instead.
- The overflow (`_roll_overflow`) and a release's issues archive (`AAPP::Runner::Release`) take the archive's head, so they get the new columns with it.

### 2.3 Readers
Every reader of archive rows goes through `archive_parse`; the new fields are there for any that wants them. No reader changes its output in this plan.

**JSON:** no command document changes; one provider payload does (§2.2, the offline `issue.log` hand-off). `aapp status json` and `aapp issue list json` list open issues only, and their `issue` object already carries `location` and `symptom` from the active row. The `issue.close` hand-off to a provider is built from the active row as it was before the close, plus `commit` and `summary`; the offline sync's `archived` holds ids only. `docs/reference/08-output-json.md` stays as it is.

### 2.4 Existing archives
A repository's archives in the old form (the live archive, its overflow files, each release's issues archive, and the offline archive when the offline ledgers are mounted) are refused by the new reader. Bringing them over is `aapp-adm`'s job, as P-166's ledger form was (`aapp-adm ledger update`, aapp-adm P-6 "Issue Archive Observation"): add the two columns, and fill each old row from the issue's last active row in `ISSUES.md`'s git history where one is found. This plan's run order: that aapp-adm job lands before this plan's `done`, and runs right after it.

### 2.5 Docs
- `templates/seeds/done-issues-archive.md`: the new header.
- `lib/docs/core/ledger_issues.md`: the archive row and its fields.
- `docs/concepts/03-two-lane-governance.md`: the Archive Schema; and its stale line that a row may be cut and moved by hand (rows move only through the verbs).
- `.agents/CODEMAP.md`: the Issue Records entry, where it names the archive row.

### 🔄 Migration & Compatibility Strategy
- **Compatibility Mode**: `Clean Break`
- **Fallback Inventory**: `None (Clean Break)`. The old archive form is known to `aapp-adm` only (§2.4).

---

## 🔨 3. Implementation Steps & Execution Checklist

### Phase 1: The row, test first
- [x] Task 1.1: `@ARCHIVE_COLUMNS`, `archive_parse`, `archive_render` and the shared cell form (§2.1), in `t/core/ledger_issues.t`.
- [x] Task 1.2: `archive` keeps the observation (§2.2): `aapp issue close` and a plan's `done` write it, in `t/verb/issue.t` and `t/core/issue_ledger.t`.
- [x] Task 1.3: The offline path (`archive_add_row`, and the `issue.log` hand-off without `closed.rows`), in `t/verb/offline.t`; the overflow and a release's issues archive carry the columns, in `t/core/ledger_issues.t` and `t/core/release.t`.
- [x] Task 1.4: The fixtures of the other suites that hold archive tables (`t/core/plan_resolver.t`, `t/core/issue_id.t`, `t/core/ledger.t`, `t/core/install.t`) take the new header.

### Phase 2: Docs and verification
- [x] Task 2.1: The docs of §2.5.
- [x] Task 2.2: The full suite, `./aapp test strict`.
- [x] Task 2.3: Log every finding outside the Target Files as an issue (`aapp issue log`); none stays in chat only.

Sequencing: after `P-236`, which shares `lib/AAPP/Runner/Offline.pm` and `t/verb/offline.t`.

### The runs (the owner's steps, around this plan's done)
1. The aapp-adm job of §2.4 lands.
2. `aapp done P-237`, then `aapp-adm ledger update` in the kit, before any other command there.

Test inventory: `t/core/ledger_issues.t`, `t/core/issue_ledger.t`, `t/verb/issue.t`, `t/verb/offline.t`, `t/core/release.t` (Tasks 1.1 to 1.3); fixture updates in Task 1.4.

---

## 💥 4. Blast Radius & System Boundaries

### 📂 Target Files (Modifications & Additions)
> **Rule for Execution Agent:** You are strictly forbidden from modifying any files outside of this explicit list without prior human approval.
>
> **Authoring rule:** the **first** `backticked path` on a line is the target. Everything after it is prose — the pre-commit hook ignores it, so naming another file in a description does *not* grant access to it. To add a second file, give it its own line. (`NEW FILE` and similar markers are skipped, so the path after them is used.)
- [ ] `lib/AAPP/Ledger/Issues.pm` -> The archive row: columns, parse, render, the shared cell form, `archive`.
- [ ] `lib/AAPP/Issue.pm` -> `archive_add_row` takes the observation.
- [ ] `lib/AAPP/Runner/Offline.pm` -> The offline `issue.log` hand-off sends the archive row's observation.
- [ ] `templates/seeds/done-issues-archive.md` -> The new header.
- [ ] `lib/docs/core/ledger_issues.md` -> The archive row.
- [ ] `docs/concepts/03-two-lane-governance.md` -> The Archive Schema; the hand-move line.
- [ ] `.agents/CODEMAP.md` -> Issue Records.
- [ ] `t/core/ledger_issues.t` -> The row, the overflow.
- [ ] `t/core/issue_ledger.t` -> Archiving keeps the observation.
- [ ] `t/verb/issue.t` -> `issue close` and `done`.
- [ ] `t/verb/offline.t` -> The offline path.
- [ ] `t/core/release.t` -> A release's issues archive.
- [ ] `t/core/plan_resolver.t` -> Fixture header.
- [ ] `t/core/issue_id.t` -> Fixture header.
- [ ] `t/core/ledger.t` -> Fixture header.
- [ ] `t/core/install.t` -> Fixture header.

### 🛑 Out of Bounds (Do Not Touch)
- [ ] `lib/AAPP/Runner/Release.pm` -> It takes the archive's head; no change needed (§2.2).
- [ ] `.plans/done/000-issues-archive.md` -> And every other ledger of this repository: brought over by aapp-adm after `done` (§2.4), never by hand.

### Amendments
- **R1** 2026-12-27 · P-237 · `lib/docs/verbs/issue.md` · close's archive row form names the observation; contract line for test_close_keeps_the_observation — approved (Lorand Veres)
- **R2** 2026-12-27 · P-237 · `lib/docs/core/issue_ledger.md` · ledger_archive_row contract names the observation the archived row keeps — approved (Lorand Veres)
- **R3** 2026-12-27 · P-237 · `lib/docs/verbs/offline.md` · contract line for the offline sync test of a closed issue's observation — approved (Lorand Veres)
- **DEV-1** 2026-12-27 · `.agents/CODEMAP.md` · Issue Records names no archive row; the observation note sits on the Relocation Invariant line, which names the archive
- **DEV-2** 2026-12-27 · R1-R3 landed in acc3548d with the tests and fixtures, not one commit each; their state stays approved (#332)

---

## ❓ 5. Open Questions (Optional / Gate)
*(None — design is fully specified)*

---

## 📦 6. Change Log & Refinement History
* **2026-12-27:** Plan frozen and activated into ⚡ In Development via freeze-start.
* **2026-12-25:** Drafted: the archive row keeps the active row's Location and Symptom / Problem.

## 🔍 7. Implementation Review
- **F1** 2026-12-27 · Lorand Veres · `lib/AAPP/Issue.pm` · offline_keep_closed_row's Purpose still says the offline archive holds no symptom; since P-237 every archive row keeps Location and Symptom / Problem, so the comment is false — planned

## 🧩 8. Review Fixes
- [ ] F1: Correct offline_keep_closed_row's Purpose: the offline archive keeps the observation

