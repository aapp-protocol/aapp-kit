# git

`AAPP::Git` (`lib/AAPP/Git.pm`) and its submodules (`lib/AAPP/Git/*.pm`) are the only kit code that runs git. `AAPP::Git` holds the one runner, the caches and `last_error`; each submodule calls that runner and exports one sub per operation. A caller imports from the submodule that answers.

**Return convention.** Every sub returns the list `($rc, $value)`:
- `$rc` is `RETURN_OK` or `RETURN_FAIL`. `RETURN_FAIL` means git failed (outside a repository, a missing ref, a refused write, a conflict); `last_error()` holds git's message.
- `$value` is always defined and of the type named below: a string (`''` when none), an array ref (`[]` when none), a hash ref, `1`/`0` for a yes/no question. A yes/no answer is never a failure: `0` comes with `RETURN_OK`.
- Called in scalar or void context, a sub dies naming its caller: a failure must always be seen, wanted value or not. A programming error, not a git failure.
- Options come last, as a hash ref; `dir` runs git in that directory (`git -C`), the current directory otherwise. Subs print nothing.

## AAPP::Git
- `toplevel(\%opt)`, `git_dir(\%opt)`, `common_dir(\%opt)` -> string: the work tree's top level, its absolute git dir, the absolute common dir. One `rev-parse` answers all three per directory, cached for the process.
- `git_path($name, \%opt)` -> string: `rev-parse --git-path`, absolute.
- `init_repo($dir, \%opt)` -> `''`: a new repository (`bare`: no work tree), its first branch `branch` when given.
- `last_error()` -> the stderr of the last git call that failed (a plain scalar; it runs no git).

## AAPP::Git::Config
- `config_get($key, \%opt)` -> string, `''` for a key that is not set (not a failure). `fresh` reads the list again first, for a value another process may have moved (a counter under its lock).
- `config_all($key, \%opt)` -> array ref of every value of a multi-valued key.
- `config_set($key, $value, \%opt)` (`add` adds a value to a multi-valued key) and `config_unset($key, \%opt)` (every value) -> `''`. Answers come from the one `config --list -z` per directory, cached; a write drops the cached lists, so the next read sees it. `config_list(\%opt)` -> array ref of `[key, value]` pairs, in git's order. A read with `scope` (`worktree`, `local`, `global`, `system`) answers from that file alone, its own list cached apart.

## AAPP::Git::Refs
- `rev($ref, \%opt)` -> string: the full commit id; a missing ref fails. `short($ref, \%opt)` -> string: the unambiguous short id, at least `len` long when given.
- `current_branch(\%opt)` -> string: the checked-out branch, `HEAD` when detached.
- `ref_exists($ref, \%opt)` -> `1`/`0`; `refs_present(\@refs, \%opt)` -> hash ref, each ref => `1`/`0`, through one `for-each-ref`; a `*` stands for one path part (a remote's name), and such a ref maps to an array ref of the matching refs.
- `branch_create($name, $base, \%opt)` -> `''`: a branch at `$base`, no upstream; `branch_delete($name, \%opt)` -> `''` (forced).
- `valid_branch_name($name, \%opt)` -> `1`/`0`: whether git takes the name as a branch. `unmerged_branches($branch, \%opt)` -> array ref: the local branches whose commits it does not hold yet.
- `latest_tag(\%opt)` -> string: the newest tag reachable from `HEAD`, `''` when none. `tag_create($name, $message, \%opt)` (`sign`) -> `''`: an annotated tag on `HEAD`; `tag_delete($name, \%opt)` -> `''`.
- `update_ref($ref, $new, \%opt)` -> `''`: with `old`, only while the ref still holds it; `delete_ref($ref, \%opt)` -> `''` (a missing ref is no failure).
- `upstream(\%opt)` -> string: the checked-out branch's upstream (`origin/develop`), `''` when it has none.
- `remote_head($remote, \%opt)` -> string: the branch the remote's HEAD names (`origin/main`), `''` when none is recorded. `refs_containing($sha, \@prefixes, \%opt)` -> array ref: the full refs under the prefixes whose history holds the commit.

## AAPP::Git::History
- `merge_base($a, $b, \%opt)` -> string; `is_ancestor($a, $b, \%opt)` -> `1`/`0`.
- `notes_add($ref, $commit, $text, \%opt)` (`force` replaces a note, `append` adds to it) -> `''`; `notes_show($ref, $commit, \%opt)` -> string, `''` when the commit has no note.
- `show_many(\@names, \%opt)` -> hash ref: each `<rev>:<path>` (`:<path>` for the index) => its text as UTF-8, through one `cat-file --batch`; a name git cannot find is left out. `missing_commits(\@shas, \%opt)` -> array ref: the hashes that name no commit, in the order given, through one `cat-file --batch-check`.
- `commit_paths($rev, \%opt)` -> array ref: the paths a commit changes. `own_paths($rev, \%opt)` -> array ref: the paths a commit changes itself; of a merge those that differ from every parent, so a clean one has none; a rename counts as its old and its new path. `commit_object($rev, \%opt)` -> string: the commit as git stores it (headers, a blank line, the message).
- `message($rev, \%opt)` -> string: a commit's full message. `log_lines(\%opt)` -> array ref: one line per commit in `format` (default `%H`), over `range` or every ref (`all`), with `grep`, `reverse`, `first_parent`, `max` and `paths`, or of the commits in `revs` alone, in their order, with `no_walk`; `patch` adds each commit's changed lines (no context, merges against each parent), `date` the format of `%ad`.
- `ahead_behind($mine, $theirs, \%opt)` -> array ref `[ahead, behind]`.
- `count($range, \%opt)` -> number; `revs($range, \%opt)` -> array ref of commit ids, oldest first (`not`: a list of revisions whose commits are left out); `same_tree($a, $b, \%opt)` -> `1`/`0` (`paths`: those paths only).
- `parse_trailers($message)` -> array ref of `Key: value` lines, as `interpret-trailers --parse` reads them. `add_trailers($message, \@trailers)` -> string: the message with the trailers added to its trailer block. `notes_copy($ref, $from, $to, \%opt)` (`force`) -> `''`. `notes_merge($ref, $theirs, \%opt)` (`strategy`, `show`) -> `''`; a conflict fails.

## AAPP::Git::Index
- `status(\%opt)` -> array ref of records `{ xy, path, orig }` (`orig` the source of a rename or copy, else `''`), from one `status --porcelain=v1 -z`; `untracked` is `normal` (git's default), `all` or `0`; `ignored` lists ignored files; `paths` limits it.
- `staged_paths(\%opt)` -> array ref: the paths the index changes against `HEAD`, one `diff --cached --name-only --no-renames -z`; a rename counts as its old and its new path.
- `changed_paths(\%opt)` -> array ref: the tracked paths the work tree changes against the index, deletions included.
- `diff_text(\%opt)` -> string: a diff; `cached` the index against `HEAD`, else the work tree against the index, or against `against`; `unified` context lines; `paths` limits it; `''` when nothing differs.
- `stage(\@paths, \%opt)` -> `''`: `add --` the paths (a deleted one is staged as deleted).
- `commit($message, \%opt)` -> string, the new commit id. `paths` commits only those paths; `hooks => 0` runs no hook; `amend` amends; `show` lets git and its hooks write to the terminal; `env` is added to the commit's environment; `short` returns the short id; `sign => 0` commits unsigned whatever `commit.gpgsign` says; `nothing_ok` takes nothing to commit as done (`''`), with no extra question to git (with `show` it dies: git's words would go to the terminal); `id => 0` returns `''` without asking for the new id. A refused commit keeps all git and its hooks printed (stdout and stderr) for `last_error`.
- `has_changes(\%opt)` -> `1`/`0`: any change in the work tree or index (the options of `status`: `paths`, `untracked`).
- `changed_lines($from, $to, \%opt)` -> number: lines added plus deleted between two commits (binary files none); `paths` takes pathspecs, exclusions included.
- `hash_file($path, \%opt)` -> string: the blob id of a file's content, nothing written (a fingerprint).
- `has_staged(\%opt)` -> `1`/`0`; `is_tracked($path, \%opt)` -> `1`/`0`; `is_ignored($path, \%opt)` -> `1`/`0` (`check-ignore`; failure outside a repository); `diff_paths($from, $to, \%opt)` -> array ref of the paths between two commits.
- `unstage(\@paths, \%opt)` -> `''`: the index back to `HEAD` for the paths (all without), work tree kept; `restore_head(\@paths, \%opt)` -> `''`: index and work tree as `HEAD` holds them; `untrack(\@paths, \%opt)` -> `''`: no longer tracked, the files kept on disk; `recursive` takes a folder, which else fails; `missing_ok` passes over a path git does not track.
- `commit_tree($tree, \@parents, $message, \%opt)` (`sign`) -> string: a new commit object; no branch moves. `write_tree(\%opt)` -> string: the tree of the index as it is (in a hook, of the index git commits); an index with unmerged files fails.

## AAPP::Git::Tree
- `stash_push($message, \%opt)` -> string: the stash commit id, the newest entry when it carries the message; `''` when there was nothing to set aside, even if an older entry carries the message. `paths` limits it; untracked files go too.
- `stash_apply($commit, \%opt)` (`index` restores the index) -> `''`; `stash_drop($commit, \%opt)` -> `''`: the entry is found by its commit id, never by position; no such entry fails, unless `missing_ok`.
- `merge($branch, \%opt)` (`ff_only`, `env`, `show`, `keep`) -> array ref of the conflicting paths (`[]` on success); `keep` leaves a conflicted merge in progress, to be resolved there.
- `merge_file($ours, $base, $theirs, \%opt)` (`labels`: the three sides' names) -> hash ref `{ text, conflicts }`: three texts merged by `git merge-file`, no repository file touched; conflicts stay in the text between their markers and are an answer (`RETURN_OK`); only a git error fails (P-175).
- `merging(\%opt)` -> `1`/`0`: a merge is in progress; `merge_continue(\%opt)` -> `''`: concludes it with its prepared message (`hooks`).
- `checkout($rev, \%opt)` (`force`; `show`) -> `''`: a branch or commit checked out; undef with `force` puts the work tree back as `HEAD` holds it.
- `squash($branch, $message, \%opt)` -> string: the one commit holding `$branch`'s changes on the current branch.
- `rebase($onto, \%opt)` (`keep`) -> hash ref `{ conflicts => [paths], stopped => '<short id> <subject>', commit => '<full id>' }` of the commit it stopped at; all empty on success. `keep` leaves a rebase whose files conflict in progress, to be resolved there; one that stops without a conflicting file is aborted all the same.
- `rebase_continue(\%opt)` -> the same hash: goes on once the files are staged, with no editor (`hooks`); it stops at the next conflict and never aborts. `rebase_abort(\%opt)` -> `''`: the branch checked out at its tip again; fails with no rebase in progress.
- `reset_hard($rev, \%opt)`, `reset_soft($rev, \%opt)` -> `''`; `conflicted_paths(\%opt)` -> array ref of the paths left in conflict.
- `staged_markers(\%opt)` -> array ref of `{ path, lines }`: the files that conflicted (the index's resolve-undo record) and whose staged content still opens a conflict, with the line numbers. A file that did not conflict, a deleted one and a binary one are not in it. `marker_lines($text)` -> list of the lines that open a conflict (`<<<<<<<`), the one matcher; `lines_label(@lines)` -> `line 7` or `lines 2, 19` (P-266).
- A merge or rebase (without `keep`) or a squash that conflicts fails and leaves no operation in progress: it is aborted and the branch is where it was; `last_error` keeps git's message of the failed step. `hooks => 0` runs them with no hook.

## AAPP::Git::Worktree
Two kinds of worktree, never mixed:
- **work worktrees** (`.workspace/P<n>`, `.workspace/fix-<n>`, amendment and companion worktrees): `worktree_add($path, $branch, \%opt)` -> `''` checks out `$branch` at `$path` (`HEAD`: the current commit, detached; undef: git's default), created at `base` when given (no upstream); `worktree_remove($path, \%opt)` -> `''` removes it (`force` drops uncommitted work; its branch stays, for `branch_delete`) and refuses a kit mount, however it is named (relative to `dir`, or through a link).
- **kit mounts** (`.plans`, `.agents`, `.githooks`, `.offline`, in the main checkout): `mount_orphan($name, $branch, \%opt)` -> string, how it is mounted (`mounted` already, `local`, `origin` or `orphan`): it mounts the local branch, else `origin`'s (tracked), else creates the orphan branch (`worktree add --orphan` on git 2.42+, else one empty commit through `commit-tree`); a mounted one is left as it is. It refuses a plain folder in its place, a branch that shares history with `HEAD`, and a name outside the four. `$AAPP::Git::Worktree::ORPHAN_FLAG` (undef: asked of git once) says whether `--orphan` is used; a test sets `0` to take the `commit-tree` path. `unmount_orphan($name, \%opt)` -> `''` takes one down.
- `worktree_list(\%opt)` -> array ref of records `{ path, head, branch, kind }` from one `worktree list --porcelain`: `kind` is `main` (the main checkout), `kit` (a kit mount) or `work`.

## AAPP::Git::Remote
- `remote_add($name, $url, \%opt)` -> `''`: a remote with git's default fetch refspec; one that exists fails.
- `fetch($remote, \@specs, \%opt)`, `pull($remote, $branch, \%opt)` (both undef: the upstream; `mode`: `ff-only`, `rebase`, `no-rebase`), `push_refs($remote, \@refs, \%opt)` (`upstream` sets it; remote undef: the branch to its upstream) -> `''`; `clone($url, $dir, \%opt)` (`depth`) -> `''`. Each takes `show`: git writes its progress and summary to the terminal; with `quiet` too, only its errors.
- `remote_refs($remote, \@refs, \%opt)` -> array ref: the given full refs the remote holds, in the order given, asked in one `ls-remote`; it takes no `show` (its output is read). An unreachable remote fails.

## Tests
Run: `aapp test git`

- `t/core/git/repo.t::test_paths_in_checkout_and_worktree` -> top level, git dir and common dir are right in the main checkout and in a linked worktree
- `t/core/git/repo.t::test_init_repo` -> a repository made on the branch named, its paths answering at once
- `t/core/git/repo.t::test_failure_is_an_answer` -> outside a repository or on a missing ref the sub returns failure, never dies
- `t/core/git/repo.t::test_runner_keeps_callers_handles` -> git's output never reaches the caller's STDOUT/STDERR (pointed at a string, they stay open); a large stdin and stdout pass without blocking
- `t/core/git/repo.t::test_list_context_only` -> a sub called in scalar or void context dies naming the caller; a list call answers
- `t/core/git/config.t::test_config_round_trip` -> set, get, get all and unset of a key read back what was written; an unset key is no answer, not an error; a value moved by another process is read again with `fresh`
- `t/core/git/refs.t::test_refs_and_branches` -> current branch, ref exists, refs present, merge base and ancestry answer as git does
- `t/core/git/config.t::test_scope_reads_one_file` -> with a `scope`, only that file's settings answer; without it, every level
- `t/core/git/config.t::test_config_origin` -> a setting's effective value with its level and file; a `-c` value of the process answers with scope `command`; a key not set answers empty, no failure
- `t/core/git/refs.t::test_tags_and_unmerged_branches` -> no tag, then an annotated one made, found, not made twice and deleted; a branch not merged yet listed
- `t/core/git/refs.t::test_short_ids` -> the short id at the length asked, or git's default; a missing ref fails
- `t/core/git/history.t::test_notes_append` -> `append` adds a note where there is none and adds to one already there; another notes ref merged in by union
- `t/core/git/history.t::test_show_many_and_commit_reads` -> index and committed texts in one call, as UTF-8, missing names left out; a commit's paths and its object; the hashes that name no commit
- `t/core/git/index.t::test_diff_text` -> the index against HEAD, the work tree against the index or a revision, limited to paths; nothing differing is an empty diff
- `t/core/git/refs.t::test_update_delete_and_find_refs` -> a ref set, moved only from the right old value, deleted (a missing one too); the refs holding a commit; a remote's HEAD branch or none
- `t/core/git/history.t::test_log_reads` -> a full message; log lines by range, grep and paths, oldest first, of given commits in their order (`no_walk`), and with a patch and a date format; count, ahead and behind, and revs; same or different trees, whole or for paths; trailers as git reads them and one added; a note copied
- `t/core/git/index.t::test_index_reads_and_writes` -> changes or not (untracked and paths honoured); staged or not; unstage keeps the work tree; restore from HEAD; a file's blob id; untracked with the file kept; tracked or not; ignored or not; paths and changed lines between commits; a commit object with no branch moved
- `t/core/git/index.t::test_untrack_recursive` -> a tracked folder leaves the index and stays on disk, its files staged as removed; without `recursive` it fails and stays tracked; a path git does not track fails, or is passed over with `missing_ok`
- `t/core/git/tree.t::test_resets_and_conflicts` -> soft and hard resets; checkout of a commit, and a forced one putting the work tree back; conflicted paths none, then those a conflicting stash apply leaves
- `t/core/git/refs.t::test_branch_create_and_delete` -> a branch name checked; a branch is created at the given base and deleted
- `t/core/git/history.t::test_notes_add` -> a note is written to the given ref and read back
- `t/core/git/history.t::test_merge_own_files` -> a first commit's files, a rename's two paths; a clean merge has none, one with changes of its own names those; a missing commit fails; `revs` with `not`
- `t/core/git/index.t::test_write_tree` -> `HEAD`'s tree with nothing staged; what is staged and nothing else; an index with unmerged files fails
- `t/core/git/history.t::test_local_only` -> a branch's commits no remote-tracking ref holds, newest first; a missing branch is a failure
- `t/core/git/index.t::test_commit_lands_paths_and_message` -> a commit holds exactly the given paths and message, and returns its SHA
- `t/core/git/index.t::test_commit_without_hooks` -> a commit with hooks off runs no hook; with hooks on, the hook sees `env` and its refusal on stdout reaches `last_error`; `short` returns the short id; `sign => 0` commits where signing is on but cannot work; nothing to commit fails, or is done with `nothing_ok`; `nothing_ok` with `show` dies; `id => 0` returns no id
- `t/core/git/index.t::test_staged_and_changed_paths` -> staged and changed paths are listed in one call each, renames and deletions included
- `t/core/git/tree.t::test_stash_by_id` -> a named stash is pushed and applied back by its id, not by position; on a clean tree the answer is empty, even when an older entry carries the message
- `t/core/git/tree.t::test_merge_file_clean_and_conflict` -> `merge_file` merges three texts, clean or with labelled conflict markers, and tells clean, conflict and a git error apart
- `t/core/git/tree.t::test_squash_merge_rebase` -> squash, merge and rebase land the expected commits; a conflict returns failure and leaves no operation in progress
- `t/core/git/tree.t::test_rebase_keep_continue_abort` -> a rebase with `keep` waits at its conflict; continue stops at the next one with the same hash, or finishes and drops an emptied commit; abort puts the branch at its tip, and fails with no rebase in progress
- `t/core/git/tree.t::test_staged_markers` -> in a rebase and in a merge, only a file that conflicted and is staged with markers is listed, with its lines, from the staged content and not the disk; deleted, binary and never conflicting files are not
- `t/core/git/worktree.t::test_worktree_add_list_remove` -> a worktree is added on its branch, listed, and removed
- `t/core/git/worktree.t::test_kit_mounts_apart` -> `mount_orphan` creates and mounts an orphan branch on both git paths; `worktree_remove` refuses a kit mount, named relative to `dir` from another folder or through a link too; `mount_orphan` refuses a code branch; `worktree_list` tells the two kinds apart; a mount says how it was made (new orphan, already mounted, local branch)
- `t/core/git/remote.t::test_push_and_fetch` -> a bare repository made and added as a remote (not twice); a commit pushed to it is fetched back into a clone and pulled there; the upstream none, then the one the push set; a refused push returns failure
- `t/core/git/remote.t::test_remote_refs` -> `remote_refs` gives the one notes ref a remote holds, none for an empty remote, and fails for a path that is no repository
