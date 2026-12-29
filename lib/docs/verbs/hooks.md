# hooks list | hooks events | hooks test <event> [ <plan-id> ] | hooks hash <path> [ event <event> ] [ timeout <seconds> ] [ mode <mode> ]

## Ingress
- `hooks list` (no arguments): the hooks in `.agents/skills/aapp-hooks/registry.tsv` with their mode, timeout and state, the local overrides in git config (`aapp.hook.<event>`), and the hook samples the kit ships
- `hooks events` (no arguments): the lifecycle events catalog: gates, action delegates, observers
- `hooks test <event> [ <plan-id> ]`: runs the event's handlers as a dry run
    - `<event>` (target, one): an event of the catalog (`AAPP::Hook::events`), refused otherwise
    - `<plan-id>` (target, optional): a plan id (`AAPP::Util::plan_number`), passed as `plan_id` and in `AAPP_PLAN_ID`
- `hooks hash <path> [ event <event> ] [ timeout <seconds> ] [ mode <mode> ]`: the five-column registry line of a handler
    - `<path>` (target, one): the handler file; only an empty argument is refused by the spec, the command checks the file
    - `event <event>` (optional): an event of the catalog; default `pre-freeze`
    - `timeout <seconds>` (optional): a whole number of seconds, 1 or more; default 10
    - `mode <mode>` (optional): one of `gate notify` (`AAPP::Hook::MODES`); default `notify` for a `post-*` event, else `gate` (`AAPP::Hook::default_mode`)
- `aapp hooks` alone answers `aapp hooks <word>: <its words>; see 'aapp help hooks'` and changes nothing; an unknown word is refused, naming the words
- `json` and `quiet` are read from the end; any other argument refuses the command before any write
- configuration keys read: `aapp.hook.<event>` (local overrides), `aapp.allowLocalHooks`

## Preconditions
- Inside a Git repository
- During a plugin step, `hooks list`, `hooks events` and `hooks hash` run; `hooks test` runs handlers and is refused

## Failure modes
- an argument the command's spec does not name (any argument after `list` or `events`, a bare value after `hash <path>`) -> exit 1, the argument named, ending `see 'aapp help hooks'`
- `hooks test` or `hooks hash` naming an event outside the catalog -> exit 1, naming the event
- `hooks hash` with a timeout that is not a whole number above 0 -> exit 1, naming the timeout
- `hooks hash` with a mode outside `gate notify` -> exit 1, `is not one of: gate, notify`
- `hooks hash` of a missing file -> exit 1, `File '<path>' does not exist.`
- `hooks test` where a gate handler refused -> exit 1, `Hook execution failed or rejected '<event>'.`, the handlers in the result
- an `aapp` in a git hook of a `.plans` commit that needs a file or lock another command holds -> refused at once, `Not waited for: this command runs in a git hook of a .plans commit`; run it again after the commit

## Effects (happy path)
- `list`: the list as text: each hook with `VALID`, `INERT SAMPLE`, `MISSING`, `NOT EXECUTABLE` or `SHA MISMATCH`; with none registered, the catalog. Result: `registry`, `hooks` (each `event`, `path`, `mode`, `timeout`, `state`), `local` (each `event`, `path`, `state`), `local_disabled`, `samples` (`dir`, `location`, `names`, `url`)
- `events`: the catalog as text. Result: `groups` (each `key`, `title`, `events` (each `event`, `description`))
- `test`: dispatches the event with `"dry_run": true` in its data and `AAPP_DRY_RUN=1` in each handler's environment; only `hooks test` sets them. A handler on a dry run changes nothing, says what it would do and exits as it would for real. The handlers print as they run (stderr under `json`); a warning step says a handler that ignores `dry_run` acts for real, so the result is a warning. Result: `event`, `plan_id`, `handlers` (each `handler`, `source`, `mode`, `status`)
- `hash`: prints the registry line alone on stdout, so `>> .agents/skills/aapp-hooks/registry.tsv` appends it; a handler that is not executable is a warning step on stderr naming `chmod +x`, and the result a warning. Writes nothing. Result: `event`, `path`, `sha256`, `timeout`, `mode`, `executable`, `line`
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
- `t/verb/hooks.t::test_hooks_list_states` -> registered hooks with mode, timeout and state, local overrides and samples; under `json` one document, `timeout` a number
- `t/verb/hooks.t::test_hooks_test_sets_dry_run` -> the handler reads `"dry_run": true` on stdin and `AAPP_DRY_RUN=1` in its environment; the command says a handler that ignores it acts for real
- `t/verb/hooks.t::test_hooks_test_unknown_event_refused` -> an event outside the catalog is refused by its check
- `t/verb/hooks.t::test_hooks_status_switch_events` -> `post-implemented` and `post-reopened` are in the catalog: `hooks test` runs them and `hooks list` shows them
- `t/verb/hooks.t::test_hooks_hash_keywords` -> `hash <path> event pre-freeze timeout 30 mode gate` prints the five-column line; positional values after the path are refused; a mode outside `gate notify` and a timeout of 0 are refused; `event post-done` without `mode` writes `notify`
