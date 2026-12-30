# runner

`AAPP::Runner`: the CLI entry step under the `aapp` executable, the one dispatcher and the one result
renderer.

- **The trailing flags** (`read_flags(@args)`): `json` and `quiet` are taken from the end of the
  arguments only, in either order, each at most once (twice is refused); anywhere else they are ordinary
  arguments. It returns `(RETURN_OK, { args, json, quiet })` or `(RETURN_FAIL, $message)`. `json` sets
  `$global_json`; `quiet` sets `$global_quiet`, which `AAPP::Util::args_read` refuses for a command whose
  spec does not take it. Help is only `aapp help <command>`, `aapp -h` and `aapp --help`: a last `help` is
  an argument like any other, refused by a command that does not take it.
- **The run's settings** (`set_flags`): the verbosity, `aapp.verbosity` (`0` or `1`, default `1`; any
  other value refuses the command naming it), or `0` under `quiet`; under `json` every message line goes
  to stderr. The dispatcher names the command running in each line, its words joined by `:`
  (`plan:freeze`, `aapp` before a word is read).
- **The one message line** (`AAPP::Logger::print_msg($rc, $message, $level)`): the only function that
  prints and logs a message, `[ TAG ] [ <command> ] <message>`. The tag comes from the rc: `ERROR` for
  `RETURN_FAIL`, `RETURN_ERROR`, `RETURN_DENY` and `RETURN_NOT_FOUND`, `WARN` for `RETURN_WARN` (exit 0:
  the step went on, with a warning), `NOTICE` at level 0 and `INFO` at level 1 for `RETURN_OK`. Level 0
  is a command's final message, level 1 a step's; at verbosity 0 only level 0 is printed and logged.
  `ERROR` and `WARN` go to stderr, `NOTICE` and `INFO` to stdout. The log line (`event_telemetry.md`) is
  time, repository, user and process, then the printed line, without emoji, written once. An undeclared rc or level is a defect: it
  dies.
- **A message's text** is plain after the line's tag and command: it holds no icon, and it does not
  start with a prefix repeating the command, the hook or the outcome (`[Done Refusal]`, `[Plan]`); a
  prefix naming a step inside the command may lead it (`[Integrate]`, `[Test Gate]`). Views keep their
  icons.
- **The result:** a command's `run` returns `{ rc, message, data, view }`: `rc` a return number of
  `AAPP::Constants`, `message` the final message a person reads, `data` the command's own fields (a hash,
  ordered through `AAPP::JSON::set_key`), `view` the lines of what it shows (a board, a table, a help
  page), when it shows one. A refusal is a result with its `rc` and `message`. A command that went on
  after a step's warning returns `RETURN_WARN`.
- **The renderer** (`render($command, $result)`), after the command returns:
  - text: the view as it is, no tag, then the message at level 0 through `print_msg`;
  - JSON: one document on stdout (`AAPP::JSON::result_document`): the envelope, its `state` from the rc
    (`notice`, or `warning` for `RETURN_WARN`), with the command's fields at the top level, or `message`
    for a command without fields of its own; on failure the error document
    (`AAPP::JSON::error_document`, `state` `error`), with the message also on stderr. The view is left
    out. A refusal ending `see 'aapp help <verb>'` has the error code `usage`.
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
- **A question to a person** (`AAPP::Logger`): `terminal()` is the one check whether a person can answer
  on standard input (1 or 0). `ask($question, @view)` prints the view lines, then the question as given,
  untagged, on stdout (stderr under `json`), at any verbosity, and reads one line: `(RETURN_OK, $answer)`
  trimmed, `''` at end of input; without a terminal `(RETURN_FAIL, '')`, nothing printed or read. Nothing
  is logged: the question supplies a parameter, and the command logs its outcome. `confirm($question,
  $default, @view)` appends the hint, the default's letter capitalised (` [y/N] `, ` [Y/n] `), and answers
  `(RETURN_OK, 1 | 0)`: `y`/`Y` is 1, `n`/`N` is 0, a bare Enter the default, anything else 0.

## Tests
Run: `aapp test runner`

- `t/core/runner.t::test_flags_from_the_end` -> `json`, `quiet`, `json quiet` and `quiet json` at the end set the flags
- `t/core/runner.t::test_flag_not_last_is_an_argument` -> `json` or `quiet` before another argument reaches the command as an argument
- `t/core/runner.t::test_flag_twice_refused` -> `json json` is refused
- `t/core/runner.t::test_render_text` -> a result prints its view, then its message at level 0, at either verbosity; a refusal on stderr
- `t/core/runner.t::test_tag_from_rc` -> `print_msg` prints `ERROR` for `RETURN_FAIL`, `RETURN_ERROR`, `RETURN_DENY` and `RETURN_NOT_FOUND`, `WARN` for `RETURN_WARN`, `NOTICE` for `RETURN_OK` at level 0 and `INFO` at level 1; `RETURN_WARN` exits 0
- `t/core/runner.t::test_line_names_command` -> a line reads `[ NOTICE ] [ demo:freeze ] <text>` while `demo freeze` runs, and a hook's refusal names the hook
- `t/core/runner.t::test_log_line_time_then_line` -> with `aapp.logFile` set the log line is time, repository, user and process, then the printed line; a message is logged once
- `t/core/runner.t::test_verbosity_levels` -> at `aapp.verbosity` 0 only level 0 is printed and logged, at 1 both levels; unset is 1; another value is refused
- `t/core/runner.t::test_quiet_is_verbosity_zero` -> a trailing `quiet` prints the final message and no step line, whatever `aapp.verbosity` says
- `t/core/runner.t::test_json_step_lines_to_stderr` -> under `json` the step lines, a warning among them, are on stderr and stdout holds one document
- `t/core/runner.t::test_render_prints_view` -> a result's `view` is printed as it is in text mode and left out under `json`
- `t/core/runner.t::test_one_printer_scan` -> no print to STDOUT or STDERR and no tag string in a `print_msg` call in `lib/` or `aapp` outside `AAPP::Logger`, `AAPP::Runner`, `AAPP::Signals` and `AAPP::Tests`
- `t/core/runner.t::test_render_json_fields_top_level` -> under `json` the envelope holds the command's fields at the top level, or `message`
- `t/core/runner.t::test_render_failure_error_document` -> a failed result prints the error document on stdout and no copy of its message on stderr; a failed result with fields of its own adds them after `error`
- `t/core/runner.t::test_unknown_word_json_error_document` -> `aapp bogus json` prints the error document
- `t/core/runner.t::test_bare_noun_answers_advisory` -> `delegate` with no word returns `aapp issue <word>: <words>; see 'aapp help issue'`, rc OK, nothing else printed
- `t/core/runner.t::test_last_help_is_an_argument` -> `aapp hooks list help` is refused naming `help`, ending `see 'aapp help hooks'`, nothing run; `aapp -h` and `aapp --help` print the catalog
- `t/core/runner.t::test_alias_forwards_to_canonical` -> a fixture table line `old	status	renamed` makes `old` run `status`; a canonical name is found before the table
- `t/core/runner.t::test_alias_table_lines_need_reason` -> a line without a reason, or naming an unknown canonical name, fails the table check; the kit's own table passes
- `t/core/runner.t::test_declared_stream_to_stderr_under_json` -> a command that declares a stream prints it to stderr under `json`, and stdout holds one object
- `t/core/runner.t::test_bare_number_refused` -> a command returning a bare number is refused naming it, exit 1
- `t/core/runner.t::test_print_msg_non_ascii_no_warning` -> `print_msg(RETURN_FAIL, $message, 0)` with an emoji and accented letters prints without a warning
- `t/core/runner.t::test_ask_prints_view_and_question` -> on a terminal `ask` prints the view lines, then the question, untagged on stdout, logs none of them, and returns the trimmed answer
- `t/core/runner.t::test_ask_without_terminal` -> without a terminal `ask` and `confirm` return `RETURN_FAIL`, print nothing and read nothing
- `t/core/runner.t::test_ask_under_json_to_stderr` -> under `json` the view and the question go to stderr and stdout holds no prompt
- `t/core/runner.t::test_ask_at_verbosity_zero` -> at verbosity 0 the view and question still print
- `t/core/runner.t::test_confirm_letters_and_default` -> the question ends ` [y/N] ` for default no and ` [Y/n] ` for default yes; `y`, `Y` and ` y ` are yes, `n` and `N` are no; a bare Enter takes the default; `yes` and `x` are no
- `t/core/runner.t::test_one_terminal_check` -> no `-t STDIN` in `lib/` or `aapp` outside `AAPP::Logger`
- `t/core/runner.t::test_messages_without_icons` -> no message literal in `lib/` or `aapp` (after `print_msg`'s rc, `hook_refuse`, `refusal`, `message =>` or a return number) holds an icon; a glyph before a status name or a road map heading name (`AAPP::Issue`'s template) is data
- `t/core/runner.t::test_messages_without_repeated_prefix` -> no string literal in `lib/` or `aapp` starts with a prefix made only of command words, hook names and outcome words, ending in an outcome word, starting with a hook name or `AAPP`, or naming a command, a hook or a subject the text names itself
