---
title: Integration and Automated Rebase
description: Branch integration strategies, automated clean rebase mechanics, fail-closed conflict circuit breakers, and documentation governance.
category: reference
---

# Integration and Automated Rebase

When an active plan blueprint finishes implementation, `aapp done <id> [squash|ff|hook]` verifies worktree invariants, archives the plan into `.plans/done/`, and integrates the plan branch into the parent branch its `Base:` names (e.g. `develop`, a module branch, or a group's feature branch). A group lands with `aapp group done <gid>` (`aapp done <gid>` runs it): its feature branch is fast-forwarded into its parent once every member is archived.

Where a group's members start and land is the group's `* **Landing:**`, set with `aapp group landing <gid> ( feature | parent )` before freeze:
- `feature` (the template's default; a group without the field too): members start from the group's feature branch and land on it; the group's `done` gates the feature branch and fast-forwards its parent. Right for members that only work together.
- `parent`: no feature branch is cut; members start from the group's parent and land there one by one, each with its own `done`. The group's `done` commits its `ARCHITECTURE.md` sections and changelog entry on a temporary branch cut from the parent and fast-forwards the parent to it (the same preconditions: a dirty primary checkout is refused); `.agents/CODEMAP.md` sections follow, and the temporary branch and worktree go, after a refusal too. Right for independent plans under one architecture: their code reaches the parent at once, and only the group's docs wait for its `done`.

During parallel multi-plan execution, multiple plan branches branch from the same parent base. Because Plan P-65 (Disjointness Activation Gate) mathematically guarantees that concurrent active plans touch non-overlapping target files, code conflicts between independent plan branches are structurally impossible.

However, as plans land sequentially on the parent branch, subsequent plan branches diverge from the tip of the parent branch. This reference documents the integration strategies, automated clean rebase engine, fail-closed conflict circuit breaker, and documentation governance.

---

## 1. Integration Modes (`aapp.integrate`)

The integration mode determines how `aapp done` merges code from the plan's branch into its target parent branch. `aapp done <id>` follows the setting; a strategy word lands that way whatever the setting says:

| Mode | Word | Behavior |
| :--- | :--- | :--- |
| `manual` | — | Default. A person decides each landing: `done` asks on a terminal (squash, ff, hook, or none to archive only); without a terminal it refuses, naming the strategy words and `no-integrate`. |
| `squash` | `aapp done <id> squash` | Squashes plan commits into a single commit with structured `Plan-ID:` and `Plan-Parent:` trailers, fast-forwards parent, and cleans up worktree and branch. |
| `ff` | `aapp done <id> ff` | Fast-forwards the parent branch, preserving individual microcommits. Deletes branch and worktree upon success. |
| `hook` | `aapp done <id> hook` | Delegates merge execution to a registered `on-integrate` hook. |

A group's feature branch takes its parent by merge, never by rebase: `aapp group merge <gid>` merges the parent into it in `.workspace/P<n>`, and the group's `done` makes the same merge first. A conflict waits in `.workspace/P<n>`; once its files are resolved and staged, `aapp group merge <gid>` again commits the merge. A file staged with its conflict markers is refused, as in a rebase. The members in development then rebase onto the feature branch (`aapp plan rebase <id>`). `aapp plan rebase <gid>` is refused, naming `aapp group merge`.

After a landing, the cleanup removes the plan's worktree and its branch, from the main checkout whatever directory `done` ran in. A branch with commits the parent lacks is kept, and the warning says how many, with `git log --oneline <parent>..<branch>` to see them and `git branch -D <branch>` to drop them; a check git could not make says so, with git's message.

`aapp done <id> no-integrate` archives only and keeps the branch and worktree; `aapp done <id>` on the archived plan lands it later. A plan in no group whose parent branch is gone lands with `target <branch>` (its branch must contain `<branch>`); a group lands in its parent and a member on its group's landing branch (its feature branch, or its parent under `parent`), and `target` is refused for both.

### Recorded Commits & Amendments (`squash` vs. `ff`)
- **`squash`:** rewrites the plan's `* **Commits:**` header field to the single squash commit SHA alone.
- **`ff`:** keeps the existing recorded commit hashes on `* **Commits:**`.
- **Amendment commits:** in either mode, amendment commits are located by their `Amendment: R<n>` trailer, and the group's Amendments Ledger records `closed · landed <sha>`.

---

## 2. Automated Clean Rebase Engine (`aapp.autoRebase`)

When integrating via fast-forward (`integrate ff`) or squash (`integrate squash`), the plan branch must contain the target parent branch (`git merge-base --is-ancestor <parent> <plan-branch>`).

If the parent branch moved forward while the plan was in development, the branches diverge:

### Configuration (`aapp.autoRebase`)
- **Key**: `aapp.autoRebase` (`true` | `false`)
- **Default**: `false` (Safe-by-default, requiring explicit opt-in).
- **Opt-in**: `git config aapp.autoRebase true`

### Execution Flow:
1. **Divergence Detection**: `done` checks, under the parent's integration lock, whether the plan branch holds the parent's tip.
2. **Opt-In Check**:
   - If `aapp.autoRebase` is `false` (default): Integration halts with a refusal that names the command to run:
     ```text
     [ ERROR  ] [ plan:done ] 'plan/P-B' does not contain 'develop'; rebase it first: aapp plan rebase P-B
     ```
   - If `aapp.autoRebase` is `true`: `done` rebases the branch itself, as `aapp plan rebase` does (`AAPP::Rebase`): the worktree's uncommitted work is set aside as a named stash pinned by `refs/aapp/stash/<id>` and put back by id after.
3. **Success Path (0 Conflicts)**:
   - The rebase reapplies the plan's commits on top of the parent branch.
   - The `post-rewrite` hook updates the plan's `* **Commits:**` header line with the new commit SHAs; `done` adds no commit of its own for it.
   - Integration proceeds directly to fast-forward without requiring manual intervention.
4. **Fail-Closed Circuit Breaker (Conflict Encountered)**:
   - A rebase that stops on a conflict is aborted at once, so the branch is at its tip again, and the conflicting commit and files are named.
   - The worktree is restored to its exact pre-integration state without leaving detached heads, unmerged files, or index conflicts.
   - Integration halts with a diagnostic refusal message:
     ```text
     [ ERROR  ] [ plan:done ] Automated rebase encountered merge conflicts; rebase it first: aapp plan rebase P-B
     ```
   - `aapp plan rebase P-B` makes the same rebase and keeps the conflict, to be resolved as below.

### Resolving a conflict
`aapp plan rebase <id>` leaves a conflict in the plan's worktree, with the uncommitted work still set aside. It names each file, the lines its conflicts start at, and the parent's newest commits on that file:
```text
The rebase of plan/P3-widget onto develop waits in .workspace/P3, at 4c1d2e3 feat: widget parser:
     lib/widget.pl (lines 12, 40)
        9ab8c7d fix: widget default (#12)
     lib/old.pl (no markers: deleted or binary)
        77fe001 refactor: drop old.pl
   Resolve these files there and 'git add' (or 'git rm') them; do not commit.
   Then run 'aapp plan rebase P-3' again, or 'aapp plan rebase P-3 abort' to undo the rebase.
```
1. Resolve the files in the worktree and stage them. A file counts as resolved once it is staged with no conflict marker left in it; do not commit.
2. Run `aapp plan rebase <id>` again. It goes on to the next commit, which may stop the same way. After the last one, the uncommitted work is put back and the plan's `* **Base:**` is updated. If the parent moved meanwhile, the branch is rebased onto its new tip too.
3. To undo the rebase instead, run `aapp plan rebase <id> abort`: the branch is at its old tip again and the uncommitted work is back.

Only files that conflicted are checked for markers, and their staged content counts: a file corrected on disk must be staged again. If such a file is meant to hold a line starting with `<<<<<<<`, go on with git's own `git rebase --continue` in the worktree (for a group's merge, `git commit`), then run the command again.

When putting the uncommitted work back conflicts, the markers stay and the work is kept; once they are resolved, `aapp plan rebase <id>` again finishes and drops the kept work.

`aapp issue close <num>` and a `land-now` amendment never leave a rebase waiting: a conflict is undone, and the refusal gives the git commands that rebase the fix in its worktree and the command to run again.

---

## 3. Documentation Governance (`aapp.docs`)

The AAPP protocol emphasizes strict documentation synchronization (`README.md`, `MANUAL.md`, `ARCHITECTURE.md`, `.agents/CODEMAP.md`). For mature projects, microservices, or brownfield adopters utilizing external documentation tools (VitePress, Docusaurus, MkDocs, AsciiDoc), rigid built-in documentation checks can create friction.

### Configuration (`aapp.docs`)
- **Key**: `aapp.docs` (`true` | `false`)
- **Default**: `true` (Documentation governance enabled).
- **Opt-Out**: `git config aapp.docs false`

### Governance Behavior:
- **Pre-Commit Hook**: When `aapp.docs=false`, the pre-commit reminder (`Documentation … was not updated`) is suppressed.
- **Adoption Checklist**: When `aapp.docs=false`, onboarding rules requiring manual template headings (`[PROJECT-RULES]`, `[PROJECT-MAP]`) do not trigger in `.plans/adoption.md`.

---

## 4. Ledger Merge Driver Boundary

Repository ledgers operate under strict merge safety boundaries:

| Document | Merge Driver | Reason |
| :--- | :--- | :--- |
| `CHANGELOG.md` | `merge=union` (under `## [Unreleased]`) | Purely append-only bullet additions. |
| `.plans/done/000-archive-ledger.md` | `merge=union` | Purely append-only archive records. |
| `.plans/done/000-issues-archive.md` | `merge=union` | Purely append-only resolved issue records. |
| `.plans/ISSUES.md` | 3-way semantic merge (**never** union) | **Stateful**: rows are edited in-place (status transitions) and physically removed upon resolution. Union merge causes ghost resurrection. |
| `MANUAL.md`, `README.md`, `ARCHITECTURE.md` | 3-way semantic merge (**never** union) | Prose documents with hierarchical sections. Union merge causes duplicate paragraphs. |

---

## 5. Parent-Branch Integration Lock & CAS Landing (P-107)

During parallel development across multiple worktrees, concurrent integrations into the same parent branch could previously encounter Time-of-Check to Time-of-Use (TOCTOU) race conditions if the parent branch advanced between preflight checks and landing. Plan P-107 eliminates this concurrency window through per-parent locking and Compare-and-Swap (CAS) landing:

### 5.1 Per-Parent Lock Scoping
- **Scoped by Target**: Integration locks are keyed specifically to the target parent branch (`integrate/<parent>`), resolving to `aapp_integrate_<parent>.lock` in the git common dir.
- **Concurrent Isolation**: Integrations targeting distinct parent branches (e.g. `module/auth` vs `develop`) proceed concurrently with zero contention.
- **Configurable Wait (`aapp.lockWait`)**: The wait is the kit's one lock wait, `git config aapp.lockWait <seconds>` (default `60` seconds), in growing steps.
- **Stale Takeover**: Locks carry PID metadata (`pid` and `info`). If the holding process exits or crashes, stale locks are automatically detected and taken over after a 5s grace window.

### 5.2 Headless Fast-Forward via Compare-and-Swap (CAS)
- **Zero Primary Worktree Switching**: Integration fast-forwards the parent ref headlessly via `git update-ref refs/heads/<parent> <new_sha> <old_sha>` (or `git merge --ff-only` within the specific worktree checking out the parent, if any). The primary repository root is never switched or dirtied.
- **CAS Mismatch Protection**: If an external process moves the parent ref during execution, `git update-ref` atomically rejects the update, preventing silent overwrites or divergent histories.

### 5.3 Option i Atomic Landing & Rollback
- **Landing Order**: The parent branch is fast-forwarded via CAS **before** committing the plan archival to `.plans/done/`.
- **Fail-Closed Rollback**: If the plan archive commit in `.plans` fails, the parent branch is automatically rolled back to its previous SHA (`<old_sha>`) while the parent lock remains held. Active plan buffers in `.workspace/` are preserved (resolving #124).
- **Issue Fix Protection**: `aapp issue close` acquires `integrate/<parent>` when landing fixes via `AAPP::MiniPlan`.
- **Pre-Commit Raw Commit Boundary**: `AAPP::Hooks::PreCommit` checks `AAPP::Paths::lock_held("integrate/<branch>")`. Direct raw commits to a parent branch currently undergoing active integration are rejected.
- **Standalone Re-Gate**: Retrying integration on an archived plan (`aapp done <id>`) re-executes the `pre-done` test gate whenever an automated rebase takes place.

**Settings on this page:** [Commits & Changelog](03-configuration-matrix.md#commits--changelog) · [Integration](03-configuration-matrix.md#integration)

---

## 🧭 Continuous Navigation
- 📖 [Technical Manual](../../MANUAL.md)
- 🍳 [Cookbook Catalog](../../COOKBOOK.md)
- 🏠 [Repository Overview](../../README.md)

