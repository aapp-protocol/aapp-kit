# 🗺️ Plan P-250: Partly Fixed Leftovers
* **Created:** 2026-12-27
* **Last Refined:** 2026-12-27
* **Target Issue:** #127
* **Plan ID:** P-250
* **Changelog:** Changed: `aapp install` copies `CHEATSHEET.md`; `aapp note pull` fetches only the notes refs the remote holds, so one missing ref no longer stops the other; `aapp init` checks a custom issue ledger through the ledger module
* **Commit Mode:** microcommits
* **Changelog Mode:** plan
* **Status:** ⚡ In Development
* **Also Closes:** #130, #176
* **Base:** `a9641267` (develop)
* **Worktree:** .workspace/P250 (plan/P250-partly-fixed-leftovers)
* **Commits:** `89d7990f`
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
Three issues are half fixed by the Perl port; each has one leftover:

- **#127:** `aapp install` copies `MANUAL.md` and `COOKBOOK.md` into the share folder, but not `CHEATSHEET.md`, which `MANUAL.md`, `README.md` and `COOKBOOK.md` link to.
- **#130:** `lib/AAPP/Adoption.pm` (`_issues_schema`) checks the issue ledger's columns through `AAPP::Ledger`, but `lib/AAPP/Runner/Init.pm` (line ~552) still matches the raw text with its own regex (`\|[ \t]*(?:#|Issue ID)[ \t]*\|`) to decide whether a project's `ISSUES.md` is "custom". Two judges of one question.
- **#176:** `AAPP::Runner::Note::pull_notes` (`lib/AAPP/Runner/Note.pm`, line ~227) fetches `refs/notes/commits` and `refs/notes/ai` in **one** `git fetch`. Git fails the whole fetch when the remote lacks either ref, so a remote holding only one of them gives nothing; the command warns ("Fetching notes from …") and merges nothing.

Goal: close the three leftovers with the smallest natural change each, one implementation reused.

---

## 2. Technical Blueprint

### 2.1 Install copies the cheat sheet (#127)
- `lib/AAPP/Runner/Install.pm` line 25: `our @KIT_FILES = qw(COOKBOOK.md MANUAL.md);` becomes `qw(CHEATSHEET.md COOKBOOK.md MANUAL.md)`. The copy loop (line ~77) is unchanged; a missing source file is still skipped.
- `run`'s Purpose comment already says "and the manuals": unchanged.
- `aapp uninstall` removes the whole share folder: no change.
- `README.md`, `MANUAL.md` and `docs/` don't list the copied files: no docs change.

### 2.2 One issue ledger schema check (#130)
- `lib/AAPP/Ledger/Issues.pm`, under the lookups (after `ids`): new `has_schema($file)`.
  - Usage: `if ( has_schema($file) ) { ... }`.
  - Purpose: whether the active issue ledger has one table with every `@ACTIVE_COLUMNS` column but `$BRANCH`, which is optional.
  - Returns: 1 or 0; 0 also for a file without a table.
  - Body: the check moved from `Adoption::_issues_schema`: `my @need = grep { $_ ne $BRANCH } @ACTIVE_COLUMNS; return eval { AAPP::Ledger::find( $file, undef, $_, '' ) foreach @need; 1 } ? 1 : 0;`
- `lib/AAPP/Adoption.pm` `_issues_schema($root)`: keeps its contract (undef when there is no ledger file) and calls `AAPP::Ledger::Issues::has_schema($file)` instead of its own loop. The module already loads `AAPP::Ledger::Issues` (line 18); `use AAPP::Ledger ();` (line 17), used only by the moved loop, is removed.
- `lib/AAPP/Runner/Init.pm` (line ~552): the condition `( read_file($issues) // '' ) !~ /\|[ \t]*(?:#|Issue ID)[ \t]*\|/` becomes `!AAPP::Ledger::Issues::has_schema($issues)`, with `require AAPP::Ledger::Issues;` beside it. The notice text stays: "Found existing custom .plans/ISSUES.md. Leaving untouched. …".
- Behaviour change, intended: a table that has a `#` column but lacks other columns now gets the notice. Today it passes silently and the issue verbs then refuse it.

### 2.3 Notes pull fetches what the remote holds (#176)
- `lib/AAPP/Git/Remote.pm`: new `remote_refs($remote, \@refs, \%opt)`.
  - Usage: `my ( $rc, $present ) = remote_refs( 'origin', [ 'refs/notes/commits', 'refs/notes/ai' ] );`
  - Purpose: which of the given full ref names the remote holds, asked in one `git ls-remote <remote> <refs>…`.
  - Returns: `( RETURN_OK, \@present )`, the refs found in the order given (exact name match on the ls-remote lines `<sha>\t<ref>`: ls-remote patterns also match suffixes); `( RETURN_FAIL, [] )` when ls-remote fails (unreachable or unknown remote).
  - Called in list context, `AAPP::Git::list_only()` first, like `fetch`. It runs git with `{ dir => $opt->{dir} }` only, as `remote_add` does, never `_run($opt)`: with `show`, git would write to the terminal and the output to parse would be empty.
  - `remote_refs` joins `our @EXPORT_OK` (line 13).
- `lib/AAPP/Runner/Note.pm` `pull_notes`, the fetch block (lines ~224–231) becomes:
  1. `my ( $l_rc, $present ) = AAPP::Git::Remote::remote_refs( $remote, [@REFS] );` (`@REFS`, line 19, is the module's list of notes refs).
  2. `$l_rc` failed: warn `"Fetching notes from '$remote': " . AAPP::Git::last_error()` and set `$answer = RETURN_WARN`, as a failed fetch does today. Nothing is fetched.
  3. `@$present` empty: nothing is fetched; the answer stays OK.
  4. Otherwise one `fetch` with only the present refs' specs, `"+$ref:refs/notes/remote/$remote/<name>"` (`<name>` the ref's last part). A failure warns as today.
  - The merge loop below is unchanged: it already skips a ref with no `refs/notes/remote/<remote>/<name>`. The comment "A remote without one of the notes refs is no failure: what it has is merged below." is reworded to describe the new steps.
  - The closing message: `ensure_setup()` and `observed('pull', …)` run as today. When `@$present` and `@merged` are both empty and the answer is OK, the message is `"'$remote' holds no notes."` instead of `'Notes pulled and merged successfully.'`. There is no separate step line for it.
  - Note that a stale `refs/notes/remote/<remote>/<name>` from an earlier pull would still be merged; that is today's behaviour as well and stays out of scope.
- The Purpose comment of `pull_notes` adds: only the notes refs the remote holds are fetched.

### 2.4 Test inventory
- **New:**
  - `t/core/ledger_issues.t::test_has_schema` (Task 1.1): a full ledger gives 1; one without `Branch` gives 1; a table missing `Location` gives 0; a prose file without a table gives 0.
  - `t/core/git/remote.t::test_remote_refs` (Task 2.1): a bare remote holding `refs/notes/commits` only gives `[refs/notes/commits]` for `[refs/notes/commits, refs/notes/ai]`; an empty bare remote gives `[]`; a path that isn't a repository returns failure.
  - `t/verb/note.t::test_note_pull_remote_with_one_ref` (Task 2.2): a bare remote with `refs/notes/commits` only (pushed with `git push <bare> refs/notes/commits`, then the local ref deleted with `git update-ref -d refs/notes/commits`). `note pull origin` exits 0, prints no `WARN`, and restores `refs/notes/commits` locally with the note's text. A second bare remote with no notes: exit 0, output names `holds no notes` and not `Notes pulled and merged successfully`. Model it on `test_note_push_remote`.
- **Altered:**
  - `t/core/install.t::test_install_copies_examples_and_docs` (Task 3.1): `CHEATSHEET.md` joins the files checked in the share folder.
  - `t/core/install.t` `@CLONE_PARTS` (line 20, Task 3.1): `CHEATSHEET.md` added, so `kit_clone` copies it.
  - `t/core/install.t::test_init_issue_ledgers` (Task 1.2): the fresh project's `init` output (`$fresh`) holds no `Found existing custom` notice.
- **Checked, unchanged:** `t/core/adoption.t::test_project_file_rules` (`[ISSUES-SCHEMA]` triggers and ticks as before); `t/verb/note.t::test_note_pull_refuses_without_remote`, `test_note_pull_unknown_remote_refused` (refused before any fetch: `remote_refs` runs after the remote check).

### 🔄 Migration & Compatibility Strategy
- **Compatibility Mode**: `Clean Break`
- **Fallback Inventory**: `None (Clean Break)`

---

## 🔨 3. Implementation Steps & Execution Checklist

### Phase 1: Issue ledger schema (#130)
- [ ] Task 1.1: `lib/AAPP/Ledger/Issues.pm`: add `has_schema` (§2.2); `lib/docs/core/ledger_issues.md`: the **Lookups** bullet names `has_schema($file)` (1 when the table has every active column but the optional `Branch`, else 0), and the `test_has_schema` line goes under `## Tests` after `test_lookups`; `t/core/ledger_issues.t`: `test_has_schema` (§2.4), written first and seen failing. `lib/AAPP/Adoption.pm`: `_issues_schema` calls `has_schema`.
- [ ] Task 1.2: `lib/AAPP/Runner/Init.pm`: the custom-ledger notice uses `has_schema` (§2.2); `t/core/install.t::test_init_issue_ledgers`: the fresh-project assertion (§2.4); `lib/docs/core/install.md` line 34: the test line adds "a fresh project's `init` says nothing about a custom ledger".

### Phase 2: Notes pull (#176)
- [ ] Task 2.1: `lib/AAPP/Git/Remote.pm`: add `remote_refs` (§2.3); `lib/docs/core/git.md` `## AAPP::Git::Remote`: a bullet `remote_refs($remote, \@refs, \%opt)` -> array ref: the given refs the remote holds, in the order given, one `ls-remote`; and the `test_remote_refs` line under `## Tests` after `test_push_and_fetch`; `t/core/git/remote.t`: `test_remote_refs` (§2.4), failing first.
- [ ] Task 2.2: `lib/AAPP/Runner/Note.pm`: `pull_notes` fetch block (§2.3); `lib/docs/verbs/note.md`: line 10 (`note pull`) adds "only the notes refs the remote holds; a remote with none says so", the `pull` effect (line ~42) the same, and the `test_note_pull_remote_with_one_ref` line after `test_note_pull_unknown_remote_refused`; `t/verb/note.t`: `test_note_pull_remote_with_one_ref` (§2.4), failing first.
- [ ] Task 2.3: `docs/reference/05-ai-attribution-and-notes.md` line 88: the `aapp note pull` bullet adds that only the notes refs the remote holds are fetched, and a remote without notes is reported, not a failure. `.agents/CODEMAP.md` line 31: `` `Remote` (fetch, pull, push, clone) `` becomes `` `Remote` (fetch, pull, push, clone, `remote_refs`) ``.

### Phase 3: Install (#127)
- [ ] Task 3.1: `lib/AAPP/Runner/Install.pm`: `@KIT_FILES` adds `CHEATSHEET.md` (§2.1); `t/core/install.t`: `@CLONE_PARTS` and `test_install_copies_examples_and_docs` (§2.4); `lib/docs/core/install.md` line 41: "copies `examples/`, `docs/`, `CHEATSHEET.md`, `COOKBOOK.md` and `MANUAL.md`".

### Phase 4: Verification
- [ ] Task 4.1: `grep -rn` `_issues_schema`, `Issue ID`, `KIT_FILES`, `CLONE_PARTS`, `refs/notes/remote` across `lib`, `t`, `docs`, `.agents/CODEMAP.md`: every hit agrees with §2. Run `aapp test` in the plan's checkout: green.
- [ ] Task 4.2: Log every finding outside the Target Files as an issue (`aapp issue log`); none stays in chat only.

---

## 💥 4. Blast Radius & System Boundaries

### 📂 Target Files (Modifications & Additions)
- [ ] `lib/AAPP/Ledger/Issues.pm` -> `has_schema` (Task 1.1).
- [ ] `lib/AAPP/Adoption.pm` -> `_issues_schema` reuses `has_schema` (Task 1.1).
- [ ] `lib/docs/core/ledger_issues.md` -> Lookups bullet and test line (Task 1.1).
- [ ] `t/core/ledger_issues.t` -> `test_has_schema` (Task 1.1).
- [ ] `lib/AAPP/Runner/Init.pm` -> custom-ledger notice through `has_schema` (Task 1.2).
- [ ] `lib/docs/core/install.md` -> `test_init_issue_ledgers` and `test_install_copies_examples_and_docs` lines (Tasks 1.2, 3.1).
- [ ] `t/core/install.t` -> fresh-init assertion, `@CLONE_PARTS`, cheat sheet check (Tasks 1.2, 3.1).
- [ ] `lib/AAPP/Git/Remote.pm` -> `remote_refs` (Task 2.1).
- [ ] `lib/docs/core/git.md` -> `remote_refs` bullet and test line (Task 2.1).
- [ ] `t/core/git/remote.t` -> `test_remote_refs` (Task 2.1).
- [ ] `lib/AAPP/Runner/Note.pm` -> `pull_notes` fetches the present refs (Task 2.2).
- [ ] `lib/docs/verbs/note.md` -> pull wording and test line (Task 2.2).
- [ ] `t/verb/note.t` -> `test_note_pull_remote_with_one_ref` (Task 2.2).
- [ ] `docs/reference/05-ai-attribution-and-notes.md` -> `note pull` bullet (Task 2.3).
- [ ] `.agents/CODEMAP.md` -> `Remote` clause names `remote_refs` (Task 2.3).
- [ ] `lib/AAPP/Runner/Install.pm` -> `@KIT_FILES` adds `CHEATSHEET.md` (Task 3.1).
- [ ] `CHANGELOG.md` -> the plan's entry, written by `aapp commit`.

### 🛑 Out of Bounds (Do Not Touch)
- [ ] `lib/AAPP/Ledger.pm` -> the base `find` is reused as is.
- [ ] `lib/AAPP/Runner/Uninstall.pm` -> removes the whole share folder; nothing to change.

---

## ❓ 5. Open Questions (Optional / Gate)
*(None — design is fully specified)*

---

## 📦 6. Change Log & Refinement History
* **2026-12-27:** Plan frozen and activated into ⚡ In Development via freeze-start.
* **2026-12-27:** Design review taken in: `remote_refs` captures its output (`dir` only) and is exported; `pull_notes` reuses `@REFS` and ends with "holds no notes" when the remote has none; `Adoption.pm` drops `use AAPP::Ledger`.
* **2026-12-27:** Promoted from #127 with #130 and #176; each leftover located in the code, with its callers, tests and contract lines.
