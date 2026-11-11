# freeze-start <id> [worktree <path> [branch <name>]]

## Ingress
- `id` (positional, required): the incubator plan to freeze and activate in one step
    accepted forms: `P-<N>`, bare `<N>`, the filename stem, or a slug prefix
    constraints: must resolve to exactly one plan in `.plans/current/`
- `worktree <path>`, `branch <name>` (bare tokens, optional, P-54): as for `start`; with `aapp.planWorktrees = on` (or `worktree`), freeze-start creates the plan's branch and worktree exactly as `start` does (see `aapp help start`)
- group plans and members (P-64): a group plan is frozen, then started as `start <group> [base <branch>]`; a member is refused unless its group is `⚡ In Development` and it gets a plan worktree, then starts from the feature branch
- reads: the plan file (§5 Open Questions, §4 Target Files), every other plan in `.plans/current/` (disjointness gate), the queued `🧱 Plan Blockers` and their Location paths (P-58), the active buffer
- reads config: `aapp.planState.*` (matrix re-derivation); the lifecycle hook registry for `pre-freeze`, `pre-start`, `on-start`, `post-freeze`, `post-start` (P-23)

## Preconditions
- Inside a Git repository whose `.plans/current/` exists
- Invoked from a code worktree (refuses when cwd is inside `.plans/`, `.agents/`, or `.githooks/`)
- The plan is in the incubator (`🟣 Under Review`, `📝 Refining`, or a custom status from `aapp.planState.*`)
- No other worktree holds this plan in its active buffer
- No other `⚡ In Development` plan declares an identical Target File, and no other plan's request holds it (`approved`, `committed` or `landed`, until `closed`; P-130); an owner's record of a landed amendment (`-> R<n> (by P-<id>)`) holds nothing
- No queued Plan Blocker (active, not `Planned`) names a Target File in its Location; shared docs excepted (P-48)

## Failure modes
- no `id` -> exit 1, stderr `You must specify a target plan for 'freeze-start'.`
- `id` resolves to no plan -> exit 1, stderr `Plan '<id>' not found`
- invoked from a planning worktree -> exit 1, stderr `Run freeze-start from a code worktree`
- plan bound in another worktree's active buffer -> exit 1, stderr naming holding worktree
- the plan is `🔷 Frozen`, `⚡ In Development`, `🟥 BLOCKED`, or carries an unrecognised status -> exit 1, stderr `[Freeze-Start Refusal] Plan is not in the incubator`; the plan and buffer are unchanged (#89)
- the plan file has uncommitted edits in `.plans` -> exit 1, stderr names `aapp refine`; the plan is unchanged (#107)
- an unchecked `* [ ]` item under `## ❓ 5. Open Questions` -> exit 1, stderr `[Freeze-Start Refusal]` lists each unresolved question; the plan is unchanged
- no path under `### 📂 Target Files` in §4 -> exit 1, stderr `[Freeze-Start Refusal] Plan declares no Target Files`; the plan is unchanged
- a Target File is shared with another `⚡ In Development` plan, or held by another plan's open request -> exit 1, stderr `[Activation Gate]`; the plan is unchanged
- a Target File is in a queued Plan Blocker's Location -> exit 1, stderr `[Activation Gate] <file> has a pending fix (#<n>)`; the plan is unchanged. A plan with a recorded `Base:` (started before, re-scoped) is not gated by this (P-58, #103)
- a `pre-freeze` or `pre-start` hook vetoes (exit != 0, except 2) -> exit 1; pre-mutation quality gates halt with zero disk modifications, zero buffer writes, and zero commits (P-23)
- in-transaction `on-start` action delegate fails -> exit 1, rolls back all mutations (worktree, branch, plan file, active buffer)
- plans-worktree commit refused by a hook -> exit non-zero via `plans_commit` (loud failure, no `|| true`)

## Effects (happy path)
- `pre-freeze` and `pre-start` gating hooks run before state mutations
- the plan's Status line reads `⚡ In Development`
- a `PROPOSED` marker, when present, reads `LOCKED`
- `* **Base:**` header line records current worktree's HEAD SHA and branch (or `(detached)`); with a plan worktree, the base commit and the **base branch** it came from (P-54), plus `* **Worktree:** <path> (<branch>)`
- `## 📦 6. Change Log` gains a dated line: `Plan frozen and activated into ⚡ In Development via freeze-start.`
- `.plans/state_matrix.md` is re-derived and lists the plan under In Development
- the active buffer holds the plan ID; a different previous value moves to `aapp_active_plan.prev`
- `on-start` action delegate runs inside the transaction
- one commit in the plans worktree, `plan(start): freeze and activate <id> into development`, via `plans_commit`
- `post-freeze` then `post-start` observers are dispatched after commit (P-23)
- a group member (P-101): the output adds `Guide        : member of group <id>: read the whole group plan (§1 Goal, §2 Shared Decisions, ## Architecture & Codemap) in .plans/current/<file> before coding.`

## Exit
- 0 only when every effect above landed

## Tests
Run: `aapp test verb freeze-start`

- `tests/verbs/freeze-start.sh::test_freezes_and_activates` -> status, buffer, matrix and one commit
- `tests/verbs/freeze-start.sh::test_refuses_unresolved_questions` -> an unchecked §5 item: exit 1, plan unchanged, buffer untouched
- `tests/verbs/freeze-start.sh::test_refuses_non_incubator_plan` -> a plan already `⚡ In Development`: exit 1, plan unchanged (#89)
- `tests/verbs/freeze-start.sh::test_records_base_sha_and_branch` -> freeze-start fills Base the same way
- `tests/verbs/freeze-start.sh::test_refuses_target_with_pending_fix` -> a Target File in a queued Plan Blocker: exit 1, plan unchanged (P-58)
- `tests/verbs/freeze-start.sh::test_worktree_freeze_start_creates_and_records` -> with `on`, the worktree and links are created, Worktree and Base (develop) recorded, the plan bound there (P-54)
- `tests/verbs/freeze-start.sh::test_refuses_uncommitted_plan_edits` -> uncommitted plan edits: exit 1, nothing committed (#107)
