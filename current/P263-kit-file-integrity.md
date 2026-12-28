# 🗺️ Plan P-263: Kit File Integrity
* **Created:** 2026-12-28
* **Last Refined:** 2026-12-28
* **Target Issue:** #143
* **Plan ID:** P-263
* **Changelog:** Added: recipe to lock the kit's hooks and skills by file ownership; the write guard protects them in mounted worktrees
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
No agent should change the kit's own hooks (`.githooks/`) and skills (`.agents/skills/`) by accident, whichever tool it edits with.

**Level (developer):** this stops accidental edits by any agent, not a determined one. That has always been the kit's level. Anything stronger is a deployment: the agent in a container, the kit owned by a higher user than the agent's.

**What holds today:**
- The write guard refuses such edits only for tools that call a `PreToolUse` hook. `sed`, a script, another agent or a person never pass it.
- Even there it has gaps: the `aapp` skill is missing from its list (#143), and in mounted worktrees its patterns do not match (#350).
- The pre-commit hook has no check for these files, and an edited hook takes effect before any commit.

**Goal:**
- A documented recipe gives these files another owner, readable and not writable by the agent's user.
- The write guard's own list is right, for projects that do not lock.

---

## 2. Technical Blueprint

### 2.1 The lock (a recipe, no kit code)
| Path | Locked | Why |
| :--- | :--- | :--- |
| `.githooks/` | yes | hooks and the guard |
| `.agents/skills/`, `.agents/hooks/`, `.agents/claude/` | yes | skills, the project's hook scripts, Claude's settings |
| `.agents/AGENTS.md` | no | its folder stays the user's, so `sed -i` replaces the file whoever owns it |
| `.agents/CODEMAP.md`, `.agents/PROJECT.MD`, `.agents/` itself | no | written in daily work, by plans and by git |

- **Lock:** `chown -R` to another user (root in the recipe), then readable and not writable by others; the hooks stay executable.
- **Git:** it refuses a worktree another user owns ("dubious ownership"), so `.githooks` is added to `safe.directory`. The other locked folders are not worktrees and need nothing.
- **Unlock:** `chown -R` back to the user. Needed before `aapp init`, `aapp upgrade`, registering a hook, and a pull or sync that changes a locked file. While locked, `aapp init` stops at the first file with `Permission denied`, exit 1.
- **Optional, Linux:** `chattr +i` on the locked folders. Without it the owner of the parent folder can rename a locked folder and put another in its place.
- **Said in the recipe, not solved:** `core.hooksPath`, `git commit --no-verify`, and `aapp` itself when it is installed in the user's home. The security page's Layer 0 covers those.

### 2.2 The write guard's list (`AAPP::Hooks::WriteGuard`)
- **Mounted worktrees (#350):** self-protection compares the absolute written path, before links are followed, in place of the path relative to the file's worktree. The patterns already accept a leading folder.
- **The start skill (#143):** `aapp` joins the skill names, in `.agents/skills/` and `.claude/skills/`.
- `.agents/PROJECT.MD`, `.agents/CODEMAP.md` and a project's own skills stay writable.

### 🔄 Migration & Compatibility Strategy
- **Compatibility Mode**: `Clean Break`
- **Fallback Inventory**: `None (Clean Break)`

---

## 🔨 3. Implementation Steps & Execution Checklist
*Phased progression checklist. Mark tasks completed (`[x]`) as you progress so any interrupted or resumed session knows exactly where to pick up. A task given up is closed by a deviation (`aapp amend deviation <id> task <n.m> "<reason>"`, written `[-]`); `aapp done` refuses open tasks.*

### Phase 1: Write guard
- [ ] Task 1.1: Compare self-protection with the absolute written path, and add the `aapp` skill. Tests: `test_self_protection` (extended), `test_self_protection_in_mounted_worktrees` (new).

### Phase 2: Recipe
- [ ] Task 2.1: Write the recipe: lock, unlock, the `safe.directory` entry, what stays writable, what it does not stop, the optional `chattr +i`.
- [ ] Task 2.2: List it in `COOKBOOK.md`; link it from the Layer 0 note of the security page, whose folder list becomes the recipe's.

### Phase 3: Verification
- [ ] Task 3.1: A person with `sudo` runs the recipe on a clone: locked files refuse an edit and `sed -i`; a commit runs the hooks; `CODEMAP.md` commits; `aapp status` works; unlock, then `aapp init` works.
- [ ] Task 3.2: `aapp test write-guard` and `aapp test doc_links` pass.
- [ ] Task 3.3: Log every finding outside the Target Files as an issue (`aapp issue log`).

### Required Tests
- `t/core/write-guard.t::test_self_protection` (extended): `.agents/skills/aapp/SKILL.md` and `.claude/skills/aapp/SKILL.md` denied.
- `t/core/write-guard.t::test_self_protection_in_mounted_worktrees` (new): with `.githooks` and `.agents` mounted as worktrees, `.githooks/pre-commit`, `.githooks/blast-radius-guard`, `.agents/skills/aapp-done/SKILL.md` and `.agents/claude/settings.json` denied; `.agents/PROJECT.MD`, `.agents/CODEMAP.md` and `.agents/skills/custom-deploy/SKILL.md` allowed.

---

## 💥 4. Blast Radius & System Boundaries
*Defines exactly what files may be modified or created. Serves as a strict boundary wall for execution.*

### 📂 Target Files (Modifications & Additions)
> **Rule for Execution Agent:** You are strictly forbidden from modifying any files outside of this explicit list without prior human approval.
>
> **Authoring rule:** the **first** `backticked path` on a line is the target. Everything after it is prose — the pre-commit hook ignores it, so naming another file in a description does *not* grant access to it. To add a second file, give it its own line. (`NEW FILE` and similar markers are skipped, so the path after them is used.)
- [ ] `lib/AAPP/Hooks/WriteGuard.pm` -> self-protection on the absolute written path; the `aapp` skill.
- [ ] `t/core/write-guard.t` -> the two tests above.
- [ ] `lib/docs/core/write-guard.md` -> the test contract.
- [ ] `NEW FILE` -> `docs/recipes/workflows/lock-kit-files.md` -> the recipe.
- [ ] `COOKBOOK.md` -> the recipe's entry.
- [ ] `docs/concepts/04-security-and-threat-model.md` -> the Layer 0 note links the recipe.

*Shares the guard's files with P-251, and `WriteGuard.pm` with P-260: not in development at the same time. Either order works.*

### 🛑 Out of Bounds (Do Not Touch)
- [ ] `lib/AAPP/Runner/Init.pm` -> no lock or unlock command; the recipe is run by a person.
- [ ] `lib/AAPP/Hooks/PreCommit.pm` -> no check of these files at commit time.

---

## ❓ 5. Open Questions (Optional / Gate)
*Use this section ONLY for genuine, unresolved decisions requiring human input. Write `*(None — design is fully specified)*` only when a plan has no open questions at draft time.*
*Do NOT invent already-decided questions or answer questions yourself.*
*Once the developer answers a question, do NOT delete it — check it off and record the decision taken (`* [x] **Question N:** ... — **Decision:** <decision taken>`) so the decision trail stays in the plan.*
* [x] **Question 1 (How the files are protected):** hashes kept out of the agent's reach and compared by a script, or file ownership? — **Decision:** file ownership, against accidental edits; no hashes and no checking script.
* [ ] **Question 2 (The guard and `aapp-*` skills of the project):** the guard's list denies every `.agents/skills/aapp-*`, so once #350 is fixed it also denies `aapp-hooks/registry.tsv` and a project's own plugins such as `aapp-issue-tracker`. Keep that, or name only the skills the kit ships?

---

## 📦 6. Change Log & Refinement History
*Tracks how the plan evolved across sessions.*
* **2026-12-28:** Designed: file ownership recipe and the write guard's list.
* **2026-12-28:** Plan initialized from issue #143: context and open questions; design, tasks and Target Files not written yet.

