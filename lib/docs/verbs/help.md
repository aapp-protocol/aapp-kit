# help [ <verb> [ full ] ]

## Ingress
- no argument: the legend of the notation (the line `CHEATSHEET.md` carries, pointing to "How to read a command line" in `docs/reference/02-cli-commands-and-verbs.md`), then the catalog of verbs, grouped by tier, from `lib/verbs.tsv`
- `<verb>` (target, optional): a verb of the catalog, or an alias of one (`lib/aliases.tsv`); prints its forms and its arguments, from its contract in `lib/docs/verbs/`
- `full` (token, with a verb): prints the verb's whole contract (refusals, effects, exit codes, tests)
- `json`: one document: the envelope, then `legend` and `tiers` for the catalog, or `verb`, `synopsis`, `forms`, `full` and `text` (the lines unwrapped, without backticks) for a verb
- `aapp -h` and `aapp --help` are `aapp help` (aliases in `lib/aliases.tsv`); after a command, `help` is an argument like any other
- reads: `lib/verbs.tsv` and the contracts of the installed kit
- reads config: `aapp.statusOutputWidth` (the width the text wraps to)
- reads env: none

## Preconditions
- None: runs outside a Git repository too

## Failure modes
- `<verb>` is not in the catalog -> exit 1, refused by the target check, stderr names `aapp help`
- `full` without a verb -> exit 1
- `lib/verbs.tsv` is not found -> exit 1, stderr names `aapp install`
- the verb's contract file is missing -> exit 1, stderr names the file

## Effects (happy path)
- every line is wrapped to the output width (`aapp.statusOutputWidth`, not the terminal's); a longer word stays whole, and the catalog's examples are printed as they are
- `aapp help`: a description's further lines start under its first word (column 17)
- `aapp help <verb>`: each form of the contract's first line, once, starting in column 0, its further lines indented 4 spaces; then the contract's `## Ingress` lines, backticks and bold marks dropped; then a last line naming `aapp help <verb> full`
- `full`: the same, with every section of the contract after the first line, each heading printed as `<name>:`
- a verb without a contract: `aapp <verb> — <description>`
- `aapp help version`: the kit's version first (`aapp version <version>`, as `aapp version` prints it); `json` adds `kit_version`
- writes nothing

## Exit
- 0 on success
- 1 on an unknown verb or a missing catalog or contract

## Tests
Run: `aapp test verb help`

- `t/verb/help.t::test_catalog_starts_with_legend` -> `aapp help` prints the notation legend above the verbs, the same line as `CHEATSHEET.md`'s
- `t/verb/help.t::test_verb_text_wrapped_one_form_per_line` -> `aapp help issue` opens with each form once, starting in column 0; no line wider than the width, no backticks
- `t/verb/help.t::test_every_verb_fits_width` -> for every verb of `lib/verbs.tsv`, short and `full`, no line of several words is wider than the width
- `t/verb/help.t::test_catalog_wrapped` -> no line of `aapp help` is wider than the default width; at 60 each verb's whole description is wrapped under its first word
- `t/verb/help.t::test_help_json_document` -> `aapp help commit json` prints one object with the verb, its forms and the text unwrapped
- `t/verb/help.t::test_help_verb_is_short` -> `aapp help commit` opens with the contract's forms and prints each Ingress line as help renders them (wrapped, no backticks), and no `Failure modes` or `Tests` section
- `t/verb/help.t::test_help_names_full` -> the short form's last line names `aapp help commit full`
- `t/verb/help.t::test_help_verb_full` -> `aapp help commit full` opens with the forms and prints the whole contract rendered the same way
- `t/verb/help.t::test_help_unknown_verb` -> `aapp help nosuch` is refused by the verb catalog check, its message ending `see 'aapp help'`
