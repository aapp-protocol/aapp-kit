# test_repo

## Tests
Run: `t/test-run test_repo`

- `t/core/test_repo.t::test_branches_and_remotes` -> the prepared repository is on `develop`, `module/auth` and `third/other` are cut from C0, and origin holds `develop` and `remote-only/dev`, which is no local branch
- `t/core/test_repo.t::test_pools_and_shared_docs` -> every source pool has its files under `src/`, the shared docs exist and the code checkout is clean
- `t/core/test_repo.t::test_seeds_the_plans` -> the 36 seeded plans are the only files in `.plans/current/`, each with its id, status and Target Files and no template placeholder, a group carrying its Amendments Ledger, with group, member, blocked, issue, closes, hotfix and TDD fields as the schema gives them, and group P-56 with two code members and a new ARCHITECTURE.md and CODEMAP.md section
- `t/core/test_repo.t::test_seeds_issues_and_queue` -> issues #2..#8 are active and #1 archived, #3 blocks P-21 and #2 is queued at Normal, and the counters give #9 and P-34
- `t/core/test_repo.t::test_matrix_in_sync_and_plans_committed` -> `aapp matrix check` finds the matrix in sync, its Roadmap empty and every plan it links seeded, and the plans worktree is committed in one seed commit
- `t/core/test_repo.t::test_settings_and_log` -> the E0 settings are set and the kit log `.git/aapp.log` records events
- `t/core/test_repo.t::test_seeds_one_pool_only` -> a repository built for one pool holds only that pool's source files, plans, issues and queue lines, #1 archived and the matrix in sync; an unknown pool is refused, naming the pools
- `t/core/test_repo.t::test_companions_and_edges` -> comp-non-aapp is a plain repository, comp-aapp has the kit, edges/non_repo lies in no repository and edges/empty_ledgers is a repository without ledgers
