# git_calls

The kit asks git once per question (P-155): settings from `AAPP::Config`, paths derived from `AAPP::Paths::resolve`, refs, staged files and file states in one call each. These tests log the git processes a run starts, through a `git` shim first on `PATH`, and check how it asks, not how often: no question an accessor answers (`@BANNED`: `config --get`, `show-ref`, `stripspace`, the buffer's `--git-path`, `--abbrev-ref HEAD`, `branch --show-current`, `remote`), no read-only question asked twice, and no call per file. A new feature may add git calls without changing these tests.

## Tests
Run: `t/test-run git_calls`

- `t/core/git_calls.t::test_pre_commit_asks_once_per_question` -> the pre-commit hook asks no banned question and no read-only one twice, and starts as many git processes for five staged files as for one
- `t/core/git_calls.t::test_commit_msg_and_post_commit` -> the commit-msg hook (comments stripped in Perl, no `git stripspace`) and the post-commit hook ask no banned question and no read-only one twice
- `t/core/git_calls.t::test_write_guard_inside_the_checkout` -> the write guard checks a file of the current checkout without a banned or repeated question, and with no `rev-parse` for the target
- `t/core/git_calls.t::test_no_module_asks_banned_questions` -> no module under `lib/AAPP/` runs a banned git form in its source
- `t/core/git_calls.t::test_git_only_in_git_module` -> no module under `lib/AAPP/` but `lib/AAPP/Git.pm` and `lib/AAPP/Git/*.pm`, and not the `aapp` entry, starts git: no `git_capture`, `system`/`exec`, pipe open, `open2`/`open3` or backticks running git
- `t/core/git_calls.t::test_no_git_in_bash` -> the four hook wrappers in `templates/` run no git, and the `aapp` entry is Perl
- `t/core/git_calls.t::test_init_of_a_new_repository` -> `init` of a new repository asks no banned question and no read-only one twice
