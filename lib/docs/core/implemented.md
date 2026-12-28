# implemented

`AAPP::Implemented` (`lib/AAPP/Implemented.pm`): the status 🏁 Implemented, an informal step between In Development and `done`. A plan whose work is finished turns Implemented and goes back In Development when it is not; no verb sets it by hand. It holds its Target Files and writes no code.

- `implemented_ready($pf)`: no open review item (no §7 finding `open` or `planned`, no §8 fix unticked; a finding `declined` or `done` is settled), and:
  - a plan or a member: at least one §3 task, every one closed (`AAPP::Doc::Plan::task_counts`: ticked, or dropped by a deviation in force, `- [-] … (DEV-<k>)`); in atomic commit mode (`AAPP::Config::commit_mode`) also at least one recorded commit (`* **Commits:**`), since its one commit ends its work;
  - a group plan: at least one member, every member archived (in `done/` or a release folder); a member Implemented has not landed and keeps its group open;
  - a mini plan: never (it lands through `aapp issue close`).
- `implemented_sync($pf, $trigger)`: a plan In Development that is ready turns Implemented; an Implemented plan that is not goes back In Development; any other status is left alone. It writes the Status line for the caller's commit, logs `plan.implemented` or `plan.reopened` (`plan_id`, `trigger`) and returns the change (undef for none).
- `dispatch($change)`: after the caller's commit, `post-implemented` or `post-reopened` with the plan id and trigger. `note($message, $change)`: the caller's message with the switch named after it (`P-3 is now 🏁 Implemented.`, `P-3 is back ⚡ In Development.`).
- `holds_targets($pf_or_slug)`: true for In Development and Implemented; every check that keeps another plan off a plan's Target Files asks it.
- `may_write($pf_or_slug)`: true for In Development only; the write guard, the pre-commit gate and `aapp commit` ask it.

The switch runs in `plan commit`, `review flag`, `review fix`, a member's `done` (on its group), `group add` (the target group and the old one), `group remove`, `aapp commit` (its `plan(record):` commit, for the commit form, `amend`, `adopt` and `record`), `amend deviation` and `amend withdraw` (of a deviation; triggers `amend deviation`, `amend withdraw`), each in the commit of the change that triggered it.

## Tests
Run: `aapp test implemented`

- `t/core/implemented.t::test_ready_plans` -> every task ticked is ready; a task unticked, no §3 task, or a mini plan is not
- `t/core/implemented.t::test_ready_atomic_needs_commit` -> in atomic mode a plan with every task ticked and no recorded commit is not ready, with one it is; a group plan needs no commit of its own; in microcommits mode a plan needs none
- `t/core/implemented.t::test_ready_review_items` -> an open finding, a planned finding, or a fix unticked keep a plan open; a declined finding and a done one with its fix ticked are settled
- `t/core/implemented.t::test_ready_groups` -> a group with no member is not ready; a member in `current/`, even Implemented, keeps it open; every member archived makes it ready
- `t/core/implemented.t::test_sync_both_ways` -> a ready plan In Development turns Implemented and logs `plan.implemented` with its plan id and trigger; a second run changes nothing; an untick sends it back and logs `plan.reopened`; a Frozen plan is left alone
- `t/core/implemented.t::test_holds_and_writes` -> Implemented holds its targets but does not write; In Development does both; Frozen neither
