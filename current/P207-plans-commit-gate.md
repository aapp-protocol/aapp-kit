# 🗺️ Plan P-207: Plans Commit Gate
* **Created:** 2026-11-22 | **Last Refined:** 2026-11-23
* **Target Issue / Milestone:** #277
* **Plan ID:** P-207
* **Changelog:** Fixed: a kit command commits a plan only when every change in it came through the kit; hand and agent edits go in through aapp plan commit alone, past its design lock
* **Commit Mode:** microcommits
* **Changelog Mode:** plan
* **Status:** ⚡ In Development
* **Also Closes:** #278
* **Base:** `765bd743` (develop)
* **Worktree:** .workspace/P207 (plan/P207-plans-commit-gate)
* **Commits:** `1b979298`, `db97c5bb`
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
> 9. **Execution Scratchpad (Optional Helper)**: Use `.plans/scratch/<plan-id>.md` as a shared working board when a task benefits from it—jotting notes, edge cases, or breaking a large §3 task into micro-tasks to resume across sessions or delegate to subagents (tick the §3 task only once its micro-tasks are verified). Check it when resuming if non-empty, and update its `Handoff State` before yielding. Out-of-scope findings still follow Invariant 5 at once, and anything that must last goes into the plan or a commit before done/abort removes the file; never cite the scratch file in a plan, a commit or the changelog.
> 10. **Project Rules**: Apply every rule in `.agents/PROJECT.MD` while implementing: its conventions, checks and documentation targets bind this plan as much as the invariants above.
<!-- AAPP-PROTOCOL:END -->

---

## 1. Context & Architectural Goal
Every commit of a plan file goes through `AAPP::CommitEngine::plans_commit`, which stages the whole file (#277). A kit command that writes a plan and commits it (`aapp commit`'s `plan(record)`, `start`, `done`, `abort`, `block`, `closes`, `join`, `tdd`, `review flag/fix`, `issue hotfix`, the post-rewrite and squash records, `offline sync`) carries along any uncommitted hand or agent edit in that file, unchecked by the design lock, which only `aapp plan commit` runs. Only `freeze`, `freeze-start` (#107), `rename` and `amend` refuse a dirty plan, each on its own.

The lease (P-180) does not cover it: its snapshot is taken when the lease starts, the edit already in it, and `lease_check` compares only size and mtime after the stamp. Doc's recorded hash store cannot serve as proof either: `write_check_report` records a stray write's hash so it warns once (#278), after which a hand edit looks like a kit write.

**Goal:** one gate in `plans_commit`, for every caller: a plan file is committed only when every change in it since its last commit came through the kit, checked against the committed version and the lock's own data. Hand and agent edits stay legitimate and have one way in, `aapp plan commit`, after its design lock and block-order checks. The hash store records only kit writes and approved commits.

---

## 2. Technical Blueprint

### 2.1 The gate (`plans_commit`, through `AAPP::Plan::commit_leases`)
For each plan path a commit names (`is_plan_path`):
1. **Clean at lease start:** the content the file had when its lease was taken (the start hash on the lease line, §2.2) equals the committed version of the lease's origin, `HEAD:<origin rel>` in `.plans`, read through the git accessors (History's `cat-file --batch` reader). The origin covers a moved plan (`done`, `abort`, `restore`, `rename`): it is compared with the path it was committed at. A file whose origin is not tracked (a new draft) has no committed version and passes.
2. **Unchanged since the kit's last write:** at commit, the file's content equals what the lease last wrote (the last-write hash on the lease line, §2.2).
3. Either fails: the commit refuses before staging, with one line naming the file and `aapp plan commit <id> "<what changed>"`; nothing is staged or committed, and the caller's own undo runs as for any failed commit.

### 2.2 The lock records content, not only size and mtime
The lease line on the lease list (on disk) holds two content hashes beside its size and mtime:
- **The start hash:** the file's SHA-256 when the lease was taken (`AAPP::LockBroker::lock`).
- **The last-write hash:** the file's SHA-256 after the holder's last write (`stamp`); `check`'s state test compares it too.

Both live on the lease line, not in the process: a lent lease (the `aapp` a hook runs on the verb's behalf, another process) checks against the lender's start hash, so the delegate commits the verb's own writes, and the lender sees the delegate's writes. A write while the lease is lent stays the hook's, as today (the state test is skipped while lent); when the hook returns, the lender stamps the file as the hook left it. Check 1 of §2.1 reads the start hash, check 2 is `lease_check` with the content test.

### 2.3 The one way in for hand edits
- `plans_commit` takes an option `approved => 1`: the gate's check 1 is skipped (check 2 still runs: nothing may change the file during the commit).
- Two channels pass it, each after its own check of the edit:
  - `aapp plan commit` (through `AAPP::Plan::edit_commit`), after `locked_change` and the block-order check.
  - `aapp plan amend group <gid> decision <n>`, after its design lock accepts a change to the section named only.
- Every other caller keeps calling `plans_commit` unchanged and gets the gate.

### 2.4 Refuse before the main operation
The gate is the last line. A verb whose plan commit comes after a change it cannot undo checks first, with the existing `AAPP::Plan::refuse_uncommitted`, before any change:
- `aapp commit` (`Runner/Commit.pm`): before the code commit, so a refused record never leaves a code commit out of the plan's Commits.
- `start` (`Runner/Plan/Start.pm`): before the branch, the worktree or the status change.
- `done` (`Runner/Plan/Done.pm`): before the archive and the integration.
- The squash record (`AAPP::Plan`, `done`'s squash): covered by `done`'s check.
- `aapp plan rebase` (`Runner/Plan/Rebase.pm`): before the rebase, so only a raw `git rebase` reaches §2.5.
- The refusals of `freeze`, `freeze-start`, `rename` and `amend` stay as they are.

### 2.5 The post-rewrite record: logged, never refused
The `post-rewrite` hook records the rewritten hashes after a rebase git has already made: it cannot refuse. When the gate refuses its plans commit (the plan has uncommitted edits):
- It warns on stderr, naming the plan and the repair: `aapp plan commit <id> "<what changed>"`, then the record again.
- `plans_commit`'s refused `commits` event carries the plan, the reason (`uncommitted`) and the hashes it could not record, so a log watcher can follow the transaction and dispatch the repair or write a note for a person.

### 2.6 The hash store (#278)
- `write_check_report` keeps the hash it warned about in its own record (`<rel>.sha256.warned` beside the recorded hash) and leaves the recorded hash as it is: a stray write still warns once.
- After a successful `plans_commit`, the recorded hash of each plan path is set to the committed content (`AAPP::Doc::record_text`), so the store means "the last version the kit wrote or committed"; an approved hand edit no longer warns.
- The gate never reads the store.

### 🔄 Migration & Compatibility Strategy
- **Compatibility Mode**: `Clean Break`: a plan with uncommitted edits is refused by every kit command but `aapp plan commit`; nothing migrates.
- **Fallback Inventory**: `None (Clean Break)`

---

## 🔨 3. Implementation Steps & Execution Checklist

### 🧪 Test inventory
From a full run with a stub gate (check 1 against `HEAD`, `aapp plan commit` approved; 2026-11-23): 5 refused plans commits, 3 failing tests, all accounted for below.

**New:**
- `t/core/doc_plan.t::test_kit_commit_refuses_hand_edit`: a plans commit of a plan edited by hand, without `approved`, refuses naming `aapp plan commit`; nothing staged.
- `t/core/doc_plan.t::test_moved_plan_checked_at_origin`: a plan edited by hand, then moved by the kit, refuses at the commit.
- `t/core/doc_plan.t::test_hand_edit_during_command_refused`: a hand edit landing after the kit's write, same size and mtime, refuses the commit.
- `t/core/lock_broker.t::test_check_compares_content`: same size and mtime, other content: `check` fails; the start hash is on the line from `lock`.
- `t/verb/commit.t::test_commit_refuses_dirty_plan_first`: `aapp commit` with an uncommitted plan edit refuses before the code commit, naming `aapp plan commit`; no code commit made.
- `t/verb/plan/start.t::test_start_refuses_dirty_plan`: `start` of a plan with uncommitted edits refuses before any change.
- `t/verb/plan/done.t::test_done_refuses_dirty_plan`: `done` of a plan with uncommitted edits refuses before the archive.
- `t/verb/plan/rebase.t::test_rebase_refuses_dirty_plan`: `aapp plan rebase` of a plan with uncommitted edits refuses before rebasing.
- `t/verb/plan/rebase.t::test_post_rewrite_dirty_plan_warns_and_logs`: a raw `git rebase` in the plan's worktree, the plan holding uncommitted edits: the post-rewrite record warns naming the repair and logs the refused `commits` event with the plan, the reason and the hashes.
- `t/verb/plan/commit.t::test_plan_commit_records_hash`: an approved hand edit leaves no stray-write warning after it.
- `t/core/doc.t::test_write_check_report_keeps_recorded_hash`: a reported stray write leaves the recorded hash unchanged and warns once.

**Altered:**
- `t/core/doc_plan.t::test_hand_edit_commit_waits_for_holder`: commits with `approved => 1` (refused by the stub).
- `t/core/doc.t::test_write_check_report_warns_once`: the warned record, not the recorded hash.
- `t/verb/plan/start.t::test_worktree_failing_on_start_rolls_back` and its case in `t/actions/E3.pm` (A082 `on_start`): the fixture's uncommitted note (`plan_change`) is committed first, so the case still tests the on-start rollback (the early check would refuse it otherwise).

**Checked, unchanged:**
| Test | Why it stays |
| :--- | :--- |
| `t/verb/plan/amend.t::test_amend_group_requests_decisions_and_waits_for`, `::test_amend_decision_stamps_its_section` | refused by the stub: `decision` is an approved channel (§2.3) |
| `t/core/hooks.t::test_hook_child_writes_lent_file`, `::test_hook_direct_edit_then_aapp_accepted`, `::test_hook_timeout_capped_while_lent` | refused by the stub (a lent file holding the verb's write): the lender's start hash on the lease line (§2.2) |
| `t/verb/issue.t::test_agent_docs_rules` | failed in the stub's clone only: it reads `.agents/skills`, which a clone has no worktree for |

### Phase 1: The lock and the gate
- [x] Task 1.1: The lease line holds the start hash (`LockBroker::lock`) and the last-write hash (`stamp`); `check` compares content; the lender stamps a lent file when its hook returns (§2.2). **Tests:** `t/core/lock_broker.t::test_check_compares_content`; the `t/core/hooks.t` lent cases checked.
- [x] Task 1.2: The gate in `commit_leases` / `plans_commit`: the start hash against `HEAD:<origin>`, content against the last write; the one-line refusal; the `approved` option (§2.1, §2.3). **Tests:** `t/core/doc_plan.t::test_kit_commit_refuses_hand_edit`, `t/core/doc_plan.t::test_moved_plan_checked_at_origin`, `t/core/doc_plan.t::test_hand_edit_during_command_refused`; `t/core/doc_plan.t::test_hand_edit_commit_waits_for_holder` altered.
- [x] Task 1.3: `aapp plan commit` (through `edit_commit`) and `amend group … decision` pass `approved` (§2.3). **Tests:** the `t/verb/plan/amend.t` decision cases checked.

### Phase 2: Early refusals and the post-rewrite record
- [x] Task 2.1: `aapp commit`, `start`, `done` and `aapp plan rebase` refuse a dirty plan before any change (§2.4). **Tests:** `t/verb/commit.t::test_commit_refuses_dirty_plan_first`, `t/verb/plan/start.t::test_start_refuses_dirty_plan`, `t/verb/plan/done.t::test_done_refuses_dirty_plan`, `t/verb/plan/rebase.t::test_rebase_refuses_dirty_plan`; `t/verb/plan/start.t::test_worktree_failing_on_start_rolls_back` altered (its A082 case in `t/actions/E3.pm` commits its note first).
- [x] Task 2.2: The post-rewrite record warns and logs when refused (§2.5). **Tests:** `t/verb/plan/rebase.t::test_post_rewrite_dirty_plan_warns_and_logs`.

### Phase 3: The hash store
- [x] Task 3.0: `write_check_report` keeps the warned hash apart; `plans_commit` records the committed content's hash (§2.6). **Tests:** `t/core/doc.t::test_write_check_report_keeps_recorded_hash`, `t/verb/plan/commit.t::test_plan_commit_records_hash`; `t/core/doc.t::test_write_check_report_warns_once` altered.

### Phase 4: Docs and verification
- [x] Task 4.1: Contract lines: `lib/docs/core/doc_plan.md`, `lib/docs/core/doc.md`, `lib/docs/core/lock_broker.md`, `lib/docs/verbs/commit.md`, `lib/docs/verbs/plan.md` (the refusal of plan-writing verbs; start, done, rebase).
- [x] Task 4.2: `ARCHITECTURE.md` and `.agents/CODEMAP.md`: the gate in `plans_commit`, the two hashes on the lease line, the approved channels, the hash store's meaning.
- [x] Task 4.3: `./aapp test strict quiet`.
- [x] Task 4.4: Log every finding outside the Target Files as an issue (`aapp issue log`).

---

## 💥 4. Blast Radius & System Boundaries

### 📂 Target Files (Modifications & Additions)
> **Rule for Execution Agent:** You are strictly forbidden from modifying any files outside of this explicit list without prior human approval.
>
> **Authoring rule:** the **first** `backticked path` on a line is the target. Everything after it is prose.
- [ ] `lib/AAPP/CommitEngine.pm` -> The gate; the `approved` option; the hash recorded after a commit.
- [ ] `lib/AAPP/Plan.pm` -> `commit_leases` runs the two checks; `edit_commit` passes `approved`.
- [ ] `lib/AAPP/LockBroker.pm` -> The content hash in `stamp` and `check`.
- [ ] `lib/AAPP/Runner/Plan/Commit.pm` -> `aapp plan commit` is an approved channel.
- [ ] `lib/AAPP/Runner/Plan/Amend.pm` -> `decision` is an approved channel.
- [ ] `lib/AAPP/Runner/Commit.pm` -> `aapp commit` refuses a dirty plan before the code commit.
- [ ] `lib/AAPP/Runner/Plan/Start.pm` -> `start` refuses a dirty plan first.
- [ ] `lib/AAPP/Runner/Plan/Done.pm` -> `done` refuses a dirty plan first.
- [ ] `lib/AAPP/Runner/Plan/Rebase.pm` -> `aapp plan rebase` refuses a dirty plan first.
- [ ] `lib/AAPP/Hooks/PostRewrite.pm` -> The refused record warns and logs.
- [ ] `lib/AAPP/Doc.pm` -> `write_check_report` keeps the warned hash apart.
- [ ] `t/core/doc_plan.t` -> The gate.
- [ ] `t/core/lock_broker.t` -> The content check, the start hash.
- [ ] `t/core/doc.t` -> The hash store.
- [ ] `t/verb/commit.t` -> `aapp commit`'s early refusal.
- [ ] `t/verb/plan/commit.t` -> The approved channel's recorded hash.
- [ ] `t/verb/plan/start.t` -> `start`'s early refusal; the on-start rollback case.
- [ ] `t/verb/plan/done.t` -> `done`'s early refusal.
- [ ] `t/verb/plan/rebase.t` -> `rebase`'s early refusal; the post-rewrite warning and event.
- [ ] `t/actions/E3.pm` -> A082's on-start case commits its note first.
- [ ] `lib/docs/core/doc_plan.md` -> Contract lines.
- [ ] `lib/docs/core/doc.md` -> Contract lines.
- [ ] `lib/docs/core/lock_broker.md` -> Contract lines.
- [ ] `lib/docs/verbs/commit.md` -> Contract lines.
- [ ] `lib/docs/verbs/plan.md` -> The refusal of plan-writing verbs.
- [ ] `ARCHITECTURE.md` -> The gate and the lock's content hash.
- [ ] `.agents/CODEMAP.md` -> `plans_commit`, `commit_leases`, `LockBroker::stamp`/`check`, the hash store.

### 🛑 Out of Bounds (Do Not Touch)
- [ ] `lib/AAPP/Runner/Plan/Freeze.pm` -> Its refusal of a dirty plan stays as it is (§2.4).

### Amendments
- **R1** 2026-11-23 · P-207 · `t/actions/E6.pm` · test_done_refuses_dirty_plan reads its facts from an action: a done case of a plan with uncommitted edits in t/actions/E6.pm — committed
- **DEV-1** 2026-11-23 · `lib/AAPP/Hooks/PostRewrite.pm` · the post-rewrite record checks for uncommitted edits before writing and logs its own refused commits.record event (plan, reason uncommitted, hashes), instead of relying on plans_commit's refused event
- **DEV-2** 2026-11-23 · `lib/AAPP/Plan.pm` · refuse_uncommitted judges a file this process already leased by the lease's start hash, not by a diff against HEAD: group done's internal aapp commit holds the kit's own pending Worktree write

---

## ❓ 5. Open Questions (Optional / Gate)
* [x] **Question 1:** The test inventory: from a full run with a stub gate (2026-11-23), recorded in §3.
* [x] **Question 2:** The refusal text: one line naming the file and `aapp plan commit <id> "<what changed>"`; no raw git hint.

---

## 📦 6. Change Log & Refinement History
* **2026-11-23:** Plan activated into ⚡ In Development via start.
* **2026-11-23:** Plan locked and frozen into 🔷 Frozen via freeze.
* **2026-11-22:** Drafted from #277 and #278: one gate in `plans_commit`, checked against the committed version and the lock's content hash; `aapp plan commit` the one approved channel; the hash store records only kit writes and commits.
* **2026-11-23:** Stub-gate run: `decision` is a second approved channel; the lease line holds the start and last-write hashes, so a lent lease checks against its lender; `aapp commit`, `start`, `done` and `aapp plan rebase` refuse a dirty plan before any change; the post-rewrite record warns and logs for a log watcher; the test inventory recorded; Q1 and Q2 resolved.
