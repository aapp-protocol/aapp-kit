# signing

## Purpose
- With `aapp.requireGpgSigning` on (`true` in the system's or the user's `main.conf` or the repository's git config turns it on, on every install; no other level turns it off), commits must be signed: the pre-commit hook refuses a commit git would not sign, the post-commit hook reports an unsigned one that got through, and `aapp status` lists unsigned local commits. Off: no check runs.

## Interface
- `required()` -> `(RETURN_OK, 1|0)`, or `(RETURN_FAIL, $message)` for a value that is not a boolean
- `will_sign($dir)` -> `(RETURN_OK, { sign, value, scope, file })`: git's effective `commit.gpgsign`, a `-c` value included; the key is git's concern
- `is_signed(\@shas, $dir)` -> `(RETURN_OK, { sha => 1|0 })`: a `gpgsig` or `gpgsig-sha256` header (presence only)
- `unsigned_local($dir)` -> `(RETURN_OK, [ { branch, count, oldest } ])`: unsigned commits no remote-tracking ref holds, by branch; the `offline` branch left out; branches up to three name levels deep (`refs/heads/a/b/c`), a deeper one not scanned
- `setting_text`, `fix_text`, `refusal_text`, `unsigned_text`: the one wording the hooks and `aapp status` print

## Events
- `signing.veto` (pre-commit refusal): `reason` (`gpgsign_off`, `invalid_setting`), `scope`, `file`
- `signing.unsigned` (post-commit report): `sha`

## Tests
Run: `aapp test signing`

- `t/core/signing.t::test_required_from_upper_level` -> a user `main.conf` true requires signing and a repository false cannot lift it; with nothing above, the repository's true adds the requirement and its false leaves it off; on a system install the repository's and the user's true add it too
- `t/core/signing.t::test_will_sign_local_false_under_global_true` -> a global `commit.gpgsign` true signs; a local false beats it, answered with its value, level `local` and file
- `t/core/signing.t::test_will_sign_config_parameter` -> a `-c commit.gpgsign=false` of the process counts, level `command`
- `t/core/signing.t::test_required_invalid_value_refuses` -> a value that is not a boolean is a failure naming the setting, never off
- `t/core/signing.t::test_is_signed` -> a commit made with a signer is signed, a plain one is not
- `t/core/signing.t::test_unsigned_local` -> only branches with unpushed unsigned commits are listed, with the count and the oldest; the `offline` branch, pushed commits and signed ones are left out
- `t/core/signing.t::test_post_commit_reports_unsigned` -> with signing required, the post-commit hook reports an unsigned new commit with one error naming it and the fix (`signing.unsigned`), whether or not a note is pending, and leaves it as made; not required: nothing reported
