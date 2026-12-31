---
title: Platform Verification Status
description: Which operating systems and environments the kit is tested on, the risks known on the others, how to check it on your machine and how to report the result.
---

# 🧪 Platform Verification Status (Help Wanted)

The kit is Git and Perl (5.26 or later, core modules only), and a POSIX `sh` for the hooks. It is developed and tested on Linux; the hooks were also checked on the systems in [the list below](#the-hooks-on-other-systems). This page says what has been verified and what has not. **Untested does not mean broken, and it does not mean supported.** The risks below are *potential* problems read from the code, not confirmed defects. They are fixed when someone on that platform reports what actually happens, which usually also shows the cleanest fix.

---

## 1. Verification Matrix

| Environment | Status | What to watch for |
| :--- | :--- | :--- |
| **Linux** (Git, Perl 5.26+) | ✅ Verified: the full kit test suites (`./aapp test` in a clone) | — |
| **macOS** (BSD userland, system Perl) | ⚠️ Untested | A plan lock tells a reused PID by the process's start time, read with `ps -o lstart=` (no `/proc`): unverified. |
| **Windows** (Git Bash / MSYS2) | ⚠️ Untested | Plan worktrees (`aapp.planWorktrees`) link `.githooks`, `.agents`, `.plans` and `.claude` as symlinks and fail closed when a link cannot be made: without symlink support they will not start. The kit passes Git Bash paths (`/c/Users/…`) to Perl: Git for Windows' own Perl reads them; a native Perl first on `PATH` (Strawberry, ActiveState) does not, and the write guard then refuses every write ("Perl core missing"). Line-ending handling is unverified. **Unsupported for plan locks:** the lock broker keys a plan file on its inode, and where the file system gives none (Perl's `stat` returns inode 0) every lock is denied, so no verb that writes a plan file runs. |
| **WSL** | ⚠️ Untested | Expected to behave like Linux. Repositories on `/mnt/c` may lose symlink support. |
| **FreeBSD** | 🟡 Machine install and hooks verified on 15.2, without Bash ([below](#the-hooks-on-other-systems)); the test suites have not run there | Git, Perl 5.26+ and `sudo` must be installed; lock PID start-time checks (`ps -o lstart=`) are unverified. |
| **OpenBSD / NetBSD** | ⚠️ Untested | Git and Perl 5.26+ must be installed; lock PID start-time checks (`ps -o lstart=`) are unverified. |
| **Alpine / BusyBox** | ⚠️ Untested | Git and Perl 5.26+ must be installed (`apk add git perl`). |
| **Agents other than Claude Code and Antigravity** | ⚠️ Untested | Skills and the write guard are wired for Claude Code; other agents read `.agents/AGENTS.md` ([14. Agent Skills](14-agent-skills-and-slash-commands.md#3-how-skills-reach-each-agent)). Whether their file tools pass through the write guard depends on the agent. |

### The hooks on other systems
Checked by hand on virtual machines on 2026-12-31, with the machine install:

| System | `/bin/sh` | Perl |
| :--- | :--- | :--- |
| Debian 12 | dash | 5.36 |
| AlmaLinux 10.3 | Bash | 5.40 |
| AlmaLinux 9.9 | Bash | 5.32 |
| FreeBSD 15.2 (no Bash installed) | its own `sh` | 5.42 |

On each: `sudo ./aapp install` and `aapp init`; a commit inside the plan passes and one outside its Target Files is refused; the `commit-msg` hook refuses a subject that is too long; the write guard allows a target file and refuses another; the [example check](../concepts/02-blast-radius-engine.md#adding-your-projects-language-checks) refuses a broken script and passes a valid one; without the kit every commit is refused, with `SKIP_BLAST_RADIUS=1` too. Nothing else was checked there.

### The machine install (`sudo ./aapp install`) outside Linux
- **The user `aapp`:** created with `useradd` on Linux and WSL and with `pw` on FreeBSD. Elsewhere (macOS, OpenBSD, NetBSD, Alpine without `shadow`) create the user and a group `aapp` by hand first, without a login; without them the install stops or writes no log.
- **Homebrew on an Intel Mac** makes `/usr/local` writable by your user: the install refuses there.
- **`sudo` that does not search `/usr/local/bin`** (Fedora, RHEL and others leave it out of `secure_path`): use the full path, `sudo /usr/local/bin/aapp upgrade`, as every hint prints it.

### Tools that do not follow links
The hook engines and the kit's skills are links into the installed kit. An agent or IDE that does not follow a linked folder in `.agents/skills/` will not see the kit's skills; a container that mounts the project alone needs the kit installed inside it.

### Build tools that may not see `.workspace/`
Plan worktrees live in `.workspace/`, a top-level dot-folder. These tools are not covered by the adoption checks and may skip or include it unexpectedly:
- **Turborepo** finds workspace packages through the package manager's manifest rather than by walking folders.
- **pnpm** workspace globs are root-relative and skip top-level dot-folders by default.
- **TypeScript**: common `tsconfig.json` `include` patterns skip top-level dot-folders.

---

## 2. How to Verify on Your Machine

1. **Run the kit's own test suites** in the clone, with its own `./aapp`, before installing:
   ```bash
   git clone https://github.com/aapp-protocol/aapp-kit.git aapp-kit
   cd aapp-kit && ./aapp test
   ```
2. **Install, then try the lifecycle** in a scratch repository:
   ```bash
   ./aapp install
   mkdir /tmp/aapp-demo && cd /tmp/aapp-demo
   git init && git commit --allow-empty -m init
   aapp init
   aapp draft platform-check && aapp status
   ```
3. **Check the hooks run** with a commit in that repository: `git commit --allow-empty -m check` prints the pre-commit hook's line.

---

## 3. How to Report

Open a GitHub issue on the kit repository, whether it worked or failed. A "works on my machine" report is just as useful: it moves a row from ⚠️ to ✅. Please include:

```bash
aapp version
uname -a
git --version
perl -V:version
```

Add the failing command and its full output. If you can see a cleaner way to fix it, suggest it; for platform differences that is often the most valuable part of a report.

**Settings on this page:** [Plans & Worktrees](03-configuration-matrix.md#plans--worktrees)

---

## 🧭 Continuous Navigation
- 📖 [Technical Manual](../../MANUAL.md)
- 🤝 [Contributing](../../CONTRIBUTING.md)
- 🏠 [Repository Overview](../../README.md)
