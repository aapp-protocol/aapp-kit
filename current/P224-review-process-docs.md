# 🗺️ Plan P-224: Review Process Docs
* **Created:** 2026-11-25 | **Last Refined:** 2026-11-25
* **Target Issue / Milestone:** #[Issue ID or Milestone] *(`aapp draft <slug> issue <num>` writes the issue ID here and links this plan in the issue's `Target Plan / Fix` cell — the issue stays open until the fix ships)*
* **Plan ID:** P-224
* **Changelog:** Changed: Review Process Docs
* **Commit Mode:** microcommits
* **Changelog Mode:** plan
* **Status:** ⚡ In Development
* **Base:** `9b97c91a` (develop)
* **Worktree:** .workspace/P224 (plan/P224-review-process-docs)
* **Commits:** `f41d87f9`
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
The kit has a full `aapp review` CLI (`draft`, `flag`, `fix`, `check`) and `/aapp-review` skill, but no dedicated user-facing reference page or cookbook recipe explaining how design reviews (RFCs) and implementation reviews work end-to-end.

**Goal:** Add `docs/reference/21-review-process.md` as the authoritative reference for both review phases, add `docs/recipes/workflows/plan-and-code-review.md` (indexed in `COOKBOOK.md`) capturing the practical multi-agent RFC and implementation-review patterns learned from earlier RFCs (`p39`, `p103`, `p180`), and link them from `MANUAL.md` and `docs/reference/02-cli-commands-and-verbs.md`. *(Start after `P-223` lands so `MANUAL.md` and `21-review-process.md` link cleanly to `20-lifecycle-governance.md`.)*

---

## 2. Technical Blueprint

### 2.1 Reference page (`docs/reference/21-review-process.md`, `NEW FILE`)
Follow the standard `docs/reference/` front-matter and `## 🧭 Continuous Navigation` contract (`t/core/doc_links.t`):
1. **Two Review Phases by Plan Status:**
   - **Design Review** (`🟣 Under Review` / `📝 Refining` or topic/pickup slug): `aapp review draft <id | slug>`.
   - **Implementation Review** (`⚡ In Development`): `aapp review flag`, `aapp review fix`, `aapp review check`.
   - Refused statuses (`🔷 Frozen`, `🟥 BLOCKED`, `✅ Done`).
2. **Design Review (RFCs):**
   - Storage under `.plans/pickup/scratch/review/` (local, ignored by Git, removed automatically on `done` or `abort` unless `keep-review`).
   - §1–§5 structure: Scope & Question, Current State (code-checked facts), Findings Log (signed, append-only blocks), User Decisions (§4, user/orchestrator only; counter-arguments go in §3), Carried Into Plans (§5).
   - Mode-aware guidance from `aapp.governance` (linking to `20-lifecycle-governance.md`).
3. **Implementation Review (`flag` → `fix` → `check`):**
   - `aapp review flag <id> "<what, where, why>" [file <path>]` appends `F<n>` to `## Implementation Review` (`§7`, or `## Implementation Review` beside a custom `## 7.`). Outside-target files are marked for amendment; reviewer never opens amendment requests.
   - `aapp review fix <id> F<n> "<task>"` / `fix done <id> F<n>` / `fix decline <id> F<n> "<reason>"` from the plan's owning checkout/worktree, with `§8 Review Fixes`.
   - `aapp review check <id>` exit codes (`0` when no §7 or all resolved/ticked, `1` otherwise) and wiring into `pre-done` gates.
4. **Events & Telemetry:** `review.draft`, `review.flag`, `review.fix` (`aapp.logFile`).

### 2.2 Cookbook recipe (`docs/recipes/workflows/plan-and-code-review.md`, `NEW FILE`)
Follow the `docs/recipes/workflows/` front-matter and `## 🧭 Continuous Navigation` format:
- **Design review across multiple agents/chats:** one shared local RFC (`aapp review draft`), signed append-only §3 blocks, verifying every claim against the code ("agreement is not evidence", `p180` inventory), recording user chat context in the RFC (`p103`), challenging directions/§4 decisions in §3 before settling, and carrying settled §4 decisions into the plan before `aapp freeze`.
- **Implementation review handoff:** reviewer flags (`aapp review flag`), implementer fixes in its own worktree (`aapp review fix`) and handles any outside-target amendments, and `aapp review check` gates `aapp done`.

### 2.3 Indexes & cross-links
- **`MANUAL.md`:** Add `21. Review Process` under `### 📚 Reference Manuals`.
- **`COOKBOOK.md`:** Add `Plan and Code Review` under `### 🟣 Track 3: Advanced Lifecycle Workflows`.
- **`docs/reference/02-cli-commands-and-verbs.md`:** Add a reference link under `### aapp review` to `21-review-process.md`.

### 🔄 Migration & Compatibility Strategy
- **Compatibility Mode**: `Clean Break`
- **Fallback Inventory**: `None (Clean Break)`

---

## 🔨 3. Implementation Steps & Execution Checklist

### 🧪 Required Tests (Failure & Boundary Assertions)
- [x] `t/core/doc_links.t` -> `21-review-process.md` and `plan-and-code-review.md` carry valid front matter, `## 🧭 Continuous Navigation`, zero `file:///` or home paths, and all relative links resolve

### Phase 1: Author Reference and Cookbook
- [x] Task 1.1: Create `docs/reference/21-review-process.md` covering Design Review (RFCs) and Implementation Review (`flag`, `fix`, `check`, events).
- [x] Task 1.2: Create `docs/recipes/workflows/plan-and-code-review.md` covering multi-agent RFC review and implementation-review handoff.

### Phase 2: Index & Verify
- [x] Task 2.1: Link `21-review-process.md` in `MANUAL.md` and `docs/reference/02-cli-commands-and-verbs.md`, and link `plan-and-code-review.md` in `COOKBOOK.md`.
- [x] Task 2.2: Run `./aapp test file doc_links` and `./aapp test strict quiet`.
- [x] Task 2.3: Log every finding outside the Target Files as an issue (`aapp issue log`); none stays in chat only.

---

## 💥 4. Blast Radius & System Boundaries

### 📂 Target Files (Modifications & Additions)
- [ ] `NEW FILE` -> `docs/reference/21-review-process.md` -> Dedicated reference for design review (RFCs) and implementation review (`flag`, `fix`, `check`).
- [ ] `NEW FILE` -> `docs/recipes/workflows/plan-and-code-review.md` -> Cookbook recipe for multi-agent RFC review and implementation-review handoff.
- [ ] `MANUAL.md` -> Index `21-review-process.md` under Reference.
- [ ] `COOKBOOK.md` -> Index `plan-and-code-review.md` under Track 3.
- [ ] `docs/reference/02-cli-commands-and-verbs.md` -> Link `### aapp review` to `21-review-process.md`.

### 🛑 Out of Bounds (Do Not Touch)
- [ ] `lib/AAPP/Review.pm` -> Review CLI behavior is unchanged.
- [ ] `templates/documents/rfc-template.md` -> Owned by `P-223`.

---

## ❓ 5. Open Questions (Optional / Gate)
*(None — design is fully specified)*

---

## 📦 6. Change Log & Refinement History
* **2026-11-25:** Plan activated into ⚡ In Development via start.
* **2026-11-25:** Plan locked and frozen into 🔷 Frozen via freeze.
* **2026-11-25:** Plan initialized.
* **2026-11-25:** Refined §1–§4: added `docs/reference/21-review-process.md`, `docs/recipes/workflows/plan-and-code-review.md`, and index links in `MANUAL.md`, `COOKBOOK.md`, and `02-cli-commands-and-verbs.md`.
* **2026-11-25:** Implemented §3 tasks; `./aapp test strict quiet` passed (79/79 files, 1151/1151 tests).

