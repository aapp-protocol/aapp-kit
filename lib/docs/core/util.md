# util

`AAPP::Util`: the central helpers every module reuses, one implementation each.

- **`args_read($spec, @args)`** reads a command's arguments against its spec, the allow-list declared at
  the top of its runner, and prints nothing. It returns `(RETURN_OK, \%parsed)` or
  `(RETURN_FAIL, $message)`.
  - The spec: `verb` (the command's words, `issue log`), `targets` (in order, each `{ name, count, check }`),
    `keywords` (name => count), `tokens` (one-word tokens), `texts` (0, 1 or 2) and `quiet` (whether the
    command takes the `quiet` flag).
  - The counts, one set for targets and keywords: `one` (exactly one), `optional` (zero or one),
    `one-plus` (one or more), `optional-plus` (zero, one or more). Only the last target may be other than
    `one`; a spec that breaks this, or names another count, is refused.
  - A target's `check` is a code reference to the existing function of its kind, called silent (what it
    prints is dropped) with the argument. Its first value is true for an accepted target; a second value,
    when there is one, replaces the target (as `snake_word` gives the allowed spelling).
  - The reading: the targets first, each by its count; an optional or repeated target never takes a word
    of the spec, nor the arguments the texts need. Then keyword pairs and tokens in any order; a keyword
    takes the next argument as its value, whatever it says. An argument equal to a keyword or token is
    that word. The arguments left are the texts.
  - `\%parsed`: `targets` (in order; a list for a `-plus` one, `undef` for an optional one not given),
    `keywords` (a value, or a list for a `-plus` count; a keyword not given is absent), `tokens` (the set
    ones), `texts` (in order).
  - Refusals, each ending `see 'aapp help <verb>'`: an unknown argument; a target missing or refused by
    its check; a keyword without a value, with an empty one, given more often than its count allows, or
    required and missing; a keyword or token after a text; too many or too few texts, or an empty one;
    `quiet` (`$AAPP::Runner::global_quiet`) for a command whose spec does not take it.
- **`snake_word($given, $allowed, $max_len)`** accepts one snake word (`^[A-Za-z0-9_]+$`) of at most
  `$max_len` characters, matched regardless of case against `$allowed`, a list or a single text. It
  returns `(RETURN_OK, $spelling)` with the allowed value's own spelling, or `(RETURN_FAIL, $message)`.
- **`allow_list($given, $allowed)`** accepts only a value that is a member of the list `$allowed`, exactly
  as written: a hash lookup, with no pattern and no case folding. It returns `(RETURN_OK, $given)`, or
  `(RETURN_FAIL, $message)` naming the allowed values. Issue severity and type are checked by it (P-213).
- **`plan_number($item)`** gives the number of a plan from its id (`128`, `P-128`, `P128`, `p-128`,
  zero-padded) or its file name (`P128-slug.md`, with or without a folder); nothing for any other text.
  `AAPP::Plan::resolve_plan_path` reads a plan id through it.
- **`plan_sort(@items)`** sorts plans by their number as a number; ties, and items naming no plan (last),
  by their text.
- **`counter_peek($key, $label, $seeder)`** reads an id counter's git setting fresh (another process may
  have moved it): `(RETURN_OK, $n)`; unset, the seeder's answer (1 without one); a value that is not a
  whole number is `(RETURN_ERROR, $message)` naming how to reseed.
- **`counter_claim($key, $label, $seeder)`** gives the value `counter_peek` reads and stores the next one.
- **`counter_past($key, $n)`** moves a counter past an id a provider issued: it stores `$n + 1` when the
  counter is unset, not a whole number, or at most `$n`, so the local claim never gives that id again.
  `AAPP::Issue`'s issue ids and `AAPP::Plan`'s plan ids both count through these three.
- **File cache:** `file_lines($path)` gives a text file's lines (no newlines), read once per process as
  UTF-8 and kept in `%AAPP::Util::files`; undef when the file does not exist. `forget($path)` drops a
  file after a writer changed it, so its next read sees the change.

## Tests
Run: `aapp test util`

- `t/core/util.t::test_args_read_keywords_and_tokens` -> keyword pairs of each count and tokens in any order, then 0, 1 or 2 texts
- `t/core/util.t::test_args_read_targets_by_count` -> `one`, `optional`, `one-plus` and `optional-plus` targets read before the keywords, a list for a `-plus` one
- `t/core/util.t::test_args_read_target_check_refused` -> a target its check refuses is named in the refusal; the check is called silent; a check's second value replaces the target
- `t/core/util.t::test_args_read_spec_last_target_only` -> a spec with an `optional` or `-plus` target before another target is refused, as is an unknown count
- `t/core/util.t::test_args_read_keyword_takes_next` -> a keyword value equal to a token or keyword name stays the keyword's value
- `t/core/util.t::test_args_read_word_is_word` -> a lone argument equal to a token of the spec is the token, so a missing text is refused
- `t/core/util.t::test_args_read_unknown_refuses_all` -> one unknown argument refuses the whole command, with every other argument valid
- `t/core/util.t::test_args_read_refusals` -> keyword without value or with an empty one, a keyword more often than its count allows, missing required keyword, keyword or token after a text, too many or too few texts, an empty text, a missing target; each message ends `see 'aapp help <verb>'`
- `t/core/util.t::test_args_read_prints_nothing` -> a refusal returns `(RETURN_FAIL, $message)` and prints nothing
- `t/core/util.t::test_args_read_quiet_by_spec` -> `quiet` is refused unless the spec takes it
- `t/core/util.t::test_snake_word_list_and_text` -> a list and a single text are matched regardless of case; the allowed spelling is returned; a word off the list is refused naming the allowed ones
- `t/core/util.t::test_snake_word_refusals` -> a hyphen, a space, an empty value and a value over `$max_len` are refused
- `t/core/util.t::test_allow_list_exact` -> a member of the list is accepted and returned as given; another case, a space, a part, an empty or no value are refused, naming the allowed values
- `t/core/util.t::test_plan_number_bare` -> `128`, `P-128`, `P128`, `p128`, `P-0128` and `P128-slug.md` give 128; `#128`, `128x` and an empty value give none
- `t/core/util.t::test_counter_peek_and_claim` -> `counter_peek` reads a counter's setting (1 when unset, no seeder) and leaves it; `counter_claim` gives it and stores the next
- `t/core/util.t::test_counter_seed_and_refusal` -> an unset counter takes the seeder's first value; a setting that is not a whole number is refused and left as it is
- `t/core/util.t::test_counter_past` -> `counter_past` stores the id plus one when the counter is at most the id, unset or not a whole number, and leaves a higher counter
