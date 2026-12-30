# 🗺️ Plan P-263: Kit File Integrity
* **Created:** 2026-12-28
* **Last Refined:** 2026-12-30
* **Target Issue:** #143
* **Plan ID:** P-263
* **Changelog:** Added: `sudo aapp install` puts the kit in a system folder owned by an `aapp` user, with one log in `/var/log/aapp/`; projects link to the kit's hooks and skills instead of holding copies
* **Commit Mode:** microcommits
* **Changelog Mode:** plan
* **Status:** ⚡ In Development
* **Also Closes:** #350
* **Base:** `09610edb` (develop)
* **Worktree:** .workspace/P263 (plan/P263-kit-file-integrity)
* **Commits:** `8b992559`, `66bb41c9`, `1cefb202`, `519fb060`, `1b34e8c3`, `a55f7cd0`, `93bd466a`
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
- A system install has one log, outside the projects, and each line names its repository.

---

## 2. Technical Blueprint

### 2.1 Links in the project
| In the project | Becomes |
| :--- | :--- |
| `.githooks/aapp-*`, `.githooks/blast-radius-guard` (the hook engines) | links to the installed kit's files |
| `.agents/skills/<name>` for each kit skill folder with a `SKILL.md` | a link to the kit's skill folder |
| `.claude/skills/<name>` | a link to `.agents/skills/<name>`, as today |
| `.githooks/pre-commit` and the other wrappers, `.agents/hooks/`, `.agents/claude/`, `aapp-hooks/registry.tsv`, the project's own skills | stay files of the project, writable and in git (P-265 moves the registry) |

- `core.hooksPath` stays `.githooks`, and the engines keep their paths, so Husky, Lefthook and the guard's line in `settings.json` work unchanged.
- The links differ per machine: `init` lists them in the `.gitignore` of `.githooks` and `.agents`, and takes the old copies out of those branches. After pulling that change, a clone runs `aapp init` once.
- Taking them out: `AAPP::Git::Index::untrack` gets a `recursive` option (a skill is a folder), and `init`'s commit of a kit worktree takes staged removals of paths that are now ignored.
- `.agents/skills/aapp-hooks/` has no `SKILL.md` and stays a real folder.
- Where links do not work (Windows), `init` copies, as it does for `.claude/skills/` today.
- `aapp init` and `aapp pull` never need `sudo`.

### 2.2 The system install
- **Place:** `/usr/local/share/aapp-kit`, owned by `aapp`, readable by all, writable by the owner only; `/usr/local/bin/aapp` is a link to the kit's `aapp`, which `install` now copies into the kit folder too. `AAPP_SYSTEM_PREFIX` replaces `/usr/local`, for tests.
- **When:** `install` started with `sudo` or `doas` by a user other than root (`SUDO_UID`; `DOAS_USER` is a name, resolved by `getpwnam`). "Under `sudo`" means both in this plan.
- **Root without a caller** (a container, CI, cloud-init) installs into its home as today. With the word `system` it works on the system kit: `install system`, `upgrade system`, `uninstall system`.
- **Refused** when a folder above the kit or above the link in `bin` is writable by the calling user, or without a caller by anyone but root (Homebrew on an Intel Mac), or when a test file does not keep its changed owner. Checked before anything else changes.
- **The `aapp` user:** no login, no password; it runs only the fetch and copy of `upgrade system`. An existing one is used as it is; else `AAPP::Paths::aapp_os` decides:
    - Linux and WSL: `useradd -U -r -M -s <nologin> aapp`, with a group of its own; the first that exists of `/usr/sbin/useradd`, `/sbin/useradd`, and of `/usr/sbin/nologin`, `/sbin/nologin`, `/bin/false`
    - FreeBSD: `/usr/sbin/pw useradd aapp -d /nonexistent -s /usr/sbin/nologin`
    - elsewhere (macOS), or without these tools: it must exist, or the install stops and says so
- **Finding the kit:** `aapp` takes the folder it was started from, then `AAPP_LIB`, the system kit, the home kit; a system kit counts as installed however it was started. `AAPP::Paths` and the hook engines take `AAPP_LIB`, the system kit, the home kit. `Help` asks `AAPP::Paths` in place of its own list.
- **The commit check:** `PreCommit` looks for the `aapp` command in the system `bin` folder too, beside `~/.local/bin` and `PATH`; its refusal names both places.
- **"Is this a system install"** has one answer, in `AAPP::Paths`: yes when a system kit exists, whichever kit is running.
- `upgrade` and `uninstall` of a system kit need `sudo` (root without a caller: the word `system`) and say so. Every such hint prints the full path (`sudo /usr/local/bin/aapp upgrade`), from one accessor: not every `sudo` searches `/usr/local/bin`. `develop` refuses while one is installed. A home install still present is named in a warning.

### 2.3 Real and effective user
| Step | Real and effective user |
| :--- | :--- |
| 1. Create `aapp`; create a new empty kit folder beside the installed one, given to the caller | root |
| 2. Fetch and copy the kit into it | the caller |
| 3. Take the new folder (owner root, mode 700), check it, give it to `aapp`, put it in the installed one's place, set the link in `bin` | root |

- The two are always the same. Step 2 is a separate process that clears the groups, then calls `POSIX::setgid` and `POSIX::setuid`: Perl's `$<` and `$>` leave the saved user root. It then checks that root cannot be regained, and stops when it can.
- The switch is one sub, `AAPP::SystemInstall::switch_user($uid, $gid)`; finding the caller is apart from it, since P-265 and P-268 switch to a project's owner.
- **Without a caller:** with `install system` root itself copies the clone it was started from, as no other user may be able to read it. With `upgrade system` step 2 runs as `aapp`: the new folder is given to `aapp`, `HOME` is a temporary folder.
- With a caller its `HOME` is the caller's from the user database, since `sudo` may set root's.
- **The check in step 3:** taking the top folder first keeps the caller from changing it meanwhile. Any link in it refuses the install; setuid, setgid and foreign write bits are removed. Modes are set, whatever the caller's `umask`: 0755 for folders and executables, 0644 for other files.
- **The place:** the installed folder is renamed aside, the new one renamed in, the old one removed; when the second rename fails the old one goes back.
- Root writes no file's content (the copy of `install system` is the one exception), runs no git and no project file, takes no path from a project's or a user's setting, and follows no link. System tools (`useradd`) are called by fixed path.
- **Settings and log:** the commands allowed under `sudo`, when the effective user is root, read the system `main.conf` only and write no log line. Else `aapp.logFile` of the project the command stands in would name a file root appends to. Root's other commands, without `sudo`, read their settings as today.
- `upgrade` fetches the new kit in step 2, and the fetched kit's own code copies it there, so files new in that version are not missed. Root runs the installed kit's code only, never the fetched one's; it reads the new version as text. Removing the installer clone is step 2's too. A system install edits no shell file, and a system uninstall leaves the project's develop hook alone.
- A failure in step 2 leaves the installed kit as it was.
- **Under `sudo` every command except `install`, `upgrade`, `uninstall`, `version` and `help` refuses**, before anything asks git for the repository, so no hook, plugin or test runs as root.
- The first `sudo ./aapp-kit/aapp install` runs a clone as root; the person decides that once.

### 2.4 Status
- `aapp status` prints one warning line when `core.hooksPath` or a link does not lead to the installed kit, naming `aapp init`, which puts it right. Copies made where links do not work are no reason for it.

### 2.5 The write guard (`AAPP::Hooks::WriteGuard`)
- **One list:** `AAPP::KitFiles` holds the kit's own paths; `WriteGuard`, `AAPP::Health` and `AAPP::Issue` each hold a copy today and read it from there.
- **Mounted worktrees (#350):** self-protection compares the absolute written path, before links are followed, in place of the path relative to the file's worktree.
- **The start skill (#143):** `aapp` is on the list.
- **Refused as today:** every `.agents/skills/aapp-*`, the hook registry and a project's own `aapp-*` plugins included, since the kit runs them.
- **The home-installed kit:** edit tools are refused in its folder (`~/.local/share/aapp-kit/`), as in `~/.local/bin/`. A kit linked by `aapp develop` is the checkout and is not affected.

### 2.6 The log
| | System install | Home install |
| :--- | :--- | :--- |
| File | `/var/log/aapp/kit.log`, one for all repositories and users | `aapp.log` in the project's git folder, as today |
| Set elsewhere by | `aapp.logFile` in the system `main.conf` only | a `main.conf`: any path; git config: a path inside the git folder |
| First hook run | writes no setting | sets `aapp.logFile`, as today |

- **Made by** `install` and `upgrade`: the folder (root, 0755) when it is missing, the file (root, group `aapp`, 0660). An existing log is kept, its owner and mode set right. `uninstall` leaves the logs and says where they are.
- **Who writes:** members of the group `aapp`; the group gives no other right. `install` adds its caller with the system's own tool (`usermod -aG`, `pw groupmod`), which counts from the next login; without a caller, or without such a tool, it prints what to do.
- **A user outside the group:** one warning naming the group, nothing is logged, the command goes on.
- **The line, on every install:**
    ```
    2026-12-29T22:32:33Z agent-planning-kit.3fa91c0b72de lorand 2240878 [ NOTICE ] [ plan:commit ] P-268 committed (451f0070)
    ```
    - time (UTC), repository, user, process, tag, command, message; the first four hold no space
    - the repository is `<name>.<hash>`: the main checkout's folder name, any character but a letter, digit, `.`, `_` or `-` written as `-`, and the first 12 characters of the SHA-256 of its real path; `-` outside a repository. A copy in another path has another hash; linked worktrees share one. One sub in `AAPP::Paths`, which P-265 uses too
    - one entry is one line: a line break in a message is written as `\n`
    - an event is its JSON, unchanged, behind the tag `[ EVENT  ]`
- **Writing:** the file is opened for each entry and gets it in one append under `flock` on that open file, with no lock file beside it (only root can create one there); a link in its place is not opened.
- `AAPP::Paths::sys_log_dir` names the folder; `AAPP_SYS_LOG_DIR` replaces it, for tests.
- `event-logger.sample` writes to a file of its own, so every line of the kit's log has this form.
- The documents show `logrotate` with `create 0660 root aapp`, and `chattr +a` for a log that can only grow.

### 2.7 What it does not stop
- The links protect the real files, not what the project points to: an agent with a shell can replace a link or change `core.hooksPath`. `sed -i` on a linked engine replaces that link by a file. Status shows both.
- `git commit --no-verify` (P-264 finds such commits).
- `aapp` writes the log with the rights of the user who runs it, so a shell command of a member of the group can write the file too.
- A malicious or prompt-injected agent: that needs a container or a user of its own for the agent, and a check it cannot reach (CI).

### 🔄 Migration & Compatibility Strategy
- **Compatibility Mode**: `Clean Break`; an install in the home stays supported
- **Fallback Inventory**: `None (Clean Break)`

---

## 🔨 3. Implementation Steps & Execution Checklist
*Phased progression checklist. Mark tasks completed (`[x]`) as you progress so any interrupted or resumed session knows exactly where to pick up. A task given up is closed by a deviation (`aapp amend deviation <id> task <n.m> "<reason>"`, written `[-]`); `aapp done` refuses open tasks.*

### Phase 1: The list and the write guard
- [x] Task 1.1: `AAPP::KitFiles` with the list; `WriteGuard`, `Health` and `Issue` use it. Tests: `test_kit_files_list`, `test_self_protection`, `test_self_protection_in_mounted_worktrees`, `test_home_kit_refused`.

### Phase 2: Links
- [x] Task 2.1: Check first that Claude and Antigravity load a skill whose folder is a link out of the project; a tool that does not is reported before going on.
- [x] Task 2.2: `init` links the engines and skills, ignores them and takes the old copies out of git. No test writes through a link into the kit under test. Tests: `test_untrack_recursive`, `test_init_links_kit_files`, `test_init_replaces_copies_by_links`; `test_skills_installed_and_bridged` no longer writes into a kit skill.
- [x] Task 2.3: The status line. Test: `test_status_names_wrong_links`.

### Phase 3: System install
- [x] Task 3.1: System paths and the search order in `AAPP::Paths`, `aapp` and the hook engines; the test sandbox sets `AAPP_SYSTEM_PREFIX`. Tests: `test_system_kit_first`, `test_hooks_find_system_kit`, `test_system_install_known`, `test_commit_finds_system_aapp`.
- [x] Task 3.2: `AAPP::SystemInstall`: the caller, the checks, the `aapp` user, the three steps, the user switch. Tests: `test_sudo_caller`, `test_system_place_checks`, `test_system_user_by_os`, `test_switch_user`, `test_steps_and_failure`, `test_new_folder_checked`.
- [x] Task 3.3: `install`, `upgrade`, `uninstall`, `develop`, the word `system`, the refusal under `sudo`, and what root reads. Tests: `test_system_install`, `test_system_word`, `test_system_kit_needs_sudo`, `test_root_reads_system_file_only`, `test_develop_refuses_with_system_kit`, `test_commands_refuse_under_sudo`.
- [x] Task 3.4: The log's folder, file and group. Tests: `test_system_log_made`, `test_uninstall_keeps_logs`.
- [x] Task 3.5: Where the log goes on each install; the sample's own file. Tests: `test_log_place_by_install`, `test_log_refuses_link`.
- [x] Task 3.6: The line and the lock; the tests that read the log follow. Tests: `test_log_line_fields`, `test_repository_name`, `test_log_two_writers`.

### Phase 4: Verification & Documentation
- [x] Task 4.1: Update the documents in Target Files.
- [x] Task 4.2: In a throwaway container with `sudo`: install, init as the user, an edit through a link refused, a commit runs the hooks, a failed upgrade keeps the old kit, upgrade, uninstall; step 2 cannot regain root. The same with `system` as root without `sudo`. A project's `aapp.logFile` is not written by `sudo aapp upgrade`. Two users of the group log into the one file; a user outside it gets the warning.
- [ ] Task 4.3: The full suite passes (`aapp test`).
- [x] Task 4.4: Log every finding outside the Target Files as an issue (`aapp issue log`).

### Required Tests
*The suite never runs as root: the owner change, the user lookup and the user switch are passed in, so a test records the calls. Task 4.2 covers the real ones.*
- `t/core/kit_files.t::test_kit_files_list` (new): each kit file matches, by relative and absolute path; `PROJECT.MD`, `CODEMAP.md` and a project's own skill do not.
- `t/core/write-guard.t::test_self_protection` (extended): the `aapp` skill denied in both folders.
- `t/core/write-guard.t::test_self_protection_in_mounted_worktrees` (new): with `.githooks` and `.agents` mounted, a hook, the guard, a kit skill and `.agents/claude/settings.json` denied; `PROJECT.MD`, `CODEMAP.md` and `.agents/skills/custom-deploy/SKILL.md` allowed.
- `t/core/write-guard.t::test_home_kit_refused` (new): an edit in the home kit denied; in a checkout linked by `develop` decided as today.
- `t/core/git/index.t::test_untrack_recursive` (new): a tracked folder leaves the index and stays on disk; without the option it refuses.
- `t/core/install.t::test_init_links_kit_files` (new): engines and skills are links into the kit, ignored by git; wrappers, registry and the project's own skill are files; a commit runs the hooks.
- `t/core/install.t::test_init_replaces_copies_by_links` (new): a project with copies gets links, the copies leave both branches, the registry and the project's checks are kept; a second run changes nothing.
- `t/verb/status.t::test_status_names_wrong_links` (new): a replaced link and a changed `core.hooksPath` each give the line; a right project and one with copies in place of links give none.
- `t/core/paths.t::test_system_kit_first` (new): `AAPP_LIB`, the system kit, the home kit, in that order; `./aapp` of a clone runs the clone although `AAPP_LIB` names another.
- `t/core/install.t::test_hooks_find_system_kit` (new): with a system kit only, a commit and the guard run.
- `t/core/system_install.t::test_sudo_caller` (new): the user behind `sudo` and behind `doas`; none for a plain user, root without `sudo`, or root calling `sudo`.
- `t/core/system_install.t::test_system_place_checks` (new): refused for a folder above that the caller can write, a disk that keeps no owner, and a missing `aapp` user that cannot be created; nothing changed.
- `t/core/system_install.t::test_system_user_by_os` (new): the command for Linux and FreeBSD; an existing user is used; elsewhere, or without the tool, it refuses.
- `t/core/system_install.t::test_switch_user` (new): groups, group and user in that order, also for a user that is not the caller.
- `t/core/system_install.t::test_steps_and_failure` (new): the three steps in order; the fetched kit's code runs in step 2 only; a failed copy, a failed user switch or a regained root leaves the installed kit as it was.
- `t/core/system_install.t::test_new_folder_checked` (new): a link in the new folder refuses, its target untouched; write and setuid bits are gone; files made under `umask 077` end as 0755 and 0644; a failed second rename brings the old kit back.
- `t/core/install.t::test_system_install` (new): the kit and the link land under the prefix; a home install is named in a warning.
- `t/core/install.t::test_system_word` (new): root without a caller: `install` goes to its home, `install system` to the system folder; `upgrade system` copies as `aapp`.
- `t/core/install.t::test_system_kit_needs_sudo` (new): `upgrade` and `uninstall` refuse without `sudo`, changing nothing; the hint holds the full path.
- `t/core/config.t::test_root_reads_system_file_only` (new): under `sudo` git config and the user's file do not count, and the log file they name is untouched; root without `sudo` reads them in its other commands.
- `t/core/paths.t::test_system_install_known` (new): yes with a system kit, also from a clone's `./aapp`; no with a home kit only.
- `t/core/pre-commit.t::test_commit_finds_system_aapp` (new): a commit passes with `aapp` in the system `bin` folder only; without any the refusal names both places.
- `t/core/system_install.t::test_system_log_made` (new): folder, file, owner, group and mode; an existing log keeps its lines; the caller joins the group; without a caller the command is printed.
- `t/core/install.t::test_uninstall_keeps_logs` (new): the log is there, and its place is printed.
- `t/core/event_telemetry.t::test_log_place_by_install` (new): on a system install `kit.log`, or the system `main.conf`'s file, never git config's or the user's, and no setting is written; on a home install a git config path outside the git folder is not used, absolute or by `..`.
- `t/core/event_telemetry.t::test_log_refuses_link` (new): the file a link leads to is untouched; one warning, and the command goes on.
- `t/core/event_telemetry.t::test_log_line_fields` (new): a message and an event have the same first fields; a message of two lines is one entry; the JSON is unchanged.
- `t/core/event_telemetry.t::test_log_two_writers` (new): both writers' entries are there, whole.
- `t/core/paths.t::test_repository_name` (new): two copies of one name differ; a linked worktree has its main checkout's; `-` outside a repository.
- `t/core/install.t::test_develop_refuses_with_system_kit` (new).
- `t/core/install.t::test_commands_refuse_under_sudo` (new): `init`, `done` and a plugin refuse; root without `sudo` is not affected.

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
- [ ] `lib/AAPP/Git/Index.pm` -> `untrack` with `recursive`.
- [ ] `t/core/git/index.t` -> test above.
- [ ] `lib/docs/core/git.md` -> test contract.
- [ ] `lib/AAPP/Runner/Help.pm` -> the kit through `AAPP::Paths`.
- [ ] `lib/AAPP/Constants.pm` -> the system prefix and the user's name.
- [ ] `lib/AAPP/Paths.pm` -> system paths, the search order, the log folder, the repository's name.
- [ ] `lib/AAPP/Config.pm` -> what root reads; who may set `aapp.logFile`.
- [ ] `lib/AAPP/Logger.pm` -> the log's place, its line, the lock; none as root under `sudo`.
- [ ] `lib/AAPP/HookDispatcher.pm` -> writes no log setting on a system install.
- [ ] `lib/AAPP/Hooks/PreCommit.pm` -> looks for `aapp` in the system `bin` folder; still no check of the kit's files at commit time.
- [ ] `examples/hooks/event-logger.sample` -> a file of its own.
- [ ] `aapp` -> the search order; the refusal under `sudo`.
- [ ] `lib/AAPP/Tests.pm` -> `AAPP_SYSTEM_PREFIX` and `AAPP_SYS_LOG_DIR` in the sandbox; reads the new log line.
- [ ] `templates/aapp-pre-commit` -> the search order.
- [ ] `templates/aapp-commit-msg` -> the search order.
- [ ] `templates/aapp-post-commit` -> the search order.
- [ ] `templates/aapp-post-rewrite` -> the search order.
- [ ] `templates/aapp-pre-commit-develop` -> the search order.
- [ ] `templates/blast-radius-guard.sh` -> the search order.
- [ ] `lib/AAPP/Runner/Init.pm` -> links in place of copies.
- [ ] `lib/AAPP/Runner/Install.pm` -> the system install.
- [ ] `lib/AAPP/Runner/Upgrade.pm` -> with a system kit.
- [ ] `lib/AAPP/Runner/Uninstall.pm` -> with a system kit.
- [ ] `lib/AAPP/Runner/Develop.pm` -> refuses with a system kit.
- [ ] `lib/AAPP/Runner/Status.pm` -> the warning line.
- [ ] `t/core/write-guard.t` -> tests above.
- [ ] `t/core/paths.t` -> tests above.
- [ ] `t/core/install.t` -> tests above.
- [ ] `t/core/pre-commit.t` -> test above; hook copies in its fixtures, where a link changes them.
- [ ] `t/core/config.t` -> test above.
- [ ] `t/core/event_telemetry.t` -> tests above.
- [ ] `t/core/runner.t` -> the log line.
- [ ] `t/core/signals.t` -> the log line.
- [ ] `t/core/hooks.t` -> the log line; the sample's file.
- [ ] `t/core/test_engine.t` -> the log line.
- [ ] `t/core/test_repo.t` -> the log line.
- [ ] `t/verb/status.t` -> tests above.
- [ ] `lib/docs/core/write-guard.md` -> test contract.
- [ ] `lib/docs/core/paths.md` -> test contract.
- [ ] `lib/docs/core/install.md` -> test contract.
- [ ] `lib/docs/core/pre-commit.md` -> test contract.
- [ ] `lib/docs/core/config.md` -> what root reads, test contract.
- [ ] `lib/docs/core/event_telemetry.md` -> the log, test contract.
- [ ] `lib/docs/core/runner.md` -> the log line.
- [ ] `lib/docs/core/signals.md` -> the log line.
- [ ] `lib/docs/core/hooks.md` -> the log setting, the sample.
- [ ] `lib/docs/core/test_engine.md` -> the log line.
- [ ] `lib/docs/core/test_repo.md` -> the log line.
- [ ] `lib/docs/verbs/status.md` -> test contract.
- [ ] `README.md` -> the two ways to install.
- [ ] `CHEATSHEET.md` -> `sudo` forms.
- [ ] `.agents/CODEMAP.md` -> the new modules.
- [ ] `ARCHITECTURE.md` -> the new modules, the system kit, the links.
- [ ] `docs/concepts/01-worktree-architecture.md` -> what is a link.
- [ ] `docs/concepts/04-security-and-threat-model.md` -> the system kit and its log, the level, what it does not stop.
- [ ] `docs/reference/02-cli-commands-and-verbs.md` -> `install`, `init`, `upgrade`, `uninstall`.
- [ ] `docs/reference/03-configuration-matrix.md` -> `AAPP_SYSTEM_PREFIX`, `AAPP_SYS_LOG_DIR`, where the kit is looked for, the log.
- [ ] `docs/reference/04-plugin-and-hook-engine.md` -> where the log lies and who sets it.
- [ ] `docs/reference/09-event-telemetry.md` -> the line, the file, rotation.
- [ ] `docs/reference/15-configuration-hierarchy.md` -> `aapp.logFile`; what root reads.
- [ ] `docs/reference/11-document-governance.md` -> skills and engines are links.
- [ ] `docs/reference/14-agent-skills-and-slash-commands.md` -> skills are links.
- [ ] `docs/reference/19-platform-verification.md` -> the `aapp` user outside Linux; systems where `sudo` does not search `/usr/local/bin`; tools that do not follow links.
- [ ] `docs/recipes/getting-started/adopt-existing-repo.md` -> the two ways to install.

Shares files with P-164, P-264, P-265 and P-268: not in development at the same time. P-265 and P-268 need this plan done.

### 🛑 Out of Bounds (Do Not Touch)
- [ ] `lib/AAPP/Sync.pm` -> pull and sync stay as they are.

### Amendments
- **R1** 2026-12-30 · P-263 · `templates/pre-commit` · With the engine linked, a missing kit leaves a dangling link: this wrapper then finds no engine and the commit passes unchecked (shown in a throwaway repository). It must refuse and name 'aapp init'. — approved (Lorand Veres)
- **R2** 2026-12-30 · P-263 · `templates/commit-msg` · With the engine linked, a missing kit leaves a dangling link: this wrapper then finds no engine and the commit passes unchecked (shown in a throwaway repository). It must refuse and name 'aapp init'. — approved (Lorand Veres)
- **DEV-1** 2026-12-30 · `lib/AAPP/Runner/Init.pm` · §2.4 says init puts a wrong core.hooksPath right; a path the project set to its own hook manager is left alone, as §2.1 wants, and init prints the line to add there.
- **DEV-2** 2026-12-30 · `t/core/system_install.t` · Task 4.2 ran in a throwaway Debian 12 virtual machine, not a container: this machine has no container tool. Same checks.

---

## ❓ 5. Open Questions (Optional / Gate)
*Use this section ONLY for genuine, unresolved decisions requiring human input. Write `*(None — design is fully specified)*` only when a plan has no open questions at draft time.*
*Do NOT invent already-decided questions or answer questions yourself.*
*Once the developer answers a question, do NOT delete it — check it off and record the decision taken (`* [x] **Question N:** ... — **Decision:** <decision taken>`) so the decision trail stays in the plan.*
* [x] **Question 1 (How the files are protected):** hashes compared by a script, or file ownership? — **Decision:** file ownership: the kit is installed outside the home, owned by an `aapp` user, and projects point to it.
* [x] **Question 2 (The hook registry and `aapp-*` plugins):** may agents edit them? — **Decision:** no: the write guard keeps refusing them, and with a system kit registering a hook needs `sudo` (P-265).

---

## 📦 6. Change Log & Refinement History
* **2026-12-30:** Plan frozen and activated into ⚡ In Development via freeze-start.
*Tracks how the plan evolved across sessions.*
* **2026-12-30:** The log is locked by `flock` on the file itself.
* **2026-12-29:** Added: the log of a system install and its line (Tasks 3.4 to 3.6).
* **2026-12-29:** Second review carried in: the word `system`, the `aapp` user by OS, file modes, `doas`, what root reads, who copies on an upgrade.
* **2026-12-28:** Review carried in: root's part, the kit's search order, the swap on upgrade, the home kit in the write guard.
* **2026-12-28:** Question 2 decided: no registry edits by agents; registering a hook is P-265's.
* **2026-12-28:** Designed: a system install owned by an `aapp` user; projects link to the kit's hooks and skills.
* **2026-12-28:** Plan initialized from issue #143: context and open questions; design, tasks and Target Files not written yet.

