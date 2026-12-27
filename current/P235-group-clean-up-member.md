# 🗺️ Plan P-235: Group Clean Up Member
* **Created:** 2026-12-24
* **Last Refined:** 2026-12-24
* **Target Issue:** none
* **Plan ID:** P-235
* **Changelog:** Changed: a group's last member carries its clean-up, the leftovers members could not finish; a large group ends with a clean-up member (best practice, no gate)
* **Commit Mode:** microcommits
* **Changelog Mode:** plan
* **Status:** ⚡ In Development
* **Base:** `8872906d` (develop)
* **Worktree:** .workspace/P235 (plan/P235-group-clean-up-member)
* **Commits:** `5b16d547`, `ebf7468c`, `e86cf8ea`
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
A group member sometimes cannot finish what the group set out to do: the rest of the work lies in a file outside its bounds. In `P-166`, `P-171` had to keep a one-line forwarder in `AAPP::State` (its DEV-1) because `AAPP::Ledger::IssueQueue` was Out of Bounds. Nothing in the protocol says where such a leftover goes, so it would have outlived the group.

The protocol gains a best practice, written where planners and agents read it:
- **The group's last member carries a clean-up task**: the leftovers its members logged (deviations, forwarders, dead code), with room for them in its Target Files.
- **A large group ends with a dedicated clean-up member** instead.
- **A member's leftover** is logged as a deviation that names it, and becomes a task of the clean-up member; it is never left as an issue for the group's own work.
- **Work that can run only after the group lands** (a one-off rewrite of the project's own files once the new code is live) goes to a plan outside the group, run right after the group's `done`; never to a member's task left unticked.

Advice only: no verb, gate or health check enforces it.

---

## 2. Technical Blueprint

### 2.1 Group template (`templates/documents/group-template.md`)
The guidance line under `## 3. Members & Order` gains one sentence: *The last member carries the group's clean-up: the leftovers its members could not finish (each logged as a deviation); a large group ends with a dedicated clean-up member. Work that can run only after the group lands goes to a plan outside the group, run right after its `done`.*

### 2.2 Plan template (`templates/documents/plan-template.md`)
§3 gains an optional italic hint after its phases: *A group's last member adds `### Clean-up`: one task per leftover a member logged, naming its deviation (`P-<n>` DEV-<k>).*

### 2.3 Agent rules (`templates/seeds/AGENTS.md`)
The *A deviation* sub-bullet of **Plan groups** gains one sentence: *A leftover your member cannot finish (a file outside its bounds) is logged as a deviation naming it; it becomes a task of the group's clean-up member (its last), never an issue. Work that can run only after the group lands goes to a plan outside the group; a task is never left unticked for it.* The kit's own `.agents/AGENTS.md` follows by the usual sync.

### 2.4 Reference (`docs/reference/16-group-amendments.md`)
`## 4. A deviation` gains a short paragraph: the leftover rule, the clean-up member, and the plan outside the group for work after its landing, as best practice.

### 🔄 Migration & Compatibility Strategy
- **Compatibility Mode**: `Clean Break` (Default)
- **Fallback Inventory**: `None (Clean Break)`

---

## 🔨 3. Implementation Steps & Execution Checklist
*Phased progression checklist. Mark tasks completed (`[x]`) as you progress so any interrupted or resumed session knows exactly where to pick up.*

### Phase 1: Text
- [ ] Task 1.1: The group template's clean-up sentence (§2.1).
- [ ] Task 1.2: The plan template's `### Clean-up` hint (§2.2).
- [ ] Task 1.3: The agent rules' leftover sentence (§2.3).
- [ ] Task 1.4: The reference paragraph (§2.4).

### Phase 2: Verification
- [ ] Task 2.1: Run the template and document tests (`template_sync.t`, `install.t`, `doc_group.t`), then the full suite.
- [ ] Task 2.2: Verify `CHANGELOG.md` updates.
- [ ] Task 2.3: Log every finding outside the Target Files as an issue (`aapp issue log`); none stays in chat only.

---

## 💥 4. Blast Radius & System Boundaries
*Defines exactly what files may be modified or created. Serves as a strict boundary wall for execution.*

### 📂 Target Files (Modifications & Additions)
> **Rule for Execution Agent:** You are strictly forbidden from modifying any files outside of this explicit list without prior human approval.
>
> **Authoring rule:** the **first** `backticked path` on a line is the target. Everything after it is prose — the pre-commit hook ignores it, so naming another file in a description does *not* grant access to it. To add a second file, give it its own line. (`NEW FILE` and similar markers are skipped, so the path after them is used.)
- [ ] `templates/documents/group-template.md` -> The clean-up sentence under Members & Order (§2.1).
- [ ] `templates/documents/plan-template.md` -> The optional `### Clean-up` hint in §3 (§2.2).
- [ ] `templates/seeds/AGENTS.md` -> The leftover sentence under Plan groups (§2.3).
- [ ] `docs/reference/16-group-amendments.md` -> The leftover paragraph in A deviation (§2.4).

### 🛑 Out of Bounds (Do Not Touch)
- [ ] `lib/AAPP/` -> No verb, gate or health check: advice only.

### Amendments
- **DEV-1** 2026-12-27 · templates/seeds/AGENTS.md landed in e86cf8ea with the 16 paragraph, not in its own commit: its commit failed on a 73-character subject and stayed staged

---

## ❓ 5. Open Questions (Optional / Gate)
*(None — design is fully specified)*

---

## 📦 6. Change Log & Refinement History
* **2026-12-27:** Plan frozen and activated into ⚡ In Development via freeze-start.
*Tracks how the plan evolved across sessions.*
* **2026-12-25:** Work that runs only after the group lands goes to a plan outside it (`P-171` 3.2 → aapp-adm `P-4`, DEV-4).
* **2026-12-24:** Drafted after `P-166`: `P-171`'s DEV-1 had no member to go to; `P-172` became the group's last member and took it.
