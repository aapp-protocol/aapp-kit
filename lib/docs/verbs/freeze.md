# freeze <id>

## Ingress
- `id` (positional, required): the plan to freeze
    accepted forms: `P-<N>`, bare `<N>`, the filename stem, or a slug prefix
    constraints: must resolve to exactly one plan in `.plans/current/`; a `#`-prefixed value (an issue ID) is refused by the resolver
- reads: the plan file (§5 Open Questions, §4 Target Files via `lib/aapp-lib.sh`), `.plans/current/`
- reads config: `aapp.planState.*` (custom statuses, via the matrix re-derivation); the lifecycle hook registry for `pre-freeze` and `post-freeze` (P-23)

## Preconditions
- Inside a Git repository whose `.plans/current/` exists
- The plan is in the incubator (`🟣 Under Review`, `📝 Refining`, or a custom status from `aapp.planState.*`)

## Failure modes
- no `id` -> exit 1, stderr `You must specify a target plan for 'freeze'.`
- `id` resolves to no plan -> exit 1, stderr `Plan '<id>' not found`
- the plan is `🔷 Frozen`, `⚡ In Development`, `🟥 BLOCKED`, or carries a status no registry entry matches -> exit 1, stderr `[Freeze Refusal] Plan is not in the incubator`; the plan is unchanged (#89)
- the plan file has uncommitted edits in `.plans` -> exit 1, stderr names `aapp refine`; the plan is unchanged (#107: freezing approves the design as last committed)
- an unchecked `* [ ]` item under `## ❓ 5. Open Questions` -> exit 1, stderr `[Freeze Refusal]` lists each unresolved question; the plan is unchanged
- no path under `### 📂 Target Files` in §4 -> exit 1, stderr `[Freeze Refusal] Plan declares no Target Files`; the plan is unchanged
- a group plan without `## Architecture & Codemap` -> exit 1, stderr names the section; the plan is unchanged (P-64; `No changes.` under a file is valid)
- a `pre-freeze` hook vetoes (non-zero exit except 2) -> exit 1; pre-mutation quality gate halts with zero disk modifications and zero commits in `.plans/` (P-23)
- plans-worktree commit refused by a hook -> exit non-zero via `plans_commit` (loud failure, no `|| true`)
- the plan's `* **Changelog:**` header line is missing, not `<Added|Changed|Fixed>: <text>`, or renders longer than `aapp.changelogMaxLen` -> exit 1, stderr names the field; nothing changes (P-48)

## Effects (happy path)
- the `pre-freeze` gating hook executes before any mutation (payload carries plan ID, plan file, and proposed Target Files)
- the plan's Status line reads `🔷 Frozen`
- a `*(Marked: **PROPOSED** …)*` marker, when present, reads `*(Marked: **LOCKED** — Greenlit for implementation)*`
- `## 📦 6. Change Log` gains a dated line: `Plan locked and frozen into 🔷 Frozen via freeze.`
- `.plans/state_matrix.md` is re-derived and lists the plan under Frozen
- one commit in the plans worktree, `plan(freeze): lock blast radius and greenlight <id>`, holds the plan and the matrix via `plans_commit`
- the `post-freeze` observer lifecycle event is dispatched after commit
- §2 and §4 of the plan are design-locked from this commit on (enforced by the pre-commit hook, not by this verb)

## Exit
- 0 only when every effect above landed

## Tests
Run: `aapp test verb freeze`

- `t/verb/plan/freeze.t::test_freezes_and_commits` -> status, changelog line, matrix and one commit
- `t/verb/plan/freeze.t::test_refuses_unresolved_questions` -> an unchecked §5 item: exit 1, plan unchanged
- `t/verb/plan/freeze.t::test_refuses_without_target_files` -> an empty Target Files section: exit 1, plan unchanged
- `t/verb/plan/freeze.t::test_refuses_unknown_plan` -> an unresolvable `id`: exit 1
- `t/verb/plan/freeze.t::test_refuses_non_incubator_plan` -> freezing a `🔷 Frozen` plan again: exit 1, plan unchanged (#89)
- `t/verb/plan/freeze.t::test_commit_failure_is_loud` -> a refusing `.plans` hook: freeze exits non-zero and says why (#81)
- `t/verb/plan/freeze.t::test_human_freeze_commits_in_lax` -> lax, no identity: the freeze commit lands (#81)
- `t/verb/plan/freeze.t::test_freeze_refuses_bad_changelog_declaration` -> missing, malformed or over-long `**Changelog:**` field refuses freeze
- `t/verb/plan/freeze.t::test_freeze_accepts_valid_changelog_declaration` -> a valid declaration freezes
- `t/verb/plan/freeze.t::test_refuses_plan_out_of_order` -> a plan out of the block order (a default section carrying another's number): exit 1 naming the section, plan unchanged (P-163)
- `t/verb/plan/freeze.t::test_refuses_uncommitted_plan_edits` -> uncommitted plan edits: exit 1, nothing committed (#107)
- `t/verb/plan/freeze.t::test_group_freeze_refuses_missing_architecture_section` -> a group plan without the section: exit 1; with `No changes.`: frozen (P-64)
