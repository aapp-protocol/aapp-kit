# review draft ( <id> | <slug> ) | review flag <id> [ file <path> ] "<finding>" | review fix <id> F<n> "<task>" | review fix done <id> F<n> | review fix decline <id> F<n> "<reason>" | review check <id>

## Ingress
- words (bare tokens, P-138); each reads its arguments through the one reader and answers through the result renderer (P-156), with `json` its document (`docs/reference/08-output-json.md`):
    - `draft <id>`: a design review of plan `<id>` (🟣 Under Review or 📝 Refining): writes its RFC, `.plans/pickup/scratch/review/p<n>-<slug>-rfc.md`, from the kit's `templates/documents/rfc-template.md` (`AAPP::Paths::template_path`); nothing is committed (`pickup/` is local and ignored)
    - `draft <slug>`: an RFC for a topic with no plan yet, `.plans/pickup/scratch/review/<slug>-rfc.md` (`<slug>` normalised as `aapp draft` does); its §1 quotes the open pickup line whose title normalises to `<slug>`, when there is one
    - `flag <id> [ file <path> ] "<finding>"`: an implementation review of plan `<id>` (⚡ In Development or 🏁 Implemented): appends finding `F<n>` to its `## 🔍 7. Implementation Review`; `file` names the file the finding is about
    - `fix <id> F<n> "<task>"`: the implementer's answer: appends `- [ ] F<n>: <task>` to `## 🧩 8. Review Fixes`; the finding becomes `planned`
    - `fix done <id> F<n>`: ticks the task; the finding becomes `done`
    - `fix decline <id> F<n> "<reason>"`: the finding becomes `declined: <reason>`; no task
    - `check <id>`: read only; any Status
    - no word: the advisory `aapp review <word>: draft, flag, fix, check; see 'aapp help review'`, exit 0
- `<id>`: `P-<N>`, bare `<N>`, the filename stem, or a slug prefix, as every plan verb takes it
- line formats:
    - finding: `- **F<n>** <date> · <reviewer> · ` + (`` `<path>` · `` inside the Target Files, `` `<path>` (outside targets: needs an amendment) · `` outside them, nothing without `file`; a folder or a pattern among the Target Files covers what it matches) + `<finding> — <state>`; `<state>` is `open`, `planned`, `done` or `declined: <reason>`; only the state ever changes
    - fix: `- [ ] F<n>: <task>`, ticked `- [x] F<n>: <task>`
    - `F<n>` continues from the highest number in §7; findings are never renumbered
- `<reviewer>`: the agent identity (`AAPP::Attribution::resolve_ai_identity`: agent tokens, `AAPP_AGENT_*`, the worktree's `aapp.aiAgent`), else `git config user.name`
- an amendment a fix needs: the request number written in the task as `(R<n>)`; a finding about a file outside the Target Files needs one
- reads: the plan file, its ledger for `fix done` (its group plan's `## 📋 Amendments Ledger` `### Scope Requests`, or a plan in no group's own `### Amendments`, P-130), the kit's `templates/documents/rfc-template.md`, `aapp.governance`, `.plans/pickup.md`, the active buffer and the other worktrees' buffers (the owner rule)
- reads config: `user.name`, `aapp.aiAgent` (per worktree), `aapp.logFile`

## Preconditions
- Inside a Git repository with the `.plans` worktree
- `flag` and `fix`: the plan is ⚡ In Development or 🏁 Implemented; `draft <id>`: 🟣 Under Review or 📝 Refining
- `fix`: run from the plan's own checkout: its recorded `* **Worktree:**`, else the checkout whose active buffer holds it (P-99)

## Failure modes
- an unknown word -> exit 1, stderr naming it and `see 'aapp help review'`; an argument its form does not name, or no `<id>` -> exit 1 naming it; nothing written
- `<id>` resolves to no plan -> exit 1, stderr `Plan '<id>' not found`; nothing written
- `flag` or `fix` on a 🟣 / 📝 plan -> exit 1, stderr `design findings go in the plan's RFC: aapp review draft <id>`; on 🔷 / 🟥 / ✅ (and `draft <id>` on anything but 🟣 / 📝) -> exit 1 naming the Status; nothing written
- `draft`: the RFC file exists -> exit 1 naming it; `<slug>` empty after normalising -> exit 1; nothing written
- `flag` with an empty finding -> exit 1; nothing written
- `fix` from a checkout that does not own the plan -> exit 1, stderr `<id> is in development; only <owner> answers its review.`; nothing written
- `fix`: `F<n>` not in §7 -> exit 1; not in the state the form needs (`fix … "<task>"` needs `open`; `fix done` needs `planned`; `fix decline` needs `open` or `planned`) -> exit 1 naming its state; an empty task or reason -> exit 1; nothing written
- `fix done` when the finding is outside the Target Files and its task names no `(R<n>)`, or the named request has not landed (its state is not `committed`, `landed …`, `closed · landed …` or `applied`) -> exit 1 naming the request or the path; nothing written
- `fix done` or `fix decline` of the last open finding, every §3 task closed, while the plan has uncommitted work (`AAPP::Implemented::closing_refusal`) -> exit 1 naming the files; nothing written (P-262)
- `done` and `decline` are reserved after `fix`: a plan with such a slug is named by its id

## Effects (happy path)
- `draft`: the RFC file, its header naming the plan (or the topic) and the date, the five sections of the template; stdout names the file; no commit
- `flag`: the §7 heading is written on first use, after the last section; the finding line `open`; one plans commit `plan(review): <id> F<n> flagged`
- `fix <id> F<n> "<task>"`: the §8 heading on first use; the task line; the finding `planned`; one plans commit `plan(review): <id> F<n> planned`
- `fix done`: the task ticked, the finding `done`; one plans commit `plan(review): <id> F<n> done`
- `fix decline`: the finding `declined: <reason>`; one plans commit `plan(review): <id> F<n> declined`
- `flag` and `fix` run the implemented switch (`AAPP::Implemented`) in their commit: a new finding sends a 🏁 Implemented plan back ⚡ In Development; the last open item settled (`fix done` or `fix decline`) on a plan with every §3 task ticked (and in atomic commit mode its commit recorded) turns it 🏁 Implemented; the message names the change, `plan.implemented` or `plan.reopened` is logged and `post-implemented` or `post-reopened` dispatched after the commit
- `check`: stdout lists each open or planned finding and each unticked task; `review check: <id> clear` when there is none
- the results: `draft` `target`, `rfc`; `flag` `plan_id`, `finding`, `file`, `outside_targets`; `fix` `plan_id`, `finding`, `state`; `check` `plan_id`, `open` (the error document with them when items are open)
- commits go through `AAPP::CommitEngine::plans_commit`, with the configured attribution; only the plan file is committed
- events (`aapp.logFile`): `review.draft` (`target`, `file`), `review.flag` (`plan_id`, `finding`, `file`, `outside_targets`), `review.fix` (`plan_id`, `finding`, `action`: `task`, `done` or `decline`)

## Exit
- 0 on success; `check`: 0 when the plan has no §7, or every finding is `done` or `declined` and every task ticked, else 1
- 1 on every refusal above
- 3 when the plan is not found

## Tests
Run: `aapp test verb review`

- `t/verb/review.t::test_bare_lists_words` -> bare `aapp review` answers `aapp review <word>: draft, flag, fix, check; see 'aapp help review'`, exit 0; an unknown word is refused naming it and `see 'aapp help review'`
- `t/verb/review.t::test_draft_by_id_writes_rfc` -> `review draft <id>` on a 🟣 plan writes `.plans/pickup/scratch/review/p<n>-<slug>-rfc.md` with the template's five sections and the plan named; nothing committed
- `t/verb/review.t::test_draft_by_slug_quotes_pickup_line` -> `review draft <slug>` writes `<slug>-rfc.md` whose §1 quotes the pickup line with that title
- `t/verb/review.t::test_draft_refusals` -> an existing RFC, an empty slug and a ⚡ plan are refused; nothing written
- `t/verb/review.t::test_flag_appends_signed_finding` -> on a ⚡ plan the §7 heading and `F1` with date, reviewer and `open` are written; one plans commit of the plan file only
- `t/verb/review.t::test_flag_numbers_and_marks_outside_targets` -> a second finding is `F2`; a `file` outside the Target Files is marked as needing an amendment, one inside is not
- `t/verb/review.t::test_flag_file_under_pattern` -> a finding on a file a target pattern covers is taken as the plan's own; one beside the pattern is marked outside
- `t/verb/review.t::test_flag_and_fix_refuse_by_status` -> on a 🟣 plan both name the RFC; on a 🔷 plan both name the Status; nothing written
- `t/verb/review.t::test_fix_task_plans_finding` -> from the owning checkout the §8 heading and the task are written and the finding becomes `planned`
- `t/verb/review.t::test_fix_refuses_non_owner` -> from a checkout that does not own the plan `fix` is refused naming the owner; nothing written
- `t/verb/review.t::test_fix_done_and_decline` -> `fix done` ticks the task and sets `done`; `fix decline` sets `declined: <reason>`; a form on a finding in the wrong state, or with an empty reason, is refused
- `t/verb/review.t::test_review_switches_implemented` -> a flag on a 🏁 Implemented plan sends it back ⚡ In Development in its commit, named in the message; a planned finding keeps it there; the last fix done, and the last finding declined, turn it 🏁 Implemented (P-242)
- `t/verb/review.t::test_fix_refuses_last_item_uncommitted` -> with a Target File uncommitted, `fix done` and `fix decline` of the last open finding are refused, naming the file: the finding as it was, nothing committed; with another finding open the answer is recorded; after the code commit it turns the plan 🏁 Implemented (P-262)
- `t/verb/review.t::test_fix_done_waits_for_amendment` -> a finding outside the Target Files: `fix done` is refused while its task names no request, or a pending one, and passes once the request has landed
- `t/verb/review.t::test_check_reports_open_items` -> exit 0 with no §7; exit 1 listing an open finding and an unticked task; exit 0 once every finding is done or declined and every task ticked
- `t/verb/review.t::test_flag_beside_own_numbered_section` -> `flag` on a plan with its own `## 7.` section writes the finding under `Implementation Review` and leaves that section untouched (P-163)
- `t/verb/review.t::test_check_reads_decline_with_dash` -> a finding declined with a reason holding ` — `, its text quoting `` · `x` · ``, reads as declined: `check` lists only the open one (P-163)
- `t/verb/review.t::test_events_are_logged` -> `review.draft`, `review.flag` and `review.fix` events reach the log with their fields
- `t/verb/review.t::test_draft_governance_guidance` -> `aapp review draft` renders `hitl` chat-settle/context-sharing/stop guidance by default (and when `aapp.governance` is invalid), `autonomous` headless guidance under `aapp.governance = autonomous`, and `strict` guidance under `strict`
