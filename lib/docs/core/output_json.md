# output_json

## Tests
Run: `aapp test output_json`

- `t/core/output_json.t::test_status_json_parses` -> `aapp status json` prints one JSON object for `status`, with no terminal briefing
- `t/core/output_json.t::test_issue_list_json_parses` -> `aapp issue list json` (also with a count and `all`) prints one object with `shown`, `total` and `issues`
- `t/core/output_json.t::test_fields_match_reference` -> every object's keys, in order, are those of its table in `docs/reference/08-output-json.md`, and every table has an object in the fixture, a document of each pickup command (`list`, `categories`, `add`, `edit`, `delete`, `draft`, `commit`) included
- `t/core/output_json.t::test_absent_values_are_null` -> absent values are `null` (or empty lists), never left out
- `t/core/output_json.t::test_text_verbatim` -> a symptom with quotes, backticks, backslashes and `…` comes out verbatim in both documents
- `t/core/output_json.t::test_issue_notes_count` -> an issue carries its note count, never a note's text
- `t/core/output_json.t::test_repository_remote` -> the remote's URL is printed without its credentials; without a remote it is `null`
- `t/core/output_json.t::test_local_path_setting` -> `aapp.jsonLocalPath false` prints `repository.root` as `null` and no local path anywhere
- `t/core/output_json.t::test_group_nests_members` -> a group lists its members and counts its ledger's requests, and members are not listed again at the top
- `t/core/output_json.t::test_json_group_landing` -> a group carries `landing` (`feature` or `parent`); `feature_branch` is `null` for a `parent` group (P-206)
- `t/core/output_json.t::test_json_open_corrections` -> `status json` carries `corrections`, after `plans`: an empty list without any; each open correction `plan_id`, `correction`, `by`, `in_work` (P-208)
- `t/core/output_json.t::test_pickup_objects` -> a pickup item is `{title, text, files}` with existing files only; a missing one is a line on stderr
- `t/core/output_json.t::test_same_items_as_terminal` -> the queue, plans and pickup items are those of the terminal briefing, in its order
- `t/core/output_json.t::test_failure_is_error_document` -> a failing run prints the error document, its message also on stderr
- `t/core/output_json.t::test_state_from_rc` -> the envelope's `state` is `notice` for `RETURN_OK`, `warning` for `RETURN_WARN` (exit 0), `error` in the error document; the envelope has no `notices`; `version` is `2.0`
- `t/core/output_json.t::test_sync_warning_on_stderr` -> a failing tracker listing is a `WARN` line on stderr, and stdout holds the one document
- `t/core/output_json.t::test_error_codes` -> usage errors are `usage`, a bad setting `invalid-setting` naming it, a failure `failed`, and a needed answer `confirm-needed`
