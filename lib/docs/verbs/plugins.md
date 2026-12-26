# plugins list

## Ingress
- `plugins list` (no arguments): the kit's reserved plugins (from the kit's `lib/plugins.tsv`) with their state, your own plugins in `.agents/skills/`, and the plugin samples the kit ships
- `aapp plugins` alone answers `aapp plugins <word>: list; see 'aapp help plugins'` and changes nothing; an unknown word is refused, naming the words
- `json` and `quiet` are read from the end; any other argument refuses the command
- configuration keys read: each kit plugin's counter setting (its fallback, shown when the plugin is not active)
- `aapp <plugin-name> …` runs an installed plugin; it is no word of this noun

## Preconditions
- Inside a Git repository
- The kit's plugin registry `lib/plugins.tsv` is present

## Failure modes
- any argument after `list` -> exit 1, the argument named, ending `see 'aapp help plugins'`
- the kit's `lib/plugins.tsv` missing -> exit 1, `Kit plugin registry missing`, naming the file and `aapp install`

## Effects (happy path)
- `list`: the list as text: Kit Plugins (`ACTIVE`, `CONFIGURED BUT NOT EXECUTABLE`, `RESERVED`, `NOT INSTALLED`, with a sample or a counter's fallback setting), then Your Plugins (a reserved `aapp-` prefix warned), then the samples. Writes nothing. Result: `skills`, `kit` (each `name`, `role`, `state`, `path`, `planned`, `installed`, `sample_location`, `counter`, `counter_value`), `own` (each `name`, `path`, `reserved_prefix`), `samples` (`dir`, `location`, `names`, `url`)

## Exit
- 0 on success
- 1 on a refusal or a missing kit registry

## Tests
Run: `aapp test verb plugins`

- `t/verb/plugins.t::test_plugins_list` -> the kit's reserved plugins, your own and the samples; under `json` one document, a counter's set value a number (`counter_value`)
- `t/verb/plugins.t::test_plugins_bare_advisory` -> `aapp plugins` answers the advisory, exit 0
