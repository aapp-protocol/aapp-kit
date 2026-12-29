# 🗺️ Plan P-254: Plans Write Lock
* **Created:** 2026-12-27
* **Last Refined:** 2026-12-29
* **Target Issue:** #251
* **Plan ID:** P-254
* **Changelog:** Fixed: commands that commit in `.plans` at the same time wait for each other (up to `aapp.lockWait`) instead of failing on Git's `index.lock`
* **Commit Mode:** microcommits
* **Changelog Mode:** plan
* **Status:** ⚡ In Development
* **Base:** `0cec34d6` (develop)
* **Worktree:** .workspace/P254 (plan/P254-plans-write-lock)
* **Commits:** `ee565247`, `4b6b4b51`
<!-- AAPP-PROTOCOL:START v0.9.0 -->
<!-- AAPP-INVARIANTS v0.9.0 -->
> ### ⚡ Critical Execution Invariants (Read Before Writing Code)
> 1. **Blast Radius Lock**: You are strictly confined to the files listed under `### 📂 Target Files`. If write-guard refuses an edit, **do NOT bypass it** with shell scripts or sed — ask the user to add the file to Target Files first.
> 2. **Changelog Requirement**: Every commit touching source code **must** update `CHANGELOG.md` (or `.plans/CHANGELOG.md`). Run syntax checks and automated tests *before* updating the changelog.
> 3. **Attribution Trailer**: Respect configured repo attribution (`git config aapp.aiAttribution`: `none | lax | strict | notes`). When operating in `lax` or `strict` mode, AI commits must carry standard emailless semantic trailers (`AI-Agent:`, `AI-Vendor:`, `AI-Model:`). Synthetic emails are forbidden.
> 4. **Plan-Bound Commits**: Commit implementation with `aapp commit [ note "<text>" ] [ agent <Agent> vendor <Vendor> model <Model> ] "<msg>"` (or set `AAPP_AGENT_*`) so the plan records its commits. Never stage or commit the plan file yourself — the helper commits it alone. `aapp done` archives only recorded work.
> 5. **Mid-Execution Bugs**:
>    - *Non-blocking* (a bug, gap or stale text, including outside your Target Files): do not fix it; log it as an issue (`aapp issue log <sev> <type> file <path> [ file <path> ]... "<symptom>"`) and continue your plan.
>    - *Blocking and unrelated to this plan's change* (even in one of your own Target Files): run `aapp issue hotfix file <path> [ file <path> ]... "<symptom>"` (`plan` after `hotfix` when it clearly needs its own plan) and stop; it logs the issue, queues it and blocks this plan (in a single checkout it also stashes your uncommitted work in those files). The fix runs in the main checkout (`aapp issue fix next-blocker`).
>    - *Caused by this plan's change, or in code it must rewrite anyway*: that is plan work; fix it here.
> 6. **User Documentation Sync**: If your implementation introduces or alters user-facing behavior, CLI commands/options, configuration flags, or operational workflows, you **must** update documentation in accordance with the locations and conventions defined in `.agents/PROJECT.MD` (e.g. `MANUAL.md`, `README.md`, or `docs/`). End users and adopters must never be left guessing about new or changed system behavior. Documentation files and `.agents/PROJECT.MD` are always-allowed workspace invariants.
> 7. **Architecture & Codemap Sync**: If your implementation introduces new files, functions, CLI verbs, or alters architectural boundaries, you **must** update `ARCHITECTURE.md` and `.agents/CODEMAP.md` (or repo-root `CODEMAP.md`). Both files are always-allowed workspace invariants. A group member (`* **Group:**`) leaves both to its group plan's `## Architecture & Codemap` section, which the group's `done` applies.
> 8. **Fail-Closed Invariant**: Silent fallbacks (`|| true`, `|| pwd`, unchecked defaults, empty catch blocks) are strictly prohibited. Every operation must fail closed with a clear diagnostic unless a fallback is explicitly justified in code comments and registered under §2's Fallback Inventory.
> 9. **Execution Scratchpad (Optional Helper)**: Use `.plans/pickup/scratch/<plan-id>.md` as a shared working board when a task benefits from it—jotting notes, edge cases, or breaking a large §3 task into micro-tasks to resume across sessions or delegate to subagents (tick the §3 task only once its micro-tasks are verified). Check it when resuming if non-empty, and update its `Handoff State` before yielding. Out-of-scope findings still follow Invariant 5 at once, and anything that must last goes into the plan or a commit before done/abort removes the file; never cite the scratch file in a plan, a commit or the changelog.
> 10. **Project Rules**: Apply every rule in `.agents/PROJECT.MD` while implementing: its conventions, checks and documentation targets bind this plan as much as the invariants above.
<!-- AAPP-PROTOCOL:END -->

---

## 1. Context & Architectural Goal
Commands that write in `.plans` already lease each plan and ledger file from its first write to its commit, so none works from a stale read. The worktree's Git index is shared and has no such guard: two commands that commit different files at the same moment meet on Git's `index.lock`. The commit step retries, the stage step does not, so the second command fails and rolls back or leaves its edit uncommitted. The clean-up after a failure hits the same lock, and the one in `aapp done` resets the whole index, another command's staged file included.

**Goal:** commands that commit in `.plans` take turns. The second waits for the first, up to `aapp.lockWait`, and then commits. An `aapp` that a git hook runs inside such a commit borrows the locks of the command that is committing.

---

## 2. Technical Blueprint

### The lock
One named lock, `plans-index`, taken with `AAPP::Paths::lock_acquire`: the wait (`aapp.lockWait`), the take-over of a holder that is gone and the refusal text are the ones every named lock has.

`AAPP::CommitEngine::with_plans_index($code)` is the only place that takes it. It runs `$code` under the lock, releases it, also when the code dies (the error is passed on), and returns what the code returns; `(RETURN_FAIL, $message)` when the lock is still held at the limit, the code not run. A nested call runs its code at once, under the outer call's lock.

### Lock order
The index lock is the innermost lock: code that holds it takes no lease and no other named lock. `plans_commit` therefore keeps this order:
1. the lease gate (`commit_leases`), which may wait for another command;
2. the commit message with its attribution trailers;
3. under the lock: stage, commit, and on failure unstage;
4. after the lock: the leases released, the log event.

`AAPP::Git::Index` does not know the lock. The pre-commit hook stages through it while its own `aapp` command holds the lock, and must not wait for it.

### Git's own `index.lock`
A person's `git` or an editor may still hold it. The present retry (`PLANS_COMMIT_ATTEMPTS`, `PLANS_COMMIT_RETRY_DELAY`) stays for them and covers the stage step too, through one private helper used by both steps.

### Unstaging
`AAPP::CommitEngine::plans_unstage(\@paths)` (no paths: the whole index) replaces every direct unstage in the plans worktree. With nothing staged it returns at once, without the lock, so a command refused at the wait limit does not wait a second time while it rolls back. It returns `(RETURN_OK, '')`, or a failure with its message, which the callers print in their warning.

### Other writers of the index
- `AAPP::Issue::_record_switch` (the tracker becomes the record): from its check for staged changes to its commit or its undo, under one `with_plans_index`; the confirmation prompt comes before it.
- `AAPP::Lease::lease_recover`: its `git restore --staged --worktree` runs under the lock. When the lock is refused or git fails it warns and does not say "restored"; the commit gate then refuses the file as edited.

### The wait step
`lock_acquire` waits in steps of 2, 3, 4 … seconds, long for a commit that takes under a second. It takes an optional fifth argument, the first step in seconds (default `LOCK_FIRST_STEP`), and sleeps fractions. `with_plans_index` passes `PLANS_INDEX_FIRST_STEP` (0.2). The other named locks keep their steps.

### Locks lent to git hooks
Git runs the hooks of `.plans` (`pre-commit`, `commit-msg`, `post-commit`) while the command that commits holds the index lock and waits for them. An `aapp` in such a hook cannot queue behind it: each would wait for the other. It borrows the locks instead, as an `aapp` in a lifecycle hook borrows the file leases.

- **The loan:** `with_plans_index` sets `AAPP_PLANS_INDEX_LENDER` (its PID) for the time its code runs; `plans_commit` also gives the commit's environment the file leases, `AAPP_LOCK_LEASES` (`AAPP::Lease::lease_records_json`), and takes them back with `leases_back` after the commit, refused or not.
- **The check:** `AAPP::Paths::lock_lent($name)` is true when the lender named in the environment is another process, alive, and the present holder of the lock. It is asked at each use, never remembered.
- **The borrower:** `with_plans_index` runs its code at once when the lock is lent. It takes no lock, releases none, and leaves the lender's PID in the environment for its own hooks.
- **A loan that has ended:** a command the hook left running in the background finds the lock released or held by another. It queues like any command. A file lease that has ended is refused, as today.
- **No waiting on a loan:** while the index lock is lent to it, a command waits for no other lock of the kit. The holder may itself be waiting for the index, which is free only after the hook. `lock_wait` returns 0 and `lock_acquire` caps its limit at 0, the issue lock's own wait included; the refusal names the holder and says the command runs in a git hook of a `.plans` commit.
- **Every other command** queues for the index lock, up to `aapp.lockWait`.

What a hook can do:

| Hook | `aapp`, or plain `git commit`, that commits in `.plans` |
|---|---|
| `post-commit` | Both commits land. |
| `pre-commit`, `commit-msg` | The hook's commit lands, then git refuses the outer one, because the branch has moved. This is git's behaviour, with or without the lock; commit from `post-commit`. |

The kit does not restrict a plain `git commit`: it asks for no kit lock and meets only git's own. A hook that commits must stop its own recursion, since its commit runs the hook again.

### 🔄 Migration & Compatibility Strategy
- **Compatibility Mode**: `Clean Break` (Default)
- **Fallback Inventory**: `None (Clean Break)`

---

## 🔨 3. Implementation Steps & Execution Checklist

### Phase 1: The lock
- [ ] Task 1.1: `t/core/paths.t`: `test_lock_first_step`, seen failing first (a first step of 0.2 takes a lock let go after 0.5 seconds in under 2 seconds; without the argument the first step is `LOCK_FIRST_STEP`); then the argument in `lib/AAPP/Paths.pm` and its line in `lib/docs/core/paths.md`.
- [ ] Task 1.2: New suite `t/core/commit_engine.t` with its contract `lib/docs/core/commit_engine.md`, each test seen failing first:
  - `test_parallel_commits_all_land`: with a slow pre-commit hook in `.plans`, four commands committing four files at once all exit 0, one commit each, nothing left staged or changed.
  - `test_held_index_refuses_at_limit`: held by a live process with `aapp.lockWait` 0, the commit is refused naming `aapp.lockWait`; nothing is staged, the edit stays.
  - `test_dead_holder_taken_over`: a lock whose holder is gone is taken over and the commit lands.
  - `test_foreign_index_lock_retried`: an `index.lock` removed after one second does not fail the stage step; one that stays does, with git's message.
  - `test_lock_released_after_failure`: a commit refused by a hook, and code that dies, leave no lock and no staged path.
  - `test_lease_wait_holds_no_index`: while one command waits for a leased plan file, another commits a different file.
  - `test_unstage`: nothing staged returns at once while the lock is held; a staged path is unstaged only after the holder lets go.
- [ ] Task 1.3: In `t/core/paths.t`, `test_lock_lent`, seen failing first: true for a live lender that holds the lock; false for this process, a dead lender, a released lock and another holder; while lent, `lock_wait` is 0 and a held lock is refused at once, the issue lock included. Then `lock_lent` and the two limits in `lib/AAPP/Paths.pm`, the refusal in `lib/AAPP/Lease.pm`, and the lines in `lib/docs/core/paths.md`.
- [ ] Task 1.4: `with_plans_index`, `plans_unstage`, the retry helper and the new order of `plans_commit` in `lib/AAPP/CommitEngine.pm`; `PLANS_INDEX_FIRST_STEP` in `lib/AAPP/Constants.pm`.
- [-] Task 1.5: The loan in `lib/AAPP/CommitEngine.pm`, its tests in `t/core/commit_engine.t`, each seen failing first: (DEV-1)
  - `test_post_commit_hook_borrows`: a `post-commit` hook in `.plans` runs an `aapp` that commits another file, and one that commits the file being committed; all commits land without a wait, and the lock is free afterwards.
  - `test_borrower_keeps_lock`: while the hook runs, after its `aapp` has ended, a third command still waits.
  - `test_background_child_queues`: a command the hook leaves in the background, starting its commit after the outer one ended, takes the lock as its own; held by another, it waits.
  - `test_borrower_never_waits`: the hook's `aapp` needs a file that a second command holds while that one waits for the index; the hook's is refused at once, the outer and the second commit land.
  - `test_pre_commit_nested_commit`: the hook's commit lands, the outer one is refused with git's message; no lock, lease or staged path is left.
  - `test_plain_git_in_hook`: a plain `git commit` in `post-commit` lands.

### Phase 2: The other writers
- [ ] Task 2.1: `plans_unstage` in place of the direct unstage in `lib/AAPP/Plan.pm` (the start rollback, the refresh lines, the restore), `lib/AAPP/Runner/Plan/Done.pm`, `lib/AAPP/Runner/Plan/Abort.pm`, `lib/AAPP/Runner/Amend.pm` and `lib/AAPP/Runner/Group/Refresh.pm`. The suites `plan`, `amend` and `group` pass unchanged, their cases with a locked index included.
- [ ] Task 2.2: `_record_switch` in `lib/AAPP/Issue.pm` under `with_plans_index`; the suites `issue` and `offline` pass unchanged.
- [ ] Task 2.3: `t/core/lease.t`: `test_recovery_waits_for_index`, seen failing first (a gone holder's plan file is restored only after the index lock is let go; at the limit a warning, and the commit is refused); then `lease_recover` in `lib/AAPP/Lease.pm` and its lines in `lib/docs/core/lease.md`.

### Phase 3: Documentation & Verification
- [ ] Task 3.1: For agents:
  - `templates/seeds/AGENTS.md`, under the `.plans` commit conventions: commands that commit in `.plans` queue by themselves, so a wait is not a failure and `index.lock` is never deleted by hand; an `aapp` in a git hook borrows the lock; commit from `post-commit`, never from `pre-commit`.
  - `lib/docs/verbs/hooks.md` (printed by `aapp help hooks full`): what a git hook of `.plans` may run, and the refusal on a loan.
  - `lib/docs/verbs/commit.md`: the index lock line under Failure modes.
- [ ] Task 3.2: For people:
  - `docs/reference/04-plugin-and-hook-engine.md`, section "Lent Locks": the loan to git hooks, `AAPP_PLANS_INDEX_LENDER`, the table of §2, background commands, the recursion guard, and a short `post-commit` example.
  - `docs/reference/03-configuration-matrix.md`: `aapp.lockWait` names the `.plans` index lock, and that a borrower does not wait.
  - `docs/guides/01-troubleshooting.md`: a new section with the symptoms (a wait or refusal for the `.plans` index; a hook's command refused; a commit refused because a `pre-commit` hook committed), each with its cause and fix.
  - `CHEATSHEET.md`, the hooks section: one line with the rule and a link.
- [ ] Task 3.3: `ARCHITECTURE.md` (plan and ledger file writes; the commit engine) and `.agents/CODEMAP.md` (`CommitEngine.pm`, `Lease.pm`, `Paths.pm`): the lock, its owner, the lock order and the loan.
- [ ] Task 3.4: Search `lib/` for index writes in the plans worktree outside `AAPP::CommitEngine`: only those §4 names as out of bounds are left.
- [ ] Task 3.5: Run the full `aapp test`; all pass.

---

## 💥 4. Blast Radius & System Boundaries

### 📂 Target Files (Modifications & Additions)
> **Rule for Execution Agent:** You are strictly forbidden from modifying any files outside of this explicit list without prior human approval.
- [ ] `lib/AAPP/CommitEngine.pm` -> `with_plans_index`, `plans_unstage`, the retry helper, the order of `plans_commit`, the loan to git hooks.
- [ ] `lib/AAPP/Paths.pm` -> The first step of `lock_acquire`; `lock_lent` and the limits on a loan.
- [ ] `lib/AAPP/Constants.pm` -> `PLANS_INDEX_FIRST_STEP`.
- [ ] `lib/AAPP/Lease.pm` -> `lease_recover` under the lock; the refusal on a loan.
- [ ] `lib/AAPP/Issue.pm` -> `_record_switch` under the lock.
- [ ] `lib/AAPP/Plan.pm` -> `plans_unstage` in three rollbacks.
- [ ] `lib/AAPP/Runner/Plan/Done.pm` -> `plans_unstage` in the rollback.
- [ ] `lib/AAPP/Runner/Plan/Abort.pm` -> `plans_unstage` in the rollback.
- [ ] `lib/AAPP/Runner/Amend.pm` -> `plans_unstage` after a refused decision.
- [ ] `lib/AAPP/Runner/Group/Refresh.pm` -> `plans_unstage` after a refused refresh.
- [ ] `t/core/commit_engine.t` -> The new suite.
- [ ] `t/core/paths.t` -> `test_lock_first_step`, `test_lock_lent`.
- [ ] `t/core/lease.t` -> `test_recovery_waits_for_index`.
- [ ] `lib/docs/core/commit_engine.md` -> The contract of the engine and its tests.
- [ ] `lib/docs/core/paths.md` -> `lock_lent`, the limits and the new tests' lines.
- [ ] `lib/docs/core/lease.md` -> The recovery and its test's line.
- [ ] `lib/docs/verbs/commit.md` -> The failure line.
- [ ] `lib/docs/verbs/hooks.md` -> Git hooks of `.plans` that run `aapp`.
- [ ] `templates/seeds/AGENTS.md` -> The rule for agents.
- [ ] `docs/reference/03-configuration-matrix.md` -> `aapp.lockWait`.
- [ ] `docs/reference/04-plugin-and-hook-engine.md` -> The loan to git hooks.
- [ ] `docs/guides/01-troubleshooting.md` -> The new section.
- [ ] `CHEATSHEET.md` -> The rule in one line.
- [ ] `ARCHITECTURE.md` -> The lock, the lock order and the loan.
- [ ] `.agents/CODEMAP.md` -> The three modules' entries.

### 🛑 Out of Bounds (Do Not Touch)
- [ ] `lib/AAPP/Git/Index.pm` -> It stays free of kit locks; the pre-commit hook uses it under the lock.
- [ ] `lib/AAPP/LockBroker.pm` -> The file leases are complete as they are.
- [ ] `lib/AAPP/Runner/Init.pm` -> Setup commits several worktrees and only warns when one fails.
- [ ] `lib/AAPP/Sync.pm` -> A pull or push would hold the lock over the network; git's own lock guards it.
- [ ] `lib/AAPP/Runner/Release.pm` -> Its restore of the `.plans` checkout is part of a release's undo, run alone.

### Amendments
- **DEV-1** 2026-12-29 · a commit made in a pre-commit hook leaves the hook's file staged once git refuses the outer commit; that is git's doing, so it is documented with its fix (git -C .plans reset -q), not cleaned by the kit
- **DEV-2** 2026-12-29 · task 3.4 found one more writer of the .plans index, the stashes of pause and resume; they stay outside the lock like sync: git's own lock guards them and a refused stash undoes the pause

---

## ❓ 5. Open Questions (Optional / Gate)
*(None — design is fully specified)*

---

## 📦 6. Change Log & Refinement History
* **2026-12-29:** Plan activated into ⚡ In Development via start.
* **2026-12-29:** Plan locked and frozen into 🔷 Frozen via freeze.
* **2026-12-28:** Design written. #251's lost updates are prevented by the file leases (P-180, P-166); the plan covers the shared index, the part that is left.
* **2026-12-29:** A git hook's `aapp` borrows the locks of the command that commits; this replaces the limit on `post-commit` hooks. Agent and user documentation extended.
