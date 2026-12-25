# aapp_lib

## Tests
Run: `aapp test aapp_lib`

- `t/core/aapp_lib.t::test_aapp_os_branches` -> `aapp_os` maps each `uname -s` (and WSL's `/proc/version`) to linux, wsl, darwin, windows, bsd or unknown
- `t/core/aapp_lib.t::test_pickup_entry_split` -> `pickup_entry_split` splits a pickup line into title and text at the first `: ` outside backticks, with or without the checkbox
- `t/core/aapp_lib.t::test_state_parses_nothing` -> none of the subs that left `AAPP::State` (P-229: header values and facts, the type and group readers, the path lists and sections, the ledger lines and claims, the settings readers, the plan id allocators, the issue text store, `state_file`, the file cache, `is_shared_doc`, the plan resolver, `_view`) is defined there, and it keeps no plan copy or file cache
