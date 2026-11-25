# 🗺️ Plan P-210: Issue Lane Grammar
* **Created:** 2026-11-23 | **Last Refined:** 2026-11-24
* **Target Issue / Milestone:** none
* **Plan ID:** P-210
* **Changelog:** Changed: every issue command reads the grammar and answers through the result renderer; issue type from the project's list, stored in uppercase; one abort ends an open fix or withdraws the issue
* **Commit Mode:** microcommits
* **Changelog Mode:** plan
* **Status:** 🟣 Under Review
* **Base:** none
* **Group:** P-204
* **Commits:** none
<!-- AAPP-PROTOCOL:START v0.9.0 -->
<!-- AAPP-PROTOCOL:END -->

---

## 1. Context & Architectural Goal
The issue commands are the largest family of the kit. Today:
- `log` checks its type only against a regex;
- `hotfix` takes its text first;
- `fix` takes a why after each file;
- two commands abort: `issue fix <num> abort` ends an open fix, `issue abort <num>` withdraws the issue.

Each runner reads and prints for itself.

**Goal:** every issue command, and `aapp offline`, follows P-204 §2. Each declares its spec, reads through `AAPP::Util::args_read` and returns its result to the renderer (P-156). Issue types come from the project's list. One `abort` serves both cases, by the issue's state.

---

## 2. Technical Blueprint

### 2.1 Command forms
In the help notation of P-204 §2; `[ json ]` and `[ quiet ]` are the trailing flags.

| Today | After |
| :--- | :--- |
| `issue log <sev> <type> "<symptom>" [file <path>]… [branch <name>] [note "<text>"]` | `issue log <sev> <type> [ file <path> [ file <path> ]... ] [ branch <name> ] [ note "<text>" ] "<symptom>"` |
| `issue hotfix "<text>" [file <path>]… [branch <name>] [note "<text>"] [plan]` | `issue hotfix [ plan ] [ file <path> [ file <path> ]... ] [ branch <name> ] [ note "<text>" ] "<symptom>"` |
| `issue fix <num> [file <path> ["<why>"]]… [group <group>] [force]` | `issue fix ( <num> \| next-blocker ) [ file <path> [ file <path> ]... ] [ group <gid> ] [ force ] [ reason "<text>" ]` |
| `issue fix <num> abort` | `issue abort <num>`, an open fix (§2.3) |
| `issue abort <num> [reason "<text>"] [keep-branch] [force] [force-cleanup] [confirm]` | `issue abort <num> [ keep-branch ] [ force ] [ force-cleanup ] [ confirm ] [ reason "<text>" ]` |
| `issue queue <num> [urgent \| low \| remove]` | `issue queue <num> [ urgent \| low \| remove ]` |
| `issue close <id> [sha <sha>] [summary "<text>"]` | `issue close <id> [ sha <sha> ] [ summary "<text>" ]` |
| `issue list [<n> \| all] [confirm] [json]`, `list note <num>` | `issue list [ <n> \| all ] [ confirm ]`, `issue list note <num>` |
| `issue commit "<msg>"` | unchanged form |
| `issue branch <num> <name>` | unchanged form |
| `issue note <num> "<text>"` | unchanged form |
| `offline [mount \| unmount [force] \| on \| off \| status \| sync]` | `offline ( mount \| unmount [ force ] \| on \| off \| status \| sync )` |

- `fix` takes one `reason` for the files it declares, which is recorded in the mini plan and mirrored to the issue as a note, as the per-file why was.
- `list` loses its own `json` check: `json` is the trailing flag, and the document stays as `docs/reference/08-output-json.md` describes it.

### 2.2 Severity and type
- Both are positional and required in `issue log <sev> <type>`, each checked through `AAPP::Util::snake_word` (P-156).
- **Severity:** against `ISSUE_SEVERITIES` (`Critical High Medium Low`), stored in the list's spelling.
- **Type:**
  - checked against `aapp.issueTypes` (git config, a space-separated list, read in uppercase; default `DEFAULT_ISSUE_TYPES`, `CORE`), at most `ISSUE_TYPE_MAX_LEN` (32) characters, one snake word;
  - any case is accepted, and it is stored and printed in uppercase;
  - it says the area, the where, or what the issue is, as one short hint, never a description.
- Only `issue log` checks the list. `AAPP::Health` reads a row's type through the same helper and warns, never refuses, for a type not on the list: a row from a tracker, an old row, or a type removed from the list. Issue rows are historic and never change. `Health`'s own `@SEVERITIES` and `$TYPE_RE` leave; it uses the constants.
- Adoption gains `[SET-ISSUE-TYPES]` under "⚙️ Settings to Review": set `aapp.issueTypes`, the same on every clone of a team. `docs/reference/03-configuration-matrix.md` gains the key.

### 2.3 `issue abort` resolves by state
- An issue with an open fix (its mini plan `current/fix-<num>.md`): the fix ends, as `issue fix <num> abort` did. The mini plan, worktree and branch go, the issue stays queued, and the plugin step stays `issue.fix-abort`. The result's message names the second `abort` that withdraws the issue.
- An issue without an open fix: it is withdrawn, as today; the plugin step stays `issue.abort`.
- Withdrawing an issue with an open fix is two steps: each undoes one thing.
- A plugin's `do` line `issue abort <num>` (`lib/plugin_do.tsv`) resolves the same way, its reason as `reason "<text>"`; the offline replay follows.

### 2.4 The result of each command
Every command returns `{ rc, message, data, notices }`:
- `list` keeps its document (`shown`, `total`, `issues`);
- `log`, `hotfix`, `close`, `abort`, `queue`, `branch`, `note` and `commit` return the issue they touched as `data` (its id, and the cells they wrote);
- `fix` returns its mini plan and worktree.

The `docs/reference/08-output-json.md` page gains these documents.

### 🔄 Migration & Compatibility Strategy
- **Compatibility Mode**: `Clean Break`.
- **Fallback Inventory**: `None (Clean Break)`: `issue fix <num> abort`, the leading hotfix text and the per-file why leave the kit.

---

## 🔨 3. Implementation Steps & Execution Checklist
Order: step 5 of P-204, beside P-212, after P-206 (both change `Issue/Fix.pm`). Each task moves one command to its spec, `args_read` and its result. The tests already in `t/verb/issue.t` for each command (`lib/docs/verbs/issue.md`) are listed at refine with `aapp tdd`, against the test files the members before it leave; the new and changed tests are named here.

### 🧪 Required Tests (Failure & Boundary Assertions)
> Test assertions that must fail before implementation and pass upon completion. Format: `path::test_name -> asserts <condition>`

### Phase 1: Severity and type
- [ ] Task 1.1: `aapp.issueTypes`, the type and severity checks through `snake_word`, and `Health` warning (§2.2). Tests:
  - `t/verb/issue.t::test_log_default_type_core` -> with no `aapp.issueTypes`, `CORE` is the one type
  - `t/verb/issue.t::test_log_type_any_case_stored_upper` -> `core` and `Core` are stored as `CORE`
  - `t/verb/issue.t::test_log_type_not_on_list_refused` -> a type off the list, with a hyphen, or over 32 characters is refused before any write
  - `t/verb/issue.t::test_log_severity_from_kit_list` -> `high` is stored as `High`; an unknown severity is refused
  - `t/verb/issue.t::test_health_warns_type_off_list` -> a row whose type is off the list makes `Health` warn and exit 0
- [ ] Task 1.2: The adoption item `[SET-ISSUE-TYPES]`. Test:
  - `t/core/adoption.t::test_issue_types_item` -> `aapp init` lists `[SET-ISSUE-TYPES]` under "⚙️ Settings to Review"

### Phase 2: The commands, one task each
- [ ] Task 2.1: `issue log`. Test: `t/verb/issue.t::test_log_symptom_last` -> keywords in any order before the symptom; the symptom before a keyword is refused.
- [ ] Task 2.2: `issue hotfix`. Test: `t/verb/issue.t::test_hotfix_text_last` -> `plan`, files, branch and note before the text.
- [ ] Task 2.3: `issue fix` (`<num>` and `next-blocker`, `group`, `force`, `reason`). Test: `t/verb/issue.t::test_fix_one_reason_for_its_files` -> the reason is recorded in the mini plan and mirrored to the issue as a note.
- [ ] Task 2.4: `issue abort`, by state (§2.3), the `do` line and the offline replay. Tests:
  - `t/verb/issue.t::test_abort_ends_open_fix` -> with an open fix, the fix ends and the issue stays queued; the message names the second `abort`
  - `t/verb/issue.t::test_abort_withdraws_without_fix` -> without an open fix, the issue is withdrawn
  - `t/verb/issue.t::test_abort_do_line_resolves_by_state` -> a plugin's `do` line acts as the command does
- [ ] Task 2.5: `issue queue`. Tests: its tests in `issue.t`, named at refine.
- [ ] Task 2.6: `issue close`. Tests: its tests in `issue.t`, named at refine.
- [ ] Task 2.7: `issue list` and `issue list note`; the `json` check leaves. Test: `t/core/output_json.t::test_issue_list_json_parses` -> checked unchanged.
- [ ] Task 2.8: `issue commit`. Tests: its tests in `issue.t`, named at refine.
- [ ] Task 2.9: `issue branch`. Tests: its tests in `issue.t`, named at refine.
- [ ] Task 2.10: `issue note`. Tests: its tests in `issue.t`, named at refine.
- [ ] Task 2.11: `aapp offline` (`mount`, `unmount`, `on`, `off`, `status`, `sync`). Tests: its tests in `t/verb/offline.t`, named at refine.

### Phase 3: Contracts and documentation
- [ ] Task 3.1: Contracts `lib/docs/verbs/issue.md`, `lib/docs/verbs/offline.md`, `lib/docs/core/adoption.md`, each form in the help notation; `CHEATSHEET.md`.
- [ ] Task 3.2: The user pages this plan's change touches (P-204 §2): `docs/reference/02-cli-commands-and-verbs.md`, `docs/reference/01-lifecycle-state-machine.md`, `docs/reference/03-configuration-matrix.md`, `docs/reference/06-plugin-protocol.md`, `docs/reference/07-issue-protocol.md`, `docs/reference/08-output-json.md`, `docs/reference/13-planning-health-engine.md`, `docs/reference/14-agent-skills-and-slash-commands.md`, `docs/concepts/03-two-lane-governance.md`, `docs/guides/01-troubleshooting.md`, `docs/recipes/getting-started/solo-developer-workflow.md`, `docs/recipes/plugins-and-hooks/03-github-issues-tracker-plugin.md`, `docs/recipes/workflows/emergency-hotfixes.md`, `docs/recipes/workflows/refining-a-plan-to-freeze.md`, `MANUAL.md`; each re-checked against the code at refine. The type is described as the area, the where, or what the issue is, in one word.
- [ ] Task 3.3: The final member of P-204 gets the clean-up task for the shared texts that name issue commands: `templates/seeds/AGENTS.md`, `templates/seeds/issues.md`, `templates/checklists/execution-invariants.md`, `templates/skills/aapp-fix/SKILL.md`, `templates/skills/aapp-digest/SKILL.md`, `templates/skills/aapp-plan/SKILL.md`, `templates/skills/aapp-start/SKILL.md`.
- [ ] Task 3.4: Nothing in `ARCHITECTURE.md` or `.agents/CODEMAP.md`: P-204's `## Architecture & Codemap` holds the changes.

### Phase 4: Verification
- [ ] Task 4.1: Full suite (`aapp test strict quiet`); log every finding outside the Target Files as an issue (`aapp issue log`).

---

## 💥 4. Blast Radius & System Boundaries

### 📂 Target Files (Modifications & Additions)
> **Rule for Execution Agent:** You are strictly forbidden from modifying any files outside of this explicit list without prior human approval.
>
> **Authoring rule:** the **first** `backticked path` on a line is the target. Everything after it is prose.
- [ ] `lib/AAPP/Runner/Issue.pm` -> The issue words.
- [ ] `lib/AAPP/Runner/Issue/Log.pm` -> Severity and type positional, the symptom last; its `@SEVERITIES` leaves.
- [ ] `lib/AAPP/Runner/Issue/Hotfix.pm` -> Text last.
- [ ] `lib/AAPP/Runner/Issue/Fix.pm` -> One `reason`; the `abort` word leaves.
- [ ] `lib/AAPP/Runner/Issue/Abort.pm` -> Resolves by state.
- [ ] `lib/AAPP/Runner/Issue/Queue.pm` -> Spec and result.
- [ ] `lib/AAPP/Runner/Issue/Close.pm` -> Spec and result.
- [ ] `lib/AAPP/Runner/Issue/List.pm` -> Spec and result; its `json` check leaves.
- [ ] `lib/AAPP/Runner/Issue/Commit.pm` -> Spec and result.
- [ ] `lib/AAPP/Runner/Issue/Branch.pm` -> Spec and result.
- [ ] `lib/AAPP/Runner/Issue/Note.pm` -> Spec and result.
- [ ] `lib/AAPP/Runner/Offline.pm` -> Spec and result; the replay of `abort`.
- [ ] `lib/AAPP/Issue.pm` -> The fix abort shared by `abort`.
- [ ] `lib/AAPP/Health.pm` -> Severity and type through `snake_word`, a warning only.
- [ ] `lib/AAPP/Adoption.pm` -> `[SET-ISSUE-TYPES]`.
- [ ] `lib/AAPP/HookDispatcher.pm` -> The `do` line form.
- [ ] `lib/plugin_do.tsv` -> The `issue abort` line.
- [ ] `lib/docs/verbs/issue.md` -> The forms and tests.
- [ ] `lib/docs/verbs/offline.md` -> The forms and the replay.
- [ ] `lib/docs/core/adoption.md` -> The adoption item's test.
- [ ] `t/verb/issue.t` -> The commands' tests.
- [ ] `t/verb/offline.t` -> The offline tests.
- [ ] `t/core/adoption.t` -> The adoption item.
- [ ] `t/core/output_json.t` -> Checked unchanged.
- [ ] `CHEATSHEET.md` -> The forms.
- [ ] `docs/reference/02-cli-commands-and-verbs.md` -> The issue and offline forms.
- [ ] `docs/reference/01-lifecycle-state-machine.md` -> `issue abort` by state.
- [ ] `docs/reference/03-configuration-matrix.md` -> `aapp.issueTypes`.
- [ ] `docs/reference/06-plugin-protocol.md` -> The `do` line `issue abort`.
- [ ] `docs/reference/07-issue-protocol.md` -> `issue.abort` and `issue.fix-abort` from one `abort`; the type.
- [ ] `docs/reference/08-output-json.md` -> The issue commands' documents.
- [ ] `docs/reference/13-planning-health-engine.md` -> The type warning; hints naming issue commands.
- [ ] `docs/reference/14-agent-skills-and-slash-commands.md` -> `aapp-fix` and the skills naming `log` and `hotfix`.
- [ ] `docs/concepts/03-two-lane-governance.md` -> Issue lane commands.
- [ ] `docs/guides/01-troubleshooting.md` -> Issue commands in the fixes.
- [ ] `docs/recipes/getting-started/solo-developer-workflow.md` -> `issue log`, `issue fix`.
- [ ] `docs/recipes/plugins-and-hooks/03-github-issues-tracker-plugin.md` -> `do` lines.
- [ ] `docs/recipes/workflows/emergency-hotfixes.md` -> `issue hotfix`, `issue abort`.
- [ ] `docs/recipes/workflows/refining-a-plan-to-freeze.md` -> `issue log`.
- [ ] `MANUAL.md` -> The issue commands.

### 🧪 Required Test Files
> Test files that must prove this plan's failure cases. Frozen with the blast radius.

### 🛑 Out of Bounds (Do Not Touch)
- [ ] `lib/AAPP/Hooks/WriteGuard.pm` -> Unchanged.
- [ ] `lib/AAPP/Runner/Pickup/Draft.pm` -> P-213 moves `pickup draft … issue <sev> <type>` to `snake_word`.
- [ ] `templates/` -> The shared texts are the final member's (Task 3.3).

---

## ❓ 5. Open Questions (Optional / Gate)
*(None — design is fully specified)*

---

## 📦 6. Change Log & Refinement History
* **2026-11-24:** Aligned with P-204 §2: every issue command and `offline`, one task each, through `args_read` and the result renderer; severity and type positional through `snake_word`, the type list in `aapp.issueTypes`, uppercase, `Health` warns only, the adoption item; `fix` and `abort` take `reason "<text>"`; the shared texts go to the final member.
* **2026-11-23:** The user documentation its change touches is this plan's own work: the pages join the Target Files, with a task (P-204 §2).
* **2026-11-23:** Cut from P-156 (Argument Order) for group P-204; command forms agreed in chat; the test inventory follows at refine, once the members before it have landed.
