---
name: aapp-plan
description: Canonical blueprint planning and lane routing. Scaffolds durable blueprints in .plans/current/ instead of ephemeral IDE scratchpads.
disable-model-invocation: false
argument-hint: "[idea, feature, or plan-id]"
---

# AAPP Plan (Canonical Blueprint Planning & Lane Router)

Author durable, version-controlled architecture blueprints in `.plans/current/` under Git-level Blast Radius protection.

> ### 📋 Canonical Planning Invariant
> - **Universal Blueprint Standard**: When asked to plan, architect, or scaffold an implementation (via `/plan`, `/aapp-plan`, or in natural language), the agent **MUST NEVER** generate internal IDE scratchpads (such as `implementation_plan.md` in IDE cache directories).
> - **Single Source of Truth**: All implementation plans **MUST** be authored as canonical blueprints in `.plans/current/P<num>-<slug>.md` using the kit's `templates/documents/plan-template.md`, scaffolded and committed by `aapp plan draft`.
> - **Visible Artifact Standard**: Canonical planning always leaves a committed or staged file in `.plans/current/` that is visible in `aapp status`.

---

## Execution Workflow

### Scenario 0: Bare Invocation (`/aapp-plan` without arguments)
If invoked without arguments:
1. Read the plan board (`aapp status plans`) for incubator blueprints in review (max 10 candidates with overflow summary).
2. Prompt the user: *"What feature, capability, or architectural refactor would you like to plan? (Or specify an existing plan like P-XX to inspect)"*
3. Never dead-end or emit empty output.

### Scenario A: Inspecting an Existing Plan (`/aapp-plan P-<num>`)
If the argument matches an existing Plan ID or blueprint slug:
1. Inspect the blueprint in `.plans/current/`.
2. Report status, declared Target Files, and unresolved Open Questions.
3. Advise on next lifecycle action:
   - If `🟣 Under Review` or `📝 Refining`: resolve any open questions, then run `/aapp-freeze <id>`.
   - If `🔷 Frozen`: run `/aapp-start <id>`.
   - If `⚡ In Development`: report active progress and target boundaries.
   - If `🏁 Implemented`: ready for `/aapp-done <id>` (after user confirmation).

### Scenario B: Planning a New Feature or Change (`/aapp-plan <idea>`)
If the argument is an idea, feature description, or instruction:

1. **Step 1: Check Lane Routing (Never Merge Lanes)**:
   - *Defect / Bug in Existing Code*: Log it first with `aapp issue log <sev> <type> [ file <path> [ file <path> ]... ] [ note "<text>" ] "<symptom>"`: it takes the id, writes the row in `ISSUES.md`, and commits (never write a row or pick an ID yourself; a person queues it for work with `aapp issue queue`). Only promote to a blueprint (`aapp draft <slug> issue <num>`) if the fix requires architectural changes or multiple modules; a direct fix is closed with `aapp issue close <num>`.
   - *New Capability / Refactor*: Proceed to the Plan lane.

2. **Step 2: Check Existing Blueprints (Amend vs. New)**:
   - Scan `.plans/current/*.md`. If an unstarted blueprint already covers this capability, amend it, log the change in Section 6, and commit with `aapp plan commit <plan-id> "<what changed>"`.
   - Never fold new work into a plan already `⚡ In Development` or `🏁 Implemented`; draft a separate plan instead.

3. **Step 3: Scaffold Canonical Blueprint**:
   - Run `aapp draft <slug>` (or `aapp draft <slug> issue <num>` when promoting an issue): it claims the next Plan ID, scaffolds `.plans/current/P<num>-<slug>.md` from the template, registers it in the Incubator and commits it. Never allocate IDs or copy the template by hand.
   - Complete Technical Blueprint (§2), Implementation Tasks (§3), proposed Blast Radius (§4), and Open Questions (§5).
   - Reword the header's `* **Changelog:**` line into the plan's single release note (`Added:`, `Changed:` or `Fixed:` + one line); `aapp commit` writes it into `CHANGELOG.md`.
   - Commit the authored content with `aapp plan commit P-<num> "author context and blueprint"`.

4. **Step 4: Report to User & Yield**:
   - Confirm blueprint creation path in `.plans/current/`.
   - Highlight key Open Questions for the user to review.

> ### 🛑 Post-Draft Turn Yield Invariant (HITL Governance)
> Immediately after authoring and refining the initial blueprint:
> - **STOP calling tools and YIELD control to the user.**
> - Present the draft blueprint path, declared Target Files, and unresolved Open Questions.
> - **Strictly forbidden**: Unilaterally invoking `aapp freeze`, `aapp start`, or proceeding into execution in the same turn without explicit user instructions.

---
*Canonical Specification: Refer to `.agents/AGENTS.md` for full protocol governance.*
