# release

## Tests
Run: `aapp test release`

- `t/core/release.t::test_version_forms` -> three- and two-segment versions, `v`-prefixed or with a suffix up to 30 characters, pass `check`; a bare number, a word or a longer suffix is refused
- `t/core/release.t::test_bump_tokens_from_last_tag` -> `patch`, `minor` and `major` bump the last release tag, two-segment tags included
- `t/core/release.t::test_phase_a_gates` -> `check` and a non-interactive run without `yes` create no tag; a dirty tree, a failing `aapp.testCommand` or a missing `CHANGELOG.md` refuses; `no-changelog` lifts the last
- `t/core/release.t::test_reachability_and_bundling` -> the commit a plan's archive row records must be an ancestor (`unverified` lifts it); the release tags, moves plans and the issue archive into `.plans/release/<tag>/` with its ledger and manifests, links it from the master ledger and rolls the changelog up under a fresh Unreleased
- `t/core/release.t::test_json_contract` -> `release 1.0.0 check json` prints one object, the tag, the version and the outcome at the top level; `release 1.0.0 json check` is refused, `json` not being last
- `t/core/release.t::test_version_or_bump_forms` -> `1.0`, `1.0.0`, `v1.0.0-rc.1`, `patch`, `minor`, `major` pass `AAPP::Runner::Release::version_or_bump`; anything else fails, silent
- `t/core/release.t::test_rollback_on_hook_failure` -> a failing on-release hook aborts the release, leaving no tag and no bundle
- `t/core/release.t::test_bundle_in_ledger_order` -> the release takes the archive ledger's plans in completion order (`P-100` before `P-10` when completed first); the release ledger takes each row's completion date and summary, and the manifest follows the order
- `t/core/release.t::test_plan_moved_out_keeps_its_link` -> a listed plan no longer in `done/` is released with a notice naming it, its release row keeping the archive row's link as written
- `t/core/release.t::test_done_plan_without_row_refused` -> a `done/` plan no archive row names refuses the release, naming it
