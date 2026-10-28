# test_engine

## Tests
Run: `t/test-run test_engine`

- `t/core/test_engine.t::test_slice_reads_only_the_call` -> a call's `events` and `log_lines` hold only what the log gained during the call, decoded from its `[EVENT]` lines
- `t/core/test_engine.t::test_slice_counts_fork_events_once` -> a forked call returns its in-memory events without a log, and an event both logged and in memory once
- `t/core/test_engine.t::test_slice_reads_a_watched_repository` -> a log `enable_log` turned on in another repository is sliced for calls made from the test's directory
- `t/core/test_engine.t::test_bad_event_line_fails_closed` -> an `[EVENT]` line that is not valid JSON dies naming the log
- `t/core/test_engine.t::test_event_or_die_checks_data` -> `event_or_die` checks the last matching event's data as text, `qr//` or a list, returns it, and names the key, or the test line and the recorded events, when it fails
- `t/core/test_engine.t::test_no_event_or_die` -> `no_event_or_die` passes without the event and dies with its data when it was recorded
- `t/core/test_engine.t::test_log_match_or_die` -> `log_match_or_die` finds a line logged under a tag whose text matches, and lists the call's log lines when none does
- `t/core/test_engine.t::test_run_action_writes_snapshot` -> `run_action` returns the call's result and writes `state/<id>.json` with id, exit, output, events and log lines; code returning no call result dies
- `t/core/test_engine.t::test_action_replays_prerequisites_once` -> `action` runs an action's prerequisites first, in order, each once, and a second call reads the snapshot instead of running again
- `t/core/test_engine.t::test_action_refuses_bad_chains` -> `action` refuses a prerequisite of a later epoch, a cycle, an unknown action or prerequisite; `register_action` refuses a malformed or repeated id, an unknown epoch or key
- `t/core/test_engine.t::test_copy_fixture_rewrites_every_pointer` -> `copy_fixture` points every worktree record and linked worktree `.git` file of the copy at the copy, wherever the worktree lies
