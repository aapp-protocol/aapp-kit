# pause [shared] [<reason>…] | pause status | pause resume

## Ingress
- `pause [shared] [<reason>…]`: engage the emergency brake; the words after the options are the reason (default `developer paused project`); only this form reads a reason
- `shared` (bare token): also write and commit `.plans/PAUSED.md`, so the pause reaches the team
- `pause status` (word, no arguments): show whether the project is paused and, when it is, the pause
- `pause resume` (word, no arguments): lift the brake and put the work set aside back
- `status` and `resume` are words only as the first argument; any other first word starts the reason
- `pause help`: print the usage, change nothing
- reads: `git worktree list` (every worktree of the repository), each worktree's status and HEAD, the pause snapshot `<git-common-dir>/aapp_paused`, `.plans/PAUSED.md`

## Preconditions
- Inside a Git repository initialised by `aapp init`

## Failure modes
- `pause` while a merge, rebase, cherry-pick or revert is in progress in any worktree -> exit 1, the operation named; nothing set aside, no snapshot
- `pause` failing to set a worktree's work aside -> exit 1; the work already set aside is put back, no snapshot
- `pause status` or `pause resume` with an argument -> exit 1, the argument named; nothing changes
- `pause resume` with a snapshot that is not a JSON object -> exit 1; nothing put back, the project stays paused
- `pause resume` whose put-back conflicts in a worktree -> exit 1; the conflict markers stay in that worktree, the work set aside is kept, the project stays paused; `aapp pause resume` again finishes it

## Effects (happy path)
- `pause`: each worktree with uncommitted work (tracked or untracked) has it set aside; the snapshot records the reason, time, user, `shared`, each worktree's path, HEAD and staged/unstaged files, and each set-aside entry
- `pause` when already paused -> exit 0: one line with the time and reason of the pause, naming `aapp pause status`; nothing changes
- `pause status`: paused -> the reason, time and user, the set-aside entries and the worktrees (or the team-wide marker); active -> says the project is not paused; nothing changes
- while paused, the commit gate and the write guard refuse changes (`lib/docs/core/pre-commit.md`, `write-guard.md`); their messages name `aapp pause status` and `aapp pause resume`
- `pause resume`: names every worktree whose HEAD moved while paused (drift), puts each set-aside entry back and drops it, lists the files that were staged (they come back unstaged), checks planning health (a warning on violations), deletes the snapshot; with `.plans/PAUSED.md`, deletes and commits its removal
- `pause resume` when not paused -> exit 0, says the project is active; nothing changes
- `post-pause` and `post-resume` hooks (observers) after the change; events `pause.pause` (`stashes`, `quarantined_files`, `status` `paused`) and `resume.resume` (`restored_stashes`, `drift_detected`, `status` `resumed`)

## Exit
- 0 on success, when already paused (`pause`), for `pause status`, or when already active (`pause resume`); 1 on refusal

## Tests
Run: `t/test-run verb pause`

- `t/verb/pause.t::test_pause_sets_work_aside_in_every_worktree` -> tracked and untracked work in two worktrees is set aside; the snapshot holds the reason and both worktrees; `pause.pause` names the set-aside entries
- `t/verb/pause.t::test_resume_puts_work_back` -> `pause resume` restores the files, drops the entries, deletes the snapshot and lists the staged files; `resume.resume` counts them
- `t/verb/pause.t::test_pause_when_paused_reports` -> a second `pause` exits 0 with one line naming the first reason and `aapp pause status`, and changes nothing
- `t/verb/pause.t::test_resume_when_active` -> `pause resume` without a pause exits 0 and changes nothing
- `t/verb/pause.t::test_status_reports` -> `pause status` exits 0: active says not paused; paused names the reason; nothing changes
- `t/verb/pause.t::test_words_take_no_arguments` -> `pause status <x>` and `pause resume <x>` exit 1 naming the argument; nothing changes
- `t/verb/pause.t::test_pause_refused_during_merge` -> a merge in progress: exit 1, no snapshot, the work stays in place
- `t/verb/pause.t::test_pause_shared_commits_marker` -> `shared` commits `.plans/PAUSED.md`; `pause resume` commits its removal
- `t/verb/pause.t::test_resume_names_drift` -> a commit made while paused is named as drift
- `t/verb/pause.t::test_resume_conflict_stays_paused` -> a conflicting put-back: exit 1, markers in the file, still paused; `aapp pause resume` after resolving finishes
- `t/verb/pause.t::test_resume_bad_snapshot_refused` -> a snapshot that is not JSON: exit 1, still paused
