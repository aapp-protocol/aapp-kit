# miniplan

`AAPP::MiniPlan` (`lib/AAPP/MiniPlan.pm`): a mini plan is a temporary plan in `current/` with its own worktree, cut from the branch it lands on, that ends as one commit on that branch. Several may be open at once, each with its own names. Types: an issue fix (key: the issue's id body, `221`) and an amendment (key: the ledger owner and the request, `P111-R125`). The issue lane keeps its own rules (one fix at a time, the fix limits) and calls this module for the rest.

- `mini($type, $key)`: the names, all derived from type and key:

  | Type | Mini plan | Worktree | Branch | Label | Binding |
  |---|---|---|---|---|---|
  | `issue` | `current/fix-<n>.md` | `.workspace/fix-<n>` | `fix/<n>` | `#<n>` | `#<n>` |
  | `amendment` | `current/amend-<owner>-R<n>.md` | `.workspace/amend-<owner>-R<n>` | `amend/<owner>-R<n>` | `R<n> (P-<owner>)` | `amend-<owner>-R<n>` |
  | `amendment`, a correction (P-208) | `current/amend-<plan>-C<k>.md` | `.workspace/amend-<plan>-C<k>` | `amend/<plan>-C<k>` | `C<k> (P-<plan>)` | `amend-<plan>-C<k>` |

  An unknown type or an empty key gives undef. `what`, the word of its messages, is `fix` for an issue, `correction` for a C key, `amendment` for an R key; the `pre-done` payload's `type` is `miniplan` for an issue, else `what`; `retry` is `aapp commit request <n> "<msg>"` for both.
- `amendment($ledger_id, $record)`: the mini plan of a ledger line, the record as the ledger writes it (`R125`, `C1`); a bare number is a request (`amendment('P-111', 125)` is `amend-P111-R125`); the one place its key is made (P-130).
- `of_name($name_or_path)`: the mini plan a file name stands for; undef for any other name. `is_mini($name_or_path)`: the one matcher, of any type.
- `open_keys($plans_dir[, $type])`: the keys of the open mini plans of a type (all types without one), in name order.
- `binding_file($plans_dir, $binding)`: the mini plan a worktree's binding names, when its file is in `current/`.
- `write_file($file, \@head, $note, @entries)` / `entries($mini_plan)`: writes a mini plan (head lines, In Development, no commits, the note, the Target Files `'<path>'` or `"<path>\t<reason>"`) through a temporary file; reads its Target Files back from disk.
- `worktree($m, $from_branch, $label)` / `drop_worktree($worktree, $branch)`: the worktree on its branch, cut from the branch it lands on, with the kit links; removed with its links and branch.
- `open_plan($plans_dir, $m, $from_branch, $label, \@head, $note, @entries)`: opens a mini plan: its worktree cut from the branch it lands on, its file with `Base` and `Worktree` recorded, and its binding in the worktree; the caller commits the file. A failure leaves nothing behind (P-130, the `land-now` amendment, P-205).
- `discard($plans_dir, $m, $subject)`: its worktree and branch when recorded, and its file, dropped in one plans commit.
- `changes($mini_plan, $target)` / `undeclared($mini_plan, $target, @also_known)`: the files it changed since it left its target (`CHANGELOG.md` not counted); those neither its Target Files nor `@also_known` name.
- `squash(...)` / `land($m, $mini_plan, $target, $subject, $entry)`: under the target's integration lock, its branch is rebased when the target moved (`AAPP::Rebase`), squashed into one commit with the subject given, the target fast-forwarded, the worktree and branch dropped. A refusal leaves both unchanged and names `$m`'s label, branch, worktree and retry command.

The hooks read mini plans on every call; `AAPP::Plan`, `AAPP::Rebase` and `AAPP::CommitEngine` are loaded only by the subs that land or commit.

## Tests
Run: `aapp test miniplan`

- `t/core/miniplan.t::test_names_per_kind` -> an issue and an amendment get their file, worktree, branch, label and binding; a name maps back to its mini plan; an unknown kind or an empty key gives none
- `t/core/miniplan.t::test_amendment_mini_plan_c_key` -> `amendment('P-152', 'C1')` names `amend-P152-C1`, label `C1 (P-152)`, `what` `correction`, its hint `aapp commit request 1 "<msg>"`; `of_name` reads it back; `amendment('P-111', 125)` and `amendment('P-111', 'R125')` both name `amend-P111-R125`, `what` `amendment` (P-208)
- `t/core/miniplan.t::test_matcher_knows_mini_plans_only` -> fix and amendment names match, with or without a folder; plan, register and look-alike names do not
- `t/core/miniplan.t::test_two_kinds_open_at_once` -> an issue fix and an amendment are open together, each in its own worktree on its own branch; each kind lists its own key and each binding finds its file
- `t/core/miniplan.t::test_open_plan_writes_and_binds` -> `open_plan` cuts the worktree from the branch it lands on, writes the file with its Base, Worktree and Target File, and binds the worktree to it (P-130)
- `t/core/miniplan.t::test_writer_writes_protocol_line` -> a miniplan and an amendment written by `write_file` carry `<!-- AAPP-PROTOCOL v<version> -->` after their doc header
- `t/core/miniplan.t::test_discard_drops_worktree_branch_and_file` -> discarding one mini plan removes its worktree, its branch and its file in one plans commit and leaves the other open
