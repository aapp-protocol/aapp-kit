# 🗺️ Plan P-180: Plan Documents Write Lock
* **Created:** 2026-11-19 | **Last Refined:** 2026-11-19
* **Target Issue / Milestone:** #[Issue ID or Milestone] *(`aapp draft <slug> issue <num>` writes the issue ID here and links this plan in the issue's `Target Plan / Fix` cell — the issue stays open until the fix ships)*
* **Plan ID:** P-180
* **Changelog:** Added: a central lock; every write of a plan document is an operation on a fresh read under it, so no change is lost
* **Commit Mode:** microcommits
* **Changelog Mode:** plan
* **Status:** 🟣 Under Review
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
Two verbs writing the same file in `.plans` at once can lose a change: each reads, changes its copy and writes it back (#251). Reads happen everywhere and for many purposes (status, lists, checks, gates), so a lock taken at read time cannot work. The plan documents (`current/*.md`, plans and group plans) already have one writer, P-163's document layer (`AAPP::Doc`, `AAPP::Doc::Plan`); the ledgers do not yet, and get theirs in group P-166.

**Goal:** a central lock function, and the `plans` domain on every write of a plan document: the write is an operation applied to a fresh read, under the lock, for milliseconds. Reads never lock. The ledger domains follow in P-166 with the same function (#251 closes with P-171).

---

## 2. Technical Blueprint

### 2.1 The central function
`AAPP::Paths::with_lock($domain, $code)`: takes the named lock `<domain>` through the existing engine (`lock_acquire`: a directory with the holder's PID in the git common dir, stale holders taken over), runs `$code`, releases it, also when `$code` dies or the process is interrupted. Rules:
- **One domain per operation:** taking a second domain inside `$code` is refused as a bug (`die "AAPP: …"`), so no deadlock can arise.
- **Re-entrant in its own domain:** a nested `with_lock` on the same domain in the same process runs at once.
- **Wait:** `aapp.lockWait` seconds (default 60 in `AAPP::Constants`, configurable per project), with the engine's waiting notices; at the limit the operation refuses, naming the holder's PID and command (the lock file records the command line).

### 2.2 The `plans` domain: write = operation on a fresh read
- `AAPP::Doc::Plan->plan_edit($file, $code)`: under `with_lock('plans', …)` reads the plan fresh, hands the document to `$code`, saves it when `$code` returns OK, discards it otherwise. `$code` re-checks any precondition it depends on against the fresh document and returns a refusal when it no longer holds.
- Every write of a plan document goes through `plan_edit` (or `AAPP::Doc::move` under the same lock for a rename or archive move). A verb may read a plan any time without a lock; it never saves a copy it read earlier.
- `save` of a plan document outside `plan_edit` is refused (`die "AAPP: …"`): the lock cannot be forgotten.

### 2.3 Not in this plan
- The ledgers (`ISSUES.md`, `000-issues-archive.md`, `issues_road_map.md`, `000-archive-ledger.md`, `000-aborted-ledger.md`, `plans_road_map.md`, `pickup.md`): their writes are spread until group P-166 gives them one owner; P-166's shared decisions take `with_lock` with one domain per ledger family.

### 🔄 Migration & Compatibility Strategy
- **Compatibility Mode**: `Clean Break`
- **Fallback Inventory**: `None (Clean Break)`

---

## 🔨 3. Implementation Steps & Execution Checklist

### Phase 1: The lock function
- [ ] Task 1.1: `AAPP::Paths::with_lock`; the lock file records the holder's command; `aapp.lockWait` and `DEFAULT_LOCK_WAIT_SECONDS` (60) in `AAPP::Constants`.

### Phase 2: Plan documents
- [ ] Task 2.1: `AAPP::Doc::Plan->plan_edit` and the move under the lock; `save` of a plan document refuses outside it.
- [ ] Task 2.2: Every caller that saves a plan document (`->save()` in `AAPP::Plan`, `AAPP::Issue`, `AAPP::MiniPlan`, `AAPP::Review`, `AAPP::GroupDocs`, `AAPP::Runner::Offline`, `AAPP::Runner::Plan::Tdd`, `AAPP::Runner::Plan::Amend`, `AAPP::Hooks::PostRewrite`) moves to `plan_edit`, its preconditions re-checked inside.

### Phase 3: Verification & Documentation
- [ ] Task 3.1: Tests: a second process waits and refuses at the limit naming the holder; reads never wait; two writers of one plan both land (no lost change); a precondition gone stale refuses inside `plan_edit`; a second domain inside `with_lock` dies; same-domain nesting runs; a stale lock is taken over; `save` outside `plan_edit` dies.
- [ ] Task 3.2: `docs/reference/03-configuration-matrix.md` (`aapp.lockWait`); `ARCHITECTURE.md` (the named locks, the write rule); `.agents/CODEMAP.md` (`with_lock`, `plan_edit`); P-166 §2 gains the ledger decision (a plans commit of P-166, outside this plan's code).
- [ ] Task 3.3: `./aapp test strict quiet` passes.
- [ ] Task 3.4: Log every finding outside the Target Files as an issue (`aapp issue log`); none stays in chat only.

---

## 💥 4. Blast Radius & System Boundaries
*Defines exactly what files may be modified or created. Serves as a strict boundary wall for execution.*

### 📂 Target Files (Modifications & Additions)
> **Rule for Execution Agent:** You are strictly forbidden from modifying any files outside of this explicit list without prior human approval.
>
> **Authoring rule:** the **first** `backticked path` on a line is the target. Everything after it is prose — the pre-commit hook ignores it, so naming another file in a description does *not* grant access to it. To add a second file, give it its own line. (`NEW FILE` and similar markers are skipped, so the path after them is used.)
- [ ] `lib/AAPP/Paths.pm` -> `with_lock`; the holder's command in the lock file.
- [ ] `lib/AAPP/Constants.pm` -> `DEFAULT_LOCK_WAIT_SECONDS`.
- [ ] `lib/AAPP/Doc.pm` -> `save` of a plan document refuses outside an edit; `move` under the lock.
- [ ] `lib/AAPP/Doc/Plan.pm` -> `plan_edit`.
- [ ] `lib/AAPP/Plan.pm` -> Saves through `plan_edit`.
- [ ] `lib/AAPP/Issue.pm` -> Saves through `plan_edit`.
- [ ] `lib/AAPP/MiniPlan.pm` -> Saves through `plan_edit`.
- [ ] `lib/AAPP/Review.pm` -> Saves through `plan_edit`.
- [ ] `lib/AAPP/GroupDocs.pm` -> Saves through `plan_edit`.
- [ ] `lib/AAPP/Runner/Offline.pm` -> Saves through `plan_edit`.
- [ ] `lib/AAPP/Runner/Plan/Tdd.pm` -> Saves through `plan_edit`.
- [ ] `lib/AAPP/Runner/Plan/Amend.pm` -> Saves through `plan_edit`.
- [ ] `lib/AAPP/Hooks/PostRewrite.pm` -> Saves through `plan_edit`.
- [ ] `lib/docs/core/paths.md` -> `with_lock` contract lines.
- [ ] `lib/docs/core/doc_plan.md` -> `plan_edit` contract lines.
- [ ] `t/core/paths.t` -> Lock cases.
- [ ] `t/core/doc_plan.t` -> `plan_edit` cases.
- [ ] `docs/reference/03-configuration-matrix.md` -> `aapp.lockWait`.
- [ ] `ARCHITECTURE.md` -> The named locks and the write rule.
- [ ] `.agents/CODEMAP.md` -> `with_lock`, `plan_edit`.

### 🛑 Out of Bounds (Do Not Touch)
- [ ] `lib/AAPP/CommitEngine.pm` -> `plans_commit` keeps staging only its paths.

---

## ❓ 5. Open Questions (Optional / Gate)
*Use this section ONLY for genuine, unresolved decisions requiring human input. If the design is fully determined, write `*(None — design is fully specified)*`.*
*Do NOT populate with already-decided choices or answer questions yourself.*
*(None — design is fully specified)*

---

## 📦 6. Change Log & Refinement History
*Tracks how the plan evolved across sessions.*
* **2026-11-19:** Drafted from aborted P-178: the plans domain only; the ledger domains follow in P-166 (#251 with P-171).
<!-- An implementation review adds `## 🔍 7. Implementation Review` (findings, `aapp review flag`) and
     `## 🧩 8. Review Fixes` (the implementer's answers, `aapp review fix`) here, written on first use.
     Neither is written by hand; `aapp review check <id>` lists what is still open (exit 1), so a
     `pre-done` gate can refuse a plan with open findings or unticked fixes. -->

