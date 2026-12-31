---
title: Configuration Hierarchy Reference
description: The three places an aapp setting may stand in, which value counts, the settings a project cannot loosen on a machine install, and how aapp config writes them.
---

# 🗂️ Configuration Hierarchy Reference

Every setting is an `aapp.*` key; what each key does and accepts is [03. Configuration Reference](03-configuration-matrix.md). This page covers where a value stands, which value counts and how to write one.

---

## 1. Three Places

| Place | File (Linux, BSD) | macOS | Windows |
| :--- | :--- | :--- | :--- |
| `system` | `/etc/aapp/main.conf` | `/Library/Application Support/aapp/main.conf` | `%ProgramData%\aapp\main.conf` |
| `user` | `$XDG_CONFIG_HOME/aapp/main.conf` (`~/.config/aapp/main.conf`) | as Linux | `%APPDATA%\aapp\main.conf` |
| `project` | Git configuration (`.git/config`) | the same | the same |

`AAPP_SYS_CONF_DIR` and `AAPP_USER_CONF_DIR` point the kit at other folders (used by the kit's tests).

Which places a key may stand in depends on the key:

| Kind | With a machine install (`sudo ./aapp install`) | With an install in your home |
| :--- | :--- | :--- |
| **Guarded** | `system` only, else the default | `system`, `user`, `project` |
| **Either** | `system`, `user`, `project` | the same |
| **Project** | `project` only | the same |

- **Guarded** settings decide approvals, run programs, protect branches, open folders to the write guard, name the log or set limits:
  - approvals: `governance`, `governanceHandler`, `governanceTimeout`, `amendmentApprovalRequired`, `issueAutoClose`, `integrate`
  - programs: `testCommand`, `planSession`, `allowLocalHooks`
  - branches and signing: `protectStable`, `protectedBranches`, `devBranch`, `requireGpgSigning`
  - limits: `fixMaxFiles`, `fixMaxLines`, `maxEmergencyHotfixes`
  - the write guard and the log: `allowPath`, `logFile`
- **Either:** `aiAttribution`, `aiNotes`, `subjectMaxLen`, `commitLineMaxLen`, `bodyMaxLen`, `quarantineIgnored`.
- **Project:** every other key: counters (`planId`, `issueId`), companions, plan states and ways of working.

With a machine install a guarded value in `.git/config` or in your own `main.conf` does not count, since an agent running as you can write both. `aapp status` names such a value while it differs from the one in effect.

---

## 2. Reading and Writing Settings

```bash
aapp config get integrate                  # the value, where it comes from, and values that are not read
aapp config list                           # every setting that is set; 'list all' adds the defaults
aapp config set commitMode microcommits    # for this repository
aapp config set aiAttribution lax user all # in your main.conf, for all your repositories
aapp config add allowPath /srv/scratch     # one more value of a key that takes several
aapp config unset commitMode               # back to the default
```

- The key and the value are checked before anything is written.
- Without a place the value goes to Git configuration; a guarded one, with a machine install, to the system file.
- Only root writes the system file. Run as you, the command changes nothing and prints the line to run:
  `sudo /usr/local/bin/aapp config set integrate squash repo /srv/projects/shop`
- `repo <path>` names another repository by its main checkout; `all` stands for every repository, in a `main.conf` only.
- As root `repo <path>` or `all` must be given. Your `main.conf` and Git configuration are then written as the owner of the project's `.git` folder, so the files stay theirs; root runs no Git.
- **Without a machine install** `aapp` does not run under `sudo`: edit the system file as root.
- **A script** may call the module behind the command, `AAPP::ConfigWriter`: it asks nothing and starts no `sudo`.

`git config aapp.<key> <value>` still sets a project's value, without the checks. The keys `aapp.aiAgent`, `aapp.aiVendor` and `aapp.aiModel` are per worktree and set with `git config --worktree`, so each plan worktree can carry its own agent identity.

---

## 3. Which Value Counts

1. **The higher place wins:** system over user over project. The highest place that sets a key decides its value.
2. **One repository over all:** inside one `main.conf`, the section `[aapp "repo:<path>"]` wins over the plain `[aapp]`. `<path>` is the main checkout; its plan and fix worktrees match too. Sections for other repositories are skipped.
3. **Several values** (`aapp.allowPath`): the highest place that sets the key supplies the whole list; lower places cannot add to it.
4. **Git configuration** follows Git's own order: `.git/config` (and worktree config) over `~/.gitconfig` over `/etc/gitconfig`.
5. **`aapp.requireGpgSigning`:** `true` in any place turns it on, with a machine install too; no other place turns it off.
6. **`aapp.logFile`:** with an install in your home, Git configuration may name a file inside the Git directory only ([03](03-configuration-matrix.md#aapplogfile)).
7. **As root** the kit reads the system file alone, no user file and no Git configuration, and writes no log: no file a user can write names one that root opens.

A key set nowhere takes the default listed in 03.

---

## 4. The File `main.conf`

```ini
# ~/.config/aapp/main.conf

# Every repository
[aapp]
aiAttribution = strict
subjectMaxLen = 72

# One repository
[aapp "repo:/srv/projects/shop"]
quarantineIgnored = true
```

- `#` and `;` start a comment. A value that holds one, or begins or ends with a space, stands in double quotes; in quotes write `\"` for a quote and `\\` for a backslash.
- A project's key in a `main.conf`, or a line that cannot be read, stops the kit with the file and line:
  `[ ERROR  ] [ <command> ] /etc/aapp/main.conf: line 6: 'aapp.planId' is not allowed in upper-level configuration.`
- `aapp config` changes only the lines of the key it writes: comments, order and other sections stay. It refuses a file that cannot be read, one that is a link, and a system folder that others than root can write.

---

## 🧭 Continuous Navigation
- 📖 [Technical Manual](../../MANUAL.md)
- ⚙️ [Configuration Reference](03-configuration-matrix.md)
- 💻 [CLI Verb Reference](02-cli-commands-and-verbs.md)
- 🏠 [Repository Overview](../../README.md)
