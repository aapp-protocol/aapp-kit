# 🗺️ Plan P-179: Remove Integrate Target
* **Created:** 2026-11-19 | **Last Refined:** 2026-11-19
* **Target Issue / Milestone:** #245
* **Plan ID:** P-179
* **Changelog:** Changed: every plan and group lands in the parent its Base names; aapp.integrateTarget and the target word are gone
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
Every plan goes back to the branch it was cut from: a member to its group's feature branch, a group to its parent, a single plan to its parent. That branch is recorded at `start` in `* **Base:**`. `aapp.integrateTarget` (P-55) adds `dev` and a named branch as landing targets, and `done … target <branch>` overrides it per run. Neither has a use case: a member would bypass its group's feature branch, a plan would land on a branch it was never rebased onto, and a group would land outside its parent (#245; `AAPP::Plan::group_done_prepare` reads `AAPP::State::integrate_target` too). With the default `parent`, behaviour is already right.

**Goal:** the landing branch is always the parent from the plan's Base; the setting and the `target` word leave the kit. No plan lands anywhere else than today with the default.

---

## 2. Technical Blueprint
- **One accessor:** `AAPP::State::integrate_target($file)` becomes the parent from the plan's Base (`plan_base_branch`), undef when the Base names no branch; no mode is read. Its callers (`group_done_prepare`, `ig_preflight`, `sq_decide`) are unchanged in shape.
- **The `target` word goes:** `ig_tokens` no longer reads `target <branch>`; `ig_preflight` takes the accessor's branch only; the usage strings and refusals drop it; `$ig->{target}` goes, `$ig->{target_br}` stays as the resolved branch.
- **The setting goes:** `DEFAULT_INTEGRATE_TARGET` (`AAPP::Constants`), the seed in `AAPP::Runner::Init`, its entry in `docs/reference/03-configuration-matrix.md` and `CHEATSHEET.md`.
- **Refusal text:** *No integration target: the plan's Base names no branch* (without the key).
- **Nothing detects the old key** (clean break): a repository that still has `aapp.integrateTarget` set keeps a git config line the kit no longer reads.

### 🔄 Migration & Compatibility Strategy
- **Compatibility Mode**: `Clean Break`
- **Fallback Inventory**: `None (Clean Break)` — `aapp.integrateTarget` and `target <branch>` leave the kit; no reader, no migration message.

---

## 🔨 3. Implementation Steps & Execution Checklist

### Phase 1: Removal
- [ ] Task 1.1: `AAPP::State::integrate_target` returns the Base's branch only.
- [ ] Task 1.2: `AAPP::Plan`: `ig_tokens`, `ig_preflight`, usage and refusal strings without `target`.
- [ ] Task 1.3: `AAPP::Constants` and `AAPP::Runner::Init`: the default and the seed go.

### Phase 2: Verification & Documentation
- [ ] Task 2.1: Tests: a group lands in its Base's parent with any git config; a member lands on the feature branch; `done … target <b>` is an unknown token.
- [ ] Task 2.2: `lib/docs/verbs/plan.md` (`done` ingress and refusals), `docs/reference/03-configuration-matrix.md`, `CHEATSHEET.md`, `ARCHITECTURE.md` (*Plan Worktrees*).
- [ ] Task 2.3: `./aapp test strict quiet` passes.
- [ ] Task 2.4: Log every finding outside the Target Files as an issue (`aapp issue log`); none stays in chat only.

---

## 💥 4. Blast Radius & System Boundaries
*Defines exactly what files may be modified or created. Serves as a strict boundary wall for execution.*

### 📂 Target Files (Modifications & Additions)
> **Rule for Execution Agent:** You are strictly forbidden from modifying any files outside of this explicit list without prior human approval.
>
> **Authoring rule:** the **first** `backticked path` on a line is the target. Everything after it is prose — the pre-commit hook ignores it, so naming another file in a description does *not* grant access to it. To add a second file, give it its own line. (`NEW FILE` and similar markers are skipped, so the path after them is used.)
- [ ] `lib/AAPP/State.pm` -> `integrate_target` reads the Base only.
- [ ] `lib/AAPP/Plan.pm` -> No `target` word; refusal text.
- [ ] `lib/AAPP/Constants.pm` -> `DEFAULT_INTEGRATE_TARGET` goes.
- [ ] `lib/AAPP/Runner/Init.pm` -> The seed goes.
- [ ] `t/verb/plan/done.t` -> Landing cases; `target` unknown.
- [ ] `t/core/integrate.t` -> Group lands in its Base's parent.
- [ ] `lib/docs/verbs/plan.md` -> `done` without `target`.
- [ ] `docs/reference/03-configuration-matrix.md` -> The key's entry goes.
- [ ] `CHEATSHEET.md` -> `integrateTarget` leaves the Integration row.
- [ ] `ARCHITECTURE.md` -> *Plan Worktrees*: the parent from the Base.

### 🛑 Out of Bounds (Do Not Touch)
- [ ] `lib/AAPP/Runner/Plan/Start.pm` -> How `start` records the Base is unchanged.

---

## ❓ 5. Open Questions (Optional / Gate)
*Use this section ONLY for genuine, unresolved decisions requiring human input. If the design is fully determined, write `*(None — design is fully specified)*`.*
*Do NOT populate with already-decided choices or answer questions yourself.*
*(None — design is fully specified)*

---

## 📦 6. Change Log & Refinement History
*Tracks how the plan evolved across sessions.*
* **2026-11-19:** Drafted for #245: the landing branch is always the parent from the Base.
<!-- An implementation review adds `## 🔍 7. Implementation Review` (findings, `aapp review flag`) and
     `## 🧩 8. Review Fixes` (the implementer's answers, `aapp review fix`) here, written on first use.
     Neither is written by hand; `aapp review check <id>` lists what is still open (exit 1), so a
     `pre-done` gate can refuse a plan with open findings or unticked fixes. -->

