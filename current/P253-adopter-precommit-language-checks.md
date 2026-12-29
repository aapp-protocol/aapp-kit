# 🗺️ Plan P-253: Adopter Precommit Language Checks
* **Created:** 2026-12-27
* **Last Refined:** 2026-12-28
* **Target Issue:** #159
* **Plan ID:** P-253
* **Changelog:** Changed: the pre-commit hook no longer checks the syntax of a project's shell, Python, PHP and `schema/` JSON files; such checks go in the project section of `.githooks/pre-commit`
* **Commit Mode:** microcommits
* **Changelog Mode:** plan
* **Status:** ⚡ In Development
* **Base:** `7c35cb04` (develop)
* **Worktree:** .workspace/P253 (plan/P253-adopter-precommit-language-checks)
* **Commits:** `76db9f74`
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
- **Problem (#159):** the last step of the kit's pre-commit hook checks the syntax of every staged file in four fixed cases (`bash -n`, Python, `php -l`, JSON under `schema/`) and refuses the commit on an error. An adopter cannot turn it off, and its languages and paths are the kit's guess about the project.
- **Goal:** the kit's hook checks the protocol only. A project's language checks are the project's: they go in the project section of its `.githooks/pre-commit`, which `aapp init` keeps.
- **Kept for the kit:** the kit's own shell files stay checked, by the develop hook that already compiles the kit's Perl.

---

## 2. Technical Blueprint

### 2.1 The adopter hook (`AAPP::Hooks::PreCommit`)
- The whole "Syntax checks" block at the end of `run` goes: the `$check_bin` lookup and the four checks. `run` ends with its success line.
- `use AAPP::JSON` goes with it: the `schema/` check is its only use. `_read_text` stays (the plan text is read with it).
- `$CORE_CODE_REGEX` stays as it is: it decides which files need a changelog line, not whether they parse.

### 2.2 The develop hook (`AAPP::Hooks::PreCommitDevelop`)
- After the Perl compilation check, each staged `*.sh` / `*.bash` file is checked with `bash -n`; a failure prints `Bash Syntax Error in staged kit file: <path>` and returns 1.
- The kit has no Python, PHP or `schema/` files, so those checks are not moved.

### 2.3 Where a project adds its checks
- The place exists: the lines after `# 2. Project-Specific Checks` in `.githooks/pre-commit`. `templates/pre-commit` does not change.
- `docs/concepts/02-blast-radius-engine.md`: responsibility 7 (Syntax Validation) goes and 8 becomes 7. "Hook Layout and Wiring" gains a short section with this recipe, to copy below the marked line:

```bash
# Runs a command on each staged file that matches a pattern; stops at the first failure.
staged() {
    local spec="$1"; shift
    git diff --cached --name-only -z --diff-filter=ACMR -- "$spec" |
        while IFS= read -r -d '' f; do "$@" "$f" || exit 1; done
}
staged '*.sh'  bash -n || exit 1
staged '*.php' php -l  || exit 1
staged '*.py'  python3 -c 'import sys; compile(open(sys.argv[1], "rb").read(), sys.argv[1], "exec")' || exit 1
staged 'schema/*.json' python3 -m json.tool >/dev/null || exit 1
```

- The section says to keep only the lines the project needs. The recipe works in macOS's Bash 3.2 and with spaces in paths.

### 2.4 Test inventory
| Test (`t/core/pre-commit.t`) | Change | Asserts | Task |
| :--- | :--- | :--- | :--- |
| `test_syntax_check_spaced_path` | removed | it asserts the removed check; `test_spaced_target_path` keeps covering spaced paths | 1.1 |
| `test_project_files_not_parsed` | new | broken `.sh`, `.py`, `.php` and `schema/*.json` files in a plan's targets commit | 1.1 |
| `test_project_section_check_refuses` | new | with the recipe's `staged '*.sh' bash -n` in the project section of `.githooks/pre-commit`, a broken `.sh` in a spaced path is refused and a valid one commits | 1.1 |
| `test_develop_hook_checks_shell` | new | `AAPP::Hooks::PreCommitDevelop` returns 1 and names a staged broken `.sh`; returns 0 for a valid one | 2.1 |

### 🔄 Migration & Compatibility Strategy
- **Compatibility Mode**: `Clean Break`
- **Fallback Inventory**: `None (Clean Break)`. No setting brings the checks back; a project that wants them adds the recipe.

---

## 🔨 3. Implementation Steps & Execution Checklist

### Phase 1: Adopter Hook
- [ ] Task 1.1: In `t/core/pre-commit.t` remove `test_syntax_check_spaced_path`; add `test_project_files_not_parsed`, seen failing first, and `test_project_section_check_refuses`.
- [ ] Task 1.2: Remove the syntax check block and `use AAPP::JSON` from `lib/AAPP/Hooks/PreCommit.pm` (§2.1).

### Phase 2: Develop Hook
- [ ] Task 2.1: Add `test_develop_hook_checks_shell` to `t/core/pre-commit.t`, seen failing first.
- [ ] Task 2.2: Add the `bash -n` check to `lib/AAPP/Hooks/PreCommitDevelop.pm` and name it in the header of `run` (§2.2).

### Phase 3: Documentation & Verification
- [ ] Task 3.1: Update the test lines in `lib/docs/core/pre-commit.md` to match §2.4.
- [ ] Task 3.2: Update `docs/concepts/02-blast-radius-engine.md` (§2.3), and name the develop hook's Perl and shell syntax checks where it describes that hook.
- [ ] Task 3.3: Name the syntax checks in the develop hook's line in `ARCHITECTURE.md` and in the Develop Gate entry in `.agents/CODEMAP.md`.
- [ ] Task 3.4: Run `aapp test pre-commit`, then the full `aapp test`, with the worktree's own `./aapp`; all pass.

---

## 💥 4. Blast Radius & System Boundaries

### 📂 Target Files (Modifications & Additions)
> **Rule for Execution Agent:** You are strictly forbidden from modifying any files outside of this explicit list without prior human approval.
>
> **Authoring rule:** the **first** `backticked path` on a line is the target. Everything after it is prose — the pre-commit hook ignores it, so naming another file in a description does *not* grant access to it. To add a second file, give it its own line. (`NEW FILE` and similar markers are skipped, so the path after them is used.)
- [ ] `lib/AAPP/Hooks/PreCommit.pm` -> The syntax checks go.
- [ ] `lib/AAPP/Hooks/PreCommitDevelop.pm` -> `bash -n` on the kit's staged shell files.
- [ ] `t/core/pre-commit.t` -> The tests of §2.4.
- [ ] `lib/docs/core/pre-commit.md` -> The contract's test lines.
- [ ] `docs/concepts/02-blast-radius-engine.md` -> The responsibility list, the recipe, the develop hook.
- [ ] `ARCHITECTURE.md` -> The develop hook's line.
- [ ] `.agents/CODEMAP.md` -> The Develop Gate entry.

### 🛑 Out of Bounds (Do Not Touch)
- [ ] `templates/pre-commit` -> The project section is already there.
- [ ] `templates/aapp-pre-commit` -> It only loads the module.
- [ ] `lib/AAPP/Runner/Init.pm` -> It already keeps the project section when it refreshes the wrapper.

---

## ❓ 5. Open Questions (Optional / Gate)
*(None — design is fully specified)*

---

## 📦 6. Change Log & Refinement History
* **2026-12-29:** Plan activated into ⚡ In Development via start.
* **2026-12-29:** Plan locked and frozen into 🔷 Frozen via freeze.
*Tracks how the plan evolved across sessions.*
* **2026-12-27:** Plan drafted for #159.
* **2026-12-28:** Design, tests and targets written; ready for freeze.
