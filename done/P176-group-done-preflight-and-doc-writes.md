# 🗺️ Plan P-176: Group Done Preflight And Doc Writes
* **Created:** 2026-11-19 | **Last Refined:** 2026-11-19
* **Target Issue / Milestone:** #250
* **Plan ID:** P-176
* **Changelog:** Fixed: a group's done checks its checkout and binding up front; decisions stamp their sections; group docs are written as UTF-8
* **Commit Mode:** microcommits
* **Changelog Mode:** plan
* **Status:** ✅ Done
* **Also Closes:** #249, #246, #247
* **Base:** `abc66b78` (develop)
* **Worktree:** .workspace/P176 (plan/P176-group-done-preflight-and-doc-writes)
* **Commits:** `d5b14356`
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
P-111's `done` was the first Perl `done` of a large group, and it stopped four times before it landed:
- **#250** the main checkout's active buffer held the group; the docs commit in `.workspace/P111` was refused (`AAPP::Runner::Commit`: *already bound in worktree*), nothing archived.
- **#249** the main checkout was on the feature branch; `git worktree add` failed with git's own error, and `done` deletes that branch at the end.
- **#246** sections a `decision` wrote had no `<!-- aapp-base: … -->` line (`plan amend group … decision` never stamps); `done` refused them.
- **#247** `_write_raw` and `group_stamp` print decoded text to raw handles: `Wide character in print`.

**Goal:** a group's `done` checks every precondition up front with a clear message, releases what it owns, and every write of group docs is stamped and encoded, so the next group lands in one run.

---

## 2. Technical Blueprint

### 2.1 Preflight of a group's `done` (#249, #250)
Before anything is merged or written (`AAPP::Plan::group_done_prepare`):
- **Feature branch checked out elsewhere (#249):** any worktree but the group's own `.workspace/P<id>` with the feature branch checked out refuses, naming the worktree and `git switch <other branch>` there. Read from `AAPP::Git::Worktree::worktree_list`.
- **Group bound in another buffer (#250):** a worktree whose active-plan buffer holds the group (`AAPP::Plan::holding_worktree`) has it released: the buffer is cleared (`<buffer>.prev` keeps the value, as `write_active_buffer` does), with a notice naming the worktree. The group is being archived; no session works it any longer.

### 2.2 Decisions stamp their sections (#246)
`plan amend group <gid> decision`, before its plans commit, stamps the group plan (`AAPP::Plan::group_stamp`), so a section the decision writes gets its base line in the same commit, as `aapp plan commit` does.

### 2.3 Encoded writes (#247)
`AAPP::Plan::_write_raw` and the temporary file of `group_stamp` write UTF-8 bytes (`Encode::encode('UTF-8', …)`, or a `:encoding(UTF-8)` layer), so no `Wide character` warning and no double-encoded text.

### 🔄 Migration & Compatibility Strategy
- **Compatibility Mode**: `Clean Break`
- **Fallback Inventory**: `None (Clean Break)`

---

## 🔨 3. Implementation Steps & Execution Checklist

### Phase 1: Preflight
- [x] Task 1.1: `group_done_prepare` refuses when the feature branch is checked out in another worktree, naming it (#249).
- [x] Task 1.2: `group_done_prepare` releases a buffer holding the group, with a notice (#250).

### Phase 2: Doc writes
- [x] Task 2.1: `decision` stamps the group plan before its commit (#246).
- [x] Task 2.2: `_write_raw` and `group_stamp` write UTF-8 bytes (#247).

### Phase 3: Verification & Documentation
- [x] Task 3.1: Tests: feature branch checked out in the main checkout refuses with the hint; a buffer holding the group is released and `done` lands; a decision's section carries a base line; group docs with non-ASCII text (emoji headings) applied without warning and byte-equal.
- [x] Task 3.2: Contract lines in `lib/docs/verbs/plan.md` (`done`, `amend … decision`).
- [x] Task 3.3: `./aapp test strict quiet` passes.
- [ ] Task 3.4: Log every finding outside the Target Files as an issue (`aapp issue log`); none stays in chat only.

---

## 💥 4. Blast Radius & System Boundaries
*Defines exactly what files may be modified or created. Serves as a strict boundary wall for execution.*

### 📂 Target Files (Modifications & Additions)
> **Rule for Execution Agent:** You are strictly forbidden from modifying any files outside of this explicit list without prior human approval.
>
> **Authoring rule:** the **first** `backticked path` on a line is the target. Everything after it is prose — the pre-commit hook ignores it, so naming another file in a description does *not* grant access to it. To add a second file, give it its own line. (`NEW FILE` and similar markers are skipped, so the path after them is used.)
- [ ] `lib/AAPP/Plan.pm` -> Preflight in `group_done_prepare`; encoded `_write_raw` and `group_stamp`.
- [ ] `lib/AAPP/Runner/Plan/Amend.pm` -> `decision` stamps the group plan.
- [ ] `t/verb/plan/done.t` -> Preflight cases and the encoded group docs.
- [ ] `t/verb/plan/amend.t` -> A decision's section carries a base line.
- [ ] `lib/docs/verbs/plan.md` -> Contract lines and test names.
- [x] `t/core/integrate.t` -> R1 (by P-176)
- [x] `lib/docs/core/integrate.md` -> R2 (by P-176)

### 🛑 Out of Bounds (Do Not Touch)
- [ ] `lib/AAPP/Runner/Commit.pm` -> The binding refusal stays; `done` releases the buffer instead.

### Amendments
- **R1** 2026-11-19 · P-176 · `t/core/integrate.t` · group-done preflight and encoding tests need chain G (group P-56); done.t reads E6 snapshots only — closed · landed `d5b14356`
- **R2** 2026-11-19 · P-176 · `lib/docs/core/integrate.md` · contract lines for R1's two new integrate.t tests — closed · landed `d5b14356`
- R1 2026-11-19 · `t/core/integrate.t` · group-done preflight and encoding tests need chain G (group P-56); done.t reads E6 snapshots only (by P-176, landed `d5b14356`)
- R2 2026-11-19 · `lib/docs/core/integrate.md` · contract lines for R1's two new integrate.t tests (by P-176, landed `d5b14356`)

---

## ❓ 5. Open Questions (Optional / Gate)
*Use this section ONLY for genuine, unresolved decisions requiring human input. If the design is fully determined, write `*(None — design is fully specified)*`.*
*Do NOT populate with already-decided choices or answer questions yourself.*
* [x] **Question 1 (#250, release or refuse):** `done` releases a buffer holding the group, with a notice; #249 still refuses, as only the developer switches a checkout. Decided 2026-11-19.

---

## 📦 6. Change Log & Refinement History
* **2026-11-19:** Plan implementation completed and archived to done/.
* **2026-11-19:** Plan activated into ⚡ In Development via start.
* **2026-11-19:** Plan locked and frozen into 🔷 Frozen via freeze.
*Tracks how the plan evolved across sessions.*
* **2026-11-19:** Drafted for #250 with #249, #246, #247 from the P-111 done run; Q1 open.
<!-- An implementation review adds `## 🔍 7. Implementation Review` (findings, `aapp review flag`) and
     `## 🧩 8. Review Fixes` (the implementer's answers, `aapp review fix`) here, written on first use.
     Neither is written by hand; `aapp review check <id>` lists what is still open (exit 1), so a
     `pre-done` gate can refuse a plan with open findings or unticked fixes. -->

