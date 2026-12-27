---
name: aapp-pause
description: Engage the project emergency brake, quarantine in-flight work per-worktree into stashes, inspect pause state, or resume normal velocity.
disable-model-invocation: false
argument-hint: "[hold [shared] [reason \"<text>\"] | status | resume]"
---

# AAPP Pause & Resume (Project Circuit Breaker)

Engage or disengage the Master Emergency Brake & Multi-Worktree State Preserver ("Hibernate & Wake"). Quarantines in-flight uncommitted code per-worktree into SHA-addressed Git stashes, prevents accidental cross-window or cross-project code modifications, and enables safe resumption with drift forensics.

## Commands & Usage

| Action | Command / Usage | Purpose |
| :--- | :--- | :--- |
| **Engage Brake (Repo-Wide)** | `/aapp-pause hold [ reason "<text>" ]` (or `aapp pause hold [ reason "<text>" ]`) | Quarantines uncommitted code per-worktree into SHA-addressed stashes (`aapp-pause-<timestamp>:<branch>`) and locks codebase modifications. |
| **Engage Brake (Team-Wide)** | `/aapp-pause hold shared [ reason "<text>" ]` (or `aapp pause hold shared [ reason "<text>" ]`) | Freezes repo and commits pause marker to `.plans/PAUSED.md` for team-wide synchronization across clones. |
| **Inspect Pause State** | `/aapp-pause status` (or `aapp pause status`) | Display whether the project is paused and, when it is, the reason, time, quarantined stashes and snapshot details, without modifying state. |
| **Disengage Brake (Resume)** | `/aapp-pause resume` (or `aapp pause resume`) | Detects commit drift, restores stashes by commit SHA, runs planning health checks, and clears pause buffer. |

`status` and `resume` take no arguments; only `aapp pause hold [ shared ] [ reason "<text>" ]` reads a reason. `aapp pause hold` while already paused prints one line (since when, why) and changes nothing.

## Invariants & Guarantees

1. **Dynamic Multi-Worktree Discovery**: Discovers all mounted worktrees via `git worktree list --porcelain` and quarantines changes across all of them atomically.
2. **In-Flight Operation Guard**: Pre-checks for active merges, rebases, or cherry-picks (`MERGE_HEAD`, `rebase-merge`, `CHERRY_PICK_HEAD`) and refuses to pause if a conflict is unresolved.
3. **Atomic Rollback**: Asserts valid 40-character commit SHAs for every stash created; rolls back all stashes if any worktree fails.
4. **Air-Gap Safety**: Stashing strictly uses `--include-untracked` and forbids `--all`, preserving `.gitignore` boundaries and protecting air-gapped stores (e.g. private notes in `.plans/pickup/`).
5. **No-Loss Conflict Guarantee & Buffer Survival**: On `resume`, if a stash apply encounters a conflict, the stash entry is permanently preserved in `git stash list` and the pause buffer remains active on disk until manually resolved.
6. **Permitted Cognitive Functions**: While paused, reading code, capturing ideas in `.plans/pickup*`, logging defects with `aapp issue log <sev> <type> [ file <path> [ file <path> ]... ] "<symptom>"` (it numbers the issue and writes its row in `ISSUES.md`; ideas are committed with `aapp pickup commit "<msg>"`), and drafting blueprints in `.plans/current/` remain 100% operational. Modifications to the codebase, the `.agents/` control plane, templates, and hooks are strictly blocked.

## Fail Closed
Run `aapp pause ...` directly. Never create `.plans/PAUSED.md`, run `git stash`, or edit pause buffers by hand. On any non-zero exit, **STOP** and report the diagnostic verbatim.

---
*Canonical Specification: Refer to `.agents/AGENTS.md` for full protocol governance.*
