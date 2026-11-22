# 🗺️ Plan P-180: Plan Documents Write Lock
* **Created:** 2026-11-19 | **Last Refined:** 2026-11-20
* **Target Issue / Milestone:** #[Issue ID or Milestone] *(`aapp draft <slug> issue <num>` writes the issue ID here and links this plan in the issue's `Target Plan / Fix` cell — the issue stays open until the fix ships)*
* **Plan ID:** P-180
* **Changelog:** Added: a lock broker leases a plan file from a command's first write to its commit, so no command's edits ride along in another's commit; plan files keep their inode; one lock wait, aapp.lockWait
* **Commit Mode:** microcommits
* **Changelog Mode:** plan
* **Status:** ✅ Done
* **Base:** `567eca82` (develop)
* **Worktree:** .workspace/P180 (plan/P180-plan-documents-write-lock)
* **Commits:** `06f0ba93`
<!-- AAPP-PROTOCOL:START v0.9.0 -->
<!-- DO NOT EDIT THIS BLOCK DIRECTLY - IT IS MANAGED BY AAPP INIT. PLACE CUSTOMIZATIONS OUTSIDE. -->
<!-- Status must be exactly ONE of: 🟣 Under Review | 📝 Refining | 🔷 Frozen | ⚡ In Development | 🟥 BLOCKED | ✅ Done
     The pre-commit hook and write-guard read this line. A 🔷 Frozen plan is an approved backlog
     specification. A ⚡ In Development plan enforces the locked blast radius during implementation.
     A plan whose Status says BLOCKED grants no commit rights at all. A ✅ Done plan is archived in
     .plans/done/ and records terminal completion in the archive ledger. -->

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
<!-- AAPP-PROTOCOL:END -->

---

## 1. Context & Architectural Goal
Two commands writing the same file in `.plans` can mix their work: each writes its changes, and the first to commit sweeps the other's uncommitted edits into its own commit (#251). A lock around one read → save does not prevent that: the writes of two commands still interleave between their commits. Reads happen everywhere (status, lists, checks, gates), so a lock at read time cannot work either.

Today plan files are also written in many ways: `Doc::save` through a temporary file renamed over the plan (a new inode on every save), `restore_file` for rollbacks, `unlink`, `File::Copy::move`, and stray writers outside the document layer (`AAPP::Config::plan_set_status`, `AAPP::Tests::plan_write`).

**Goal:** one gatekeeper, the lock broker, that leases a file to one command from its first write to its commit; plan files written in place, so a file keeps its identity (device and inode) through every save, rename and move; five write operations in `AAPP::Plan`, the only code that writes a plan file; one lock wait for the whole kit. Reads never lock. The ledger domain uses the same broker in group P-166 (#251 closes with P-171).

---

## 2. Technical Blueprint

### 2.1 The lock broker (`AAPP::LockBroker`, a new module)
A gatekeeper and nothing else. It does not read or write the files it guards, and it knows nothing of plans, `aapp` or git: it uses core Perl only (`Fcntl`, `Time::HiRes`, `POSIX`), so the module can be copied into any other repository. It manages one thing, its lock lists.

- **Lock lists, one per domain.** A domain is a plain text file the caller names, under one folder the caller passes. The kit uses `<git common dir>/aapp-locker/plans` (P-180) and `<git common dir>/aapp-locker/ledgers` (P-166). One line per locked file:
  `<dev>:<ino> · <token> · <size> · <mtime> · <pid> · <started> · <acquired> · <folder> · <command>`
  - **The identity comes first; it is the one key.** Every operation finds its line the same way: a prefix test on each line (`index($line, "$dev:$ino · ") == 0`), splitting only the line that matches. There is at most one line per identity (`lock` adds one only when none exists), so a lookup stops at the first match. One list per domain, rather than a file per lock, keeps periodic cleaning a single pass over one file.
  - `<dev>:<ino>` is the file's identity, read from the file system (`stat`). It names the file itself, not its path: a rename or a move keeps it (§2.3), so the lock always applies to the actual file.
  - `<token>` is a random unique string made when the lock is granted (not a hash of the file's content). The holder keeps it in memory.
  - `<size>` and `<mtime>` are the file's byte size and modification time after the holder's last write (`Time::HiRes::stat`, sub-second mtime). They detect a write made outside the holder (§2.6).
  - `<folder>` is the file's folder when last seen (informational: the identity is the key).
  - `<pid>` and `<started>` (the holder process's start time) identify the holder (§2.5); `<acquired>` is when the lock was granted (epoch seconds); `<command>` names the holder in messages.
- **The list's own guard.** Two processes must never edit one list at the same moment. The broker takes a short guard on the list (a directory `<list>.guard` made with `mkdir`, which only one process can create), reads or changes its lines, and removes the guard: microseconds, never during a write of a guarded file. This is the only global step, and it guards the list only.
- **The interface:**
  - `lock($list, $file, $wait)` → one of three answers:
    1. **the token:** the file was free (no line, or a stale line, §2.5); a line is recorded and its token returned. The caller stores the token until it needs it.
    2. **timed out:** another live holder kept the file for `$wait` seconds; the answer names its PID and command. While waiting the broker sleeps a short step and retries (growing steps, as the present lock engine does), printing a waiting notice.
    3. **access denied:** the lock list cannot be opened or guarded, or the file cannot be `stat`-ed (missing, no permission), or the file system gives no inode (§2.8).
  - `check($list, $file, $token)` → whether this token holds this file, and whether the file's present size and mtime are those recorded (§2.6).
  - `stamp($list, $file, $token)` → records the file's present size and mtime (and folder) on the holder's line, after each of its writes.
  - `status($list, $file)` → free, or locked with PID and command.
  - `release($list, $identity, $token)` → removes the line of that identity when its token matches. It takes the identity (from the caller's lease table), not the file, so it works after the file was removed.
  - Every operation but `release` takes the file and reads its identity with one `stat`; `release` takes the identity itself.
- **Re-entrant in one process:** `lock` on a file whose line names this process (`$$`) returns the existing token at once. A hook's child process gets the verb's leases through the envelope (§2.9).
- **`refresh($list, $identity, $token)`** → sets the line's `<acquired>` to now (used at a hook hand-over, §2.9).

### 2.2 One lock wait (`aapp.lockWait`)
- `DEFAULT_LOCK_WAIT` in `AAPP::Constants` becomes **60** seconds; `aapp.lockWait` sets it per project. One accessor (`AAPP::Paths::lock_wait`) reads it, and every lock of the kit uses it: the broker's waits, and the existing named locks of `AAPP::Paths::lock_acquire` (integration, stash, amend).
- **Clean break:** `aapp.integrateWait`, `MIN_INTEGRATE_WAIT`, `MAX_INTEGRATE_WAIT` and `AAPP::Plan::integrate_wait` leave the kit; the refusal of `lock_acquire` names `aapp.lockWait`.
- The process-alive test of `lock_acquire` counts a holder as alive when `kill(0, $pid)` succeeds or fails with `EPERM` (alive, another user); today `EPERM` reads as dead.
- **The issue lock keeps `aapp.issueFixWait`** (minutes; `issue fix` waits that long while another fix is open), and every lock outlives it: the maximum lease age the kit passes to the broker is the larger of `LOCK_MAX_AGE` and `aapp.issueFixWait` plus a margin, so no lease is taken for stale while a fix may still be waited for. One accessor (`AAPP::Paths::lock_max_age`) gives it.

### 2.3 Plan files keep their identity
- **Save in place.** `AAPP::Doc::save` writes into the existing file: open it read-write, write the new text, cut it to the new length (`truncate`), close. The inode stays; no temporary file. The recorded hash (`_record_hash`) and `_saved` stay as they are.
  - A crash in the middle leaves a broken file instead of the previous one. Under the lease that makes no difference: every write between lock and commit is uncommitted work, and recovery returns the file to the state before the lease (§2.5).
- **Move by rename only.** `AAPP::Doc::move` renames (same inode). A move across file systems (`rename` fails with `EXDEV`) is refused, never copied. `File::Copy::move` of plan files leaves the kit (`AAPP::Runner::Release`).
- **Known, accepted for now:** a read during the microseconds of an in-place write can see a half-written file. Reads do not lock. A later plan may add a write-start / write-done state to the lock line, so a reader waits out a write in progress.

### 2.4 The lease and the five write operations (`AAPP::Plan`)
A command leases a plan file at its first write and keeps it until its plans commit. Every write of a plan file goes through one of five operations in `AAPP::Plan`; nothing else writes a plan file.

- **The process's leases:** `AAPP::Plan` keeps a table of this process's leases (identity → token, with the file's text when the lease began, the snapshot, and the owner: the PID that took it).
- **`plan_edit($file, $code)`** (exists; gains the lease): lease the file (or reuse this process's token), `check`, read the plan fresh, hand the document to `$code`, save when `$code` returns true, `stamp`. `$code` re-checks any precondition it depends on against the fresh document and returns false (nothing written) when it no longer holds.
- **`plan_create($file, $text)`:** create the file empty and exclusively (`sysopen` with `O_CREAT | O_EXCL`; an existing file refuses), lease it, write the text, `stamp`. When the lease is refused the empty file is removed. Its snapshot records that the file did not exist.
- **`plan_move($from, $to)`:** lease, `check`, `AAPP::Doc::move` (rename; the identity and the lease go with the file), `stamp` (new folder).
- **`plan_remove($file)`:** lease, `check`, remove the file. The lease stays until the commit records the removal.
- **`plan_restore($file, $snapshot)`:** a rollback: lease, `check`, write the snapshot back in place (or remove the file when the snapshot says it did not exist), `stamp`.
- **Only these write:** `AAPP::Doc::save` (the base class, so `AAPP::Doc->doc_read($plan)->save()` cannot slip past) refuses (`die "AAPP: …"`) a file in a plan document folder of the plans root (`current/`, `done/`, `aborted/`) unless this process holds a lease on it. The test is "a lease is held", not "the `plans` domain", so P-166 extends it to the ledgers without special cases. A plan file cannot be saved without its lock.
- **`write_check` stays.** P-163's written-text hash store and `AAPP::Doc::write_check` report plans written outside `save`, across commands and sessions; the lease's size-and-mtime check refuses an outside write during one lease. Different lifetimes and jobs; both kept, neither replaces the other.
- **The commit:** `AAPP::CommitEngine::plans_commit` checks every plan file among its paths:
  - leased by this process: `check` (token, size, mtime) must pass;
  - not leased (a hand edit committed with `aapp plan commit`): it leases the file first, so it waits while another command holds it, and commits the hand edit as found;
  - held by another command: wait, then refuse (timed out).
  After the commit it `release`s the leases of the committed files. A refused commit keeps them (the command's own rollback restores and releases).
- **A command that ends without committing** (a refusal after writing, or a `die`): before the process exits (`END`), every lease it still holds and owns (owner `$$`) is restored to its snapshot and released (a forked child that exits normally, as the test helpers' children do, leaves its parent's leases alone), so nothing of it is left for another command's commit.

### 2.5 Stale leases
A line is stale, and the next `lock` on its file recovers the file, removes the line and grants the lock, when:
- **the holder is gone:** `kill(0, $pid)` fails, and not with `EPERM` (`EPERM` means alive, another user);
- **the PID was reused:** a process with that PID lives, but its start time differs from `<started>`. The start time comes from the system: Linux `/proc/<pid>/stat` (field 22, clock ticks since boot), macOS and other BSDs `ps -o lstart= -p <pid>`. One function in the broker reads it; where it cannot be read, only the other two rules apply;
- **the lease outlived the maximum age:** `time() - <acquired>` reaches `AAPP::Paths::lock_max_age` (§2.2: `LOCK_MAX_AGE` in `AAPP::Constants`, 3600 seconds, or longer to outlive `aapp.issueFixWait`; passed to the broker). A fallback for a hung holder; generous, so a live command (a `done` running its gate for minutes) is never taken over.

**Recovery is from git:** a tracked file (`git ls-files --error-unmatch` in its worktree) is restored from its last commit (`git restore --staged --worktree`); an untracked one (made by `plan_create`, or the destination of a `plan_move`) is removed. The broker stays git-free: the caller passes the recovery as a code reference, and `AAPP::Plan` gives one that does the above. A later plan may decide from the command's lifecycle in the log instead, once the telemetry records it reliably.

### 2.6 Writes outside the lease
A write made by anything else (an editor, `sed`, git) changes the file's size or mtime. `check` compares both with the line's values, recorded by `stamp` after the holder's own last write; a difference refuses the holder's next write or commit, naming the file. A hand edit that keeps both size and the same sub-second mtime is not detected (accepted as rare).

### 2.7 Every writer moves to the five operations
| Operation | Writers today |
| :--- | :--- |
| edit | `AAPP::Config::plan_set_status`; `AAPP::Review` (2); `AAPP::Issue` (`Issue.pm:2685`); `AAPP::Runner::Plan::Tdd`; `AAPP::Hooks::PostRewrite`; `AAPP::GroupDocs::group_docs_stamp`; `AAPP::Plan` (`plan_edit`, the amendments-ledger save `Plan.pm:818`); `AAPP::Runner::Plan::Amend` (`_set_line`); `AAPP::Runner::Offline` (`Offline.pm:411`) |
| create | `AAPP::MiniPlan` (`MiniPlan.pm:149`); `AAPP::Runner::Offline` (`Offline.pm:381`); `AAPP::Plan` (the draft render, `Plan.pm:458`); `AAPP::Tests::plan_write` |
| move | `AAPP::Runner::Plan::Rename`; `AAPP::Runner::Plan::Abort` (`Abort.pm:305`); `AAPP::Runner::Offline` (`Offline.pm:411`); `AAPP::Runner::Release` (`File::Copy::move`) |
| remove | `AAPP::MiniPlan` (2); `AAPP::Plan` (`drop_land_now`, the restore undo `Plan.pm:2955`); `AAPP::Runner::Plan::Amend` (`_rollback`); `AAPP::Runner::Plan::Draft` (`Draft.pm:277`); `AAPP::Runner::Plan::Done` (`Done.pm:279`); `AAPP::Runner::Plan::Abort` (`Abort.pm:222`) |
| restore | `AAPP::Runner::Plan::Start` (`Start.pm:129`); `AAPP::Runner::Plan::Done` (`Done.pm:280`); `AAPP::Runner::Plan::Abort` (`Abort.pm:223`); `AAPP::Plan` (`Plan.pm:1743`, `Plan.pm:2956`); `AAPP::Runner::Plan::Amend` (`decision`'s `$edited->save()`, 2) |

**The test helpers** (`AAPP::Tests`) are fixture setup, not commands. A test writes a fixture, then runs verbs as child processes; a helper that kept its lease until a commit would make every verb wait for the test process. So:
- `plan_write` → `plan_create` (or `plan_edit` for an existing file), `plan_change` and `plan_set` → `plan_edit`, each **released at once** after its write (lock, write, release).
- `plan_hand_edit` (`Tests.pm:1576`, a hand edit as an agent would leave it) writes the bytes directly: no `Doc::save`, no lock, exactly what a real hand edit does.
- `copy_fixture` skips `aapp-locker/` when it copies a repository: a line left by the fixture's builder (a dead PID by then) would make the first verb of every test "recover" the file from git and wipe uncommitted fixture setup.

### 2.8 Platforms
The identity needs an inode. Where the file system gives none (Perl's `stat` returns inode 0, as on Windows), `lock` answers access denied. Windows is unsupported for the broker, listed on `docs/reference/19-platform-verification.md`; no path-based fallback.

### 2.9 Hooks: the lease is lent, never released (the envelope)
A hook handler is an adopter's program and runs as a child process (`AAPP::HookDispatcher::execute_with_watchdog`). It may take over the verb's work and may run `aapp` itself. Hooks run while the verb holds leases: `on-start` (`Start.pm:127`, `Plan.pm:1870`), `on-integrate` (`Plan.pm:2623`) and `on-refine` (`Plan.pm:1284`) after the verb's writes and before its commit; `pre-done` of a group after `group_done_prepare` wrote the group plan. The rule is therefore uniform, with no list of hooks: **whenever the process holds leases, every hook call carries them.**

- **The verb keeps its locks** while the hook runs (it waits for the hook anyway). No third process can write or commit those files meanwhile, so the verb's uncommitted writes cannot ride along in another commit.
- **Before the call:** the verb `refresh`es each lease (§2.5's maximum age then counts from the hand-over), and the dispatcher caps the hook's timeout at `lock_max_age` minus a margin while leases are lent, with a notice when it lowers a configured timeout, so a slow hook is never taken for an abandoned lease.
- **The envelope**, one record per lease: `domain`, `identity`, `token`, `path`, `size`, `mtime`, `lender` (the verb's PID).
  - **For the hook program:** a `locks` list in the JSON payload on its stdin, so it can make its own checks.
  - **For an `aapp` the hook runs:** the same records in `AAPP_LOCK_LEASES`, set on the hook's process only, never in the verb's own environment, so nothing else the verb starts inherits it.
- **In a child `aapp`, first at every `lock`: does the envelope list this file's identity?**
  - **Yes:** a lent lease. The lent token must still be on the file's line in the list, and the lender alive; then the child writes with it, without waiting. When the line is gone or holds another token (the verb has committed and released), or the lender is dead, the child refuses, saying the lent lease ended; it never falls back to a normal lock (a leaked or stale envelope fails closed).
  - **No:** a normal lock; that file is the child's own.
  - So a child is a delegate for the files it was lent and the owner of any other: decided per file, from the envelope.
- **Lent leases in the child:** each write `stamp`s the line; the foreign-write test (§2.6) is skipped, because while a lease is lent every change to its file is the hook's (a hook may edit the file directly and then run `aapp`). The child's `plans_commit` checks a lent token and commits, but releases only its own leases; at its exit (`END`) it restores and releases only its own. The verb owns the lent ones.
- **When the hook returns:** the verb reads every leased file fresh (never a copy from before the hook), compares its size and mtime with the envelope to learn what the hook changed, `stamp`s it as its own again, and goes on: to its commit, or, when the hook refused, to its rollback (`plan_restore`) and release.
- **`done`'s question stays first:** P-179 (landed before this plan) has `done` under `manual` ask a person how to land before any check or write; that question stays before any lease is taken, so a prompt waiting for a person never holds a plan's lock.
- **A hook cannot outlive the verb:** the watchdog kills the hook's whole process group at its timeout, so nothing writes under a lease after the verb released it.
- **The kit's own subprocesses are not hooks.** Group `done`'s docs commit, `issue hotfix … plan` and `issue abort` run in-process (#255–#257); group `done`'s docs commit therefore shares the verb's lease table. The plugin `do` list stays a subprocess: it runs after the step's commit (`issue_step`; `done` notifies the close after its `plans_commit`), so it holds no leases and gets no envelope.

### 2.10 Not in this plan
- The ledgers (`ISSUES.md`, `000-issues-archive.md`, `issues_road_map.md`, `000-archive-ledger.md`, `000-aborted-ledger.md`, `plans_road_map.md`, `pickup.md`): group P-166 gives them one owner and the `ledgers` domain of this broker.
- The existing named locks of `AAPP::Paths::lock_acquire` (integration, stash, `amend/<plan>`) stay; they only take the one wait (§2.2) and the `EPERM` fix. The `issue` lock stays on `aapp.issueFixWait` (§2.2).
- The write-start / write-done state for readers (§2.3).

### 🔄 Migration & Compatibility Strategy
- **Compatibility Mode**: `Clean Break` (`aapp.integrateWait` and its limits leave the kit; plan files are written only through the five operations)
- **Fallback Inventory**: `None (Clean Break)`

---

## 🔨 3. Implementation Steps & Execution Checklist

### 🧪 Test inventory
Every test this plan adds or changes, by file. `[new]` is written by this plan; `[altered]` exists and changes as said; the last table lists what was checked and stays as it is.

**New**
| Test | Asserts |
| :--- | :--- |
| `t/core/lock_broker.t::test_lock_grants_a_token` [new] | a free file gets a token and one line, identity first |
| `t/core/lock_broker.t::test_lock_waits_then_times_out_naming_holder` [new] | a second process waits with a notice and times out at the limit, naming PID and command |
| `t/core/lock_broker.t::test_lock_reentrant_in_process` [new] | the holder's own `lock` returns its token at once |
| `t/core/lock_broker.t::test_stale_dead_holder_recovered` [new] | a gone PID: recovery code called, line replaced, lock granted |
| `t/core/lock_broker.t::test_stale_reused_pid_recovered` [new] | a live PID with another start time is stale |
| `t/core/lock_broker.t::test_stale_max_age_recovered` [new] | a line older than the maximum age is stale |
| `t/core/lock_broker.t::test_live_holder_kept` [new] | a live holder within the age is never taken over |
| `t/core/lock_broker.t::test_check_refuses_wrong_token_and_changed_state` [new] | a wrong token, a changed size, a changed mtime each fail `check` |
| `t/core/lock_broker.t::test_release_by_identity_after_removal` [new] | `release` works after the file is gone and refuses a wrong token |
| `t/core/lock_broker.t::test_lookup_by_identity_prefix` [new] | a file's line is found among many by its identity prefix |
| `t/core/lock_broker.t::test_refresh_resets_age` [new] | `refresh` moves `<acquired>` to now |
| `t/core/lock_broker.t::test_access_denied_no_inode_or_list` [new] | inode 0, a missing file, an unwritable list: access denied |
| `t/core/lock_broker.t::test_list_guard_concurrent_changes` [new] | two processes changing the list at once both land |
| `t/core/doc.t::test_save_writes_in_place` [new] | replaces `test_save_renames_a_temporary_file`: same inode after save, no temporary file |
| `t/core/doc.t::test_move_keeps_inode` [new] | `Doc::move` keeps the inode |
| `t/core/doc.t::test_move_across_filesystems_refused` [new] | `EXDEV` refuses, never copies |
| `t/core/doc_plan.t::test_save_outside_lease_dies` [new] | `Doc::save` and `Doc::Plan::save` of a plan file without a lease die; a file outside the plan folders saves |
| `t/core/doc_plan.t::test_plan_edit_stale_precondition_writes_nothing` [new] | the code returns false on the fresh read: nothing written |
| `t/core/doc_plan.t::test_two_writers_land_in_separate_commits` [new] | the second writer waits for the first's commit; each commit holds only its own change |
| `t/core/doc_plan.t::test_hand_edit_commit_waits_for_holder` [new] | `aapp plan commit` of a hand edit waits while another command holds the file |
| `t/core/doc_plan.t::test_foreign_write_inside_lease_refused` [new] | a write by anything else during the lease refuses the holder's next write |
| `t/core/doc_plan.t::test_end_restores_and_releases` [new] | a command dying after its writes leaves the file as before and the list empty |
| `t/core/doc_plan.t::test_forked_child_leaves_parent_leases` [new] | a forked child that exits normally leaves its parent's leases and files as they were |
| `t/core/doc_plan.t::test_killed_holder_recovered_from_git` [new] | a killed holder's tracked file is restored from its last commit |
| `t/core/doc_plan.t::test_killed_create_recovered_by_unlink` [new] | a killed holder's created (untracked) file is removed, not `git restore`d |
| `t/core/paths.t::test_lock_wait_reads_config` [new] | `aapp.lockWait`, else 60 |
| `t/core/paths.t::test_lock_refusal_names_lock_wait` [new] | `lock_acquire`'s refusal names `aapp.lockWait` |
| `t/core/paths.t::test_eperm_holder_alive` [new] | an `EPERM` holder counts as alive |
| `t/core/paths.t::test_lock_max_age_outlives_issue_fix_wait` [new] | `lock_max_age` is `LOCK_MAX_AGE`, or `aapp.issueFixWait` plus the margin when that is longer |
| `t/core/hooks.t::test_hook_payload_carries_locks` [new] | the payload's `locks` lists each lease (domain, identity, token, path, size, mtime, lender) |
| `t/core/hooks.t::test_hook_child_writes_lent_file` [new] | an `aapp` run by the hook writes a lent file without waiting; the lease stays held after its commit |
| `t/core/hooks.t::test_hook_direct_edit_then_aapp_accepted` [new] | a hook's direct edit followed by `aapp` is not a foreign write |
| `t/core/hooks.t::test_third_process_waits_during_hook` [new] | a process outside the hook waits while the hook runs |
| `t/core/hooks.t::test_stale_envelope_refused` [new] | a released lease or a dead lender: the child refuses, never locks normally |
| `t/core/hooks.t::test_envelope_not_in_verb_env` [new] | `AAPP_LOCK_LEASES` is set on the hook's process only |
| `t/core/hooks.t::test_verb_sees_hook_change` [new] | after the hook the verb reads fresh and commits the hook's change |
| `t/core/hooks.t::test_hook_timeout_capped_while_lent` [new] | a configured timeout above the cap is lowered, with a notice |
| `t/core/test_engine.t::test_copy_fixture_skips_lock_lists` [new] | a copied fixture has no `aapp-locker/` |

**Altered**
| Test | Why | Change |
| :--- | :--- | :--- |
| `t/core/doc.t::test_save_renames_a_temporary_file` [altered] | asserts a new inode after save | removed; `test_save_writes_in_place` replaces it |
| `t/core/doc.t::test_hash_recorded_and_moved` [altered] | saves and moves a plan file in `current/` without a lease | writes through `plan_create` / `plan_move`; also asserts the inode after the move |
| `t/core/doc.t::test_write_check_names_outside_writes` [altered] | saves plan files without a lease | saves through `plan_edit` |
| `t/core/doc.t::test_write_check_report_warns_once` [altered] | same | same |

**Checked, unchanged**
| Test | Why it stays |
| :--- | :--- |
| `t/core/doc.t` round trips, `t/core/doc_plan.t::test_standard_plan_round_trip` | their files are in scratch, outside the plans root |
| `t/core/integrate.t` named-lock tests (`test_named_lock_*`) | explicit 2 s limits; the refusal text is not asserted |
| `t/core/integrate.t::test_parent_lock_contended_wait_and_integration` (A542) | the lock is held 3 s; the 60 s wait only widens the margin |
| hook payload assertions (`t/core/hooks.t`, `t/core/plugin_protocol.t`, `t/core/worktree_hooks.t`) | substring checks (`json_holds`); an added `locks` key does not break them |
| `t/core/output_json.t` | its reference tables do not cover hook payloads |
| the 81 uses of `plan_write` / `plan_change` / `plan_set` in 25 test files; the actions whose verbs roll back (`Start`, `Done`, `Abort`) | unchanged text; they run on the new operations through the helpers (Tasks 6.14–6.16) |

**How tests are written:** with the task they belong to (`**Tests:**` on the task), not first and not at the end. Each test's contract line in `lib/docs/core/<file>.md` is written with it: the test engine runs nothing while a test lacks one. A phase is done when its tests and every earlier phase's tests pass. Phase 8 only checks that each test is there.

### Phase 0: Baseline
- [x] Task 0.1: Before the first code change (after #255–#257 landed, so their subprocesses are no longer in the figure): time `./aapp test strict quiet` three times and record the median, wall and cpu, in §6.

### Phase 1: The lock broker (`AAPP::LockBroker`)
- [x] Task 1.1: The module with core Perl only; the line format of §2.1, identity first (parse and render, one function each); one lookup function by identity prefix, used by every operation. **Tests:** `t/core/lock_broker.t::test_lookup_by_identity_prefix`.
- [x] Task 1.2: The list guard (`<list>.guard` by `mkdir`), taken and removed around every read or change of a list. **Tests:** `t/core/lock_broker.t::test_list_guard_concurrent_changes`.
- [x] Task 1.3: `lock`: identity by `stat` (inode 0 or `stat` failing → access denied), a free file recorded with a new random token, size and mtime (`Time::HiRes::stat`), PID and command. **Tests:** `t/core/lock_broker.t::test_lock_grants_a_token`.
- [x] Task 1.4: `lock` waiting: short growing steps, a waiting notice, timed out at `$wait` naming the holder's PID and command. **Tests:** `t/core/lock_broker.t::test_lock_waits_then_times_out_naming_holder`.
- [x] Task 1.5: `lock` re-entrant for a line of this process (`$$`): the existing token. **Tests:** `t/core/lock_broker.t::test_lock_reentrant_in_process`.
- [x] Task 1.6: The holder's start time (`/proc/<pid>/stat`, else `ps -o lstart=`), recorded as `<started>` with `<acquired>` at `lock`.
- [x] Task 1.7: Staleness (§2.5): gone (`kill 0` fails, not `EPERM`), PID reused (start time differs), or older than the maximum age passed in; a stale line runs the caller's recovery code, goes, and the lock is granted. **Tests:** `t/core/lock_broker.t::test_stale_dead_holder_recovered`, `t/core/lock_broker.t::test_stale_reused_pid_recovered`, `t/core/lock_broker.t::test_stale_max_age_recovered`, `t/core/lock_broker.t::test_live_holder_kept`.
- [x] Task 1.8: `check` (token, size, mtime), `stamp`, `status`, `refresh`, `release` by identity and token. **Tests:** `t/core/lock_broker.t::test_check_refuses_wrong_token_and_changed_state`, `t/core/lock_broker.t::test_release_by_identity_after_removal`, `t/core/lock_broker.t::test_refresh_resets_age`.
- [x] Task 1.9: Access denied when the list cannot be opened or guarded. **Tests:** `t/core/lock_broker.t::test_access_denied_no_inode_or_list`.

### Phase 2: One lock wait
- [x] Task 2.1: `DEFAULT_LOCK_WAIT` 60 and `LOCK_MAX_AGE` 3600 in `AAPP::Constants`; `MIN_INTEGRATE_WAIT`, `MAX_INTEGRATE_WAIT` removed.
- [x] Task 2.2: `AAPP::Paths::lock_wait` reads `aapp.lockWait` (a non-negative integer, else the default); `lock_acquire` takes it when no limit is given and names `aapp.lockWait` in its refusal. **Tests:** `t/core/paths.t::test_lock_wait_reads_config`, `t/core/paths.t::test_lock_refusal_names_lock_wait`.
- [x] Task 2.3: `AAPP::Plan::integrate_wait` removed; its callers (`AAPP::Plan`, `AAPP::Adoption`, `AAPP::MiniPlan`) and `AAPP::Rebase`'s stash lock use `lock_wait`.
- [x] Task 2.4: `lock_acquire` and `lock_held` count `EPERM` as alive. **Tests:** `t/core/paths.t::test_eperm_holder_alive`.
- [x] Task 2.5: `AAPP::Paths::lock_max_age`: the larger of `LOCK_MAX_AGE` and `aapp.issueFixWait` (minutes, else `DEFAULT_ISSUE_FIX_WAIT`) plus a margin; the broker gets it, and the hook timeout cap (§2.9) counts from it. **Tests:** `t/core/paths.t::test_lock_max_age_outlives_issue_fix_wait`.

### Phase 3: Plan files keep their identity
- [x] Task 3.1: `AAPP::Doc::save` writes in place (open read-write, write, `truncate`, close); no temporary file. **Tests:** `t/core/doc.t::test_save_writes_in_place` (`test_save_renames_a_temporary_file` removed).
- [x] Task 3.2: `AAPP::Doc::move` refuses a move across file systems (`EXDEV`), never copies. **Tests:** `t/core/doc.t::test_move_keeps_inode`, `t/core/doc.t::test_move_across_filesystems_refused`.
- [x] Task 3.3: `AAPP::Runner::Release` moves plan files through `plan_move`, not `File::Copy::move`.

### Phase 4: The lease and the five operations (`AAPP::Plan`)
- [x] Task 4.1: The process's lease table (identity → token, snapshot) and the `plans` list path (`<git common dir>/aapp-locker/plans`).
- [x] Task 4.2: The recovery code passed to the broker: `git restore --staged --worktree` for a tracked file, removal for an untracked one (§2.5). **Tests:** `t/core/doc_plan.t::test_killed_holder_recovered_from_git`, `t/core/doc_plan.t::test_killed_create_recovered_by_unlink`.
- [x] Task 4.3: `plan_edit` leases, checks, edits on a fresh read, saves, stamps. **Tests:** `t/core/doc_plan.t::test_plan_edit_stale_precondition_writes_nothing`.
- [x] Task 4.4: `plan_create` (exclusive create, lease, write, stamp; the empty file removed when refused).
- [x] Task 4.5: `plan_move` on `AAPP::Doc::move`. **Tests:** `t/core/doc.t::test_hash_recorded_and_moved` (altered).
- [x] Task 4.6: `plan_remove`.
- [x] Task 4.7: `plan_restore` (snapshot back in place, or removal for a file that did not exist).
- [x] Task 4.8: `AAPP::Doc::save` refuses a file in `current/`, `done/` or `aborted/` of the plans root unless this process holds a lease on it. **Tests:** `t/core/doc_plan.t::test_save_outside_lease_dies`, `t/core/doc.t::test_write_check_names_outside_writes` (altered), `t/core/doc.t::test_write_check_report_warns_once` (altered).
- [x] Task 4.9: `END`: leases still held whose owner is `$$` are restored to their snapshots and released; others are left alone. **Tests:** `t/core/doc_plan.t::test_end_restores_and_releases`, `t/core/doc_plan.t::test_forked_child_leaves_parent_leases`.

### Phase 5: The commit releases
- [x] Task 5.1: `plans_commit` checks the leases of its plan files; leases a file it does not hold (a hand edit); refuses after the wait for a file another command holds. **Tests:** `t/core/doc_plan.t::test_hand_edit_commit_waits_for_holder`, `t/core/doc_plan.t::test_foreign_write_inside_lease_refused`.
- [x] Task 5.2: `plans_commit` releases the committed files' own leases after the commit, never lent ones (§2.9); a refused commit keeps them. **Tests:** `t/core/doc_plan.t::test_two_writers_land_in_separate_commits`.

### Phase 6: Every writer through the five operations (§2.7)
- [x] Task 6.1: `AAPP::Config::plan_set_status` → `plan_edit`.
- [x] Task 6.2: `AAPP::Review` (both saves) → `plan_edit`.
- [x] Task 6.3: `AAPP::Issue` (`Issue.pm:2685`) → `plan_edit`.
- [x] Task 6.4: `AAPP::Runner::Plan::Tdd` → `plan_edit`.
- [x] Task 6.5: `AAPP::Hooks::PostRewrite` → `plan_edit`.
- [x] Task 6.6: `AAPP::GroupDocs::group_docs_stamp` → `plan_edit`.
- [x] Task 6.7: `AAPP::Plan`: the amendments-ledger save (`Plan.pm:818`) → `plan_edit`; the draft render (`Plan.pm:458`) → `plan_create`; `drop_land_now` and the restore undo → `plan_remove`; the rollbacks (`Plan.pm:1743`, `Plan.pm:2956`) → `plan_restore`.
- [x] Task 6.8: `AAPP::Runner::Plan::Amend`: `_set_line` → `plan_edit`; `_rollback` → `plan_remove`; `decision`'s restores → `plan_restore`.
- [x] Task 6.9: `AAPP::Runner::Offline`: the create → `plan_create`; the rename → `plan_edit` + `plan_move`.
- [x] Task 6.10: `AAPP::MiniPlan`: the create → `plan_create`; both removals → `plan_remove`.
- [x] Task 6.11: `AAPP::Runner::Plan::Rename` and `AAPP::Runner::Plan::Abort` (the move) → `plan_move`.
- [x] Task 6.12: `AAPP::Runner::Plan::Draft`, `AAPP::Runner::Plan::Done`, `AAPP::Runner::Plan::Abort` (removals) → `plan_remove`.
- [x] Task 6.13: `AAPP::Runner::Plan::Start`, `AAPP::Runner::Plan::Done`, `AAPP::Runner::Plan::Abort` (rollbacks) → `plan_restore`.
- [x] Task 6.14: `AAPP::Tests::plan_write` → `plan_create` / `plan_edit`, `plan_change` and `plan_set` → `plan_edit`, each released at once after its write.
- [x] Task 6.15: `AAPP::Tests::plan_hand_edit` writes the bytes directly (no `Doc::save`, no lock).
- [x] Task 6.16: `AAPP::Tests::copy_fixture` skips `aapp-locker/`. **Tests:** `t/core/test_engine.t::test_copy_fixture_skips_lock_lists`.
- [x] Task 6.17: A grep of `lib/` finds no other writer of a plan file (`->save()` on a plan document, `restore_file`, `unlink`, `rename`, `File::Copy` on `current/`, `done/`, `aborted/` paths); `restore_file` is removed if it has no caller left. Then the full suite once (`./aapp test strict quiet`): every verb now runs on the operations.

### Phase 7: Hooks (§2.9)
- [x] Task 7.1: The envelope records (domain, identity, token, path, size, mtime, lender) from the process's lease table: one render, one parse.
- [x] Task 7.2: `AAPP::HookDispatcher` adds `locks` to the hook payload and sets `AAPP_LOCK_LEASES` on the hook's process only, whenever the process holds leases. **Tests:** `t/core/hooks.t::test_hook_payload_carries_locks`, `t/core/hooks.t::test_envelope_not_in_verb_env`, `t/core/hooks.t::test_third_process_waits_during_hook`.
- [x] Task 7.3: Before a hook call: `refresh` of every lease; the hook's timeout capped at `lock_max_age` minus a margin while leases are lent, with a notice when a configured timeout is lowered. **Tests:** `t/core/hooks.t::test_hook_timeout_capped_while_lent`.
- [x] Task 7.4: At process start the lease table reads `AAPP_LOCK_LEASES` as lent records; `lock` first looks a file's identity up there.
- [x] Task 7.5: A lent lease: the token must be on the file's line and the lender alive, else refuse (lent lease ended), never a normal lock; writes stamp; the foreign-write test is skipped. **Tests:** `t/core/hooks.t::test_hook_child_writes_lent_file`, `t/core/hooks.t::test_stale_envelope_refused`, `t/core/hooks.t::test_hook_direct_edit_then_aapp_accepted`.
- [x] Task 7.6: The child's `plans_commit` and `END` leave lent leases alone (no release, no restore).
- [x] Task 7.7: After the hook returns: every leased file read fresh, compared with the envelope (what the hook changed), stamped again as the verb's own. **Tests:** `t/core/hooks.t::test_verb_sees_hook_change`.

### Phase 8: Verification & Documentation
- [x] Task 8.1: Checklist: every `t/core/lock_broker.t` test of the inventory exists and passes.
- [x] Task 8.2: Checklist: every `t/core/doc.t` test of the inventory, `[new]` and `[altered]`, exists and passes; `test_save_renames_a_temporary_file` is gone.
- [x] Task 8.3: Checklist: every `t/core/doc_plan.t` test of the inventory exists and passes.
- [x] Task 8.4: Checklist: every `t/core/paths.t` test of the inventory exists and passes.
- [x] Task 8.5: Checklist: `t/core/test_engine.t::test_copy_fixture_skips_lock_lists` exists and passes.
- [x] Task 8.6: Checklist: every `t/core/hooks.t` test of the inventory exists and passes.
- [x] Task 8.7: Checklist: every test above is named by its contract line (`lib/docs/core/lock_broker.md` (new), `lib/docs/core/hooks.md`, `lib/docs/core/test_engine.md`, `lib/docs/core/doc.md`, `lib/docs/core/doc_plan.md`, `lib/docs/core/paths.md`).
- [x] Task 8.8: `docs/reference/03-configuration-matrix.md`, `docs/reference/10-integration-and-rebase.md`, `CHEATSHEET.md` (the Integration row) and `ARCHITECTURE.md` (the integration lock paragraph): `aapp.lockWait` replaces `aapp.integrateWait`. `CHEATSHEET.md`: the Integration settings row names `lockWait` instead of `integrateWait` (the short reference kept true).
- [x] Task 8.9: `docs/reference/04-plugin-and-hook-engine.md`: the `locks` payload field, `AAPP_LOCK_LEASES`, lent leases, the timeout cap; `docs/reference/19-platform-verification.md`: the broker needs inodes; Windows unsupported for it.
- [x] Task 8.10: `ARCHITECTURE.md` (the broker, the lease, the five operations, in-place saves); `.agents/CODEMAP.md` (`AAPP::LockBroker`, the five operations, `lock_wait`).
- [x] Task 8.11: `./aapp test strict quiet` passes; timed three times as in Task 0.1, the median recorded in §6 next to the baseline.
- [x] Task 8.12: Log every finding outside the Target Files as an issue (`aapp issue log`); none stays in chat only.

---

## 💥 4. Blast Radius & System Boundaries
*Defines exactly what files may be modified or created. Serves as a strict boundary wall for execution.*

### 📂 Target Files (Modifications & Additions)
> **Rule for Execution Agent:** You are strictly forbidden from modifying any files outside of this explicit list without prior human approval.
>
> **Authoring rule:** the **first** `backticked path` on a line is the target. Everything after it is prose — the pre-commit hook ignores it, so naming another file in a description does *not* grant access to it. To add a second file, give it its own line. (`NEW FILE` and similar markers are skipped, so the path after them is used.)
- [ ] NEW FILE `lib/AAPP/LockBroker.pm` -> The lock broker (§2.1).
- [ ] `lib/AAPP/Constants.pm` -> `DEFAULT_LOCK_WAIT` 60; the integrate limits removed.
- [ ] `lib/AAPP/Paths.pm` -> `lock_wait`, `lock_max_age`; `lock_acquire` names `aapp.lockWait`; `EPERM` alive.
- [ ] `lib/AAPP/Doc.pm` -> In-place `save`; `save` refuses a plan file outside a lease; `move` by rename only.
- [ ] `lib/AAPP/Plan.pm` -> The lease table and the five operations; its own writers; `integrate_wait` removed.
- [ ] `lib/AAPP/CommitEngine.pm` -> The commit checks and releases leases.
- [ ] `lib/AAPP/Config.pm` -> `plan_set_status` through `plan_edit`.
- [ ] `lib/AAPP/Issue.pm` -> Its plan save through `plan_edit`.
- [ ] `lib/AAPP/MiniPlan.pm` -> Create and remove through the operations; `lock_wait`.
- [ ] `lib/AAPP/Review.pm` -> Saves through `plan_edit`.
- [ ] `lib/AAPP/GroupDocs.pm` -> `group_docs_stamp` through `plan_edit`.
- [ ] `lib/AAPP/Adoption.pm` -> `lock_wait`.
- [ ] `lib/AAPP/Rebase.pm` -> `lock_wait`.
- [ ] `lib/AAPP/Hooks/PostRewrite.pm` -> Save through `plan_edit`.
- [ ] `lib/AAPP/HookDispatcher.pm` -> The envelope: `locks` in the payload, `AAPP_LOCK_LEASES`, the refresh and the timeout cap.
- [ ] `lib/AAPP/Runner/Offline.pm` -> Create, edit and move through the operations.
- [ ] `lib/AAPP/Runner/Release.pm` -> Moves through `plan_move`.
- [ ] `lib/AAPP/Runner/Plan/Tdd.pm` -> Save through `plan_edit`.
- [ ] `lib/AAPP/Runner/Plan/Amend.pm` -> Edit, remove and restore through the operations.
- [ ] `lib/AAPP/Runner/Plan/Start.pm` -> Rollback through `plan_restore`.
- [ ] `lib/AAPP/Runner/Plan/Done.pm` -> Remove and rollback through the operations.
- [ ] `lib/AAPP/Runner/Plan/Abort.pm` -> Move, remove and rollback through the operations.
- [ ] `lib/AAPP/Runner/Plan/Rename.pm` -> Move through `plan_move`.
- [ ] `lib/AAPP/Runner/Plan/Draft.pm` -> Remove through `plan_remove`.
- [ ] `lib/AAPP/Tests.pm` -> `plan_write` through the operations.
- [ ] NEW FILE `lib/docs/core/lock_broker.md` -> The broker's contract lines.
- [ ] NEW FILE `t/core/lock_broker.t` -> The broker's cases.
- [ ] `lib/docs/core/doc.md` -> In-place save and move contract lines.
- [ ] `t/core/doc.t` -> Inode cases.
- [ ] `lib/docs/core/doc_plan.md` -> Lease and operation contract lines.
- [ ] `t/core/doc_plan.t` -> Lease and operation cases.
- [ ] `lib/docs/core/hooks.md` -> Envelope contract lines.
- [ ] `t/core/hooks.t` -> Envelope cases.
- [ ] `docs/reference/04-plugin-and-hook-engine.md` -> The `locks` payload field and `AAPP_LOCK_LEASES`.
- [ ] `lib/docs/core/paths.md` -> `lock_wait` contract lines.
- [ ] `t/core/paths.t` -> `lock_wait` and `EPERM` cases.
- [ ] `lib/docs/core/test_engine.md` -> `copy_fixture` contract line.
- [ ] `t/core/test_engine.t` -> `test_copy_fixture_skips_lock_lists`.
- [ ] `docs/reference/03-configuration-matrix.md` -> `aapp.lockWait`.
- [ ] `docs/reference/10-integration-and-rebase.md` -> `aapp.lockWait`.
- [ ] `CHEATSHEET.md` -> `lockWait` replaces `integrateWait` in the Integration row.
- [ ] `docs/reference/19-platform-verification.md` -> Windows unsupported for the broker.
- [ ] `CHEATSHEET.md` -> The Integration settings row: `integrateWait` becomes `lockWait`.
- [ ] `ARCHITECTURE.md` -> The broker, the lease, the operations; `aapp.lockWait` replaces `aapp.integrateWait`.
- [ ] `.agents/CODEMAP.md` -> `AAPP::LockBroker`, the operations, `lock_wait`.

### 🛑 Out of Bounds (Do Not Touch)
- [ ] `lib/AAPP/State.pm` -> Reads only; reads never lock.

### Amendments
- **DEV-1** 2026-11-21 · `lib/AAPP/Plan.pm` · The restore operation is named plan_rollback: AAPP::Plan::plan_restore is already the aapp plan restore verb's function, whose caller is outside the targets
- **DEV-2** 2026-11-21 · `lib/AAPP/Tests.pm` · The operations lease plan files only (a file outside a plans root's plan folders is written unlocked); a test's library call (perl_call other than verb_call) releases its leases when it returns, as a fixture is no command

---

## ❓ 5. Open Questions (Optional / Gate)
*Use this section ONLY for genuine, unresolved decisions requiring human input. If the design is fully determined, write `*(None — design is fully specified)*`.*
*Do NOT populate with already-decided choices or answer questions yourself.*
* [x] **Question 1 (child processes):** hooks get the verb's leases lent through the envelope (`locks` in the payload, `AAPP_LOCK_LEASES` for an `aapp` the hook runs), resolved per file against the live list, never released by the child; the verb keeps its locks during the hook and reads fresh after it (§2.9). The kit's own `aapp` subprocesses became in-process calls (#255–#257); the plugin `do` list stays a subprocess and runs after the step's commit, holding no leases (§2.9). Decided 2026-11-21.
* [x] **Question 2 (a live PID that is no longer the holder, or a hung holder):** the holder is identified by PID and process start time; a generous maximum lease age (`LOCK_MAX_AGE`) is the fallback (§2.5). Decided 2026-11-20.
* [x] **Question 3 (recovery of a dead holder's file):** from git: restored when tracked, removed when not (§2.5); recovery from the command's lifecycle in the log is later work, once the telemetry records it reliably. Decided 2026-11-20.

---

## 📦 6. Change Log & Refinement History
* **2026-11-22:** Plan implementation completed and archived to done/.
* **2026-11-21:** Plan activated into ⚡ In Development via start.
* **2026-11-21:** Plan locked and frozen into 🔷 Frozen via freeze.
*Tracks how the plan evolved across sessions.*
* **2026-11-21:** Baseline (Task 0.1), `./aapp test strict quiet` three times at `ce43c5ec`: 284.9 s / 278.5 s / 279.3 s wall, 682.4 s / 663.4 s / 669.2 s cpu; median 279.3 s wall, 669.2 s cpu.
* **2026-11-21:** After (Task 8.11), three times, 1074 tests: 285.0 s / 285.3 s / 284.0 s wall, 690.1 s / 695.0 s / 694.7 s cpu; median 285.0 s wall, 694.7 s cpu (+2.0 % wall, +3.8 % cpu over the baseline, with 37 more tests).
* **2026-11-19:** Drafted from aborted P-178: the plans domain only; the ledger domains follow in P-166 (#251 with P-171).
* **2026-11-20:** Redesigned: a standalone lock broker; a lease from first write to commit; in-place saves keep the inode; five write operations; one lock wait `aapp.lockWait`; Q2 (PID and start time, maximum age fallback) and Q3 (recovery from git) decided.
* **2026-11-22:** After P-179: `done`'s question under `manual` stays before any lease.
* **2026-11-22:** `CHEATSHEET.md`'s settings row: `lockWait` instead of `integrateWait`.
* **2026-11-22:** Each test moved to the task it belongs to (`**Tests:**`); Phase 8 is the checklist.
* **2026-11-21:** Test inventory (new, altered, unchanged); the save guard in `AAPP::Doc::save`; test helpers release at once, `plan_hand_edit` writes raw, `copy_fixture` skips `aapp-locker/`; baseline timing after #255–#258.
* **2026-11-21:** Q1 decided: hooks get the leases lent through the envelope (§2.9, Phase 7); the kit's own subprocesses go in #255–#258.
* **2026-11-21:** Review: the plugin `do` list stays a subprocess (#258 aborted), after the step's commit; the issue lock keeps `aapp.issueFixWait` and every lock outlives it (`lock_max_age`, Task 2.5). Antigravity's findings taken: `CHEATSHEET.md` and the `ARCHITECTURE.md` integration line in Task 8.8; the save refusal is `Doc.pm`'s (`Doc/Plan.pm` leaves the targets); leases carry their owner PID and `END` handles only its own.
<!-- An implementation review adds `## 🔍 7. Implementation Review` (findings, `aapp review flag`) and
     `## 🧩 8. Review Fixes` (the implementer's answers, `aapp review fix`) here, written on first use.
     Neither is written by hand; `aapp review check <id>` lists what is still open (exit 1), so a
     `pre-done` gate can refuse a plan with open findings or unticked fixes. -->
