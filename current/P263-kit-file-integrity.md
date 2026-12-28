# 🗺️ Plan P-263: Kit File Integrity
* **Created:** 2026-12-28
* **Last Refined:** 2026-12-28
* **Target Issue:** #143
* **Plan ID:** P-263
* **Changelog:** Added: `sudo aapp install` puts the kit in a system folder, and `sudo aapp init` gives the project's kit files to an `aapp` user, so agents cannot change them by accident; the write guard protects them in mounted worktrees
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
- `sudo aapp install` installs the kit outside the user's home; `sudo aapp init` gives the project's kit files to a separate `aapp` user. Nothing is done by hand.
- Without `sudo` both work as today, without the lock.
- The write guard's own list is right, for projects that do not lock.

---

## 2. Technical Blueprint

### 2.1 Who does what
| Runs as | Does |
| :--- | :--- |
| root (`sudo`) | creates the `aapp` user, adds the `safe.directory` entry, changes the owner of the kit files, starts the next row |
| the calling user (`SUDO_UID`) | the whole of today's `init`: worktrees, files, settings, commits |
| `aapp` | owns the kit files; no login, no password, runs nothing |

- **Why `aapp` runs nothing:** the project and its `.git` are the user's. Git objects written by `aapp` would block the user's later commits, and a home folder is often closed to other users (mode 750), so `aapp` could not reach the project.
- **Root runs no git in the project and loads no project file:** a repository's config and hooks can start programs.

### 2.2 The kit files (one list)
- `AAPP::KitOwner` holds the list: `.githooks/`, `.agents/claude/`, and the skills the kit ships. What else belongs to it is Question 2.
- The write guard, `AAPP::Health` and `AAPP::Issue` each hold a copy of these patterns today; all three read this list.
- Not on it: `.agents/` itself, `PROJECT.MD`, `CODEMAP.md`, and `AGENTS.md` (its folder stays the user's, so `sed -i` replaces it whoever owns it).

### 2.3 `sudo aapp install`
- With `SUDO_UID` of a user other than root, the kit goes to `/usr/local/share/aapp-kit` and `/usr/local/bin/aapp`, owned by root, not writable by others. Root without `sudo` (a container, CI) installs into its home as today.
- **Finding the kit:** `AAPP_LIB`, then the system kit, then the home kit. The same order in `aapp`, `AAPP::Paths` and the hook templates, which look in the home only today.
- `AAPP_SYSTEM_PREFIX` replaces `/usr/local`, for tests.
- **With a system kit:** `aapp upgrade` and `aapp uninstall` without `sudo` refuse, naming `sudo`; `aapp develop` refuses while one is installed, since its link would never be used.
- A home install still present is named in a warning, with the command that removes it.
- The first `sudo ./aapp-kit/aapp install` runs a clone as root; the person decides that once.

### 2.4 `sudo aapp init`
1. **Checks, before anything changes:** the running kit is the system kit, and its files and `aapp` belong to root and are not writable by others; the project belongs to the calling user. Otherwise it refuses, naming `sudo aapp install`. A development checkout is therefore refused.
2. Creates the system user `aapp` when missing. When that fails, it refuses and names the reason.
3. Gives the kit files to the calling user (a later run), then runs `aapp init` as that user, with that user's groups and `HOME`.
4. Gives the kit files to `aapp`, readable by all, writable by the owner only. This also happens when step 3 fails or is interrupted. Links are never followed.
5. Adds `<project>/.githooks` to `safe.directory` in the system git config, once. Git refuses a worktree another user owns without it, and ignores that setting in a project's own config.
- The exit code and the `json` result are those of the user's `init`.

### 2.5 A locked project afterwards
- **Locked** means `.githooks` belongs to another user than the one running.
- `aapp init` without `sudo` refuses before it writes, naming `sudo aapp init`.
- `aapp pull` and `aapp sync` fetch as the user. When the incoming commits change a kit file, that worktree is left as it is and the message names `sudo aapp pull`, which works as in 2.4 (steps 1, 3, 4). With keys in an agent: `sudo --preserve-env=SSH_AUTH_SOCK aapp pull`.
- `sudo aapp uninstall` inside a project gives its kit files back to the user and removes its `safe.directory` entry. The `aapp` user stays, since other projects may use it.
- Commits, `aapp status` and all other commands need no `sudo`.

### 2.6 The write guard (`AAPP::Hooks::WriteGuard`)
- **Mounted worktrees (#350):** self-protection compares the absolute written path, before links are followed, in place of the path relative to the file's worktree.
- **The start skill (#143):** `aapp` is on the list, in `.agents/skills/` and `.claude/skills/`.

### 2.7 What it does not stop
- The owner of the parent folder can rename a locked folder and put another in its place.
- `core.hooksPath`, `git commit --no-verify`, `AAPP_LIB`.
- Windows has no `sudo` install; there the kit works as today.

### 🔄 Migration & Compatibility Strategy
- **Compatibility Mode**: `Clean Break`; an install in the home stays a supported way, without the lock
- **Fallback Inventory**: `None (Clean Break)`

---

## 🔨 3. Implementation Steps & Execution Checklist
*Phased progression checklist. Mark tasks completed (`[x]`) as you progress so any interrupted or resumed session knows exactly where to pick up. A task given up is closed by a deviation (`aapp amend deviation <id> task <n.m> "<reason>"`, written `[-]`); `aapp done` refuses open tasks.*

### Phase 1: The list and the write guard
- [ ] Task 1.1: `AAPP::KitOwner` with the list and its match; `WriteGuard`, `Health` and `Issue` use it. Tests: `test_kit_files_list`, `test_self_protection`, `test_self_protection_in_mounted_worktrees`.

### Phase 2: System install
- [ ] Task 2.1: System paths and the search order in `AAPP::Paths`, `aapp` and the hook templates; the test sandbox sets `AAPP_SYSTEM_PREFIX`. Tests: `test_system_kit_first`, `test_hooks_find_system_kit`.
- [ ] Task 2.2: `install`, `upgrade`, `uninstall`, `develop` with a system kit. Tests: `test_system_install`, `test_system_kit_needs_sudo`, `test_develop_refuses_with_system_kit`.

### Phase 3: Lock
- [ ] Task 3.1: `AAPP::KitOwner`: the caller, the checks, the `aapp` user, the change of owner, running a command as the caller. Tests: `test_sudo_caller`, `test_system_kit_checks`, `test_run_and_hand_back`.
- [ ] Task 3.2: `sudo aapp init`, and `init` on a locked project. Test: `test_init_on_locked_project`.
- [ ] Task 3.3: `pull` and `sync` on a locked project; `uninstall` gives the files back. Test: `test_pull_on_locked_project`.

### Phase 4: Verification & Documentation
- [ ] Task 4.1: Update the documents in Target Files.
- [ ] Task 4.2: In a throwaway container with `sudo` (Linux), then on macOS by a person: install, init, an edit and `sed -i` on a hook and a skill refused, a commit runs the hooks, `CODEMAP.md` commits, pull with and without a hook change, init again, upgrade, uninstall.
- [ ] Task 4.3: The full suite passes (`aapp test`).
- [ ] Task 4.4: Log every finding outside the Target Files as an issue (`aapp issue log`).

### Required Tests
*The suite never runs as root: the owner change and the user lookup are passed in, so a test records the calls. Task 4.2 covers the real ones.*
- `t/core/kit_owner.t::test_kit_files_list` (new): each kit file matches, by relative and absolute path; `PROJECT.MD`, `CODEMAP.md` and a project's own skill do not.
- `t/core/kit_owner.t::test_sudo_caller` (new): the user behind `sudo`; none for a plain user, root without `sudo`, or root calling `sudo`.
- `t/core/kit_owner.t::test_system_kit_checks` (new): refused for a home kit, a checkout, a kit file others can write, and a project of another user; nothing changed.
- `t/core/kit_owner.t::test_run_and_hand_back` (new): files to the user, the command, files to `aapp`, in that order; the last also after a failed command; links are not followed; the command's exit code is returned.
- `t/core/write-guard.t::test_self_protection` (extended): the `aapp` skill denied in both folders.
- `t/core/write-guard.t::test_self_protection_in_mounted_worktrees` (new): with `.githooks` and `.agents` mounted, a hook, the guard, a kit skill and `.agents/claude/settings.json` denied; `PROJECT.MD`, `CODEMAP.md` and `.agents/skills/custom-deploy/SKILL.md` allowed.
- `t/core/paths.t::test_system_kit_first` (new): `AAPP_LIB`, the system kit, the home kit, in that order.
- `t/core/install.t::test_hooks_find_system_kit` (new): with a system kit only, a commit and the guard run.
- `t/core/install.t::test_system_install` (new): the kit and `aapp` land under the prefix; a home install is named in a warning.
- `t/core/install.t::test_system_kit_needs_sudo` (new): `upgrade` and `uninstall` refuse without `sudo`, changing nothing.
- `t/core/install.t::test_develop_refuses_with_system_kit` (new).
- `t/core/install.t::test_init_on_locked_project` (new): refused before any write, naming `sudo aapp init`.
- `t/core/sync.t::test_pull_on_locked_project` (new): an update without kit files is pulled; one with a kit file leaves the worktree as it is, naming `sudo aapp pull`.

---

## 💥 4. Blast Radius & System Boundaries
*Defines exactly what files may be modified or created. Serves as a strict boundary wall for execution.*

### 📂 Target Files (Modifications & Additions)
> **Rule for Execution Agent:** You are strictly forbidden from modifying any files outside of this explicit list without prior human approval.
>
> **Authoring rule:** the **first** `backticked path` on a line is the target. Everything after it is prose — the pre-commit hook ignores it, so naming another file in a description does *not* grant access to it. To add a second file, give it its own line. (`NEW FILE` and similar markers are skipped, so the path after them is used.)
- [ ] `NEW FILE` -> `lib/AAPP/KitOwner.pm` -> the list, the checks, the owner change, running as the caller.
- [ ] `NEW FILE` -> `t/core/kit_owner.t` -> its tests.
- [ ] `NEW FILE` -> `lib/docs/core/kit_owner.md` -> its contract.
- [ ] `lib/AAPP/Hooks/WriteGuard.pm` -> self-protection by the list, on the absolute written path.
- [ ] `lib/AAPP/Health.pm` -> the list in place of its own patterns.
- [ ] `lib/AAPP/Issue.pm` -> the list in place of its own patterns.
- [ ] `lib/AAPP/Constants.pm` -> the system prefix and the user's name.
- [ ] `lib/AAPP/Paths.pm` -> system paths and the search order.
- [ ] `aapp` -> the search order.
- [ ] `lib/AAPP/Tests.pm` -> `AAPP_SYSTEM_PREFIX` in the sandbox.
- [ ] `templates/aapp-pre-commit` -> the search order.
- [ ] `templates/aapp-commit-msg` -> the search order.
- [ ] `templates/aapp-post-commit` -> the search order.
- [ ] `templates/aapp-post-rewrite` -> the search order.
- [ ] `templates/aapp-pre-commit-develop` -> the search order.
- [ ] `templates/blast-radius-guard.sh` -> the search order.
- [ ] `lib/AAPP/Runner/Install.pm` -> the system install.
- [ ] `lib/AAPP/Runner/Upgrade.pm` -> with a system kit.
- [ ] `lib/AAPP/Runner/Uninstall.pm` -> with a system kit; gives a project's files back.
- [ ] `lib/AAPP/Runner/Develop.pm` -> refuses with a system kit.
- [ ] `lib/AAPP/Runner/Init.pm` -> `sudo aapp init`; refuses on a locked project.
- [ ] `lib/AAPP/Sync.pm` -> pull and sync on a locked project.
- [ ] `t/core/write-guard.t` -> tests above.
- [ ] `t/core/paths.t` -> tests above.
- [ ] `t/core/install.t` -> tests above.
- [ ] `t/core/sync.t` -> tests above.
- [ ] `lib/docs/core/write-guard.md` -> test contract.
- [ ] `lib/docs/core/paths.md` -> test contract.
- [ ] `lib/docs/core/install.md` -> test contract.
- [ ] `lib/docs/core/sync.md` -> test contract.
- [ ] `README.md` -> the two ways to install.
- [ ] `CHEATSHEET.md` -> `sudo` forms.
- [ ] `ARCHITECTURE.md` -> `AAPP::KitOwner`, the system kit.
- [ ] `docs/concepts/04-security-and-threat-model.md` -> the lock, its level, what it does not stop.
- [ ] `docs/reference/02-cli-commands-and-verbs.md` -> `install`, `init`, `upgrade`, `uninstall`, `pull`, `sync`.
- [ ] `docs/reference/03-configuration-matrix.md` -> `AAPP_SYSTEM_PREFIX`, where the kit is looked for.
- [ ] `docs/reference/19-platform-verification.md` -> macOS user creation; systems where `sudo` does not search `/usr/local/bin`.
- [ ] `docs/recipes/getting-started/adopt-existing-repo.md` -> the two ways to install.

*Shares files with P-251 and P-260: not in development at the same time. Either order works.*

### 🛑 Out of Bounds (Do Not Touch)
- [ ] `lib/AAPP/Hooks/PreCommit.pm` -> no check of these files at commit time.

---

## ❓ 5. Open Questions (Optional / Gate)
*Use this section ONLY for genuine, unresolved decisions requiring human input. Write `*(None — design is fully specified)*` only when a plan has no open questions at draft time.*
*Do NOT invent already-decided questions or answer questions yourself.*
*Once the developer answers a question, do NOT delete it — check it off and record the decision taken (`* [x] **Question N:** ... — **Decision:** <decision taken>`) so the decision trail stays in the plan.*
* [x] **Question 1 (How the files are protected):** hashes compared by a script, or file ownership? — **Decision:** file ownership, set by `aapp init` started with `sudo`; the files belong to a separate `aapp` user, and the kit is installed outside the home. No hashes, no recipe.
* [ ] **Question 2 (What the list holds under `.agents/`):** only the skills the kit ships, or also the project's own files there: plugins named `aapp-*`, `.agents/hooks/` and `aapp-hooks/registry.tsv`? What is on the list is locked and guarded, so changing it needs `sudo`.

---

## 📦 6. Change Log & Refinement History
*Tracks how the plan evolved across sessions.*
* **2026-12-28:** Designed: system install, `sudo aapp init` with an `aapp` user, one list of kit files.
* **2026-12-28:** Plan initialized from issue #143: context and open questions; design, tasks and Target Files not written yet.

