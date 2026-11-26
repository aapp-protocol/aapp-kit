# integrate

## Tests
Run: `aapp test integrate`

- `t/core/integrate.t::test_manual_default_archives_without_integrating` -> with the seeded `manual` setting and no terminal, a plain `done` refuses, changing nothing; `done <id> no-integrate` archives the worktree plan, integrates nothing and names the strategy words for its landing
- `t/core/integrate.t::test_manual_refuses_without_a_strategy` -> under `manual` without a terminal, plain `done`, `done` on an archived plan and `target <branch>` without a strategy each refuse with the error naming `squash | ff | hook` and `no-integrate`, changing nothing; `done <id> ff` lands
- `t/core/integrate.t::test_manual_asks_in_a_terminal` -> under `manual` on a terminal `done` asks how to land; an answer that is no choice refuses, changing nothing, and `none` leaves an archived plan archived
- `t/core/integrate.t::test_done_retries_archived_plan` -> a plain `done` on an archived plan retries its landing with the setting's strategy
- `t/core/integrate.t::test_done_refuses_base_without_branch` -> a plan whose Base names no branch is refused, naming `target <branch>`, changing nothing
- `t/core/integrate.t::test_target_rescues_plan_with_gone_base` -> a plan in no group whose Base names a branch that is gone is refused, and lands with `target <branch>`
- `t/core/integrate.t::test_target_refused_for_group_and_member` -> `target <branch>` is refused for a group and for a member, saying why, changing nothing
- `t/core/integrate.t::test_squash_integrates_with_trailers_and_cleans_up` -> `squash` lands the plan as one commit with its trailers on the parent and removes the worktree and branch
- `t/core/integrate.t::test_integrates_into_module_parent_not_develop` -> a plan started from a module branch integrates into that branch, not the development branch
- `t/core/integrate.t::test_ff_keeps_microcommits_and_deletes_branch` -> `ff` fast-forwards the parent, keeping each commit, and deletes the plan branch
- `t/core/integrate.t::test_preflight_failure_archives_nothing` -> a failing pre-flight check archives nothing
- `t/core/integrate.t::test_hotfix_cap_vetoes_without_override` -> a plan past the hotfix cap is refused until `override-hotfix-cap`
- `t/core/integrate.t::test_ignored_files_refuse_cleanup_then_quarantine` -> an ignored file in the worktree integrates but keeps the worktree, naming `force-cleanup`; with `aapp.quarantineIgnored` a retry moves the file to quarantine and cleans up
- `t/core/integrate.t::test_no_integrate_token_archives_only` -> `no-integrate` archives and leaves the parent and the worktree
- `t/core/integrate.t::test_plan_without_worktree_never_integrated` -> a plan worked in the main checkout is archived without any integration
- `t/core/integrate.t::test_hook_strategy_refuses_without_handler_then_delegates` -> `aapp.integrate hook` without an on-integrate handler refuses before archiving; a handler gets the plan and target branches, and a failed handler is retried with a plain `done`
- `t/core/integrate.t::test_member_integrates_into_feature_branch` -> a group member's `done` integrates into the group's feature branch
- `t/core/integrate.t::test_group_done_refuses_open_member` -> a group's `done` with a member still open is refused, changing nothing
- `t/core/integrate.t::test_group_done_gates_merges_and_writes_docs` -> a group's `done` merges the moved parent in, runs the gate on the feature branch, commits the group's ARCHITECTURE.md and CODEMAP.md sections after it, merges into the parent, writes the umbrella changelog entry and cleans up last
- `t/core/integrate.t::test_group_done_keeps_version_line` -> a group's `done` passes without a protocol marker pair and archives the group with its `<!-- AAPP-PROTOCOL v<version> -->` line
- `t/core/integrate.t::test_group_done_conflict_refuses_unchanged` -> a section changed in the file meanwhile refuses the group's `done`, changing nothing
- `t/core/integrate.t::test_group_done_commits_nothing_before_every_check_passed` -> a gate veto or a refused docs commit leaves no commit and a clean worktree; the next run lands it
- `t/core/integrate.t::test_group_done_refuses_feature_branch_checked_out` -> the feature branch checked out in the main checkout refuses the group's `done`, naming it and the `git switch` there, changing nothing
- `t/core/integrate.t::test_group_done_releases_buffer_and_writes_utf8` -> a group's `done` releases the main checkout's buffer holding the group (`.prev` keeps it, a notice names it) and lands; the parent's non-ASCII ARCHITECTURE.md text stays byte-equal, no `Wide character` warning
- `t/core/integrate.t::test_group_done_checks_before_merge` -> `tdd_gate`, `commits_gate`, and governance refusals happen before releasing buffers, creating `.workspace/P<n>`, or merging the parent into the feature branch
- `t/core/integrate.t::test_group_done_veto_rolls_back_parent_merge` -> with parent commits ahead of the feature branch, a `pre-done` veto resets the feature branch to its pre-merge commit, removes a newly created worktree, restores `Worktree` and released buffers, and a subsequent run lands the group
- `t/core/integrate.t::test_parent_member_integrates_into_parent` -> a member of a `parent` group lands on the parent with no merge; the next member starts with it (P-206)
- `t/core/integrate.t::test_parent_group_done_writes_docs_on_parent` -> a `parent` group's `done`: the parent gains one ARCHITECTURE.md and changelog commit, CODEMAP.md lands in `.agents`, the group is archived; no feature-branch merge (P-206)
- `t/core/integrate.t::test_parent_group_done_leaves_no_worktree` -> no temporary worktree or branch remains, after a refusal and after success (P-206)
- `t/core/integrate.t::test_parent_group_done_refuses_open_member` -> an open member is refused, naming it; the parent unchanged, nothing committed (P-206)
- `t/core/integrate.t::test_parent_group_done_drift_commits_nothing` -> a drifted section is refused; the parent unchanged, the group not archived (P-206)
- `t/core/integrate.t::test_parent_group_done_dirty_primary_refused` -> the integration's preconditions apply: a dirty primary checkout is refused, the parent unchanged (P-206)
- `t/core/integrate.t::test_parent_group_done_returns_requests` -> P-205's return of requests runs before the archive, as for `feature`: a refused request moves to its plan's `### Amendments` (P-206)
- `t/core/integrate.t::test_auto_rebase_setting_refuses_or_rebases` -> a plan behind its parent is refused with `aapp.autoRebase false` and rebased and integrated with `true`
- `t/core/integrate.t::test_auto_rebase_conflict_aborts_cleanly` -> an automated rebase that conflicts aborts, leaving the worktree clean and the plan open
- `t/core/integrate.t::test_named_lock_acquire_and_release` -> `AAPP::Paths::lock_acquire` creates the named lock with its PID and `AAPP::Paths::lock_release` removes it
- `t/core/integrate.t::test_named_lock_reentrancy` -> the holder may acquire its lock again
- `t/core/integrate.t::test_named_lock_stale_pid_takeover` -> a lock held by a dead PID is taken over, with a notice
- `t/core/integrate.t::test_concurrent_integrations_different_parents_proceed` -> a lock on one parent does not hold up integration into another
- `t/core/integrate.t::test_precommit_rejects_raw_commit_on_locked_parent` -> a raw commit on a parent locked for integration is refused
- `t/core/integrate.t::test_parent_lock_contended_wait_and_integration` -> `done` waits for a held parent lock, saying so, and integrates once it is free
- `t/core/integrate.t::test_archive_failure_rolls_back_cas_and_preserves_active_buffer` -> a failed archive puts the parent back and keeps the plan current and bound
