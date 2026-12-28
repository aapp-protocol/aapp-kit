# 🗺️ Plan P-263: Kit File Integrity
* **Created:** 2026-12-28
* **Last Refined:** 2026-12-28
* **Target Issue:** #143
* **Plan ID:** P-263
* **Changelog:** Changed: Kit File Integrity
* **Commit Mode:** microcommits
* **Changelog Mode:** plan
* **Status:** 🟣 Under Review
* **Also Closes:** #350
* **Base:** none
* **Commits:** none
<!-- AAPP-PROTOCOL:START v0.9.0 -->
<!-- AAPP-PROTOCOL:END -->

---

## 1. Context & Architectural Goal
The kit's own hooks (`.githooks/`) and skills (`.agents/skills/aapp`, `aapp-*`, `plan`) should not change unnoticed, whoever edits them and however.

**What holds today:**
- The write guard refuses such edits only for tools that call a `PreToolUse` hook. `sed`, a script, another agent or a person never pass it.
- Even there it has gaps: the `aapp` skill is missing from its list (#143), and in mounted worktrees its patterns do not match (#350).
- The pre-commit hook has no check for these files, and an edited hook takes effect before any commit.
- `aapp status` reports templates as synced from the version marker in `.agents/AGENTS.md` alone.

**Direction (developer):** this belongs to governance. A hash of each file is kept outside the repository and compared with the files. The kit is installed in the user's home, where an agent can reach every file, so the script that checks lives outside that home or runs with another user's permissions.

**Available today for an outside script:**
- `aapp.governanceHandler` and `aapp.hook.*` may be set in the system `main.conf`, so `aapp` can call a script it does not own.
- Another owner, read-only for the agent's user, on the hook folders (`docs/concepts/04-security-and-threat-model.md`).

**Constraints:**
- `aapp` itself is in the user's home: a check it starts can be edited away. An independent check is started from outside.
- `aapp init` and `aapp upgrade` change these files legitimately.
- `.githooks/pre-commit` and the other entry hooks hold the project's own checks below a marked line, which `aapp init` keeps; `.agents/skills/aapp-hooks/registry.tsv` is the project's own.
- A check that an edited hook would have to run itself proves nothing about that hook.

---

## 2. Technical Blueprint
*Not designed yet: it waits for the answers in §5.*

### 🔄 Migration & Compatibility Strategy
- **Compatibility Mode**: `Clean Break` (Default) | `Backwards Compatible`
- **Fallback Inventory**: `None (Clean Break)`
  *If Backwards Compatible, list every legacy alias, schema shim, or fallback retained, along with its explicit deprecation/retirement date. Unlisted fallbacks are forbidden.*

---

## 🔨 3. Implementation Steps & Execution Checklist
*Phased progression checklist. Mark tasks completed (`[x]`) as you progress so any interrupted or resumed session knows exactly where to pick up. A task given up is closed by a deviation (`aapp amend deviation <id> task <n.m> "<reason>"`, written `[-]`); `aapp done` refuses open tasks.*

### Phase 1: Foundation & Setup
- [ ] Task 1.1: ...
- [ ] Task 1.2: ...

### Phase 2: Core Implementation
- [ ] Task 2.1: ...
- [ ] Task 2.2: ...

### Phase 3: Verification & Documentation
- [ ] Task 3.1: Run automated test suites and verify edge cases.
- [ ] Task 3.2: Update user-facing documentation per `.agents/PROJECT.MD` (`MANUAL.md`, `README.md`, or `docs/`) if CLI verbs, configuration, or workflows were introduced or changed.
- [ ] Task 3.3: Update `ARCHITECTURE.md` and `.agents/CODEMAP.md` if new modules, commands, or interface contracts were introduced.
- [ ] Task 3.4: Verify `CHANGELOG.md` updates and run syntax/build checks.
- [ ] Task 3.5: Log every finding outside the Target Files as an issue (`aapp issue log`); none stays in chat only.

*A group's last member adds `### Clean-up`: one task per leftover a member logged, naming its deviation (`P-<n>` DEV-<k>).*

---

## 💥 4. Blast Radius & System Boundaries
*Defines exactly what files may be modified or created. Serves as a strict boundary wall for execution.*

### 📂 Target Files (Modifications & Additions)
> **Rule for Execution Agent:** You are strictly forbidden from modifying any files outside of this explicit list without prior human approval.
>
> **Authoring rule:** the **first** `backticked path` on a line is the target. Everything after it is prose — the pre-commit hook ignores it, so naming another file in a description does *not* grant access to it. To add a second file, give it its own line. (`NEW FILE` and similar markers are skipped, so the path after them is used.)
- [ ] `src/path/to/file.ext` -> Description of specific modification.
- [ ] `NEW FILE` -> `src/path/to/new_file.ext` -> Purpose of the new component.

### 🛑 Out of Bounds (Do Not Touch)
- [ ] `src/core/critical_module.ext` -> Core module is frozen; do not refactor.
- [ ] `src/auth/` -> Authentication flow must remain completely isolated.

---

## ❓ 5. Open Questions (Optional / Gate)
*Use this section ONLY for genuine, unresolved decisions requiring human input. Write `*(None — design is fully specified)*` only when a plan has no open questions at draft time.*
*Do NOT invent already-decided questions or answer questions yourself.*
*Once the developer answers a question, do NOT delete it — check it off and record the decision taken (`* [x] **Question N:** ... — **Decision:** <decision taken>`) so the decision trail stays in the plan.*
* [x] **Question 1 (Where the hashes live):** which place outside the repository holds them, and must it be out of reach of the agent's user (another owner, read-only)? — **Decision:** out of reach of the agent's user: the hashes and the script that checks them live outside the user's home, or run with another user's permissions.
* [ ] **Question 2 (Who writes them):** `aapp init` and `aapp upgrade` only, or also a command a person runs after a wanted change?
* [ ] **Question 3 (When they are checked):** which verbs' pre or post hooks compare, and does the kit ship the handler or is it a recipe a project registers?
* [ ] **Question 4 (What a mismatch does):** refuse, warn, or follow `aapp.governance` (`strict` refuses, `lax` warns)?
* [ ] **Question 5 (Which files):** kit engines and skills only, or also the entry hooks with the project's own checks, `registry.tsv` and `.agents/claude/settings.json`?
* [ ] **Question 6 (The write guard's list):** are #143 and #350 fixed in the guard as well, or does the hash check replace that list?

---

## 📦 6. Change Log & Refinement History
*Tracks how the plan evolved across sessions.*
* **2026-12-28:** Plan initialized from issue #143: context and open questions; design, tasks and Target Files not written yet.

