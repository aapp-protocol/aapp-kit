# pause hold [ shared ] [ reason "<text>" ] | pause status | pause resume

## Ingress
- `pause hold [ shared ] [ reason "<text>" ]`: engage the emergency brake; `reason` is the one text (default `developer paused project`), given whole, so it may start with any word
- `shared` (bare token): also write and commit `.plans/PAUSED.md`, so the pause reaches the team
- `pause status` (no arguments): show whether the project is paused and, when it is, the pause
- `pause resume` (no arguments): lift the brake and put the work set aside back
- `aapp pause` alone answers `aapp pause <word>: <its words>; see 'aapp help pause'` and changes nothing
- `json` and `quiet` are read from the end; any other argument refuses the command before any write
- reads: `git worktree list` (every worktree of the repository), each worktree's status and HEAD, the pause snapshot `<git-common-dir>/aapp_paused`, `.plans/PAUSED.md`

## Preconditions
- Inside a Git repository initialised by `aapp init`

## Failure modes
- an argument the command's spec does not name (a bare text after `hold`, any argument after `status` or `resume`) -> exit 1, the argument named, ending `see 'aapp help pause'`; nothing changes
- `pause hold` while a merge, rebase, cherry-pick or revert is in progress in any worktree -> exit 1, the operation named; nothing set aside, no snapshot
- `pause hold` failing to set a worktree's work aside -> exit 1; the work already set aside is put back, no snapshot
- `pause resume` with a snapshot that is not a JSON object -> exit 1; nothing put back, the project stays paused
- `pause resume` whose put-back conflicts in a worktree -> exit 1; the conflict markers stay in that worktree, the work set aside is kept, the project stays paused; `aapp pause resume` again finishes it

## Effects (happy path)
- `pause hold`: each worktree with uncommitted work (tracked or untracked) has it set aside; the snapshot records the reason, time, user, `shared`, each worktree's path, HEAD and staged/unstaged files, and each set-aside entry. Result: `already_paused`, `reason`, `shared`, `paused_at`, `user`, `stashes` (each `worktree`, `branch`, `sha`, `tag`)
- `pause hold` when already paused -> exit 0: one line with the time and reason of the pause, naming `aapp pause status`; nothing changes; the result holds the pause found, `already_paused` true
- `pause status`: paused -> the reason, time and user, the set-aside entries and the worktrees (or the team-wide marker); active -> says the project is not paused; nothing changes. Result: `paused`, `shared`, `reason`, `paused_at`, `user`, `stashes`, `worktrees` (each `name`, `head`, `staged`, `unstaged`); an unreadable snapshot is a warning step, and the result a warning
- while paused, the commit gate and the write guard refuse changes (`lib/docs/core/pre-commit.md`, `write-guard.md`); their messages name `aapp pause status` and `aapp pause resume`
- `pause resume`: names every worktree whose HEAD moved while paused (drift, a warning step each), puts each set-aside entry back and drops it, lists the files that were staged (they come back unstaged), checks planning health (a warning step on violations; either warning makes the result a warning), deletes the snapshot; with `.plans/PAUSED.md`, deletes and commits its removal. Result: `resumed`, `drift` (each `worktree`, `expected`, `current`), `restored` (each `worktree`, `branch`, `sha`, `tag`), `staged` (each `worktree`, `files`), `health_violations`
- `pause resume` when not paused -> exit 0, says the project is active; nothing changes; `resumed` false
- `post-pause` and `post-resume` hooks (observers) after the change; events `pause.pause` (`stashes`, `quarantined_files`, `status` `paused`) and `resume.resume` (`restored_stashes`, `drift_detected`, `status` `resumed`)

## Exit
- 0 on success, when already paused (`pause hold`), for `pause status`, or when already active (`pause resume`); 1 on refusal

## Tests
Run: `aapp test verb pause`

- `t/verb/pause.t::test_hold_engages_brake` -> `pause hold shared reason "…" json` sets the work aside, writes the snapshot and `.plans/PAUSED.md`; the result names the reason, `shared` and the entry set aside
- `t/verb/pause.t::test_hold_reason_keyword` -> a reason starting with `resume` or `status` is given whole; a bare text after `hold` is refused, naming it and `aapp help pause`
- `t/verb/pause.t::test_bare_noun_advisory` -> `aapp pause` alone answers the advisory, which names `hold`, exits 0 and changes nothing
- `t/verb/pause.t::test_pause_sets_work_aside_in_every_worktree` -> tracked and untracked work in two worktrees is set aside; the snapshot holds the reason and both worktrees; `pause.pause` names the set-aside entries
- `t/verb/pause.t::test_resume_puts_work_back` -> `pause resume` restores the files, drops the entries, deletes the snapshot and lists the staged files; `resume.resume` counts them
- `t/verb/pause.t::test_pause_when_paused_reports` -> a second `pause hold` exits 0 with one line naming the first reason and `aapp pause status`, and changes nothing
- `t/verb/pause.t::test_resume_when_active` -> `pause resume` without a pause exits 0 and changes nothing
- `t/verb/pause.t::test_status_reports` -> `pause status` exits 0: active says not paused; paused names the reason; nothing changes
- `t/verb/pause.t::test_status_document` -> `pause status json`: one object; active `paused` false; paused `paused`, `shared`, `reason`, `stashes` and `worktrees`
- `t/verb/pause.t::test_words_take_no_arguments` -> `pause status <x>` and `pause resume <x>` exit 1 naming the argument and `aapp help pause`; nothing changes
- `t/verb/pause.t::test_pause_refused_during_merge` -> a merge in progress: exit 1, no snapshot, the work stays in place
- `t/verb/pause.t::test_pause_shared_commits_marker` -> `pause hold shared` commits `.plans/PAUSED.md`; `pause resume` commits its removal
- `t/verb/pause.t::test_resume_names_drift` -> a commit made while paused is named as drift
- `t/verb/pause.t::test_resume_conflict_stays_paused` -> a conflicting put-back: exit 1, markers in the file, still paused; `aapp pause resume` after resolving finishes
- `t/verb/pause.t::test_resume_bad_snapshot_refused` -> a snapshot that is not JSON: exit 1, still paused
