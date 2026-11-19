# 🗺️ Plan P-178: Plans Write Lock
* **Created:** 2026-11-19 | **Last Refined:** 2026-11-19
* **Target Issue / Milestone:** #251
* **Plan ID:** P-178
* **Changelog:** Fixed: one lock serialises the verbs that write in .plans, so no shared ledger change is lost
* **Commit Mode:** microcommits
* **Changelog Mode:** plan
* **Status:** ❌ Aborted
* **Aborted:** 2026-11-19 | **Reason:** Lock first for plan documents only; #251 waits for the ledger plans (P-166)
* **Base:** none
* **Commits:** none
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
`AAPP::CommitEngine::plans_commit` stages and commits only the paths it is given, so two verbs never sweep each other's files into a commit. But several verbs read a shared file of `.plans`, change it in memory and write it back: `ISSUES.md`, `done/000-issues-archive.md`, `done/000-archive-ledger.md`, `issues_road_map.md`, `plans_road_map.md`, `pickup.md`, a group plan. Two such verbs at once lose one change (#251). A group's `done` runs for minutes (the test gate), so a `draft` or an `issue log` in that window is likely. Only the issue ledger (`issue`) and integration (`integrate/<branch>`) have locks today.

**Goal:** one lock serialises every verb that writes in `.plans`; a second verb waits a bounded time and then refuses, naming the holder.

---

## 2. Technical Blueprint

### 2.1 The `plans` lock
- One named lock, `plans`, through the existing engine (`AAPP::Paths::lock_acquire` / `lock_release`): a directory in the git common dir with the holder's PID, stale holders taken over, re-entrant within one process.
- **Wait:** `aapp.plansLockWait` seconds (default in `AAPP::Constants`, Question 2), with the engine's growing steps and its waiting notices; at the limit the verb refuses before writing anything, naming the holder's PID and command.
- **The holder's command:** the lock file records the command line beside the PID, so the refusal says *`aapp done P-111` holds .plans*.

### 2.2 Who takes it
See Question 1. Whatever the scope, the lock is taken before the verb's first read of a file it will write, and released after its last plans commit (an `END` block and the signal handlers release it too).

### 2.3 Hooks and plugins
A `pre-*`/`on-*`/`post-*` handler or a plugin runs as a child process: a writing `aapp` verb it starts would wait on its parent's lock. Plugin steps already refuse writing verbs (P-77); a lifecycle hook calling a writing verb gets the same refusal while its parent holds `plans`, naming `do` lists or a run after the verb.

### 🔄 Migration & Compatibility Strategy
- **Compatibility Mode**: `Clean Break`
- **Fallback Inventory**: `None (Clean Break)`

---

## 🔨 3. Implementation Steps & Execution Checklist

### Phase 1: The lock
- [ ] Task 1.1: `aapp.plansLockWait` and its default in `AAPP::Constants`; the lock file records the holder's command.
- [ ] Task 1.2: Take and release `plans` where Question 1 places it; release on exit and on signals.
- [ ] Task 1.3: A writing verb started by a hook while its parent holds `plans` refuses, naming the way out.

### Phase 2: Verification & Documentation
- [ ] Task 2.1: Tests: a second writing verb waits and refuses at the limit naming the holder; a read-only verb (`status`, `plan status`, `issue list`) never waits; re-entrance inside one verb (`done` closing issues); a stale lock taken over; a hook calling a writing verb refused.
- [ ] Task 2.2: `docs/reference/03-configuration-matrix.md` (`aapp.plansLockWait`); `ARCHITECTURE.md` (*Parent Integration Lock*: the named locks); the contracts of the verbs that take it.
- [ ] Task 2.3: `./aapp test strict quiet` passes.
- [ ] Task 2.4: Log every finding outside the Target Files as an issue (`aapp issue log`); none stays in chat only.

---

## 💥 4. Blast Radius & System Boundaries
*Defines exactly what files may be modified or created. Serves as a strict boundary wall for execution.*

### 📂 Target Files (Modifications & Additions)
> **Rule for Execution Agent:** You are strictly forbidden from modifying any files outside of this explicit list without prior human approval.
>
> **Authoring rule:** the **first** `backticked path` on a line is the target. Everything after it is prose — the pre-commit hook ignores it, so naming another file in a description does *not* grant access to it. To add a second file, give it its own line. (`NEW FILE` and similar markers are skipped, so the path after them is used.)
- [ ] `lib/AAPP/Constants.pm` -> `DEFAULT_PLANS_LOCK_WAIT`.
- [ ] `lib/AAPP/Paths.pm` -> The lock file records the holder's command.
- [ ] `lib/AAPP/Runner.pm` -> Takes and releases `plans` for writing verbs (if Question 1 picks the dispatcher).
- [ ] `lib/AAPP/HookDispatcher.pm` -> A hook's writing verb refused while its parent holds `plans`.
- [ ] `NEW FILE` -> `t/core/plans_lock.t` -> The lock's cases.
- [ ] `NEW FILE` -> `lib/docs/core/plans_lock.md` -> Its contract.
- [ ] `lib/AAPP/Tests.pm` -> Registers `plans_lock`.
- [ ] `ARCHITECTURE.md` -> The named locks.

### 🛑 Out of Bounds (Do Not Touch)
- [ ] `lib/AAPP/CommitEngine.pm` -> `plans_commit` keeps staging only its paths; the lock is taken before, not inside it.

---

## ❓ 5. Open Questions (Optional / Gate)
*Use this section ONLY for genuine, unresolved decisions requiring human input. If the design is fully determined, write `*(None — design is fully specified)*`.*
*Do NOT populate with already-decided choices or answer questions yourself.*
* [ ] **Question 1 (scope of the lock):** (a) the dispatcher (`AAPP::Runner`) takes `plans` for the whole run of every command and word that writes in `.plans`, from a list in `AAPP::Constants`: one place, simple, but a `draft` waits for a whole `done` (minutes); (b) each ledger writer takes it around its read-modify-write only: short waits, but every writer of every shared file must take it, and a missed one is the bug again. Proposal: (a) — one place cannot be missed, and a draft waiting during a `done` is the safe outcome.
* [x] **Question 2 (wait):** `aapp.plansLockWait` defaults to 60 s, configurable per project; then the verb refuses, naming the holder. Decided 2026-11-19.

---

## 📦 6. Change Log & Refinement History
* **2026-11-19:** Plan aborted: Lock first for plan documents only; #251 waits for the ledger plans (P-166)
*Tracks how the plan evolved across sessions.*
* **2026-11-19:** Drafted for #251 from the P-111 done run; Q1, Q2 open.
<!-- An implementation review adds `## 🔍 7. Implementation Review` (findings, `aapp review flag`) and
     `## 🧩 8. Review Fixes` (the implementer's answers, `aapp review fix`) here, written on first use.
     Neither is written by hand; `aapp review check <id>` lists what is still open (exit 1), so a
     `pre-done` gate can refuse a plan with open findings or unticked fixes. -->

