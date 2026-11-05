# pickup <word> [args]

## Ingress
- `list [<n> | all] [category <cat>] [older-than <N>d] [sort age] [json]`: list ideas
- `categories [json]`: scan sort/ and list categories and idea counts
- `add "<title>" "<file>" "<description>"`: append new idea with today's date
- `add stdin [json]`: add idea(s) via strict stdin JSON (optional content written to file)
- `edit "<key>" "<new title>" "<file>" "<description>"`: edit idea by exact title or fingerprint-guarded 1-based index
- `delete "<key>"`: remove idea and unlink detail file
- `draft "<key>" [plan <slug> | issue <sev> <type>]`: promotion bridge to plan or issue
- `commit "<msg>"`: validate manual edits to pickup.md and commit

## Preconditions
- Inside a Git repository whose `.plans/` exists

## Failure modes
- unknown subcommand -> exit 1, error naming known words
- malformed line in pickup.md during commit -> exit 1, error naming line number
- title exceeding `aapp.pickupTitleMax` -> exit 1
- duplicate title on add or edit -> exit 1
- index addressing with modified pickup.md (fingerprint mismatch) -> exit 1
- stdin non-JSON input -> exit 1, strict JSON error
- traversal path in file -> exit 1, traversal prohibited

## Effects (happy path)
- mutates `.plans/pickup.md` and related detail files under `.plans/pickup/`
- commits changes in `.plans/` worktree with atomic lifecycle commits
- emits `pre-pickup` (gate) and `post-pickup` (observer) hook events

## Exit
- 0 on success, 1 on refusal or validation error

## Tests
Run: `t/test-run verb pickup`

- `t/verb/pickup.t::test_list_empty_and_populated` -> listing open ideas displays relative age and category
- `t/verb/pickup.t::test_add_cli_and_stdin` -> adding via positional CLI and stdin JSON appends 4-field line and writes content file
- `t/verb/pickup.t::test_edit_and_delete` -> editing fields and deleting with detail file unlinking
- `t/verb/pickup.t::test_fingerprint_guard` -> index addressing refuses when pickup.md has changed since last listing
- `t/verb/pickup.t::test_categories_discovery` -> categories scans sort/ directory and aggregates counts
- `t/verb/pickup.t::test_draft_promotion_to_plan` -> draft promotes idea to new plan blueprint atomically
- `t/verb/pickup.t::test_draft_promotion_to_issue` -> draft promotes idea to new issue in ISSUES.md atomically
- `t/verb/pickup.t::test_pickup_commit_validation` -> pickup commit validates all 4 fields before committing manual edits
