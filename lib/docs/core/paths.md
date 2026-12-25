# paths

## Tests
Run: `aapp test paths`

- `t/core/paths.t::test_paths_derived_without_git` -> `git_dir_of` reads a worktree's git dir from its `.git` entry (this checkout's from `resolve`); `buffer_path` is `aapp_active_plan` in it, where `git rev-parse --git-path` puts it; `exclude_path` is the shared `info/exclude`; a folder without `.git` has none
- `t/core/paths.t::test_branch_read_from_head` -> `current_branch` and `branch_of` read the branch from the worktree's `HEAD` file as `git rev-parse --abbrev-ref HEAD` names it: `HEAD` when detached, and the branch's name before its first commit
- `t/core/paths.t::test_refs_present_in_one_call` -> `AAPP::Git::Refs::refs_present` answers for several full refs in one `git for-each-ref`, a ref that only prefixes another not counting; a `*` stands for one remote and gives the matching refs; `ref_exists` and `AAPP::State::branch_ref` use it
- `t/core/paths.t::test_worktrees_listed_once` -> `AAPP::Git::Worktree::worktree_list` lists every worktree from one `git worktree list --porcelain`, the main one first, with its path, commit and branch (empty when detached)
- `t/core/paths.t::test_git_show_many_reads_objects` -> `AAPP::Git::History::show_many` reads several objects (`:<path>` from the index, `<rev>:<path>`) through one `git cat-file --batch`, as UTF-8; a name git cannot find is left out
- `t/core/paths.t::test_kit_worktree_of_path` -> `kit_worktree` gives the folder of the kit worktree (`.plans`, `.agents`, `.githooks`) a repository path lies in; none for a code path, an absent worktree, or a folder only named like one
- `t/core/paths.t::test_kit_dir_resolves_link` -> with no `AAPP_LIB` and `<data home>/aapp-kit` a link to a kit, `kit_dir` returns the kit's real path, not the link
- `t/core/paths.t::test_template_path_reads_kit_only` -> `template_path` gives `<home>/<relative>`, the home being `$AAPP_TEMPLATES` when set, else the kit's `templates/`; a template only in the checkout's `templates/` is not found
- `t/core/paths.t::test_template_path_missing_refuses` -> a missing template gives no path, and the refusal names the path and `aapp install`
- `t/core/paths.t::test_scratch_path` -> `scratch_path` gives `<plans>/pickup/scratch/<plan-id>.md`, in this repository's plans worktree or the one given
- `t/core/paths.t::test_review_rfc_dir` -> `review_rfc_dir` gives `<plans>/pickup/scratch/review`, in this repository's plans worktree or the one given
- `t/core/paths.t::test_issue_ledger_places` -> the issue ledgers' accessors give the plans worktree's files from a subdirectory too; an `AAPP_LEDGER_*` file wins over the plans worktree given, for its own ledger only; `ledger_rel` gives the path inside the plans worktree; `issues_archive_files` lists the archive, its overflow and the release bundles' archives; `offline_mounted` and `offline_ledger` see the `.offline` worktree, none without it; after `ledger_use_offline` the accessors give the offline ledgers
- `t/core/paths.t::test_ledger_paths` -> each ledger's accessor (`archive_ledger`, `aborted_ledger`, `issues_ledger`, `issues_archive`, `issues_overflow`, `plans_queue`, `issues_queue`, through `ledger_file` and `%LEDGER_FILES`) gives its path in this repository's plans worktree or the one given, none without one; `release_ledger` and `release_issues_archive` give a tag's; `release_ledgers` lists those that exist, newest first by version number, a tag with no digits last; a name that is no ledger dies
- `t/core/paths.t::test_remove_plan_rfcs` -> `remove_plan_rfcs` removes `p<num>-*-rfc.md` files for the given plan in `review_rfc_dir`, leaving prefix-adjacent plans, topic RFCs and missing directories alone
- `t/core/paths.t::test_lock_wait_reads_config` -> `lock_wait` is `aapp.lockWait` (seconds, zero included), else 60
- `t/core/paths.t::test_lock_refusal_names_lock_wait` -> `lock_acquire` without a limit waits `aapp.lockWait`, and its refusal names `aapp.lockWait`
- `t/core/paths.t::test_eperm_holder_alive` -> a holder whose `kill 0` fails with `EPERM` (another user's process) counts as alive, so its lock stays held
- `t/core/paths.t::test_lock_max_age_outlives_issue_fix_wait` -> `lock_max_age` is `LOCK_MAX_AGE`, or `aapp.issueFixWait` plus the margin when that is longer
