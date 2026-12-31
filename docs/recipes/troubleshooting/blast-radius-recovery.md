---
title: "Blast Radius Refusal Recovery"
description: "How to diagnose and resolve file write refusals from Layer 1 write-guard and Layer 2 pre-commit hooks."
category: "troubleshooting"
difficulty: "beginner"
tags: [blast-radius, write-guard, pre-commit, refusal, troubleshooting]
---

# 🍳 Recipe: Blast Radius Refusal Recovery

## 🎯 Goal
Diagnose why an edit or commit was refused by AAPP's two-layer Blast Radius engine, break agent refusal loops safely, and expand target boundaries cleanly when necessary.

## 📋 Prerequisites
- A plan in development (`⚡ In Development`) or frozen (`🔷 Frozen`).
- A terminal or AI chat reporting `[Blast Radius]` or `[Design Lock]`.

## 🛠️ Step-by-Step Instructions

### 1. Identify the Refusal Layer
Check the error output in your terminal or AI IDE:

| Diagnostic Pattern | Layer | Root Cause |
| :--- | :--- | :--- |
| `[ ERROR  ] [ write-guard ] [Blast Radius] File '<path>' …` | **Layer 1 (PreToolUse)** | The AI tool attempted to edit a file not listed under `### 📂 Target Files`. |
| `[ ERROR  ] [ pre-commit ] [Blast Radius] File '<path>' is outside declared Target Files …` | **Layer 2 (pre-commit)** | Files staged for `git commit` are not declared in the active plan. |
| `[ ERROR  ] [ pre-commit ] [Design Lock] Cannot edit locked design sections of a frozen plan!` | **Design Lock** | Modifying Section 2 or Section 4 while status is `🔷 Frozen`. |
| `[ ERROR  ] [ write-guard ] [Blast Radius] Tampering with … is strictly prohibited.` | **Infrastructure Protection** | Attempting to edit `.githooks/*` or `.agents/skills/aapp-*`. |

### 2. Determine the Appropriate Action

#### Scenario A: The File Genuinely Belongs to the Implementation
If the file should be modified:
1. Stop the agent immediately.
2. In the plan file (`.plans/current/<plan>.md`), add the file under `### 📂 Target Files`:
   ```markdown
   ### 📂 Target Files (Modifications & Additions)
   - [ ] `src/utils/helpers.ts` -> Added string parsing utility
   ```
   *Note: Only the first backticked path on each line is considered.*
3. Re-run your edit tool or `git add` and retry.

#### Scenario B: The Plan is Frozen (Design Locked)
If you attempted to edit Section 2 (Technical Blueprint) or Section 4 (Blast Radius) while the plan was `🔷 Frozen`:
1. Revert changes to Section 2 and Section 4.
2. If the architecture truly needs changes, unfreeze the plan by changing its `* **Status:**` line to `📝 Refining` (leaving §2 and §4 untouched in that commit) and running:
   ```bash
   aapp plan commit <plan-id> "unfreeze to refining"
   ```
3. Update the design, then re-freeze with `aapp freeze <plan-id>`.

#### Scenario C: External Tool Scratchpad / Memory Write Refused
If an AI agent needs to write scratch files outside the repository (e.g. `~/.claude/`, `/tmp/`):
Allow the folder:
```bash
aapp config add allowPath "$HOME/.custom-scratch"
```
With a machine install the command prints the `sudo` line to run.

#### Scenario D: The Refused File Is a Link
The message names two paths: `'<link>' (a link to '<file>')`. The write would change `<file>`, so that is the file the plan must allow:
1. If `<file>` belongs to the change, add `<file>` itself under `### 📂 Target Files`, as in Scenario A. Listing the link has no effect.
2. If `<file>` lies outside the repository, allow its folder as in Scenario C.
3. If you meant to replace the link by a file of its own, remove the link first, then write the file.

## ⚠️ Critical Invariants & Gotchas
- **Do NOT Bypass with Shell Heredocs**: Never use bash scripts (`cat <<EOF > ...`), `sed -i`, or Python scripts to write files that write-guard refused. Layer 2 (`pre-commit`) will block the commit anyway, and intentional bypasses violate protocol integrity.
- **Section 2 Self-Protection**: Infrastructure files (`.githooks/*`, `.agents/skills/aapp-*`) cannot be added to `### 📂 Target Files`. They are protected to prevent autonomous self-modification.

## 🔗 Related References
- 📖 [Technical Manual: Blast Radius Enforcement](../../../MANUAL.md#layer-1-write-time-pretooluse-guard)
- 🍳 [Recipe: Worktree Collision Recovery](worktree-collision-recovery.md)
- 🍳 [Recipe: Solo Developer Workflow](../getting-started/solo-developer-workflow.md)

## 🧭 Continuous Navigation
- 🍳 [Cookbook Catalog](../../../COOKBOOK.md)
- 📖 [Technical Manual](../../../MANUAL.md)
- 🏠 [Repository Overview](../../../README.md)
