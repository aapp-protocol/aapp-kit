# 🗺️ Plan P-223: Rfc Governance Guidance
* **Created:** 2026-11-25 | **Last Refined:** 2026-11-25
* **Target Issue / Milestone:** #[Issue ID or Milestone] *(`aapp draft <slug> issue <num>` writes the issue ID here and links this plan in the issue's `Target Plan / Fix` cell — the issue stays open until the fix ships)*
* **Plan ID:** P-223
* **Changelog:** Changed: Rfc Governance Guidance
* **Commit Mode:** microcommits
* **Changelog Mode:** plan
* **Status:** ⚡ In Development
* **Base:** `69395957` (develop)
* **Worktree:** .workspace/P223 (plan/P223-rfc-governance-guidance)
* **Commits:** `33802b26`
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
`aapp review draft` renders `templates/documents/rfc-template.md` statically without considering `aapp.governance` (`hitl`, `lax`, `strict`, `autonomous`). Meanwhile, `hitl`-specific rules (settling in chat first, recording chat context for other agents, and when to stop re-reviewing) do not belong in the static `aapp-review` skill template, because `aapp-review` serves all governance modes and individual RFCs may carry RFC-specific rules in their header block. Also, `aapp.governance` is currently missing from `docs/reference/03-configuration-matrix.md`.

**Goal:** Keep general review rules in `templates/skills/aapp-review/SKILL.md` with a pointer to read the RFC's *How to take part* block for mode-specific and RFC-specific rules; render mode-specific guidance dynamically into `templates/documents/rfc-template.md` (`{{GOVERNANCE_GUIDANCE}}`) via `AAPP::Runner::Review::Draft` using `AAPP::Governance::governance_mode()`; and document `aapp.governance` in `docs/reference/03-configuration-matrix.md`.

---

## 2. Technical Blueprint

### 2.1 `templates/documents/rfc-template.md`
- Keep the shared static rules in `> **How to take part.**`:
  - Read the plan first (the plan is the source of truth; this file is the discussion).
  - Append a dated, signed block to §3; check every claim against the code before agreeing; never edit another block.
  - Only the user (or orchestrator) records decisions in §4; user/orchestrator directions and §4 decisions remain open to counter-argument in §3 (with reason and alternative) — never silently comply and never rewrite §4.
  - This file is local (`.plans/pickup/` is not in Git): every decision a plan relies on must be written into the plan itself.
- Add `{{GOVERNANCE_GUIDANCE}}` inside the header callout, filled by `AAPP::Runner::Review::Draft`.

### 2.2 `lib/AAPP/Runner/Review/Draft.pm`
- Call `AAPP::Governance::governance_mode()`, which returns `hitl`, `lax`, `strict`, or `autonomous` (falling back to `hitl` when unset or invalid, matching the rest of the kit).
- Render `GOVERNANCE_GUIDANCE` by mode:
  - **`hitl` / `lax`:** Settle in chat with the user first; never edit the plan until explicitly instructed to carry §4 decisions into it. Record any user direction, reasoning, or context from chat here so other agents in separate chats don't lack it. Once settled and carried into the plan, stop unless instructed.
  - **`strict`:** Same turn-yield, chat-context sharing, and explicit carry-over gate (user or authorized `aapp.governanceHandler` orchestrator).
  - **`autonomous`:** No chat yield; append §3 findings (and counter-arguments to §4 if needed); once §4 is settled by the orchestrator, carry decisions into the plan (§5) and stop without re-review loops.

### 2.3 `templates/skills/aapp-review/SKILL.md`
- Keep the general review rules in Step 2 (plan-as-source-of-truth, code-checked §3, §4 ownership and counter-arguments, explicit plan-edit gate).
- Add a concise hint in Step 2.1: after opening/creating the RFC, read its *How to take part* block for governance-mode and RFC-specific rules.

### 2.4 Dedicated governance reference & configuration docs
- **`NEW FILE` `docs/reference/20-lifecycle-governance.md`:** Dedicated user-facing reference covering `aapp.governance` (`hitl` default, `lax`, `strict`, `autonomous`), `aapp.governanceHandler`, `aapp.governanceTimeout`, the external handler JSON IPC contract (`lib/docs/core/governance.md`), and how RFCs (`aapp review draft`) adapt to the active mode.
- **`docs/reference/03-configuration-matrix.md`:** Document `aapp.governance`, `aapp.governanceHandler`, and `aapp.governanceTimeout` under `## Governance`, linking to `20-lifecycle-governance.md`.
- **`MANUAL.md`:** Add `20. Lifecycle Governance` to the Reference index.

### 🔄 Migration & Compatibility Strategy
- **Compatibility Mode**: `Clean Break`
- **Fallback Inventory**: `None (Clean Break)`

---

## 🔨 3. Implementation Steps & Execution Checklist

### 🧪 Required Tests (Failure & Boundary Assertions)
- [x] `t/verb/review.t::test_draft_governance_guidance` -> `aapp review draft` renders `hitl` chat-settle/context-sharing/stop guidance by default (and when `aapp.governance` is invalid), `autonomous` headless guidance under `aapp.governance = autonomous`, and `strict` guidance under `strict`

### Phase 1: Template, Draft Runner, and Skill
- [x] Task 1.1: Add `{{GOVERNANCE_GUIDANCE}}` and the plan-as-source-of-truth line to `templates/documents/rfc-template.md`.
- [x] Task 1.2: Read `AAPP::Governance::governance_mode()` in `lib/AAPP/Runner/Review/Draft.pm` and populate `GOVERNANCE_GUIDANCE` (falling back to `hitl` when unset or invalid).
- [x] Task 1.3: Add the RFC header-block hint to `templates/skills/aapp-review/SKILL.md`.

### Phase 2: Documentation & Tests
- [x] Task 2.1: Create `docs/reference/20-lifecycle-governance.md`, document `aapp.governance*` in `docs/reference/03-configuration-matrix.md`, index it in `MANUAL.md`, and update `lib/docs/verbs/review.md`.
- [x] Task 2.2: Add `test_draft_governance_guidance` in `t/verb/review.t`.
- [x] Task 2.3: Run `prove -l t/verb/review.t` and `./aapp test strict quiet`.
- [x] Task 2.4: Log every finding outside the Target Files as an issue (`aapp issue log`); none stays in chat only.

---

## 💥 4. Blast Radius & System Boundaries

### 📂 Target Files (Modifications & Additions)
- [ ] `templates/documents/rfc-template.md` -> Add plan-as-source-of-truth line and `{{GOVERNANCE_GUIDANCE}}` placeholder.
- [ ] `lib/AAPP/Runner/Review/Draft.pm` -> Resolve `AAPP::Governance::governance_mode()` and render `GOVERNANCE_GUIDANCE`.
- [ ] `templates/skills/aapp-review/SKILL.md` -> Add hint in Step 2 to read the RFC's *How to take part* block for mode/RFC-specific rules.
- [ ] `NEW FILE` -> `docs/reference/20-lifecycle-governance.md` -> Dedicated reference for lifecycle governance modes, handler IPC, and RFC guidance.
- [ ] `docs/reference/03-configuration-matrix.md` -> Document `aapp.governance`, `aapp.governanceHandler`, and `aapp.governanceTimeout`.
- [ ] `MANUAL.md` -> Index `20-lifecycle-governance.md` under Reference.
- [ ] `lib/docs/verbs/review.md` -> Document `aapp.governance` read and `test_draft_governance_guidance`.
- [ ] `t/verb/review.t` -> Add `test_draft_governance_guidance`.

### 🛑 Out of Bounds (Do Not Touch)
- [ ] `.agents/skills/aapp-review/SKILL.md` -> Protected by Guard Section 2; synced via `aapp init`/template sync, not edited directly.

---

## ❓ 5. Open Questions (Optional / Gate)
*(None — design is fully specified)*

---

## 📦 6. Change Log & Refinement History
* **2026-11-25:** Plan activated into ⚡ In Development via start.
* **2026-11-25:** Plan locked and frozen into 🔷 Frozen via freeze.
* **2026-11-25:** Plan initialized.
* **2026-11-25:** Refined §1–§4: dynamic `{{GOVERNANCE_GUIDANCE}}` in `rfc-template.md` via `Review::Draft`, general rules + RFC-header hint in `aapp-review/SKILL.md`, and `aapp.governance` in `03-configuration-matrix.md`.
* **2026-11-25:** Implemented §3 tasks; `./aapp test strict quiet` passed (79/79 files, 1151/1151 tests).

