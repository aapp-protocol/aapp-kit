---
title: Security, Threat Model & Trust Boundaries
description: Collaborative pair-programming trust model, defense-in-depth architecture, shell boundary containment, and structural gates in AAPP.
---

# 🔒 Security, Threat Model & Trust Boundaries

Understanding AAPP's threat model and security boundaries is essential for properly deploying AI coding agents in professional engineering environments.

---

## The Pair-Programming Trust Model

AAPP is designed for **collaborative pair programming** between human developers and frontier AI agents. 
- **The Core Assumption:** The AI agent is aligned and attempting to follow repository guidelines defined in `.agents/AGENTS.md`.
- **The Primary Failure Mode:** Frontier models do not fail out of malicious intent; they fail due to **cognitive drift, context window compaction, overeagerness, and hallucinated scope**. When an agent sees an opportunity to "fix" an adjacent module or add an unrequested helper, it drifts from the human's plan.
- **The Role of Constraints:** AAPP's constraints provide **tactile mechanical friction**. When an agent attempts an unauthorized write, the guard immediately refuses the tool call with deterministic error feedback, stopping silent scope creep and prompting the agent to negotiate with the developer.

---

## Defense-in-Depth Architecture

AAPP implements four concentric layers of governance:

| Layer | Surface | Enforcement Mechanism | Purpose |
| :--- | :--- | :--- | :--- |
| **Layer 0** | **Host / OS Boundary** | Docker, Dev Containers, gVisor, bubblewrap, file permissions | **Adversarial Containment.** Isolates credentials, prevents host escapes, restricts network access. *(Host/container responsibility)* |
| **Layer 1** | **Semantic / Prompt Gate** | `.agents/AGENTS.md`, system rules, Universal Skills | **Instruction Alignment.** Instructs the model on protocol rules, lane separation, and lifecycle gates before any code is generated. |
| **Layer 2** | **Tool Interception** | `.githooks/blast-radius-guard` (`PreToolUse`) | **Pre-Disk Interception.** Intercepts structured tool-writing calls (`Write`, `Edit`, `MultiEdit`) to block file modifications outside `### 📂 Target Files` before touching disk. |
| **Layer 3** | **Commit-Time Boundary** | `.githooks/aapp-pre-commit` | **Immutable Gate.** Authoritative git commit inspection that halts any commit staging undeclared files, locked blueprint sections, or dirty changelogs. |

> [!NOTE]
> **Adopter Responsibility (Layer 0 vs. AAPP Protocol Scope):**
> AAPP provides and automates **Layers 1 through 3** natively within the Git repository. 
> **Layer 0 (Host / OS Boundary)** is external infrastructure that the adopter or organization provisions according to their own threat model (e.g., using Docker, Dev Containers, or sandbox runners). AAPP assumes it is running within an execution environment the adopter has deemed appropriate for agent operation.
> The smallest Layer 0 step is file ownership. `sudo ./aapp install` takes it for the kit itself (below). It takes the hook registry with it ([below](#the-hook-registry)).

---

## The Kit's Files Out of Reach (Machine Install)

A project links to the installed kit's hook engines and skills in place of holding copies. Installed with `sudo ./aapp install`, those files belong to the user `aapp` and an agent running as you can read but not change them, with any tool or shell command. Installed in your home, the write guard refuses the edit tools there, but a shell command can still write them.

**What it does not stop:**
- **Moving a link.** The project's folders are yours: a shell command can replace a link or change `core.hooksPath`. `aapp status` prints a warning that names `aapp init`: it sets the links again, and leaves a `core.hooksPath` that names another folder alone, printing the line to add there.
- **`git commit --no-verify`** skips the checks, but not unseen: the commit is missing from [the commit record](../reference/12-git-plumbing.md#the-commit-record), so `aapp done` refuses the plan and `aapp status` names the commit until `aapp commit adopt` has checked it. The record is a file you can write: it catches a skipped check, not someone who edits the record.
- **Writing the log.** `/var/log/aapp/kit.log` is written with the rights of whoever runs `aapp`, so a member of the group `aapp` can write it by hand too ([rotation and `chattr +a`](../reference/09-event-telemetry.md#on-a-machine-install)).
- **A malicious or prompt-injected agent.** That needs a container or a user of its own for the agent, and a check it cannot reach, such as CI.

**When the kit is gone** (removed, or its links lead nowhere), the checkout is **inspection-only**: the hook wrappers, files of the project, refuse every commit with the install command. `SKIP_BLAST_RADIUS=1` does not lift this.

**What root does:** makes and checks folders, sets owners, renames, and writes the system's settings and hook registry. The kit is fetched and copied as you; root runs no Git, no project file and no fetched code, and only `install`, `upgrade`, `uninstall`, `version`, `help`, `hooks add`, `hooks remove`, `config set`, `config add` and `config unset` run under `sudo`. The first `sudo ./aapp install` runs the clone as root: look at what you cloned.

---

## The Hook Registry

The registry decides which programs the kit runs, so it lies outside the project, and each script is compared with its registered SHA-256 before every run ([04. Plugin & Hook Engine](../reference/04-plugin-and-hook-engine.md#2-the-two-hook-registries)).

- **With a machine install** it is in `/etc/aapp/hooks/` and belongs to the user `aapp`. An agent running as you can read it, not change it: a hook it adds or rewrites does not run until a person registers it with `sudo`.
- **With an install in your home** it is in `~/.config/aapp/hooks/`. The write guard refuses the edit tools there, but a shell command can still write it.
- **`sudo` without a password**, or one still remembered from a moment ago, gives an agent's shell the same right as you. Ask for the password every time (`Defaults timestamp_timeout=0`) where that matters.
- **A change that arrives from Git** runs nothing: `.agents/hooks/registry.tsv` only tells people what to register. Read the script before you run `aapp hooks add`.

---

## Settings a Project Cannot Loosen

Some settings decide approvals, run programs, protect branches, open folders to the write guard, name the log or set limits. An agent running as you can write the project's `.git/config`, so with a machine install these **guarded** settings count from `/etc/aapp/main.conf` only, which root writes ([the list](../reference/15-configuration-hierarchy.md#1-three-places)):

- A guarded value in `.git/config` or in your own `main.conf` does not count, and `aapp status` names it.
- `aapp config set` prints the `sudo` line for such a setting and never starts `sudo` itself.
- With an install in your home, the project's own values count.

**What it does not stop:** Git runs programs named in `.git/config` itself (`core.fsmonitor`, `core.hooksPath`). Guarded settings do not make a Git folder the agent can write safe for another user who runs Git there.

---

## Why Shell Access Dictates the Containment Boundary

AI agents require shell execution (`Bash`, `run_command`) to run compilers, linters, and test suites. Because shell commands execute with the developer's process privileges:
- A shell command can execute arbitrary binaries, redirect output (`cat << 'EOF' > ...`), or invoke `git commit --no-verify`.
- Tool-call interception (`PreToolUse`) cannot reliably parse arbitrary bash heredocs or dynamic scripting without becoming a full shell emulator.
- Therefore, **Layer 3 (`pre-commit`) serves as the strict, inescapable boundary for committed history**, while **Layer 0 (Host OS / Container)** remains the only valid boundary for true adversarial process containment.

Attempting to treat Git hooks as a sandboxing hypervisor for untrusted or malicious models is a category error. If you are executing untrusted agent models or running autonomous loops without human oversight, you **must** wrap the agent in a containerized sandbox.

---

## Private Material Stays Local

`.plans/pickup/` is the project's private store: transcripts, chat dumps, customer data, private notes, review RFCs and scratch files. Ideas are drawn from it, and a hook may read it to feed ideas in, but it is never published:
- It is ignored by Git (`aapp init` writes the rules).
- The pre-commit hook refuses any file staged under it but its `.gitignore` and `.gitkeep`, whether added with `git add -f`, after a `.gitignore` was changed, or by a tool. `SKIP_BLAST_RADIUS=1` does not lift this check. A staged deletion passes, so a file committed by mistake can be taken out.
- The pickup commands commit `pickup.md` only: what may be published goes there as an idea.
- Agents keep its contents out of every tracked file (plans, ledgers, commit messages) unless the person says otherwise.

`git commit --no-verify` skips every hook; keeping it out of reach is the deployment's work (Layer 0).

---

## Structural Gates vs. Brittle Client Flags

A critical architectural lesson in AAPP's design is the distinction between **structural verification gates** and **client-specific configuration flags**:
- Relying on client UI flags (such as `disable-model-invocation: true`) to prevent agent overreach often introduces cross-platform fragility (e.g., hiding slash commands in IDE autocompletion) without providing real security.
- True governance comes from **structural protocol gates**: requiring explicit plan arguments, checking task checkboxes, validating the Disjointness Activation Gate, verifying test suite execution, and enforcing pre-commit verification.

## 🧭 Continuous Navigation
- 📖 [Technical Manual](../../MANUAL.md)
- 🍳 [Cookbook Catalog](../../COOKBOOK.md)
- 🏠 [Repository Overview](../../README.md)
