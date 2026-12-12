# runner

`AAPP::Runner`: the CLI entry step under the `aapp` executable, the one dispatcher and the one result
renderer.

- **The trailing flags** (`read_flags(@args)`): `json` and `quiet` are taken from the end of the
  arguments only, in either order, each at most once (twice is refused); anywhere else they are ordinary
  arguments. It returns `(RETURN_OK, { args, json, quiet })` or `(RETURN_FAIL, $message)`. `json` sets
  `$global_json`; `quiet` sets `$global_quiet`, which `AAPP::Util::args_read` refuses for a command whose
  spec does not take it. Help is only `aapp help <command>`, `aapp -h` and `aapp --help`: a last `help` is
  an argument like any other, refused by a command that does not take it.
- **The result:** a command's `run` returns `{ rc, message, data, notices }`: `rc` a return number of
  `AAPP::Constants`, `message` the one line a person reads, `data` the command's own fields (a hash,
  ordered through `AAPP::JSON::set_key`), `notices` `[ level, section, text ]` items. A refusal is a
  result with its `rc` and `message`.
- **The renderer** (`render($command, $result)`), after the command returns:
  - text: the message (`NOTICE` on success, `ERROR` on failure) and each notice (`WARN` for a warning,
    `INFO` otherwise) through `AAPP::Logger::print_msg`; under `quiet` the info lines are left out;
  - JSON: one document on stdout (`AAPP::JSON::result_document`): the envelope with the command's
    fields at the top level, or `message` for a command without fields of its own; on failure the error
    document (`AAPP::JSON::error_document`), with the message also on stderr. A refusal ending
    `see 'aapp help <verb>'` has the error code `usage`.
- **The dispatcher** (`delegate($namespace, $label, \@words, @args)`): reads one word, loads its module
  and calls its `run`. A noun given without a word answers the one advisory (`advisory($noun, @words)`),
  `aapp <noun> <word>: <its words>; see 'aapp help <noun>'`, exit 0; an unknown word is refused as a
  result, naming the known words. `aapp bogus json` prints the error document.
- **Only a result:** `finish` renders what a command returns; anything but a result hash is a defect of
  the command, refused with an `[ ERROR ]` naming it, exit 1.
- **A declared stream:** a command module with a `stream` sub returning true streams its own protocol
  while it runs (`aapp test`, TAP): under `json` that output goes to stderr, so stdout holds the one
  result document rendered at the end.
- **The alias table** (`lib/aliases.tsv`, beside `lib/verbs.tsv`): one line per alias,
  `alias<TAB>canonical<TAB>reason`, `#` lines are comments. `alias_table($path)` reads it and refuses a
  line without three fields or a reason, or naming an unknown canonical command. `canonical_name($word)`
  is the one lookup the dispatcher and the `aapp` entry use: a command with its module first, then the
  table, which forwards; else `(RETURN_FAIL, "Unknown command '<word>'…")`.
- **#280:** `AAPP::Logger::print_msg` writes through a UTF-8 layer on STDOUT and STDERR, so a message with
  non-ASCII text prints without a `Wide character` warning, in a library call as in a command.

## Tests
Run: `aapp test runner`

- `t/core/runner.t::test_flags_from_the_end` -> `json`, `quiet`, `json quiet` and `quiet json` at the end set the flags
- `t/core/runner.t::test_flag_not_last_is_an_argument` -> `json` or `quiet` before another argument reaches the command as an argument
- `t/core/runner.t::test_flag_twice_refused` -> `json json` is refused
- `t/core/runner.t::test_render_text` -> a result prints its message and its notices; under `quiet` the info lines are left out
- `t/core/runner.t::test_render_json_fields_top_level` -> under `json` the envelope holds the command's fields at the top level, or `message`
- `t/core/runner.t::test_render_failure_error_document` -> a failed result prints the error document on stdout and its message on stderr; a failed result with fields of its own adds them after `error`
- `t/core/runner.t::test_unknown_word_json_error_document` -> `aapp bogus json` prints the error document
- `t/core/runner.t::test_bare_noun_answers_advisory` -> `delegate` with no word returns `aapp issue <word>: <words>; see 'aapp help issue'`, rc OK, nothing else printed
- `t/core/runner.t::test_last_help_is_an_argument` -> `aapp hooks list help` is refused naming `help`, ending `see 'aapp help hooks'`, nothing run; `aapp -h` and `aapp --help` print the catalog
- `t/core/runner.t::test_alias_forwards_to_canonical` -> a fixture table line `old	status	renamed` makes `old` run `status`; a canonical name is found before the table
- `t/core/runner.t::test_alias_table_lines_need_reason` -> a line without a reason, or naming an unknown canonical name, fails the table check; the kit's own table passes
- `t/core/runner.t::test_declared_stream_to_stderr_under_json` -> a command that declares a stream prints it to stderr under `json`, and stdout holds one object
- `t/core/runner.t::test_bare_number_refused` -> a command returning a bare number is refused naming it, exit 1
- `t/core/runner.t::test_print_msg_non_ascii_no_warning` -> an `[ ERROR ]` line with an emoji and accented letters prints without a warning
