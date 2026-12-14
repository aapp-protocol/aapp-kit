# group [ info ] <gid> [ verbose ] | group next <gid> | group check <gid> | group spec <gid> | group list [ all ] | group add <gid> <pid> ( top | last | before <id> | after <id> ) "<text>" | group order <gid> <pid> ( top | last | before <id> | after <id> ) | group remove <gid> <pid> | group landing <gid> ( feature | parent ) | group merge <gid> | group draft <slug> | group start <gid> [ base <branch> ] | group done <gid>

## Ingress
- `<gid>`: a group plan in `.plans/current/` (`P-204`, `204`, slug or file name); a group id given first runs `info`
- `info <gid> [ verbose ]`: the Member Execution Pipeline board, its header naming the landing mode and its branch, the members in `## 3. Members & Order` order; `verbose` adds each member's description
- `next <gid>`: the first member not started and not blocked
- `check <gid>`: the group's integrity: `* **Members:**` against §3, orphans, dangling leases, readiness for `done` (drift read on the landing branch), a `feature` group in development without its feature branch
- `spec <gid>`: the specification, everything above `<!-- AAPP-GROUP-SPEC:END -->`, then the ledger's decisions
- `list [ all ]`: the groups in `current/`, each with its landing mode; `all` adds `done/` and `release/*/plans/`
- `add <gid> <pid> <position> "<text>"`: an existing plan (never a slug) joins the group at a position (`top`, `last`, `before <id>`, `after <id>`); the text is its §3 description, one line, without ` — `
- `order <gid> <pid> <position>`: a member moves to a new position
- `remove <gid> <pid>`: a member not started leaves the group
- `landing <gid> ( feature | parent )`: where the group's members start and land, its `* **Landing:**` field: `feature` (the template's default) its feature branch, `parent` the group's parent, no feature branch cut; a group without the field reads `feature`
- `merge <gid>`: brings the parent into a `feature` group's feature branch, in `.workspace/P<n>` (made when missing, the kit linked into it); a conflict waits there; run again once the files are resolved and staged, it concludes the merge
- `draft <slug>`: a new group plan from the kit's group template
- `start <gid> [ base <branch> ]`: cuts the feature branch from the parent branch (the current branch, or `base`); no worktree; a `parent` group cuts no branch and records the parent only
- `done <gid>`: every member archived, the requests returned to their plans, the gate on the feature branch, the sections applied, the feature branch merged into the parent
- `json` and `quiet` are read from the end; any other argument refuses the command before any write

## Preconditions
- Inside a Git repository with the planning worktree mounted
- `add`, `order`, `remove`: the group not archived; `add` and `remove`: the plan not started
- `landing`: the group 🟣 Under Review or 📝 Refining (by name)
- `merge`: the group ⚡ In Development (by name), landing `feature`, its feature branch and parent found, the feature branch checked out nowhere but `.workspace/P<n>`, no uncommitted change there

## Failure modes
Every refusal comes before any change (exit 1):
- a bare `aapp group` answers `aapp group <word>: <its words>; see 'aapp help group'` (exit 0); an unknown word -> names the known ones and `aapp help group`
- an unknown argument, a missing `<gid>`, `<pid>` or position, a missing or empty text -> names the argument and `aapp help group`
- `<gid>` names no plan, or a plan that is no group plan -> `start` and `done` name `aapp plan start <pid>` / `aapp plan done <pid>`
- `landing`: no value, more than one, or another value -> names `feature` and `parent`; the group frozen or later -> names the way back (its Status to 📝 Refining, then `landing` again)
- `merge`: a group not in development, a `parent` group, the feature branch or parent missing, the feature branch checked out elsewhere (naming the `git switch` there), uncommitted changes in `.workspace/P<n>` -> nothing changed; a conflict -> the merge stays in `.workspace/P<n>`, the files named with the next steps; a run while files are still unmerged -> names them
- a vetoing `pre-group` handler (the words without events of their own)

## Effects (happy path)
- The words without events of their own (`info`, `next`, `check`, `spec`, `list`, `add`, `order`, `remove`, `landing`, `merge`) run between `pre-group` (a gate) and `post-group` (an observer), payload `{ command: "group", event: <word>, args }`, and a `group` log event (event: the word); `post-group` for `add` also carries `group`, `plan_id`, `position`, `r_num` (empty unless recorded) and `text`; for `landing`, `group` and `landing`; for `merge`, `group`, `parent` and `feature`
- `landing` writes the field under the plan's lock (inserted after `Feature Branch` when missing) and commits the group plan alone; the value already set changes nothing and says so
- `draft`, `start` and `done` keep their own events (`post-refine` kind `draft`; `pre-start`, `on-start`, `post-start`; `pre-done`, `post-done`)
- Output: steps print at level 1 as they run; `info`, `list` and `spec` return their board, rows and specification as the result's view, `check` its findings (`  [<kind>] <text>`), the renderer printing the view and then the final message; under `json`, the document. `check` with findings ends with `RETURN_WARN`, exit 0
- `merge` merges with no hooks and git's own message; the parent already there changes nothing and says so; a step names each member in development with its `aapp plan rebase <id>`; the message names the feature branch's new tip
- Commit subjects: `group(draft): scaffold P-<n> <slug>`, `group(start): <gid> on <branch>`, `group(done): archive <gid> to done/`, `group(add): <pid> to <gid>`, `group(remove): <pid> from <gid>`, `group(order): <pid> in <gid>`, `group(landing): <gid> <value>`

## Exit
- 0 on success (a warning included); 1 on a refusal

## Tests
Run: `aapp test verb group`

- `t/verb/group.t::test_bare_group_runs_info` -> `aapp group <gid>` prints the same board as `group info <gid>`; a bare `aapp group` answers the advisory
- `t/verb/group.t::test_info_board_order_and_tails` -> rows in §3 order; tails: worktree, archive folder and commit, blocking issue, `current/`; the progress and the next member
- `t/verb/group.t::test_info_status_by_name_not_glyph` -> a status is read by its name; another glyph, or none, changes nothing
- `t/verb/group.t::test_info_finds_done_and_released_members` -> members in `done/` and `release/*/plans/` are found and counted
- `t/verb/group.t::test_info_verbose_shows_descriptions` -> `verbose` adds each member's description
- `t/verb/group.t::test_next_names_first_unstarted` -> `group next` names the first unstarted, unblocked member
- `t/verb/group.t::test_next_none_left` -> `group next` says when none is left
- `t/verb/group.t::test_check_header_order_mismatch` -> `group check` reports `* **Members:**` and §3 out of step
- `t/verb/group.t::test_check_orphans` -> a plan naming the group but not in its roster, and a member not naming it back
- `t/verb/group.t::test_check_dangling_leases` -> an archived member's open file request is reported; an open member's is not
- `t/verb/group.t::test_check_pre_done_readiness` -> open members and drifted sections are reported
- `t/verb/group.t::test_info_shows_landing_branch` -> the board header names the landing mode and its branch: `feature/<slug>` or the parent; the JSON gives `landing` and `landing_branch`
- `t/verb/group.t::test_check_parent_group_has_no_branch_finding` -> `group check` reports a `feature` group in development without its feature branch, and no missing feature branch for a `parent` group
- `t/verb/group.t::test_list_shows_landing` -> `group list` shows each group's landing mode (`feature` for a group without the field); the JSON carries `landing`
- `t/verb/group.t::test_spec_suppresses_requests_and_change_log` -> `group spec` prints up to the delimiter and the D lines; no R line, no change log
- `t/verb/group.t::test_spec_json_envelope` -> `group spec json`: `goal`, `shared_decisions`, `members`, `architecture_and_codemap`, `decisions`
- `t/verb/group.t::test_spec_refuses_missing_delimiter` -> exit 1, the delimiter named
- `t/verb/group.t::test_list_current_groups` -> `group list` shows the groups in `current/`
- `t/verb/group.t::test_list_all_with_release_tags` -> `group list all` adds `done/` and `release/*/plans/`, released ones tagged
- `t/verb/group.t::test_add_refusals` -> missing arguments or text, nesting a group plan, a started plan, a plan that is no group: exit non-zero, nothing committed
- `t/verb/group.t::test_add_updates_header_and_order` -> the plan's `Group`, the group's `Members` and its §3 line in one commit; under `strict` into a group in development the ledger's `new member` line holds the text; a repeat is exit 0 with no commit
- `t/verb/group.t::test_strict_add_reports_r_num` -> a strict-mode add's `post-refine` (kind `group`) carries the R line it wrote (`r_num` `R<n>`) and its text
- `t/verb/group.t::test_add_pre_start_blocked_allowed` -> a blocked plan not yet started is added; a halted (`was ⚡`) plan is refused
- `t/verb/group.t::test_remove_refuses_started_and_removes_membership` -> refuses a started member; clears `Group`, the `Members` entry and the §3 line in one `group(remove):` commit; a plan not in the group: exit 0, no commit
- `t/verb/group.t::test_add_positions_keep_header_and_order_in_sync` -> `top`, `last`, `before <id>`, `after <id>` each write header and §3 in one `group(add):` commit of the plan and the group
- `t/verb/group.t::test_add_refuses_missing_or_dashed_text` -> no text, an empty text, or text with ` — `: refused before any write
- `t/verb/group.t::test_add_refuses_a_slug` -> only an existing plan id is added; a slug or an unknown id is refused
- `t/verb/group.t::test_add_payload` -> `post-group` for `add` carries `group`, `plan_id`, `position`, `r_num`, `text`
- `t/verb/group.t::test_order_moves_member` -> `group order` moves a member, renumbers §3 and syncs the header in one `group(order):` commit; a plan not in §3 is refused; a move that changes nothing is exit 0 with no commit
- `t/verb/group.t::test_landing_sets_parent_and_commits` -> on a group Under Review the field becomes `parent` in one commit `group(landing): P-<n> parent` holding the group plan alone
- `t/verb/group.t::test_landing_allowed_while_refining` -> a group 📝 Refining is accepted
- `t/verb/group.t::test_landing_refused_from_frozen` -> Frozen and In Development: exit 1, plan unchanged, the message names going back to Refining
- `t/verb/group.t::test_landing_refuses_non_group` -> a lone plan or a member: exit 1, nothing changes
- `t/verb/group.t::test_landing_refuses_unknown_value` -> an unknown, missing or second value: exit 1, both values named, nothing changes
- `t/verb/group.t::test_landing_inserts_missing_field` -> a group without the field gets it after `Feature Branch`
- `t/verb/group.t::test_landing_same_value_no_commit` -> the value already set: a notice, exit 0, no commit
- `t/verb/group.t::test_landing_fires_noun_events` -> a `pre-group` veto writes nothing; `post-group` and the log event carry `landing`, the group and the value
- `t/verb/group.t::test_group_draft_writes_refine_checklist` -> `group draft` writes the refine checklist into the group plan's scratch file
- `t/verb/group.t::test_draft_group_scaffolds_group_plan` -> `group draft`: next Plan ID, group heading, group fields, no placeholder, committed
- `t/verb/group.t::test_draft_writes_landing_feature` -> `group draft` writes `* **Landing:** feature` after `Feature Branch`
- `t/verb/group.t::test_draft_group_carries_its_ledger` -> the drafted group carries `## 📋 Amendments Ledger` (`### Scope Requests`, `### Decisions`) before §6; the commit holds the group plan alone
- `t/verb/group.t::test_template_delimiter_and_commands` -> `group draft` writes the delimiter right after `## Architecture & Codemap`; the comment names the `aapp group` commands; `group(draft):` subject
- `t/verb/group.t::test_draft_has_no_group_token` -> `aapp draft <slug> group [ <gid> ]` is refused, nothing drafted
- `t/verb/group.t::test_group_start_refuses_plain_plan` -> `aapp group start <pid>` for a plan that is not a group: exit 1, names `aapp plan start <pid>`
- `t/verb/group.t::test_group_done_refuses_plain_plan` -> `aapp group done <pid>` for a plan that is not a group: exit 1, names `aapp plan done <pid>`
- `t/verb/group.t::test_short_start_resolves_group` -> `aapp start <gid> [ base <branch> ]` runs `group start`: its branch and `group(start):` commit
- `t/verb/group.t::test_short_freeze_start_resolves_group` -> `aapp freeze-start <gid>` freezes the group, then runs `group start`
- `t/verb/group.t::test_short_done_resolves_group` -> `aapp done <gid>` runs `group done`: archived to `done/`, `group(done):` commit, the `done` event of kind group
- `t/verb/group.t::test_short_forms_run_in_process` -> `aapp start <gid>` and `aapp done <gid>` start no second `aapp` process: one `start` and one `done` event, from one process
- `t/verb/group.t::test_commit_subjects` -> `group(draft|start|done|add|remove|order):` subjects
- `t/verb/group.t::test_noun_events_and_log` -> a `pre-group` veto writes nothing; `post-group` and `log_event('group', <word>)` fire for words without lifecycle events
- `t/verb/group.t::test_group_start_cuts_feature_branch_from_parent` -> the feature branch at the development branch, or at `base <branch>`; Base names the parent; no worktree for the group, none bound in the main checkout (P-64, P-130)
- `t/verb/group.t::test_group_start_refuses_missing_branch` -> `base` naming no branch: exit 1, nothing created
- `t/verb/group.t::test_groups_do_not_nest` -> a group started from another group's feature branch, or a group plan joining a group: refused
- `t/verb/group.t::test_group_start_provisions_no_worktree` -> the group's start makes no worktree and no amendments member; the group plan carries `## 📋 Amendments Ledger`
- `t/verb/group.t::test_group_without_landing_starts_as_feature` -> a group without the Landing field cuts `feature/<slug>` at start (P-206)
- `t/verb/group.t::test_parent_group_start_cuts_no_branch` -> a `parent` group's start: Base records the parent; no `feature/<slug>` ref, `Feature Branch: none`, no worktree; `group(start): <gid> on <parent>` (P-206)
- `t/verb/group.t::test_parent_group_start_refuses_missing_parent` -> a missing parent branch is refused, as for `feature` (P-206)
- `t/verb/group.t::test_group_starts_beside_parent_group` -> with a `parent` group in development on a branch, another group starts from it (P-206)
- `t/verb/group.t::test_short_start_parent_group` -> `aapp start <gid>` on a `parent` group cuts no branch, as `group start` does (P-206)
- `t/verb/group.t::test_merge_clean_brings_parent` -> the feature branch holds the parent after `group merge`; `.workspace/P<n>` has the kit links; the members in development are named; a second run says nothing to merge
- `t/verb/group.t::test_merge_conflict_kept_then_finished` -> a conflict leaves the merge in `.workspace/P<n>` and names its files; a run with files still unmerged is refused naming them; after `git add`, a run commits the merge
- `t/verb/group.t::test_merge_refusals` -> not a group, not in development, a `parent` group, uncommitted changes in the worktree: refused, nothing changed
