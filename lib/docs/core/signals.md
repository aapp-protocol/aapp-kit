# signals

`AAPP::Signals`: the kit's handlers for signals, Perl warnings and uncaught errors, and the cleanups an
interrupt runs. Every entry installs them with one call: `AAPP::Runner::run`, `AAPP::Tests::run_file` and
the `run` of each hook module, after `AAPP::Logger::hook_start`.

- **`install()`** sets HUP, TERM and INT to `cleanup`, and the `__WARN__` and `__DIE__` handlers.
- **A Perl warning** prints and logs through `AAPP::Logger::print_msg(RETURN_WARN, '[Perl::Warning] <text>', 0)`:
  `[ WARN   ] [ <command> ] [Perl::Warning] <text>` on stderr, at any verbosity, naming the command or the
  hook that runs. Perl turns the handler off while it runs, so a warning raised inside it prints as Perl
  prints it and does not loop.
- **An uncaught error** (`die` outside an `eval`): `die "AAPP: …\n"` and `die "System: …\n"` print as
  `[FATAL ERROR]:[AAPP] …` and `[FATAL ERROR]:[System] …`, anything else as `[FATAL ERROR]:[Perl] …`, with
  `(file: <file> line: <line>)` and, under `DEBUG_LEVEL >= 1`, the call stack. The line is printed with its
  own `[ FATAL  ]` tag on stderr, not through `print_msg` (the error may be Logger's own), and appended to
  the log, the stack in the same entry, when there is one; a log file that cannot be written adds a `WARN` line. The process
  exits with the exit code of `RETURN_ERROR`. A `die` inside an `eval` is left to the `eval`.
- **An interrupt** (HUP, TERM, INT) runs the cleanups, the last added first, empties the list, and exits
  with the exit code of `RETURN_ERROR`.
- **The cleanup list** is the module's own: `add_cleanup($code)` appends, `clear_cleanups()` empties.

## Tests
Run: `aapp test signals`

- `t/core/signals.t::test_warn_through_print_msg` -> after `install`, `warn "x\n"` prints `[ WARN   ] [ <command> ] [Perl::Warning] x` on stderr and logs it once, at verbosity 0 too
- `t/core/signals.t::test_warn_handler_no_loop` -> a warning raised inside the handler's own print does not call the handler again
- `t/core/signals.t::test_hook_warning_names_hook` -> a warning in a hook run (`hook_start('pre-commit')`, then `install`) names `pre-commit` and is logged
- `t/core/signals.t::test_die_prints_fatal_line` -> an uncaught `die "AAPP: x\n"` prints `[ FATAL  ] [FATAL ERROR]:[AAPP] x (file: … line: …)`, logs it and exits with `RETURN_ERROR`'s code
- `t/core/signals.t::test_interrupt_runs_cleanups` -> TERM runs the cleanups last-added first, then exits with `RETURN_ERROR`'s code
- `t/core/signals.t::test_cleanups_add_and_clear` -> `add_cleanup` appends, `clear_cleanups` empties; nothing outside `AAPP::Signals` names the list
- `t/core/signals.t::test_every_entry_installs` -> `AAPP::Runner::run`, `AAPP::Tests::run_file` and the six hook modules' `run` call `AAPP::Signals::install`; no `$SIG{__WARN__}` or `$SIG{__DIE__}` is set in `lib/` or `aapp` outside `AAPP::Signals`
