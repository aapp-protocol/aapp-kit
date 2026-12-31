---
title: Companion Development Reference
description: Working on several repositories at once with aapp companion, how an AAPP repository is hosted, the other topologies, how the write guard treats a companion, and what status shows.
---

# 🔗 Companion Development Reference

A project often spans several repositories: an engine with its adapter, an SDK with a demo app, a kit with a site. `aapp companion` registers the other repositories as companions of the one you work in, so an agent can read and change them while each repository keeps its own Blast Radius.

---

## 1. Commands

```bash
aapp companion add <name> <path>             # an AAPP repository: hosted here; any other: where it is
aapp companion add <name> <path> worktree    # a worktree of a repository without the kit
aapp companion add <name> <url>              # a clone of a remote repository
aapp companion list                          # every companion, its topology and branch
aapp companion status [ <name> ]             # branch, uncommitted files, ahead/behind, last fetch
aapp companion push <name>                   # push the companion to its upstream
aapp companion remove <name> [ force ]       # unregister it
```

`add` takes two more words: `track` ([section 4](#4-naming-the-link-in-the-project-rules)) and, for an AAPP repository, `parent <parent-name>` ([section 3](#3-an-aapp-repository-as-a-companion)). A bare `aapp companion` answers one line: its words and `see 'aapp help companion'`.

`<name>` is lowercase letters, digits, `-` and `_`, and unique. Each companion is recorded in `.git/config` (`aapp.companion.<name>.path` and `.mode`, [settings](03-configuration-matrix.md#companion)).

---

## 2. Topologies

| Companion | Command | Where it lives | `remove` |
| :--- | :--- | :--- | :--- |
| **AAPP repository** (mode `worktree`) | `add <name> <path>` | `.workspace/companion/<name>`, a worktree of `<path>` with the companion's own kit linked in | Removes the worktree; refused with uncommitted files or commits not landed unless `force` |
| **`checkout`** | `add <name> <path>` | The existing folder, in place (both repositories checked out side by side) | Unregisters it; the folder is never touched |
| **`worktree`** | `add <name> <path> worktree` | `.workspace/companion/<name>`, a worktree of `<path>` | Removes the worktree; refused with uncommitted files or unpushed commits unless `force` |
| **`clone`** | `add <name> <url>` | `.workspace/companion/<name>`, a fresh clone | Deletes the clone; refused with uncommitted files or unpushed commits unless `force` |

`add <path>` refuses a folder that is not a Git repository, and a name already in use (naming its path). A name whose folder is gone can be added again.

---

## 3. An AAPP Repository as a Companion

An AAPP repository has `.plans` and `.agents`. `add` hosts it inside your project and leaves its own checkout as it is:

```bash
aapp companion add lens ../lens              # hosted at .workspace/companion/lens
cd .workspace/companion/lens
aapp status                                  # the companion's own briefing
aapp freeze-start P-4                        # one of its plans, in a worktree of its own
```

- **Its kit is linked in.** The companion's `.plans`, `.agents`, `.githooks` and `.claude` are the ones of its primary checkout, so inside the folder its rules, plans and hooks apply, not yours.
- **Its branch is `companion/<parent-name>`,** cut from the companion's development branch. When the branch exists already, it is brought up to the development branch; one that has diverged is refused.
- **`<parent-name>`** is your project's folder name in lowercase. When another project already has that name there, `add` is refused; give yours a name of its own with `parent <parent-name>`.
- **Plans get their own worktree.** `aapp start` and `aapp freeze-start` in the hosted folder always make one, under the companion's primary checkout (`.workspace/P<n>` there), whatever `aapp.planWorktrees` says. `aapp done` lands the plan on the companion's development branch.
- **Both sides know the link.** The companion records your project in its own `.git/config` (`aapp.companionParent.<parent-name>.path`).
- **`remove`** refuses uncommitted files and commits the companion's development branch does not hold. With `force` the folder goes, and a branch with such commits is kept and named.

When a step of `add` fails, everything it made is taken back.

---

## 4. Naming the Link in the Project Rules

`.git/config` stays on your machine. With `track`, `add` also writes the link into `.agents/PROJECT.MD`, which your team shares:

```markdown
## Companions

* **Companion:** lens
```

An AAPP companion gets the matching line in its own file: `* **Companion Parent:** <parent-name>`. Only names are written, never a path. Each file is committed on its own; `add` and `remove` refuse while one of them has uncommitted edits. `remove` takes the lines out again.

A teammate whose clone lacks the companion sees it in `aapp status`, with the command that adds it.

---

## 5. The Write Guard and a Companion

When an agent writes to a file inside a companion:

- **The companion is an AAPP repository** (it has `.githooks/blast-radius-guard`): the decision is handed to the companion's own guard, which applies the plan active there. A write outside that plan's Target Files is refused as it would be in the companion itself. This covers the hosted folder, the companion's primary checkout and its plan worktrees.
- **The companion is not an AAPP repository:** with an install in your home the write is allowed. With a machine install it is allowed only when the folder is in the system's `aapp.allowPath`, since the project's own settings cannot open one: `aapp config add allowPath <folder>`.
- **Links are followed first:** a link in your repository that leads into a companion is decided by the companion, and a link in a companion that leads out of it is not covered by the companion's plan.

Commits stay separate: a commit in your repository stages only its own files, and the companion's commits go through the companion's own hooks.

---

## 6. Status and Push

- **`aapp status`** lists your companions with their branch, uncommitted files, commits ahead and behind, and plans in flight. In a companion it shows a `Parent:` line for each project that hosts it. It also names a companion that `PROJECT.MD` lists and this clone lacks, and one whose folder is gone. The same is in `aapp status json` ([08. JSON Output](08-output-json.md#status)).
- **`companion status [ <name> ]`** works offline: it reports the branch, the number of uncommitted files, commits ahead of and behind the upstream as last fetched, and when it was last fetched. A hosted AAPP companion is counted against its development branch. It never contacts a remote.
- **`push <name>`** runs `git -C <path> push` to the companion's upstream branch. It refuses a companion with uncommitted files or without an upstream, and never force-pushes or switches branches.

---

## 🧭 Continuous Navigation
- 📖 [Technical Manual](../../MANUAL.md)
- 🛡️ [Blast Radius Engine](../concepts/02-blast-radius-engine.md)
- ⚙️ [Configuration Reference](03-configuration-matrix.md#companion)
- 💻 [CLI Verb Reference](02-cli-commands-and-verbs.md)
