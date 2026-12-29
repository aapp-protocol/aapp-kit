# commit_engine

`AAPP::CommitEngine`: the one way the kit commits in the `.plans` worktree, and the owner of its index lock.

- **The lock:** `plans-index`, a named lock (`AAPP::Paths::lock_acquire`, first step `PLANS_INDEX_FIRST_STEP`).
  `with_plans_index($code)` is the only place that takes it: it runs the code under the lock, lets go also when
  the code dies (the error is passed on), and returns what the code returns; `(RETURN_FAIL, $message)`, the
  code not run, when the lock is still held at the limit. A nested call, and a call in a process the lock is
  lent to, run the code at once.
- **Lock order:** the index lock is the innermost: code under it takes no lease and no other named lock.
- **`plans_commit($subject, @paths)`:** the lease gate, then the message, then under the lock stage and commit
  (unstaged on failure), then the leases released. Git's own `index.lock`, held by a person's git or an editor,
  is retried in both steps (`PLANS_COMMIT_ATTEMPTS`).
- **`plans_unstage(\@paths)`:** every unstage in `.plans` (no paths: the whole index); with nothing staged it
  returns at once, without the lock. `(RETURN_OK, '')`, or a failure with its message.
- **Git hooks of a `.plans` commit** run while the lock is held, so an `aapp` in one borrows it:
  `AAPP_PLANS_INDEX_LENDER` names the lender, `AAPP_LOCK_LEASES` carries its file leases. The borrower never lets
  the lock go and waits for no other lock. A command that outlives its lender queues like any other.

## Tests
Run: `aapp test commit_engine`

- `t/core/commit_engine.t::test_parallel_commits_all_land` -> four commands committing four files at once, with a slow pre-commit hook, all exit 0, one commit each, nothing left staged or changed
- `t/core/commit_engine.t::test_held_index_refuses_at_limit` -> held by a live process with `aapp.lockWait` 0, a commit is refused naming the holder and `aapp.lockWait`; nothing is staged, the edit stays
- `t/core/commit_engine.t::test_dead_holder_taken_over` -> a lock whose holder is gone is taken over and the commit lands
- `t/core/commit_engine.t::test_foreign_index_lock_retried` -> an `index.lock` removed after a second does not fail the stage step; one that stays does, with git's message
- `t/core/commit_engine.t::test_lock_released_after_failure` -> a commit refused by a hook, and code that dies, leave no lock, lease or staged path
- `t/core/commit_engine.t::test_lease_wait_holds_no_index` -> while one command waits for a leased plan, another commits a different file
- `t/core/commit_engine.t::test_unstage` -> with nothing staged `plans_unstage` returns at once while the lock is held; a staged path is unstaged after the holder lets go
- `t/core/commit_engine.t::test_post_commit_hook_borrows` -> two `aapp` commands in a `post-commit` hook, on another file and on the file just committed, commit without a wait; the lock is free afterwards
- `t/core/commit_engine.t::test_borrower_keeps_lock` -> a borrower that ended leaves the lock to its lender: a third command waits until the hook is done
- `t/core/commit_engine.t::test_background_child_queues` -> a command the hook left in the background waits for the lock's next holder, then commits
- `t/core/commit_engine.t::test_borrower_never_waits` -> a hook's command that needs a file held by a command waiting for the index is refused at once; both other commits land
- `t/core/commit_engine.t::test_pre_commit_nested_commit` -> a commit made in a `pre-commit` hook lands and git refuses the outer one; no lock and no lease is left, the hook's file alone stays staged (git's doing) until a `git reset`
- `t/core/commit_engine.t::test_plain_git_in_hook` -> a plain `git commit` in a `post-commit` hook lands
