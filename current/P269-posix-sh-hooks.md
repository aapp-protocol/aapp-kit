# 🗺️ Plan P-269: POSIX sh Hooks
* **Created:** 2026-12-30
* **Last Refined:** 2026-12-31
* **Target Issue:** none
* **Plan ID:** P-269
* **Changelog:** Changed: the git hooks and the write guard run on plain `/bin/sh`; Bash is no longer required. Your own checks in `.githooks/pre-commit` run on `sh` too: move what needs Bash into a script of its own
* **Commit Mode:** microcommits
* **Changelog Mode:** plan
* **Status:** ⚡ In Development
* **Base:** `1f8585a6` (develop)
* **Worktree:** .workspace/P269 (plan/P269-posix-sh-hooks)
* **Commits:** `a344a43c`, `707efcdd`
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
The four hook wrappers and the write guard start with `#!/usr/bin/env bash`. A system without bash (FreeBSD, Alpine) cannot start them: git refuses every commit, and an agent whose write guard does not start may edit any file.

**Goal:** the kit needs Git and Perl only. The five shell files run on any POSIX `/bin/sh`: dash (Debian, Ubuntu), bash as `sh` (Red Hat systems), FreeBSD's `sh`.

No behaviour changes: the same refusals and texts, and a clone without the kit stays inspection-only.

---

## 2. Technical Blueprint
### 2.1 The five files
- `templates/pre-commit`, `commit-msg`, `post-commit`, `post-rewrite` and `blast-radius-guard.sh` start with `#!/bin/sh`. Their code is POSIX already.
- Messages are printed with `printf '%s\n' "<text>" …` in place of `echo`: `sh`s differ in how `echo` treats a backslash. The text is never the format. The texts stay as they are.
- No line may start with `git` (`test_no_git_in_bash` reads the wrappers' lines).

### 2.2 A project's own checks
- `aapp init` keeps what stands below `# 2. Project-Specific Checks` and takes the rest, the first line too, from the template. Those checks therefore run on `sh` from then on.
- Bash syntax there does not always fail: under dash `read -d ''` prints an error, the loop ends and the commit **passes**. So a comment says: the checks below run on plain `sh`; what needs Bash goes into a script of its own, called from there. It stands above the marker line, since `init` does not replace what is below it.
- The example in `docs/concepts/02-blast-radius-engine.md` is such a case. Its function becomes:
  ```sh
  staged() {
      spec=$1; shift
      git -c core.quotePath=off diff --cached --name-only --diff-filter=ACMR -- "$spec" |
          while IFS= read -r f; do "$@" "$f" </dev/null || exit 1; done
  }
  ```
  Spaces and accented letters work. A name with a quote, a backslash or a control character reaches the check quoted, is not found, and the commit is refused.
- `</dev/null` stays: a check that reads its input would otherwise take the remaining file names, and a broken file after it would pass.
- The page's line for shell files becomes `staged '*.sh' sh -n || exit 1`, with a note: a project whose scripts are Bash writes `bash -n` there, since `sh -n` refuses valid Bash on some systems.

### 2.3 Bash in the kit's Perl
- `aapp.planSession` is started with `sh -c` in place of `bash -c` (`AAPP::Plan::session`); the check before it uses `sh` already.
- The syntax check of `aapp develop` (`bash -n`) stays: it is for the kit's own development.

### 2.4 What keeps Bash
- `scripts/*.sh`, the samples in `examples/` and the example scripts in the recipes: each is started by its own first line.
- Developing the kit and its test suites (`CONTRIBUTING.md`).

### 🔄 Migration & Compatibility Strategy
- **Compatibility Mode**: `Clean Break`: `aapp init` brings the new wrappers; checks written in Bash are moved by hand, as the changelog says.
- **After landing:** the four wrappers in `.githooks/` are files of the project, not links, so each project, this repository too, keeps the old ones until `aapp init` is run there.
- **Fallback Inventory**: `None (Clean Break)`

---

## 🔨 3. Implementation Steps & Execution Checklist
*Phased progression checklist. Mark tasks completed (`[x]`) as you progress so any interrupted or resumed session knows exactly where to pick up. A task given up is closed by a deviation (`aapp amend deviation <id> task <n.m> "<reason>"`, written `[-]`); `aapp done` refuses open tasks.*

### Phase 1: The change
- [x] Task 1.1: The five files (§2.1) and the comment in `templates/pre-commit` (§2.2). Test: `test_hook_files_run_on_sh`.
- [x] Task 1.2: The example check (§2.2), in the document and in its test. Test: `test_project_section_check_refuses`.
- [x] Task 1.3: `aapp.planSession` through `sh` (§2.3). Test: `test_worktree_session_runs_detached_with_placeholders`.

### Phase 2: Verification & Documentation
- [ ] Task 2.1: Update the documents in Target Files; Bash leaves the adopter's requirements.
- [x] Task 2.2: `checkbashisms` and `shellcheck` find nothing in the five files; the full suite passes (`aapp test`).
- [x] Task 2.3: On the local test machines, one at a time, each on a throwaway layer: Debian 12, AlmaLinux 10.3, AlmaLinux 9.9, FreeBSD 15.2 (which has no bash). On each, with the system install:
    - `aapp init`, a commit inside the plan passes, one outside its Target Files is refused
    - a commit message the `commit-msg` hook refuses
    - the write guard allows a target file and refuses another
    - the example check of §2.2 refuses a broken file and passes a valid one
    - without the kit a commit is refused as inspection-only, with `SKIP_BLAST_RADIUS=1` too
- [x] Task 2.4: `docs/reference/19-platform-verification.md` says what ran on which system, and no more than that.
- [x] Task 2.5: Log every finding outside the Target Files as an issue (`aapp issue log`).

### Required Tests
- `t/core/install.t::test_hook_files_run_on_sh` (new): each of the five starts with `#!/bin/sh` and has no `echo`. Run with `/bin/sh`: a wrapper hands its arguments to the engine; a failing engine stops `pre-commit` and `commit-msg` and not the two post hooks; without the engine the first two refuse with the inspection-only text and the other two pass; the guard refuses without the kit's library.
- `t/core/pre-commit.t::test_project_section_check_refuses` (changed): the check of §2.2 with `sh -n`, also on a path with a space and an accented letter; one with a quote in its name is refused; with a check that reads its input, a broken file after a valid one is still refused.
- `t/verb/plan/start.t::test_worktree_session_runs_detached_with_placeholders` (as it is): passes with `sh`.

---

## 💥 4. Blast Radius & System Boundaries
*Defines exactly what files may be modified or created. Serves as a strict boundary wall for execution.*

### 📂 Target Files (Modifications & Additions)
> **Rule for Execution Agent:** You are strictly forbidden from modifying any files outside of this explicit list without prior human approval.
>
> **Authoring rule:** the **first** `backticked path` on a line is the target. Everything after it is prose — the pre-commit hook ignores it, so naming another file in a description does *not* grant access to it. To add a second file, give it its own line. (`NEW FILE` and similar markers are skipped, so the path after them is used.)
- [ ] `templates/pre-commit` -> `sh`, `printf`, the comment on a project's own checks.
- [ ] `templates/commit-msg` -> `sh`, `printf`.
- [ ] `templates/post-commit` -> `sh`.
- [ ] `templates/post-rewrite` -> `sh`.
- [ ] `templates/blast-radius-guard.sh` -> `sh`, `printf`.
- [ ] `lib/AAPP/Plan.pm` -> `aapp.planSession` through `sh`.
- [ ] `t/core/install.t` -> test above.
- [ ] `t/core/pre-commit.t` -> test above.
- [ ] `lib/docs/core/install.md` -> test contract.
- [ ] `lib/docs/core/pre-commit.md` -> test contract.
- [ ] `docs/concepts/02-blast-radius-engine.md` -> the example check, and that it runs on `sh`.
- [ ] `docs/recipes/getting-started/adopt-existing-repo.md` -> the requirements without Bash.
- [ ] `docs/reference/03-configuration-matrix.md` -> `aapp.planSession` runs through `sh`.
- [ ] `docs/reference/19-platform-verification.md` -> what was verified on the test machines.
- [ ] `ARCHITECTURE.md` -> the wrappers are `sh`.
- [ ] `.agents/PROJECT.MD` -> the shell rule: POSIX `sh` for the wrappers and the guard, Bash 3.2 for `scripts/`.

### 🛑 Out of Bounds (Do Not Touch)
- [ ] `lib/AAPP/Hooks/` -> the engines' decisions stay as they are.
- [ ] `examples/` -> the samples keep their first lines.
- [ ] `scripts/` -> Bash, for the kit's own development.

### Amendments
- **R1** 2026-12-31 · P-269 · `README.md` · says the BSDs are untested; the hooks and the machine install were checked on FreeBSD 15.2 — approved (Lorand Veres)

---

## ❓ 5. Open Questions (Optional / Gate)
*(None — design is fully specified)*

---

## 📦 6. Change Log & Refinement History
* **2026-12-31:** Plan frozen and activated into ⚡ In Development via freeze-start.
*Tracks how the plan evolved across sessions.*
* **2026-12-30:** Drafted: the wrappers and the write guard on `/bin/sh`, `printf` for `echo`, the example check rewritten, tests on four systems.
* **2026-12-31:** Checked against the code after P-268: the example check closes its input, which shell checks which script, `aapp init` after landing.
