---
title: Dual-Layer Blast Radius Enforcement Engine
description: Deterministic write-time and commit-time boundary enforcement, branch protection, and path containment in AAPP.
---

# 🛡️ Dual-Layer Blast Radius Enforcement Engine

AAPP provides deterministic safety by enforcing boundaries at two distinct moments in the development lifecycle:

```mermaid
sequenceDiagram
    autonumber
    actor Dev as Developer / AI Agent
    participant Guard as Layer 1: blast-radius-guard (PreToolUse)
    participant Disk as Working Tree (Disk)
    participant Hook as Layer 2: aapp-pre-commit (Git Hook)
    participant Git as Git Object Store

    Dev->>Guard: Attempt file edit via AI Tool
    alt File outside Target Files OR in Self-Protection Perimeter
        Guard-->>Dev: ❌ Edit Denied (exit code 2 / hookSpecificOutput.permissionDecision: deny)
    else File matches Target Files or no active plans
        Guard->>Disk: ✅ Allow write to disk
    end

    Dev->>Disk: Stage files (`git add .`)
    Dev->>Hook: Run `git commit`
    alt CHANGELOG.md missing on code touch
        Hook-->>Dev: ❌ Refuse commit: CHANGELOG.md required
    else Staged file not in Target Files of any active plan
        Hook-->>Dev: ❌ Refuse commit: Blast Radius Violation
    else Active plan marked BLOCKED
        Hook-->>Dev: ❌ Refuse commit: Active plan is BLOCKED
    else All validations pass
        Hook->>Git: ✅ Commit recorded
    end
```

---

## Layer 1: Write-Time PreToolUse Guard (`blast-radius-guard`)

Located at `.githooks/blast-radius-guard`, this executable intercepts AI tool calls before disk writes occur (e.g. Claude Code's `PreToolUse` hook across `Write`, `Edit`, `MultiEdit`, `NotebookEdit`).

### Evaluation Order & Engine Pipeline:
1. **Input Parsing & Canonicalization**: Collapses `.` and `..`, then follows every symbolic link to the real file the write lands in. Self-protection reads the path as written, the credentials list reads both, and every later step decides by the real file (see [Symbolic links](#symbolic-links)).
2. **Section 2 — Self-Protection Perimeter**: AI tools are strictly forbidden from modifying enforcement configuration and governance skills:
   - `.githooks/*`, `.git/hooks/*`, `.git/config`
   - `.claude/settings.json`, `.agents/claude/*`
   - `.agents/skills/aapp-*`, `.claude/skills/aapp-*`
   - `.cursor/rules/*`
3. **Section 2b — External Hard-Deny**: Inviolable credentials, shell startup files, and system binaries are blocked regardless of allowlist breadth:
   - Credentials & keys: `~/.ssh/*`, `~/.gnupg/*`, `~/.aws/*`, `~/.azure/*`, `~/.kube/*`, `~/.docker/config.json`, `~/.netrc`, `~/.npmrc`, `~/.pypirc`, `~/.git-credentials`
   - Git configs: `~/.gitconfig`, `~/.config/git/*`
   - Shell profiles & rc files: `~/.bashrc`, `~/.bash_profile`, `~/.zshrc`, `~/.zprofile`, `~/.profile`, `~/.config/fish/*`
   - Binaries & cron: `~/.local/bin/*`, `*/crontab`
4. **Section 2c — External Path Allowlist**: Authorizes agent scratchpads, memory stores, and caches outside the repository:
   - **Built-in multi-agent defaults**:
     - Claude Code: `$HOME/.claude/` (project memory, session state)
     - Google Antigravity: `$HOME/.gemini/` (artifacts, brain logs, scratchpads)
     - OpenAI Codex: `$HOME/.codex/`
     - Cursor: `$HOME/.cursor/`
     - XDG directories: `$XDG_CONFIG_HOME/`, `$XDG_DATA_HOME/`, `$HOME/.config/`, `$HOME/.local/share/`
     - Temporary scratchpads: `/tmp/`, `$TMPDIR/`, `/var/folders/`
   - **User-configurable allowlist** (`aapp.allowPath`):
     ```bash
     aapp config add allowPath "$HOME/.local/state/myagent/"
     ```
     With a machine install only the system's `main.conf` counts, and the command prints the `sudo` line to run.
   - **Trailing-slash normalization**: All allowlisted directories enforce strict trailing slashes to prevent prefix aliasing (`~/.claude/` never matches `~/.claude_fake/*`).
5. **Section 3 — Always-Allowed Repository Invariants**: Project architecture documents, package manifests, rules, and plans (`.plans/*`, `.agents/*`, `CHANGELOG.md`, `README.md`, `MANUAL.md`, `CHEATSHEET.md`, `COOKBOOK.md`, `docs/*`, etc.) are always permitted.
6. **Section 4 — Blast Radius Validation**: If an active, non-blocked plan exists in `.plans/current/*.md`, any write outside the plan's `### 📂 Target Files` (or listed in `### 🛑 Out of Bounds`) is blocked immediately with exit code 2 and a structured failure message.
7. **Tool-Scoped Boundary vs. Layer 2 Gate**: Layer 1 evaluates structured file-writing tools only (`Write`, `Edit`, `MultiEdit`, `NotebookEdit`). Because shell executions (`Bash`) carry command strings rather than structured paths, shell writes cannot be safely parsed; Layer 2 (`aapp-pre-commit`) serves as the strict, inescapable gate for all committed code.
8. **Fail-Open Resilience**: If no active plan exists, or on malformed input, normal repository files are permitted so developer workflows are never bricked.

### Symbolic links
A write through a link changes the file the link leads to, so the guard decides about that file:

- **A file of this repository:** it must be in the plan's Target Files itself. Listing the link grants nothing.
- **A file in a companion:** the companion's own guard decides.
- **A file outside the repository:** the allowlist decides.
- **A link that leads back to itself:** refused.

A refusal names both paths: `'<link>' (a link to '<file>')`.

### Target Files entries
An entry is one of three things:

| Entry | Covers |
| :--- | :--- |
| `src/a.sh` | That file |
| `src/lib/` | Everything below the folder |
| `src/*.sh` | What the pattern matches: `*` and `?` stay in one folder, `**` crosses folders, `[0-9]` is one character of a class and `[!0-9]` one that is not |

Two plans collide when one path could match an entry of each, whether the file exists yet or not. `src/*.sh` collides with `src/a.sh`, with `src/` and with `src/a*`, not with `src/*.py`. The second plan's `aapp start` is refused; `aapp plan conflict-check` tells you beforehand. Shared documents (`docs/`, `CHANGELOG.md`, `README.md`, …) never collide.

---

## Layer 2: Commit-Time Pre-Commit Engine (`aapp-pre-commit`)

Located at `.githooks/aapp-pre-commit` (invoked directly or via `.githooks/pre-commit`), this Git hook runs on every `git commit`.

### Key Responsibilities:
1. **Runtime Reachability & Inspection-Only Gate**: Verifies that the `aapp` binary is reachable via `$PATH` or `$HOME/.local/bin/aapp`. Clones on machines without `aapp` installed enter a commit-blocking **Inspection-Only mode**, protecting against un-guarded code and plan desynchronization. Only native `git commit --no-verify` bypasses pre-commit.
2. **Adaptive Branch Protection**: Prevents accidental direct commits to stable production branches (`main`, `master`, `production`) whenever active development branches exist.
3. **Changelog Enforcement**: Whenever any source code file is modified, `CHANGELOG.md` must be staged. Rules files (`.agents/*`) and planning files (`.plans/*`) are exempt.
4. **Blast Radius Verification**: Compares all staged files against the union of `### 📂 Target Files` across all active blueprints in `.plans/current/*.md`.
5. **Concurrent Plan Support**: If two developers or agents work on separate active plans (`plan-a.md` and `plan-b.md`), files declared in *either* plan are permitted.
6. **Blocked Plan Refusal**: If a plan's status is `🟥 BLOCKED`, commits targeting its files are rejected until the human unblocks the plan.
7. **Roadmap Hygiene**: Automatically prunes resolved issues (`✅` or `Resolved`) from `issues_road_map.md` (<5ms), keeping the work queue strictly focused on active items while permanent records remain in `ISSUES.md`.

---

## Hook Layout and Wiring

### Two tiers
`.githooks/` holds two kinds of hooks:
1. **Entry hooks** (`pre-commit`, `commit-msg`, `post-commit`, `post-rewrite`): what Git runs (`core.hooksPath = .githooks`). They find the kit's engines and run them first, then your own checks, which you add below the marked line in `.githooks/pre-commit`.
2. **Engines** (`aapp-pre-commit`, `aapp-commit-msg`, `aapp-post-commit`, `aapp-post-rewrite`, `blast-radius-guard`): the kit's checks, copied by `aapp init`; they load their logic from the installed kit, which `aapp upgrade` updates. Do not edit them; they are protected paths.

In the kit's own development clone, `aapp develop` adds a third engine, `aapp-pre-commit-develop`, which checks the syntax of the kit's staged Perl and shell files, and that every verb has a contract and every contract's tests exist ([CONTRIBUTING.md](../../CONTRIBUTING.md)).

### Adding your project's language checks
The kit's hook checks the protocol, never whether your files parse. Checks for your languages go in `.githooks/pre-commit`, below the line `# 2. Project-Specific Checks`; `aapp init` keeps what you write there. Copy this and keep only the lines your project needs:
```sh
# Runs a command on each staged file that matches a pattern; stops at the first failure.
staged() {
    spec=$1; shift
    git -c core.quotePath=off diff --cached --name-only --diff-filter=ACMR -- "$spec" |
        while IFS= read -r f; do "$@" "$f" </dev/null || exit 1; done
}
staged '*.sh'  sh -n || exit 1
staged '*.php' php -l  || exit 1
staged '*.py'  python3 -c 'import sys; compile(open(sys.argv[1], "rb").read(), sys.argv[1], "exec")' || exit 1
staged 'schema/*.json' python3 -m json.tool >/dev/null || exit 1
```
A failing check refuses the commit. The patterns match in every folder, paths with spaces and accented letters included; a file with a quote, a backslash or a control character in its name is refused. A check whose program is not installed fails too, so list only what every contributor has.

- **These checks run on plain `sh`**, as the hook does. Bash syntax there may print an error and still let the commit pass: put what needs Bash into a script of its own, with its own first line, and call that.
- **Scripts written in Bash** are checked with `bash -n`: on some systems `sh -n` refuses valid Bash.
- **Keep `</dev/null`:** a check that reads its input would otherwise take the names of the files still to be checked.

### Hooks in linked worktrees
The planning worktrees (`.plans/`, `.agents/`) and plan worktrees (`.workspace/<id>`) are linked worktrees of one repository, so one set of hooks serves them all:
- **One root for all:** an entry hook runs no git; it finds the engines next to itself. An entry hook installed as the repository's own `.git/hooks/<hook>` finds them in the primary checkout's `.githooks/`, two levels up; last, `./.githooks/`, since Git runs hooks at the top level of the checkout.
- **Links:** `aapp init` links `.plans/.githooks` and `.agents/.githooks` to `../.githooks`, so commits made inside those worktrees run the same hooks; plan worktrees link `.githooks`, `.agents`, `.plans` and `.claude` the same way. The links are listed in each worktree's `.gitignore` and never committed.

### Wiring the engine into your own hook
If your project keeps its own pre-commit hook (or a hook manager such as Husky or Lefthook), call the engine from it **as a subprocess**:
```bash
"./.githooks/aapp-pre-commit" || exit 1
```
Git runs hooks at the top level of the checkout, and the kit's worktrees link `.githooks` there. A wiring line `aapp init` adds to your own `.githooks/pre-commit` runs `"${0%/*}/aapp-pre-commit"`: the engine beside it.
- Not with `source`: the engine would share your shell, and its own `exit 0` would end your hook before your other checks run.
- Not with `exec`: the engine would replace your hook's process, and nothing after it would run.
- As a subprocess, exit `0` continues your hook, exit `1` stops the commit, and `SKIP_BLAST_RADIUS=1` reaches the engine.

Run the engine first, so a change outside the plan is refused before slower linters start. With several checks, keep one runner and one file per check:
```text
.githooks/
├── pre-commit           # runner: the engine first, then each check, each with `|| exit 1`
├── aapp-pre-commit      # the kit's engine
├── lint-perl.pl         # your checks
├── check-types.py
└── format.sh
```

The same call from a hook written in another language:
```perl
# Perl
my $root = `git rev-parse --show-toplevel`; chomp $root;
system("$root/.githooks/aapp-pre-commit") == 0 or exit 1;
```
```python
# Python
import subprocess, sys
root = subprocess.check_output(["git", "rev-parse", "--show-toplevel"], text=True).strip()
res = subprocess.run([f"{root}/.githooks/aapp-pre-commit"])
if res.returncode != 0:
    sys.exit(res.returncode)
```
```javascript
// Node.js
const { execSync } = require('child_process');
const root = execSync('git rev-parse --show-toplevel', { encoding: 'utf-8' }).trim();
try { execSync(`"${root}/.githooks/aapp-pre-commit"`, { stdio: 'inherit' }); } catch { process.exit(1); }
```
```ruby
# Ruby
root = `git rev-parse --show-toplevel`.strip
system("#{root}/.githooks/aapp-pre-commit") || exit(1)
```
These use `--show-toplevel`: the kit's worktrees link `.githooks` at their top level, so the path holds in each of them. Step by step for hook managers: [Husky](../recipes/integrations/husky-git-hooks.md), [Lefthook](../recipes/integrations/lefthook-git-hooks.md), [CI](../recipes/integrations/github-actions-ci.md).

---

## Adaptive Branch Protection & Repository Topologies

AAPP supports two primary development models, adapting automatically without requiring manual configuration:

### 1. Trunk-Based Development (Single Branch)
In single-branch repositories where developers or teams commit directly to `main` (or `master`):
- No separate development branch (`develop`, `dev`, `development`) exists.
- The pre-commit engine probes local branches (`refs/heads/*`) and remote tracking branches (`refs/remotes/*/*`).
- When no development branch is found, **the branch protection guard automatically fails open**, permitting all commits directly on `main`.

### 2. Dual-Branch Topology: Stable vs. Edge (Recommended)
In multi-branch repositories, AAPP enforces the **2-Rule Law**:
- **Branch Law**:
  - `main` is strictly **STABLE** (clean semantic release tags `vX.Y.Z`).
  - `develop` (or `dev`) is **EDGE** (active day-to-day engineering and feature development).
- **Release Law**:
  - Active engineering stays on `develop`.
  - Releases fast-forward cleanly into `main` before tagging:
    ```bash
    git checkout main
    git merge develop --ff-only
    git tag -a v1.2.0 -m "Release v1.2.0"
    ```

### Enforcement & Auto-Detection Algorithm
When committing on a protected branch (`main`, `master`, `production`), the pre-commit engine executes:
```sh
1. Is ALLOW_MAIN_COMMIT=1? -> Allow commit (emergency/release bypass).
2. Is aapp.protectStable configured to false? -> Allow commit (opt-out).
3. Is current branch in $PROTECTED_BRANCHES?
   -> Check if any branch in $DEV_BRANCHES exists:
      - git show-ref --verify --quiet "refs/heads/$DB" (local)
      - git show-ref --verify --quiet "refs/remotes/origin/$DB" (remote origin)
      - git show-ref --quiet -- "refs/remotes/*/$DB" (any remote)
   -> If dev branch exists: Block commit with instructions to switch branches.
   -> If no dev branch exists: Allow commit (trunk-based fallback).
```

### Settings
Branch protection is set with `aapp.protectStable`, `aapp.protectedBranches` and `aapp.devBranch`: values and defaults in [Branches, Remote & Sync](../reference/03-configuration-matrix.md#branches-remote--sync).

### Bypassing Branch Protection
- **Intentional Release or Hotfix Commit on `main`**:
  ```bash
  ALLOW_MAIN_COMMIT=1 git commit -m "hotfix: critical security patch"
  ```
- **Complete Blast Radius & Hook Bypass**:
  ```bash
  SKIP_BLAST_RADIUS=1 git commit -m "emergency bypass"
  ```

---

## Parsing Invariants & Prose Isolation

To prevent accidental scope widening, AAPP uses strict parsing invariants:

- **First-Backtick Rule**: Only the **first** backticked path on a list line in `### 📂 Target Files` is treated as a target path.
  ```markdown
  ### 📂 Target Files
  - [ ] `src/Auth/TokenManager.php` -> Refactor token rotation; see `src/Database/Connection.php` for reference.
  ```
  *Result*: Only `src/Auth/TokenManager.php` is in scope. `src/Database/Connection.php` is treated purely as prose.
- **Directory Prefix Matching**: If a target ends in `/` (e.g. `- [ ] `src/Billing/``), all files within that directory subtree are permitted.
- **Spaces in Filenames**: Correctly parses and matches filepaths containing spaces or special characters.

---

## Escape Hatches & Fail-Open Design

AAPP is designed to assist developers, not trap them.

- **Commit-Time Escape Hatch**:
  ```bash
  SKIP_BLAST_RADIUS=1 git commit -m "emergency: hotfix bypass"
  ```
  Setting `SKIP_BLAST_RADIUS=1` bypasses both CHANGELOG and Blast Radius validation.
- **No-Plan Grace Period**: If `.plans/current/` has no active markdown blueprints, the pre-commit hook allows all commits, ensuring bootstrapping and free-form human commits are never blocked.

**Settings on this page:** [Branches, Remote & Sync](../reference/03-configuration-matrix.md#branches-remote--sync)

## 🧭 Continuous Navigation
- 📖 [Technical Manual](../../MANUAL.md)
- 🍳 [Cookbook Catalog](../../COOKBOOK.md)
- 🏠 [Repository Overview](../../README.md)
