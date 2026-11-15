# 🗺️ Plan P-161: Agent Rules And Principles
* **Created:** 2026-11-15 | **Last Refined:** 2026-11-15
* **Target Issue / Milestone:** Group `P-111` (Perl port of the kit)
* **Plan ID:** P-161
* **Changelog:** Changed: document agent review, RFC, amendment, and kit design rules in `templates/AGENTS.md` and `.agents/PROJECT.MD`
* **Commit Mode:** microcommits
* **Changelog Mode:** plan
<!-- The plan's single CHANGELOG.md entry: `<Added|Changed|Fixed>: <one line>`. `aapp draft` pre-fills it
     from the title; reword it and pick the section while refining. `aapp commit` writes it into
     CHANGELOG.md on the plan's first code commit; `aapp freeze` refuses a missing or malformed field. -->
* **Status:** ⚡ In Development
* **Base:** `9d8f279c` (feature/perl-port-of-the-kit)
* **Worktree:** .workspace/P161 (plan/P161-agent-rules-and-principles)
* **Group:** P-111
* **Commits:** `52e7ea19` (plan/P161-agent-rules-and-principles), `d78b71b8` (plan/P161-agent-rules-and-principles), `daa56dd7` (plan/P161-agent-rules-and-principles), `c724d959` (plan/P161-agent-rules-and-principles)
<!-- AAPP-PROTOCOL:START v0.9.0 -->
<!-- DO NOT EDIT THIS BLOCK DIRECTLY - IT IS MANAGED BY AAPP INIT. PLACE CUSTOMIZATIONS OUTSIDE. -->
<!-- Status must be exactly ONE of: 🟣 Under Review | 📝 Refining | 🔷 Frozen | ⚡ In Development | 🟥 BLOCKED | ✅ Done
     The pre-commit hook and write-guard read this line. A 🔷 Frozen plan is an approved backlog
     specification. A ⚡ In Development plan enforces the locked blast radius during implementation.
     A plan whose Status says BLOCKED grants no commit rights at all. A ✅ Done plan is archived in
     .plans/done/ and records terminal completion in the archive ledger. -->
<!-- * **Blocked On:** #<num>        <- written by verbs: 'aapp issue hotfix' or 'aapp refine <id> blocked <num>' adds it; 'aapp issue close' removes it -->
<!-- * **Emergency Hotfixes:** #<num> <- append-only, written by 'aapp issue hotfix'; more than aapp.maxEmergencyHotfixes blocks the plan for good -->
<!-- * **Also Closes:** #<n>, #<m>  <- written by 'aapp refine <id> closes <num> [remove]': further issues this plan sorts; 'aapp done' closes them with the plan's commit -->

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
- **Today:** several operational rules for reviews, RFCs, amendments, kit design principles, and sandbox testing live only in an individual agent's private memory rather than in the repository's shared rule files.
- **Goal:** codify those conventions in `templates/AGENTS.md` (universal protocol rules synced to adopters) and `.agents/PROJECT.MD` (this kit's own engineering and testing rules) so every agent works from the same written rules.

---

## 2. Technical Blueprint

### 2.1 `templates/AGENTS.md` (Universal Protocol Rules)
Add concise, non-duplicative rules inside the `AAPP-PROTOCOL` block covering:
- **Plan & Amendment Hygiene:**
  - Re-read a plan's `Status` in the same turn before editing it; never fold new work into a plan already `⚡ In Development` (write a separate plan; planning other plans may continue meanwhile).
  - Never tick a task that was not completed; declare `ARCHITECTURE.md` (and `CHEATSHEET.md` when CLI verbs change) in Target Files at drafting time for standalone plans.
  - Approved amendments: one commit per request.
  - Records hold current facts only (no history, a short hint naming the plan); changelog text has no section word and no own tag; issue observation cells never change (lifecycle cells may; the fix cell holds only a link a verb wrote); fixes that rename something grep the whole repo first and verify in a separate step before committing.
- **Review & RFC Standards:**
  - **Review:** check fidelity to proven mechanisms, give options for the plan (not issues), keep the plan's defaults; avoid stale-fact or wording nitpicks.
  - **RFCs:** record decisions only in your own words; check every claim against the code; settle in chat before writing; substance only, no remarks about any agent's behaviour.

### 2.2 `.agents/PROJECT.MD` (Kit-Specific Rules)
- **New `Design principles` section:**
  - One command per user action.
  - New verbs only for a predictable outcome or a clear noun.
  - Most natural implementation over least effort.
  - Walk the user's real flow in a test.
- **§1 Project Summary (scope):**
  - Clarify: a kit for many projects; one shipped plugin; hard security is the deployment's job; post hooks may act; `PROJECT.MD` and `CODEMAP.md` are never synced; `aapp test` runs kit suites only; `ai note` is private, never pushed.
- **§2 Code Style & Conventions:**
  - Status is matched by name only, never by glyph (the rule only, not the reason behind it).
  - Versioning is the developer's decision; reviews never raise it.
  - Workflow: the user runs `aapp done`, group members included.
- **§5 Testing:**
  - Test copies are clones, never `rsync`/`cp`.
  - Watch a new test fail first.
  - Drop `REPO_ROOT` in the sandbox; set `aapp.issueFixWait` to `0`.

### 🔄 Migration & Compatibility Strategy
- **Compatibility Mode**: `Clean Break` (Default)
- **Fallback Inventory**: `None (Clean Break)`

---

## 🔨 3. Implementation Steps & Execution Checklist
*Phased progression checklist. Mark tasks completed (`[x]`) as you progress so any interrupted or resumed session knows exactly where to pick up.*

### Phase 1: Universal Rules (`templates/AGENTS.md`)
- [x] Task 1.1: Add plan/amendment hygiene, review, and RFC rules to `templates/AGENTS.md` without duplicating existing sections (§2.1).

### Phase 2: Kit Rules (`.agents/PROJECT.MD`)
- [x] Task 2.1: Add `Design principles` and update §1, §2, and §5 in `.agents/PROJECT.MD` (§2.2).

### Phase 3: Verification & Documentation
- [x] Task 3.1: Verify markdown formatting, portability (no absolute paths or `file://` URIs), and run `t/test-run core/template_sync` (or relevant doc/template checks).
- [x] Task 3.2: Verify `CHANGELOG.md` updates (note: `.agents/*` alone needs no changelog, `templates/AGENTS.md` does).
- [x] Task 3.3: Log every finding outside the Target Files as an issue (`aapp issue log`); none stays in chat only.

---

## 💥 4. Blast Radius & System Boundaries
*Defines exactly what files may be modified or created. Serves as a strict boundary wall for execution.*

### 📂 Target Files (Modifications & Additions)
> **Rule for Execution Agent:** You are strictly forbidden from modifying any files outside of this explicit list without prior human approval.
>
> **Authoring rule:** the **first** `backticked path` on a line is the target. Everything after it is prose — the pre-commit hook ignores it, so naming another file in a description does *not* grant access to it. To add a second file, give it its own line. (`NEW FILE` and similar markers are skipped, so the path after them is used.)
- [ ] `templates/AGENTS.md` -> Add plan/amendment hygiene, review, and RFC rules inside `AAPP-PROTOCOL`.
- [ ] `.agents/PROJECT.MD` -> Add `Design principles` and update §1, §2, and §5 with kit-specific and sandbox testing rules.

### 🛑 Out of Bounds (Do Not Touch)
- [ ] `lib/` -> No code changes in this plan.

---

## ❓ 5. Open Questions (Optional / Gate)
*Use this section ONLY for genuine, unresolved decisions requiring human input. If the design is fully determined, write `*(None — design is fully specified)*`.*
*Do NOT populate with already-decided choices or answer questions yourself.*
* [x] **Question 1 (`.agents/AGENTS.md` sync):** should `.agents/AGENTS.md` be updated via `aapp sync` after `P-161` lands, or left out of `P-161`? **Answer:** left out of `P-161`; updated manually via `aapp init` after `P-161` lands.
* [x] **Question 2 (`P-111` §2 notes):** should the three `P-111`-specific notes (`port fixes misbehaviour in the verbs it ports`, `port covers its own language`, `one findings list`) be requested on `P-111` via `aapp plan amend group P-111`, or are they already covered in `P-111` §2? **Answer:** leave `P-111` §2 as-is (`one findings list` is already live in `.plans/pickup/perl-port-findings.md`, and `P-111` is nearly complete without needing an extra group amendment).

---

## 📦 6. Change Log & Refinement History
* **2026-11-15:** Plan frozen and activated into ⚡ In Development via freeze-start.
*Tracks how the plan evolved across sessions.*
* **2026-11-15:** Drafted in group `P-111` to codify shared agent rules in `templates/AGENTS.md` and `.agents/PROJECT.MD`.
<!-- An implementation review adds `## 🔍 7. Implementation Review` (findings, `aapp review flag`) and
     `## 🧩 8. Review Fixes` (the implementer's answers, `aapp review fix`) here, written on first use.
     Neither is written by hand; `aapp review check <id>` lists what is still open (exit 1), so a
     `pre-done` gate can refuse a plan with open findings or unticked fixes. -->

