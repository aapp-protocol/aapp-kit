# 🗺️ Plan P-268: Config Writer
* **Created:** 2026-12-29
* **Last Refined:** 2026-12-31
* **Target Issue:** none
* **Plan ID:** P-268
* **Changelog:** Added: `aapp config` shows and writes settings; on a system install the settings that decide approvals, the test command, branch protection, the write guard's allowlist, the log and limits count from the system `main.conf` only
* **Commit Mode:** microcommits
* **Changelog Mode:** plan
* **Status:** ⚡ In Development
* **Base:** `14884826` (develop)
* **Worktree:** .workspace/P268 (plan/P268-config-writer)
* **Commits:** `27e3161a`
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
Every `aapp.*` setting can stand in the project's `.git/config`, which anyone working in the project can write, an agent included. Some settings decide who approves work or which program runs, so an agent can loosen its own rules there.

**Where it matters most:** `aapp-loop` with two users. The repository is shared by group, so the agent's user can write `.git/config`. The loop decides by `aapp.governance`, `aapp.issueAutoClose` and `aapp.integrate` whether it lands work itself, and runs `aapp.testCommand` as its own user.

**What exists:** the system `main.conf` (`/etc/aapp/` on Linux) wins over git config and can hold a section per repository. It refuses `issueAutoClose`, `integrate`, `testCommand` and the branch protection keys, a value it does not hold falls back to git config, and nothing writes it.

**Goal:**
- On a system install the settings that guard the work count from the system `main.conf` only.
- One writer puts each setting where it belongs: a command for people, a module for admin scripts.
- A home install works as today.

**Level:** as P-263. A process can point its own `aapp` commands at another settings folder (`AAPP_SYS_CONF_DIR`); it cannot change what another user's process reads.

**Limit:** git itself runs programs named in `.git/config` (`core.fsmonitor`, `core.hooksPath`). Guarded settings do not make a git folder the agent can write safe for another user who runs git there.

**Builds on P-263** (the system install, the user switch, what root may read) **and P-265** (hooks leave `main.conf`).

---

## 2. Technical Blueprint
### 2.1 The settings table (`AAPP::Settings`)
One table names every `aapp.*` key with its type and its place. It replaces `%UPPER_ALLOWLIST`.

| Place | Keys | System install | Home install |
| :--- | :--- | :--- | :--- |
| **guarded** | `governance`, `governanceHandler`, `governanceTimeout`, `amendmentApprovalRequired`, `issueAutoClose`, `integrate`, `testCommand`, `planSession`, `protectStable`, `protectedBranches`, `devBranch`, `requireGpgSigning`, `fixMaxFiles`, `fixMaxLines`, `maxEmergencyHotfixes`, `allowPath`, `logFile`, `allowLocalHooks` | the system `main.conf`, else the default | system, user, git config, as today |
| **either** | `aiAttribution`, `aiNotes`, `subjectMaxLen`, `commitLineMaxLen`, `bodyMaxLen`, `quarantineIgnored` | system, user, git config, as today | the same |
| **project** | every other key (counters, `companion.*`, `planState.*`, ways of working) | git config | the same |

- `planSession` is guarded as `testCommand` is: `aapp start` runs it as a shell command of the user who starts the plan.
- `devBranch` is guarded because branch protection holds only while that branch exists: a name that does not exist turns it off.
- `requireGpgSigning`: `true` at any level turns it on; a lower level never turns it off.
- `issueAutoClose` was a repository setting only (P-258); it moves because it decides whether a fix lands without a person.
- `allowPath` opens folders to the edit tools, so a project cannot widen what an administrator set.
    - `companion add` and `companion remove` no longer write it, on any install: the write guard finds a companion by `aapp.companion.<name>.path`, before the allowlist.
    - That key is a project setting. On a system install a companion without the kit's own guard is therefore open only when its folder is in the system `allowPath`; one with the guard is decided by that guard, as today.
    - The report of `init` counts the entries in effect.
- `logFile`: the table takes over P-263's rule that on a system install only the system `main.conf` names the log. The default there is `kit.log`; on a home install P-263's check of a git config path stays.
- `allowLocalHooks`: the table takes over P-265's rule for it; `AAPP::Hook::local_allowed` keeps none of its own.
- **Types:** boolean, whole number, words, text (one line). The words of `governance` and `integrate` move to `AAPP::Constants`, where their readers take them too. Another setting with fixed words is checked by its reader, as today.
- Whether this is a system install is answered by `AAPP::Paths` (P-263), whichever kit is running.

### 2.2 Reading (`AAPP::Config`)
- On a system install `load` takes a guarded key from the system file only. A value it leaves out is kept with its origin, for `list` and `status`.
- The user's `main.conf` does not count for guarded keys there: it belongs to the same user as the agent. `requireGpgSigning` is the exception: `load` itself takes `true` from any level, since it only makes the rule stricter. `AAPP::Signing::required` keeps no rule of its own.
- **Quoted values:** one scan of the line finds the comment and takes the escapes `\"` and `\\` out. Another escape or an open quote is an error with file and line. The writer escapes the same two.
- `AAPP::Config::set` and `add` refuse a guarded key on a system install, so no command of the kit writes a value nobody reads.
- `init` does not seed guarded keys there (`integrate` and `maxEmergencyHotfixes` today).

### 2.3 The writer (`AAPP::ConfigWriter`)
- `set`, `add` (one more value of a key with several) and `unset` take the key, the value, the place and the repository. They answer a return number and a message: no prompt, no exit, no `sudo`. An admin script calls them directly.
- **A value is checked before anything is written:** a known key, its type, a place the key may stand in.

| Belongs in | Effective user 0 | Any other user |
| :--- | :--- | :--- |
| the system `main.conf` | writes it | refuses, nothing changed |
| the user's `main.conf` | writes it as the project's owner, in that user's home | writes it |
| the project's git config | writes it as the project's owner | writes it, as today |

- **As the project's owner:** the user and group of the project's git folder, from the file system and not from `sudo`, so a script running as root needs no caller. A child process switches with P-263's one implementation and runs git there. The file keeps its owner, and a link in the project leads no further than its owner could go. When root owns the project, root writes.
- **Writing a `main.conf`:**
    - only the line concerned changes; comments, order and other sections stay
    - the new text goes to a file beside it, is read back with the kit's own parser and must give exactly the value asked for; then it takes the old one's place
    - the system file is owned by root, mode 0644, its folder 0755; the user's keeps its mode
    - it refuses a file or folder that is a link, and a system folder others can write
    - a lock on a file beside it, so two writers lose nothing
    - a `main.conf` that cannot be parsed is not touched; the message names the file and line
- **One repository or all:** a section `[aapp "repo:<path>"]` or the plain `[aapp]`. The path is the main checkout, as its real path; a folder without its own git folder is refused.

### 2.4 The command
```
aapp config set <key> <value> [ system | user | project ] [ repo <path> | all ]
aapp config add <key> <value> [ system | user | project ] [ repo <path> | all ]
aapp config unset <key> [ system | user | project ] [ repo <path> | all ]
aapp config get <key>
aapp config list [ all ]
```
- `<key>` without `aapp.`, or with it.
- **The place** comes from the table. An **either** key goes to git config unless `system` or `user` is given; a **guarded** key on a system install goes to the system file, and `user` and `project` are refused for `set` and `add`.
- **`project`** is the project's git config. `aapp config unset integrate project` clears a guarded value there that is not read.
- **The repository** is the one the command stands in; the command looks for it only when it needs one and is not root, so `all` and `repo <path>` work outside a repository. `repo <path>` names another; `all` is every repository of the machine, in a `main.conf` only.
- **As root** the command asks git for no repository: `repo <path>` or `all` is given, else it refuses naming both. The user's `main.conf` and git config need `repo <path>`, which says whose they are.
- When the module refuses because of the user, the command prints the whole line to run, the path filled in: `sudo /usr/local/bin/aapp config set integrate squash repo /srv/projects/shop`. It never starts `sudo` itself.
- `get` prints the value, where it comes from, and a value that is set but not read. `list` prints the settings that are set; `all` adds the defaults.
- `set`, `add` and `unset` join the commands allowed under `sudo` (`AAPP::SystemInstall::root_run`). `get` and `list` are reads a plugin step may run; the others are not.

### 2.5 Status
- One line in `aapp status` while the project's git config or the user's file sets a guarded key that is not read and differs from the value in effect, naming the keys, `aapp config set`, and `aapp config unset <key> project` to clear the value (`user` for the user's file).

### 2.6 What `aapp-loop` gets
- Its calls of `AAPP::Config::get`, `issue_auto_close` and the governance readers give the guarded values without a change, `testCommand` included.
- The agent's `aapp` commands read the same system file, so no value has to be handed to them for the rules to hold.
- What stays open there is the limit in §1: a git folder the agent can write. It is settled in its own repository.
- Its own changes (read once at the start, name the useful limits in the prompt, run the tests as the agent's user) are planned in its own repository.

### 🔄 Migration & Compatibility Strategy
- **Compatibility Mode**: `Clean Break`: on a system install a guarded value in git config does not count; it is set again with `aapp config set`. `allowPath` entries that `companion add` wrote have no effect there.
- **Fallback Inventory**: `None (Clean Break)`

---

## 🔨 3. Implementation Steps & Execution Checklist
*Phased progression checklist. Mark tasks completed (`[x]`) as you progress so any interrupted or resumed session knows exactly where to pick up. A task given up is closed by a deviation (`aapp amend deviation <id> task <n.m> "<reason>"`, written `[-]`); `aapp done` refuses open tasks.*

### Phase 1: The table and reading
- [x] Task 1.1: `AAPP::Settings` with every key, type and place; `AAPP::Config` uses it in place of its own list; the two word lists in `AAPP::Constants`; the escapes in quoted values. Tests: `test_table_covers_every_key`, `test_value_types`, `test_quoted_values`.
- [x] Task 1.2: Guarded keys on a system install in `load`, `set` and `add`; `init` seeds none. Tests: `test_guarded_keys_on_system_install`, `test_signing_only_turned_on`, `test_init_seeds_no_guarded_key`.
- [ ] Task 1.3: `allowPath`: companions without it, and the write guard on a system install. Tests: `test_companion_writes_no_allow_path`, `test_companion_without_guard`.

### Phase 2: The writer
- [x] Task 2.1: `AAPP::ConfigWriter` for a `main.conf`. Tests: `test_write_keeps_the_rest`, `test_write_reads_back`, `test_write_refusals`, `test_two_writers`.
- [x] Task 2.2: Who may write what, and git config as the project's owner. Tests: `test_effective_user`, `test_git_config_as_owner`.

### Phase 3: The command
- [x] Task 3.1: `config set`, `add` and `unset`; allowed under `sudo`. Tests: `test_config_set_places`, `test_config_unset_project`, `test_config_set_prints_sudo_line`, `test_config_as_root`.
- [x] Task 3.2: `config get` and `list`. Test: `test_config_get_and_list`.
- [x] Task 3.3: The status line. Test: `test_status_names_unread_settings`.
- [x] Task 3.4: Messages that tell a person to set a guarded key name `aapp config set`: the adoption tasks, the branch protection refusal and the rules file.

### Phase 4: Verification & Documentation
- [x] Task 4.1: Update the documents in Target Files.
- [x] Task 4.2: In the local Debian 12 virtual machine, on a throwaway layer: a guarded key refused as the user with the line to run; that line works; a script running as root calls the module; root sets a git config value and the file still belongs to the user; an agent's value in `.git/config` does not count, `allowPath` and `logFile` included.
- [ ] Task 4.3: The full suite passes (`aapp test`).
- [ ] Task 4.4: Log every finding outside the Target Files as an issue (`aapp issue log`).

### Required Tests
*The suite never runs as root: the effective user and the user switch are passed in, as in P-263. A system install is `AAPP_SYSTEM_PREFIX` and `AAPP_SYS_CONF_DIR` in the sandbox.*
- `t/core/settings.t::test_table_covers_every_key` (new): every `aapp.*` key the code reads is in the table, and every key of the configuration reference.
- `t/core/settings.t::test_value_types` (new): each type takes its values and refuses others, naming the key; an unknown key is refused.
- `t/core/config.t::test_quoted_values` (new): `\"` and `\\` are taken out, a `#` or `;` in quotes is no comment; another escape and an open quote refuse with file and line.
- `t/core/config.t::test_guarded_keys_on_system_install` (new): git config and the user's file do not count, for `allowPath` and `logFile` too, the default stands; the system file counts, its section for this repository first; `set` refuses; on a home install all as today.
- `t/core/config.t::test_signing_only_turned_on` (new): `true` at any level holds, on a system install in the user's file and git config too; a lower `false` changes nothing.
- `t/core/signing.t::test_required_from_upper_level` (changed): one reading of the setting gives the answer, on both installs.
- `t/core/config.t::test_allow_local_hooks_place` (checked): the rule holds as it did, from the table.
- `t/core/install.t::test_commands_refuse_under_sudo` (changed): `config set`, `add` and `unset` run as root; `config get` and `list` under `sudo` refuse.
- `t/core/config.t::test_disallowed_key_refusal` (checked): a counter in a `main.conf` is still refused with file, line and key.
- `t/core/config.t::test_issue_auto_close` (checked): unchanged on a home install.
- `t/core/install.t::test_init_seeds_no_guarded_key` (new): on a system install only.
- `t/verb/companion.t::test_companion_writes_no_allow_path` (new): after `add` and `remove` the project's `allowPath` is as it was; an edit in the companion is decided by its guard.
- `t/core/write-guard.t::test_companion_without_guard` (new): on a system install refused, and allowed once its folder is in the system `allowPath`; on a home install allowed as today.
- `t/core/config_writer.t::test_write_keeps_the_rest` (new): comments, order and other sections stay; a new section and a new file are made; `unset` takes out its line only.
- `t/core/config_writer.t::test_write_reads_back` (new): values with `#`, `;`, spaces and quotes come back as given; one the parser cannot give back is refused.
- `t/core/config_writer.t::test_write_refusals` (new): a link, a folder others can write, a file that does not parse, a path that is no main checkout; the file is as it was.
- `t/core/config_writer.t::test_two_writers` (new): both values are there.
- `t/core/config_writer.t::test_effective_user` (new): user 0 and another user, for each of the three places.
- `t/core/config_writer.t::test_git_config_as_owner` (new): the switch is asked for the owner of the git folder, and for none when that is root; a failed switch writes nothing.
- `t/verb/config.t::test_config_set_places` (new): each kind of key lands in its place on both installs; `system`, `user`, `repo` and `all`; `all` for git config refuses; a guarded key with `project` refuses on a system install; `all` works outside a repository.
- `t/verb/config.t::test_config_unset_project` (new): the unread value is gone, the system file is as it was, and the status line is gone.
- `t/verb/config.t::test_config_set_prints_sudo_line` (new): the line holds the full path of `aapp`, the value quoted for the shell and the main checkout, also from a linked worktree.
- `t/verb/config.t::test_config_as_root` (new): without `repo` or `all` it refuses; with one it runs no git as root.
- `t/verb/config.t::test_config_get_and_list` (new): value, origin and a value that is not read, as text and as `json`.
- `t/verb/status.t::test_status_names_unread_settings` (new): the line for a value that differs, none for the same value or on a home install.

---

## 💥 4. Blast Radius & System Boundaries
*Defines exactly what files may be modified or created. Serves as a strict boundary wall for execution.*

### 📂 Target Files (Modifications & Additions)
> **Rule for Execution Agent:** You are strictly forbidden from modifying any files outside of this explicit list without prior human approval.
>
> **Authoring rule:** the **first** `backticked path` on a line is the target. Everything after it is prose — the pre-commit hook ignores it, so naming another file in a description does *not* grant access to it. To add a second file, give it its own line. (`NEW FILE` and similar markers are skipped, so the path after them is used.)
- [ ] `NEW FILE` -> `lib/AAPP/Settings.pm` -> the table.
- [ ] `NEW FILE` -> `t/core/settings.t` -> its tests.
- [ ] `NEW FILE` -> `lib/docs/core/settings.md` -> its contract.
- [ ] `NEW FILE` -> `lib/AAPP/ConfigWriter.pm` -> the writer.
- [ ] `NEW FILE` -> `t/core/config_writer.t` -> its tests.
- [ ] `NEW FILE` -> `lib/docs/core/config_writer.md` -> its contract.
- [ ] `NEW FILE` -> `lib/AAPP/Runner/Config.pm` -> the noun `config`.
- [ ] `NEW FILE` -> `lib/AAPP/Runner/Config/Set.pm` -> `config set`.
- [ ] `NEW FILE` -> `lib/AAPP/Runner/Config/Add.pm` -> `config add`.
- [ ] `NEW FILE` -> `lib/AAPP/Runner/Config/Unset.pm` -> `config unset`.
- [ ] `NEW FILE` -> `lib/AAPP/Runner/Config/Get.pm` -> `config get`.
- [ ] `NEW FILE` -> `lib/AAPP/Runner/Config/List.pm` -> `config list`.
- [ ] `NEW FILE` -> `t/verb/config.t` -> the command's tests.
- [ ] `NEW FILE` -> `lib/docs/verbs/config.md` -> the command's contract.
- [ ] `lib/AAPP/Config.pm` -> the table in place of the list; guarded keys; the parser open to the writer.
- [ ] `lib/AAPP/Constants.pm` -> the words of `governance` and `integrate`.
- [ ] `lib/AAPP/Governance.pm` -> its words from `AAPP::Constants`.
- [ ] `lib/AAPP/Plan.pm` -> the words of `integrate` from `AAPP::Constants`.
- [ ] `lib/AAPP/SystemInstall.pm` -> `config` among the commands of root; the project's owner by a path.
- [ ] `lib/AAPP/Hook.pm` -> `local_allowed` without a rule of its own.
- [ ] `lib/AAPP/Signing.pm` -> `required` without a rule of its own.
- [ ] `lib/AAPP/Runner/Companion.pm` -> `allowPath` stays as it is.
- [ ] `lib/AAPP/Runner/Companion/Add.pm` -> writes no `allowPath`.
- [ ] `lib/AAPP/Hooks/WriteGuard.pm` -> a companion without a guard on a system install.
- [ ] `lib/AAPP/Runner/Init.pm` -> no guarded key seeded on a system install; the allowlist entries in effect.
- [ ] `lib/AAPP/Runner/Status.pm` -> the line.
- [ ] `lib/AAPP/Adoption.pm` -> the command in its setup tasks.
- [ ] `lib/AAPP/Hooks/PreCommit.pm` -> the command in the branch protection refusal.
- [ ] `aapp` -> `config` under `sudo`, outside a repository, and as a plugin step's read.
- [ ] `lib/verbs.tsv` -> `config`.
- [ ] `t/core/config.t` -> tests above.
- [ ] `t/core/install.t` -> tests above.
- [ ] `t/core/system_install.t` -> the owner by a path.
- [ ] `t/core/signing.t` -> test above.
- [ ] `t/core/write-guard.t` -> test above.
- [ ] `t/verb/companion.t` -> test above; the checks of `allowPath` go.
- [ ] `t/core/pre-commit.t` -> the refusal's text, where a test reads it.
- [ ] `t/core/adoption.t` -> the tasks' text, where a test reads it.
- [ ] `t/verb/status.t` -> test above.
- [ ] `lib/docs/core/config.md` -> guarded keys, `issue_auto_close`, test contract.
- [ ] `lib/docs/core/install.md` -> test contract.
- [ ] `lib/docs/core/system_install.md` -> what root may run, test contract.
- [ ] `lib/docs/core/signing.md` -> where the setting counts, test contract.
- [ ] `lib/docs/core/write-guard.md` -> test contract.
- [ ] `lib/docs/verbs/companion.md` -> no `allowPath`, test contract.
- [ ] `lib/docs/verbs/status.md` -> the line, test contract.
- [ ] `MANUAL.md` -> `aapp config`; the governance settings.
- [ ] `CHEATSHEET.md` -> `aapp config`.
- [ ] `ARCHITECTURE.md` -> the table and the writer.
- [ ] `.agents/CODEMAP.md` -> the new modules.
- [ ] `docs/concepts/02-blast-radius-engine.md` -> how a path is allowed.
- [ ] `docs/concepts/04-security-and-threat-model.md` -> which settings a project cannot loosen, and the limit in §1.
- [ ] `docs/guides/01-troubleshooting.md` -> `testCommand`.
- [ ] `docs/reference/02-cli-commands-and-verbs.md` -> `aapp config`.
- [ ] `docs/reference/03-configuration-matrix.md` -> each key's place.
- [ ] `docs/reference/08-output-json.md` -> the `config` documents.
- [ ] `docs/reference/15-configuration-hierarchy.md` -> the three places and the writer.
- [ ] `docs/reference/17-companion-development.md` -> companions and `allowPath`.
- [ ] `docs/reference/20-lifecycle-governance.md` -> where governance is set.
- [ ] `docs/recipes/getting-started/adopt-existing-repo.md` -> the settings to agree on.
- [ ] `docs/recipes/troubleshooting/blast-radius-recovery.md` -> how a path is allowed.
- [ ] `templates/seeds/AGENTS.md` -> how a path is allowed.
- [ ] `templates/skills/aapp-release/SKILL.md` -> where `testCommand` is set.

Shares files with P-256 and P-269: not in development at the same time.

### 🛑 Out of Bounds (Do Not Touch)
- [ ] `lib/AAPP/Git/Config.pm` -> git's own layer knows nothing of places.
- [ ] `lib/AAPP/HookDispatcher.pm` -> hooks and `main.conf` are P-265's.
- [ ] `lib/AAPP/Logger.pm` -> the log is P-263's.

### Amendments
- **R1** 2026-12-31 · P-268 · `lib/AAPP/Runner/Companion/Remove.pm` · calls unregister, which no longer takes the path — committed
- **DEV-1** 2026-12-31 · The settings git holds per worktree (aiAgent, aiVendor, aiModel) are refused by 'aapp config set', naming 'git config --worktree': a value in the shared git config would not be read.
- **DEV-2** 2026-12-31 · 'config set', 'add' and 'unset' run under sudo on a system install only; without one the message says to edit the system's main.conf as root, since aapp refuses sudo there.

---

## ❓ 5. Open Questions (Optional / Gate)
*Use this section ONLY for genuine, unresolved decisions requiring human input. Write `*(None — design is fully specified)*` only when a plan has no open questions at draft time.*
*Do NOT invent already-decided questions or answer questions yourself.*
*Once the developer answers a question, do NOT delete it — check it off and record the decision taken (`* [x] **Question N:** ... — **Decision:** <decision taken>`) so the decision trail stays in the plan.*
* [x] **Question 1 (Where the settings lie):** stay in the project's git config, or outside it? — **Decision:** those that decide approvals or run programs move outside; a home install keeps them in git config, a system install (which `aapp-loop` needs) does not.
* [x] **Question 2 (Who may write):** — **Decision:** the effective user decides, not `sudo`; the writer is a module admin scripts reuse; root may write everywhere and leaves the right permissions.

---

## 📦 6. Change Log & Refinement History
* **2026-12-31:** Commit Mode switched to microcommits (config) for 6ed296e0.
* **2026-12-31:** Plan activated into ⚡ In Development via start.
* **2026-12-31:** Plan locked and frozen into 🔷 Frozen via freeze.
*Tracks how the plan evolved across sessions.*
* **2026-12-31:** `planSession` guarded; the rules of `Hook` and `Signing` go into the table; the root commands, the rules file and the virtual machine named.
* **2026-12-29:** `allowLocalHooks` is a guarded key.
* **2026-12-29:** Review carried in: `allowPath` and `logFile` guarded, companions without `allowPath`, escapes in quoted values, the place `project`, the limit of git's own settings.
* **2026-12-29:** Designed: the settings table, guarded keys on a system install, the writer and `aapp config`.
* **2026-12-29:** Plan initialized from `pickup.md`.

