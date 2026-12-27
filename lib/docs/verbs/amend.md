# amend request <pid> ( file <path> [ land-now ] | heading "<heading>" ) "<reason>" | amend archived <pid> file <path> [ file <path> ]... "<reason>" | amend approve <pid> <n> [ <n> ]... [ land-now ] | amend refuse <pid> <n> "<reason>" | amend withdraw <pid> <n> "<reason>" | amend decision <pid> ( <n> | heading "<heading>" ) "<reason>" | amend deviation <pid> [ file <path> ] "<reason>" | amend status <pid> [ json ]

## Ingress
- `<pid>` (every action): the plan you work on (`P-205`, `205`, slug or file name). Its ledger is found from it (`AAPP::Amend::ledger_file`): a group plan's own `## 📋 Amendments Ledger`; a member's, its group's; any other plan's, its own `### Amendments`. A member id and its group id name the same ledger. A `deviation` always goes to the plan's own `### Amendments` (P-205)
- `<n>`: a request number, `73`, `R73` or `r73`; `approve` takes several, ranges (`73..75`) and `all` (every pending one); read by `AAPP::Doc::Ledger::ledger_number`
- `request <pid> file <path> [ land-now ] "<reason>"`: the plan asks for a file outside its Target Files; `land-now` asks for it to land at once on the ledger plan's branch (a group's landing branch: its feature branch, or its parent under `* **Landing:** parent`, P-206)
- `request <pid> heading "<heading>" "<reason>"`: a member (or the group itself) asks to correct a section of its group plan; the only request against a group plan
- `archived <pid> file <path> [ file <path> ]... "<reason>"`: a small correction to an archived plan (P-208), found by `AAPP::Plan::archived_file` (`done/`, then `release/*/plans/`); its ledger is that file's own `### Amendments`, whatever its `* **Group:**` says (`ledger_file` is not asked). The requester is the plan in development bound in this checkout (owner-checked), or `—` from a checkout bound to none. A change that meets a promotion criterion (new modules, a design change, a refactor) is a new plan, not a correction
- `approve <pid> <n> [ <n> ]... [ land-now ]`: approves pending requests of the ledger; a person's or a managing agent's step
- `refuse <pid> <n> "<reason>"`: refuses a pending request
- `withdraw <pid> <n> "<reason>"`: closes a pending or approved request not yet committed
- `decision <pid> <n> "<reason>"`: applies an approved heading request: the group plan's section, written first, commits with its decision line
- `decision <pid> heading "<heading>" "<reason>"`: the same without a request, only while `aapp.amendmentApprovalRequired` is `false`
- `deviation <pid> [ file <path> ] "<reason>"`: logs a departure from the plan's own §2; a file named is one of its Target Files
- `status <pid> [ json ]`: the ledger's requests (with whom a pending file request waits for) and, for a group's, its decisions
- the text is always last; `json` and `quiet` are read from the end; any other argument refuses the command before any write
- reads config: `aapp.amendmentApprovalRequired` (`true` by default; `false` approves a free file request when it is made), `aapp.governance` and `aapp.governanceHandler` (P-131's `verify_amendment` at `approve`, `decision`, an approver's `withdraw`, and under `strict` at `deviation`)

## Preconditions
- Inside a Git repository with the planning worktree mounted; the plan named is in `.plans/current/`, or archived (`done/`, `release/*/plans/`) for `archived` and the C actions
- Every action but `status` needs the plan named in ⚡ In Development or 🏁 Implemented (an archived plan's corrections aside), and `request` needs it ⚡ In Development; `status` answers for any plan, in any status
- A member's group is in `.plans/current/`

## Failure modes
Every refusal comes before any change (exit 1):
- a bare `aapp amend` answers `aapp amend <word>: <its actions>; see 'aapp help amend'` (exit 0); an unknown action -> names the known ones and `aapp help amend`
- an unknown argument (`for`, `group`, a second text, a keyword after the text), a missing `<pid>` or `<n>`, a missing or empty reason -> names the argument and `aapp help amend`
- the plan is neither ⚡ In Development nor 🏁 Implemented (`status` aside); a member whose group is not in `current/` -> names the group
- `request` from a 🏁 Implemented plan -> it takes no new request; names unticking a §3 task or flagging a review finding
- a reason or heading of several lines, or holding ` — `
- `aapp.amendmentApprovalRequired` neither `true` nor `false` -> names the key
- `deviation`: a group plan; a file outside the plan's Target Files; from another checkout than the plan's own
- `archived`: a plan in `current/` -> names `aapp amend request`; an id no archived plan has; no `file`, no reason, or the reason before `file`; the same path twice; a reason whose changelog line, `- <reason>, correction C<k> (`P-<n>`)`, is longer than `aapp.changelogMaxLen` -> names the setting
- `request`: from another checkout than the requester's own; naming no file and no heading, or both; `heading` from a plan in no group, or with `land-now`; a file request from a group plan; a file already in the requester's Target Files; a file the requester's Out of Bounds covers (named; the write guard refuses it even when granted); a file a plan outside the group in development or implemented declares; a file the same requester's open request (`pending` or `approved`) holds -> names it and `aapp amend withdraw <pid> <n> "<reason>"`
- `approve` / `refuse`: an unknown or non-pending request; `approve` while `aapp.amendmentApprovalRequired` is `false`; a file another plan or open request holds (named); two requests of one approval for the same file; `land-now` for a heading request, or with no parent branch; the governance handler refusing
- `withdraw`: an unknown request, or one neither `pending` nor `approved` (committed, landed, applied, closed, refused); from another checkout than the requester's (an archived requester's request is withdrawn by an approver); the governance handler refusing an approver's withdrawal
- on an archived plan: any action but `archived`, `approve`, `refuse`, `withdraw` and `status` -> names `aapp amend archived`; a number that names no correction (`R1`, a range, `all`, several); `approve` of one not `requested`, with `land-now`, or with no development branch; `refuse` of one not `requested`; `withdraw` of one landed, refused or withdrawn, or from another checkout than its requester's while that plan is in development (an ad hoc one, or one whose requester left development, passes the governance gate); the governance handler refusing
- `decision`: a plan in no group; a request not approved or naming no heading; `heading` while approval is required; neither or both of `<n>` and `heading`; from a checkout not bound to a plan of the group; the group plan unchanged (naming `aapp amend withdraw <requester> <n> "<reason>"` for a request an earlier decision already satisfied); the design lock refusing a change outside the section named (the group plan keeps the edit)

## Effects (happy path)
Under the ledger's lock (`amend/<ledger plan>`), one plans commit `amend(<action>): <ledger-id> …`, then `post-amend` and an `amend` event (event: the action) with `plan_id` (the plan named), `ledger` (the ledger's plan), `record` (the kind of the line acted on: `request`, `decision`, `deviation`, `correction`), `record_id` (its number as the ledger writes it: `R7`, `R7..R9` for a range approval, `D4`, `DEV-2`, `C1`), `by` (the requester, or the approver), `reason`, `file` (a correction's paths `, `-separated) and, for a `decision`, `answers` (the request it applies, `R70`, or `""`); the hook also gets `commit`, the plans commit:
- the line formats: a request `- **R<n>** <date> · <requester> · <target> · <reason>[ · land now] — <state>` (target `` `<path>` ``, `§ <heading>` or `—`); a decision `- **D<k>** <date> · § <heading> · [R<n> · ]<reason>`; a deviation `- **DEV-<n>** <date> · [`<path>` · ]<reason>`; a correction `- **C<n>** <date> · <requester> · files <N> · `<path>`, … · <reason> — <state>` (exactly N paths); numbers allocated under the lock. The requester is the request's owner: the plan its line names
- `archived`: `amend(archived): <pid> C<k>`; the C line `requested` in the archived plan's `### Amendments` (C numbers count that file's C lines only) and `` - `<pid>` C<k> · by `<requester>` `` (`by —` ad hoc) in the plans queue's `## 🔧 Corrections` (added at the end of `plans_road_map.md` when missing; the queue seeded when missing), in one commit
- `approve <pid> <n>` of an archived plan: `amend(approve): <pid> C<k>`; a `requested` correction, through the governance gate, becomes `approved` and its amendment mini plan opens in the same commit: `.workspace/amend-P<n>-C<k>` on `amend/P<n>-C<k>`, cut from the development branch (`AAPP::State::dev_branch`), the correction's paths its Target Files (so claims and the write guard see them only from approval on); one number only, `1`, `C1` or `c1`; no `land-now`
- `refuse <pid> <n>` of an archived plan: `amend(refuse): <pid> C<k>`; a `requested` correction becomes `refused · <reason>` and its queue line goes; no mini plan was opened
- `withdraw <pid> <n>` of an archived plan: `amend(withdraw): <pid> C<k>`; a correction not yet landed (`requested`, `approved`, `committed`) becomes `withdrawn · <reason>`; its queue line goes, and an open mini plan with its worktree and branch, in the same commit; a freed file named as at `done`
- `status <pid>` of an archived plan: its corrections, each `C<k> <date> · <requester> · <paths> · <reason> — <state>`; `json`: `{"id", "corrections": [{n, date, requester, files, reason, state}]}`
- a correction's states: `requested` → `approved` | `refused · <reason>`; `approved` → `landed `<sha>`` at its landing, or `committed` when `pre-done` vetoes it (the commit stays in the mini plan); `requested`, `approved` or `committed` → `withdrawn · <reason>`. The C line is the one record: no landing line, no Target Files line
- `request`: `amend(request): <ledger> R<n> from <pid>`; `pending` (or `approved (auto)` for a free file with approval not required); a file another plan or open request holds is recorded too, and is shown waiting for that holder (worked out when shown, not written); prints not to implement it yet
- `approve`: `amend(approve): <ledger> R7..R9[ land-now]`; `approved (<approver>)` (the agent identity, else `user.name`); a file is a one-time lease: the requester's write guard and pre-commit allow it until its one `aapp commit request <n> "<msg>"`, and it holds the file against every other plan until it is `closed`. With `land-now` the line carries `· land now` and R<n>'s amendment mini plan opens in the same commit: `.workspace/amend-P<ledger>-R<n>` on `amend/P<ledger>-R<n>`, cut from the ledger plan's branch (a group's feature branch, or the plan's Base branch), R<n>'s file its only Target File; approving a request that asked for `land-now` without it drops the mark and says so
- `refuse`: `amend(refuse): <ledger> R<n>`; `refused: <reason>`
- `withdraw`: `amend(withdraw): <ledger> R<n>`; `closed · withdrawn: <reason>`; a `land-now` request's mini plan, worktree and branch removed in the same commit; a freed file named as at `done`
- `decision`: `amend(decision): <ledger> D<k>[ (R<n>)]`; the group plan's edit, `- **D<k>** …` under `### Decisions`, R<n> `applied` and a base line for each section without one (as `aapp plan commit` stamps), in one commit; the design lock accepts a change to the section named only (an Architecture & Codemap section, or §2 by its heading)
- `deviation`: `amend(deviation): <pid> DEV-<n>`; its line under the plan's own `### Amendments` (made at the end of §4 when missing)
- `status`: every request (with whom a pending file request waits for) and, for a group's ledger, every decision; `json`: `{"id", "requests": [{date, requester, path, heading, summary, state, n, land_now, waits_for}], "decisions": [{k, date, heading, r, reason}]}`, `id` the ledger's plan
- a freed file: when a `done`, an `abort`, a `withdraw` or a `land-now` landing frees a file, the pending request for it with the lowest R number, in any open ledger, is named: `` `<path>` is free: R<n> (<requester>) can be approved now: aapp amend approve <ledger> <n> ``
- a request's states: `pending` → `approved (<approver>)` | `refused: <reason>`; an approved file → `committed` (`with done`) → `closed · landed \`<sha>\`` at the requester's `done`; `land-now` → `closed · landed \`<sha>\`` at its landing; at the requester's `done` an approved one never used `closed · unused`, a pending one `closed · withdrawn`; at its `abort` every open one `closed · withdrawn`; `withdraw` closes a pending or approved one `closed · withdrawn: <reason>`. A heading request ends `applied`, or is closed as a file request is (`done`, `abort`, `withdraw`)
- at a group's `done`, before the group is archived, the file requests return to their plans (`return_requests`): each file request line leaves the group's `### Scope Requests`; a landed one is already recorded in its plan; a refused, withdrawn or unused one is appended to its requester's `### Amendments`, in `done/` or `release/*/plans/` (`AAPP::Plan::archived_file`); heading requests, decisions and `new member` lines stay on the group plan; the writes ride in the group's archive commit

## Exit
- 0 on success and for a bare `aapp amend`; 1 for every refusal and a failed commit

## Tests
Run: `aapp test verb amend`

- `t/verb/amend.t::test_amend_refusals` -> an unknown action, an unknown word, a group's file request, a lone plan's heading request, an outside-target `deviation`, a self-target `request`, an invalid `aapp.amendmentApprovalRequired` (named): exit 1, nothing written
- `t/verb/amend.t::test_amend_deviation_and_solo_requests` -> a lone plan logs `DEV-<n>`, records `pending`/`refused`/`approved (auto)` requests, and returns `status json`
- `t/verb/amend.t::test_amend_group_requests_decisions_and_waits_for` -> a request through the member id records held-file `waits_for` and refuses premature approval; a heading request is approved and its decision commits `D<k>` + `applied`
- `t/verb/amend.t::test_amend_decision_stamps_its_section` -> a `decision` that writes a new fenced section commits it with its base line `<!-- aapp-base: new -->`, non-ASCII heading intact, no `Wide character` warning
- `t/verb/amend.t::test_amend_withdraw_requests` -> the requester withdraws its pending heading request and its approved file request (`closed · withdrawn: <reason>`), another member is refused; a `land-now` request's mini plan and worktree go with it; a committed request is refused; an approver withdraws an archived requester's request
- `t/verb/amend.t::test_amend_request_refuses_second_open_request` -> a second request of the same requester for a file its pending or approved request holds is refused, naming it and `aapp amend withdraw`; after the withdrawal a new one is recorded; once a request is committed, the next change to its file is a new request (#276, #302)
- `t/verb/amend.t::test_amend_request_refuses_out_of_bounds_file` -> a file request for a path the requester's Out of Bounds covers is refused, naming the entry, and nothing is recorded; a path outside it is recorded (#216)
- `t/verb/amend.t::test_amend_unchanged_decision_names_withdraw` -> a `decision` with the group plan unchanged is refused, naming `aapp amend withdraw <requester> <n> "<reason>"`; the request stays approved
- `t/verb/amend.t::test_amend_land_now_worktree_and_lease` -> `approve … land-now` creates `.workspace/amend-P<ledger>-R<n>` and `current/amend-P<ledger>-R<n>.md`
- `t/verb/amend.t::test_amend_is_its_own_verb` -> a bare `aapp amend` answers the advisory; `aapp help amend` is known; `aapp amend status` runs
- `t/verb/amend.t::test_member_and_group_id_name_one_ledger` -> a request through `P-2` lands in P-10's ledger; `status` answers the same through either id
- `t/verb/amend.t::test_lone_plan_uses_own_amendments` -> a plan in no group writes its own `### Amendments`
- `t/verb/amend.t::test_group_not_in_current_refused` -> a member whose group is not in `current/` is refused, the group named
- `t/verb/amend.t::test_deviation_stays_in_own_amendments` -> a member's deviation goes to its own `### Amendments`, never the group ledger
- `t/verb/amend.t::test_heading_refused_for_lone_plan` -> a heading request from a plan in no group is refused
- `t/verb/amend.t::test_requester_is_the_plan_named` -> the request line names the pid as requester and carries no `· for`
- `t/verb/amend.t::test_request_from_another_checkout_refused` -> a request outside the requester's own checkout is refused
- `t/verb/amend.t::test_for_and_group_tokens_refused` -> `for P-<n>` and the `group` token are unknown words: exit 1, nothing written
- `t/verb/amend.t::test_free_text_last` -> the reason before `file` is refused
- `t/verb/amend.t::test_approve_by_member_or_group_id` -> approve through a member id and through the group id act on the same ledger
- `t/verb/amend.t::test_approve_names_step_and_file` -> the line's tag is `[ amend:approve ]`; the hint names the request's file, where its one commit is made, and `aapp commit request <n> "<msg>"`
- `t/verb/amend.t::test_implemented_plan_takes_no_request` -> a `🏁 Implemented` plan's `request` is refused, nothing committed; its Target Files still count as claims
- `t/verb/amend.t::test_status_any_plan_any_status` -> `status` answers for a plan in any status
- `t/verb/amend.t::test_number_forms` -> `73`, `R73` and `r73` act on the same request
- `t/verb/amend.t::test_land_now_branch_from_ledger_plan` -> `land-now` on a group ledger lands on its feature branch
- `t/verb/amend.t::test_land_now_parent_group_lands_on_parent` -> `land-now` on a `parent` group's ledger lands on the group's parent (P-206); on a lone plan, on its Base's parent
- `t/verb/amend.t::test_subjects_and_event` -> subjects `amend(<action>): <ledger-id> …`; `post-amend` and the log event carry `plan_id`, `ledger`, `record`, `record_id`, `by`, `reason`, `file`, and no `scope`, `subaction`, `target_id`, `owner`, `why` or `r_num`
- `t/verb/amend.t::test_archived_writes_c_line_and_queue_line` -> one commit `amend(archived): P-152 C1` writes the C line in the `done/` file and the line in `## 🔧 Corrections` (P-208)
- `t/verb/amend.t::test_archived_adds_queue_section_when_missing` -> a queue without `## 🔧 Corrections` gets it at the end, the rest unchanged (P-208)
- `t/verb/amend.t::test_archived_numbers_from_its_file` -> a file holding R4 and R5 landing records gets C1, then C2; R numbers are ignored; each archived plan numbers its own (P-208)
- `t/verb/amend.t::test_archived_finds_released_plan` -> a plan in `release/*/plans/` is found and written there (P-208)
- `t/verb/amend.t::test_archived_refuses_current_plan` -> a plan in `current/`: exit 1, names `aapp amend request`, nothing committed (P-208)
- `t/verb/amend.t::test_archived_refuses_unknown_id` -> an unknown id: exit 1, nothing written (P-208)
- `t/verb/amend.t::test_archived_needs_file_and_reason_last` -> no `file`, no reason, or the reason before `file`: refused, nothing written (P-208)
- `t/verb/amend.t::test_archived_requester_dev_plan_or_ad_hoc` -> from P-2's worktree the requester is `P-2`; from the main checkout `—` (P-208)
- `t/verb/amend.t::test_archived_event_payload` -> `post-amend` carries event `archived`, `plan_id`, `record` `correction`, `record_id` `C1`, `file` (the paths), `by`, `reason`; no `r_num`, `branch` or `landed` (P-208)
- `t/verb/amend.t::test_archived_ledger_is_its_own_file` -> an archived member of a group (its group in `current/`, or archived too) gets its C line in its own file, never in the group's (P-208)
- `t/verb/amend.t::test_archived_refuses_reason_too_long_for_changelog` -> a reason that makes the changelog line longer than `aapp.changelogMaxLen`: refused, naming the setting, nothing written (P-208)
- `t/verb/amend.t::test_approve_correction_opens_mini_plan` -> the C line becomes `approved`; `amend-P152-C1` opens from the development branch, the paths its Target Files, in one commit `amend(approve): P-152 C1`; the queue line stays; an approved correction is refused (P-208)
- `t/verb/amend.t::test_approve_number_forms` -> `1`, `C2` and `c3` approve their corrections; `R1`, a range and `all` name none (P-208)
- `t/verb/amend.t::test_refuse_correction` -> the C line becomes `refused · <reason>`, its queue line goes, no mini plan is opened; a refused one is not refused again (P-208)
- `t/verb/amend.t::test_withdraw_correction_drops_mini_plan` -> after approval: `withdrawn · <reason>`, the queue line, mini plan, worktree and branch go, in one commit; another plan's checkout is refused; an ad hoc correction is withdrawn from any checkout (P-208)
- `t/verb/amend.t::test_amend_status_archived_plan` -> `amend status P-152` lists its C lines (number, date, requester, paths, reason, state); `json` gives `{"id", "corrections": [...]}` (P-208)
- `t/verb/amend.t::test_correction_subjects` -> `amend(archived|approve|refuse|withdraw): P-152 C<k>` (P-208)
- `t/verb/amend.t::test_payload_record_per_kind` -> `request` (`R1`), range `approve` (`R1..R3`), `decision` (`D1`, `answers` `R4`), `deviation` (`DEV-1`), and `approve`, `refuse`, `withdraw` of a correction (`C1`): `record` and `record_id` name each; no `r_num` in payload or event; `branch` and `landed` absent (P-208)
