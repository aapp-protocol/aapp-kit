# status [ short | plans ]

## Ingress
- `short` (token, optional): print the one-line pulse instead of the briefing
- `plans` (token, optional, P-118): print the plan board alone, for a terminal or a `post-*` hook redirecting it to a file. With `short` -> refused
- `json` (the trailing flag, P-94): print the briefing's records as one JSON document instead of the terminal layout; its fields: `docs/reference/08-output-json.md`. With `short` or `plans` -> refused
- any other argument is refused before any output, pointing to `aapp help status`
- reads: `.plans/ISSUES.md`, `.plans/issues_road_map.md`, `.plans/current/`, `.plans/plans_road_map.md`, `.plans/pickup.md`, `.plans/adoption.md`, `CHANGELOG.md` (or `.plans/CHANGELOG.md`), `.plans/PAUSED.md`, the active buffer
- reads config: `aapp.planState.*` (plan lane bucketing), `aapp.devBranch` (the branch of an issue that names none), `aapp.issueSyncWindow`, `aapp.issueCacheMax`, `aapp.statusOutputWidth` (the briefing's width, default 85, P-92), `aapp.statusItemsMax` (Shipped entries and pickup ideas listed, default 5, P-88), `aapp.statusTextMax` (the characters of an item's text shown, default 220, P-88), `aapp.jsonLocalPath` (`json`: write the checkout's path, default `true`, P-94)
- reads: the Git history of the changelog (`git log -n 15 --first-parent -m -p --unified=0`; of the plans worktree for `.plans/CHANGELOG.md`, P-88)
- reads: the branches, here and on the remotes, and whether a fix commit is reachable from a plan's parent branch (P-78)

## Preconditions
- Inside a Git repository (asserted by the dispatcher)

## Failure modes
- outside a Git repository -> exit 1, stderr names the missing repository
- a missing pillar file -> no failure: the pillar reports it as absent
- `aapp.statusOutputWidth` not a whole number of at least 40 -> exit 1, stderr names the key; `short` is not affected (P-92)
- `aapp.statusItemsMax` or `aapp.statusTextMax` not a whole number of at least 1 -> exit 1, stderr names the key; `short` is not affected (P-88)
- `aapp.requireGpgSigning` not a boolean -> exit 1, stderr names the key; `short` and `plans` are not affected (P-148)
- an unknown argument -> exit 1, nothing on stdout, stderr names it and `aapp help status`
- `short json`, `short plans`, or `plans json` -> exit 1, and on stdout the error document with `error.code` `usage`, nothing on stderr (P-94, P-100, P-236)
- `json`: any failure -> exit non-zero; stdout holds the error document (`error.code`: `usage`, `invalid-setting` with `aapp_config`, `confirm-needed`, `sync-failed`, `failed`), with no copy of the message on stderr (P-100, P-236); `aapp.jsonLocalPath` other than `true` or `false` -> `invalid-setting`, `repository` `null`. `aapp.statusOutputWidth` and `aapp.statusTextMax` are the terminal's and are not read (P-94)

## Effects (happy path)
- the plan board is built from the plan files, each read once (`AAPP::Doc::Head->plan_doc`, the plan-state registry in `AAPP::Config`), ordered by the plans queue `.plans/plans_road_map.md`; the members nested under their group too: the queued ones first, in the queue's order, then the others in the group's §3 order (#214). Nothing writes the board: no other module or verb renders it
- the Overview's Roadmap (`short`, the briefing, JSON `overview.roadmap_plans`) names the first three plans of the queue that are in `.plans/current/`; none when the queue is empty (#214)
- a queued plan ID that is not in `.plans/current/` is a notice in the briefing; the queue is read through `AAPP::Plan::queue_entries` only (its `## 📋 Queued` section), never by a pattern of its own
- the open corrections to archived plans (P-208), read from the queue's `## 🔧 Corrections` through `AAPP::Plan::corrections`, never from the archive: under the board, `🔧 Corrections to archived plans:` and one line each, `• <pid> C<k> (by <requester>): waits for approval: aapp amend approve <pid> <k>`, or `in work in .workspace/amend-P<n>-C<k>` when its mini plan is in `current/`; JSON `corrections` (`plan_id`, `correction`, `by`, `in_work`). A correction waiting for approval is a Next Action of kind `approve` after the requests, naming `aapp amend approve <pid> <k>`
- `plans`: stdout carries the plan board alone, for a terminal or redirection to a file
- `short`: stdout is exactly one line beginning `📊 Overview:` with issue, plan and pickup counts; appends ` | <N> adoption` when `.plans/adoption.md` has open tasks (P-63)
- no argument: stdout carries the four pillars (Shipped, Issues, Plans, Pickup), open adoption tasks after pickup when present (`📋 Adoption: <N> open task(s) in .plans/adoption.md`), and one `➡️  Next Action:` line
- a group plan's Amendments Ledger (and a plan in no group with requests of its own, P-130), under the plan in Plans: `<k> request(s) wait for approval: aapp amend status <id>`; JSON `requests` (counts by state) and `must_rebase` (`docs/reference/08-output-json.md`). Requests waiting for approval come first in Next Action (kind `approve`, after `paused` and `init`), naming `aapp amend status <id>` and `aapp amend approve <id> <n>`
- in a checkout bound to a group member (P-101), the Plans pillar ends with `📖 Bound to <id>, member of group <gid>: re-read the group's specification before continuing: 'aapp group spec <gid>' (or <file> up to <!-- AAPP-GROUP-SPEC:END -->).` (under `json`, a step line on stderr); the `/aapp` skill runs status at every session start and resume
- Shipped pillar (P-88): the entries the latest 15 commits of this branch that touched the changelog added, newest first, from any section, up to `aapp.statusItemsMax`; each entry once, in its current wording; an entry no longer in the file is skipped; no section headings. Each `  - <entry>`, cut at `aapp.statusTextMax` characters with `…` and wrapped, the continuation under the text. `  (more in CHANGELOG.md)` follows when `## [Unreleased]` holds more entries than shown. With no history (no commits yet, a shallow clone, a changelog outside Git): the first entries under `## [Unreleased]`
- Pickup pillar (P-88): up to `aapp.statusItemsMax` ideas, then `  ... and <N> more (see .plans/pickup.md)`. Each idea: `  - [ ] <title>` (wrapped at 8 spaces when wider than the line), its text below at 8 spaces, cut at `aapp.statusTextMax` with `…` and wrapped, then `        files: <path>` per `.plans/pickup/` file it names; an idea with no title starts its text on the `- [ ] ` line
- Issues pillar (P-89, P-93): the work queue (plan blockers, then the queued issues level by level), then the issues staged in `.offline`, each in the issue layout of `aapp issue list` (a facts line, the tracker's names when given, the symptom wrapped at 8 spaces), the symptom cut at `aapp.statusTextMax` with `…`; then `ℹ️  <N> more issue(s) logged, not queued for work: aapp issue list` when other issues are open; `(Nothing queued for work: …)` when only those exist, `(No open issues)` when there are none
- Issues pillar (P-78): once an open issue names a branch, each facts line has `(branch: <name>)` and the issues of the current branch (in a plan's worktree: of the plan's parent branch) come first, as in `aapp issue list`; an issue whose branch exists neither here nor on a remote is reported, with the development branch its fix will land on
- where a tracker keeps the issues (P-74): the briefing first brings them up to date through the `aapp-issue-tracker` provider's `issue.list`, at most once per `aapp.issueSyncWindow` minutes (default 15) counted from the last attempt, successful or not; a failing provider warns and changes nothing. Not done by `short`, nor while a plugin step runs
- an issue the tracker reports closed is closed here by the sync, at once (#142); a plan that waited on it is unblocked or named under Plans by the rule below
- a group's open refresh lines (P-175), under it in Plans: `<k> section(s) to refresh (U<n>, …): aapp group refresh <id>`; JSON `refreshes`, their number (`null` for a plan that is no group). The Next Action does not change
- a plan left blocked on a closed issue is unblocked once the fix commit is reachable from its parent branch (P-78): the plan lands in one `plans` commit `issue(unblock): fix reached the parent branch`, and the Plans pillar says `<plan> no longer waits for #<n>`; a plan still waiting gets a line naming the commit, the branch it was fixed on, the parent branch it is not in yet and `aapp plan unblock <plan> <num>`. Not done by `short`, nor while a plugin step runs
- a plan with its own worktree shows it next to its status, from the header's `* **Worktree:**`: `• P-51: P51-….md  (⚡ In Development → ../repo-P51)` (P-54)
- a started group's line names its landing branch after the status label (P-206): ` · on <branch>`, its feature branch, or its parent under `* **Landing:** parent`; the JSON plan record carries `landing` (`feature` or `parent`, `null` for a plan)
- progress (P-98): a plan in `⚡ In Development` or `🟥 BLOCKED` with open tasks shows ` · tasks <done>/<total>` after the status label and worktree; a group in any status shows ` · members <done>/<total>` (archived members in `.plans/done/` over total in `Members:`). The JSON plan record carries `progress` (`{"done": N, "total": M, "unit": "tasks"|"members"}` or `null`)
- records first (P-92): every section is collected into records (tab-separated lines, raw values) before anything is printed, and the board built from them is the result's view, which the renderer prints; side effects (sync, unblock) run first, and what they said is printed as notices of their section
- width (P-92): the `=` frame is `aapp.statusOutputWidth` characters wide; the header lines, the Plans pillar, the notices, the state lines, the adoption and offline lines and `➡️  Next Action:` keep to it, wrapped at spaces with the continuation indented under the text (counted in characters, not bytes; a word longer than the width stands on a line of its own). The issues keep to it in the issue layout (P-93)
- `json` (P-94): stdout holds one JSON object, indented by 2 spaces: the envelope (`version` `2.0`, `command` `status`, `generated_at`, `repository` with the remote, credentials removed, the branch and, unless `aapp.jsonLocalPath false`, the checkout's path; `state`, how the run ended), then `overview`, `templates`, `pause`, `shipped`, `issues`, `plans` (a group's members nested), `pickup`, `adoption`, `offline`, `next_action`. The same side effects as the briefing, the tracker's sync without input; the same items (`aapp.statusItemsMax`), text whole; every remark of the run is a line on stderr. Fields: `docs/reference/08-output-json.md`
- signing (P-148): with `aapp.requireGpgSigning` on, the briefing warns after Issues, above Plans: `Commits here would not be signed, and aapp.requireGpgSigning requires it: <setting>. Fix: <command>.` when git's effective `commit.gpgsign` is off, and `Branch '<name>' holds <n> unsigned commit(s) no remote has, the oldest <sha>; sign them before they are pushed.` per branch (the `offline` branch left out; branch names up to three levels deep, a deeper one not scanned), through `AAPP::Signing`; under `json` they are warning step lines; `short` and `plans` run no signing check
- kit files: one warning after Issues, above Plans, `Kit files: …. Run 'aapp init': …`, when git runs no kit hook here (`core.hooksPath` leads elsewhere, and no hook or hook manager's file names `aapp-pre-commit`) or a hook engine or kit skill of the project is not the installed kit's (up to three named, the rest counted). A copy with the kit's contents is right; a project without `.githooks` is not checked; `short` and `plans` run no check
- hooks: one warning after Issues, above Plans, `This machine's hooks are not the team's: <event> <path> (<how>), …. Review them, then: <commands>`, while `.agents/hooks/registry.tsv` and this machine's registry differ, or why one cannot be read; `short` and `plans` run no check
- settings: one warning after Issues, above Plans, on a system install while the project's git config or the user's `main.conf` sets a guarded key to another value than the one in effect: `Settings that do not count on this machine, …: <key> (<where>), …`, with `aapp config set` and the commands that clear them; `short` and `plans` run no check
- commits without a record: one warning after Issues, above Plans, `Commits that did not pass the kit's checks: <id> (<sha>, …); …`, naming the plans `⚡ In Development` or `🏁 Implemented` whose `done` would refuse them and the `aapp commit adopt` command; `short` and `plans` run no check
- companions: after the pillars, `🔗 Companions:` with one block per companion registered here (`aapp.companion.<name>.path`): its name, mode, folder, branch, ahead and behind, uncommitted files, then its plans in flight (id, title, status, worktree), read offline from its `.plans/current/`. JSON `companions`
- parents: a `🔗 Parent: <name> (<path>)` line in the header for each parent this repository is a companion of (`aapp.companionParent.<name>.path`). JSON `parents`
- both read `## Companions` of `.agents/PROJECT.MD` too, and say, without failing: a companion or parent named there and not registered in this clone -> a notice that it is not linked here, naming `aapp companion add` alone; a registered folder that is missing or no repository -> a warning, for a companion naming `aapp companion add <name> <new-path>` and `aapp companion remove <name>`
- `post-companion-status` never runs here and no `companion` event is logged; `short` and `plans` leave companions and parents out
- the template advisory names the action first: `📑 Templates:  1 template drifted -> run 'aapp init' (<file> <reason>)`
- no other file changes

## Exit
- 0 whenever a briefing was printed

## Tests
Run: `aapp test verb status`

- `t/verb/status.t::test_short_is_one_line` -> `status short` prints exactly one `📊 Overview:` line
- `t/verb/status.t::test_short_json_refused` -> `status short json` exits 1 with the error document (`code` `usage`) on stdout and no copy of the usage on stderr (P-94, P-100, P-236)
- `t/verb/status.t::test_briefing_has_next_action` -> the full briefing ends with a `Next Action` line and exits 0
- `t/verb/status.t::test_plan_worktree_shown_next_to_plan` -> a plan's worktree path follows its status (P-54)
- `t/verb/status.t::test_overview_counts_open_adoption_tasks` -> open adoption tasks show in overview and briefing (P-63)
- `t/verb/status.t::test_no_adoption_output_when_none_open` -> nothing printed when no open adoption tasks (P-63)
- `t/verb/status.t::test_members_listed_under_group` -> a group's members are listed, indented, on the lines after it (P-64)
- `t/verb/status.t::test_status_group_shows_landing_branch` -> a started group's line names its landing branch: its feature branch, or its parent for a `parent` group (P-206)
- `t/verb/status.t::test_status_shows_open_refresh` -> a group's open refresh lines are shown under it, naming `aapp group refresh <gid>`; the JSON record has `refreshes`, their number, `null` for a plan (P-175)
- `t/verb/status.t::test_issues_pillar_layout` -> the fixture's Issues pillar in the issue layout: facts lines, symptoms wrapped at 8 spaces (P-93)
- `t/verb/status.t::test_briefing_lines_within_width` -> at a width of 60, no header, plan, notice or next-action line is longer (P-92)
- `t/verb/status.t::test_pickup_records` -> pickup records split title and text, list the named files that exist, and a missing file is a warning on stderr (P-92)
- `t/verb/status.t::test_shipped_shows_latest_landed` -> an entry committed last under `### Fixed`, below thirty `Added` entries, is the first Shipped line (P-88)
- `t/verb/status.t::test_shipped_newest_first_across_sections` -> entries committed in turn to `Added`, `Fixed`, `Changed` print newest first (P-88)
- `t/verb/status.t::test_shipped_skips_removed_entry` -> a removed entry is not printed; a reworded one prints once, as now worded (P-88)
- `t/verb/status.t::test_shipped_points_to_changelog` -> more entries than shown end the pillar with `(more in CHANGELOG.md)` (P-88)
- `t/verb/status.t::test_shipped_entry_wrapped` -> a long entry is cut at `aapp.statusTextMax` with `…` and wrapped within the width (P-88)
- `t/verb/status.t::test_shipped_record_fields` -> a record carries section, text, plan, commit and date; from the file, no commit and date (P-88)
- `t/verb/status.t::test_shipped_fallback_without_history` -> with no history the first entries under `[Unreleased]` are listed, without headings (P-88)
- `t/verb/status.t::test_pickup_capped_with_more` -> five ideas, then `... and <N> more (see .plans/pickup.md)` (P-88)
- `t/verb/status.t::test_pickup_bounded_and_wrapped` -> a 900-character idea: title line, text bounded to 220 characters, wrapped at 8 spaces within 85 columns (P-88)
- `t/verb/status.t::test_pickup_long_title_wraps` -> a title wider than the line wraps at 8 spaces (P-88)
- `t/verb/status.t::test_pickup_files_line` -> a named `.plans/pickup/` file gets a `files:` line; an untitled idea starts on the `- [ ] ` line (P-88)
- `t/verb/status.t::test_status_limit_settings` -> `aapp.statusItemsMax` and `aapp.statusTextMax` change the caps; an invalid value is refused naming the key (P-88)
- `t/verb/status.t::test_status_shows_requests_waiting_for_approval` -> the waiting line under the group naming `aapp amend status <id>`, Next Action `approve` naming `aapp amend approve <id> <n>`, JSON `requests` and `must_rebase` on the group (P-130)
- `t/verb/status.t::test_status_member_rereads_group_guide` -> in a member's worktree the briefing says to re-read the group's specification through `aapp group spec <gid>`; not in the main checkout (P-101, P-153)
- `t/verb/status.t::test_frozen_group_next_action_names_group_start` -> a frozen group's next action is `aapp group start <gid>` (P-153)
- `t/verb/status.t::test_board_follows_queue_for_members` -> queued members nested under their group appear in the queue's order
- `t/verb/status.t::test_roadmap_first_three_of_queue` -> the Overview's Roadmap names the first three plans of `plans_road_map.md`
- `t/verb/status.t::test_unknown_token_refused` -> `aapp status sideways` is refused before any output, pointing to `aapp help status`
- `t/verb/status.t::test_status_lists_open_corrections` -> a `## 🔧 Corrections` line without a mini plan waits for approval (`aapp amend approve P-152 1`, also the next action, kind `approve`); with one it is in work, naming its worktree (P-208)
- `t/verb/status.t::test_status_corrections_not_queued_plans` -> a correction line for an archived plan raises no "Queued plan … is not in .plans/current/" notice; a queued plan missing from `current/` still raises it; the board's order is `queue_entries`' (P-208)
- `t/verb/status.t::test_plan_progress_tasks_count` -> plan §3 tasks done and total count (P-98)
- `t/verb/status.t::test_status_briefing_shows_implemented_progress` -> the board shows a `🏁 Implemented` plan's tasks as it shows one in development
- `t/verb/status.t::test_plan_progress_group_members_count` -> group members done and total count (P-98)
- `t/verb/status.t::test_status_briefing_shows_progress_rules` -> progress display rules in terminal briefing (P-98)
- `t/verb/status.t::test_status_json_progress_record` -> JSON progress object format and values (P-98)
- `t/verb/status.t::test_plan_progress_empty_when_no_tasks` -> empty progress when a plan has no tasks section (P-98)
- `t/verb/status.t::test_status_shows_companions` -> the briefing and the JSON list a hosted companion with its folder, branch, counts and its plan in development, not its frozen one; no `post-companion-status` hook runs; none in `short` and `plans`
- `t/verb/status.t::test_status_shows_parent` -> a companion's briefing, in its primary checkout and in the hosted folder, names its parent and path; the parent's own names none
- `t/verb/status.t::test_status_companion_mismatch` -> a name in `PROJECT.MD` with no registration is `not linked here` with `add` alone; a missing folder names `add` and `remove`; a parent that moved is a warning in the companion; exit 0 throughout
- `t/verb/status.t::test_status_names_unrecorded` -> one line for a plan in development and an implemented one with a commit without a record, none for a frozen plan, with every commit recorded, or without a record
- `t/verb/status.t::test_status_names_wrong_links` -> the briefing and json warn once, naming `aapp init`: a replaced engine, a changed skill, a dangling link, and a `core.hooksPath` leading elsewhere; `init` puts the links right; none in a right project, with copies in place of links, with a hook manager that runs the engine, or in `short` and `plans`
- `t/verb/status.t::test_status_names_registry_difference` -> the briefing and json warn once while the team's hook registry differs from this machine's, naming each hook, how it differs and the commands; none while they agree, for a `local` hook, or in `short` and `plans`
- `t/verb/status.t::test_status_names_unread_settings` -> on a system install the briefing and json warn once while git config or the user's `main.conf` sets a guarded key to a value that differs from the one in effect, naming each and the command that clears it; none for the same value, on a home install, or in `short` and `plans`
- `t/verb/status.t::test_status_warns_unsigned_local` -> with `aapp.requireGpgSigning` on, the full briefing warns above Plans: one line when commits here would not be signed (the setting and the fix), one per branch holding unsigned commits no remote has (count, oldest); none in `short`, `plans`, or when not required

