# config

- **`issue_types()`** (P-213): the project's issue types from `aapp.issueTypes`, a space-separated list kept
  in its own letters; `DEFAULT_ISSUE_TYPES` (`CORE`) when unset. Each word is one snake word of at most
  `ISSUE_TYPE_MAX_LEN` characters (`AAPP::Util::snake_word`). It prints nothing and returns
  `(RETURN_OK, \@types)`, or `(RETURN_FAIL, "aapp.issueTypes is '<value>'; …")` for an empty list or a word
  that is not one.

- **`issue_auto_close()`** (P-258): whether an unattended runner may close a reviewed issue fix itself, from
  `aapp.issueAutoClose`; `DEFAULT_ISSUE_AUTO_CLOSE` (off) when unset. It prints nothing and returns
  `(RETURN_OK, 1 or 0)`, or `(RETURN_FAIL, "aapp.issueAutoClose is '<value>'; …")` for a value that is not a
  boolean. A repository setting only: not an upper-level key. `aapp issue close` does not read it.

- **Upper-level keys** (`%UPPER_ALLOWLIST`): the keys a system or user `main.conf` may set, among them
  `aapp.requireGpgSigning` (P-148, read through `AAPP::Signing::required`: a higher level wins, and the
  repository's own true adds the requirement but cannot lift one set above) and `aapp.allowLocalHooks` (read
  through `AAPP::Hook::local_allowed`: on a system install the system's file alone decides).

- **What root reads** (`$system_only`): `install`, `upgrade`, `uninstall`, `version` and `help` run by root, on a
  system install `hooks add` and `hooks remove`, and the refusal of any other command under `sudo`, read the
  system `main.conf` alone, ask no git and write no log line, so no file a user can write names one that root
  opens. Root's other commands, without `sudo`, read every level.

## Tests
Run: `aapp test config`

- `t/core/config.t::test_system_overrides_user_and_repo` -> settings defined in system main.conf override user main.conf and local repository git config
- `t/core/config.t::test_user_overrides_repo` -> settings defined in user main.conf override local repository git config
- `t/core/config.t::test_root_reads_system_file_only` -> with `$system_only` the user's file and git config do not count, no repository is looked for, and the log file they name is untouched; without it every level counts and the log is written
- `t/core/config.t::test_allow_local_hooks_place` -> `aapp.allowLocalHooks` is true when unset; on a system install the system `main.conf` counts, git config and the user's file do not; on a home install each does
- `t/core/config.t::test_repo_subsection_overrides_global` -> a repo-specific subsection block overrides the global block within the same main.conf
- `t/core/config.t::test_absent_keys_fallthrough` -> keys absent from upper levels fall through cleanly to local repository git config
- `t/core/config.t::test_source_origin_tracking` -> source returns the winning authority level (system:repo, system:global, user:repo, user:global, repository)
- `t/core/config.t::test_multivalued_highest_level_wins` -> multi-valued keys take their entire set from the highest defining authority level
- `t/core/config.t::test_disallowed_key_refusal` -> monotonic state counters and unlisted keys in upper-level main.conf are refused fail-closed with file, line, and key
- `t/core/config.t::test_malformed_syntax_refusal` -> malformed syntax in main.conf fails closed with file and line diagnostics
- `t/core/config.t::test_git_layer_apart_from_main_conf` -> `git_get` and `git_get_all` read what git alone holds (any git level, no main.conf), every value in config order; `get` still lets main.conf win
- `t/core/config.t::test_writes_keep_the_cache_current` -> `set`, `add` (one more value) and `unset` write the repository's config and the loaded values, so the same process reads them back at once
- `t/core/config.t::test_override_stays_in_memory` -> `override` sets values in the loaded settings only, for every reader (`get`, `git_get`, `source`, `remotes`); git's config never sees them
- `t/core/config.t::test_issue_types_list` -> unset gives `CORE`; the project's words in their own letters; a word not snake, one over 32 characters, or an empty list is refused naming `aapp.issueTypes`
- `t/core/config.t::test_remotes_and_their_urls` -> `remotes` lists the remotes from the `remote.<name>.url` settings, sorted as `git remote` lists them; `remote_url` gives what `git remote get-url` gives (the longest `url.<base>.insteadOf` rewritten), undef for an unknown remote
- `t/core/config.t::test_subject_max_len` -> `subject_max_len` reads `aapp.subjectMaxLen`, 72 when unset, and refuses a value that is not a number, naming the setting
- `t/core/config.t::test_commit_and_changelog_mode` -> `commit_mode` is `atomic` by default and for any value but `microcommits`; `changelog_mode` is `plan` by default, `commit` when set
- `t/core/config.t::test_issue_auto_close` -> `issue_auto_close` is 0 when `aapp.issueAutoClose` is unset or `false`, 1 when `true`, and refuses a value that is not a boolean, naming the setting
