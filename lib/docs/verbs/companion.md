# companion add <name> ( <path> [ worktree ] | <url> ) | companion list | companion status [ <name> ] | companion push <name> | companion remove <name> [ force ]

## Ingress
- `companion add <name> ( <path> [ worktree ] | <url> )`: registers an existing local checkout where it is, or with `worktree` creates a worktree under `.workspace/companion/<name>` for a non-AAPP repo; a URL (`https://`, `ssh://`, `git@`) is cloned into `.workspace/companion/<name>`
- `companion list` (no arguments): every registered companion with its topology mode, active branch and path
- `companion status [ <name> ]`: offline status metrics (branch, dirty count, ahead/behind, last fetch) of one companion or all
- `companion push <name>`: delegates push to the companion's upstream branch
- `companion remove <name> [ force ]`: unlinks a checkout without deleting its directory; removes a worktree or clone (guarded against unpushed or uncommitted work unless `force`)
- `<name>` (target): lowercase letters, digits, `-` and `_` (`^[a-z0-9_-]+$`), refused otherwise; `<path>` and `<url>` (target) refuse only an empty argument
- `aapp companion` alone answers `aapp companion <word>: <its words>; see 'aapp help companion'` and changes nothing; an unknown word is refused, naming the words
- `json` and `quiet` are read from the end; any other argument refuses the command before any write
- reads config: `aapp.companion.<name>.path`, `aapp.companion.<name>.mode`, `aapp.allowPath`
- reads: companion git directory, refs, and working trees

## Preconditions
- Inside a Git repository
- `add`: the name must not already exist
- `add <path>`: path must be a valid Git repository
- `add <path> worktree`: path must not be an AAPP repository (G2 refusal rule)
- `push <name>`: companion must be clean (`dirty == 0`) and have an upstream tracking branch configured

## Failure modes
- an argument the command's spec does not name (a third value after `add`, any argument after `list`) -> exit 1, the argument named, ending `see 'aapp help companion'`
- invalid companion name -> exit 1, `<name> '<name>' is not accepted`
- duplicate companion name -> exit 1, naming the existing path
- non-git path -> exit 1, `is not a valid Git repository`
- worktree mode on AAPP repository -> exit 1, G2 refusal naming `aapp start` and checkout mode
- `status`, `push` or `remove` of an unregistered name -> exit 1, `Companion '<name>' not found`
- push while dirty or without upstream branch -> exit 1, naming which
- remove worktree/clone with uncommitted or unpushed commits without force -> exit 1, naming `aapp companion remove <name> force`

## Effects (happy path)
- `add` checkout: records path and mode in `.git/config`, adds path to `aapp.allowPath`
- `add` worktree: creates `.workspace/companion/<name>` via `git worktree add`, records path/mode, adds to `aapp.allowPath`
- `add` clone: clones into `.workspace/companion/<name>`, records path/mode, adds to `aapp.allowPath`. Result of `add`: `name`, `mode`, `path`
- `list`: one line per companion. Result: `companions` (each `name`, `mode`, `branch`, `path`)
- `status`: reports metrics without network access, one line per companion. Result: `companions` (each `name`, `mode`, `path`, `missing`, `branch`, `ahead`, `behind`, `dirty`, `fetched`)
- `push`: executes `git -C <path> push` to upstream. Result: `name`, `mode`, `path`
- `remove` checkout: unlinks git config and allowlist; preserves directory contents
- `remove` worktree/clone: prunes worktree or deletes clone directory, unlinks config and allowlist. Result of `remove`: `name`, `mode`, `path`, `kept`
- `post-companion-<word>` hooks (observers) after the change; events `companion.<word>`

## Exit
- 0 on success
- 1 on a refusal or a git failure

## Tests
Run: `aapp test verb companion`

- `t/verb/companion.t::test_companion_add_checkout_validates_repo` -> registers existing repo and adds to allowlist
- `t/verb/companion.t::test_companion_add_worktree_non_aapp` -> worktree mode creates worktree for non-AAPP repo
- `t/verb/companion.t::test_companion_add_worktree_refuses_aapp_repo` -> worktree mode refuses AAPP repos per G2 with helpful guidance
- `t/verb/companion.t::test_companion_status_offline_metrics` -> status reports dirty count, ahead/behind without network access
- `t/verb/companion.t::test_companion_push_bounded` -> push delegates to git -C push, refusing dirty copy or unconfigured upstream
- `t/verb/companion.t::test_companion_remove_checkout_unlinks_only` -> remove on checkout preserves directory and unregisters config
- `t/verb/companion.t::test_companion_remove_worktree_guards_unpushed` -> remove on worktree refuses unpushed commits unless force specified
- `t/verb/companion.t::test_companion_guard_delegation_aapp` -> blast-radius-guard delegates check to companion AAPP guard per G1
- `t/verb/companion.t::test_add_path_or_url` -> a path (its result naming mode and path), a path with `worktree` and a URL are added; a third value is refused
- `t/verb/companion.t::test_companion_list_and_bare_advisory` -> `companion list` lists the added companions; a bare `aapp companion` answers the advisory
