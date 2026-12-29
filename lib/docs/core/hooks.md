# hooks

## Tests
Run: `aapp test hooks`

- `t/core/hooks.t::test_group_noun_events_in_catalog` -> `pre-group` and `post-group` are lifecycle events, listed in the catalog (P-153)
- `t/core/hooks.t::test_post_amend_in_catalog` -> `post-amend` is a lifecycle event, listed in the catalog, and `aapp hooks hash` registers a handler for it
- `t/core/hooks.t::test_hook_hash_formats_registry_line` -> `compute_file_sha256` gives a 64-character hash, and `aapp hooks hash test_script.sh event pre-freeze timeout 25 mode gate` prints the five-column registry line with it
- `t/core/hooks.t::test_gate_hook_receives_envelope_and_environment` -> a gate hook exiting 0 lets the step proceed and receives the JSON envelope on stdin and the event in its environment
- `t/core/hooks.t::test_tampered_hook_aborts` -> a hook whose file no longer matches its registered hash aborts the step with an integrity violation
- `t/core/hooks.t::test_gate_hook_failure_halts` -> a gate hook exiting 1 halts the step and shows its stderr
- `t/core/hooks.t::test_notify_hook_failure_warns` -> a notify hook exiting 1 warns and the step proceeds
- `t/core/hooks.t::test_handler_output_prints_once_encoded` -> a handler's UTF-8 output prints on a UTF-8 STDOUT encoded once
- `t/core/hooks.t::test_handler_text_is_utf8_both_ways` -> non-ASCII text reaches a handler or plugin as UTF-8 on stdin and in its environment, its answer is read as UTF-8, and so is `AAPP_ACTOR`
- `t/core/hooks.t::test_exit_two_warns_in_gate_mode` -> a gate hook exiting 2 warns and the step proceeds
- `t/core/hooks.t::test_watchdog_timeout` -> a hook past its timeout halts the step in gate mode and warns in notify mode
- `t/core/hooks.t::test_malformed_registry_line_refused` -> a registry line with a sixth field is refused
- `t/core/hooks.t::test_local_config_hooks` -> hooks from local git config run in notify mode and cannot gate; `aapp.allowLocalHooks false` turns them off
- `t/core/hooks.t::test_hooks_inspector_audits_hashes` -> `aapp hooks list` lists registered hooks with their hash check
- `t/core/hooks.t::test_plugins_inspector_discovers_plugins` -> `aapp plugins list` finds extensionless and any-language action plugins
- `t/core/hooks.t::test_action_plugin_fallthrough` -> `aapp <plugin>` runs an action plugin with `AAPP_REPO_ROOT`, and one in another language runs
- `t/core/hooks.t::test_sample_plugins_never_run` -> a `run.sample` is never taken as an entry point, even executable, and `aapp` refuses to run a sample
- `t/core/hooks.t::test_inspectors_show_samples` -> `aapp hooks list` marks a registered sample INERT SAMPLE; `hooks list` and `plugins list` show the extension points and the samples available
- `t/core/hooks.t::test_plugin_registry_listing` -> `aapp plugins list` lists the kit's registry under Kit Plugins (planned rows RESERVED, early installs marked) and others under Your Plugins with a prefix warning; a missing `plugins.tsv` fails closed
- `t/core/hooks.t::test_event_envelope` -> `build_event_envelope` carries the remote without credentials (or `null`), a reserved `extra`, and the data as given (`{}` when empty)
- `t/core/hooks.t::test_pre_hooks_abort_with_no_change` -> a vetoing `pre-freeze`, `pre-start`, `pre-done` or `pre-sync` hook stops its verb before any change
- `t/core/hooks.t::test_pre_done_test_gate_sample` -> the sample test gate lets `done` archive on a passing command and refuses a failing one, a dirty tree, an unset command or a timeout
- `t/core/hooks.t::test_pre_done_test_gate_docs_only` -> with `DOCS_PATHS` set, the sample gate runs `DOCS_TEST_CMD` alone when every file the plan's commits change matches, and `TEST_CMD` (naming why) for a file outside them, `lib/docs/` against `docs/`, or no commits; `DOCS_PATHS` without `DOCS_TEST_CMD` refuses
- `t/core/hooks.t::test_pre_refine_gate_vetoes_the_refine` -> a vetoing `pre-refine` hook stops the refine
- `t/core/hooks.t::test_on_refine_failure_commits_nothing` -> a failing `on-refine` handler leaves nothing committed
- `t/core/hooks.t::test_post_refine_receives_kind_and_commit` -> `post-refine` receives the refine's kind, commit and notes
- `t/core/hooks.t::test_draft_runs_refine_hooks` -> `aapp draft` dispatches `pre-refine`, `on-refine` and `post-refine` with kind `draft` and its arguments as given; `post-refine` names the drafted file and the draft's commit
- `t/core/hooks.t::test_draft_on_refine_shapes_plan` -> an `on-refine` handler's edit of the new plan lands in the draft's commit
- `t/core/hooks.t::test_draft_pre_refine_refusal_writes_nothing` -> a vetoing `pre-refine` stops a draft: no plan file, no commit
- `t/core/hooks.t::test_event_logger_sample` -> the event logger registers by `hooks hash`; under `hooks test` it prints the line it would write and writes no file; on a real lifecycle event it writes one JSON line to the kit's log (`aapp.log`, set on the first run; a relative `aapp.logFile` taken from the common git dir), or to an absolute `aapp.logFile`
- `t/core/hooks.t::test_hook_run_logged` -> each handler run is one `hook dispatch` log line with its `exit`; a failed run adds `stderr`, its error output as one string cut to the last 500 characters; a run that passed has no `stderr`
- `t/core/hooks.t::test_log_file_set_on_first_run` -> the first handler run with `aapp.logFile` unset sets it to `aapp.log` with one notice; a dry run sets nothing; a key set to empty stays off
- `t/core/hooks.t::test_dry_run_only_from_hooks_test` -> a real lifecycle event carries neither `dry_run` in its payload nor `AAPP_DRY_RUN` in the handler's environment, even when the caller has it set
- `t/core/hooks.t::test_hooks_events_catalog` -> `aapp hooks events` prints the catalog: gates, delegates and observers, in the catalog's order
- `t/core/hooks.t::test_hook_payload_carries_locks` -> a hook called while its verb holds a plan lock gets a `locks` list in its payload: domain, identity, token, path, size, mtime and lender
- `t/core/hooks.t::test_envelope_not_in_verb_env` -> `AAPP_LOCK_LEASES` is set on the hook's process only, never in the verb's own environment
- `t/core/hooks.t::test_third_process_waits_during_hook` -> a process outside the hook cannot write the leased plan while the hook runs; the verb commits after it
- `t/core/hooks.t::test_hook_timeout_capped_while_lent` -> a configured hook timeout above `lock_max_age` minus the margin is lowered while leases are lent, with a notice
- `t/core/hooks.t::test_hook_child_writes_lent_file` -> an `aapp` the hook runs writes and commits the lent plan without waiting, as the verb's delegate (the file as it stands); the verb still holds its lease after that commit
- `t/core/hooks.t::test_hook_direct_edit_then_aapp_accepted` -> a hook's direct edit followed by an `aapp` it runs is no foreign write; both changes stand
- `t/core/hooks.t::test_stale_envelope_refused` -> a lent lease the verb released, or whose lender is dead, is refused by the child, which takes no lock of its own
- `t/core/hooks.t::test_verb_sees_hook_change` -> after the hook the verb reads its plan fresh and commits the hook's change with its own
- `t/core/hooks.t::test_pre_done_payload_carries_type_and_files` -> `pre-done` payload carries `type` (`plan`, `group`) and `files`, and `test-gate.sh.sample` uses `files` for `DOCS_PATHS`
