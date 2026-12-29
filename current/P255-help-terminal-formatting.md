# 🗺️ Plan P-255: Help Terminal Formatting
* **Created:** 2026-12-27
* **Last Refined:** 2026-12-28
* **Target Issue:** #233
* **Plan ID:** P-255
* **Changelog:** Changed: `aapp help <verb>` prints each form of the verb once, on its own, in place of all forms on one line; forms and the catalog's descriptions are wrapped to `aapp.statusOutputWidth`
* **Commit Mode:** microcommits
* **Changelog Mode:** plan
* **Status:** ⚡ In Development
* **Base:** `960b727a` (develop)
* **Worktree:** .workspace/P255 (plan/P255-help-terminal-formatting)
* **Commits:** `eba9ca46`, `e45ffa9e`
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
`aapp help` already wraps a contract's text, drops its backticks and lists a verb's forms one per line. Three parts still ignore the output width:
- the first line of `aapp help <verb>`: every form of the verb on one line, repeated right below as the list of forms;
- a long form, printed on one line;
- the catalog's descriptions, up to 139 characters.

**Goal:** each form is shown once, and every form, description and paragraph of help keeps to `aapp.statusOutputWidth` (default 85).

---

## 2. Technical Blueprint
Only the text views in `lib/AAPP/Runner/Help.pm` change. They use the existing `help_width`, `AAPP::Text::out_wrap` and `forms_of`; no new helper module and no new setting.

### One verb (`verb_view`)
- The forms open the help, one after another, each starting in column 0 and wrapped with its further lines indented 4 spaces. A verb with one form looks the same.
- The line holding all forms is no longer printed.
- A verb without a contract has no forms: its line `aapp <verb> — <description>` is printed, wrapped the same way.
- `aapp help version` keeps the kit's version as its first line.
- The text below the forms, `full`, and the last line naming `aapp help <verb> full` stay.

```text
aapp issue log <sev> <type> [ file <path> [ file <path> ]... ] [ branch <name> ] [
    note "<text>" ] "<symptom>"
aapp issue queue <num> [ urgent | low | remove ]
```

### The catalog (`catalog_view`)
- A description wraps with its further lines under its first word (column 17).
- The sentence `Run 'aapp help <command>' …` is wrapped.
- The examples are printed as they are: they are commands to copy, and fit the default width.

```text
  hooks          Lifecycle hooks: list the registry and its integrity, the events
                 catalog, a dry run of an event, a handler's registry line
```

### What does not change
- `json`: `synopsis`, `forms`, `text`, `legend` and `tiers` keep their content, unwrapped.
- The width comes from the setting, not from the terminal, so output is the same in a pipe. A word longer than the width stays whole.
- The contracts and `lib/verbs.tsv` keep their text.

### 🔄 Migration & Compatibility Strategy
- **Compatibility Mode**: `Clean Break` (Default)
- **Fallback Inventory**: `None (Clean Break)`

---

## 🔨 3. Implementation Steps & Execution Checklist

### Phase 1: One verb
- [ ] Task 1.1: Alter the tests in `t/verb/help.t`, seen failing first:
  - `test_verb_text_wrapped_one_form_per_line`: `aapp help issue` opens with its forms, each starting in column 0 and none missing or repeated; no line is wider than the width; the contract's first line is not printed whole.
  - `test_help_verb_is_short` and `test_help_verb_full`: the output opens with the contract's forms, compared without wrapping, in place of the synopsis on line 1.
- [ ] Task 1.2: Alter `test_daily_verbs_in_agent_reference` in `t/core/verb_contracts.t`: `aapp help <verb>` prints every form of its contract, compared without wrapping.
- [ ] Task 1.3: Add `test_every_verb_fits_width` to `t/verb/help.t`, seen failing first: for every verb of `lib/verbs.tsv`, short and `full`, no line of several words is wider than the width.
- [ ] Task 1.4: `verb_view` in `lib/AAPP/Runner/Help.pm`.

### Phase 2: The catalog
- [ ] Task 2.1: Add `test_catalog_wrapped` to `t/verb/help.t`, seen failing first: no line of `aapp help` is wider than the default width; at width 60 the descriptions still keep to it, their further lines start in column 17, and each verb's whole description is there.
- [ ] Task 2.2: `catalog_view` in `lib/AAPP/Runner/Help.pm`.

### Phase 3: Documentation & Verification
- [ ] Task 3.1: Contracts: `lib/docs/verbs/help.md` (Ingress, Effects, the altered and new test lines) and `lib/docs/core/verb_contracts.md` (its test line).
- [ ] Task 3.2: User pages: `CHEATSHEET.md` (the `aapp help <verb>` row), `docs/reference/02-cli-commands-and-verbs.md` (`aapp help`), `docs/reference/03-configuration-matrix.md` (`aapp.statusOutputWidth` is read by `aapp help` too).
- [ ] Task 3.3: `ARCHITECTURE.md` (its sentence that `aapp help` never renders contracts becomes: it renders the verb's contract) and `.agents/CODEMAP.md` (the `AAPP::Runner::Help` entry).
- [ ] Task 3.4: Run the unchanged readers of help output: `t/verb/amend.t`, `t/core/install.t`, `t/core/runner.t`, `t/core/test_engine.t`; then the full `aapp test`; all pass.

---

## 💥 4. Blast Radius & System Boundaries

### 📂 Target Files (Modifications & Additions)
> **Rule for Execution Agent:** You are strictly forbidden from modifying any files outside of this explicit list without prior human approval.
- [ ] `lib/AAPP/Runner/Help.pm` -> `verb_view` and `catalog_view`.
- [ ] `t/verb/help.t` -> Three altered tests, `test_catalog_wrapped`, `test_every_verb_fits_width`.
- [ ] `t/core/verb_contracts.t` -> `test_daily_verbs_in_agent_reference`.
- [ ] `lib/docs/verbs/help.md` -> The forms, the wrapping, and the tests.
- [ ] `lib/docs/core/verb_contracts.md` -> The altered test's line.
- [ ] `CHEATSHEET.md` -> The `aapp help <verb>` row.
- [ ] `docs/reference/02-cli-commands-and-verbs.md` -> The `aapp help` section.
- [ ] `docs/reference/03-configuration-matrix.md` -> Who reads `aapp.statusOutputWidth`.
- [ ] `ARCHITECTURE.md` -> The sentence on `aapp help` and contracts.
- [ ] `.agents/CODEMAP.md` -> The `AAPP::Runner::Help` entry.

### 🛑 Out of Bounds (Do Not Touch)
- [ ] `lib/AAPP/Text.pm` -> `out_wrap` is used as it is.
- [ ] `lib/verbs.tsv` -> The descriptions are wrapped, not shortened.
- [ ] `docs/reference/08-output-json.md` -> The JSON document does not change.

---

## ❓ 5. Open Questions (Optional / Gate)
*(None — design is fully specified)*

---

## 📦 6. Change Log & Refinement History
* **2026-12-29:** Plan activated into ⚡ In Development via start.
* **2026-12-29:** Plan locked and frozen into 🔷 Frozen via freeze.
* **2026-12-28:** Blueprint written from #233, limited to what help does not wrap yet.
* **2026-12-27:** Plan drafted from #233.
