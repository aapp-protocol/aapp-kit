# 🗺️ Plan P-263: Kit File Integrity
* **Created:** 2026-12-28
* **Last Refined:** 2026-12-28
* **Target Issue:** #143
* **Plan ID:** P-263
* **Changelog:** Added: `sudo aapp install` puts the kit in a system folder owned by an `aapp` user; projects link to the kit's hooks and skills instead of holding copies; with it, lifecycle hooks run only after `sudo aapp hooks approve`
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
- The kit's hooks and skills stay in the installed kit. A project links to them and holds no copy.
- `sudo aapp install` puts the kit in a system folder that belongs to an `aapp` user, so an edit through a link fails.
- An install in the home works as today: the same links, without that protection.
- The write guard's own list is right (#143, #350).

---

## 2. Technical Blueprint

### 2.1 Links in the project
| In the project | Becomes |
| :--- | :--- |
| `.githooks/aapp-*`, `.githooks/blast-radius-guard` (the hook engines) | links to the installed kit's files |
| `.agents/skills/<name>` for each skill the kit ships | a link to the kit's skill folder |
| `.claude/skills/<name>` | a link to `.agents/skills/<name>`, as today |
| `.githooks/pre-commit` and the other wrappers, `.agents/hooks/`, `.agents/claude/`, `aapp-hooks/registry.tsv`, the project's own skills | stay files of the project, in git; the registry counts only once approved (2.5) |

- `core.hooksPath` stays `.githooks`, and the engines keep their paths, so Husky, Lefthook and the guard's line in `settings.json` work unchanged.
- The links differ per machine: `init` lists them in the `.gitignore` of `.githooks` and `.agents`, and takes the old copies out of those branches. After pulling that change, a clone runs `aapp init` once.
- Where links do not work (Windows), `init` copies, as it does for `.claude/skills/` today.
- `aapp init` and `aapp pull` never need `sudo`.

### 2.2 The system install
- **Place:** `/usr/local/share/aapp-kit`, owned by `aapp`, readable by all, writable by the owner only; `/usr/local/bin/aapp` is a link to the kit's `aapp`. `AAPP_SYSTEM_PREFIX` replaces `/usr/local`, for tests.
- **When:** `install` started with `sudo` by a user other than root. Root without `sudo` (a container, CI) installs into its home as today.
- **Refused** when a folder above the kit is writable by the calling user (Homebrew on an Intel Mac), or when a test file does not keep its changed owner. Checked before anything else changes.
- **The `aapp` user:** no login, no password, runs nothing. Created on Linux; elsewhere it must exist, or the install stops and says so.
- **Finding the kit:** `AAPP_LIB`, then the system kit, then the home kit; the same order in `aapp`, `AAPP::Paths` and the hook engines, which look in the home only today.
- `upgrade` and `uninstall` of a system kit need `sudo` and say so. `develop` refuses while one is installed. A home install still present is named in a warning.

### 2.3 Real and effective user
| Step | Real and effective user |
| :--- | :--- |
| 1. Create `aapp`; create a new empty kit folder beside the installed one, given to the caller | root |
| 2. Fetch and copy the kit into it | the caller |
| 3. Give the folder to `aapp`, put it in the installed one's place, set the link in `bin` | root |

- The two are always the same. Step 2 is a separate process that sets groups, group and user for good, then checks that root cannot be regained; it stops when it can.
- Root writes no file's content, runs no git and no project file, takes no path from a setting, and follows no link. System tools (`useradd`) are called by fixed path.
- A failure in step 2 leaves the installed kit as it was.
- **Under `sudo` every command except `install`, `upgrade`, `uninstall`, `hooks approve`, `version` and `help` refuses**, so no hook, plugin or test runs as root.
- The first `sudo ./aapp-kit/aapp install` runs a clone as root; the person decides that once.

### 2.4 Status
- `aapp status` prints one warning line when `core.hooksPath` or a link does not lead to the installed kit, naming `aapp init`, which puts it right.

### 2.5 Registering a hook needs `sudo`
The registry decides what the kit runs, so an agent must not be able to change what counts.
- **`sudo aapp hooks approve`**, in the project: the caller's process checks the registry, prints its handlers and its hash, and asks; root then writes the project's path and that hash to `approved-hooks` in the system config folder (`AAPP::Paths::sys_conf_dir`), a file root owns. It asks on a terminal only.
- Every handler in the registry must have its `sha256`, or the approval refuses: the one approved hash then covers the handlers too.
- **With a system kit** the dispatcher compares the registry's hash with the approved one before it runs anything:
    - approved: as today
    - changed, removed or never approved: the step refuses, naming `sudo aapp hooks approve`; a removed gate is no way round it
    - no registry line and nothing approved: no hooks, as today
- **`aapp.hook.<event>` in the git config** has no hash and any agent can set it: with a system kit it is not run, and `aapp hooks list` says so.
- A registry that came with a pull needs its approval too: each machine decides what it runs.
- **With a home install** there is nothing root owns: registry and git config work as today, and only the write guard keeps agents off the registry.
- `sudo` without a password (many containers) approves for an agent as well.

### 2.6 The write guard (`AAPP::Hooks::WriteGuard`)
- **One list:** `AAPP::KitFiles` holds the kit's own paths; `WriteGuard`, `AAPP::Health` and `AAPP::Issue` each hold a copy today and read it from there.
- **Mounted worktrees (#350):** self-protection compares the absolute written path, before links are followed, in place of the path relative to the file's worktree.
- **The start skill (#143):** `aapp` is on the list.
- **Refused as today:** every `.agents/skills/aapp-*`, the hook registry and a project's own `aapp-*` plugins included, since the kit runs them.

### 2.7 What it does not stop
- The links protect the real files, not what the project points to: an agent with a shell can replace a link or change `core.hooksPath`. `sed -i` on a linked engine replaces that link by a file. Status shows both.
- `git commit --no-verify` (P-264 finds such commits).
- A malicious or prompt-injected agent: that needs a container or a user of its own for the agent, and a check it cannot reach (CI).

### 🔄 Migration & Compatibility Strategy
- **Compatibility Mode**: `Clean Break`; an install in the home stays supported
- **Fallback Inventory**: `None (Clean Break)`

---

## 🔨 3. Implementation Steps & Execution Checklist
*Phased progression checklist. Mark tasks completed (`[x]`) as you progress so any interrupted or resumed session knows exactly where to pick up. A task given up is closed by a deviation (`aapp amend deviation <id> task <n.m> "<reason>"`, written `[-]`); `aapp done` refuses open tasks.*

### Phase 1: The list and the write guard
- [ ] Task 1.1: `AAPP::KitFiles` with the list; `WriteGuard`, `Health` and `Issue` use it. Tests: `test_kit_files_list`, `test_self_protection`, `test_self_protection_in_mounted_worktrees`.

### Phase 2: Links
- [ ] Task 2.1: Check first that Claude and Antigravity load a skill whose folder is a link out of the project; a tool that does not is reported before going on.
- [ ] Task 2.2: `init` links the engines and skills, ignores them and takes the old copies out of git. No test writes through a link into the kit under test. Tests: `test_init_links_kit_files`, `test_init_replaces_copies_by_links`.
- [ ] Task 2.3: The status line. Test: `test_status_names_wrong_links`.

### Phase 3: System install
- [ ] Task 3.1: System paths and the search order in `AAPP::Paths`, `aapp` and the hook engines; the test sandbox sets `AAPP_SYSTEM_PREFIX`. Tests: `test_system_kit_first`, `test_hooks_find_system_kit`.
- [ ] Task 3.2: `AAPP::SystemInstall`: the caller, the checks, the `aapp` user, the three steps. Tests: `test_sudo_caller`, `test_system_place_checks`, `test_steps_and_failure`.
- [ ] Task 3.3: `install`, `upgrade`, `uninstall`, `develop`, and the refusal under `sudo`. Tests: `test_system_install`, `test_system_kit_needs_sudo`, `test_develop_refuses_with_system_kit`, `test_commands_refuse_under_sudo`.

### Phase 4: Hook approval
- [ ] Task 4.1: `aapp hooks approve` and the approved file. Test: `test_hooks_approve`.
- [ ] Task 4.2: The dispatcher and `hooks list` with a system kit. Tests: `test_registry_needs_approval`, `test_config_hooks_not_run_with_system_kit`.

### Phase 5: Verification & Documentation
- [ ] Task 5.1: Update the documents in Target Files.
- [ ] Task 5.2: In a throwaway container with `sudo`: install, init as the user, an edit through a link refused, a commit runs the hooks, a failed upgrade keeps the old kit, upgrade, uninstall; step 2 cannot regain root; a changed registry refuses until `sudo aapp hooks approve`.
- [ ] Task 5.3: The full suite passes (`aapp test`).
- [ ] Task 5.4: Log every finding outside the Target Files as an issue (`aapp issue log`).

### Required Tests
*The suite never runs as root: the owner change, the user lookup and the user switch are passed in, so a test records the calls. Task 5.2 covers the real ones.*
- `t/core/kit_files.t::test_kit_files_list` (new): each kit file matches, by relative and absolute path; `PROJECT.MD`, `CODEMAP.md` and a project's own skill do not.
- `t/core/write-guard.t::test_self_protection` (extended): the `aapp` skill denied in both folders.
- `t/core/write-guard.t::test_self_protection_in_mounted_worktrees` (new): with `.githooks` and `.agents` mounted, a hook, the guard, a kit skill and `.agents/claude/settings.json` denied; `PROJECT.MD`, `CODEMAP.md` and `.agents/skills/custom-deploy/SKILL.md` allowed.
- `t/core/install.t::test_init_links_kit_files` (new): engines and skills are links into the kit, ignored by git; wrappers, registry and the project's own skill are files; a commit runs the hooks.
- `t/core/install.t::test_init_replaces_copies_by_links` (new): a project with copies gets links, the copies leave both branches, the registry and the project's checks are kept; a second run changes nothing.
- `t/verb/status.t::test_status_names_wrong_links` (new): a replaced link and a changed `core.hooksPath` each give the line; a right project gives none.
- `t/core/paths.t::test_system_kit_first` (new): `AAPP_LIB`, the system kit, the home kit, in that order.
- `t/core/install.t::test_hooks_find_system_kit` (new): with a system kit only, a commit and the guard run.
- `t/core/system_install.t::test_sudo_caller` (new): the user behind `sudo`; none for a plain user, root without `sudo`, or root calling `sudo`.
- `t/core/system_install.t::test_system_place_checks` (new): refused for a folder above that the caller can write, a disk that keeps no owner, and a missing `aapp` user that cannot be created; nothing changed.
- `t/core/system_install.t::test_steps_and_failure` (new): the three steps in order; a failed copy, a failed user switch or a regained root leaves the installed kit as it was.
- `t/core/install.t::test_system_install` (new): the kit and the link land under the prefix; a home install is named in a warning.
- `t/core/install.t::test_system_kit_needs_sudo` (new): `upgrade` and `uninstall` refuse without `sudo`, changing nothing.
- `t/core/install.t::test_develop_refuses_with_system_kit` (new).
- `t/core/install.t::test_commands_refuse_under_sudo` (new): `init`, `done` and a plugin refuse; root without `sudo` is not affected.
- `t/verb/hooks.t::test_hooks_approve` (new): refused without `sudo`, without a terminal, and for a handler without a hash; otherwise the project's path and the registry's hash are in the approved file, replacing its earlier one and leaving other projects' lines.
- `t/core/hooks.t::test_registry_needs_approval` (new): with a system kit, an approved registry runs; a changed, a removed and a never approved one refuse the step; with a home install all run as today.
- `t/core/hooks.t::test_config_hooks_not_run_with_system_kit` (new): `aapp.hook.<event>` is not run and `hooks list` says so.

---

## 💥 4. Blast Radius & System Boundaries
*Defines exactly what files may be modified or created. Serves as a strict boundary wall for execution.*

### 📂 Target Files (Modifications & Additions)
> **Rule for Execution Agent:** You are strictly forbidden from modifying any files outside of this explicit list without prior human approval.
>
> **Authoring rule:** the **first** `backticked path` on a line is the target. Everything after it is prose — the pre-commit hook ignores it, so naming another file in a description does *not* grant access to it. To add a second file, give it its own line. (`NEW FILE` and similar markers are skipped, so the path after them is used.)
- [ ] `NEW FILE` -> `lib/AAPP/KitFiles.pm` -> the list, the links and their check.
- [ ] `NEW FILE` -> `t/core/kit_files.t` -> its tests.
- [ ] `NEW FILE` -> `lib/docs/core/kit_files.md` -> its contract.
- [ ] `NEW FILE` -> `lib/AAPP/SystemInstall.pm` -> the caller, the checks, the three steps.
- [ ] `NEW FILE` -> `t/core/system_install.t` -> its tests.
- [ ] `NEW FILE` -> `lib/docs/core/system_install.md` -> its contract.
- [ ] `lib/AAPP/Hooks/WriteGuard.pm` -> self-protection by the list, on the absolute written path.
- [ ] `lib/AAPP/Health.pm` -> the list in place of its own patterns.
- [ ] `lib/AAPP/Issue.pm` -> the list in place of its own patterns.
- [ ] `lib/AAPP/Constants.pm` -> the system prefix and the user's name.
- [ ] `lib/AAPP/Paths.pm` -> system paths and the search order.
- [ ] `aapp` -> the search order; the refusal under `sudo`.
- [ ] `lib/AAPP/Tests.pm` -> `AAPP_SYSTEM_PREFIX` in the sandbox.
- [ ] `templates/aapp-pre-commit` -> the search order.
- [ ] `templates/aapp-commit-msg` -> the search order.
- [ ] `templates/aapp-post-commit` -> the search order.
- [ ] `templates/aapp-post-rewrite` -> the search order.
- [ ] `templates/aapp-pre-commit-develop` -> the search order.
- [ ] `templates/blast-radius-guard.sh` -> the search order.
- [ ] `lib/AAPP/Runner/Init.pm` -> links in place of copies.
- [ ] `NEW FILE` -> `lib/AAPP/Runner/Hooks/Approve.pm` -> `aapp hooks approve`.
- [ ] `lib/AAPP/Runner/Hooks.pm` -> the word `approve`; the list's approval state.
- [ ] `lib/AAPP/Hook.pm` -> the approved file, read and compared.
- [ ] `lib/AAPP/HookDispatcher.pm` -> the check before any handler.
- [ ] `t/core/hooks.t` -> tests above.
- [ ] `t/verb/hooks.t` -> test above.
- [ ] `lib/docs/core/hooks.md` -> test contract.
- [ ] `lib/docs/verbs/hooks.md` -> `approve`, test contract.
- [ ] `docs/reference/04-plugin-and-hook-engine.md` -> approval, git config hooks with a system kit.
- [ ] `lib/AAPP/Runner/Install.pm` -> the system install.
- [ ] `lib/AAPP/Runner/Upgrade.pm` -> with a system kit.
- [ ] `lib/AAPP/Runner/Uninstall.pm` -> with a system kit.
- [ ] `lib/AAPP/Runner/Develop.pm` -> refuses with a system kit.
- [ ] `lib/AAPP/Runner/Status.pm` -> the warning line.
- [ ] `t/core/write-guard.t` -> tests above.
- [ ] `t/core/paths.t` -> tests above.
- [ ] `t/core/install.t` -> tests above.
- [ ] `t/core/pre-commit.t` -> hook copies in its fixtures, where a link changes them.
- [ ] `t/verb/status.t` -> tests above.
- [ ] `lib/docs/core/write-guard.md` -> test contract.
- [ ] `lib/docs/core/paths.md` -> test contract.
- [ ] `lib/docs/core/install.md` -> test contract.
- [ ] `lib/docs/verbs/status.md` -> test contract.
- [ ] `README.md` -> the two ways to install.
- [ ] `CHEATSHEET.md` -> `sudo` forms.
- [ ] `ARCHITECTURE.md` -> the new modules, the system kit, the links.
- [ ] `docs/concepts/01-worktree-architecture.md` -> what is a link.
- [ ] `docs/concepts/04-security-and-threat-model.md` -> the system kit, its level, hook approval, what it does not stop.
- [ ] `docs/reference/02-cli-commands-and-verbs.md` -> `install`, `init`, `upgrade`, `uninstall`.
- [ ] `docs/reference/03-configuration-matrix.md` -> `AAPP_SYSTEM_PREFIX`, where the kit is looked for.
- [ ] `docs/reference/11-document-governance.md` -> skills and engines are links.
- [ ] `docs/reference/14-agent-skills-and-slash-commands.md` -> skills are links.
- [ ] `docs/reference/19-platform-verification.md` -> the `aapp` user outside Linux; systems where `sudo` does not search `/usr/local/bin`; tools that do not follow links.
- [ ] `docs/recipes/getting-started/adopt-existing-repo.md` -> the two ways to install.

*Shares files with P-251 and P-260, and `AAPP::Paths` with P-164: not in development at the same time. Any order works.*

### 🛑 Out of Bounds (Do Not Touch)
- [ ] `lib/AAPP/Hooks/PreCommit.pm` -> no check of these files at commit time.
- [ ] `lib/AAPP/Sync.pm` -> pull and sync stay as they are.

---

## ❓ 5. Open Questions (Optional / Gate)
*Use this section ONLY for genuine, unresolved decisions requiring human input. Write `*(None — design is fully specified)*` only when a plan has no open questions at draft time.*
*Do NOT invent already-decided questions or answer questions yourself.*
*Once the developer answers a question, do NOT delete it — check it off and record the decision taken (`* [x] **Question N:** ... — **Decision:** <decision taken>`) so the decision trail stays in the plan.*
* [x] **Question 1 (How the files are protected):** hashes compared by a script, or file ownership? — **Decision:** file ownership: the kit is installed outside the home, owned by an `aapp` user, and projects point to it.
* [x] **Question 2 (The hook registry and `aapp-*` plugins):** may agents edit them? — **Decision:** no: the write guard keeps refusing them, and with a system kit registering a hook needs `sudo` (2.5).

---

## 📦 6. Change Log & Refinement History
*Tracks how the plan evolved across sessions.*
* **2026-12-28:** Question 2 decided: no registry edits by agents; registering a hook needs `sudo`.
* **2026-12-28:** Designed: a system install owned by an `aapp` user; projects link to the kit's hooks and skills.
* **2026-12-28:** Plan initialized from issue #143: context and open questions; design, tasks and Target Files not written yet.

