# 🗺️ Plan P-153: Group Architecture Projection & Context Boundary
* **Created:** 2026-11-11 | **Last Refined:** 2026-11-11
* **Target Issue / Milestone:** none
* **Plan ID:** P-153
* **Changelog:** Added: aapp plan arch and delimiter for bounded group architecture context extraction
* **Commit Mode:** microcommits
* **Changelog Mode:** plan
<!-- The plan's single CHANGELOG.md entry: `<Added|Changed|Fixed>: <one line>`. `aapp draft` pre-fills it
     from the title; reword it and pick the section while refining. `aapp commit` writes it into
     CHANGELOG.md on the plan's first code commit; `aapp freeze` refuses a missing or malformed field. -->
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
With the completion of P-130, groups embed their `## 📋 Amendments Ledger` directly inside `P<group>-<slug>.md`, eliminating phantom worktrees and pseudo-plans. However, in large groups spanning many members (e.g. P-111 with 140+ amendment rows), the group blueprint accumulates extensive transaction history.

When autonomous or human-led coding agents activate or resume a member plan, instructions require them to read the group's architectural guidance: §1 Goal, §2 Shared Decisions, and `## Architecture & Codemap`. Because the group file contains both the durable architectural contract and the high-churn scope lease ledger, agents currently ingest the entire file, consuming valuable context tokens and risking attention distraction from closed/historical `R<n>` rows.

**Goal:** Establish an explicit context boundary and a CLI extraction helper so agents can reliably consume only the group's architectural specification without reading the amendments transaction log:
1. **Explicit Parsing Delimiter**: Establish a deterministic marker line (`<!-- AAPP-ARCH-SPEC:END -->`) in `templates/group-template.md` that cleanly demarcates the end of the durable architectural specification and the beginning of execution/ledger sections.
2. **CLI Extraction Command**: Provide `aapp plan arch <group-id>` (or `aapp plan status <group-id> arch`) to extract and print only the group's target specification (§1, §2, `Architecture & Codemap`, and active `Decisions`), suppressing all file lease request lines (`R<n>`).
3. **Agent Guideline Alignment**: Update `templates/AGENTS.md` and `.agents/skills/aapp-start/SKILL.md` to instruct member agents to read target architecture via `aapp plan arch <group-id>` or up to the delimiter line.

---

## 2. Technical Blueprint

### 2.1 The Delimiter Contract (`templates/group-template.md`)
In `templates/group-template.md`, the specification boundary is marked with an explicit HTML comment delimiter immediately after the `## Architecture & Codemap` section:

```markdown
## Architecture & Codemap
*Every changed section of `ARCHITECTURE.md` and `.agents/CODEMAP.md`...*

### ARCHITECTURE.md
No changes.

### .agents/CODEMAP.md
No changes.

<!-- AAPP-ARCH-SPEC:END -->

---

## 💥 4. Blast Radius & System Boundaries
...
## 📋 Amendments Ledger
...
```

- **Upstream of Delimiter**: Contains the immutable intent, shared constraints, order, and codemap fences that member plans must read and obey.
- **Downstream of Delimiter**: Contains execution boundaries (§4), open questions (§5), the dynamic lease ledger (`## 📋 Amendments Ledger`), and change log (§6).
- **Tool Reading Target**: When an agent reads the group plan directly via file tools (`read_file` or `cat`), the delimiter serves as the unambiguous stop line.

### 2.2 CLI Architecture Projection (`aapp plan arch <group-id>`)
Provide a first-class projection verb under `aapp plan` (registered in `AAPP::Runner::Plan` or routed via `AAPP::Runner::Plan::Status`):

```bash
aapp plan arch <group-id> [json]
# or:
aapp plan status <group-id> arch [json]
```

#### Behavior & Output:
1. **Validation**: Verifies that `<group-id>` resolves to a group plan in `.plans/current/` (refuses individual plans with an informative message).
2. **Text Projection (Default)**:
   - Prints the plan header (ID, title, feature branch).
   - Prints `## 1. Goal`.
   - Prints `## 2. Shared Decisions`.
   - Prints `## Architecture & Codemap` with all contained code fences intact.
   - Appends `## Approved Decisions` extracted from `### Decisions` (`- **D<k>** ...`), if any exist.
   - **Strictly suppresses**: `### Scope Requests` (`R<n>` transaction rows) and the change log.
3. **JSON Projection (`json` token)**:
   Emits structured JSON:
   ```json
   {
     "id": "P-111",
     "title": "Perl Port of the Kit",
     "feature_branch": "feature/perl-port-of-the-kit",
     "goal": "...",
     "shared_decisions": "...",
     "architecture": {
       "architecture_md": "...",
       "codemap_md": "..."
     },
     "decisions": [
       { "k": 1, "heading": "...", "reason": "..." }
     ]
   }
   ```

### 2.3 Guideline & Agent Protocol Sync
1. **`templates/AGENTS.md`**: Update Section "Plan groups":
   - Replace *"read its §1 Goal, §2 Shared Decisions and `## Architecture & Codemap`"* with:
     *"Use `aapp plan arch <group-id>` to inspect the target architecture, or read `.plans/current/P<group>-<slug>.md` strictly up to `<!-- AAPP-ARCH-SPEC:END -->`."*
2. **`.agents/skills/aapp-start/SKILL.md`**:
   - Instruct the agent to run `aapp plan arch <group-id>` immediately after starting a group member.

### 🔄 Migration & Compatibility Strategy
- **Compatibility Mode**: `Clean Break` (Default)
- **Fallback Inventory**: `None (Clean Break)`: If a legacy group plan lacks `<!-- AAPP-ARCH-SPEC:END -->`, the CLI parser falls back cleanly to slicing before `## 💥 4. Blast Radius` or `## 📋 Amendments Ledger`.

---

## 🔨 3. Implementation Steps & Execution Checklist

### Phase 1: Template Delimiter & Parser
- [ ] Task 1.1: Insert `<!-- AAPP-ARCH-SPEC:END -->` in `templates/group-template.md` immediately following `## Architecture & Codemap`.
- [ ] Task 1.2: Add parser routine in `lib/AAPP/Plan.pm` (`group_architecture_spec($file)`) that slices content up to `<!-- AAPP-ARCH-SPEC:END -->` (with fallback to `## 💥 4.` or `## 📋 Amendments Ledger`).

### Phase 2: CLI Projection Verb
- [ ] Task 2.1: Add `arch` word to `AAPP::Runner::Plan` (or `status <id> arch` in `AAPP::Runner::Plan::Status`) supporting text and JSON output.
- [ ] Task 2.2: Extract `### Decisions` (`D<k>` lines) from the group's `## 📋 Amendments Ledger` and present them as active design updates.

### Phase 3: Documentation & Contracts
- [ ] Task 3.1: Document the verb in `lib/docs/verbs/plan.md` (or `plan-status.md`) and `CHEATSHEET.md`.
- [ ] Task 3.2: Update `templates/AGENTS.md` and `.agents/skills/aapp-start/SKILL.md` with explicit bounded reading instructions.

### Phase 4: Automated Verification
- [ ] Task 4.1: Author unit test in `t/verb/plan_arch.t` verifying delimiter slicing, R-line suppression, D-line inclusion, and JSON output.
- [ ] Task 4.2: Verify `./aapp test strict quiet` passes.

---

## 💥 4. Blast Radius & System Boundaries

### 📂 Target Files (Modifications & Additions)
- [ ] `templates/group-template.md` -> Add `<!-- AAPP-ARCH-SPEC:END -->` delimiter.
- [ ] `templates/AGENTS.md` -> Update group reading instructions with delimiter and CLI projection.
- [ ] `.agents/skills/aapp-start/SKILL.md` -> Update member start workflow to recommend `aapp plan arch`.
- [ ] `lib/AAPP/Plan.pm` -> Add `group_architecture_spec` parser.
- [ ] `lib/AAPP/Runner/Plan.pm` -> Register `arch` plan word (or routing in Status.pm).
- [ ] `lib/AAPP/Runner/Plan/Status.pm` -> Implement architecture extraction formatting and JSON serialization.
- [ ] `lib/docs/verbs/plan.md` -> Document `aapp plan arch` CLI syntax and contracts.
- [ ] `CHEATSHEET.md` -> Add cheatsheet entry for `aapp plan arch <group-id>`.
- [ ] `t/verb/plan_arch.t` -> Automated unit tests for architecture extraction.

### 🛑 Out of Bounds (Do Not Touch)
- [ ] `lib/AAPP/Hooks/PreCommit.pm` -> Pre-commit hook remains untouched.
- [ ] `lib/AAPP/Hooks/WriteGuard.pm` -> Write guard remains untouched.
- [ ] `lib/AAPP/State.pm` -> State claims checking remains untouched.

---

## ❓ 5. Open Questions (Optional / Gate)
* [ ] **Question 1:** Should the CLI invocation be a direct word `aapp plan arch <group-id>` or a sub-action of status `aapp plan status <group-id> arch` (or both)? Leaning toward `aapp plan arch <group-id>` for conciseness.
* [ ] **Question 2:** Should `<!-- AAPP-ARCH-SPEC:END -->` sit immediately after `## Architecture & Codemap` (excluding §4 and §5), or right before `## 📋 Amendments Ledger` (including §4 Blast Radius and §5 Open Questions)? Leaning toward placing it right after `## Architecture & Codemap` since member plans have their own §4 and §5.

---

## 📦 6. Change Log & Refinement History
* **2026-11-12:** File renamed from P153-group-architecture-projection.md to P153-group-noun-and-architecture-spec.md.
* **2026-11-11:** Blueprint authored: established `<!-- AAPP-ARCH-SPEC:END -->` delimiter and `aapp plan arch` projection command for bounded context management.
