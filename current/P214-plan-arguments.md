# 🗺️ Plan P-214: Plan Arguments
* **Created:** 2026-11-23 | **Last Refined:** 2026-11-25
* **Target Issue / Milestone:** none
* **Plan ID:** P-214
* **Changelog:** Changed: every plan and review command reads the grammar and answers through the result renderer; plan closes names the plan first; review flag takes its finding last; plan block, unblock, rename and queue commits name their event
* **Commit Mode:** microcommits
* **Changelog Mode:** plan
* **Status:** ⚡ In Development
* **Also Closes:** #260, #239, #272, #273, #287
* **Base:** `22596726` (feature/cli-grammar-standardization)
* **Worktree:** .workspace/P214 (plan/P214-plan-arguments)
* **Group:** P-204
* **Commits:** `7f4db72f`, `8a7da691`, `92afa687`, `86dfa914`, `0222197b`, `0742c48d`, `99e4611f`, `0db47966`, `97fadb1b`, `73de141b`, `92641554`, `d8586c8f`, `7024bd59`, `54634ef2`, `603e4f2e`, `4064d787`, `e954626d`, `6c33bf19`, `17c9fbae`, `f57077f3`, `963192da`, `cd3d9d45`, `4aec0868`, `202f1fdf`
<!-- AAPP-PROTOCOL:START v0.9.0 -->
<!-- AAPP-INVARIANTS v0.9.0 -->
> ### ⚡ Critical Execution Invariants (Read Before Writing Code)
> 1. **Blast Radius Lock**: You are strictly confined to the files listed under `### 📂 Target Files`. If write-guard refuses an edit, **do NOT bypass it** with shell scripts or sed — ask the user to add the file to Target Files first.
> 2. **Changelog Requirement**: Every commit touching source code **must** update `CHANGELOG.md` (or `.plans/CHANGELOG.md`). Run syntax checks and automated tests *before* updating the changelog.
> 3. **Attribution Trailer**: Respect configured repo attribution (`git config aapp.aiAttribution`: `none | lax | strict | notes`). When operating in `lax` or `strict` mode, AI commits must carry standard emailless semantic trailers (`AI-Agent:`, `AI-Vendor:`, `AI-Model:`). Synthetic emails are forbidden.
> 4. **Plan-Bound Commits**: Commit implementation with `aapp commit "<msg>" [agent <Agent> vendor <Vendor> model <Model>] [note "<text>"]` (or set `AAPP_AGENT_*`) so the plan records its commits. Never stage or commit the plan file yourself — the helper commits it alone. `aapp done` archives only recorded work.
> 5. **Mid-Execution Bugs**:
>    - *Non-blocking* (a bug, gap or stale text, including outside your Target Files): do not fix it; log it as an issue (`aapp issue log <sev> <type> "<symptom>" file <path>…`) and continue your plan.
>    - *Blocking and unrelated to this plan's change* (even in one of your own Target Files): run `aapp issue hotfix "<text>" file <path>…` (add `plan` when it clearly needs its own plan) and stop; it logs the issue, queues it and blocks this plan (in a single checkout it also stashes your uncommitted work in those files). The fix runs in the main checkout (`aapp issue fix next-blocker`).
>    - *Caused by this plan's change, or in code it must rewrite anyway*: that is plan work; fix it here.
> 6. **User Documentation Sync**: If your implementation introduces or alters user-facing behavior, CLI commands/options, configuration flags, or operational workflows, you **must** update documentation in accordance with the locations and conventions defined in `.agents/PROJECT.MD` (e.g. `MANUAL.md`, `README.md`, or `docs/`). End users and adopters must never be left guessing about new or changed system behavior. Documentation files and `.agents/PROJECT.MD` are always-allowed workspace invariants.
> 7. **Architecture & Codemap Sync**: If your implementation introduces new files, functions, CLI verbs, or alters architectural boundaries, you **must** update `ARCHITECTURE.md` and `.agents/CODEMAP.md` (or repo-root `CODEMAP.md`). Both files are always-allowed workspace invariants. A group member (`* **Group:**`) leaves both to its group plan's `## Architecture & Codemap` section, which the group's `done` applies.
> 8. **Fail-Closed Invariant**: Silent fallbacks (`|| true`, `|| pwd`, unchecked defaults, empty catch blocks) are strictly prohibited. Every operation must fail closed with a clear diagnostic unless a fallback is explicitly justified in code comments and registered under §2's Fallback Inventory.
> 9. **Execution Scratchpad (Optional Helper)**: Use `.plans/pickup/scratch/<plan-id>.md` as a shared working board when a task benefits from it—jotting notes, edge cases, or breaking a large §3 task into micro-tasks to resume across sessions or delegate to subagents (tick the §3 task only once its micro-tasks are verified). Check it when resuming if non-empty, and update its `Handoff State` before yielding. Out-of-scope findings still follow Invariant 5 at once, and anything that must last goes into the plan or a commit before done/abort removes the file; never cite the scratch file in a plan, a commit or the changelog.
> 10. **Project Rules**: Apply every rule in `.agents/PROJECT.MD` while implementing: its conventions, checks and documentation targets bind this plan as much as the invariants above.
<!-- AAPP-PROTOCOL:END -->

---

## 1. Context & Architectural Goal
The `plan` and `review` commands read and print each in their own way. A few are off P-204 §2's grammar:
- `plan closes add|remove <id> <num>` puts the action before the plan;
- `review flag <id> "<finding>" [file <path>]` puts its text before a keyword;
- `conflict-check` and `conflict-free` check for `json` themselves.

Their commits, and those of `block`, `unblock`, `rename` and `queue`, are subjected `plan(refine): …` or `roadmap: …`.

**Goal:** every `plan` and `review` command that no member before this one moves (P-204 §2: the first member to change a command moves its runner) follows P-204 §2. Each declares its spec, reads through `AAPP::Util::args_read` and returns its result to the renderer (P-156), and its commits name their event. P-153 moves `plan draft` and `plan restore`; P-205 moves `amend`.

---

## 2. Technical Blueprint

### 2.1 Command forms
In the help notation of P-204 §2; `[ json ]` and `[ quiet ]` are the trailing flags.

| Today | After |
| :--- | :--- |
| `plan [query]` | `plan [ <id> ]` |
| `plan status [id]` | `plan status [ <id> ]` |
| `plan active [id \| swap \| clear]` | `plan active [ <id> \| swap \| clear ]` |
| `plan tdd <id_or_slug>` | `plan tdd ( <id> \| <slug> )` |
| `plan freeze <id>` | `plan freeze <id>` |
| `plan start <id> [worktree <path> [branch <name>]]` | `plan start <id> [ worktree <path> [ branch <name> ] ]` |
| `plan freeze-start <id> [worktree <path> [branch <name>]]` | `plan freeze-start <id> [ worktree <path> [ branch <name> ] ]` |
| `plan done <id> [squash \| ff \| hook] [target <branch>] [no-cleanup] [force-cleanup] [override-hotfix-cap] \| no-integrate` | `plan done <id> [ squash \| ff \| hook \| no-integrate ] [ target <branch> ] [ no-cleanup ] [ force-cleanup ] [ override-hotfix-cap ]` |
| `plan abort <id> [reason "<text>"] [keep-branch] [keep-review] [force] [force-cleanup] [confirm]` | `plan abort <id> [ keep-branch ] [ keep-review ] [ force ] [ force-cleanup ] [ confirm ] [ reason "<text>" ]` |
| `plan commit <id> "<what changed>"` | unchanged form |
| `plan rename <id> <new-slug>` | unchanged form |
| `plan block <id> <num>` / `unblock <id> <num>` | unchanged forms |
| `plan closes add\|remove <id> <num>` | `plan closes <id> ( add \| remove ) <num>` |
| `plan queue <id> [top \| normal \| low \| before <id> \| remove]` | `plan queue <id> [ top \| normal \| low \| before <id> \| remove ]` |
| `plan rebase <id>` | unchanged form |
| `plan conflict-check <id> <id>… [json]` | `plan conflict-check <id> [ <id> ]...` |
| `plan conflict-free [<id> \| <group>] [json]` | `plan conflict-free [ <id> ]` |
| `review draft (<id> \| <slug>)` | unchanged form |
| `review flag <id> "<finding>" [file <path>]` | `review flag <id> [ file <path> ] "<finding>"` |
| `review fix <id> F<n> "<task>"`, `fix done <id> F<n>`, `fix decline <id> F<n> "<reason>"` | unchanged forms |
| `review check <id>` | unchanged form |

- The short forms (`aapp draft`, `aapp tdd`, `aapp freeze`, `aapp start`, `aapp freeze-start`, `aapp done`, `aapp active`) are aliases of `aapp plan <word>` in `lib/aliases.tsv` (P-153), so they read the same specs. `plan start`, `freeze-start` and `done` pass through P-153's kind switch; this plan moves the plan-kind modules behind it (`Plan::Start`, `Plan::FreezeStart`, `Plan::Done`) to their specs and results.
- `plan [ <id> ]` keeps the switchboard. An id that names no plan is refused (the switchboard's own hints no longer echo an unknown name).
- `conflict-check` and `conflict-free` lose their own `json` checks; their documents stay as `lib/docs/verbs/plan.md` describes them.
- `conflict-check` takes one or more ids because a group id counts as its members: the command expands every group id, then refuses fewer than two plans (`needs two or more plans`). `conflict-free` without an id checks every pending plan against the plans in development; with a plan id, every other plan against that plan; with a group id, the group's members in waves. The contract, `aapp help plan`, `docs/reference/02-cli-commands-and-verbs.md` and `CHEATSHEET.md` explain this in plain words, for people and agents alike.

### 2.2 Commit subjects
The `<noun>(<event>):` rule of P-204 §2.

| Command | Today | After |
| :--- | :--- | :--- |
| `plan block` / `unblock` | `plan(refine): <id> blocked on #<n>` / `unblocked from #<n>` | `plan(block): <id> on #<n>` / `plan(unblock): <id> from #<n>` |
| `plan rename` | `plan(refine): <id> renamed to <file>` | `plan(rename): <id> to <file>` |
| `plan queue` | `roadmap: queue <id>` / `roadmap: queue <id> removed` | `plan(queue): <id> …` / `plan(queue): <id> removed` |

`refine` stays the event of `plan commit`, `plan closes` and `plan tdd`.

### 2.3 The result
Every command returns `{ rc, message, data, notices }`:
- `status` the plan lane or the one plan's detail;
- `active` the buffer;
- `conflict-check` and `conflict-free` their documents;
- `freeze`, `start`, `freeze-start`, `done`, `abort` the plan's file, status, branch and commit;
- `commit`, `rename`, `block`, `unblock`, `closes`, `queue`, `rebase` the plan and the commit;
- the `review` words the RFC path or the finding and its state.

`docs/reference/08-output-json.md` gains these documents.

### 2.4 The issues in these runners
- #260: `plan rename`'s own subject fits `aapp.subjectMaxLen` (a long slug is shortened in the subject, never refused).
- #239: `plan status` of a plan whose first line is not its title names the unreadable header and exits 1.
- #273: `plan start` on a plan already in development only checks its protocol block: no change-log line, no plans commit. The `aapp-start` skill says so: a restart of a plan in development continues its work.
- #272: `plan start` of a blocked plan whose `Blocked On` names only closed issues unblocks it first.
- #287: P-216 lets a blocked incubator plan through `tdd` and `freeze`, so its design work goes on; `unblock` refusing an open issue is the rule and stays. What remains: `AAPP::Plan::refuse_unless_incubator` says "…plans can be frozen" for `tdd` too. Its refusal names the verb that refused (`tdd`, `freeze`).

### 🔄 Migration & Compatibility Strategy
- **Compatibility Mode**: `Clean Break`.
- **Fallback Inventory**: `None (Clean Break)`: the leading `closes` action, the leading finding and the `roadmap:` subjects leave the kit.

---

## 🔨 3. Implementation Steps & Execution Checklist
Order: step 4 of P-204, beside P-217, after P-153; P-206, P-208 and P-210 change files of its runners after it.

### 🧪 Required Tests (Failure & Boundary Assertions)
> Test assertions that must fail before implementation and pass upon completion. Format: `path::test_name -> asserts <condition>`

Task 1.1, `aapp plan [ <id> ]`:
- [x] `t/verb/plan.t::test_plan_unknown_id_refused` -> `plan P-999` is refused naming the id, no hints printed, nothing changed (a new call of A003 in `t/actions/E0.pm`)
- [x] `t/verb/plan.t::test_prints_switchboard` -> altered: matches `aapp plan status` alone

Task 1.2, `plan status`:
- [x] `t/verb/plan/status.t::test_status_unreadable_header_refused` -> a stray line before the title: the header named, exit 1

Task 1.4, `plan tdd`:
- [x] `t/verb/plan/tdd.t::test_tdd_refusal_names_tdd` -> `tdd` of a frozen plan is refused naming `tdd`, never "can be frozen"

Task 1.6, `plan start`:
- [x] `t/verb/plan/start.t::test_restart_in_development_writes_nothing` -> A047's `restart`: the plan text and the plans HEAD unchanged (no change-log line, no commit)
- [x] `t/verb/plan/start.t::test_start_unblocks_when_issues_closed` -> `Blocked On` naming only closed issues: the plan is unblocked and starts (a new case in `t/actions/E2.pm`)

Task 1.8, `plan done`:
- [x] `t/verb/plan/done.t::test_done_integrate_words_one_of` -> two of `squash`, `ff`, `hook`, `no-integrate` together are refused before any check

Task 1.11, `plan rename`:
- [x] `t/verb/plan/rename.t::test_rename_long_slug_fits_subject` -> a slug that makes the subject too long still renames; the subject fits `aapp.subjectMaxLen`
- [x] `t/verb/plan/rename.t::test_rename_moves_file_and_repairs_links` -> altered: the subject is `plan(rename): P-1 to P1-fresh-slug.md`

Task 1.12, `plan block`:
- [x] `t/verb/plan/block.t::test_block_sets_status_appends_and_is_idempotent` -> altered: the subject is `plan(block): <id> on #<n>`

Task 1.13, `plan unblock`:
- [x] `t/verb/plan/unblock.t::test_unblock_removes_and_restores_status` -> altered: the subject is `plan(unblock): <id> from #<n>`

Task 1.14, `plan closes`:
- [x] `t/verb/plan/closes.t::test_closes_refusals` -> altered: each refused call in the plan-first form
- [x] `t/verb/plan/closes.t::test_closes_add_and_remove_without_owner_block` -> altered: `closes P-1 add 2`, `closes P-1 remove 2`
- A113 in `t/actions/E6.pm` calls `closes <id> add|remove <num>`; its readers in `t/verb/plan/done.t` keep their assertions: `test_refine_closes_lists_the_issue`, `test_refine_closes_refusals`, `test_refine_closes_remove`, `test_listed_row_is_untouched`, `test_done_archives_listed_issues`, `test_done_unblocks_and_notifies`, `test_plan_not_squashed_for_listed_issue`, `test_already_archived_is_skipped`, `test_issue_on_another_branch_stays_open`

Task 1.15, `plan queue`:
- [x] `t/verb/plan/queue.t::test_queue_seeds_places_moves_and_removes` -> altered: the subjects are `plan(queue): <id> …` and `plan(queue): <id> removed`

Task 1.17, `plan conflict-check`:
- [x] `t/verb/plan/conflict-check.t::test_conflict_check_needs_two` -> one plain plan id is refused with `needs two or more plans`; one group id with two members is checked

Task 2.1, `review draft` and the review words:
- [x] `t/verb/review.t::test_bare_lists_words` -> altered: a bare `aapp review` prints `aapp help review`'s text; `review frob P-5` is refused naming `frob` and `see 'aapp help review'`

Task 2.2, `review flag`:
- [x] `t/verb/review.t::test_flag_numbers_and_marks_outside_targets` -> altered: A611's `flag2` and `flag3` give `file` first
- [x] `t/verb/review.t::test_fix_done_waits_for_amendment` -> altered: its three flags give `file` first
- [x] `t/verb/review.t::test_events_are_logged` -> altered: through A611's `flag3`

### Phase 1: The `plan` commands, one task each
- [x] Task 1.1: `aapp plan [ <id> ]` (`lib/AAPP/Runner/Plan.pm`). Tests: Required Tests, Task 1.1. Checked unchanged: `t/verb/plan.t::test_changes_nothing`.
- [x] Task 1.2: `plan status` (#239); its refusals name `status`. Tests: Required Tests, Task 1.2. Checked unchanged: every test of `t/verb/plan/status.t`.
- [x] Task 1.3: `plan active`. Tests: checked unchanged: every test of `t/verb/plan/active.t`.
- [x] Task 1.4: `plan tdd` (#287, the refusal names `tdd`). Tests: Required Tests, Task 1.4. Checked unchanged: every test of `t/verb/plan/tdd.t`; `t/verb/plan/freeze.t::test_refuses_non_incubator_plan` (the freeze refusal keeps its words).
- [x] Task 1.5: `plan freeze`. Tests: checked unchanged: every test of `t/verb/plan/freeze.t`.
- [x] Task 1.6: `plan start` (#272, #273); the `aapp-start` skill: a restart continues development (#273). Tests: Required Tests, Task 1.6. Checked unchanged: every other test of `t/verb/plan/start.t`, among them `test_restart_keeps_first_base`, `test_restart_keeps_filled_block_and_scratch`, `test_restart_fills_missing_block_and_scratch`, `test_restart_of_started_plan_not_gated_by_blocker`.
- [x] Task 1.7: `plan freeze-start`. Tests: checked unchanged: every test of `t/verb/plan/freeze-start.t`.
- [x] Task 1.8: `plan done`. Tests: Required Tests, Task 1.8. Checked unchanged: the other tests of `t/verb/plan/done.t` (one integrate word each, `no-integrate` alone in `t/actions/E6.pm`), `t/verb/commit.t`'s `plan done P-2 no-integrate` calls.
- [x] Task 1.9: `plan abort`, `reason` a keyword among the tokens. Tests: checked unchanged: every test of `t/verb/plan/abort.t` (`reason` with `confirm` in any order), `t/verb/plan_restore.t`.
- [x] Task 1.10: `plan commit`. Tests: checked unchanged: every test of `t/verb/plan/commit.t`.
- [x] Task 1.11: `plan rename` (#260), subject `plan(rename):`. Tests: Required Tests, Task 1.11. Checked unchanged: `t/verb/plan/rename.t::test_rename_refusals`.
- [x] Task 1.12: `plan block`, subject `plan(block):`. Tests: Required Tests, Task 1.12. Checked unchanged: `t/verb/plan/block.t::test_block_refuses_unknown_or_closed_issue`.
- [x] Task 1.13: `plan unblock`, subject `plan(unblock):`. Tests: Required Tests, Task 1.13. Checked unchanged: `t/verb/plan/unblock.t::test_unblock_refusals`.
- [x] Task 1.14: `plan closes`, the plan first. Tests: Required Tests, Task 1.14.
- [x] Task 1.15: `plan queue`, subject `plan(queue):`. Tests: Required Tests, Task 1.15. Checked unchanged: `t/verb/plan/queue.t::test_queue_refusals`.
- [x] Task 1.16: `plan rebase`. Tests: checked unchanged: every test of `t/verb/plan/rebase.t`.
- [x] Task 1.17: `plan conflict-check`, one or more ids, its `json` check leaves; its help explains the group expansion (§2.1). Tests: Required Tests, Task 1.17. Checked unchanged: every test of `t/verb/plan/conflict-check.t`, among them `test_conflict_check_many_plans_and_group_expands` (one group id).
- [x] Task 1.18: `plan conflict-free`, its `json` check leaves; its help explains the three scopes (§2.1). Tests: checked unchanged: every test of `t/verb/plan/conflict-free.t`, among them `test_conflict_subcommands_json_token_output`.

### Phase 2: The `review` commands, one task each
- [x] Task 2.1: `review draft`; a bare `aapp review` prints its help. Tests: Required Tests, Task 2.1. Checked unchanged: `t/verb/review.t::test_draft_by_id_writes_rfc`, `test_draft_by_slug_quotes_pickup_line`, `test_draft_refusals`, `test_draft_governance_guidance`.
- [x] Task 2.2: `review flag`, the finding last. Tests: Required Tests, Task 2.2. Checked unchanged: `t/verb/review.t::test_flag_appends_signed_finding`, `test_flag_and_fix_refuse_by_status`, `test_flag_beside_own_numbered_section`.
- [x] Task 2.3: `review fix` (`fix`, `fix done`, `fix decline`). Tests: checked unchanged: `t/verb/review.t::test_fix_task_plans_finding`, `test_fix_refuses_non_owner`, `test_fix_done_and_decline`.
- [x] Task 2.4: `review check`. Tests: checked unchanged: `t/verb/review.t::test_check_reports_open_items`, `test_check_reads_decline_with_dash`.

### Phase 3: Contracts and documentation
- [x] Task 3.1: Contracts `lib/docs/verbs/plan.md`, `lib/docs/verbs/review.md`, each form in the help notation; `CHEATSHEET.md`; the group expansion of `conflict-check` and the three scopes of `conflict-free` in plain words (§2.1).
- [x] Task 3.2: The user pages this plan's change touches (P-204 §2): `docs/reference/02-cli-commands-and-verbs.md`, `docs/reference/01-lifecycle-state-machine.md`, `docs/reference/03-configuration-matrix.md`, `docs/reference/07-issue-protocol.md`, `docs/reference/08-output-json.md`, `docs/reference/14-agent-skills-and-slash-commands.md`, `docs/reference/16-group-amendments.md`, `docs/reference/21-review-process.md`, `docs/recipes/troubleshooting/worktree-collision-recovery.md`, `docs/recipes/workflows/plan-and-code-review.md`, `MANUAL.md`; each re-checked against the code at refine.
- [x] Task 3.3: The final member of P-204 gets the clean-up task for the shared texts: the plan and review commands and the lifecycle prefix table in `templates/seeds/AGENTS.md`, and `templates/skills/aapp-review/SKILL.md`.
- [x] Task 3.4: Nothing in `ARCHITECTURE.md` or `.agents/CODEMAP.md`: P-204's `## Architecture & Codemap` holds the changes.

### Phase 4: Verification
- [x] Task 4.1: Full suite (`aapp test strict quiet`); log every finding outside the Target Files as an issue (`aapp issue log`).

---

## 💥 4. Blast Radius & System Boundaries

### 📂 Target Files (Modifications & Additions)
> **Rule for Execution Agent:** You are strictly forbidden from modifying any files outside of this explicit list without prior human approval.
>
> **Authoring rule:** the **first** `backticked path` on a line is the target. Everything after it is prose.
- [ ] `lib/AAPP/Runner/Plan.pm` -> `plan [ <id> ]` and the words (the switch and the aliases are P-153's).
- [ ] `lib/AAPP/Plan.pm` -> `refuse_unless_incubator` names the verb that refused (#287).
- [ ] `lib/AAPP/Runner/Plan/Status.pm` -> Spec and result; #239.
- [ ] `lib/AAPP/Runner/Plan/Active.pm` -> Spec and result.
- [ ] `lib/AAPP/Runner/Plan/Tdd.pm` -> Spec and result.
- [ ] `lib/AAPP/Runner/Plan/Freeze.pm` -> Spec and result.
- [ ] `lib/AAPP/Runner/Plan/Start.pm` -> Spec and result; #272, #273.
- [ ] `lib/AAPP/Runner/Plan/FreezeStart.pm` -> Spec and result.
- [ ] `lib/AAPP/Runner/Plan/Done.pm` -> Spec and result.
- [ ] `lib/AAPP/Runner/Plan/Abort.pm` -> Spec and result.
- [ ] `lib/AAPP/Runner/Plan/Commit.pm` -> Spec and result.
- [ ] `lib/AAPP/Runner/Plan/Rename.pm` -> Spec and result; subject; #260.
- [ ] `lib/AAPP/Runner/Plan/Block.pm` -> Spec and result; subject.
- [ ] `lib/AAPP/Runner/Plan/Unblock.pm` -> Spec and result; subject.
- [ ] `lib/AAPP/Runner/Plan/Closes.pm` -> Plan first; spec and result.
- [ ] `lib/AAPP/Runner/Plan/Queue.pm` -> Spec and result; subjects.
- [ ] `lib/AAPP/Runner/Plan/Rebase.pm` -> Spec and result.
- [ ] `lib/AAPP/Runner/Plan/ConflictCheck.pm` -> Spec and result; its `json` check leaves.
- [ ] `lib/AAPP/Runner/Plan/ConflictFree.pm` -> Spec and result; its `json` check leaves.
- [ ] `lib/AAPP/Runner/Review.pm` -> The review words.
- [ ] `lib/AAPP/Runner/Review/Draft.pm` -> Spec and result.
- [ ] `lib/AAPP/Runner/Review/Flag.pm` -> Finding last; spec and result.
- [ ] `lib/AAPP/Runner/Review/Fix.pm` -> Spec and result.
- [ ] `lib/AAPP/Runner/Review/Check.pm` -> Spec and result.
- [ ] `lib/docs/verbs/plan.md` -> The forms and subjects.
- [ ] `lib/docs/verbs/review.md` -> The forms.
- [ ] `t/verb/plan.t` -> `plan [ <id> ]`.
- [ ] `t/verb/plan/status.t` -> #239.
- [ ] `t/verb/plan/tdd.t` -> #287.
- [ ] `t/verb/plan/start.t` -> #272, #273.
- [ ] `t/verb/plan/done.t` -> The integrate words.
- [ ] `t/verb/plan/rename.t` -> Subject; #260.
- [ ] `t/verb/plan/block.t` -> Subject.
- [ ] `t/verb/plan/unblock.t` -> Subject.
- [ ] `t/verb/plan/closes.t` -> Plan first.
- [ ] `t/verb/plan/queue.t` -> Subjects.
- [ ] `t/verb/plan/conflict-check.t` -> Two ids.
- [ ] `t/verb/review.t` -> `flag` form; the bare noun.
- [ ] `t/actions/E0.pm` -> A003's call with an unknown id.
- [ ] `t/actions/E2.pm` -> The blocked-on-closed-issues start case.
- [ ] `t/actions/E6.pm` -> A113's `closes` calls, plan first.
- [ ] `CHEATSHEET.md` -> The forms.
- [ ] `docs/reference/02-cli-commands-and-verbs.md` -> The plan and review forms and the subjects.
- [ ] `docs/reference/01-lifecycle-state-machine.md` -> The lifecycle forms.
- [ ] `docs/reference/03-configuration-matrix.md` -> Forms named beside the keys.
- [ ] `docs/reference/07-issue-protocol.md` -> `plan closes` form.
- [ ] `docs/reference/08-output-json.md` -> The plan and review documents.
- [ ] `docs/reference/14-agent-skills-and-slash-commands.md` -> `aapp-review` skill.
- [ ] `docs/reference/16-group-amendments.md` -> `plan abort` of a member.
- [ ] `docs/reference/21-review-process.md` -> `review flag` form.
- [ ] `docs/recipes/troubleshooting/worktree-collision-recovery.md` -> `plan abort`.
- [ ] `docs/recipes/workflows/plan-and-code-review.md` -> `review flag` form.
- [ ] `MANUAL.md` -> The plan commands.
- [ ] `templates/skills/aapp-start/SKILL.md` -> A restart continues development (#273).
- [x] `lib/AAPP/Runner/Plan/Tdd.pm` -> R16 (by P-153)

### 🧪 Required Test Files
> Test files that must prove this plan's failure cases. Frozen with the blast radius.
- `t/verb/plan.t`
- `t/verb/plan/status.t`
- `t/verb/plan/tdd.t`
- `t/verb/plan/start.t`
- `t/verb/plan/done.t`
- `t/verb/plan/rename.t`
- `t/verb/plan/block.t`
- `t/verb/plan/unblock.t`
- `t/verb/plan/closes.t`
- `t/verb/plan/queue.t`
- `t/verb/plan/conflict-check.t`
- `t/verb/review.t`

### 🛑 Out of Bounds (Do Not Touch)
- [ ] `lib/AAPP/Hooks/WriteGuard.pm` -> Unchanged.
- [ ] `lib/AAPP/Runner/Plan/Draft.pm` -> Moved by P-153.
- [ ] `lib/AAPP/Runner/Plan/Restore.pm` -> Moved by P-153.
- [ ] `templates/seeds/AGENTS.md` -> A shared text, the final member's (Task 3.3).
- [ ] `templates/skills/aapp-review/SKILL.md` -> A shared text, the final member's (Task 3.3).

### Amendments
- R16 2026-11-26 · `lib/AAPP/Runner/Plan/Tdd.pm` · plan draft returns a result (P-153 §2.9): tdd's auto-draft renders it and takes its return number (by P-153, landed `3e560551`)
- **DEV-1** 2026-11-27 · #273: a start on a plan already in development writes nothing to it and commits nothing: no protocol block check or fill. A missing or broken block is the plan reader's refusal (P-227). It binds the buffer and writes the scratch file only when missing. This removes P-152 DEV-1's fill of what is missing.
- **DEV-2** 2026-11-27 · #260: plan rename's subject is always 'plan(rename): <id> file renamed', the new file name in the body; nothing is shortened, so every rename subject is the same.
- **DEV-3** 2026-11-27 · Task 2.1: a bare 'aapp review' answers the short advisory 'aapp review <word>: draft, flag, fix, check; see aapp help review', exit 0, not the whole help; the same advisory kit-wide is P-220 Task 4.6.

---

## ❓ 5. Open Questions (Optional / Gate)
*(None — design is fully specified)*

---

## 📦 6. Change Log & Refinement History
* **2026-11-27:** Plan frozen and activated into ⚡ In Development via freeze-start.
* **2026-11-27:** Tests trimmed: the old-form refusals (`closes`, `flag`) and the bare-text `abort` refusal go with their tests; the block, unblock and queue subjects are checked in their existing tests; the switchboard test matches `aapp plan status` alone.
* **2026-11-27:** Checked against the landed members: `plan status` refusals name `status` (no test: a clean break); the review pages `21-review-process.md` and `plan-and-code-review.md` join Task 3.2; #273's skill half (`aapp-start`) joins Task 1.6, Out of Bounds names the two shared texts.
* **2026-11-25:** Test inventory: new and altered tests in §3 Required Tests by task, the tests kept green named per task; `conflict-check` takes one or more ids (a group id counts as its members) and its help explains it; three action files join the Target Files, the six checked-only test files leave them; the test files in §4.
* **2026-11-24:** The short forms are aliases (P-153); `plan start`, `freeze-start` and `done` pass through P-153's kind switch, and this plan moves the plan-kind modules behind it.
* **2026-11-24:** Aligned with P-204 §2: every `plan` and `review` command no member before it moves, one task each, through `args_read` and the result renderer; `plan abort` keeps `[ reason "<text>" ]`; the help notation; #260, #239, #272, #273, #287 (its refusal text); `plan <unknown-id>` refused; the shared texts go to the final member.
* **2026-11-23:** The user documentation its change touches is this plan's own work: the pages join the Target Files, with a task (P-204 §2).
* **2026-11-23:** Cut from P-156 (Argument Order) for group P-204; command forms agreed in chat; the test inventory follows at refine, once the members before it have landed.
