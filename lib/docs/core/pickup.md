# pickup

## Tests
Run: `aapp test pickup`

- `t/core/pickup.t::test_parse_valid_lines` -> valid 4-field pickup lines parse correctly into checked, date, title, file, description, and category
- `t/core/pickup.t::test_parse_rejects_malformed` -> lines without checkbox, missing fields, or with fewer than three colons return undef
- `t/core/pickup.t::test_format_line` -> formatting from hashref or arguments produces canonical 4-field markdown line
- `t/core/pickup.t::test_path_traversal_guard` -> files with .. or leading slashes are rejected by validator and resolver
- `t/core/pickup.t::test_date_and_age_calculations` -> relative age formats today, 1d ago, Nd ago, and is_older_than filters by day threshold
- `t/core/pickup.t::test_category_discovery` -> scan_categories discovers subdirectories under sort/ and aggregates idea counts
- `t/core/pickup.t::test_writes_leased_on_a_fresh_read` -> `write_pickup`, the one writer of `pickup.md`, applies its change to the file as read now under its lease in `ledgers`: `remove_line` of an idea read earlier keeps a line another writer added meanwhile; a change that returns nothing writes nothing; the lease is released after the call
