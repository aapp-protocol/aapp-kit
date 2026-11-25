# 🗺️ Plan P-222: Commit Record After Rewrite
* **Created:** 2026-11-24 | **Last Refined:** 2026-11-24
* **Target Issue / Milestone:** #283
* **Plan ID:** P-222
* **Changelog:** Changed: Commit Record After Rewrite
* **Commit Mode:** microcommits
* **Changelog Mode:** plan
* **Status:** ⚡ In Development
* **Base:** `9a26a275` (develop)
* **Worktree:** .workspace/P222 (plan/P222-commit-record-after-rewrite)
* **Commits:** `df2625b0`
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
When `AAPP::Hooks::PostRewrite` cannot commit an updated `* **Commits:**` line after a `rebase` or `amend` (because the plan has uncommitted edits or `plans_commit` fails), it currently instructs the user to set `* **Commits:** <val>` by hand and run `aapp plan commit <id> "record commits after <mode>"`. That fails because an `⚡ In Development` plan's header is locked against `aapp plan commit`. Meanwhile, `aapp commit adopt <sha>...` only appends SHAs and cannot remove stale pre-rewrite or dropped SHAs.

**Goal:** Add `aapp commit record <sha>...` (and `aapp commit record none` when all commits were dropped) to replace `* **Commits:**` for the bound in-development plan, and update `PostRewrite.pm` to print the `aapp commit record` recovery command.

---

## 2. Technical Blueprint

### 2.1 `aapp commit record` (`lib/AAPP/Runner/Commit.pm`)
- **Syntax:** `aapp commit record (<sha>... | none)`
- **Preconditions:** Same plan resolution and `⚡ In Development` / holding-worktree / `refuse_uncommitted` checks as `adopt`. Refuses if combined with `amend`, `adopt`, `amendment`, `changelog`, or a commit message, or if no SHAs / `none` are given (or if `none` is mixed with SHAs).
- **Behavior:**
  - When `none` is given: sets `* **Commits:**` to `none` via `AAPP::Plan::write_plan_commits($pf)`.
  - When `<sha>...` are given: validates each `<sha>` exists (`$s^{commit}`) and is contained in a branch or remote ref (`refs/heads`, `refs/remotes`), normalizes each to its short SHA (preserving order, deduplicating), and replaces `* **Commits:**` with those SHAs via `AAPP::Plan::write_plan_commits($pf, @short)` (unlike `adopt`, no `[Adopt Warning]` is printed).
  - Commits the plan file in `.plans/` via `record_plan($c, "plan(record): record " . (@short ? scalar(@short) . " commit(s)" : "none") . " for $c->{pid}")` (matching `adopt`'s `plan(record): adopt <n> commit(s) for P-NN` subject format) and logs `observed('record', $c, '', '', 0)`.
- **Atomic mode:** Like `adopt`, `record` is unaffected by `aapp.commitMode = atomic`.

### 2.2 `PostRewrite.pm` recovery hints (`lib/AAPP/Hooks/PostRewrite.pm`)
- Compute `my $rec = @shas ? join(' ', @shas) : 'none';`.
- When `$dirty` (line 147): tell the user to commit their plan edits with `aapp plan commit $bound "<what changed>"`, then run `aapp commit record $rec`.
- When `plans_commit` fails (line 163): tell the user to run `aapp commit record $rec` instead of editing `* **Commits:**` by hand and running `aapp plan commit`.

### 🔄 Migration & Compatibility Strategy
- **Compatibility Mode**: `Clean Break`
- **Fallback Inventory**: `None (Clean Break)`

---

## 🔨 3. Implementation Steps & Execution Checklist

### 🧪 Required Tests (Failure & Boundary Assertions)
- [x] `t/verb/commit.t::test_record_replaces_commits` -> `aapp commit record <sha>...` replaces existing `* **Commits:**` (dropping stale SHAs) without printing `[Adopt Warning]`, `aapp commit record none` sets `none`, and unknown/unreachable SHAs or missing args refuse
- [x] `t/core/rebase.t::test_post_rewrite_refusal_names_commit_record` -> when `post-rewrite` cannot commit (dirty plan or `plans_commit` failure), its stderr names `aapp commit record` and does not tell the user to edit `* **Commits:**` by hand

### Phase 1: `aapp commit record`
- [x] Task 1.1: Parse `record` in `AAPP::Runner::Commit::run` and implement `record($c)` in `lib/AAPP/Runner/Commit.pm`.

### Phase 2: `PostRewrite.pm` hints
- [x] Task 2.1: Update both refusal hints in `lib/AAPP/Hooks/PostRewrite.pm` to print `aapp commit record <shas|none>`.

### Phase 3: Verification & Documentation
- [x] Task 3.1: Add `test_record_replaces_commits` in `t/verb/commit.t` and `test_post_rewrite_refusal_names_commit_record` in `t/core/rebase.t`; update `lib/docs/verbs/commit.md` and `lib/docs/core/rebase.md`.
- [x] Task 3.2: Run `prove -l t/verb/commit.t t/core/rebase.t` and `./aapp test strict quiet`.
- [x] Task 3.3: Log every finding outside the Target Files as an issue (`aapp issue log`); none stays in chat only.

---

## 💥 4. Blast Radius & System Boundaries

### 📂 Target Files (Modifications & Additions)
- [ ] `lib/AAPP/Runner/Commit.pm` -> Add `record` subcommand to replace `* **Commits:**` with validated SHAs or `none`.
- [ ] `lib/AAPP/Hooks/PostRewrite.pm` -> Update refusal hints to point to `aapp commit record`.
- [ ] `lib/docs/verbs/commit.md` -> Document `record (<sha>... | none)` form, preconditions, failure modes, effects, and test assertion.
- [ ] `lib/docs/core/rebase.md` -> Document `test_post_rewrite_refusal_names_commit_record` under `## Tests`.
- [ ] `t/verb/commit.t` -> Add `test_record_replaces_commits`.
- [ ] `t/core/rebase.t` -> Add `test_post_rewrite_refusal_names_commit_record`.

### 🛑 Out of Bounds (Do Not Touch)
- [ ] `lib/AAPP/Runner/Plan/Commit.pm` -> Design-lock header protection remains unchanged.

---

## ❓ 5. Open Questions (Optional / Gate)
*(None — design is fully specified)*

---

## 📦 6. Change Log & Refinement History
* **2026-11-25:** Plan activated into ⚡ In Development via start.
* **2026-11-25:** Plan locked and frozen into 🔷 Frozen via freeze.
* **2026-11-24:** Plan initialized from `#283`.
* **2026-11-24:** Refined §1–§4: specified `aapp commit record (<sha>... | none)` and updated `PostRewrite.pm` recovery hints.
* **2026-11-25:** Implemented §3 tasks; `./aapp test strict quiet` passed (79/79 files, 1150/1150 tests).

