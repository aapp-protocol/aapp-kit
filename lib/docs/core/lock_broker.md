# lock_broker

## Tests
Run: `aapp test lock_broker`

- `t/core/lock_broker.t::test_lookup_by_identity_prefix` -> a file's line is found among many by its identity prefix (`1:1` not matching `1:10` or `1:100`), and a line parses back to its fields, identity first
- `t/core/lock_broker.t::test_list_guard_concurrent_changes` -> three processes changing one list at once under its guard all land, and the guard is removed
- `t/core/lock_broker.t::test_lock_grants_a_token` -> a free file gets a random token and one line: identity, token, size, holder PID and command
- `t/core/lock_broker.t::test_lock_waits_then_times_out_naming_holder` -> a second process waits with a notice and times out at its limit, naming the holder's PID and command
- `t/core/lock_broker.t::test_lock_reentrant_in_process` -> the holder's own `lock` returns its token at once, one line kept
- `t/core/lock_broker.t::test_stale_dead_holder_recovered` -> a line of a gone PID is stale: the recovery code runs on the file, the line is replaced and the lock granted
- `t/core/lock_broker.t::test_stale_reused_pid_recovered` -> a live PID with another start time is stale
- `t/core/lock_broker.t::test_stale_max_age_recovered` -> a line older than the maximum age is stale
- `t/core/lock_broker.t::test_live_holder_kept` -> a live holder within the age is never taken over and nothing is recovered
- `t/core/lock_broker.t::test_check_refuses_wrong_token_and_changed_state` -> a wrong token, a changed size and a changed mtime each fail `check`; `stamp` records the holder's write; the state test can be skipped for a lent lease
- `t/core/lock_broker.t::test_check_compares_content` -> the line holds the file's SHA-256 at lock (the start hash) and after the holder's last write; `stamp` keeps the start hash; other content with the same size and mtime fails `check`
- `t/core/lock_broker.t::test_release_by_identity_after_removal` -> `release` takes the identity and works after the file is gone; a wrong token releases nothing
- `t/core/lock_broker.t::test_refresh_resets_age` -> `refresh` moves the line's acquired time to now, for its own token only
- `t/core/lock_broker.t::test_access_denied_no_inode_or_list` -> a missing file, a file system without inodes and a list that cannot be guarded are each denied, saying why
