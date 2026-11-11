# plan [query] | plan <word> … (conflict-check, conflict-free, abort, restore, commit, rename, block, unblock, closes, join, leave, amend, queue, rebase; the moved verbs keep their own contracts)

## Ingress
- `<word>` (positional): a plan word; the words are reserved after `aapp plan`, and a plan named like one is named by its id. `draft`, `tdd`, `freeze`, `start`, `freeze-start`, `done`, `active` and `status` are words too; `aapp <short>` (and `aapp plan-status`) runs `aapp plan <word>` (P-119)
- `query` (positional, optional): any other first parameter, a plan the user is asking about
    effect when given: the switchboard adds the exact `plan status` and `plan active` commands for it
    constraints: none; the query is echoed into hints, not resolved
    ⚠️ Divergence: an unknown plan still produces hints; nothing tells the user it does not exist.
- `conflict-check <id> <id>…` (P-65): two or more plans, any status; a group plan ID expands to its members in `current/`
- `conflict-free` (P-65): every pending plan (🟣/📝/🔷, not a group plan or mini plan) against the ⚡ plans
- `conflict-free <id>` (P-65): every other plan in `current/` against plan `<id>`
- `conflict-free <group>` (P-65): the group's members in waves
- `json` (bare token, optional, with `conflict-check` / `conflict-free`): structured output on stdout, same exit codes
- `abort <id>` (P-69): abandon a plan in `.plans/current/`, any status (`P-47`, `47`, slug or filename)
    - `reason "<text>"`: one line (default `Abandoned`)
    - `keep-branch`: the plan branch, or a group's feature branch and member branches, is kept
    - `force`: uncommitted work in the plan's worktree is discarded
    - `force-cleanup`: sensitive ignored files in the plan's worktree are deleted with it
    - `confirm`: a group plan's abort proceeds without the terminal prompt
- `restore <id>` (P-145): bring an aborted plan back from `.plans/aborted/` (`P-47`, `47`, slug or filename)
    - `reason "<text>"`: one line (default `Restored from aborted archive`)
    - `group <group-id>` / `group none`: the group it rejoins, or none; without it, the plan's own `* **Group:**` when that group is active
- `commit <id> "<what changed>"` (P-119): commits a hand edit of the plan's text
- `rename <id> <new-slug>` (P-119): the plan file becomes `P<n>-<new-slug>.md` (slug normalised as `draft` does)
- `block <id> <num>` / `unblock <id> <num>` (P-119): the plan waits for active issue `#<num>`, or stops waiting for a closed one
- `closes add <id> <num>` / `closes remove <id> <num>` (P-119): the plan's `* **Also Closes:**` list
- `join <id> <group> [why "<text>"]` / `leave <id>` (P-119): a plan not started yet enters a group, or leaves its group; `why` is required into a group in development under `aapp.governance` `strict` (P-130)
- `amend` (P-130): amendments, one plans commit each. A request number is `73`, `R73` or `r73`; `approve` takes several, ranges (`73..78`) and `all` (every pending one)
    - `amend <plan-id> deviation "<why>" [file <path>]`: a departure from the plan's §2, logged with its date; a file is one of its Target Files. Any plan in development, from its own checkout
    - `amend <plan-id> request "<why>" file <path> [land now]`, `approve <n>… [land now]`, `refuse <n> "<reason>"`, `status [json]`: the file requests of a plan in no group, in its own `### Amendments`
    - `amend group <group-id> request "<why>" file <path> [for <owner-id>] [land now]`, `request "<why>" heading "<heading>"`, `approve <n>… [land now]`, `refuse <n> "<reason>"`, `decision <n> "<reason>"`, `status [json]`: a group's requests and decisions, in its `## 📋 Amendments Ledger`; a request comes from the checkout of a member, for itself
    - reads config: `aapp.amendmentApprovalRequired` (`true` by default; `false` approves a free file request when it is made), `aapp.governance` and `aapp.governanceHandler` (P-131's `verify_amendment` at `approve`, `decision`, and under `strict` at `deviation`)
- `queue <id> [top | normal | low | before <id> | remove]` (P-119): the plans queue `.plans/plans_road_map.md`, a person's decision; Normal by default
- `rebase <id>` (P-119): a plan in development onto its parent branch, in its worktree
- reads: the switchboard nothing; the audits each plan's Status and §4 Target Files, and a group's `* **Members:**`
- `abort` reads: the plan's header (`Worktree`, `Commits`, `Target Issue`, `Group`, `Blocked On`, a group's `Members` and `Feature Branch`), `ISSUES.md`, the worktree's `git status`
- `abort` reads config: `aapp.quarantineIgnored`; the lifecycle hook registry for `post-abort`

## Preconditions
- Inside a Git repository (asserted by the dispatcher)

## Failure modes
- switchboard: none, it is static guidance
- `conflict-check` with fewer than two plans after group expansion -> exit 1, `needs two or more plans`
- an `id` resolving to no plan in `current/` -> exit 1, `Plan '<id>' not found`
- `abort`, every refusal before any change (exit 1):
    - an unknown token, or `reason` without a text -> the usage line
    - a plan in `done/` or `aborted/` -> `Plan '<id>' not found`
    - a mini plan (`fix-<num>`) -> points to `aapp issue fix <num> abort`
    - run from inside the plan's own worktree -> names the main checkout
    - the plan's worktree has tracked or untracked changes, without `force` -> lists them
    - the plan's worktree holds sensitive ignored files, without `force-cleanup` or `aapp.quarantineIgnored true` -> lists them
    - a Target Issue found in neither `ISSUES.md` nor the issues archive
    - a group plan without `confirm` and without a terminal, or a prompt answered anything but `y` -> lists what it would remove, `Nothing changed`
- `abort`: the plans commit fails -> exit 1; the plan, ledgers and queue are restored; no worktree or branch is removed
- `restore`, every refusal before any change (exit 1):
    - an unknown token, or `reason` / `group` without a value -> the usage line
    - no plan in `aborted/` matches -> `not found in aborted/`
    - a plan in `current/` has its id or slug -> names it
    - a group plan -> its members were aborted with it; restore them one by one
    - `group <id>` names no active group, or the plan's own group is not active and no `group` is given -> names `group <id>` and `group none`
    - a file it writes (the plan, the aborted ledger, the issue ledgers, the group plan) has uncommitted changes -> lists them
- `restore`: the plans commit fails -> exit 1; the plan goes back to `aborted/` and the ledgers are restored
- the editing words (`commit`, `rename`, `block`, `unblock`, `closes`, `join`, `leave`), every refusal before any change (exit 1):
    - a missing argument -> the usage line
    - run outside the plan's owning checkout -> names it
    - a vetoing `pre-refine` handler
    - a commit subject longer than `aapp.subjectMaxLen`
- `commit`: no change to the plan -> `Nothing to commit`; a frozen or in-development plan changed outside task ticks and Change Log lines -> names the section
- `rename`: an empty slug after normalisation, a plan word, the same name, an existing file, or uncommitted edits to the plan
- `block` / `closes add`: `#<num>` is not an active issue; `closes add` of the plan's own Target Issue
- `unblock`: `#<num>` is still open, or the plan is not blocked on it
- `closes remove`: the plan does not list `#<num>`
- `join` / `leave`: the plan is a group plan (groups do not nest), or already started; `join` into a group in development under `strict` governance without a one-line `why`, or refused by the governance handler
- `amend`, every refusal before any change (exit 1):
    - an unknown word for its scope, an unknown token, a missing or multi-line why or reason -> the usage lines
    - the plan is not ⚡ In Development (`status` aside); `group` names a plan that is no group plan, or the plan scope names a group plan; a plan-scope `request`, `approve` or `refuse` on a member of a group -> names `aapp plan amend group <group-id>`
    - `deviation` with a file outside the plan's Target Files, or from another checkout than the plan's own
    - `request` from a checkout not bound to a member of the group (or, at plan scope, not the plan's own); naming no file or heading; a file already in the requester's Target Files; `for` naming a plan outside the group, or contradicting the one plan that declares the file, or missing when several do; a file a plan outside the group in development declares; `heading` with `for` or `land now`
    - `approve` / `refuse` of an unknown or non-pending request; `approve` while `aapp.amendmentApprovalRequired` is `false`; a file another plan or open request holds (named); two requests of one approval for the same file; `land now` for a heading request, or with no parent branch; the governance handler refusing
    - `decision` of a request not approved or naming no heading, by heading while approval is required, from a checkout not bound to a plan of the group, with the group plan unchanged; the design lock refusing a change outside the section named (the group plan keeps the edit)
    - `aapp.amendmentApprovalRequired` neither `true` nor `false` -> names the key
- `queue`: an unknown token, `before` without a plan, `remove` of a plan not queued, `before` a plan not queued or itself, a plan already at that level; the queue cannot be written or seeded
- `rebase`: the plan is not ⚡ In Development, has no plan worktree, or names no parent branch; a conflicting rebase or put-back stops with the commands to finish (exit 1)

## Effects (happy path)
- switchboard: stdout prints the planning switchboard: how to inspect plans (`plan status`), manage the buffer (`plan active`), plan concurrent work, abandon a plan, and draft via the `/plan` skill
- targets compare exactly, as the activation gate does; shared docs (`CHANGELOG.md`, `MANUAL.md`, … per P-48) never collide
- `conflict-check`: disjoint -> `✔ Plans <ids> are disjoint …` plus `ℹ️  [Shared Doc] <file>` for docs two plans share; else one `✘ Collision between <a> and <b>: <file>` per colliding file. JSON: `{"clean", "plans", "collisions": [{plan_a, plan_b, target}], "shared_docs"}`
- `conflict-free` / `conflict-free <id>`: two lists, conflict-free (or compatible) IDs, and conflicting ones as `<id>: <file> with <other>`. JSON: `{"conflict_free": [...], "conflicting": [{plan, collides_with, target}]}`
- `conflict-free <group>`: archived (✅) members are left out; ⚡ plans (members or not) are listed `In flight`; pending members are placed in their listed order, each into the first wave it fits: a wave is pairwise disjoint, and wave 1 is also disjoint from every ⚡ plan. A member held back names the file and the plan that pushed it: `Wave 2: P-y  (P-y held back: src/x.sh with P-x)`. JSON: `{"group", "in_flight", "waves": [{wave, plans, held_back?: [{plan, collides_with, target}]}]}`
- switchboard and audits: no file changes; no commit
- `abort`: one commit in the plans worktree, `plan(abort): archive <id> to aborted/`:
    - the plan moves to `aborted/` with `* **Status:** ❌ Aborted`, `* **Aborted:** <date> | **Reason:** <reason>` and a change log line
    - `aborted/000-aborted-ledger.md` (created when missing) gains `| Date Aborted | Plan ID | Plan File | Target Issue / Milestone | Reason | Commits |`
    - its Target Issue is **not closed**: the row goes back to 🟡 `Incubated`, its *Target Plan / Fix* cell `[P-<id>](aborted/<file>)`; other rows and road-map lines linking the plan are repointed to `aborted/`
    - a group member leaves its group's `* **Members:**`; its plans queue line is gone
- `abort`, after the commit: buffers naming the plan are cleared; the plan's worktree is removed (ignored files quarantined when configured) and its branch deleted with a warning naming its SHA (`keep-branch` keeps it). A failure here warns with the command to run; the abort stands
- `abort` of a plan without a worktree: its commits and `CHANGELOG.md` entry stay, nothing is reverted; the commits are listed. A blocked plan's hotfix issues stay open; `refs/aapp/stash/hotfix-<n>` is deleted for each, the stash stays in the list, and `aapp issue close <n>` no longer puts it back
- `abort` of a group plan: every member in `current/` is aborted with it (reason `Group <id> aborted: <reason>`) in one commit `plan(abort): archive group <id> to aborted/`; member worktrees and branches and the feature branch go; archived members stay in `done/` and are listed
- `abort` dispatches `post-abort` (`plan_id`, `plan_file`, `reason`, `worktree`, `branch`, `commits`) once per aborted plan
- `restore`: one commit in the plans worktree, `plan(restore): restore <id> from aborted/`:
    - the plan moves back to `current/` as `* **Status:** 🟣 Under Review`, its `* **Aborted:**` line removed, `Last Refined` today and a change log line `Plan restored: <reason>`
    - its row in `aborted/000-aborted-ledger.md` is removed
    - the group it rejoins lists it in `* **Members:**`; `group none` removes its `* **Group:**`
    - a Target Issue whose row links `aborted/<file>` links `[P-<id>](current/<file>)` again and is 🔵 `Planned`; road-map lines linking it are repointed
    - not queued: queueing stays a person's decision
- `restore` dispatches `post-restore` (`plan_id`, `plan_file`, `reason`, `group`) and logs `plan.restore` (`id`, `slug`, `restored_from`, `reason`, `group`)
- the editing words: one plans commit each, the plan file and the files the change touches; `pre-refine`, `on-refine` and `post-refine` are dispatched and a `refine.refine` event is logged (`target` `plan`, `id`, `subaction`, `file`):
    - `commit`: `plan(refine): <id> <what changed>`; a group plan's new `## Architecture & Codemap` sections get their base lines first
    - `rename`: `plan(refine): <id> renamed to <file>`; the `ISSUES.md` and road-map links to the plan and a buffer naming it follow
    - `block`: Status `🟥 BLOCKED`, `#<num>` joins `* **Blocked On:**` (the status it had kept there), `plan(refine): <id> blocked on #<num>`; already blocked on it -> exit 0, nothing changes
    - `unblock`: `#<num>` leaves `* **Blocked On:**`, the kept status comes back when it was the last and the block is not permanent, `plan(refine): <id> unblocked from #<num>`
    - `closes`: `#<num>` is added to or taken off `* **Also Closes:**`, the issue row untouched; `done` closes the listed issues with the plan's commit
    - `join` / `leave`: the plan's `* **Group:**` and the groups' `* **Members:**`, `plan(refine): <id> joins group <g>` / `leaves group <g>`; already there -> exit 0. Into a group in development under `strict` governance the group's ledger also gains `- **R<n>** <date> · <group> · — · new member <id> (<title>): <why> — applied` (so does `draft <slug> group <id> why "<text>"`)
- `amend` (P-130), under the ledger's lock (`amend/<plan>`), one plans commit `plan(amend): <id> <action>`, then `post-amend` (`scope`, `subaction`, `target_id`, `r_num`, `owner`, `why`, `file`, `commit`) and a `plan.amend` event with the same fields:
    - the line formats: a request `- **R<n>** <date> · <requester> · <target> · <why>[ · for <owner>][ · land now] — <state>` (target `` `<path>` ``, `§ <heading>` or `—`); a decision `- **D<k>** <date> · § <heading> · [R<n> · ]<reason>`; a deviation `- **DEV-<n>** <date> · [`<path>` · ]<why>`; numbers allocated under the lock
    - `deviation`: its line under the plan's `### Amendments` (made at the end of §4 when missing)
    - `request`: `pending` (or `approved (auto)` for a free file with approval not required); a file another plan or open request holds is recorded too, and is shown waiting for that holder (worked out when shown, not written); prints not to implement it yet
    - `approve`: `approved (<approver>)` (the agent identity, else `user.name`); a file is a one-time lease: the requester's write guard and pre-commit allow it until its one `aapp commit "<msg>" amendment <n>`, and it holds the file against every other plan until it is `closed`. With `land now` the line carries `· land now` and R<n>'s amendment mini plan opens in the same commit: `.workspace/amend-P<ledger>-R<n>` on `amend/P<ledger>-R<n>`, cut from the parent (the group's feature branch, or the plan's Base branch), R<n>'s file its only Target File; approving a request that asked for `land now` without it drops the mark and says so
    - `refuse`: `refused: <reason>`
    - `decision`: the group plan's edit, `- **D<k>** …` under `### Decisions` and R<n> `applied`, in one commit; the design lock accepts a change to the section named only (an Architecture & Codemap section, or §2 by its heading)
    - `status`: every request (with whom a pending file request waits for) and every decision; `json`: `{"id", "requests": [{date, requester, owner, path, heading, summary, state, n, land_now, waits_for}], "decisions": [{k, date, heading, r, reason}]}`
    - a freed file: when a `done`, an `abort` or a `land now` landing frees a file, the pending request for it with the lowest R number, in any open ledger, is named: `` `<path>` is free: R<n> (<id>) can be approved now: aapp plan amend … approve <n> ``
    - a request's states: `pending` → `approved (<approver>)` | `refused: <reason>`; an approved file → `committed` (`with done`) → `closed · landed \`<sha>\`` at the requester's `done`; `land now` → `closed · landed \`<sha>\`` at its landing; at the requester's `done` an approved one never used `closed · unused`, a pending one `closed · withdrawn`; at its `abort` every open one `closed · withdrawn`. A heading request ends `applied`
- `queue`: the plan's line `` - `<id>` <title> (queued <date>) `` under `### 🔺 Top`, `### Normal` or `### Low` of `## 📋 Queued` (moved when queued elsewhere; `before <id>` takes that plan's level and goes just above it), or taken off with `remove`; a missing queue is seeded from `templates/plans_road_map.md`; one plans commit `roadmap: queue <id>` (`… removed`). `done` and `abort` take their plan's line off
- `rebase`: the worktree's uncommitted work is set aside under `refs/aapp/stash/<id>`, the plan branch is rebased onto its `* **Base:**` branch, the work is put back by id; run again after a conflicting put-back was resolved, it finishes and drops the kept work (`AAPP::Rebase`, P-146)

## Exit
- 0, except `conflict-check` with a collision -> 1, a refusal of any word -> 1, and a failed commit -> 1

## Tests
Run: `aapp test verb plan`

- `tests/verbs/plan.sh::test_prints_switchboard` -> the switchboard names `plan status` and `plan active`, exit 0
- `tests/verbs/plan.sh::test_changes_nothing` -> the working trees and the plans worktree are byte-identical afterwards
- `tests/verbs/plan.sh::test_conflict_check_disjoint_plans_exit_zero` -> two disjoint plans: exit 0 (P-65)
- `tests/verbs/plan.sh::test_conflict_check_overlapping_plans_exit_one_and_names_target` -> an overlap: exit 1 naming the file and both plans (P-65)
- `tests/verbs/plan.sh::test_conflict_check_exempts_shared_docs` -> a shared doc alone: exit 0, noted (P-65)
- `tests/verbs/plan.sh::test_conflict_free_against_active_in_flight_plans` -> pending plans split by the ⚡ plan (P-65)
- `tests/verbs/plan.sh::test_conflict_free_with_reference_plan` -> compatible and incompatible against `<id>` (P-65)
- `tests/verbs/plan.sh::test_conflict_check_many_plans_and_group_expands` -> three plans pairwise; a group ID checks its members (P-65)
- `tests/verbs/plan.sh::test_conflict_free_group_orders_members_in_waves` -> two waves, the held-back member names the file and member (P-65)
- `tests/verbs/plan.sh::test_group_waves_respect_in_flight_plans` -> a member colliding with a ⚡ plan outside the group waits for wave 2 (P-65)
- `tests/verbs/plan.sh::test_group_waves_filters_done_and_inflight_members` -> archived members left out, ⚡ members in flight (P-65)
- `tests/verbs/plan.sh::test_conflict_subcommands_json_token_output` -> valid JSON, same exit codes (P-65)
- `tests/verbs/plan.abort.sh::test_abort_draft_moves_to_aborted_and_cleans_matrix` -> a draft lands in `aborted/` as `❌ Aborted` with its reason; no matrix row (P-69)
- `tests/verbs/plan.abort.sh::test_abort_writes_ledger_row` -> the ledger is created and gains the row, `|` escaped (P-69)
- `tests/verbs/plan.abort.sh::test_abort_frozen_plan` -> one `plan(abort)` commit, default reason (P-69)
- `tests/verbs/plan.abort.sh::test_abort_refuses_archived_plan` -> a plan outside `current/` is not found (P-69)
- `tests/verbs/plan.abort.sh::test_abort_refuses_mini_plan` -> `fix-<num>` points to `issue fix <num> abort` (P-69)
- `tests/verbs/plan.abort.sh::test_abort_single_checkout_keeps_commits` -> commits stay, are listed and reach the ledger (P-69)
- `tests/verbs/plan.abort.sh::test_abort_clears_buffers` -> no buffer names the plan (P-69)
- `tests/verbs/plan.abort.sh::test_abort_target_issue_incubated_with_aborted_link` -> the issue row is `Incubated` and links `aborted/` (P-69)
- `tests/verbs/plan.abort.sh::test_abort_relinks_other_issue_rows` -> other rows and road-map lines point at `aborted/` (P-69)
- `tests/verbs/plan.abort.sh::test_abort_blocked_plan_drops_stash_record` -> the hotfix issue stays; its stash record goes, the stash stays (P-69)
- `tests/verbs/plan.abort.sh::test_abort_dispatches_post_abort` -> the handler receives the payload (P-69)
- `tests/verbs/plan.abort.sh::test_abort_refuses_dirty_worktree_without_force` -> tracked or untracked changes refuse; `force` proceeds (P-69)
- `tests/verbs/plan.abort.sh::test_abort_removes_worktree_and_branch` -> worktree and branch gone, the SHA named (P-69)
- `tests/verbs/plan.abort.sh::test_abort_keep_branch_preserves_ref` -> `keep-branch` leaves the branch (P-69)
- `tests/verbs/plan.abort.sh::test_abort_refuses_sensitive_ignored_files` -> `.env` refuses; quarantined with `aapp.quarantineIgnored` (P-69)
- `tests/verbs/plan.abort.sh::test_abort_refuses_inside_plan_worktree` -> refused from the plan's own worktree (P-69)
- `tests/verbs/plan.abort.sh::test_abort_commit_failure_restores` -> a failed commit restores everything and removes nothing (P-69)
- `tests/verbs/plan.abort.sh::test_abort_group_member_unlinked` -> the group's `Members` drops the plan (P-69)
- `tests/verbs/plan.abort.sh::test_abort_group_member_with_commits` -> a member's branch goes; the feature branch is unchanged (P-69)
- `tests/verbs/plan.abort.sh::test_abort_group_needs_confirm` -> no terminal and no `confirm`: listed, nothing changed (P-69)
- `tests/verbs/plan.abort.sh::test_abort_group_aborts_open_members` -> group and open members in one commit, a ledger row each (P-69)
- `tests/verbs/plan.abort.sh::test_abort_group_lists_archived_members` -> archived members stay in `done/` and are named (P-69)
- `tests/verbs/plan.abort.sh::test_abort_group_removes_feature_branch` -> feature and member branches go, or stay with `keep-branch` (P-69)
- `t/verb/plan_restore.t::test_restore_returns_plan_to_incubator` -> an aborted plan is back in `current/` as Under Review with its reason logged, its ledger row gone, in one `plan(restore)` commit (P-145)
- `t/verb/plan_restore.t::test_restore_refusals` -> an id not in `aborted/`, a slug taken in `current/` again and an unknown token are refused with nothing committed (P-145)
- `t/verb/plan_restore.t::test_restore_relinks_issue` -> the Target Issue links the plan in `current/` again and is Planned (P-145)
- `t/verb/plan_restore.t::test_restore_group_membership` -> a member rejoins its active group; an aborted group plan, and a member of a group not active without `group`, are refused; `group none` restores it outside any group (P-145)
