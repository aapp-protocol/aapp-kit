# 🗺️ Plan P-214: Plan Arguments
* **Created:** 2026-11-23 | **Last Refined:** 2026-11-24
* **Target Issue / Milestone:** none
* **Plan ID:** P-214
* **Changelog:** Changed: every plan and review command reads the grammar and answers through the result renderer; plan closes names the plan first; review flag takes its finding last; plan block, unblock, rename and queue commits name their event
* **Commit Mode:** microcommits
* **Changelog Mode:** plan
* **Status:** 🟣 Under Review
* **Also Closes:** #260, #239, #272, #273, #287
* **Base:** none
* **Group:** P-204
* **Commits:** none
<!-- AAPP-PROTOCOL:START v0.9.0 -->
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
| `plan conflict-check <id> <id>… [json]` | `plan conflict-check <id> <id> [ <id> ]...` |
| `plan conflict-free [<id> \| <group>] [json]` | `plan conflict-free [ <id> ]` |
| `review draft (<id> \| <slug>)` | unchanged form |
| `review flag <id> "<finding>" [file <path>]` | `review flag <id> [ file <path> ] "<finding>"` |
| `review fix <id> F<n> "<task>"`, `fix done <id> F<n>`, `fix decline <id> F<n> "<reason>"` | unchanged forms |
| `review check <id>` | unchanged form |

- The short forms (`aapp draft`, `aapp tdd`, `aapp freeze`, `aapp start`, `aapp freeze-start`, `aapp done`, `aapp active`) are aliases of `aapp plan <word>` in `lib/aliases.tsv` (P-153), so they read the same specs. `plan start`, `freeze-start` and `done` pass through P-153's kind switch; this plan moves the plan-kind modules behind it (`Plan::Start`, `Plan::FreezeStart`, `Plan::Done`) to their specs and results.
- `plan [ <id> ]` keeps the switchboard. An id that names no plan is refused (the switchboard's own hints no longer echo an unknown name).
- `conflict-check` and `conflict-free` lose their own `json` checks; their documents stay as `lib/docs/verbs/plan.md` describes them.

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
- #273: `plan start` on a plan already in development only checks its protocol block: no change-log line, no plans commit.
- #272: `plan start` of a blocked plan whose `Blocked On` names only closed issues unblocks it first.
- #287: P-216 lets a blocked incubator plan through `tdd` and `freeze`, so its design work goes on; `unblock` refusing an open issue is the rule and stays. What remains: `AAPP::Plan::refuse_unless_incubator` says "…plans can be frozen" for `tdd` too. Its refusal names the verb that refused (`tdd`, `freeze`).

### 🔄 Migration & Compatibility Strategy
- **Compatibility Mode**: `Clean Break`.
- **Fallback Inventory**: `None (Clean Break)`: the leading `closes` action, the leading finding and the `roadmap:` subjects leave the kit.

---

## 🔨 3. Implementation Steps & Execution Checklist
Order: step 4 of P-204, beside P-217, after P-153; P-206, P-208 and P-210 change files of its runners after it. The tests already in `t/verb/plan/*.t`, `t/verb/plan_restore.t` and `t/verb/review.t` for each command (`lib/docs/verbs/plan.md`, `review.md`) are listed at refine with `aapp tdd`, against the test files the members before it leave; the new and changed tests are named here.

### 🧪 Required Tests (Failure & Boundary Assertions)
> Test assertions that must fail before implementation and pass upon completion. Format: `path::test_name -> asserts <condition>`

### Phase 1: The `plan` commands, one task each
- [ ] Task 1.1: `aapp plan [ <id> ]` (`lib/AAPP/Runner/Plan.pm`). Test: `t/verb/plan.t::test_plan_unknown_id_refused` -> an id that names no plan is refused, nothing printed but the refusal.
- [ ] Task 1.2: `plan status` (#239). Test: `t/verb/plan/status.t::test_status_unreadable_header_refused` -> a stray line before the title: the header named, exit 1.
- [ ] Task 1.3: `plan active`. Tests: its tests in `t/verb/plan/active.t`, named at refine.
- [ ] Task 1.4: `plan tdd` (#287, the refusal names `tdd`). Test: `t/verb/plan/tdd.t::test_tdd_refusal_names_tdd` -> `tdd` of a frozen plan is refused naming `tdd`, never "can be frozen".
- [ ] Task 1.5: `plan freeze`. Tests: its tests in `t/verb/plan/freeze.t`, named at refine.
- [ ] Task 1.6: `plan start` (#272, #273). Tests:
  - `t/verb/plan/start.t::test_restart_in_development_writes_nothing` -> a second `start` checks the protocol block only: no change-log line, no commit
  - `t/verb/plan/start.t::test_start_unblocks_when_issues_closed` -> `Blocked On` naming only closed issues: the plan is unblocked and starts
- [ ] Task 1.7: `plan freeze-start`. Tests: its tests in `t/verb/plan/freeze-start.t`, named at refine.
- [ ] Task 1.8: `plan done`. Test: `t/verb/plan/done.t::test_done_integrate_words_one_of` -> two of `squash`, `ff`, `hook`, `no-integrate` together are refused.
- [ ] Task 1.9: `plan abort`, `reason` last among its keywords. Test: `t/verb/plan/abort.t::test_abort_reason_keyword` -> `reason "<text>"` after the tokens is recorded; a bare text is refused.
- [ ] Task 1.10: `plan commit`. Tests: its tests in `t/verb/plan/commit.t`, named at refine.
- [ ] Task 1.11: `plan rename` (#260), subject `plan(rename):`. Tests:
  - `t/verb/plan/rename.t::test_rename_subject` -> `plan(rename): <id> to <file>`
  - `t/verb/plan/rename.t::test_rename_long_slug_fits_subject` -> a slug that makes the subject too long still renames; the subject fits `aapp.subjectMaxLen`
- [ ] Task 1.12: `plan block`, subject `plan(block):`. Test: `t/verb/plan/block.t::test_block_subject` -> `plan(block): <id> on #<n>`.
- [ ] Task 1.13: `plan unblock`, subject `plan(unblock):`. Test: `t/verb/plan/unblock.t::test_unblock_subject` -> `plan(unblock): <id> from #<n>`.
- [ ] Task 1.14: `plan closes`, the plan first. Test: `t/verb/plan/closes.t::test_closes_plan_first` -> `closes <id> add <num>` and `closes <id> remove <num>` work; the action before the plan is refused.
- [ ] Task 1.15: `plan queue`, subject `plan(queue):`. Test: `t/verb/plan/queue.t::test_queue_subjects` -> `plan(queue): <id> …` and `plan(queue): <id> removed`.
- [ ] Task 1.16: `plan rebase`. Tests: its tests in `t/verb/plan/rebase.t`, named at refine.
- [ ] Task 1.17: `plan conflict-check`, its `json` check leaves. Test: `t/verb/plan/conflict-check.t::test_conflict_check_needs_two` -> one id is refused.
- [ ] Task 1.18: `plan conflict-free`, its `json` check leaves. Tests: its tests in `t/verb/plan/conflict-free.t`, named at refine.

### Phase 2: The `review` commands, one task each
- [ ] Task 2.1: `review draft`. Tests: its tests in `t/verb/review.t`, named at refine.
- [ ] Task 2.2: `review flag`, the finding last. Test: `t/verb/review.t::test_flag_finding_last` -> `file <path>` before the finding; the finding before `file` is refused.
- [ ] Task 2.3: `review fix` (`fix`, `fix done`, `fix decline`). Tests: its tests in `t/verb/review.t`, named at refine.
- [ ] Task 2.4: `review check`. Tests: its tests in `t/verb/review.t`, named at refine.

### Phase 3: Contracts and documentation
- [ ] Task 3.1: Contracts `lib/docs/verbs/plan.md`, `lib/docs/verbs/review.md`, each form in the help notation; `CHEATSHEET.md`.
- [ ] Task 3.2: The user pages this plan's change touches (P-204 §2): `docs/reference/02-cli-commands-and-verbs.md`, `docs/reference/01-lifecycle-state-machine.md`, `docs/reference/03-configuration-matrix.md`, `docs/reference/07-issue-protocol.md`, `docs/reference/08-output-json.md`, `docs/reference/14-agent-skills-and-slash-commands.md`, `docs/reference/16-group-amendments.md`, `docs/recipes/troubleshooting/worktree-collision-recovery.md`, `MANUAL.md`; each re-checked against the code at refine.
- [ ] Task 3.3: The final member of P-204 gets the clean-up task for the shared texts: the plan and review commands and the lifecycle prefix table in `templates/seeds/AGENTS.md`, and `templates/skills/aapp-review/SKILL.md`.
- [ ] Task 3.4: Nothing in `ARCHITECTURE.md` or `.agents/CODEMAP.md`: P-204's `## Architecture & Codemap` holds the changes.

### Phase 4: Verification
- [ ] Task 4.1: Full suite (`aapp test strict quiet`); log every finding outside the Target Files as an issue (`aapp issue log`).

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
- [ ] `t/verb/plan/active.t` -> Checked.
- [ ] `t/verb/plan/tdd.t` -> #287.
- [ ] `t/verb/plan/freeze.t` -> Checked.
- [ ] `t/verb/plan/start.t` -> #272, #273.
- [ ] `t/verb/plan/freeze-start.t` -> Checked.
- [ ] `t/verb/plan/done.t` -> The integrate words.
- [ ] `t/verb/plan/abort.t` -> `reason` keyword.
- [ ] `t/verb/plan/commit.t` -> Checked.
- [ ] `t/verb/plan/rename.t` -> Subject; #260.
- [ ] `t/verb/plan/block.t` -> Subject.
- [ ] `t/verb/plan/unblock.t` -> Subject.
- [ ] `t/verb/plan/closes.t` -> Plan first.
- [ ] `t/verb/plan/queue.t` -> Subjects.
- [ ] `t/verb/plan/rebase.t` -> Checked.
- [ ] `t/verb/plan/conflict-check.t` -> Two ids.
- [ ] `t/verb/plan/conflict-free.t` -> Checked.
- [ ] `t/verb/review.t` -> `flag` form.
- [ ] `CHEATSHEET.md` -> The forms.
- [ ] `docs/reference/02-cli-commands-and-verbs.md` -> The plan and review forms and the subjects.
- [ ] `docs/reference/01-lifecycle-state-machine.md` -> The lifecycle forms.
- [ ] `docs/reference/03-configuration-matrix.md` -> Forms named beside the keys.
- [ ] `docs/reference/07-issue-protocol.md` -> `plan closes` form.
- [ ] `docs/reference/08-output-json.md` -> The plan and review documents.
- [ ] `docs/reference/14-agent-skills-and-slash-commands.md` -> `aapp-review` skill.
- [ ] `docs/reference/16-group-amendments.md` -> `plan abort` of a member.
- [ ] `docs/recipes/troubleshooting/worktree-collision-recovery.md` -> `plan abort`.
- [ ] `MANUAL.md` -> The plan commands.

### 🧪 Required Test Files
> Test files that must prove this plan's failure cases. Frozen with the blast radius.

### 🛑 Out of Bounds (Do Not Touch)
- [ ] `lib/AAPP/Hooks/WriteGuard.pm` -> Unchanged.
- [ ] `lib/AAPP/Runner/Plan/Draft.pm` -> Moved by P-153.
- [ ] `lib/AAPP/Runner/Plan/Restore.pm` -> Moved by P-153.
- [ ] `templates/` -> The shared texts are the final member's (Task 3.3).

---

## ❓ 5. Open Questions (Optional / Gate)
*(None — design is fully specified)*

---

## 📦 6. Change Log & Refinement History
* **2026-11-24:** The short forms are aliases (P-153); `plan start`, `freeze-start` and `done` pass through P-153's kind switch, and this plan moves the plan-kind modules behind it.
* **2026-11-24:** Aligned with P-204 §2: every `plan` and `review` command no member before it moves, one task each, through `args_read` and the result renderer; `plan abort` keeps `[ reason "<text>" ]`; the help notation; #260, #239, #272, #273, #287 (its refusal text); `plan <unknown-id>` refused; the shared texts go to the final member.
* **2026-11-23:** The user documentation its change touches is this plan's own work: the pages join the Target Files, with a task (P-204 §2).
* **2026-11-23:** Cut from P-156 (Argument Order) for group P-204; command forms agreed in chat; the test inventory follows at refine, once the members before it have landed.
