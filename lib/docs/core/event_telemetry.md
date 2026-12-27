# event_telemetry

## Tests
Run: `aapp test event_telemetry`

- `t/core/event_telemetry.t::test_plan_lifecycle_events` -> `draft` (`post-refine`, kind `draft`, its arguments as given), `active` (set and clear), `tdd`, `plan abort`, `plan commit`, `freeze`, `start`, `commit` and `done` each dispatch their `post-*` envelope with the command and the event's payload
- `t/core/event_telemetry.t::test_status_switch_events` -> the last task ticked through `plan commit` dispatches `post-implemented`, a task unticked `post-reopened`; each envelope carries `command` `plan`, the event (`implemented`, `reopened`), `plan_id` and `trigger`
- `t/core/event_telemetry.t::test_refine_payload_shape` -> every `post-refine` (a draft, a group's draft, a `group add`, a `plan commit`) carries the same keys: `plan_id`, `kind`, `args`, `files`, `r_num`, `why` (`""` when no R-line was written) and `commit`
- `t/core/event_telemetry.t::test_issue_lifecycle_events` -> `issue log`, `queue` (with its level), unqueue, `fix`, `close` and `abort` each dispatch a `post-issue` envelope naming the event
- `t/core/event_telemetry.t::test_pause_resume_events` -> `pause` and `resume` dispatch `post-pause` and `post-resume`
- `t/core/event_telemetry.t::test_sync_event` -> `sync` dispatches `post-sync`
