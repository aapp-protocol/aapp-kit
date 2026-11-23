# 🗺️ Plan P-210: Issue Lane Grammar
* **Created:** 2026-11-23 | **Last Refined:** 2026-11-23
* **Target Issue / Milestone:** none
* **Plan ID:** P-210
* **Changelog:** Changed: issue commands take the grammar: log and hotfix with keywords and the symptom last, fix with one why last, abort ends an open fix or withdraws the issue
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
The issue commands are the largest family outside the grammar of P-204 §2 (`aapp <noun> <action> <target> [<keyword> <value>]… ["free text"]`): `log` holds severity and type in positions before its symptom, `hotfix` takes its text first, `fix` takes a why after each file, and two commands abort: `issue fix <num> abort` ends an open fix, `issue abort <num>` withdraws the issue.

**Goal:** the issue commands follow the grammar through P-156's argument reader, and one `abort` serves both cases by the issue's state.

---

## 2. Technical Blueprint

### 2.1 Command forms
| Today | After |
| :--- | :--- |
| `issue log <sev> <type> "<symptom>" [file <path>]… [branch <name>] [note "<text>"]` | `issue log sev <sev> type <type> [file <path>]… [branch <name>] [note "<text>"] "<symptom>"` |
| `issue hotfix "<text>" [file <path>]… [branch <name>] [note "<text>"] [plan]` | `issue hotfix [plan] [file <path>]… [branch <name>] [note "<text>"] "<symptom>"` |
| `issue fix <num> [file <path> ["<why>"]]… [force]` | `issue fix <num> [file <path>]… [force] ["<why>"]` |
| `issue fix <num> abort` | `issue abort <num> …`, an open fix (§2.2) |
| `issue abort <num> [reason "<text>"] [keep-branch] [force] [force-cleanup] [confirm]` | `issue abort <num> [keep-branch] [force] [force-cleanup] [confirm] ["<reason>"]` |

`sev` and `type` stay required. The other issue commands already follow the grammar and stay: `fix next-blocker`, `fix <num> group <gid>`, `queue`, `close`, `list`, `commit`, `branch`, `note`.

### 2.2 `issue abort` resolves by state
- An issue with an open fix (its mini plan `current/fix-<num>.md`): the fix ends, as `issue fix <num> abort` did: the mini plan, worktree and branch go, the issue stays queued; the plugin step stays `issue.fix-abort`. The message names the second `abort` that withdraws the issue.
- An issue without an open fix: it is withdrawn, as today; the plugin step stays `issue.abort`.
- Withdrawing an issue with an open fix is two steps: each undoes one thing.
- A plugin's `do` line `issue abort <num>` (`lib/plugin_do.tsv`) resolves the same way; its reason is trailing text.

### 2.3 Arguments
Every changed command reads its arguments through `AAPP::Util::args_read` (P-156): unknown tokens, a missing required keyword and text not last are refused before any write.

### 🔄 Migration & Compatibility Strategy
- **Compatibility Mode**: `Clean Break`.
- **Fallback Inventory**: `None (Clean Break)`: `issue fix <num> abort`, the positional `<sev> <type>`, the leading hotfix text, the per-file why and the `reason` keyword leave the kit.

---

## 🔨 3. Implementation Steps & Execution Checklist

### Phase 1: Commands
- [ ] Task 1.1: `log` and `hotfix` (§2.1) through the reader.
- [ ] Task 1.2: `fix` with one why last; `fix <num> abort` removed.
- [ ] Task 1.3: `abort` resolves by state (§2.2); the `do` line and the offline replay follow.

### Phase 2: Words and docs
- [ ] Task 2.1: Contract `lib/docs/verbs/issue.md`; `CHEATSHEET.md`; the seeds, skills and invariants that name the old forms.

### Phase 3: Verification
- [ ] Task 3.1: Test inventory at refine (`aapp tdd`), against the test files as the members before it leave them; full suite (`aapp test strict quiet`).
- [ ] Task 3.2: Nothing in `ARCHITECTURE.md` or `.agents/CODEMAP.md`: P-204's `## Architecture & Codemap` holds the changes.
- [ ] Task 3.3: Log every finding outside the Target Files as an issue (`aapp issue log`).


### Phase 4: User documentation
- [ ] Task 4.1: The user pages this plan's change touches, in its own Target Files (P-204 §2): `docs/reference/02-cli-commands-and-verbs.md`, `docs/reference/01-lifecycle-state-machine.md`, `docs/reference/06-plugin-protocol.md`, `docs/reference/07-issue-protocol.md`, `docs/reference/13-planning-health-engine.md`, `docs/reference/14-agent-skills-and-slash-commands.md`, `docs/concepts/03-two-lane-governance.md`, `docs/guides/01-troubleshooting.md`, `docs/recipes/getting-started/solo-developer-workflow.md`, `docs/recipes/plugins-and-hooks/03-github-issues-tracker-plugin.md`, `docs/recipes/workflows/emergency-hotfixes.md`, `docs/recipes/workflows/refining-a-plan-to-freeze.md`, `MANUAL.md`; each re-checked against the code at refine.
---

## 💥 4. Blast Radius & System Boundaries

### 📂 Target Files (Modifications & Additions)
> **Rule for Execution Agent:** You are strictly forbidden from modifying any files outside of this explicit list without prior human approval.
>
> **Authoring rule:** the **first** `backticked path` on a line is the target. Everything after it is prose.
- [ ] `lib/AAPP/Runner/Issue/Log.pm` -> Keywords, symptom last.
- [ ] `lib/AAPP/Runner/Issue/Hotfix.pm` -> Text last.
- [ ] `lib/AAPP/Runner/Issue/Fix.pm` -> One why last; `abort` word removed.
- [ ] `lib/AAPP/Runner/Issue/Abort.pm` -> Resolves by state.
- [ ] `lib/AAPP/Runner/Issue.pm` -> Words.
- [ ] `lib/AAPP/Issue.pm` -> The fix abort shared by `abort`.
- [ ] `lib/AAPP/HookDispatcher.pm` -> The `do` line form.
- [ ] `lib/AAPP/Runner/Offline.pm` -> Offline replay of `abort`.
- [ ] `lib/plugin_do.tsv` -> The `issue abort` line.
- [ ] `lib/docs/verbs/issue.md` -> The forms.
- [ ] `lib/docs/verbs/offline.md` -> Replay.
- [ ] `t/verb/issue.t` -> The forms.
- [ ] `CHEATSHEET.md` -> The forms.
- [ ] `templates/seeds/AGENTS.md` -> Issue commands.
- [ ] `templates/seeds/issues.md` -> The ledger role note.
- [ ] `templates/checklists/execution-invariants.md` -> `hotfix` form.
- [ ] `templates/skills/aapp-fix/SKILL.md` -> `fix`, `abort`.
- [ ] `templates/skills/aapp-digest/SKILL.md` -> `log` form.
- [ ] `templates/skills/aapp-plan/SKILL.md` -> `log` form.
- [ ] `templates/skills/aapp-start/SKILL.md` -> `hotfix` form.
- [ ] `docs/reference/02-cli-commands-and-verbs.md` -> The issue command forms.
- [ ] `docs/reference/01-lifecycle-state-machine.md` -> `issue abort` by state.
- [ ] `docs/reference/06-plugin-protocol.md` -> The `do` line `issue abort`.
- [ ] `docs/reference/07-issue-protocol.md` -> `issue.abort` and `issue.fix-abort` from one `abort`.
- [ ] `docs/reference/13-planning-health-engine.md` -> Hints naming issue commands.
- [ ] `docs/reference/14-agent-skills-and-slash-commands.md` -> `aapp-fix` and the skills naming `log` and `hotfix`.
- [ ] `docs/concepts/03-two-lane-governance.md` -> Issue lane commands.
- [ ] `docs/guides/01-troubleshooting.md` -> Issue commands in the fixes.
- [ ] `docs/recipes/getting-started/solo-developer-workflow.md` -> `issue log`, `issue fix`.
- [ ] `docs/recipes/plugins-and-hooks/03-github-issues-tracker-plugin.md` -> `do` lines.
- [ ] `docs/recipes/workflows/emergency-hotfixes.md` -> `issue hotfix`, `issue abort`.
- [ ] `docs/recipes/workflows/refining-a-plan-to-freeze.md` -> `issue log`.
- [ ] `MANUAL.md` -> The issue commands.

### 🛑 Out of Bounds (Do Not Touch)
- [ ] `lib/AAPP/Hooks/WriteGuard.pm` -> Unchanged.

---

## ❓ 5. Open Questions (Optional / Gate)
*(None — design is fully specified)*

---

## 📦 6. Change Log & Refinement History
* **2026-11-23:** The user documentation its change touches is this plan's own work: the pages join the Target Files, with a task (P-204 §2).
* **2026-11-23:** Cut from P-156 (Argument Order) for group P-204; command forms agreed in chat; the test inventory follows at refine, once the members before it have landed.
