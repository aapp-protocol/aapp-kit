# test [modifier…] [verb [name] | file <name>… | suite…]

## Ingress
- modifiers (bare tokens, any order, combinable): `list` (show suites, run nothing), `strict` (export `AAPP_TEST_SANDBOX_STRICT=1`), `quiet` (suite-level output only), `bail` (no test starts after the first failure; running ones finish), `jobs <n>` (up to `<n>` workers at once), `help`
- reads: `aapp.testMode` (`parallel` default or `linear` for 1 worker) and `aapp.testWorkers` (2+ in parallel mode), else `getconf _NPROCESSORS_ONLN` rounded down to a multiple of 4 (`10` -> `8`, `12` -> `12`, below `4` -> CPU count, `1` with a notice when unreadable)
- `verb` (token, optional): select contract-derived verb suites in `t/verb/` (and core suites)
    `verb <name>…`: run `t/verb/<name>.t` or `t/verb/<name>/*.t`
    `verb` alone: run every `t/verb/*.t` and `t/verb/*/*.t`
- `file <name>…` (token, optional): the named test files and nothing else, names matched as the `<file>` selector does: a core file when it is named, never the whole core; no other selector with it
- `suite…` (positional, optional): selectors matching an area (`core` | `verb`), a file/folder name (`<file>`), a 1-based list index (`<n>`), or case-insensitive substring in test name/description (`<text>`); any non-core selection also runs all `core` suites
    source when omitted: every suite under `t/core/` and `t/verb/`
- reads: the kit's `t/core/*.t`, `t/verb/*.t`, `t/verb/*/*.t`, and `lib/docs/{core,verbs}/*.md`

## Preconditions
- The suites are always those of the kit `aapp` runs from (its clone or its installed copy, `AAPP_BASE`), never the current repository's (#92)
- The kit has a `t/` directory

## Failure modes
- the kit has no `t/` -> exit 1, names the kit directory; nothing runs
- a filter matching no test -> exit 1, names the unmatched token
- `verb <name>` with no matching `t/verb/<name>.t` or `t/verb/<name>/` -> exit 1, names the missing verb
- `file` with no name, with another selector, or naming no test file -> exit 1, names the token; nothing runs
- any selected test failing -> exit 1 after the summary (with `bail`, no further test starts after it)
- `jobs` without a positive number -> exit 1 with usage; nothing runs
- interrupted (INT/TERM) -> running workers are stopped with everything they started, the run's temporary files removed, exit non-zero

## Effects (happy path)
- each selected test runs in its own sandboxed worker through `AAPP::Tests`, up to the job count at once, with output kept apart and summary in selection order
- `list` prints the matching suites (verb parts grouped under their verb) and runs nothing
- writes nothing outside the engine's own temporary sandboxes

## Exit
- 0 only when every selected test passed or was skipped

## Tests
Run: `aapp test verb test`

- `t/verb/test.t::test_list_shows_verb_suites` -> `list` names the core suites and the verb suites
- `t/verb/test.t::test_verb_token_selects_one_suite` -> `verb <name>` runs that verb suite plus the core files
- `t/verb/test.t::test_refuses_unmatched_filter` -> an unknown suite or verb: exit 1
- `t/verb/test.t::test_runs_kit_suites_never_the_repos` -> from another repository, the kit's suites run; that repository's `tests/`, `package.json` and `aapp.testCommand` do not
- `t/verb/test.t::test_kit_without_tests_fails_closed` -> a kit without `t/`: exit 1, names the kit directory
- `t/verb/test.t::test_aborted_suite_fails_in_default_mode` -> a worker dying or failing reports `not ok` and exits 1
- `t/verb/test.t::test_suites_run_concurrently` -> four 2 s tests with `jobs 4` take under 5 s (P-67)
- `t/verb/test.t::test_jobs_one_runs_serially` -> three 1 s tests with `jobs 1` take at least 3 s (P-67)
- `t/verb/test.t::test_parallel_failure_fails_the_run` -> one failing test among passing ones: exit 1, its `FAIL` row (P-67)
- `t/verb/test.t::test_suite_output_not_interleaved` -> each test's lines stay together (P-67)
- `t/verb/test.t::test_summary_in_selection_order` -> rows in selection order, not finish order (P-67)
- `t/verb/test.t::test_interrupt_cleans_up` -> TERM: exit non-zero, no temporary files, no worker process left (P-67)
- `t/verb/test.t::test_default_jobs_multiple_of_four` -> 10 CPUs -> 8, 12 -> 12, 2 -> 2, unreadable -> 1 (P-67)
- `t/verb/test.t::test_jobs_refuses_non_number` -> `jobs 0`, `jobs x`, bare `jobs`: exit 1 (P-67)
- `t/verb/test.t::test_verb_runs_all_its_parts` -> `verb plan` selects all `t/verb/plan/*.t` parts (P-68)
- `t/verb/test.t::test_parts_listed_under_their_verb` -> `list` shows verb parts under their verb (P-68)
- `t/verb/test.t::test_file_runs_named_files_only` -> `file <name>` selects the named file only: a verb file without the core, a core file alone; an unknown name or a bare `file`: exit 1 (P-163)
