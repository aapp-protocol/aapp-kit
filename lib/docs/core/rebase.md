# rebase

`AAPP::Rebase` (`lib/AAPP/Rebase.pm`): the one place that runs `git stash` and `git rebase` on a worktree. Callers pass the worktree, the parent and an id they already have (`P-118`, `fix-212`, `hotfix-212`).

- `set_aside($worktree, $id, @paths)`: the uncommitted and untracked work (only `@paths` when given) goes to a stash named `aapp-rebase-<id>-<UTC stamp>`, pushed under the named lock `stash`; its commit is read by that exact message and pinned by `refs/aapp/stash/<id>`. A clean worktree sets nothing aside. An id whose ref exists refuses, changing nothing.
- `put_back($worktree, $id[, $again])`: applies the pinned commit with `--index`, and without it when the index cannot be restored; on success, under the lock, drops the entry found by its commit id and deletes the ref. A conflict keeps the markers in the worktree, the stash and its ref, adds `refs/aapp/applied/<id>`, and names the files, the ref and `$again`. Called again, it refuses while a conflicted file holds a marker; once none does, it marks the files resolved (content kept) and drops the stash and both refs. No ref: nothing to do.
- `rebase_onto($worktree, $parent, $id[, $again[, { keep => 1 }]])`: refuses while a rebase is stopped in the worktree; does nothing when the branch holds the parent's tip; otherwise `set_aside`, `git rebase <parent>` (no `--autostash`), `put_back`. A rebase that stops is aborted, so the branch is at its tip again; the stopping commit and the conflicting files are named and the work is put back. With `keep` a conflict waits in the worktree instead, the work still set aside; the message names the worktree, the stopping commit, each file with the lines its conflicts open at (or that it holds no markers), and `$again` and `$again abort`.
- Both messages list, per file, the parent's commits on it since the fork (the merge base of the stopping commit and the parent), newest first, at most `REBASE_CLASH_COMMITS` (`AAPP::Constants`), then how many more.
- `resume($worktree, $parent, $id, $again)`: goes on with a waiting rebase, then `put_back`. Resolved means staged with no conflict marker left: it refuses while a file is unmerged, whether it holds markers or not, and then while the staged content of a file that conflicted holds one, naming its lines (`AAPP::Git::Tree::staged_markers`, P-266). The next conflict waits the same way; when git cannot go on for another reason its message is given and the rebase still waits.
- `give_up($worktree, $id, $again)`: undoes a waiting rebase, then `put_back`.
- `in_progress($worktree)`: whether `rebase-merge` or `rebase-apply` is in the worktree's git dir.

## Tests
Run: `aapp test rebase`

- `t/core/rebase.t::test_clean_worktree_sets_nothing_aside` -> a clean worktree behind its parent is rebased onto it; no stash is pushed and no ref kept
- `t/core/rebase.t::test_carries_unstaged_and_untracked_work` -> an unstaged change and an untracked file are back after the rebase; the stash and its ref are gone
- `t/core/rebase.t::test_kit_links_are_not_stashed` -> a kit link listed in `info/exclude` stays in the worktree when its work is set aside
- `t/core/rebase.t::test_other_sessions_stash_untouched` -> a stash another session pushed is neither applied nor dropped
- `t/core/rebase.t::test_kept_id_refuses_set_aside` -> a second set-aside for an id whose ref is kept refuses, naming the ref, and leaves the work in place
- `t/core/rebase.t::test_rebase_conflict_leaves_branch_and_work` -> a rebase that stops is undone: the branch at its tip, the stopping commit, the files and the parent's commits on them named, the work back, no rebase left in progress
- `t/core/rebase.t::test_kept_conflict_names_lines_and_commits` -> with `keep` the message names the worktree, the stopping commit, each file's marker lines (or that it has none), the parent's newest commits on it and how many more, and the commands that finish or undo
- `t/core/rebase.t::test_resume_refuses_unmerged_then_finishes` -> `resume` refuses while a file is unmerged, with markers or without; git's message is given when it cannot go on, the rebase still waiting; once staged the rebase ends and the work is back
- `t/core/rebase.t::test_resume_refuses_staged_markers` -> a file staged with its markers refuses, naming it and its lines; the rebase still waits and the branch is at its tip; once resolved it ends
- `t/core/rebase.t::test_give_up_restores_branch_and_work` -> `give_up` puts the branch at its tip and the work back, with no rebase in progress and no ref kept
- `t/core/rebase.t::test_unfinished_rebase_refused` -> a rebase already stopped in the worktree is seen and refused
- `t/core/rebase.t::test_index_falls_back_to_plain_apply` -> a staged change the index cannot take on the rebased file comes back by a plain apply
- `t/core/rebase.t::test_apply_conflict_keeps_markers_and_ref` -> a conflicting put-back keeps the markers on disk and the ref, and names the files, the ref and the finishing command
- `t/core/rebase.t::test_put_back_after_resolving_finishes` -> put_back again refuses while markers remain; once resolved it keeps the resolution, leaves no file in conflict and drops the stash and both refs
- `t/core/rebase.t::test_post_rewrite_refusal_names_commit_record` -> when `post-rewrite` cannot commit (dirty plan or `plans_commit` failure), its stderr names `aapp commit record` and does not tell the user to edit `* **Commits:**` by hand
