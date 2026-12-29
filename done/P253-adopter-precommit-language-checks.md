# 🗺️ Plan P-253: Adopter Precommit Language Checks
* **Created:** 2026-12-27
* **Last Refined:** 2026-12-28
* **Target Issue:** #159
* **Plan ID:** P-253
* **Changelog:** Changed: the pre-commit hook no longer checks the syntax of a project's shell, Python, PHP and `schema/` JSON files; such checks go in the project section of `.githooks/pre-commit`
* **Commit Mode:** microcommits
* **Changelog Mode:** plan
* **Status:** ✅ Done
* **Base:** `7c35cb04` (develop)
* **Worktree:** .workspace/P253 (plan/P253-adopter-precommit-language-checks)
* **Commits:** `0cec34d6`
<!-- AAPP-PROTOCOL:START v0.9.0 -->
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
- [x] Task 1.1: In `t/core/pre-commit.t` remove `test_syntax_check_spaced_path`; add `test_project_files_not_parsed`, seen failing first, and `test_project_section_check_refuses`.
- [x] Task 1.2: Remove the syntax check block and `use AAPP::JSON` from `lib/AAPP/Hooks/PreCommit.pm` (§2.1).

### Phase 2: Develop Hook
- [x] Task 2.1: Add `test_develop_hook_checks_shell` to `t/core/pre-commit.t`, seen failing first.
- [x] Task 2.2: Add the `bash -n` check to `lib/AAPP/Hooks/PreCommitDevelop.pm` and name it in the header of `run` (§2.2).

### Phase 3: Documentation & Verification
- [x] Task 3.1: Update the test lines in `lib/docs/core/pre-commit.md` to match §2.4.
- [x] Task 3.2: Update `docs/concepts/02-blast-radius-engine.md` (§2.3), and name the develop hook's Perl and shell syntax checks where it describes that hook.
- [x] Task 3.3: Name the syntax checks in the develop hook's line in `ARCHITECTURE.md` and in the Develop Gate entry in `.agents/CODEMAP.md`.
- [x] Task 3.4: Run `aapp test pre-commit`, then the full `aapp test`, with the worktree's own `./aapp`; all pass.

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
* **2026-12-29:** Plan implementation completed and archived to done/.
* **2026-12-29:** Plan activated into ⚡ In Development via start.
* **2026-12-29:** Plan locked and frozen into 🔷 Frozen via freeze.
*Tracks how the plan evolved across sessions.*
* **2026-12-27:** Plan drafted for #159.
* **2026-12-28:** Design, tests and targets written; ready for freeze.
