# plan_resolver

## Tests
Run: `aapp test plan_resolver`

- `t/core/plan_resolver.t::test_resolve_exact_path_and_filename` -> `resolve_plan_path` takes a relative path or a bare file name in `current/` as given
- `t/core/plan_resolver.t::test_resolve_numeric_id_forms` -> `P-13`, `p-13`, `P13`, `13` and zero-padded forms resolve to plan 13
- `t/core/plan_resolver.t::test_resolve_slug_substring` -> a slug substring resolves to its plan
- `t/core/plan_resolver.t::test_resolve_refuses_issue_reference` -> `#13` is refused as an issue reference, suggesting `P-13`
- `t/core/plan_resolver.t::test_resolve_refuses_empty_query_on_transitions` -> an empty query is refused for `freeze` and `done`
- `t/core/plan_resolver.t::test_resolve_refuses_unreadable_plan` -> a plan that cannot be read is refused with Doc's message, before anything else reads it
- `t/core/plan_resolver.t::test_mini_plans_are_not_plans` -> a `fix-<num>.md` mini plan is neither resolved as a plan nor checked by pair 4
- `t/core/plan_resolver.t::test_plan_counter_peek_and_allocate` -> `get_next_plan_id` peeks without changing `aapp.planId` (P-1 when unset); `allocate_plan_id` hands it out and advances it; a corrupt counter is refused and left as it is
- `t/core/plan_resolver.t::test_normalize_plan_id` -> `normalize_plan_id` accepts `P-42` and `42` and refuses anything else
- `t/core/plan_resolver.t::test_plan_id_provider` -> an `aapp-planid` provider receives the `plan.allocate` envelope and its id (string or integer) is used, the counter ratcheting past it; plain text, a malformed id or a failing provider is fatal, with its error shown and no local fallback
- `t/core/plan_resolver.t::test_pair4_plan_id_integrity` -> pair 4 passes unique plan ids and refuses a duplicate
- `t/core/plan_resolver.t::test_pair5_self_protection` -> pair 5 refuses a plan targeting a self-protected path
- `t/core/plan_resolver.t::test_pair6_recorded_sha_integrity` -> pair 6 refuses a commit in the archive ledger or the changelog that the repository does not hold
- `t/core/plan_resolver.t::test_pair7_counts_implemented_plans` -> pair 7 counts a `🏁 Implemented` plan as in flight: a code file it shares with a plan in development is refused
- `t/core/plan_resolver.t::test_pair7_matches_patterns` -> pair 7 refuses a path under another plan's pattern, naming the path, and a folder that holds the pattern; a pattern beside another path and a shared docs folder pass
- `t/core/plan_resolver.t::test_pair7_shared_docs_exempt` -> pair 7 lets plans share shared docs with a notice and refuses a shared code file; `AAPP::Paths::is_shared_doc` tells them apart
- `t/core/plan_resolver.t::test_pair8_issue_id_integrity` -> pair 8 refuses an issue id used twice in the active ledger or in the archive, naming it
- `t/core/plan_resolver.t::test_planning_health_overall` -> `check_planning_health` passes consistent ledgers and refuses an issue id found in both the active ledger and the archive
- `t/core/plan_resolver.t::test_release_bundles_resolved_and_seeded` -> a plan in a release bundle resolves by id (`release` scope) and slug (`all` scope) through its release ledger, not in the `done` scope, and its archived issues count for the issue seed
- `t/core/plan_resolver.t::test_resolve_done_scope_through_the_ledger` -> the `done` scope finds a plan by its archive ledger row: by id (`P-7`, `p7`, `7`), by slug (stem, file name, part of the stem); a file in `done/` no row lists is not found; a row whose file is missing is refused, naming the row and the ledger; a ledger the module refuses is refused, naming it
- `t/core/plan_resolver.t::test_resolve_aborted_scope` -> the `aborted` scope finds a plan by its aborted ledger row, by id and by slug; the `done` scope and `current/` do not
- `t/core/plan_resolver.t::test_resolve_release_newest_first` -> the `release` scope searches each release's ledger newest first by version (`v1.10.0` before `v1.9.0`)
- `t/core/plan_resolver.t::test_resolve_all_scope_order` -> the `all` scope searches `current/` first, then `done`, `aborted` and `release`; a plan found nowhere is not found, naming every scope searched and no plan file
- `t/core/plan_resolver.t::test_resolve_not_found_messages` -> an id above the last one drafted (`aapp.planId` set) says `No plan P-<n>: the last plan drafted is P-<m>.`; unset, an id in range, a bare number or a slug names the scope searched: `No plan P-<n> in current/.`, `No plan '<slug>' in done/.`; no message lists plan files (P-236)
