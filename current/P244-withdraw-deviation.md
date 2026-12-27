# 🗺️ Plan P-244: Withdraw Deviation
* **Created:** 2026-12-27
* **Last Refined:** 2026-12-27
* **Target Issue:** none
* **Plan ID:** P-244
* **Changelog:** Added: `aapp amend withdraw <pid> DEV-<n> "<reason>"` withdraws a deviation; its line stays, marked withdrawn
* **Commit Mode:** microcommits
* **Changelog Mode:** plan
* **Status:** ⚡ In Development
* **Base:** `3dad5b79` (develop)
* **Worktree:** .workspace/P244 (plan/P244-withdraw-deviation)
* **Commits:** `d76771a9`, `6582d67a`, `4f2c9c9e`, `3d459e0f`, `5f47b366`, `37336c03`, `3611db6e`, `c91ff7f2`, `80b1ebc7`, `f5ccc1b6`, `f8b0dd2e`, `9ca01c5f`, `7944c7c0`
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
A deviation (`aapp amend deviation`) cannot be taken back. Requests and corrections can (`aapp amend withdraw`), and keep their line with a closing state. A deviation logged by mistake, or made obsolete by later work, stays in the ledger as if it still held. This plan lets the plan's owner withdraw a deviation the same way: the line stays, marked withdrawn, so the ledger keeps its audit trail.

---

## 2. Technical Blueprint
1. **Form:** `aapp amend withdraw <pid> DEV-<n> "<reason>"`. The `DEV-` prefix (any case: `DEV-2`, `dev-2`) names a deviation; a bare number, `R<n>` or `C<n>` keeps today's meaning. One deviation per call.
2. **Line:** `- **DEV-<n>** <date> · [`<path>` · ]<why> — withdrawn: <reason>`. `AAPP::Doc::Ledger` gets the state in `deviation_parse` / `deviation_render` (one parser, one renderer); a deviation with no state is in force.
3. **Who and when:** from the plan's own checkout (the owner check `deviation` uses), while the plan is ⚡ In Development or 🏁 Implemented. Refused: an unknown `DEV-<n>`, one already withdrawn, another checkout, any other status, no reason. Under `aapp.governance strict` it passes the same governance gate as `deviation`.
4. **Commit and events:** `amend(withdraw): <pid> DEV-<n>` under the ledger lock, then `post-amend` and the `amend` event (`event` `withdraw`, `record` `deviation`, `record_id` `DEV-<n>`, `reason`), as every amend action.
5. **Readers:** `aapp amend status` and `aapp plan status <id> amendments` show a withdrawn deviation with its state; `plan status` counts only deviations in force.

### 🔄 Migration & Compatibility Strategy
- **Compatibility Mode**: `Clean Break` (Default)
- **Fallback Inventory**: `None (Clean Break)`

---

## 🔨 3. Implementation Steps & Execution Checklist

### Phase 1: Ledger line
- [x] Task 1.1: `deviation_parse` / `deviation_render` read and write the `— withdrawn: <reason>` state (`t/core/doc_ledger.t`); `AAPP::Amend::deviations` returns it.

### Phase 2: The command
- [ ] Task 2.1: `aapp amend withdraw <pid> DEV-<n> "<reason>"` (§2.1, §2.3, §2.4); `amend.t`: withdrawn, the line kept with its state, the commit subject and event; every refusal of §2.3, nothing committed.
- [x] Task 2.2: Readers (§2.5): `amend status` and `plan status` show and count it; tests in their files.

### Phase 3: Verification & Documentation
- [x] Task 3.1: `amend.md` contract, `docs/reference/16-group-amendments.md` §4, `docs/reference/02-cli-commands-and-verbs.md`, the `CHEATSHEET.md` `amend withdraw` row, `MANUAL.md` if it names deviations.
- [x] Task 3.2: Run the full suite.
- [x] Task 3.3: Log every finding outside the Target Files as an issue (`aapp issue log`); none stays in chat only.

---

## 💥 4. Blast Radius & System Boundaries

### 📂 Target Files (Modifications & Additions)
> **Rule for Execution Agent:** You are strictly forbidden from modifying any files outside of this explicit list without prior human approval.
- [ ] `lib/AAPP/Doc/Ledger.pm` -> The deviation state in its parser and renderer.
- [ ] `lib/AAPP/Amend.pm` -> `deviations` returns the state.
- [ ] `lib/AAPP/Runner/Amend.pm` -> `withdraw` of `DEV-<n>`.
- [ ] `lib/AAPP/Runner/Plan/Status.pm` -> Withdrawn deviations shown, not counted.
- [ ] `t/core/doc_ledger.t` -> The deviation state parsed and rendered.
- [ ] `lib/docs/core/doc_ledger.md` -> Its test line.
- [ ] `t/verb/amend.t` -> The command and its refusals.
- [ ] `t/verb/plan/status.t` -> The reader.
- [ ] `lib/docs/verbs/amend.md` -> Form, refusals, effects, test lines.
- [ ] `lib/docs/verbs/plan.md` -> The plan status test line.
- [ ] `docs/reference/16-group-amendments.md` -> §4 A deviation.
- [ ] `docs/reference/02-cli-commands-and-verbs.md` -> The `amend withdraw` form.
- [ ] `CHEATSHEET.md` -> The `amend withdraw` row names `DEV-<n>`.
- [ ] `MANUAL.md` -> Only if it names deviations.
- [ ] `CHANGELOG.md` -> The plan's entry.

### 🛑 Out of Bounds (Do Not Touch)
- [ ] `lib/AAPP/Runner/Plan/Done.pm` -> `done` archives the ledger as it is.

### Amendments
- **R1** 2026-12-27 · P-244 · `t/actions/E0.pm` · the deviating status fixture gets a withdrawn DEV-2, so status.t checks plan status counts deviations in force only — committed
- **R2** 2026-12-27 · P-244 · `docs/reference/08-output-json.md` · amend status json gains deviations: [{n, date, path, why, state}] — committed
- **DEV-1** 2026-12-27 · `lib/AAPP/Runner/Amend.pm` · withdraw names its line by prefix (R<n>, DEV-<n>, C<n> on an archived plan); a bare number is refused, so R2 and DEV-2 cannot be confused (developer's call)

---

## ❓ 5. Open Questions (Optional / Gate)
* [x] **Question 1:** Withdraw a deviation of an archived plan too (an approver's step, as corrections), or only while the plan is in development or implemented? **Answer (user, 2026-12-27):** only while in development or implemented. A done plan's ledger is never changed: after `done` squashes its commits, nothing else would show the deviation held.

---

## 📦 6. Change Log & Refinement History
* **2026-12-27:** Plan frozen and activated into ⚡ In Development via freeze-start.
* **2026-12-27:** Drafted: withdrawing a deviation, the line kept with a state, as requests and corrections.
* **2026-12-27:** Q1 answered: no withdrawal on an archived plan.
