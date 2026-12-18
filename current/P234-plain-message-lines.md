# 🗺️ Plan P-234: Plain Message Lines
* **Created:** 2026-12-18 | **Last Refined:** 2026-12-18
* **Target Issue / Milestone:** #309
* **Plan ID:** P-234
* **Changelog:** Changed: message lines carry no icon and no prefix repeating the command or the tag; step names stay, and views keep their icons
* **Commit Mode:** microcommits
* **Changelog Mode:** plan
* **Status:** ⚡ In Development
* **Base:** `ea887104` (develop)
* **Worktree:** .workspace/P234 (plan/P234-plain-message-lines)
* **Commits:** `1c3d2496`, `2ea2f196`, `3ef862d0`, `769e6c21`, `4d03741f`, `c4404002`, `9c1dcc69`, `9fef8085`, `e7295820`, `3ffbfd3b`, `9d76e0f3`, `6926d7ee`, `8b00423a`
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
P-230 made every message one line, `[ TAG ] [ <command>:<word> ] <message>`: the tag says the outcome, the second bracket the command. The message text still repeats both, as it did before: `[ NOTICE ] [ plan:commit ] 📝 [Plan] P-233 committed`, `[ ERROR  ] [ plan:done ] [Done Refusal] …`. About 290 strings in `lib/` start with an icon and about 380 with a bracketed prefix.

The goal: a message is plain text after the line's own tag and command. Icons and prefixes that only repeat the command, the hook or the outcome leave; a prefix naming a step inside a command (`[Integrate]`, `[Lock]`, `[Test Gate]`) stays. Views keep their icons. A scan test keeps the rule.

---

## 2. Technical Blueprint

### 2.1 Messages and views
- **A message** is text given to `AAPP::Logger::print_msg`, `AAPP::Logger::hook_refuse` or `AAPP::Runner::refusal`, a result's `message`, and the `$message` of a function's `(rc, $message)` return (P-230 §2.2).
- **A view** is everything else a person reads: a result's `view` lines (the status board, plan status, help, list tables, group info, hooks list), the status registry's glyphs and lane headings (`AAPP::Config`), the adoption checklist headings (`AAPP::Adoption`), templates, and the JSON document. Views are out of this plan.
- A status written inside a message with its glyph (`🔷 Frozen`, from the registry's rendering) is data, not an icon of the message: it stays.

### 2.2 The rule for a message
- **No icon of its own:** no emoji or pictograph (`📝 ✅ ❌ ⚠️ ℹ️ 🚀 📜 🧪 …`) anywhere in the message text. Continuation lines keep their three-space indentation.
- **No prefix that repeats the line:** a leading `[…]` goes when every word in it is a command word, a hook name or an outcome word:
  - command words: the verbs of `lib/verbs.tsv` and the words of their runners (`lib/AAPP/Runner/<Noun>/<Word>.pm`, `FreezeStart` read as `freeze-start`), any case, hyphenated words as one word;
  - hook names: `pre-commit`, `commit-msg`, `post-commit`, `post-rewrite`, `pre-commit-develop`, `write-guard`;
  - outcome words: `Refusal`, `Refused`, `Error`, `Violation`, `Notice`, `Warning`, `Reminder` (the tag already says them).
- **A prefix naming a step stays,** without its outcome word and without the printing command's own word: the table in §2.3 lists every prefix in `lib/` today.
- Text after a removed prefix keeps its first letter as written; a message is not reworded otherwise, except where §2.3 says its text names the subject instead.

### 2.3 The prefixes in `lib/` today
| Decision | Prefixes |
| :--- | :--- |
| **Go** (command, hook or outcome words only) | `[AI]`, `[Abort]`, `[Abort Refusal]`, `[Active Refusal]`, `[Amend]`, `[Commit]`, `[Commit-Msg Violation]`, `[Companion]`, `[Done]`, `[Done Refusal]`, `[Draft]`, `[Draft Refusal]`, `[Freeze]`, `[Freeze Refusal]`, `[Freeze-Start Refusal]`, `[Group]`, `[Hooks]`, `[Init]`, `[Issue]`, `[Issues]`, `[Note]`, `[Notice]`, `[Offline]`, `[Pause]`, `[Plan]`, `[Plugins]`, `[Pre-Commit]`, `[Pre-Commit Error]`, `[Pre-Commit Notice]`, `[Pre-Commit Reminder]`, `[Pre-Commit Violation]`, `[Release]`, `[Restore]`, `[Restore Refusal]`, `[Resume]`, `[Start]`, `[Start Refusal]`, `[TDD]`, `[TDD Refusal]` |
| **Go** (names the command or hook in other words) | `[AAPP Guard]` (pre-commit), `[Plan Switchboard]` (`aapp plan`), `[Project Resumed]` (`pause:resume`) |
| **Go, the text names the subject** | `[Active Buffer]`: `Could not write the active plan buffer <buf> or <buf>.prev.`, `Active plan set to '<pid>'.`, `Active plan swapped back to '<was>' (previous: '<cur>').`, `Could not write the previous active plan buffer <prev>: <err>`, `Active plan buffer cleared; plans are found by auto-discovery again.`; `[Integration Block]`: `Integration blocked: plan '<pid>' accumulated <count> emergency fixes (limit <max>).` |
| **Trimmed** to the step | `[Release Pre-Flight]` → `[Pre-Flight]`, `[Release Rollback]` → `[Rollback]`, `[Pre-Commit Quarantine]` → `[Quarantine]`, `[Cleanup Refused]` → `[Cleanup]`, `[Config Refusal]` → `[Config]`, `[Governance Refusal]` → `[Governance]`, `[Hook Refusal]`, `[Hook Warning]`, `[Hook Notice]` → `[Hook]`, `[Land Refusal]` → `[Land]`, `[Schema Warning]` → `[Schema]` |
| **Stay** (a step or a subject) | `[Activation Gate]`, `[Attribution]`, `[Check Contract]`, `[Cleanup]`, `[Doc]`, `[Fix Cell]`, `[Integrate]`, `[Issue Row]`, `[Issues Table]`, `[Lock]`, `[Phase B]`, `[Pickup Routing]`, `[Planning Health]`, `[Plugin]`, `[Reachability]`, `[Roadmap Drift]`, `[Scratch]`, `[Session]`, `[Shared Doc]`, `[Squash]`, `[Template]`, `[Test Gate]`, `[Test Runner]`, `[Work Queue]` |
| **Not a message** | `[EVENT]` (the log file's event line) |

### 2.4 The guard (`t/core/runner.t`)
- Two scans over `lib/` and `aapp`, reading the files as text (no kit parser), each listing every hit as `<file>:<line>`:
  - `test_messages_without_icons`: no string literal given as a message (the first text argument of `print_msg`, `hook_refuse` and `refusal`, the value of `message =>`, the text of `return ( RETURN_…, '…' )`) holds an icon.
  - `test_messages_without_repeated_prefix`: no such literal starts with a prefix §2.2 removes; the command words are read from `lib/verbs.tsv` and the runner file names, the hook names and outcome words are listed in the test.
- A message built from a variable is not scanned: the tasks cover those by reading the code (§3).

### 2.5 Out of scope
- The hook scripts in `.githooks/` and their templates (`templates/aapp-commit-msg`, `templates/blast-radius-guard.sh`): their own lines print when Perl or the kit cannot be found, before Logger exists.
- Views (§2.1) and the log file's format.

### 🔄 Migration & Compatibility Strategy
- **Compatibility Mode**: `Clean Break`
- **Fallback Inventory**: `None (Clean Break)`

---

## 🔨 3. Implementation Steps & Execution Checklist
Each task applies §2.2 and §2.3 to its modules: string literals, messages built in variables or `sprintf`, and local message helpers (`$say->(…)`); it updates the tests that match the changed text in the same commit, so the suite is green after each task. Views in the same modules stay as they are.

### Phase 1: The guard
- [ ] Task 1.1: Write `test_messages_without_icons` and `test_messages_without_repeated_prefix` in `t/core/runner.t` with their lines in `lib/docs/core/runner.md`; watch both fail, listing the sites.

### Phase 2: Shared library modules
- [ ] Task 2.1: `lib/AAPP/Plan.pm` (about 120 prefixes: the plan lifecycle's refusals and steps).
- [ ] Task 2.2: `lib/AAPP/Issue.pm`, `lib/AAPP/MiniPlan.pm`.
- [ ] Task 2.3: `lib/AAPP/Health.pm`, `lib/AAPP/Doc.pm`, `lib/AAPP/Attribution.pm`, `lib/AAPP/Governance.pm`, `lib/AAPP/Config.pm` (its messages; the registry's glyphs and headings stay).
- [ ] Task 2.4: `lib/AAPP/Hook.pm`, `lib/AAPP/HookDispatcher.pm`, `lib/AAPP/Paths.pm`, `lib/AAPP/Pause.pm`, `lib/AAPP/Sync.pm`, `lib/AAPP/Adoption.pm` (its messages; the checklist headings stay).

### Phase 3: Hooks
- [ ] Task 3.1: `lib/AAPP/Hooks/PreCommit.pm`, `lib/AAPP/Hooks/CommitMsg.pm`, `lib/AAPP/Hooks/PostRewrite.pm`, `lib/AAPP/Hooks/WriteGuard.pm` (its message text; the JSON decision document is a protocol, its `reason` a message).

### Phase 4: Commands, one task per noun
- [ ] Task 4.1: `plan`: `lib/AAPP/Runner/Plan.pm` and `lib/AAPP/Runner/Plan/*.pm` (`Abort`, `Active`, `Block`, `Closes`, `Commit`, `ConflictCheck`, `ConflictFree`, `Done`, `Draft`, `Freeze`, `FreezeStart`, `Queue`, `Rebase`, `Rename`, `Restore`, `Start`, `Status` (its final message only), `Tdd`, `Unblock`).
- [ ] Task 4.2: `group`: `lib/AAPP/Runner/Group.pm` and `Group/Add`, `Done`, `Info` (its final message only), `Landing`, `Merge`, `Order`, `Remove`.
- [ ] Task 4.3: `amend`: `lib/AAPP/Runner/Amend.pm`.
- [ ] Task 4.4: `commit`, `note`, `ai`: `lib/AAPP/Runner/Commit.pm`, `Commit/Request.pm`, `Note.pm`, `Note/Stage.pm`, `Note/Status.pm`, `Ai.pm`, `Ai/Credits.pm`, `Ai/Lax.pm`, `Ai/None.pm`, `Ai/Notes.pm`, `Ai/Status.pm`, `Ai/Strict.pm`.
- [ ] Task 4.5: `hooks`, `plugins`, `test`: `lib/AAPP/Runner/Hooks.pm` (its messages; the hooks list states stay), `Hooks/Hash.pm`, `Hooks/Test.pm`, `Plugins/List.pm` (its final message only), `Test.pm`.
- [ ] Task 4.6: setup: `lib/AAPP/Runner/Init.pm`, `Install.pm`, `Upgrade.pm`, `Uninstall.pm`, `Develop.pm`.
- [ ] Task 4.7: `release`, `offline`, `pause`, `companion`: `lib/AAPP/Runner/Release.pm`, `Offline.pm`, `Pause/Hold.pm`, `Pause/Resume.pm`, `Pause/Status.pm`, `Companion.pm`, `Companion/Add.pm`, `Companion/Push.pm`, `Companion/Remove.pm`.
- [ ] Task 4.8: `status`: `lib/AAPP/Runner/Status.pm` (its messages and notices only; the board is a view).

### Phase 5: Verification & Documentation
- [ ] Task 5.1: Both scans pass; `aapp test` (all suites) and the syntax checks are green.
- [ ] Task 5.2: `docs/reference/10-integration-and-rebase.md` quotes the done refusal and the pre-commit reminder as they now print.
- [ ] Task 5.3: `.agents/PROJECT.MD` §4 *Messages*: a message carries no icon and no prefix repeating the command, the hook or the outcome; a step name may lead it.
- [ ] Task 5.4: `.agents/CODEMAP.md`: the Logger entry states the same rule next to `print_msg`.
- [ ] Task 5.5: Every finding outside the Target Files is logged (`aapp issue log`); a trivial one inside them is fixed here.

### 3.6 Test inventory
- **New** (`t/core/runner.t`, contract `lib/docs/core/runner.md`):
  - `test_messages_without_icons` -> no message literal in `lib/` or `aapp` holds an icon
  - `test_messages_without_repeated_prefix` -> no message literal starts with a prefix made only of command words, hook names and outcome words
- **Altered:** `t/core/runner.t::test_line_names_command` (its hook refusal sample drops `[Commit-Msg Violation]`); every test whose expected text holds a removed icon or prefix, found by each task's run and changed in that task's commit (the suites under `t/core/`, `t/verb/`, `t/actions/`).
- **Checked, unchanged:** the view tests (`t/verb/status.t` board lines, `t/core/plan_states.t` glyphs, `t/core/output_json.t`).

---

## 💥 4. Blast Radius & System Boundaries
*Defines exactly what files may be modified or created. Serves as a strict boundary wall for execution.*

### 📂 Target Files (Modifications & Additions)
> **Rule for Execution Agent:** You are strictly forbidden from modifying any files outside of this explicit list without prior human approval.
>
> **Authoring rule:** the **first** `backticked path` on a line is the target. Everything after it is prose — the pre-commit hook ignores it, so naming another file in a description does *not* grant access to it. To add a second file, give it its own line. (`NEW FILE` and similar markers are skipped, so the path after them is used.)
- [ ] `t/core/runner.t` -> the two scans (Task 1.1); the hook sample (altered)
- [ ] `lib/docs/core/runner.md` -> the scans' lines (Task 1.1)
- [ ] `lib/AAPP/Plan.pm` -> Task 2.1
- [ ] `lib/AAPP/Issue.pm` -> Task 2.2
- [ ] `lib/AAPP/MiniPlan.pm` -> Task 2.2
- [ ] `lib/AAPP/Health.pm` -> Task 2.3
- [ ] `lib/AAPP/Doc.pm` -> Task 2.3
- [ ] `lib/AAPP/Attribution.pm` -> Task 2.3
- [ ] `lib/AAPP/Governance.pm` -> Task 2.3
- [ ] `lib/AAPP/Config.pm` -> Task 2.3
- [ ] `lib/AAPP/Hook.pm` -> Task 2.4
- [ ] `lib/AAPP/HookDispatcher.pm` -> Task 2.4
- [ ] `lib/AAPP/Paths.pm` -> Task 2.4
- [ ] `lib/AAPP/Pause.pm` -> Task 2.4
- [ ] `lib/AAPP/Sync.pm` -> Task 2.4
- [ ] `lib/AAPP/Adoption.pm` -> Task 2.4
- [ ] `lib/AAPP/Hooks/PreCommit.pm` -> Task 3.1
- [ ] `lib/AAPP/Hooks/CommitMsg.pm` -> Task 3.1
- [ ] `lib/AAPP/Hooks/PostRewrite.pm` -> Task 3.1
- [ ] `lib/AAPP/Hooks/WriteGuard.pm` -> Task 3.1
- [ ] `lib/AAPP/Runner/Plan.pm` -> Task 4.1
- [ ] `lib/AAPP/Runner/Plan/` -> Task 4.1, the plan word runners
- [ ] `lib/AAPP/Runner/Group.pm` -> Task 4.2
- [ ] `lib/AAPP/Runner/Group/` -> Task 4.2, the group word runners
- [ ] `lib/AAPP/Runner/Amend.pm` -> Task 4.3
- [ ] `lib/AAPP/Runner/Commit.pm` -> Task 4.4
- [ ] `lib/AAPP/Runner/Commit/Request.pm` -> Task 4.4
- [ ] `lib/AAPP/Runner/Note.pm` -> Task 4.4
- [ ] `lib/AAPP/Runner/Note/` -> Task 4.4, `Stage` and `Status`
- [ ] `lib/AAPP/Runner/Ai.pm` -> Task 4.4
- [ ] `lib/AAPP/Runner/Ai/` -> Task 4.4, the ai word runners
- [ ] `lib/AAPP/Runner/Hooks.pm` -> Task 4.5
- [ ] `lib/AAPP/Runner/Hooks/` -> Task 4.5, `Hash` and `Test`
- [ ] `lib/AAPP/Runner/Plugins/List.pm` -> Task 4.5
- [ ] `lib/AAPP/Runner/Test.pm` -> Task 4.5
- [ ] `lib/AAPP/Runner/Init.pm` -> Task 4.6
- [ ] `lib/AAPP/Runner/Install.pm` -> Task 4.6
- [ ] `lib/AAPP/Runner/Upgrade.pm` -> Task 4.6
- [ ] `lib/AAPP/Runner/Uninstall.pm` -> Task 4.6
- [ ] `lib/AAPP/Runner/Develop.pm` -> Task 4.6
- [ ] `lib/AAPP/Runner/Release.pm` -> Task 4.7
- [ ] `lib/AAPP/Runner/Offline.pm` -> Task 4.7
- [ ] `lib/AAPP/Runner/Pause/` -> Task 4.7, `Hold`, `Resume` and `Status`
- [ ] `lib/AAPP/Runner/Companion.pm` -> Task 4.7
- [ ] `lib/AAPP/Runner/Companion/` -> Task 4.7, `Add`, `Push` and `Remove`
- [ ] `lib/AAPP/Runner/Status.pm` -> Task 4.8
- [ ] `t/core/` -> the tests matching changed message text, each with its task
- [ ] `t/verb/` -> the tests matching changed message text, each with its task
- [ ] `t/actions/` -> the scenario actions matching changed message text, each with its task
- [ ] `docs/reference/10-integration-and-rebase.md` -> Task 5.2
- [ ] `.agents/PROJECT.MD` -> Task 5.3
- [ ] `.agents/CODEMAP.md` -> Task 5.4

### 🛑 Out of Bounds (Do Not Touch)
- [ ] `.githooks/` -> the hook scripts print before Logger exists (§2.5)
- [ ] `templates/` -> the hook script templates and document templates are views or pre-Logger output (§2.5)
- [ ] `lib/AAPP/Logger.pm` -> the line format stays as P-230 made it
- [ ] `lib/AAPP/Text.pm` -> its emoji helpers read plan documents, not messages
- [ ] `lib/AAPP/Doc/Plan.pm` -> plan document fields hold status glyphs (data)

### Amendments
- **R1** 2026-12-18 · P-234 · `lib/AAPP/Output.pm` · Governance Gate Refusal/Warning prefixes repeat the outcome; the prefix scan flags them — approved (Lorand Veres)
- **R2** 2026-12-18 · P-234 · `lib/AAPP/State.pm` · plan_tdd_correspondence prints a caller-given [$label] prefix the prefix scan flags; messages go plain, $label dropped — approved (Lorand Veres)

---

## ❓ 5. Open Questions (Optional / Gate)
* [x] **Q1 — the prefix table (§2.3).** Settled: the table stands as written. Status findings keep their subject prefix; `[AAPP Guard]` and `[Project Resumed]` go; `[Active Buffer]` and `[Integration Block]` go and their text names the subject.

---

## 📦 6. Change Log & Refinement History
* **2026-12-18:** Plan frozen and activated into ⚡ In Development via freeze-start.
*Tracks how the plan evolved across sessions.*
