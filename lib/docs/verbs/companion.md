# companion add <name> ( <path> [ worktree ] | <url> ) [ track ] [ parent <parent-name> ] | companion list | companion status [ <name> ] | companion push <name> | companion remove <name> [ force ]

## Ingress
- `companion add <name> ( <path> [ worktree ] | <url> ) [ track ] [ parent <parent-name> ]`:
    - `<path>` of an AAPP repository (it has `.plans` and `.agents`): hosts it as a linked worktree at `.workspace/companion/<name>` of this repository's primary checkout, whatever folder the command runs in; `worktree` changes nothing. A `<path>` that is itself a worktree of such a repository hosts that repository
    - `<path>` of any other repository: registers it where it is, or with `worktree` creates a worktree under `.workspace/companion/<name>`
    - `<url>` (`https://`, `ssh://`, `git@`): cloned into `.workspace/companion/<name>`
    - `track` (token): also records the link, names only, under `## Companions` in this repository's `.agents/PROJECT.MD`, and for an AAPP repository in the companion's too
    - `parent <parent-name>` (keyword, an AAPP repository only): the name the companion knows this repository by; default the primary checkout's folder name, lowercased, every other character than `a-z0-9_-` a `-`
- `companion list` (no arguments): every registered companion with its topology mode, active branch and path
- `companion status [ <name> ]`: offline status metrics (branch, dirty count, ahead/behind, last fetch) of one companion or all
- `companion push <name>`: delegates push to the companion's upstream branch
- `companion remove <name> [ force ]`: unlinks a checkout without deleting its directory; removes a worktree or clone (guarded against unpushed or uncommitted work unless `force`)
- `<name>` (target) and `<parent-name>`: lowercase letters, digits, `-` and `_` (`^[a-z0-9_-]+$`), refused otherwise; `<path>` and `<url>` (target) refuse only an empty argument
- `aapp companion` alone answers `aapp companion <word>: <its words>; see 'aapp help companion'` and changes nothing; an unknown word is refused, naming the words
- `json` and `quiet` are read from the end; any other argument refuses the command before any write
- reads config: `aapp.companion.<name>.path`, `.mode` and `.root`; in the companion `aapp.companionParent.<parent-name>.path` and `aapp.devBranch`
- reads: companion git directory, refs, and working trees

## Preconditions
- Inside a Git repository
- `add`: the name must not be registered already, unless the folder it names is gone
- `add <path>`: path must be a valid Git repository
- `add <path>` of an AAPP repository: it has a development branch (its `aapp.devBranch`, else its remote's HEAD, `main` or `master`), and is not hosted here already
- `track`, and `remove` of a tracked companion: each `.agents/PROJECT.MD` it writes exists and has no uncommitted edits
- `push <name>`: companion must be clean (`dirty == 0`) and have an upstream tracking branch configured

## Failure modes
- an argument the command's spec does not name (a third value after `add`, any argument after `list`) -> exit 1, the argument named, ending `see 'aapp help companion'`
- invalid companion name -> exit 1, `<name> '<name>' is not accepted`
- duplicate companion name -> exit 1, naming the existing path
- non-git path -> exit 1, `is not a valid Git repository`
- `add` of an AAPP repository, every refusal before any change (exit 1):
    - it is this repository, or already hosted here -> naming the folder
    - `<parent-name>` is another parent's there, whose folder still exists -> naming that parent's path and `parent <parent-name>`
    - its branch `companion/<parent-name>` has diverged from its development branch -> naming both
    - no development branch
- `add`: a step fails after the worktree is made (a kit link, a setting, a `PROJECT.MD` commit) -> exit 1; the worktree, a branch it made, the settings and the `PROJECT.MD` lines are taken back
- `parent` for a repository without the kit -> exit 1
- `track` or a tracked `remove` with uncommitted edits in a `.agents/PROJECT.MD` -> exit 1 before any change, naming the file
- `status`, `push` or `remove` of an unregistered name -> exit 1, `Companion '<name>' not found`
- push while dirty or without upstream branch -> exit 1, naming which
- remove worktree/clone with uncommitted or unpushed commits without force -> exit 1, naming `aapp companion remove <name> force`; for a hosted AAPP repository the commits counted are those its development branch does not hold
- remove a hosted AAPP repository's folder when its primary checkout is gone, without force -> exit 1 (its work cannot be checked)

## Effects (happy path)
- `add` checkout: records path and mode in `.git/config`
- `add` of an AAPP repository (mode `worktree`):
    - its branch `companion/<parent-name>` is cut from its development branch, never from what is checked out there; an existing one is fast-forwarded when it is behind, kept when it holds work of its own
    - `.plans`, `.agents`, `.githooks` and `.claude` of its primary checkout are linked into the worktree, so its own hooks and guard run there
    - here: `aapp.companion.<name>.path`, `.mode`, `.root` (its primary checkout); there: `aapp.companionParent.<parent-name>.path`
    - with `track`: `* **Companion:** <name>` here and `* **Companion Parent:** <parent-name>` there, one commit `rules(agents): …` of `PROJECT.MD` alone in each `.agents`; no path, remote or plan is written
- `add` worktree of another repository: creates `.workspace/companion/<name>` via `git worktree add`, records path/mode
- `add` clone: clones into `.workspace/companion/<name>`, records path/mode. Result of `add`: `name`, `mode`, `path`
- `add` and `remove` leave `aapp.allowPath` as it is: the write guard finds a companion by its path and asks the companion's own guard. One without a guard is open on a home install; on a system install only when its folder is in the system's `aapp.allowPath`
- `list`: one line per companion. Result: `companions` (each `name`, `mode`, `branch`, `path`)
- `status`: reports metrics without network access, one line per companion; ahead and behind count against the upstream, for a hosted AAPP repository against its development branch. Result: `companions` (each `name`, `mode`, `path`, `missing`, `branch`, `ahead`, `behind`, `dirty`, `fetched`)
- `push`: executes `git -C <path> push` to upstream. Result: `name`, `mode`, `path`
- `remove`: a companion's line in this repository's `.agents/PROJECT.MD`, and for a hosted one the parent's line in the companion's, is removed and committed; an empty `## Companions` section goes with it
- `remove` of a hosted AAPP repository: the worktree and the settings on both sides go; its branch `companion/<parent-name>` is deleted when its development branch holds all of it, else (`force`) kept and named. It works when the folder is already gone
- `remove` checkout: unlinks git config; preserves directory contents
- `remove` worktree/clone: prunes worktree or deletes clone directory, unlinks config. Result of `remove`: `name`, `mode`, `path`, `kept`
- `post-companion-<word>` hooks (observers) after the change; events `companion.<word>`

## Exit
- 0 on success
- 1 on a refusal or a git failure

## Tests
Run: `aapp test verb companion`

- `t/verb/companion.t::test_companion_add_checkout_validates_repo` -> registers existing repo
- `t/verb/companion.t::test_companion_add_worktree_non_aapp` -> worktree mode creates worktree for non-AAPP repo
- `t/verb/companion.t::test_companion_writes_no_allow_path` -> `add` and `remove` leave `aapp.allowPath` as it is; a companion's guard decides an edit in it, and one without a guard is open
- `t/verb/companion.t::test_companion_add_hosts_aapp_repo` -> a plain `add` of an AAPP repository, run from a subfolder, hosts it under the primary checkout on `companion/<parent-name>` cut from its development branch, the kit linked, both work trees clean, both repositories' settings written; a second `add` of it is refused
- `t/verb/companion.t::test_companion_hosted_branch_reused` -> an existing `companion/<parent-name>` behind the development branch is fast-forwarded; a diverged one is refused with nothing made or recorded and the branch as it was
- `t/verb/companion.t::test_companion_parent_name_collision` -> the parent's name is its folder's, normalized; a name another parent holds is refused, `parent <parent-name>` gives another; `parent` with a repository without the kit is refused
- `t/verb/companion.t::test_companion_add_rolls_back` -> a kit link that cannot be made leaves no worktree, branch or setting on either side
- `t/verb/companion.t::test_companion_track_project_md` -> `track` writes and commits the names in both `PROJECT.MD` files, a plain repository's in the parent's alone; uncommitted edits there refuse `add` and `remove`; `remove` restores both files
- `t/verb/companion.t::test_companion_remove_hosted_unlanded` -> commits the development branch does not hold are counted alone and refuse `remove`; `force` keeps the branch and names it
- `t/verb/companion.t::test_companion_missing_folder_recovers` -> with the hosted folder gone `add` takes the registration over, and `remove` cleans both sides; a project that was moved takes its companion back under the same name
- `t/verb/companion.t::test_companion_user_flow` -> `add`, `freeze-start` in the hosted folder (a plan worktree under the companion's primary checkout with `aapp.planWorktrees off`), the companion's guard deciding a write there asked from the parent, `commit`, `done` on its development branch, `remove` without `force`
- `t/verb/companion.t::test_companion_status_offline_metrics` -> status reports dirty count, ahead/behind without network access
- `t/verb/companion.t::test_companion_push_bounded` -> push delegates to git -C push, refusing dirty copy or unconfigured upstream
- `t/verb/companion.t::test_companion_remove_checkout_unlinks_only` -> remove on checkout preserves directory and unregisters config
- `t/verb/companion.t::test_companion_remove_worktree_guards_unpushed` -> remove on worktree refuses unpushed commits unless force specified
- `t/verb/companion.t::test_companion_guard_delegation_aapp` -> the companion's own guard decides a write in the hosted worktree and in the companion's primary checkout
- `t/verb/companion.t::test_companion_guard_follows_links` -> a link into an AAPP companion is decided by the companion's plan; a companion's link that leads out of it is denied
- `t/verb/companion.t::test_add_path_or_url` -> a path (its result naming mode and path), a path with `worktree` and a URL are added; a third value is refused
- `t/verb/companion.t::test_companion_list_and_bare_advisory` -> `companion list` lists the added companions; a bare `aapp companion` answers the advisory
