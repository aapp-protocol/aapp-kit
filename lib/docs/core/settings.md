# settings

`AAPP::Settings` (`lib/AAPP/Settings.pm`): the one table of the `aapp.*` settings, each with its place, its type
and its default. `AAPP::Config` asks it which level counts, `AAPP::ConfigWriter` where a value belongs and
whether it is one the setting takes.

- **The place:**
    - `guarded`: on a system install the system `main.conf` alone; on a home install as `either`
    - `either`: the system's or the user's `main.conf`, else git config
    - `project`: git config alone; a `main.conf` that sets it is refused
- **The type:** `boolean` (`true` or `false`), `number` (whole, some with a smallest value), `words` (one of a list
  in `AAPP::Constants`), `text` (one line). A text with fixed words of its own is checked by its reader.
- **`find($key)`:** the setting, with `aapp.` or without it, in any case; undef for an unknown key. A companion's
  and a plan state's name is part of the key and kept as written.
- **`check($key [, $value])`:** `(RETURN_OK, $setting)`, or `(RETURN_FAIL, $message)` naming the key and what it takes.
- **`is_guarded($key)`, `in_main_conf($key)`:** 1 or 0.

## Tests
Run: `aapp test settings`

- `t/core/settings.t::test_table_covers_every_key` -> the table and the configuration reference name the same keys, none twice; every `aapp.*` key the code quotes is in the table
- `t/core/settings.t::test_value_types` -> each type takes its values and refuses others, naming the key and what it takes; an unknown key is refused; the case of a key does not count, but in the name of a companion
