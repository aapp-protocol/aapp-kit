# release

## Tests
Run: `aapp test release`

- `t/core/release.t::test_version_forms` -> three- and two-segment versions, `v`-prefixed or with a suffix up to 30 characters, pass `check`; a bare number, a word or a longer suffix is refused
- `t/core/release.t::test_bump_tokens_from_last_tag` -> `patch`, `minor` and `major` bump the last release tag, two-segment tags included
- `t/core/release.t::test_phase_a_gates` -> `check` and a non-interactive run without `yes` create no tag; a dirty tree, a failing `aapp.testCommand` or a missing `CHANGELOG.md` refuses; `no-changelog` lifts the last
- `t/core/release.t::test_reachability_and_bundling` -> a done plan's commits must be ancestors (`unverified` lifts it); the release tags, moves plans and the issue archive into `.plans/release/<tag>/` with its ledger and manifests, links it from the master ledger and rolls the changelog up under a fresh Unreleased
- `t/core/release.t::test_json_contract` -> `release 1.0.0 check json` prints one object, the tag, the version and the outcome at the top level; `release 1.0.0 json check` is refused, `json` not being last
- `t/core/release.t::test_version_or_bump_forms` -> `1.0`, `1.0.0`, `v1.0.0-rc.1`, `patch`, `minor`, `major` pass `AAPP::Runner::Release::version_or_bump`; anything else fails, silent
- `t/core/release.t::test_rollback_on_hook_failure` -> a failing on-release hook aborts the release, leaving no tag and no bundle
