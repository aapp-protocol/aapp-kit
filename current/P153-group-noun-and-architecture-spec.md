# 🗺️ Plan P-153: Group Noun & Architecture Specification Projection
* **Created:** 2026-11-11 | **Last Refined:** 2026-11-12
* **Target Issue / Milestone:** none
* **Plan ID:** P-153
* **Changelog:** Added: aapp group noun with pipeline board, ordering, check audit, chapter parser, and spec projection
* **Commit Mode:** microcommits
* **Changelog Mode:** plan
* **Status:** 🟣 Under Review
* **Also Closes:** #220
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
Groups coordinate multi-plan initiatives across concurrent branches and worktrees. Following P-130's clean break, groups embed their `## 📋 Amendments Ledger` directly into `P<group>-<slug>.md`, successfully retiring phantom worktrees and pseudo-plans.

However, in large initiatives (such as P-111 with 140+ amendment rows and dozens of decisions), managing and reading groups currently suffers from four systemic deficiencies:
1. **Context Window Contamination**: When an agent begins or resumes work on a member plan, protocol requires reading the group's architectural contract: §1 Goal, §2 Shared Decisions, and `## Architecture & Codemap`. Because the group file contains both the immutable architectural specification and the dynamic file-lease ledger, agents currently ingest hundreds of lines of closed historical scope requests (`R<n>`), wasting token budget and risking distraction on irrelevant transaction history.
2. **Missing Pipeline Visibility & Manual Order Surgery**: Understanding where a group stands requires tedious manual surgery: scanning `* **Members:**` or §3, cross-referencing `.plans/current/` for active worktrees, and checking `.plans/done/` or release bundles for completed members. Furthermore, adding a member (`plan join`) only tacks the ID onto the header, leaving Section 3 (`## 3. Members & Order`) to be maintained by hand.
3. **Monolithic Document Slicing**: Group plans are currently manipulated via ad-hoc, brittle regexes across various tools. A modular chapter parser/writer model provides high text plasticity, allowing distinct sections (Goal, Decisions, Members, Codemap, Ledger) to be parsed, edited, or projected independently.
4. **Scattered CLI Ergonomics**: Group-specific operations are nested deep under `aapp plan` (e.g. `aapp plan amend group <gid> request ...`, `aapp plan join <plan-id> <gid>`, `aapp draft <slug> group <gid>`).

**Goal:** Establish an explicit context delimiter, a modular chapter parser/writer model, and elevate group operations into a first-class `aapp group` CLI noun:
1. **The Delimiter Boundary**: Introduce `<!-- AAPP-GROUP-SPEC:END -->` in `templates/group-template.md` immediately following `## Architecture & Codemap`. Everything above is the immutable architectural specification; everything below is execution tracking and ledger accounting.
2. **Modular Chapter Reader & Writer (`AAPP::Doc::Group`)**: Implement the group kind on P-163's `AAPP::Doc`, a structured document model for group plans that decomposes the markdown blueprint into distinct chapters (Header, Goal, Shared Decisions, Members & Order, Architecture & Codemap, Blast Radius, Open Questions, Ledger, Change Log), each with its own parser/writer.
3. **Pipeline Order Management**: Support deterministic positioning and descriptions when adding or reordering members (`aapp group add <gid> <pid> <position> "<text>"`, `aapp group order ...`), automatically synchronizing both header `* **Members:**` and Section 3.
4. **First-Class `aapp group` Noun**: Introduce `lib/AAPP/Runner/Group.pm` providing:
   - **`aapp group <group-id>` (or `info <group-id>`)**: Resolves the member sequence, reads member position and descriptions from §3, looks up each member across `current/`, `done/`, and release bundles, and renders the live **Member Execution Pipeline** board with progress statistics.
   - **`aapp group next <group-id>`**: Identifies the next eligible unstarted/unblocked member in the pipeline.
   - **`aapp group check <group-id>`**: Validates group integrity (synchronization between header and §3, orphan members, dangling ledger claims).
   - **`aapp group spec <group-id> [json]`**: Extracts and projects the target specification (§1, §2, Members, and Codemap fences up to the delimiter) along with active `Decisions` (`D<k>`), completely suppressing `### Scope Requests` (`R<n>`).
   - **`aapp group list [all]`**: Lists active groups in `.plans/current/` (with `all`, includes `.plans/done/` and release archives `release/*/plans`).
   - **`aapp group ledger <group-id> [json]`**: Inspects the amendments ledger.
   - **Streamlined Amendments**: `aapp group request`, `approve`, `refuse`, `decision`.
   - **Streamlined Membership & Lifecycle**: `aapp group add`, `remove`, `order`, `draft`, `start`, `done`.
5. **Agent Protocol Sync**: Update `templates/AGENTS.md` and `templates/skills/aapp-start/SKILL.md` to instruct member agents to read target group architecture via `aapp group spec <group-id>` or strictly up to `<!-- AAPP-GROUP-SPEC:END -->`.

---

## 2. Technical Blueprint

### 2.0 Command Architecture (`lib/AAPP/Runner/Group.pm` & `lib/AAPP/Runner/Group/<Word>.pm`)
Following `P-111` §2's noun-first CLI architecture, `lib/AAPP/Runner/Group.pm` reads only its first parameter (`<word>`). For words without lifecycle events of their own (`info`, `next`, `check`, `spec`, `list`, `add`, `order`, `remove`, `ledger`, `request`, `approve`, `refuse`, `decision`), `Group.pm` fires `pre-group` (gate) before calling `AAPP::Runner::Group::<Word>->run(@rest)`, and fires `post-group` (observer) + `AAPP::Logger::log_event('group', $word, ...)` after — once at the noun layer, with zero per-word event boilerplate. `group draft`, `group start`, and `group done` keep their own lifecycle events (`post-draft`, `pre-start`/`on-start`/`post-start`, `pre-done`/`post-done`) per `P-111` §2. With no word (or a group ID directly), `Group.pm` delegates to `AAPP::Runner::Group::Info->run(@args)`. Each word module lives in `lib/AAPP/Runner/Group/<Word>.pm` with one public sub `run`, owning the group implementation moved out of `AAPP::Runner::Plan::*`. The `group` noun is cataloged in `lib/verbs.tsv`.

#### 📐 Strict CLI Grammar Invariant
Group commands strictly follow the kit-wide unified command grammar:
```text
aapp <noun> <action> <target> [<keyword> <value>]... ["free text"]
```
- **Action follows noun**: `group <action>` immediately identifies the operation.
- **Target follows action**: `<group-id>` (with secondary target `<pid>` or request `<n>` where applicable).
- **Options and keyword/value pairs**: Parsed in any order (e.g. `file <path>`, `for <owner>`, `land now`, `before <id>`).
- **Free text strictly last**: Bare positional free text (such as `"<why>"` or `"<reason>"`) is placed at the very end of the argument list, completely eliminating parser collisions between text strings and subsequent keywords.

```text
# 1. Pipeline Status & Specification
aapp group <group-id>                   # Member Execution Pipeline board (default action)
aapp group info <group-id>              # Same as bare group <group-id>
aapp group next <group-id>              # Identity and status of next unstarted member
aapp group check <group-id>             # Lint group integrity: header vs §3, orphans, claims
aapp group spec <group-id> [json]       # Output specification up to delimiter + D-lines
aapp group list [all]                   # List active groups (all includes done & release/*)

# 2. Pipeline Membership & Sequencing
aapp group add <gid> <pid> (before <id> | after <id> | top | last) "<text>"
aapp group order <gid> <pid> (before <id> | after <id> | top | last)
aapp group remove <gid> <pid>

# 3. Group Amendments Ledger & Leases
aapp group ledger <group-id> [json]                                           # Inspect the ## 📋 Amendments Ledger
aapp group request <group-id> file <path> [for <owner-id>] [land now] "<why>" # Lease request (free text last)
aapp group request <group-id> heading "<heading>" "<why>"                     # Heading claim (free text last)
aapp group approve <group-id> <n|range|all> [land now]                        # Approve amendment
aapp group refuse <group-id> <n> "<reason>"                                   # Refuse amendment (free text last)
aapp group decision <group-id> <n> "<reason>"                                 # Record decision (free text last)

# 4. Lifecycle
aapp group draft <slug>                             # Draft a new group plan
aapp group start <group-id> [base <branch>]         # Cut feature branch; zero worktrees
aapp group done <group-id>                          # Verify members, apply codemaps, merge branch
```

### 2.1 The Delimiter Standard (`templates/group-template.md`)
In `templates/group-template.md`, the specification boundary is marked with an explicit HTML comment delimiter immediately after the `## Architecture & Codemap` section:

```markdown
## Architecture & Codemap
*Every changed section of `ARCHITECTURE.md` and `.agents/CODEMAP.md`...*

### ARCHITECTURE.md
No changes.

### .agents/CODEMAP.md
No changes.

<!-- AAPP-GROUP-SPEC:END -->

---

## 💥 4. Blast Radius & System Boundaries
...
## 📋 Amendments Ledger
...
```

- **Specification Zone (Lines 1 to Delimiter)**: Contains `# 🧩 Group Plan`, `## 1. Goal`, `## 2. Shared Decisions`, `## 3. Members & Order`, and `## Architecture & Codemap`.
- **Accounting Zone (Below Delimiter)**: Contains §4 Blast Radius, §5 Open Questions, `## 📋 Amendments Ledger`, and §6 Change Log.
- **Direct Tool Read Boundary**: Agents using file-reading tools (`read_file`, `cat`) are instructed to stop reading when encountering `<!-- AAPP-GROUP-SPEC:END -->`.
- **Pre-Commit Hook Invariant**: `lib/AAPP/Hooks/PreCommit.pm` line 205 (`_lock_group_fences`) recognizes `<!-- AAPP-GROUP-SPEC:END -->` alongside `<!-- aapp-base:`, ensuring the delimiter does not register as arbitrary text outside fences in frozen plans.

### 2.2 Modular Chapter Parser & Writer (`AAPP::Doc::Group`)
To replace monolithic document regexes with high text plasticity, group plans are a kind of P-163's document layer: `lib/AAPP/Doc/Group.pm`, `use parent 'AAPP::Doc'`, beside `AAPP::Doc::Plan`. The blocks, forms, `index_move`, `save`, `move` and selectors are `AAPP::Doc`'s; this kind adds only what a group plan holds.
- **The kind from the title:** a level-1 heading whose name starts with `Group Plan P-` selects this kind (P-163's selection by title).
- **The head block** follows P-163's model: field hashes in the definition's order, the group's fields (`Members`, `Feature Branch`) in this kind's definition, the protocol block last; the same line classes (kit field, custom field, stray line, section heading, prose) and the same custom block.
- **Fixed forms by `index` and `substr`:** the `* **Members:**` line, the `## 3. Members & Order` entries and the ledger's request and decision lines are parsed on their fixed separators; a regex only where the text needs one.
- **Block order check for groups:** P-163's check, with this kind's rules, run by `aapp plan commit` (`pre-refine`) and `aapp freeze` on group plans: the group's default sections once each, in order; a numbered level-2 heading carries the group's default name for its number; a plan's own sections unnumbered; headings inside the `## Architecture & Codemap` fences are text.
- **Members & Order stays open (#220):** `aapp plan commit`'s gate for a frozen or in-development plan (`locked_change`, `lib/AAPP/Runner/Plan/Commit.pm`) lets a group plan's `## 3. Members & Order` section change: the list is edited directly, never through amendments; `aapp group check` reports a mismatch with `* **Members:**`.
- **Nested fences:** the `## Architecture & Codemap` blocks are four-backtick fences that may hold three-backtick code blocks. A fence opens with three or more backticks and closes only on a backtick line at least as long, so an inner fence never ends the outer one.
- Decomposes a group blueprint into addressable chapters (its blocks, found by name):
  - `header`: Plan ID, title, dates, feature branch, member list.
  - `goal`: `## 1. Goal`
  - `decisions`: `## 2. Shared Decisions`
  - `members_order`: `## 3. Members & Order` (parsed into structured member records with `order`, `id`, `slug`, `description`)
  - `architecture_codemap`: `## Architecture & Codemap` (target code fences)
  - `blast_radius`: `## 💥 4. Blast Radius & System Boundaries`
  - `open_questions`: `## ❓ 5. Open Questions`
  - `ledger`: `## 📋 Amendments Ledger` (`requests` and `decisions` sub-parsers)
  - `change_log`: `## 📦 6. Change Log & Refinement History`
- **Operations**:
  - `render_spec()`: Joins specification chapters (`header`, `goal`, `decisions`, `members_order`, `architecture_codemap`) and appends active `decisions` from the ledger chapter.
  - `sync_members()`: Synchronizes `* **Members:**` line in the header with the numbered entries in `## 3. Members & Order`.
  - `add_member($pid, $position, $text)`: Inserts member into §3 at the required position (`before <id>`, `after <id>`, `top`, `last`) with its required description, then calls `sync_members()`.
  - `reorder_member($pid, %opts)`: Moves an existing member to a new position in §3 and renumbers sequence.

### 2.3 Member Execution Pipeline Board (`aapp group <group-id>`)
When invoked as `aapp group <group-id>` or `aapp group info <group-id>`:
1. **Pipeline & Roster Extraction**:
   - Parses the member sequence and descriptions from `## 3. Members & Order` and the `* **Members:**` header via `AAPP::Doc::Group`.
   - Resolves each member ID across active (`current/`), unbundled archive (`done/`), and released bundles (`release/*/plans/`).
2. **Internal Hash Representation**:
   Each member is processed into a structured record:
   ```perl
   {
       order       => $index,          # 1, 2, 3... (position in pipeline sequence)
       id          => $id,             # e.g. "P-134"
       number      => $num,            # e.g. 134
       slug        => $slug,           # e.g. "perl-lifecycle-verb-tests"
       title       => $title,          # e.g. "Perl Lifecycle Verb Tests"
       status      => $status_text,    # e.g. "In Development" (parsed strictly by text!)
       location    => $location,       # "current", "done", or "release/v0.9.0"
       description => $desc,           # Paragraph description from §3 (optional in display)
       tail        => $tail,           # Worktree path, commit SHA, or blocker notice
   }
   ```
3. **Text-Based Status Parsing Invariant**:
   - Status extraction must parse **strictly by the plain text status word** (`Done`, `In Development`, `Under Review`, `Refining`, `Frozen`, `BLOCKED`).
   - Parsing must **never** depend on or match emoji glyphs (`✅`, `⚡`, `🟣`, `🔷`, `🟥`). Emojis are applied strictly during terminal formatting.
4. **Tail Rendering**:
   - For `In Development`: displays active worktree path (e.g. `.workspace/P134`) or branch.
   - For `Done`: displays archive folder (`done/` or `release/v0.9.0/`) and completion commit SHA.
   - For `BLOCKED`: displays blocking issue (e.g. `blocked on #218`).
   - For `Under Review` / `Frozen`: displays `current/`.
5. **Output Presentation**:
   - Displays group header, feature branch, overall progress metrics (`X/Y members completed (Z%)`).
   - Formats the member pipeline table ordered by `order`. With `verbose`, includes the member description paragraph.
   - Concludes with `➡️  Next in pipeline:` pointing to the first unstarted member.

### 2.4 Group Integrity Audit (`aapp group check <group-id>`)
A diagnostic check that verifies:
1. **Member Synchronization**: Header `* **Members:**` matches `## 3. Members & Order` one-to-one in sequence and count.
2. **Orphan Detection**: Scans `.plans/current/*.md` to ensure any plan claiming `* **Group:** <id>` is present in the group's roster, and every member points back to the group.
3. **Lease Cleanliness**: Audits `## 📋 Amendments Ledger` to ensure no archived member left dangling uncommitted file leases.
4. **Pre-Done Readiness**: Checks if all members have status `Done` (matched by name) and whether target architecture fences match upstream cleanly.

### 2.5 Specification Projection (`aapp group spec <group-id>`)
1. **Target Slicing**:
   - Reads content from line 1 up to `<!-- AAPP-GROUP-SPEC:END -->` (refuses with a clear diagnostic if the delimiter is missing).
2. **Decision Appending**:
   - Reads `### Decisions` from `## 📋 Amendments Ledger` using `AAPP::State::amend_decisions($file)`.
   - Appends an `## Approved Decisions` section with the `- **D<k>** ...` lines.
   - **Strictly suppresses**: `### Scope Requests` (`R<n>` file lease transaction rows) and the Change Log.
3. **Structured JSON Mode (`json`)**:
   Outputs a compact, machine-readable envelope with `goal`, `shared_decisions`, `members`, `architecture_and_codemap`, and `decisions`.

### 2.6 Group Listing (`aapp group list [all]`)
- **`aapp group list` (Default)**: Scans `.plans/current/*.md` and lists all active groups, showing lifecycle status and member progress.
- **`aapp group list all`**: Searches `.plans/current/`, `.plans/done/`, and all release bundles (`.plans/release/*/plans/`), displaying archived and released groups with their release tags.

### 2.7 Clean Modular Separation (`Group` vs. `Plan`) & Noun Events
Group-specific logic moves out of `AAPP::Runner::Plan::*` into `AAPP::Runner::Group::<Word>.pm` and is removed from `Plan::*` (clean break — no mixed group/plan conditionals in `Plan` runners; shared low-level primitives stay in `AAPP::Plan` and `AAPP::Doc::Group`):
- `Ledger`, `Request`, `Approve`, `Refuse`, `Decision`: group-scope ledger logic moves out of `AAPP::Runner::Plan::Amend` into `Group::*` (`Plan::Amend` keeps solo-plan `deviation` and solo-plan `request`/`approve`/`refuse`/`status` only).
- `Add`, `Remove`, `Order`: membership and §3 ordering move out of `AAPP::Runner::Plan::Join` / `Leave` into `Group::*` and `AAPP::Doc::Group`; `Join.pm` and `Leave.pm` are removed (`aapp group add` and `aapp group remove` replace `aapp plan join` and `aapp plan leave`).
- **One way into a group:** `aapp group add <gid> <pid> <position> "<text>"`, all four required, for an existing plan only (never a slug). The text is the member's `## 3. Members & Order` description: one line, no ` — `, refused before any write when missing. A new member is two commands, two decisions: `aapp draft <slug>` writes the plan, `aapp group add` places it. `plan draft` loses `group <id>` and `plan restore` loses `group <gid> | group none`: a restored plan comes back bare, whatever happened to its old group, and rejoins with `group add`.
- **Member helpers renamed (no `why`):** in `AAPP::Plan`, `join_why_check` → `member_desc_check` (the text given, one line, no ` — `, in every mode), `join_record` → `member_record` and `join_recorded` → `member_recorded` (a `strict` group in development: the text is also the ledger's `R<n> … new member …` line and goes to `verify_amendment`); called by `Group::Add` only.
- **Hook payloads:** `post-draft` and the `draft` log event lose `group`, `r_num` and `why` (a draft joins no group). `post-group` for `add` carries `group`, `plan_id`, `position`, `r_num` (empty unless recorded) and `text`.
- `Draft`, `Start`, `Done`: group plan drafting (bare `group`), feature-branch start (`FreezeStart.pm`'s group branch included), and group done (codemap application + feature-branch merge) move out of `AAPP::Runner::Plan::Draft` / `Start` / `FreezeStart` / `Done` into `Group::*`. `Plan::Abort` and `Plan::Restore` stay on `aapp plan` (`plan abort <group>` and `plan restore` remain plan-lifecycle archival/recovery actions).
- **Commit subjects name their noun and event** (`<noun>(<event>): <text>`, P-156 §2.4): `group(draft): scaffold P-<n> <slug>`, `group(start): <gid> on <branch>`, `group(done): archive <gid> to done/`, `group(add): <pid> to <gid>`, `group(remove): <pid> from <gid>`, `group(order): <pid> in <gid>`, `group(request): <gid> R<n> from <pid>`, `group(approve): <gid> <list>[ land now]`, `group(refuse): <gid> R<n>`, `group(decision): <gid> D<k>`; they replace `plan(refine): … joins/leaves group`, `plan(start): start group …` and the group-scope `plan(amend): …` subjects. `lib/docs/verbs/group.md` names them.
- **Noun-level events:** `AAPP::Runner::Group->run` dispatches `pre-group` (gate) and `post-group` (observer) for words without lifecycle events of their own, with `{ command => 'group', event => $word, args => \@rest }`, plus `AAPP::Logger::log_event('group', $word, ...)`. `draft`, `start`, and `done` keep their own lifecycle events.

### 2.8 Guideline & Agent Protocol Sync
1. **`templates/AGENTS.md`**: Update Section "Plan groups":
   - Replace *"read its §1 Goal, §2 Shared Decisions and `## Architecture & Codemap`"* with:
     *"Use `aapp group spec <group-id>` to inspect the target architecture, or read `.plans/current/P<group>-<slug>.md` strictly up to `<!-- AAPP-GROUP-SPEC:END -->`. Run `aapp group <group-id>` to inspect the group pipeline."*
2. **`templates/skills/aapp-start/SKILL.md`**:
   - Instruct member agents to run `aapp group spec <group-id>` immediately upon start/resume.

### 🔄 Migration & Compatibility Strategy
- **Compatibility Mode**: `Clean Break` (Default)
- **Fallback Inventory**: `None (Clean Break)` — group commands leave `aapp plan` (`plan amend group`, `plan start <group>`, `plan done <group>`, `plan join`, `plan leave`, `draft … group <id> [why …]`, `restore … group <gid> | group none`) and move to `aapp group`; the `why` keyword of a join leaves the kit; `<!-- AAPP-GROUP-SPEC:END -->` is added to existing active group plans once with no slicing fallback.

---

## 🔨 3. Implementation Steps & Execution Checklist

### Phase 1: Delimiter & Modular Chapter Model
- [ ] Task 1.1: Insert `<!-- AAPP-GROUP-SPEC:END -->` in `templates/group-template.md` immediately following `## Architecture & Codemap`, update its comment's command names (`aapp group start`, `aapp group add`, `aapp group done`), and point its "Read this whole plan" note at the specification above the delimiter (`aapp group spec <group-id>`).
- [ ] Task 1.1a: Add `<!-- AAPP-GROUP-SPEC:END -->` once to the other active group plans (`P-166`, `P-173`) via `aapp plan commit`.
- [ ] Task 1.2: Implement `lib/AAPP/Doc/Group.pm` (`NEW FILE`, `use parent 'AAPP::Doc'`) providing chapter-based parsing/writing for group blueprints, the head block definition, the fixed forms by `index`/`substr`, the block order check for groups, nested fences (a four-backtick fence holding a three-backtick block stays one fence, a fixture in `t/core/doc_group.t`), and specification projection up to the delimiter; contract `lib/docs/core/doc_group.md`, tests `t/core/doc_group.t`.
- [ ] Task 1.2a: Wire the block order check for groups into the `AAPP::Health` plan Pair (`aapp plan commit`, `aapp freeze`).
- [ ] Task 1.3: Update `_lock_group_fences` in `lib/AAPP/Hooks/PreCommit.pm` to recognize `<!-- AAPP-GROUP-SPEC:END -->`, and register `doc_group => 'AAPP::Doc::Group'` in `lib/AAPP/Tests.pm`.

### Phase 2: Pipeline Order & Group Runner
- [ ] Task 2.1: Implement `lib/AAPP/Runner/Group.pm` (`NEW FILE`, single-parameter layered dispatcher + `pre-group` / `post-group` noun events + `log_event('group', ...)`) and `lib/AAPP/Runner/Group/Info.pm` (`NEW FILE`, Member Execution Pipeline board).
- [ ] Task 2.2: Move membership/§3 ordering from `Plan::Join` / `Plan::Leave` into `Add.pm`, `Order.pm`, and `Remove.pm` (`NEW FILE`, using `AAPP::Doc::Group`), and delete `Join.pm` / `Leave.pm`; `group add` takes `<gid> <pid> <position> "<text>"`, all required; rename `join_why_check` / `join_record` / `join_recorded` to `member_desc_check` / `member_record` / `member_recorded` in `lib/AAPP/Plan.pm`.
- [ ] Task 2.2a: `plan draft` loses `group <id> [why …]` and `plan restore` loses `group <gid> | group none` (`Plan::Draft`, `Plan::Restore`, `AAPP::Plan::plan_restore`); a restored plan comes back bare.
- [ ] Task 2.3: Implement `Next.pm` and `Check.pm` (`NEW FILE`) for pipeline guidance and integrity auditing.
- [ ] Task 2.4: Implement `Spec.pm` and `List.pm` (`NEW FILE`, scanning `current/`, `done/`, and `release/*/plans`).
- [ ] Task 2.5: Move group ledger and lifecycle implementations out of `Plan::Amend`, `Plan::Draft`, `Plan::Start`, `Plan::FreezeStart`, `Plan::Done` into `Ledger.pm`, `Request.pm`, `Approve.pm`, `Refuse.pm`, `Decision.pm`, `Draft.pm`, `Start.pm`, `Done.pm` (`NEW FILE`), and remove the group-only branches from `Plan::*`; register `pre-group` and `post-group` in `lib/AAPP/Hook.pm` and update `lib/AAPP/Runner/Status.pm` + `lib/docs/verbs/status.md` hints.
- [ ] Task 2.5a: `aapp plan commit` lets a group plan's `Members & Order` change while frozen or in development (#220): `locked_change` in `lib/AAPP/Runner/Plan/Commit.pm`, a case in `t/verb/plan/commit.t`, its line in `lib/docs/verbs/plan.md`.
- [ ] Task 2.6: Ensure `aapp` dispatcher routes `group` cleanly (`known_topic` / `runner_module`).

### Phase 3: Guidelines, Registry & Contracts
- [ ] Task 3.1: Register `group` in `lib/verbs.tsv`.
- [ ] Task 3.2: Author comprehensive contract in `lib/docs/verbs/group.md` (`NEW FILE`) and add cheatsheet entries in `CHEATSHEET.md`.
- [ ] Task 3.3: Update `lib/docs/verbs/plan.md` cross-referencing group noun (`draft`, `restore`, `join`/`leave`, `amend group` lines), `templates/skills/aapp-done/SKILL.md`, and the always-allowed pages naming the old forms (`docs/reference/02-cli-commands-and-verbs.md`, `docs/reference/16-group-amendments.md`, and `docs/reference/09-event-telemetry.md` for the `post-draft` and `post-group` payloads).
- [ ] Task 3.4: Update `templates/AGENTS.md` and `templates/skills/aapp-start/SKILL.md` with bounded group reading and pipeline instructions.
- [ ] Task 3.5: Update `ARCHITECTURE.md` and `.agents/CODEMAP.md`: `AAPP::Doc::Group`, `lib/AAPP/Runner/Group.pm` and `lib/AAPP/Runner/Group/<Word>.pm`, the `group` noun, the `<!-- AAPP-GROUP-SPEC:END -->` delimiter; remove `Plan/Join.pm` and `Plan/Leave.pm`.

### Phase 4: Automated Verification
- [ ] Task 4.1: Author unit test `t/verb/group.t` (`NEW FILE`, moving/adapting group tests from `t/verb/plan/` where appropriate) covering `group <group-id>` pipeline board, text status parsing, description inclusion, `group add`/`order`/`remove`, `group next`, `group check`, `group spec`, delimiter slicing, R-line suppression, D-line inclusion, JSON output, `group list all`, `pre-group`/`post-group` noun events, the `group(<event>):` commit subjects, and subcommand delegations.
- [ ] Task 4.2: Verify `./aapp test strict quiet` passes.

---

## 💥 4. Blast Radius & System Boundaries

### 📂 Target Files (Modifications & Additions)
- [ ] `NEW FILE` -> `lib/AAPP/Doc/Group.pm` -> The group kind on `AAPP::Doc`: chapters, head block definition, fixed forms, block order check for groups.
- [ ] `NEW FILE` -> `lib/docs/core/doc_group.md` -> Contract of the group kind; names the `t/core/doc_group.t` tests.
- [ ] `NEW FILE` -> `t/core/doc_group.t` -> The group kind on fixture text.
- [ ] `lib/AAPP/Health.pm` -> The block order check for groups in the plan Pair.
- [ ] `lib/AAPP/Tests.pm` -> Register `doc_group => 'AAPP::Doc::Group'` in `%MODULES`.
- [ ] `NEW FILE` -> `lib/AAPP/Runner/Group.pm` -> Single-parameter `group` noun dispatcher, `pre-group`/`post-group` events, and `log_event`.
- [ ] `NEW FILE` -> `lib/AAPP/Runner/Group/Info.pm` -> Member Execution Pipeline board (`group <id>` / `info`).
- [ ] `NEW FILE` -> `lib/AAPP/Runner/Group/Next.pm` -> Next eligible member (`group next`).
- [ ] `NEW FILE` -> `lib/AAPP/Runner/Group/Check.pm` -> Group integrity audit (`group check`).
- [ ] `NEW FILE` -> `lib/AAPP/Runner/Group/Spec.pm` -> Bounded spec projection (`group spec`).
- [ ] `NEW FILE` -> `lib/AAPP/Runner/Group/List.pm` -> Group listing (`group list [all]`).
- [ ] `NEW FILE` -> `lib/AAPP/Runner/Group/Add.pm` -> Member add moved out of `Plan::Join`: `<gid> <pid> <position> "<text>"`, all required, via `Doc::Group` and `member_record`.
- [ ] `NEW FILE` -> `lib/AAPP/Runner/Group/Order.pm` -> Member reorder in header and §3 via `Doc::Group`.
- [ ] `NEW FILE` -> `lib/AAPP/Runner/Group/Remove.pm` -> Member removal moved out of `Plan::Leave`, via `Doc::Group`.
- [ ] `NEW FILE` -> `lib/AAPP/Runner/Group/Ledger.pm` -> Group ledger status moved out of `Plan::Amend`.
- [ ] `NEW FILE` -> `lib/AAPP/Runner/Group/Request.pm` -> Group request moved out of `Plan::Amend` (free text last).
- [ ] `NEW FILE` -> `lib/AAPP/Runner/Group/Approve.pm` -> Group approve moved out of `Plan::Amend`.
- [ ] `NEW FILE` -> `lib/AAPP/Runner/Group/Refuse.pm` -> Group refuse moved out of `Plan::Amend`.
- [ ] `NEW FILE` -> `lib/AAPP/Runner/Group/Decision.pm` -> Group decision moved out of `Plan::Amend`.
- [ ] `NEW FILE` -> `lib/AAPP/Runner/Group/Draft.pm` -> Group draft moved out of `Plan::Draft`.
- [ ] `NEW FILE` -> `lib/AAPP/Runner/Group/Start.pm` -> Group start moved out of `Plan::Start`.
- [ ] `NEW FILE` -> `lib/AAPP/Runner/Group/Done.pm` -> Group done moved out of `Plan::Done`.
- [ ] `NEW FILE` -> `lib/docs/verbs/group.md` -> Author comprehensive contract for the `group` noun.
- [ ] `NEW FILE` -> `t/verb/group.t` -> Unit and integration tests for `aapp group` commands.
- [ ] `lib/verbs.tsv` -> Register `group` verb and contract path.
- [ ] `templates/group-template.md` -> Add `<!-- AAPP-GROUP-SPEC:END -->` delimiter; its comment names the `aapp group` commands.
- [ ] `templates/skills/aapp-done/SKILL.md` -> `aapp group done <gid>` replaces `aapp done <group>`.
- [ ] `templates/AGENTS.md` -> Update group reading and pipeline commands.
- [ ] `templates/skills/aapp-start/SKILL.md` -> Update member start workflow to recommend `aapp group spec`.
- [ ] `aapp` -> Ensure primary CLI dispatcher routes `group` noun cleanly.
- [ ] `lib/AAPP/Plan.pm` -> Use `AAPP::Doc::Group` in `group_start`, `group_done`, `members_of`, `set_member`; keep shared group primitives for `Group::*`; `join_*` helpers renamed `member_*`; `plan_restore` without a group.
- [ ] `lib/AAPP/Hook.pm` -> Register `pre-group` and `post-group` in the event catalog.
- [ ] `lib/AAPP/Runner/Plan.pm` -> Remove `join`, `leave` from `@WORDS` (moved to `Group`).
- [ ] `lib/AAPP/Runner/Status.pm` -> Point group approval hint at `aapp group ledger <id>` (instead of `aapp plan amend group <id> status`).
- [ ] `lib/docs/verbs/status.md` -> Update `aapp plan amend group <id> status` / `approve` hints to `aapp group`.
- [ ] `t/verb/commit.t` -> Update `plan amend group` call to `aapp group`.
- [ ] `t/verb/status.t` -> Update group approval hint assertion to `aapp group`.
- [ ] `t/actions/E0.pm` -> Update `plan amend group` call to `aapp group`.
- [ ] `t/actions/E4.pm` -> Update `plan join` call to `aapp group add`.
- [ ] `t/actions/E6.pm` -> Update `plan amend group` calls to `aapp group`.
- [ ] `lib/AAPP/Runner/Plan/Amend.pm` -> Remove group-scope ledger subcommands (moved to `Group::*`).
- [ ] `lib/AAPP/Runner/Plan/Draft.pm` -> Remove group-plan drafting (moved to `Group::Draft`) and `group <id> [why …]` (a new member is `draft` then `group add`).
- [ ] `lib/AAPP/Runner/Plan/Restore.pm` -> Remove `group <gid> | group none`; a restored plan comes back bare.
- [ ] `t/verb/plan_restore.t` -> Restore cases without `group`; a restored member comes back bare.
- [ ] `t/actions/E1.pm` -> `draft … group <id>` becomes `draft` then `group add`; the `why` case moves to `t/verb/group.t`.
- [ ] `t/core/integrate.t` -> `start <group>` becomes `group start`.
- [ ] `lib/AAPP/Runner/Plan/Start.pm` -> Remove group-plan start branch (moved to `Group::Start`).
- [ ] `lib/AAPP/Runner/Plan/FreezeStart.pm` -> Remove `is_group_plan` / `group_start` branch (moved to `Group::Start`).
- [ ] `lib/AAPP/Runner/Plan/Done.pm` -> Remove group-plan done branch (moved to `Group::Done`).
- [ ] `lib/AAPP/Runner/Plan/Join.pm` -> Delete (moved to `Group::Add`).
- [ ] `lib/AAPP/Runner/Plan/Leave.pm` -> Delete (moved to `Group::Remove`).
- [ ] `t/verb/plan/amend.t` -> Move group amendment tests to `t/verb/group.t`.
- [ ] `t/verb/plan/draft.t` -> Move group draft tests to `t/verb/group.t`.
- [ ] `t/verb/plan/start.t` -> Move group start tests to `t/verb/group.t`.
- [ ] `t/verb/plan/done.t` -> Move group done tests to `t/verb/group.t`.
- [ ] `t/verb/plan/join.t` -> Move to `t/verb/group.t`.
- [ ] `t/verb/plan/leave.t` -> Move to `t/verb/group.t`.
- [ ] `lib/AAPP/Hooks/PreCommit.pm` -> Allow `<!-- AAPP-GROUP-SPEC:END -->` delimiter in `_lock_group_fences`.
- [ ] `lib/docs/verbs/plan.md` -> Update plan documentation cross-referencing group noun.
- [ ] `lib/AAPP/Runner/Plan/Commit.pm` -> `locked_change` lets a group plan's `Members & Order` section change (#220).
- [ ] `t/verb/plan/commit.t` -> An in-development group's member order commits; its §2 is still refused (#220).
- [ ] `CHEATSHEET.md` -> Add cheatsheet section for `aapp group`.
- [ ] `ARCHITECTURE.md` -> The `group` noun, `AAPP::Doc::Group`, the spec delimiter; `Plan/Join.pm` and `Plan/Leave.pm` gone.
- [ ] `.agents/CODEMAP.md` -> Owners of `lib/AAPP/Doc/Group.pm`, `lib/AAPP/Runner/Group.pm` and `lib/AAPP/Runner/Group/<Word>.pm`.

### 🛑 Out of Bounds (Do Not Touch)
- [ ] `lib/AAPP/Hooks/WriteGuard.pm` -> Write guard remains untouched.
- [ ] `lib/AAPP/State.pm` -> State claims checking remains untouched.
- [ ] `lib/AAPP/Runner/Commit.pm` -> Commit engine remains untouched.

---

## ❓ 5. Open Questions (Optional / Gate)
* [x] **Question 1 (Bare Invocation):** Bare `aapp group <group-id>` renders the Member Execution Pipeline board, displaying the ordered member sequence with order index, text-parsed statuses, member descriptions, worktree/commit tails, and progress metrics. `aapp group spec <group-id>` is preserved as the dedicated architectural specification projection command. Decided 2026-11-12.
* [x] **Question 2 (Archived Scope):** `aapp group list` scans `.plans/current/` by default. `aapp group list all` searches `.plans/current/`, `.plans/done/`, and all release bundles (`.plans/release/*/plans/`), tagging bundled releases (e.g. `[v0.9.0]`). Decided 2026-11-12.
* [x] **Question 3 (Pipeline Positioning):** `aapp group add` and `aapp group order` manage Section 3 (`## 3. Members & Order`) and the `* **Members:**` header atomically via `AAPP::Doc::Group`, supporting `before <id>`, `after <id>`, `top`, and `last` positioning. Decided 2026-11-12.
* [x] **Question 4 (Slicing fallback):** Clean break — drop the slicing fallback, add `<!-- AAPP-GROUP-SPEC:END -->` to existing active group plans once, and remove group commands from `aapp plan`. Decided 2026-11-19.

---

## 📦 6. Change Log & Refinement History
* **2026-11-19:** A plan of its own, outside P-111: no requests to P-111; `ARCHITECTURE.md` and `.agents/CODEMAP.md` are its Target Files (Task 3.5); the template's reading note points at the spec.
* **2026-11-19:** `group add <gid> <pid> <position> "<text>"` is the one way into a group, all required; `draft … group <id>`, `restore … group` and the `why` keyword leave; `join_*` helpers become `member_*`; `post-draft` loses its group fields, `post-group` for `add` carries them; group commits are `group(<event>):`; requests to P-111 first (Phase 0).
* **2026-11-16:** Nested fences: a fence closes only on a backtick line at least as long as its opener.
* **2026-11-16:** The group kind is `AAPP::Doc::Group` on P-163's `AAPP::Doc`: kind from the title, P-163's head block model and line classes, fixed forms by `index`/`substr`, a block order check for groups; Q4 on the slicing fallback.
* **2026-11-12:** Plan refined: adopted strict kit-wide command grammar standard (aapp <noun> <action> <target> [<keyword> <value>]... ["free text"]), moving free text to the end across all group commands.
* **2026-11-12:** Plan refined: added positional `aapp group add`, `aapp group order`, `aapp group next`, and `aapp group check`; explicitly declared `NEW FILE` targets, `lib/verbs.tsv`, and `lib/AAPP/Hooks/PreCommit.pm` delimiter allowance.
* **2026-11-12:** Plan refined: added member order index and description paragraph to member pipeline record; introduced modular chapter reader/writer (`GroupDoc.pm`) for high text plasticity.
* **2026-11-12:** Plan refined: established bare `aapp group <group-id>` Member Execution Pipeline board with text-based status parsing and tails; resolved Q1 and Q2.
* **2026-11-12:** Expanded from single-purpose extraction to comprehensive `aapp group` noun, introducing `spec`, `info`, `ledger`, and streamlined amendment/membership delegations.
* **2026-11-11:** Initial draft: established context delimiter concept and CLI projection.
