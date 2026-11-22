# 🗺️ Plan P-152: Execution Invariants Template Lifecycle
* **Created:** 2026-11-06 | **Last Refined:** 2026-11-22
* **Target Issue / Milestone:** none
* **Plan ID:** P-152
* **Changelog:** Added: execution invariants read from the kit's templates/checklists at start, filled into the plan, emptied at done; a scratchpad per plan
* **Commit Mode:** microcommits
* **Changelog Mode:** plan
* **Status:** ✅ Done
* **Base:** `9b7eab13` (feature/agent-lifecycle-checklists)
* **Worktree:** .workspace/P152 (plan/P152-execution-invariants-template-lifecycle)
* **Group:** P-173
* **Commits:** `82ec6c37`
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

### 📜 Background & Problem Statement
Currently, `templates/plan-template.md` contains an embedded 25-line block:
`> ### ⚡ Critical Execution Invariants (Read Before Writing Code)`
wrapped in `<!-- AAPP-PROTOCOL:START --> ... <!-- AAPP-PROTOCOL:END -->`.

This creates three architectural drawbacks:
1. **Refinement Phase Token & Attention Waste**: While a plan is drafted and refined (`🟣 Under Review` / `📝 Refining`), human reviewers and agents discuss requirements, architecture, and open questions. Having 25 lines of execution instructions (*"If write-guard refuses an edit..."*, *"Changelog requirement..."*) is irrelevant noise that consumes context tokens on every turn.
2. **Archived ADR Bloat**: Once a plan is completed and archived to `.plans/done/`, it becomes an immutable Architectural Decision Record (ADR). Retaining ephemeral execution reminders inside permanent ADRs serves no historical purpose and clutters the archive.
3. **Lack of Per-Project Customization**: Different projects require project-specific execution rules (e.g. mandatory test runners, Bazel build verification, specific linter checks, or custom safety policies). Embedding a static block in `plan-template.md` makes it impossible for adopters to customize execution rules without creating template drift against upstream AAPP updates.

### 🎯 Architectural Goal
This plan modernizes the execution invariants lifecycle into a **Just-In-Time (JIT) Template System**:
1. **Clean Plan Template**: `templates/documents/plan-template.md` (P-182's template home) keeps the versioned `<!-- AAPP-PROTOCOL:START v<version> -->` / `<!-- AAPP-PROTOCOL:END -->` markers with nothing between them, so the kit's release version bump of the markers stays as it is.
2. **The Invariants Template in the Kit**: Execution invariants move to `templates/checklists/execution-invariants.md`, read in place through `AAPP::Paths::template_path` (P-182); never copied into a project.
3. **Project Rules in `.agents/PROJECT.MD`**: a project's own execution rules (a mandatory test runner, a build check, a linter) live in its `PROJECT.MD`; the invariants' last item points the agent there. No copy, so no drift: a kit upgrade changes the standard invariants for every project at once, and the project's rules stay its own.
4. **Just-In-Time (JIT) Injection at `start`**: When `aapp plan start <id>` moves a plan into `⚡ In Development`, it reads `checklists/execution-invariants.md` through the resolver and fills it in between the plan's protocol markers.
5. **Clean Archival at `done`**: When `aapp plan done <id>` archives the plan, it empties the protocol block (markers kept), leaving the final ADR in `.plans/done/` focused purely on design and history.

---

## 2. Technical Blueprint

### 2.1 Template Separation
1. **`templates/documents/plan-template.md`**:
   - The prose between `<!-- AAPP-PROTOCOL:START v<version> -->` and `<!-- AAPP-PROTOCOL:END -->` is removed; both markers stay, the version on the start marker included.
   - The trailing comment at the end of `## 📦 6.` (`<!-- An implementation review adds … -->`) is removed: the review verbs write §7/§8 on first use, and their contracts say so.
   - **No HTML comments but the version comments** (the kit's machinery, which a Markdown renderer shows as nothing): the plan template's two protocol markers, the invariants' version line `start` writes (§2.3), and the group template's version line (item 2). Every other comment goes: the `DO NOT EDIT THIS BLOCK` line and the `Status must be exactly ONE of …` note are dropped (the kit enforces both); the Migration section's `If Backwards Compatible, list every …` note becomes a visible italic line, as the template's other guidance lines are.
   - Newly scaffolded blueprints (`aapp draft <slug>`) start lean: Header metadata, an empty protocol block, Goal, Technical Blueprint, Tasks Checklist, Target Files, and Open Questions.
2. **`templates/documents/group-template.md`**: its HTML comment (`A group plan writes no code. …`) becomes a visible italic paragraph. In its place, directly under the header fields (where a plan keeps its markers; the plan reader takes the title from the first line and the fields after it), one permanent version line: `<!-- AAPP-PROTOCOL v<version> -->`. A group plan takes no invariants and no marker pair; the line records the protocol it was drafted under.
   - **The release hook** (`scripts/kit-on-release.sh`) bumps that line as it bumps the start markers: its pattern also matches `<!-- AAPP-PROTOCOL v<version> -->`, and the files it visits are those holding either form.
3. **`templates/checklists/execution-invariants.md`**:
   - Houses the canonical execution invariants prose between the same protocol markers as the plan template (`<!-- AAPP-PROTOCOL:START v<version> -->` … `<!-- AAPP-PROTOCOL:END -->`), so the release hook versions it as it versions the plan template; no other HTML comment: plain Markdown that any parser renders in full.
   - Contains standard execution directives: Blast Radius Lock, Changelog Requirement, Attribution Trailer, Plan-Bound Commits, Mid-Execution Bugs, User Documentation Sync, Architecture Sync, Fail-Closed Invariant, and Execution Scratchpad:
     ```markdown
     > 9. **Execution Scratchpad (Optional Helper)**: Use `.plans/scratch/<plan-id>.md` as a shared working board when a task benefits from it—jotting notes, edge cases, or breaking a large §3 task into micro-tasks to resume across sessions or delegate to subagents (tick the §3 task only once its micro-tasks are verified). Check it when resuming if non-empty. Out-of-scope findings still follow Invariant 5 at once, and anything that must last goes into the plan or a commit before done/abort removes the file.
     ```

### 2.2 The Template's Home and the Project's Rules
1. **Home**: `templates/checklists/execution-invariants.md` in the kit (P-182), read through `AAPP::Paths::template_path('checklists/execution-invariants.md')`. `aapp init` does not copy it; nothing writes `.new` for it; `Adoption.pm` has nothing to track for it.
2. **The project's own rules**: the invariants end with one item pointing to `.agents/PROJECT.MD`:
   ```markdown
   > 10. **Project Rules**: Apply every rule in `.agents/PROJECT.MD` while implementing: its conventions, checks and documentation targets bind this plan as much as the invariants above.
   ```
   A project customizes what agents follow by writing rules there, never by editing a template.

### 2.3 Just-In-Time (JIT) Injection in `aapp plan start`
When executing `aapp plan start <id>` (`lib/AAPP/Runner/Plan/Start.pm`):
1. The runner reads the invariants template:
   - `AAPP::Paths::template_path('checklists/execution-invariants.md')`, the one resolver (P-182); no other location, no fallback.
2. If found, reads the template content and fills it in between the plan's protocol markers, replacing whatever is there (a plan drafted before this plan carries a full block: it is replaced, never doubled). The fill goes through the protocol entry of P-163's `AAPP::Doc::Plan` head block (its lines between the markers replaced, the markers kept); no marker regex of its own.
3. **Never doubled.** The fill and the emptying are two methods of `AAPP::Doc::Plan` (`protocol_fill($text)`, `protocol_empty()`), the only code that writes between the markers:
   - The plan must hold **exactly one** start marker and **one** end marker, the start before the end, in the head block's protocol entry. A missing, duplicated or out-of-order marker refuses before any change, naming which (a hand edit, a copy-paste or a merge can leave two blocks; filling one of them would leave the old invariants beside the new).
   - Everything between the plan's two markers is replaced by the lines between the **template's** two markers, exactly: the template's markers are never injected, and the plan's own markers stay as they are, so a plan never holds a second marker pair from the fill. The template is checked the same way (exactly one marker pair) before its lines are taken. The first injected line is the invariants' version, one comment line written by the fill from the template's own start marker (the one the release hook bumps), for example `<!-- AAPP-INVARIANTS v1.0.0 -->`: the plan's markers keep the plan template's version as drafted, and the invariants say which version they are. No version is maintained by hand. Filling an already filled block gives a byte-identical plan (a restart after `abort` and `restore`, or a retried `start`).
   - The same check runs before `done` empties the block: a plan with a broken block, its markers missing included, is refused before archiving, naming the marker to fix.
   - **Group plans and mini plans** take no fill, no emptying and no marker check: a group's `start` runs `group_start` and its `done` archives it with its version line as drafted.
4. The plan file is committed with the filled invariants as it enters `⚡ In Development` in `.workspace/<id>`.
5. Execution agents opening the plan in `.workspace/<id>` immediately see their required project rules.

### 2.4 Upgrades
- The invariants template is the kit's: `aapp install` replaces the installed `templates/` on every upgrade (P-182), so a project never merges anything. A project's own rules stay in `.agents/PROJECT.MD`.
- A plan in development keeps the invariants its `start` filled in, with their version line, until `done` empties them; no upgrade step touches a plan's protocol block. The next `start` fills the new version.

### 2.5 Archival in `aapp plan done`
When executing `aapp plan done <id>` (`lib/AAPP/Runner/Plan/Done.pm`):
1. Before committing the plan to `.plans/done/`, empties its protocol block through `protocol_empty()` (§2.3: one marker pair, else refused): the lines between the markers go, the markers stay.
2. Writes the cleaned plan to `.plans/done/P<id>-<slug>.md`.
3. The permanently committed ADR in `.plans/done/` is clean, concise, and contains zero execution noise.
4. Deletes the plan's scratchpad if present.

### 2.6 The Scratchpad
- Path: `.plans/scratch/<plan-id>.md`, from one accessor, `AAPP::Paths::scratch_path($plan_id)`; every caller (draft, plan commit, start, done, abort, the invariant text's examples) reuses it. Local and git-ignored (`scratch/` in `.plans/.gitignore`).
- **One file, two phases, divided by `start`** (group P-173):
  | Moment | The scratch file | Owner |
  | :--- | :--- | :--- |
  | `aapp draft` | created with the refine checklist | P-174 |
  | a refine round (`aapp plan commit` changing a design section before `start`) | rewritten fresh with the refine checklist | P-174 |
  | `aapp start` (and `freeze-start`) | rewritten from `templates/checklists/execution-scratch.md` (the skeleton below): from here it is the execution note board of invariant 9 | this plan |
  | `aapp plan done`, `aapp plan abort` | removed | this plan |
- This plan never writes the checklist and never touches the file between draft and `start`; P-174 does.
- **The execution skeleton** (`templates/checklists/execution-scratch.md`, read through `AAPP::Paths::template_path`): three sections, kept this small on purpose (guides, not forms), plain Markdown with no HTML comment:
  ```markdown
  ## Handoff State
  *Current task, last verification run, next step.*

  ## Micro-Tasks

  ## Findings & Edge Cases
  ```
- Mini plans (`fix-<n>.md`) take no protocol block and no scratchpad: mini by name and design. Group plans take no protocol block (their version line only, §2.1).

### 🔄 Migration & Compatibility Strategy
- **Compatibility Mode**: `Clean Break` (Default); no kit code detects or migrates old blocks.
- **Existing Plans**:
  - When this plan lands, every plan in `.plans/current/` not in `⚡ In Development` has its protocol block emptied, in one plan commit, so refining starts lean at once.
  - Plans in `⚡ In Development` keep their block until `aapp plan done` empties it.
  - Plans already in `.plans/done/` are historical immutable records and remain untouched.

---

## 🔨 3. Implementation Steps & Execution Checklist

### 🧪 Test inventory
From the scan of `t/` (§5 Question 4): every test reading the plan template, the protocol block, start's or done's plan text, the scratch file, or `.plans/.gitignore`. `start.t`, `freeze-start.t`, `done.t` and `abort.t` read the snapshots of actions (`t/actions/E2.pm` for start, `t/actions/E6.pm` for done and abort), so their new checks need facts recorded there; `start_case` (`E2.pm`) already records the plan's text after a start.

**New**
| Test | Asserts | Facts from |
| :--- | :--- | :--- |
| `t/core/template_sync.t::test_templates_have_no_comments` [new] | no template under `documents/` or `checklists/` holds an HTML comment but the protocol markers and the group template's version line | own fixture |
| `t/core/kit_release_hook.t::test_release_bumps_group_version_line` [new] | the release hook bumps `<!-- AAPP-PROTOCOL v<version> -->` in a template that holds no start marker | own mock kit |
| `t/core/integrate.t::test_group_done_keeps_version_line` [new] | a group's `done` passes without a marker pair and archives the group with its version line | the existing group done chain |
| `t/verb/plan/done.t::test_done_refuses_plan_without_markers` [new] | a plan without its marker pair is refused before archiving, naming the missing block; nothing changed | `E6.pm`: a new case |
| `t/core/doc_plan.t::test_protocol_fill_replaces_exactly` [new] | everything between the plan's markers becomes the lines between the template's markers; the template's markers are not injected, the plan's stay unchanged, one marker pair after the fill | own fixture |
| `t/core/doc_plan.t::test_protocol_fill_writes_version_line` [new] | the first injected line is the comment `<!-- AAPP-INVARIANTS v<version> -->` with the template marker's version; the plan's own marker version unchanged | own fixture |
| `t/core/doc_plan.t::test_protocol_fill_is_idempotent` [new] | a second fill gives a byte-identical plan | own fixture |
| `t/core/doc_plan.t::test_protocol_refuses_missing_duplicate_or_misordered_markers` [new] | each fault refuses, named, the plan unchanged | own fixture |
| `t/core/doc_plan.t::test_protocol_empty_keeps_markers` [new] | the emptying leaves the two markers with nothing between | own fixture |
| `t/verb/plan/done.t::test_done_refuses_broken_block` [new] | a plan with two blocks is refused before archiving, naming the marker | `E6.pm`: a new case |
| `t/core/paths.t::test_scratch_path` [new] | the accessor gives `.plans/scratch/<plan-id>.md` | own fixture |
| `t/core/install.t::test_init_plans_gitignore_lists_scratch` [new] | `aapp init` writes `scratch/` into `.plans/.gitignore`, and adds it on a rerun when missing | own fixture |
| `t/verb/plan/start.t::test_start_fills_invariants` [new] | the started plan holds the kit's invariants between its markers, markers and version kept, ending with the Project Rules item | `E2.pm`: the started case's plan text (exists) |
| `t/verb/plan/start.t::test_start_replaces_a_full_block` [new] | a plan drafted with a filled block gets it replaced, never doubled | `E2.pm`: a new case, a block written before the start |
| `t/verb/plan/start.t::test_start_refuses_plan_without_markers` [new] | a plan without the markers is refused, naming the missing block; nothing changed | `E2.pm`: a new case |
| `t/verb/plan/start.t::test_start_writes_execution_skeleton` [new] | after start the scratch file holds the execution skeleton (Handoff State, Micro-Tasks, Findings & Edge Cases), not the refine checklist | `E2.pm`: the scratch file's text after the start |
| `t/verb/plan/start.t::test_refused_start_keeps_scratch` [new] | a refused start leaves the scratch file as it was | `E2.pm`: the scratch file before and after a refused start |
| `t/verb/plan/freeze-start.t::test_freeze_start_fills_invariants` [new] | `freeze-start` fills the invariants and writes the skeleton as `start` does | `E2.pm` (A049): the plan's text (exists) and the scratch file's text |
| `t/verb/plan/done.t::test_done_empties_protocol_block` [new] | the archived plan's markers stay with nothing between them | `E6.pm` (A106): `done_text` (exists) |
| `t/verb/plan/done.t::test_done_removes_scratch` [new] | `done` removes the scratch file | `E6.pm`: whether the scratch file exists after `done` |
| `t/verb/plan/abort.t::test_abort_removes_scratch` [new] | `abort` removes the scratch file | `E6.pm` (A120): whether the scratch file exists after `abort` |

**Altered:** the hand-built plans that `start` or `done` meet gain the plan template's marker pair (a plan without one is refused, §2.3); no existing test asserts the block's content.
| Test | Change |
| :--- | :--- |
| `t/verb/issue.t::test_done_closes_target_issue`, `::test_done_refuses_dangling_target_issue`, `::test_done_of_promoted_plan_unblocks`, `::test_no_ledger_in_commits_or_push` | `seed_plan` writes the marker pair into the plans it builds (not into group plans) |
| `t/verb/commit.t::test_amend_commit_for_an_archived_plan` | `seed_plan` writes the marker pair into the plans it builds (not into group plans) |
| `t/core/pre-commit.t::test_active_plan_buffer` | its raw `p17.md` gains the marker pair before `start 17` |
| `t/core/kit_release_hook.t` (its mock kit) | a group template with the version line among its templates |

**Checked, unchanged**
| Test | Why it stays |
| :--- | :--- |
| `t/core/doc_plan.t` order checks (`test_order_check_rules`) | the markers stay; only what is between them changes |
| `t/core/install.t` protocol-block tests, `t/core/template_sync.t` block tests | they concern `AGENTS.md` and `pickup.md`'s blocks, not the plan's |
| `t/core/adoption.t` `.plans/.gitignore` tests | they check the `adoption.md` line, which stays |
| `E2.pm` refused-start facts (`same`) | a refused start restores the plan as before |
| `t/core/miniplan.t` | mini plans take no protocol block and no scratch file |
| `t/verb/issue.t::test_done_merges_group_parent_into_feature`, `::test_group_done_moves_issues_to_parent`, `t/verb/commit.t::test_amend_group_done_refuses_open_requests`, the group `start`/`done` actions of `t/actions/E0.pm`, `t/actions/E6.pm` and `t/core/integrate.t` | group plans take no marker check (§2.3) |
| `t/verb/plan/start.t`, `done.t`, `t/core/hooks.t`, `integrate.t`, `write-guard.t`, `worktree_hooks.t`, `event_telemetry.t` plans | drafted or seeded from the plan template, so they carry the marker pair |
| `t/core/adoption.t` `.plans/.gitignore` cases | they match the `adoption.md` line by pattern; the added `scratch/` line passes |

**How tests are written:** with the task they belong to (`**Tests:**` on the task); each test's contract line is written with it (the test engine runs nothing while a test lacks one). A phase is done when its tests and every earlier phase's tests pass.

### Phase 1: Templates & Wiring
- [x] Task 1.1: Author `templates/checklists/execution-invariants.md` between the protocol markers (invariant 9 as an optional helper, §2.1; ending with the Project Rules item, §2.2), empty the protocol block of `templates/documents/plan-template.md` (markers and version kept) and remove its trailing review comment (§2.1). No HTML comment in either template but the plan template's two protocol markers; the group template's comment becomes visible text and it gains its version line `<!-- AAPP-PROTOCOL v<version> -->` under its header fields. **Tests:** `t/core/template_sync.t::test_templates_have_no_comments` (every template under `templates/documents/` and `templates/checklists/` holds no `<!--` but the protocol markers and the group template's version line).
- [x] Task 1.5: `scripts/kit-on-release.sh` bumps the group template's version line (§2.1). **Tests:** `t/core/kit_release_hook.t::test_release_bumps_group_version_line`; its mock kit altered.
- [x] Task 1.2: `lib/AAPP/Runner/Init.pm` adds `scratch/` to `.plans/.gitignore`. **Tests:** `t/core/install.t::test_init_plans_gitignore_lists_scratch`.
- [x] Task 1.3: The scratchpad path accessor `AAPP::Paths::scratch_path($plan_id)` (§2.6). **Tests:** `t/core/paths.t::test_scratch_path`.
- [x] Task 1.4: `AAPP::Doc::Plan::protocol_fill` and `protocol_empty` (§2.3): exactly one marker pair in the plan and in the template, or a refusal naming the fault; only the template's inner lines are injected, headed by the comment version line `<!-- AAPP-INVARIANTS v<version> -->` from the template's start marker; the fill replaces exactly and is idempotent. **Tests:** `t/core/doc_plan.t::test_protocol_fill_writes_version_line`, `t/core/doc_plan.t::test_protocol_fill_replaces_exactly`, `t/core/doc_plan.t::test_protocol_fill_is_idempotent`, `t/core/doc_plan.t::test_protocol_refuses_missing_duplicate_or_misordered_markers`, `t/core/doc_plan.t::test_protocol_empty_keeps_markers`.

### Phase 2: Start, Done & Abort Lifecycle Wiring
- [x] Task 2.1: Author `templates/checklists/execution-scratch.md` (§2.6) and write it into the scratch file at `start`, replacing the refine checklist (it becomes the execution note board); fill the invariants between the protocol markers in `lib/AAPP/Runner/Plan/Start.pm`, reading `checklists/execution-invariants.md` through `AAPP::Paths::template_path`. **Tests:** `t/verb/plan/start.t::test_start_fills_invariants`, `::test_start_replaces_a_full_block`, `::test_start_refuses_plan_without_markers`, `::test_start_writes_execution_skeleton`, `::test_refused_start_keeps_scratch`; `t/verb/plan/freeze-start.t::test_freeze_start_fills_invariants`; their facts in `t/actions/E2.pm`; `t/core/pre-commit.t::test_active_plan_buffer` altered (its plan gains the marker pair).
- [x] Task 2.2: Empty the protocol block and remove the scratchpad in `lib/AAPP/Runner/Plan/Done.pm` prior to moving to `done/`; a plan without its marker pair is refused; group plans and mini plans skip the check (§2.3). **Tests:** `t/verb/plan/done.t::test_done_refuses_broken_block`, `t/verb/plan/done.t::test_done_refuses_plan_without_markers`, `t/verb/plan/done.t::test_done_empties_protocol_block`, `t/verb/plan/done.t::test_done_removes_scratch`; their facts in `t/actions/E6.pm`; `t/core/integrate.t::test_group_done_keeps_version_line`; the `seed_plan` helpers of `t/verb/issue.t` and `t/verb/commit.t` write the marker pair (the five altered tests of the inventory).
- [x] Task 2.3: Remove the scratchpad in `lib/AAPP/Runner/Plan/Abort.pm`. **Tests:** `t/verb/plan/abort.t::test_abort_removes_scratch`; the scratch fact in `t/actions/E6.pm`.

### Phase 3: Verification & Documentation
- [x] Task 3.1: Checklist: every test of the inventory exists, passes and has its contract line (`lib/docs/verbs/plan.md`, `lib/docs/core/doc_plan.md`, `lib/docs/core/paths.md`, `lib/docs/core/install.md`, `lib/docs/core/template_sync.md`, `lib/docs/core/kit_release_hook.md`, `lib/docs/core/integrate.md`).
- [x] Task 3.2: Update `MANUAL.md`: the execution invariants come from the kit at `start`; a project's own execution rules go in `.agents/PROJECT.MD`.
- [x] Task 3.3: Empty the protocol block of every `.plans/current/` plan not in `⚡ In Development` (§Migration), one plan commit.
- [x] Task 3.4: Run full test suite (`aapp test`) confirming zero regressions across lifecycle verbs.

---

## 💥 4. Blast Radius & System Boundaries

### 📂 Target Files (Modifications & Additions)
> **Rule for Execution Agent:** You are strictly confined to the files listed under `### 📂 Target Files`.
- [ ] `NEW FILE` -> `templates/checklists/execution-scratch.md` -> The execution skeleton written into the scratch file at `start`.
- [ ] `NEW FILE` -> `templates/checklists/execution-invariants.md` -> Canonical template for execution invariants, between the protocol markers, in the kit's template home.
- [ ] `templates/documents/plan-template.md` -> Empty protocol block, markers and version kept; no other HTML comment.
- [ ] `templates/documents/group-template.md` -> Its comment as visible text.
- [ ] `t/core/template_sync.t` -> `test_templates_have_no_comments`.
- [ ] `lib/docs/core/template_sync.md` -> Its contract line.
- [ ] `lib/AAPP/Runner/Init.pm` -> Add `scratch/` to `.plans/.gitignore`.
- [ ] `lib/AAPP/Paths.pm` -> The scratchpad path accessor.
- [ ] `lib/AAPP/Runner/Plan/Start.pm` -> Writes the execution skeleton into the scratch file and fills the invariants between the protocol markers at plan start.
- [ ] `lib/AAPP/Runner/Plan/Done.pm` -> Empties the protocol block before archiving to done/; removes the scratchpad.
- [ ] `lib/AAPP/Runner/Plan/Abort.pm` -> Removes the scratchpad.
- [ ] `lib/docs/verbs/plan.md` -> Test lines of the fill and the clearing at `start`, the emptying and scratchpad removal at `done`, the removal at `abort`.
- [ ] `lib/docs/core/paths.md` -> Test line of the accessor.
- [ ] `t/verb/plan/start.t` -> The fill, the skeleton, the refusals.
- [ ] `t/verb/plan/freeze-start.t` -> The fill and the skeleton at `freeze-start`.
- [ ] `t/actions/E2.pm` -> Facts: the scratch file after start; a filled-block case; a markerless case; a refused start's scratch file.
- [ ] `t/actions/E6.pm` -> Facts: the scratch file after `done` and `abort`; a `done` of a plan with two blocks.
- [ ] `t/core/install.t` -> `scratch/` in `.plans/.gitignore`.
- [ ] `lib/docs/core/install.md` -> Its contract line.
- [ ] `t/verb/plan/done.t` -> The emptying and scratchpad removal.
- [ ] `t/verb/plan/abort.t` -> The scratchpad removal.
- [ ] `t/core/paths.t` -> The accessor.
- [ ] `lib/AAPP/Doc/Plan.pm` -> `protocol_fill`, `protocol_empty` and the one-pair check.
- [ ] `t/core/doc_plan.t` -> The fill, the emptying and the marker refusals.
- [ ] `lib/docs/core/doc_plan.md` -> Their contract lines.
- [ ] `MANUAL.md` -> Invariants from the kit; a project's execution rules in `.agents/PROJECT.MD`.
- [ ] `scripts/kit-on-release.sh` -> Bumps the group template's version line.
- [ ] `t/core/kit_release_hook.t` -> The group version line bumped; its mock kit.
- [ ] `lib/docs/core/kit_release_hook.md` -> Its contract line.
- [ ] `t/core/integrate.t` -> A group's `done` keeps its version line.
- [ ] `lib/docs/core/integrate.md` -> Its contract line.
- [ ] `t/verb/issue.t` -> `seed_plan` writes the marker pair into plans.
- [ ] `t/verb/commit.t` -> `seed_plan` writes the marker pair into plans.
- [ ] `t/core/pre-commit.t` -> `test_active_plan_buffer`'s plan gains the marker pair.
- [x] `lib/AAPP/Runner/Plan/FreezeStart.pm` -> R4 (by P-152)
- [x] `t/core/write-guard.t` -> R5 (by P-152)

### 🛑 Out of Bounds (Do Not Touch)
- [ ] `.plans/done/*` -> Historical archived plans remain immutable.
- [ ] `lib/AAPP/JSON.pm` -> Core JSON parsing is locked.
- [ ] `.githooks/blast-radius-guard` -> Interceptor mechanics remain untouched.

### Amendments
- **DEV-1** 2026-11-22 · `lib/AAPP/Runner/Plan/Start.pm` · start on a plan already ⚡ keeps a filled protocol block and an existing scratch file; it fills or writes only what is missing (no refill)
- **DEV-2** 2026-11-22 · `lib/AAPP/Runner/Plan/Abort.pm` · abort empties the protocol block in aborted/ as done does; a broken marker pair does not refuse abort, the block stays as it is
- R4 2026-11-22 · `lib/AAPP/Runner/Plan/FreezeStart.pm` · P-152: freeze-start dispatches through its own runner; it calls Start::activate (fill, skeleton, rollback) instead of start_in_worktree/in_place (by P-152, landed `82ec6c37`)
- R5 2026-11-22 · `t/core/write-guard.t` · P-152: test_freeze_start_grants_at_once hand-builds P-30 without protocol markers; freeze-start now refuses it; the fixture gains the marker pair (by P-152, landed `82ec6c37`)

---

## ❓ 5. Open Questions (Optional / Gate)
* [x] **Question 1 (Location)**: `templates/checklists/execution-invariants.md` in the kit, read in place (group P-173 §2, P-182); a project's own rules in `.agents/PROJECT.MD`.
* [x] **Question 2 (Upgrade Safety)**: no project copy, so nothing to overwrite or merge: a kit upgrade changes the standard invariants for every project; the project's rules in `PROJECT.MD` stay its own.
* [x] **Question 3 (`.plans/scratch/` guard & gitignore)**: Decided with developer (2026-11-15): in `P-152` scope via `lib/AAPP/Runner/Init.pm` adding `scratch/` to `.plans/.gitignore` (`.plans/` is already always-allowed in `lib/AAPP/Hooks/WriteGuard.pm`, so `.githooks/blast-radius-guard` remains untouched).
* [x] **Question 4 (Test inventory, before freeze)**: scanned; recorded as the test inventory in §3 (new, altered, checked and unchanged), each test file and the action files (`t/actions/E2.pm`, `t/actions/E6.pm`) in Target Files. Decided 2026-11-22.

---

## 📦 6. Change Log & Refinement History
* **2026-11-22:** Plan implementation completed and archived to done/.
* **2026-11-22:** Plan frozen and activated into ⚡ In Development via freeze-start.
* **2026-11-06:** Initial blueprint drafted per developer directive: JIT injection of execution invariants at `start` from `.agents/templates/execution-invariants.md`, non-destructive `*.new` drift handling, and automatic ADR stripping at `done`.
* **2026-11-15:** Added Invariant #9 (`Execution Scratchpad` at `.plans/scratch/<plan-id>.md` for micro-task checklists and mid-execution notes/findings) to §2.1, scratchpad cleanup at `done` to §2.4/§3, and `lib/AAPP/Runner/Init.pm` (`scratch/` in `.plans/.gitignore`) to `Task 1.2` and Target Files (Q3 resolved).
* **2026-11-15:** Protocol markers stay in the plan template (start fills, done empties); `.plans/current/` plans emptied on landing; scratchpad accessor and `abort` removal (§2.5); verb contracts and tests in targets; Q4 test scan before freeze; mini plans out.
* **2026-11-22:** The invariants' version line, from the template's start marker; the plan's markers keep the plan template's version; §2.4 Upgrades.
* **2026-11-22:** The invariants template keeps the protocol markers (versioned by the release hook); the fill injects only the lines between them.
* **2026-11-22:** Never doubled: `protocol_fill` / `protocol_empty` in `AAPP::Doc::Plan`, exactly one marker pair or a named refusal, an idempotent fill; the same check before `done`.
* **2026-11-22:** No HTML comments in the templates but the protocol markers: the plan and group templates' notes dropped or made visible; the invariants and the skeleton plain Markdown.
* **2026-11-22:** Invariant 9 worded as an optional helper (notes, micro-tasks, resuming, subagents).
* **2026-11-22:** Test inventory from the scan (Q4 closed): 11 new tests on the tasks; facts in `t/actions/E2.pm` and `E6.pm`.
* **2026-11-22:** The execution skeleton at `start` (`templates/checklists/execution-scratch.md`); invariant 9: read on resume, update `Handoff State` before yielding, never cite the scratch file.
* **2026-11-22:** The scratch file's two phases (§2.5: refine checklist until `start`, owned by P-174; cleared at `start`, removed at `done`/`abort`); contract lines in `lib/docs/verbs/plan.md`; Q4 as a test inventory.
* **2026-11-22:** Aligned with the template home (P-182): the invariants in the kit's `templates/checklists/`, read through the resolver; no seeding, no `.new` drift; a project's rules in `.agents/PROJECT.MD`.
* **2026-11-22:** The invariants' version is a comment line (`<!-- AAPP-INVARIANTS v<version> -->`); the group template carries one permanent version line `<!-- AAPP-PROTOCOL v<version> -->` under its header fields, bumped by the release hook; `done` refuses a plan without its marker pair, groups and mini plans skip the check; test scan by behaviour: altered fixtures (`issue.t`, `commit.t` `seed_plan`, `pre-commit.t`) and new tests on their tasks.
* **2026-11-16:** Start's fill and done's emptying go through the protocol entry of P-163's `AAPP::Doc::Plan`; the template's trailing review comment removed.
