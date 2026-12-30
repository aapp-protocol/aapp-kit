# hooks list | hooks events | hooks test <event> [ <plan-id> ] | hooks add [ <path> event <event> [ timeout <seconds> ] [ mode <mode> | local ] ] | hooks remove <path> event <event>

## Ingress
- Two registries hold hooks, each line five columns, `event<TAB>path<TAB>sha256:<hash><TAB>timeout<TAB>mode`:
    - **the machine's** runs them: `hooks/<repository>.tsv` in the user's settings folder, on a system install in the system's (`AAPP::Hook::registry_file`); linked worktrees share it
    - **the team's**, `.agents/hooks/registry.tsv` in git, runs nothing; `hooks add` registers from it
- `hooks list` (no arguments): the hooks of the machine's registry with their mode, timeout and state, and the hook samples the kit ships
- `hooks events` (no arguments): the lifecycle events catalog: gates, action delegates, observers
- `hooks test <event> [ <plan-id> ]`: runs the event's handlers as a dry run
    - `<event>` (target, one): an event of the catalog (`AAPP::Hook::events`), refused otherwise
    - `<plan-id>` (target, optional): a plan id (`AAPP::Util::plan_number`), passed as `plan_id` and in `AAPP_PLAN_ID`
- `hooks add <path> event <event> [ timeout <seconds> ] [ mode <mode> | local ]`: registers a script, or registers it again after a change
    - `<path>` (target, one): the script, from the current folder or as it is registered; it must be executable
    - `event <event>`: an event of the catalog; needed with a path
    - `timeout <seconds>` (optional): a whole number of seconds, 1 or more; default 10
    - `mode <mode>` (optional): one of `gate notify` (`AAPP::Hook::MODES`); default `notify` for a `post-*` event and `on-pickup`, else `gate` (`AAPP::Hook::default_mode`)
    - `local` (token, in place of `mode`): a hook of one's own, on this machine only; it observes and never stops a step. The script may lie outside the project. No `on-*` event but `on-pickup`
- `hooks add` alone: registers the hooks of the team's registry that this machine lacks or has with another hash, timeout or mode
- `hooks remove <path> event <event>`: takes the hook out of both registries; a `local` one off this machine only
- `aapp hooks` alone answers `aapp hooks <word>: <its words>; see 'aapp help hooks'` and changes nothing; an unknown word is refused, naming the words
- `json` and `quiet` are read from the end; any other argument refuses the command before any write
- configuration keys read: `aapp.allowLocalHooks` (default `true`): with `false` the `local` hooks stay registered and do not run; on a system install only the system `main.conf` sets it

## Preconditions
- Inside a Git repository
- `add` and `remove` with a path: the `.agents` worktree is mounted, but for a `local` hook
- On a system install `add` and `remove` are run by root, with `sudo` or without; `sudo` is refused for every other word
- During a plugin step, `hooks list` and `hooks events` run; the other words are refused

## Failure modes
- an argument the command's spec does not name -> exit 1, the argument named, ending `see 'aapp help hooks'`
- `hooks test`, `add` or `remove` naming an event outside the catalog -> exit 1, naming the event
- `hooks test` where a gate handler refused -> exit 1, `Hook execution failed or rejected '<event>'.`, the handlers in the result
- `hooks add` or `remove` with a path and no event -> exit 1; `add` with an option and no path -> exit 1
- `hooks add` with a timeout that is not a whole number above 0, a mode outside `gate notify`, or `mode` beside `local` -> exit 1
- `hooks add` of a script that is missing, not executable or, without `local`, outside the project -> exit 1
- `hooks add … local` for an `on-*` event other than `on-pickup`, or with `aapp.allowLocalHooks` `false` -> exit 1, naming the reason or the setting
- `hooks add` alone without a team's registry -> exit 1, naming the form with a path; with a script that is missing or has not the team's hash -> exit 1, each named, nothing registered
- `hooks remove` of a hook in neither registry -> exit 1
- `.agents` not mounted, or `.agents/hooks/registry.tsv` with uncommitted edits -> exit 1
- a registry with a malformed line -> exit 1, naming the file and the line
- on a system install: another user than root -> exit 1, with the full line to run; a missing `hooks` folder -> exit 1, naming `aapp upgrade`
- the machine's registry cannot be written after the team's was committed -> exit 1, naming the command that does the rest
- a refusal writes nothing, but for that last one
- an `aapp` in a git hook of a `.plans` commit that needs a file or lock another command holds -> refused at once, `Not waited for: this command runs in a git hook of a .plans commit`; run it again after the commit

## Effects (happy path)
- `list`: the list as text: the machine's registry by its path, each hook with `VALID`, `INERT SAMPLE`, `MISSING`, `NOT EXECUTABLE` or `SHA MISMATCH`; with none registered, the catalog. Result: `registry`, `hooks` (each `event`, `path`, `mode`, `timeout`, `state`), `local_disabled`, `samples` (`dir`, `location`, `names`, `url`)
- `events`: the catalog as text. Result: `groups` (each `key`, `title`, `events` (each `event`, `description`))
- `test`: dispatches the event with `"dry_run": true` in its data and `AAPP_DRY_RUN=1` in each handler's environment; only `hooks test` sets them. A handler on a dry run changes nothing, says what it would do and exits as it would for real. The handlers print as they run (stderr under `json`); a warning step says a handler that ignores `dry_run` acts for real, so the result is a warning. Result: `event`, `plan_id`, `handlers` (each `handler`, `source`, `mode`, `status`)
- `add` with a path: takes the script's SHA-256, writes its line in the team's registry and commits that in `.agents` (`rules(agents): …`, with the script when it lies there, and nothing else; no git hook judges the kit's own commit), then writes the machine's. A line of the same script and event is replaced. A script on the code branch that is not committed as it is on disk gives a warning. Result: `registered` (each `event`, `path`, `sha256`, `timeout`, `mode`), `committed`
- `add` alone and `add … local`: the machine's registry only, no commit
- `remove`: takes the line out of the team's registry, when it is there, and commits; then out of the machine's. The script stays. Result: `removed` (each `event`, `path`, …), `committed`
- on a system install the project's part runs as the owner of the project's `.git`, with that user's home, and the machine's registry is written by a process of the user `aapp`, mode 0644; root runs no git
- a script is compared with its hash before each run: a changed one does not run until it is added again, and refuses the step (a `local` one only warns)
- git's own hooks (`.githooks/post-commit` and the others) are not in the registry; one that runs for a commit in `.plans` may run `aapp`:
    - `post-commit`: an `aapp` that commits in `.plans` works, and so does a plain `git commit`; both commits land. The `aapp` borrows the locks of the command that commits and never waits
    - `pre-commit`, `commit-msg`: do not commit there. The hook's commit lands, git refuses the outer one (`cannot lock ref 'HEAD'`), and the hook's file stays staged until `git -C .plans reset -q`
    - a command left running in the background queues like any other once the outer command has ended
    - the hook's commit runs the hook again: guard it with a variable of your own

## Exit
- 0 on success (a warning included)
- 1 on a refusal or a handler's refusal under `test`

## Tests
Run: `aapp test verb hooks`

- `t/verb/hooks.t::test_hooks_bare_advisory` -> `aapp hooks` answers the advisory, naming its words, and exits 0
- `t/verb/hooks.t::test_hooks_list_states` -> the machine's registry by its path, its hooks with mode (`local` too), timeout and state, and the samples; under `json` one document, `timeout` a number
- `t/verb/hooks.t::test_hooks_test_sets_dry_run` -> the handler reads `"dry_run": true` on stdin and `AAPP_DRY_RUN=1` in its environment; the command says a handler that ignores it acts for real
- `t/verb/hooks.t::test_hooks_test_unknown_event_refused` -> an event outside the catalog is refused by its check
- `t/verb/hooks.t::test_hooks_status_switch_events` -> `post-implemented` and `post-reopened` are in the catalog: `hooks test` runs them and `hooks list` shows them
- `t/verb/hooks.t::test_hooks_add` -> the line in both registries has the script's hash and the defaults; adding again replaces it; each wrong argument or script, an unmounted `.agents` and a registry with uncommitted edits refuse, writing nothing; a script in `.agents` is in the commit with the line, and nothing else is, with `aapp.aiAttribution` `strict` too; an uncommitted one on the code branch gives a warning
- `t/verb/hooks.t::test_hooks_add_in_linked_worktree` -> from a linked worktree a script in `.agents` is registered in the same registry, and runs there
- `t/verb/hooks.t::test_hooks_add_local` -> the line is in the machine's registry only and nothing is committed, with `.agents` unmounted too; a script outside the project and `on-pickup` are taken; any other `on-*` event, `mode` beside `local`, a script that is not executable, and `aapp.allowLocalHooks` `false` refuse
- `t/verb/hooks.t::test_hooks_remove` -> only that line goes, from both registries; a `local` one without a commit; one gone from the team's already leaves the machine's without a commit; one in neither refuses
- `t/verb/hooks.t::test_hooks_add_from_team` -> a missing and a changed hook are registered, without a commit; a script with another hash refuses them all; without a team's registry it refuses, naming the form with a path
- `t/verb/hooks.t::test_hooks_add_on_system_install` -> refused for another user than root, with the full line to run; as root, with and without a caller, the project's part runs as the project's owner and the registry is written as `aapp`, mode 0644, root running no git; a missing `hooks` folder refuses, naming `aapp upgrade`
