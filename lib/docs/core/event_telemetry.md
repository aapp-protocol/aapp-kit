# event_telemetry

- **The log's place** (`AAPP::Logger::log_file`): on a system install `kit.log` in `AAPP::Paths::sys_log_dir`
  (`/var/log/aapp`), or the file the system `main.conf` names; git config and the user's file do not count. On a
  home install `aapp.logFile`: a `main.conf` names any path, git config only one in the git folder (another is
  not used, with one warning).
- **An entry** is one line, for a message and an event alike: `<time, UTC> <repository> <user> <process> [ TAG ]
  …`. The first four fields hold no space; the repository is `AAPP::Paths::repository_name`. A line break in a
  message is written as `\n`; an event is its JSON behind the tag `[ EVENT  ]`.
- **Writing:** the file is opened for each entry, locked (`flock`) and written once; a link in its place is not
  opened. A log that cannot be written gives one warning on stderr, on a system install naming the group
  `aapp`; the command goes on.
- **A hook's event** (`hook dispatch`) names its `mode` (`gate`, `notify`, `local`). One that ran has `called` 1
  and its `exit`; one that did not has `called` 0 and a `skip_reason`: `sha_mismatch`, `missing`,
  `not_executable`, `local_disabled` (`aapp.allowLocalHooks`), `not_registered` (only the team's registry has
  it). An event without any hook is logged with `none_registered`.

## Tests
Run: `aapp test event_telemetry`

- `t/core/event_telemetry.t::test_plan_lifecycle_events` -> `draft` (`post-refine`, kind `draft`, its arguments as given), `active` (set and clear), `tdd`, `plan abort`, `plan commit`, `freeze`, `start`, `commit` and `done` each dispatch their `post-*` envelope with the command and the event's payload
- `t/core/event_telemetry.t::test_status_switch_events` -> the last task ticked through `plan commit` dispatches `post-implemented`, a task unticked `post-reopened`; each envelope carries `command` `plan`, the event (`implemented`, `reopened`), `plan_id` and `trigger`
- `t/core/event_telemetry.t::test_refine_payload_shape` -> every `post-refine` (a draft, a group's draft, a `group add`, a `plan commit`) carries the same keys: `plan_id`, `kind`, `args`, `files`, `r_num`, `why` (`""` when no R-line was written) and `commit`
- `t/core/event_telemetry.t::test_issue_lifecycle_events` -> `issue log`, `queue` (with its level), unqueue, `fix`, `close` and `abort` each dispatch a `post-issue` envelope naming the event
- `t/core/event_telemetry.t::test_pause_resume_events` -> `pause` and `resume` dispatch `post-pause` and `post-resume`
- `t/core/event_telemetry.t::test_log_place_by_install` -> on a home install git config names a file in the git folder only (outside it, absolute or by `..`: a warning, no log) and the user's `main.conf` any path; on a system install it is `kit.log`, or the system `main.conf`'s file, and a hook run writes no setting
- `t/core/event_telemetry.t::test_log_in_accented_folder` -> in a repository whose folder has other than ASCII letters the log is written, without a warning
- `t/core/event_telemetry.t::test_log_refuses_link` -> the file a link leads to is untouched; one warning, and the command goes on
- `t/core/event_telemetry.t::test_log_line_fields` -> a message and an event have the same first fields; a message of two lines is one entry; the event's JSON is unchanged
- `t/core/event_telemetry.t::test_log_two_writers` -> two processes writing long entries at once: all are there, each whole
- `t/core/event_telemetry.t::test_hook_event_mode_and_reason` -> a hook's event has its mode, `gate`, `notify` or `local`, and the exit code of a failed `local` hook; each reason of a hook that did not run is named, without an exit code
- `t/core/event_telemetry.t::test_sync_event` -> `sync` dispatches `post-sync`
