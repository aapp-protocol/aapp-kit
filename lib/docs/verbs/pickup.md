# pickup list [ <n> | all ] [ category <cat> ] [ older-than <N>d ] [ sort age ] [ search <text> [ search <text> ]... ] | categories | add [ file <path> ] "<title>" "<description>" | add stdin | edit <key> [ file <path> ] "<title>" "<description>" | delete <key> | draft <key> [ plan <slug> | issue <sev> <type> ] | commit "<msg>"

## Ingress
- `aapp pickup` alone answers `aapp pickup <word>: <its words>; see 'aapp help pickup'` and lists nothing
- `list [ <n> | all ] [ category <cat> ] [ older-than <N>d ] [ sort age ] [ search <text> [ search <text> ]... ]`: list ideas (20 by default); `search` keeps the ideas whose title or description holds every text given, in any case
- `categories`: scan `sort/` and list the categories with their idea counts
- `add [ file <path> ] "<title>" "<description>"`: append a new idea with today's date; `file` names its detail file under `.plans/pickup/`
- `add stdin`: add one idea or several from strict JSON on stdin (an object or a list of objects: `title`, `description`, optional `file`, `category`, `date`, `content`; `content` is written to the file)
- `edit <key> [ file <path> ] "<title>" "<description>"`: replace an idea's title and description; `file` replaces its file (`file none` removes it and its detail file); without `file` the file stays
- `delete <key>`: remove the idea, then its detail file once the commit lands (a refused commit keeps both)
- `draft <key> [ plan <slug> | issue <sev> <type> ]`: promote the idea to a plan (the slug from its title by default) or an issue, removing its line, in one commit; a plan's idea with a detail file gets a local copy, `pickup/P<n>-<slug>-rfc<ext>`, named in the plan
- `commit "<msg>"`: check hand edits of `pickup.md` and commit them; files under `.plans/pickup/` are never part of it
- `<key>`: the idea's exact title, or its 1-based index from the last `list` (refused when `pickup.md` changed since)
- `<sev>`: one of `ISSUE_SEVERITIES` (`Critical`, `High`, `Medium`, `Low`), exactly as written; `<type>`: one of the project's `aapp.issueTypes` (default `CORE`), exactly as written (`AAPP::Util::allow_list`)

## Preconditions
- Inside a Git repository whose `.plans/` exists

## Failure modes
- an argument the command does not take, a missing or extra text -> exit 1, ending `see 'aapp help pickup'`
- unknown subcommand -> exit 1, error naming known words
- malformed line in pickup.md during commit -> exit 1, error naming line number
- `commit` with `pickup.md` unchanged -> exit 1, `Nothing to commit: .plans/pickup.md has no changes.`
- title exceeding `aapp.pickupTitleMax` -> exit 1
- duplicate title on add or edit -> exit 1
- index addressing with modified pickup.md (fingerprint mismatch) -> exit 1
- stdin non-JSON input -> exit 1, strict JSON error
- traversal path in file -> exit 1, traversal prohibited
- a severity or type not on its list, in other letters included -> exit 1 before any write, naming the list

## Effects (happy path)
- mutates `.plans/pickup.md` and related detail files under `.plans/pickup/`; the commits hold `pickup.md` (and the plan or ledgers a `draft` writes), never a file under `.plans/pickup/`, which stays local
- commits in the `.plans/` worktree, one commit per command, subjects `pickup(add): <title>` (`pickup(add): <n> ideas` for several), `pickup(edit): <title>`, `pickup(delete): <title>`, `pickup(draft): P-<n> <slug>` or `pickup(draft): #<n> <title>`, `pickup(commit): <msg>`
- answers through the result renderer; with `json` the fields after the envelope: `list` `total`, `shown`, `fingerprint`, `items`; `categories` `total`, `categories`; `add` `commit`, `ideas`; `edit` and `delete` `commit`, `idea`; `draft` `commit`, `idea`, `plan`, `issue`; `commit` `commit`, `paths` (`docs/reference/08-output-json.md`)
- emits `pre-pickup` (gate), `on-pickup` (action delegate, notify by default) and `post-pickup` (observer) hook events
- `on-pickup` runs before every command's commit of `pickup.md` and before `list`: the lines its handlers bring in join the command's commit; on `list` they are committed alone as `pickup(pull): <n> ideas`. A failing handler, or lines `pickup commit`'s checks refuse, put `pickup.md` back with one warning; the command goes on

## Exit
- 0 on success, 1 on refusal or validation error

## Tests
Run: `aapp test verb pickup`

- `t/verb/pickup.t::test_list_empty_and_populated` -> listing open ideas displays relative age and category; `list json` is the `pickup list` document
- `t/verb/pickup.t::test_bare_pickup_advisory` -> `aapp pickup` alone answers the advisory and lists nothing; `aapp pickup list` lists
- `t/verb/pickup.t::test_list_search_keyword` -> `search <text>` keeps the ideas holding every text given; a bare word is refused
- `t/verb/pickup.t::test_add_file_keyword_texts_last` -> `file <path>` before title and description; three texts are refused; the subject is `pickup(add): …`
- `t/verb/pickup.t::test_add_cli_and_stdin` -> adding with title and description writes an empty file cell; stdin JSON appends 4-field lines and writes content files; a duplicate title is refused
- `t/verb/pickup.t::test_edit_key_file_texts_last` -> `<key>`, then `file`, then title and description; the subject is `pickup(edit): …`
- `t/verb/pickup.t::test_edit_and_delete` -> editing title and description keeps the file; deleting removes the line
- `t/verb/pickup.t::test_fingerprint_guard` -> index addressing refuses when pickup.md has changed since last listing
- `t/verb/pickup.t::test_categories_discovery` -> categories scans sort/ directory and aggregates counts
- `t/verb/pickup.t::test_draft_promotion_to_plan` -> draft promotes idea to new plan blueprint atomically
- `t/verb/pickup.t::test_draft_subject` -> the subject is `pickup(draft): P-<n> <slug>`
- `t/verb/pickup.t::test_draft_promotion_to_issue` -> draft promotes idea to new issue in ISSUES.md atomically
- `t/verb/pickup.t::test_draft_issue_fields_from_lists` -> a severity or type in other letters is refused before any write, naming its list; a type of `aapp.issueTypes` is stored as the list writes it
- `t/verb/pickup.t::test_delete_subject` -> the subject is `pickup(delete): …`
- `t/verb/pickup.t::test_commit_subject` -> the subject is `pickup(commit): …`
- `t/verb/pickup.t::test_pickup_commit_validation` -> pickup commit validates all 4 fields before committing manual edits
- `t/verb/pickup.t::test_draft_detail_file_stays_local` -> a plan drafted from an idea with a detail file commits; the copy beside it stays untracked
- `t/verb/pickup.t::test_delete_detail_file_after_commit` -> a refused delete commit keeps the idea and its detail file; a delete commits `pickup.md` alone, then removes the file
- `t/verb/pickup.t::test_commit_leaves_pickup_folder` -> `pickup commit` commits `pickup.md` alone, a changed tracked file under `pickup/` left out; that change alone is nothing to commit
- `t/verb/pickup.t::test_on_pickup_lines_join_the_commit` -> an `on-pickup` handler's lines join the command's own commit (`pickup(add): …`) with the added idea
- `t/verb/pickup.t::test_on_pickup_on_list_commits_pull` -> `pickup list` runs `on-pickup` first; its lines are committed alone as `pickup(pull): <n> ideas` and listed
- `t/verb/pickup.t::test_on_pickup_bad_line_restored` -> a line from `on-pickup` that fails pickup commit's checks puts `pickup.md` back with one warning naming the line; the local idea is committed
- `t/verb/pickup.t::test_on_pickup_failure_never_blocks` -> a failing `on-pickup` handler puts `pickup.md` back with one warning naming it; the command goes on and commits the local idea
