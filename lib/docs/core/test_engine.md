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
- `t/core/test_engine.t::test_action_keeps_named_results_and_facts` -> an action returning several named call results and facts keeps each call's result and the facts in its snapshot, and a later call returns them, also to an action's code calling `action` under the lock it holds; a named result that is no call result, or facts that are no hash, die
- `t/core/test_engine.t::test_failed_action_stops_its_dependants` -> an action whose code dies writes a failure snapshot: a later call of it, or of an action depending on it, dies at once with `action <id> failed earlier: <error>`, and nothing runs again
- `t/core/test_engine.t::test_pooled_file_runs_its_tests_in_one_copy` -> the tests of a file listed in `%POOLS` run one after another in its one copy of the prepared repository, so a later test sees what an earlier one left; any other file's test starts from a fresh copy of its fixture
- `t/core/test_engine.t::test_state_dir_of_a_pooled_file_is_its_copy` -> the snapshots of a test of a file listed in `%POOLS` are in its copy of the prepared repository (`.state`), of any other file in the sandbox's `state`
- `t/core/test_engine.t::test_action_refuses_bad_chains` -> `action` refuses a prerequisite of a later epoch, a cycle, an unknown action or prerequisite; `register_action` refuses a malformed or repeated id, an unknown epoch or key
- `t/core/test_engine.t::test_settings_choose_the_workers` -> `aapp.testMode` `linear` runs one file at a time, `aapp.testWorkers` sets the workers of `parallel`, the `jobs` token wins for one run; unset, the CPU default; one worker, or another mode word, is refused naming the key
- `t/core/test_engine.t::test_core_keeps_its_own_worker` -> with core and other files waiting or running the core keeps one worker of its own, a file at a time, and the others share the rest; alone either uses every worker; one worker runs the core first
- `t/core/test_engine.t::test_selection_runs_the_core_too` -> selecting a file outside the core, by name or with `verb`, selects every core test too; a core file alone selects nothing else
- `t/core/test_engine.t::test_pools_checked_at_load` -> a `%POOLS` entry naming a test file that does not exist, an unknown pool or no pool stops the load with an `[ ERROR ]` naming it, and nothing runs
- `t/core/test_engine.t::test_pools_for_takes_the_union` -> the pools of several files are taken once each, in the seed's order; an unlisted file needs none
- `t/core/test_engine.t::test_prepared_copy_is_its_own` -> a copy of the prepared repository pushes to its own origin, and leaves the first one as it was
- `t/core/test_engine.t::test_build_prepared_once_for_the_selection` -> before the workers start the run builds one prepared repository in its sandbox with the selected files' pools only, and none when no selected file is listed
- `t/core/test_engine.t::test_call_config_is_for_that_call` -> a call's `config => {…}` (`lib_call`, `perl_call`, `verb_call`) sets those settings for that call only, through `AAPP::Config::override`: the next call and the repository's git config never see them
- `t/core/test_engine.t::test_verb_call_runs_bash_or_perl` -> `verb_call` runs a verb in `@BASH_VERBS` as `aapp <verb>` with its arguments and any other through `AAPP::Runner::<Verb>->run`, whose return value gives the exit; a verb that is neither dies naming it
- `t/core/test_engine.t::test_ported_events_wait_for_the_port` -> `ported_events` runs its checks for a verb off `@BASH_VERBS` and returns their value; for a listed verb it runs nothing, returns 1 and notes the verb once, and the test's TAP line is followed by `# events pending: <verb> is still bash`
- `t/core/test_engine.t::test_json_holds_ignores_colon_spacing` -> `json_holds` finds a `"key": value` fragment in pretty and compact JSON alike, with or without the space after the colon, and not a different value
- `t/core/test_engine.t::test_copy_fixture_rewrites_every_pointer` -> `copy_fixture` points every worktree record and linked worktree `.git` file of the copy at the copy, wherever the worktree lies
