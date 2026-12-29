# lease

`AAPP::Lease`: the one lease table over `AAPP::LockBroker`. A file is leased to one command from its
first write to its plans commit, so no command's uncommitted edits ride along in another's commit.

- **Domains:** `@DOMAINS` (`plans`, `ledgers`), each a lock list `<git common dir>/aapp-locker/<domain>`
  (`lease_list`); a domain outside the list dies, naming it. Plan files lease in `plans` (through
  `AAPP::Plan`'s five operations), ledger files in `ledgers`. In `plans`, a file outside a plans root's
  plan folders is free: no list guards it.
- **The table:** `lease($domain, $file)` (taken, or the one held; waits up to `aapp.lockWait`; a gone
  holder's file is recovered from git by `lease_recover`, under the `.plans` index lock), `lease_checked`, `lease_check` (the token
  holds the file, unchanged since the last stamp), `lease_stamp`, `lease_of` and `lease_held` (any
  domain, by identity, else by path), `lease_release` and `lease_drop`, `lease_files`. A lease keeps the
  file's bytes from its start (`snapshot_read`, written back by `snapshot_write`).
- **The commit gate:** `commit_leases` for `plans_commit`: every plan and ledger file among the paths held
  and unchanged since its holder's last write; unless approved, its start hash is the committed version's at
  its origin (`started_clean`). The commit releases the leases of every committed path, in any domain.
- **Hooks:** the envelope (`lease_records`, `lease_records_json`, `lease_records_parse`: records of a
  known domain) is lent with `leases_lend` (refreshed, the hook's timeout capped) and taken back with
  `leases_back`; an `aapp` a hook runs adopts it (`adopt_lent`) and checks a lent lease with
  `lent_alive`. `plans_commit` lends them to the git hooks of its commit the same way. A lent file is clean
  for the gate when it held its committed version as the loan was taken (`adopted`).
- **At exit:** `leases_end` restores every lease this process owns and no commit took to its snapshot,
  and releases it; a lent lease, or one a parent took, is left alone.

## Tests
Run: `aapp test lease`

- `t/core/lease.t::test_two_writers_land_in_separate_commits` -> a second writer waits for the first's commit; each commit holds only its own change, and both locks are released
- `t/core/lease.t::test_kit_commit_refuses_hand_edit` -> a kit commit of a plan that held an uncommitted hand edit when its lease was taken refuses, naming the file and `aapp plan commit`; nothing staged or committed
- `t/core/lease.t::test_failed_commit_leaves_nothing_staged` -> a plans commit that fails after staging (strict attribution without identity) leaves nothing staged in `.plans`
- `t/core/lease.t::test_kit_commit_refuses_hand_edited_ledger` -> a kit commit of a ledger file that held an uncommitted hand edit when its lease was taken refuses, naming the file and its channel (`aapp issue commit`, `aapp pickup commit`, else `git restore`); nothing committed, no lease left
- `t/core/lease.t::test_ledger_hand_edit_passes_its_commit_verb` -> `aapp issue commit` and `aapp pickup commit` commit their ledger's hand edit (approved); no lease left
- `t/core/lease.t::test_foreign_write_inside_lease_refused` -> a write by anything else during the lease refuses the holder's next write, naming the file
- `t/core/lease.t::test_end_restores_and_releases` -> a command dying after its write leaves the plan as before and its lock released
- `t/core/lease.t::test_recovery_waits_for_index` -> a gone holder's plan is restored once the `.plans` index lock is let go; at the limit a warning says it could not be, and the commit is refused as edited
- `t/core/lease.t::test_forked_child_leaves_parent_leases` -> a forked child that exits normally leaves its parent's write and lease standing
- `t/core/lease.t::test_two_domains_released_by_one_commit` -> a plan leased in `plans` and a ledger leased in `ledgers` are each held in their own list and released by the one commit holding both
- `t/core/lease.t::test_unknown_domain_dies` -> a domain outside `@DOMAINS` dies, naming it, the file untouched
