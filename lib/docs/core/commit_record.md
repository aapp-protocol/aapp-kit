# commit_record

`AAPP::CommitRecord` (`lib/AAPP/CommitRecord.pm`): which commits of the code branches passed the kit's checks in this clone. The hooks and the kit's own commits write it; `aapp plan done`, `aapp group done`, `aapp issue close`, `aapp commit adopt` and `aapp status` read it.

**The record:** `<common git dir>/aapp-commits`, one file for all worktrees of the clone, never pushed. The first line is `started <epoch seconds>`, then one full commit hash a line. Writes append under `flock`. `core.sharedRepository` decides its access as for git's own files. A commit whose committer date is the start second or earlier counts as recorded; without the file every commit does.

**The mark:** `<git dir>/aapp-commit-mark`, one for each worktree, of the commit under way: `checked` once `pre-commit` passed, `checked <tree>` once `commit-msg` passed.

| Step | What it does |
|---|---|
| `pre-commit` | takes an old mark away; writes `checked` when every check passed; with `SKIP_BLAST_RADIUS=1` it writes none |
| `commit-msg` | adds the index's tree to the mark when it passed; without a mark it writes none |
| `post-commit` | starts the record when there is none; takes the mark; records `HEAD` when its tree is the mark's; else prints the `adopt` line, except during a rebase |
| `post-rewrite`, a rebase | `carry` |
| `post-rewrite`, an amend | nothing: the amend's own hooks decided |
| the kit's squash, merge commits and fix landing | made without hooks from recorded commits, they record themselves |

The kit's worktrees (`.plans`, `.agents`, `.githooks`) are not recorded.

- `file()`: the record's path; undef outside a repository. `on_code_branch()`: 1 unless the checkout is one of the kit's worktrees.
- `start()`: starts the record; one that exists is left as it is. Only `post-commit` calls it.
- `add(@hashes)`: adds full hashes, each once; without a record it does nothing; dies on anything but a full hash. `record_step(@hashes)`: the same for the kit's own commit; a record it cannot write is a warning step.
- `missing(@commits)`: the commits without a record, as full hashes in the order given, each once; one git does not know is missing, as it was given. `has($commit)`: `missing` asked of one.
- `carry([$old, $new], ...)`: a new commit is recorded when every commit it was made of was, and it changes no file they did not (a conflict resolved in it may have).
- `mark_clear()`, `mark_checked()`, `mark_tree()`, `mark_take()`: the mark's steps; `mark_take` gives the tree, `''` without a complete mark, and takes the mark away.

`start` and `add` return `(RETURN_OK, '')` or `(RETURN_FAIL, message)`.

The record is a file the user's processes can write: it shows a check that was skipped, it does not stop someone who edits the file.

## Tests
Run: `aapp test commit_record`

- `t/core/commit_record.t::test_record_add_and_missing` -> an added hash is found from every worktree; an unknown one is missing; the start second and before count as recorded, by committer date; without the file nothing is missing, and only `post-commit` starts it; two writers at once lose no line
- `t/core/commit_record.t::test_checked_commit_recorded` -> a commit, an amend, an empty one, one of a path with another staged, one with a revert message written by hand, a pick committed after its conflict and one whose hook formats a file are recorded; with `core.sharedRepository` `group` the group may write the file
- `t/core/commit_record.t::test_skipped_checks_not_recorded` -> `--no-verify`, `--amend --no-verify` of a recorded commit, a clean pick, a clean revert, `SKIP_BLAST_RADIUS=1` and another `core.hooksPath` leave no record, and post-commit names the `adopt` command; `commit-msg` alone leaves no mark; the mark of a refused commit does not record the next one
- `t/core/commit_record.t::test_rewrite_carries_record` -> a rebase carries a recorded commit's record, not an unrecorded one's, nor to a commit that changes another file after a conflict; a squash and a fixup are recorded when all their commits were; no line is printed for the steps, and no plan is needed
- `t/core/commit_record.t::test_kit_commits_recorded` -> the squash, the kit's merge and a fix's landing are recorded; a merge that only moved forward records nothing; a fix with an unrecorded commit lands without a record and a warning naming that commit
