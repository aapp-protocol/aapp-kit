# verb_contracts

## Tests
Run: `aapp test verb_contracts`

- `t/core/verb_contracts.t::test_registry_contract_correspondence` -> every daily verb in `lib/verbs.tsv` names one existing contract, and every contract has exactly one registry row
- `t/core/verb_contracts.t::test_contracts_follow_the_shape` -> every verb contract has the six headings in order, a `# <verb>` first line and a `Run:` line
- `t/core/verb_contracts.t::test_declared_test_files_exist` -> every test file a verb contract names exists
- `t/core/verb_contracts.t::test_contract_tests_exist_in_suite_or_part` -> every test a verb contract names is in that verb's suite or one of its parts
- `t/core/verb_contracts.t::test_every_verb_test_named_by_contract` -> every test a verb suite reports is named by its verb's contract
- `t/core/verb_contracts.t::test_core_contract_per_suite` -> every `t/core/<suite>.t` has `lib/docs/core/<suite>.md` and the other way round, each with `# <suite>`, one `## Tests` heading and its `Run:` line
- `t/core/verb_contracts.t::test_every_core_test_named_by_contract` -> a core contract names only tests its suite reports, and a core suite reports only `test_<name>` results its contract names
- `t/core/verb_contracts.t::test_daily_verbs_in_agent_reference` -> every daily verb has a line in the rules file's CLI Reference and `aapp help <verb>` prints every form of its contract, compared without wrapping
- `t/core/verb_contracts.t::test_rules_file_has_no_walkthroughs` -> the rules file holds no verb walkthroughs and keeps the planning invariant
- `t/core/verb_contracts.t::test_rules_file_points_to_help` -> the rules file names `/aapp` and `aapp help <verb>`
- `t/core/verb_contracts.t::test_every_skill_in_rules_index` -> every kit skill has a row in the rules file's skill index
- `t/core/verb_contracts.t::test_forms_follow_notation` -> every contract's first-line form (split at each `|` outside brackets) and every `aapp ` line of a `text` block in `docs/reference/02-cli-commands-and-verbs.md` has balanced `[ ]` and `( )`, a space inside each, no `…`, and `...` only right after a `]`; a direct read of the files
- `t/core/verb_contracts.t::test_help_unknown_verb_refuses` -> `aapp help` with an unknown verb exits non-zero
