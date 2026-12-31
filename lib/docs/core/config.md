# config

- **`issue_types()`** (P-213): the project's issue types from `aapp.issueTypes`, a space-separated list kept
  in its own letters; `DEFAULT_ISSUE_TYPES` (`CORE`) when unset. Each word is one snake word of at most
  `ISSUE_TYPE_MAX_LEN` characters (`AAPP::Util::snake_word`). It prints nothing and returns
  `(RETURN_OK, \@types)`, or `(RETURN_FAIL, "aapp.issueTypes is '<value>'; …")` for an empty list or a word
  that is not one.

- **`issue_auto_close()`** (P-258): whether an unattended runner may close a reviewed issue fix itself, from
  `aapp.issueAutoClose`; `DEFAULT_ISSUE_AUTO_CLOSE` (off) when unset. It prints nothing and returns
  `(RETURN_OK, 1 or 0)`, or `(RETURN_FAIL, "aapp.issueAutoClose is '<value>'; …")` for a value that is not a
  boolean. `aapp issue close` does not read it.

- **The levels:** the system `main.conf`, the user's, git config; in a `main.conf` the section of this repository
  before the plain one. The highest that sets a key decides it (`settle`). Which keys a `main.conf` may set is the
  table's to say (`AAPP::Settings`, [settings](settings.md)).

- **Guarded keys:** on a system install (`AAPP::Paths::system_installed`, whichever kit is running) the system
  `main.conf` alone sets them; without it the default stands. `set` and `add` refuse them there, since nobody
  would read the value. `unread($key)` gives the levels that set a key and do not count.

- **`aapp.requireGpgSigning`:** `true` at any level turns it on, on a system install in git config and the user's
  file too; no lower level turns it off.

- **A `main.conf`** is read by one parser, `parse_main_conf`, which the writer uses too. A value in quotes keeps
  spaces, `#` and `;`; in it `\"` and `\\` stand for a quote and a backslash. Another escape and an open quote are
  errors, as every malformed line, with file and line.

- **What root reads** (`$system_only`): `install`, `upgrade`, `uninstall`, `version` and `help` run by root, on a
  system install `hooks add` and `remove` and `config set`, `add` and `unset`, and the refusal of any other command under `sudo`, read the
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
- `t/core/config.t::test_quoted_values` -> in quotes `\"` and `\\` are taken out and `#` and `;` begin no comment; another escape and an open quote refuse with file and line
- `t/core/config.t::test_guarded_keys_on_system_install` -> git config and the user's file do not count, `allowPath`, `logFile` and `planSession` included, and are named by `unread`; the system's file does, its section for this repository first; `set` and `add` refuse; on a home install every level counts
- `t/core/config.t::test_signing_only_turned_on` -> `true` at any level holds, on both installs; a `false` at another level changes nothing; a value that is no boolean is a failure
- `t/core/config.t::test_git_layer_apart_from_main_conf` -> `git_get` and `git_get_all` read what git alone holds (any git level, no main.conf), every value in config order; `get` still lets main.conf win
- `t/core/config.t::test_writes_keep_the_cache_current` -> `set`, `add` (one more value) and `unset` write the repository's config and the loaded values, so the same process reads them back at once
- `t/core/config.t::test_override_stays_in_memory` -> `override` sets values in the loaded settings only, for every reader (`get`, `git_get`, `source`, `remotes`); git's config never sees them
- `t/core/config.t::test_issue_types_list` -> unset gives `CORE`; the project's words in their own letters; a word not snake, one over 32 characters, or an empty list is refused naming `aapp.issueTypes`
- `t/core/config.t::test_remotes_and_their_urls` -> `remotes` lists the remotes from the `remote.<name>.url` settings, sorted as `git remote` lists them; `remote_url` gives what `git remote get-url` gives (the longest `url.<base>.insteadOf` rewritten), undef for an unknown remote
- `t/core/config.t::test_subject_max_len` -> `subject_max_len` reads `aapp.subjectMaxLen`, 72 when unset, and refuses a value that is not a number, naming the setting
- `t/core/config.t::test_commit_and_changelog_mode` -> `commit_mode` is `atomic` by default and for any value but `microcommits`; `changelog_mode` is `plan` by default, `commit` when set
- `t/core/config.t::test_issue_auto_close` -> `issue_auto_close` is 0 when `aapp.issueAutoClose` is unset or `false`, 1 when `true`, and refuses a value that is not a boolean, naming the setting
