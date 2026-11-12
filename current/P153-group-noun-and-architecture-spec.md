# 🗺️ Plan P-153: Group Noun & Architecture Specification Projection
* **Created:** 2026-11-11 | **Last Refined:** 2026-11-12
* **Target Issue / Milestone:** none
* **Plan ID:** P-153
* **Changelog:** Added: aapp group noun with pipeline board, ordering, chapter parser, spec projection, and kit-wide CLI grammar matrix
* **Commit Mode:** microcommits
* **Changelog Mode:** plan
<!-- The plan's single CHANGELOG.md entry: `<Added|Changed|Fixed>: <one line>`. `aapp draft` pre-fills it
     from the title; reword it and pick the section while refining. `aapp commit` writes it into
     CHANGELOG.md on the plan's first code commit; `aapp freeze` refuses a missing or malformed field. -->
* **Status:** 🟣 Under Review
* **Base:** none
* **Group:** P-111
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
Groups coordinate multi-plan initiatives across concurrent branches and worktrees. Following P-130's clean break, groups embed their `## 📋 Amendments Ledger` directly into `P<group>-<slug>.md`, successfully retiring phantom worktrees and pseudo-plans.

However, in large initiatives (such as P-111 with 140+ amendment rows and dozens of decisions), managing and reading groups currently suffers from four systemic deficiencies:
1. **Context Window Contamination**: When an agent begins or resumes work on a member plan, protocol requires reading the group's architectural contract: §1 Goal, §2 Shared Decisions, and `## Architecture & Codemap`. Because the group file contains both the immutable architectural specification and the dynamic file-lease ledger, agents currently ingest hundreds of lines of closed historical scope requests (`R<n>`), wasting token budget and risking distraction on irrelevant transaction history.
2. **Missing Pipeline Visibility & Manual Order Surgery**: Understanding where a group stands requires tedious manual surgery: scanning `* **Members:**` or §3, cross-referencing `.plans/current/` for active worktrees, and checking `.plans/done/` or release bundles for completed members. Furthermore, adding a member (`plan join`) only tacks the ID onto the header, leaving Section 3 (`## 3. Members & Order`) to be maintained by hand.
3. **Monolithic Document Slicing**: Group plans are currently manipulated via ad-hoc, brittle regexes across various tools. A modular chapter parser/writer model provides high text plasticity, allowing distinct sections (Goal, Decisions, Members, Codemap, Ledger) to be parsed, edited, or projected independently.
4. **Scattered CLI Ergonomics**: Group-specific operations are nested deep under `aapp plan` (e.g. `aapp plan amend group <gid> request ...`, `aapp plan join <plan-id> <gid>`, `aapp draft <slug> group <gid>`).
5. **Irregular CLI Grammar Across Subsystems**: Across the kit, command parameters follow inconsistent sequencing. Free text appears in different slots (sometimes first, middle, or last), keywords compete with free text (e.g. `aapp pause <reason>` vs `aapp pause status`), actions sometimes follow IDs (`aapp issue fix <num> abort`), and positional parameters create rigid slot dependencies (`aapp issue log <sev> <type> "<symptom>"`).

**Goal:** Establish an explicit context delimiter, a modular chapter parser/writer model, elevate group operations into a first-class `aapp group` CLI noun, and codify the kit-wide unified command grammar:
1. **The Delimiter Boundary**: Introduce `<!-- AAPP-GROUP-SPEC:END -->` in `templates/group-template.md` immediately following `## Architecture & Codemap`. Everything above is the immutable architectural specification; everything below is execution tracking and ledger accounting.
2. **Modular Chapter Reader & Writer (`GroupDoc.pm`)**: Implement a structured document model for group plans that decomposes the markdown blueprint into distinct chapters (Header, Goal, Shared Decisions, Members & Order, Architecture & Codemap, Blast Radius, Open Questions, Ledger, Change Log), each with its own parser/writer.
3. **Pipeline Order Management**: Support deterministic positioning and descriptions when adding or reordering members (`aapp group add ... [before <id> | after <id>] [desc "<text>"]`, `aapp group order ...`), automatically synchronizing both header `* **Members:**` and Section 3.
4. **First-Class `aapp group` Noun**: Introduce `lib/AAPP/Runner/Group.pm` providing:
   - **`aapp group <group-id>` (or `info <group-id>`)**: Resolves the member sequence, reads member position and descriptions from §3, looks up each member across `current/`, `done/`, and release bundles, and renders the live **Member Execution Pipeline** board with progress statistics.
   - **`aapp group next <group-id>`**: Identifies the next eligible unstarted/unblocked member in the pipeline.
   - **`aapp group check <group-id>`**: Validates group integrity (synchronization between header and §3, orphan members, dangling ledger claims).
   - **`aapp group spec <group-id> [json]`**: Extracts and projects the target specification (§1, §2, Members, and Codemap fences up to the delimiter) along with active `Decisions` (`D<k>`), completely suppressing `### Scope Requests` (`R<n>`).
   - **`aapp group list [all]`**: Lists active groups in `.plans/current/` (with `--all`, includes `.plans/done/` and release archives `release/*/plans`).
   - **`aapp group ledger <group-id> [json]`**: Inspects the amendments ledger.
   - **Streamlined Amendments**: `aapp group request`, `approve`, `refuse`, `decision`.
   - **Streamlined Membership & Lifecycle**: `aapp group add`, `remove`, `order`, `draft`, `start`, `done`.
5. **Agent Protocol Sync**: Update `templates/AGENTS.md` and `.agents/skills/aapp-start/SKILL.md` to instruct member agents to read target group architecture via `aapp group spec <group-id>` or strictly up to `<!-- AAPP-GROUP-SPEC:END -->`.
6. **Kit-Wide CLI Grammar Alignment**: Catalog and establish the kit-wide unified command grammar standard (`aapp <noun> <action> <target> [<keyword> <value>]... ["free text"]`), eliminating positional collisions, keyword ambiguities, and irregular word ordering across all CLI subsystems.

---

## 2. Technical Blueprint

### 2.0 Command Architecture (`lib/AAPP/Runner/Group.pm`)
The `group` noun is registered as a primary CLI dispatcher in `aapp` alongside `plan` and `issue`, cataloged in `lib/verbs.tsv`.

#### 📐 Strict CLI Grammar Invariant
Group commands strictly follow the kit-wide unified command grammar:
```text
aapp <noun> <action> <target> [<keyword> <value>]... ["free text"]
```
- **Action follows noun**: `group <action>` immediately identifies the operation.
- **Target follows action**: `<group-id>` (with secondary target `<pid>` or request `<n>` where applicable).
- **Options and keyword/value pairs**: Parsed in any order (e.g. `file <path>`, `for <owner>`, `land now`, `before <id>`, `desc "<text>"`).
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
aapp group add <gid> <pid> [before <id> | after <id> | top | last] [desc "<text>"] [why "<text>"]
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

### 2.2 Modular Chapter Parser & Writer (`AAPP::Plan::GroupDoc`)
To replace monolithic document regexes with high text plasticity, group plans are handled via a modular chapter architecture (`lib/AAPP/Plan/GroupDoc.pm`):
- Decomposes a group blueprint into addressable chapters:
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
  - `add_member($pid, %opts)`: Inserts member into §3 with optional position (`before`, `after`, `top`, `last`) and description paragraph, then calls `sync_members()`.
  - `reorder_member($pid, %opts)`: Moves an existing member to a new position in §3 and renumbers sequence.

### 2.3 Member Execution Pipeline Board (`aapp group <group-id>`)
When invoked as `aapp group <group-id>` or `aapp group info <group-id>`:
1. **Pipeline & Roster Extraction**:
   - Parses the member sequence and descriptions from `## 3. Members & Order` and the `* **Members:**` header via `GroupDoc`.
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
   - Formats the member pipeline table ordered by `order`. With `--verbose` / `-v`, includes the member description paragraph.
   - Concludes with `➡️  Next in pipeline:` pointing to the first unstarted member.

### 2.4 Group Integrity Audit (`aapp group check <group-id>`)
A diagnostic check that verifies:
1. **Member Synchronization**: Header `* **Members:**` matches `## 3. Members & Order` one-to-one in sequence and count.
2. **Orphan Detection**: Scans `.plans/current/*.md` to ensure any plan claiming `* **Group:** <id>` is present in the group's roster, and every member points back to the group.
3. **Lease Cleanliness**: Audits `## 📋 Amendments Ledger` to ensure no archived member left dangling uncommitted file leases.
4. **Pre-Done Readiness**: Checks if all members are `✅ Done` and whether target architecture fences match upstream cleanly.

### 2.5 Specification Projection (`aapp group spec <group-id>`)
1. **Target Slicing**:
   - Reads content from line 1 up to `<!-- AAPP-GROUP-SPEC:END -->` (with fallback to slicing before `## 💥 4.` / `## 📋 Amendments Ledger` if the delimiter is missing).
2. **Decision Appending**:
   - Reads `### Decisions` from `## 📋 Amendments Ledger` using `AAPP::State::amend_decisions($file)`.
   - Appends an `## Approved Decisions` section with the `- **D<k>** ...` lines.
   - **Strictly suppresses**: `### Scope Requests` (`R<n>` file lease transaction rows) and the Change Log.
3. **Structured JSON Mode (`json`)**:
   Outputs a compact, machine-readable envelope with `goal`, `shared_decisions`, `members`, `architecture_and_codemap`, and `decisions`.

### 2.6 Group Listing (`aapp group list [all]`)
- **`aapp group list` (Default)**: Scans `.plans/current/*.md` and lists all active groups, showing lifecycle status and member progress.
- **`aapp group list all` (or `--all`)**: Searches `.plans/current/`, `.plans/done/`, and all release bundles (`.plans/release/*/plans/`), displaying archived and released groups with their release tags.

### 2.7 Subsystem Delegations
`AAPP::Runner::Group` delegates operational tasks directly to tested Perl runners:
- `request`, `approve`, `refuse`, `decision`, `ledger` -> delegates to `AAPP::Runner::Plan::Amend`. For `request`, `Runner::Group` normalizes the free-text-last CLI syntax (`group request <gid> file <path> ... "<why>"`) before delegating.
- `add`, `remove`, `order` -> delegates to `AAPP::Runner::Plan::Join` & `GroupDoc`.
- `draft` -> delegates to `AAPP::Runner::Plan::Draft`.
- `start` -> delegates to `AAPP::Runner::Plan::Start`.
- `done` -> delegates to `AAPP::Runner::Plan::Done`.

### 2.8 Guideline & Agent Protocol Sync
1. **`templates/AGENTS.md`**: Update Section "Plan groups":
   - Replace *"read its §1 Goal, §2 Shared Decisions and `## Architecture & Codemap`"* with:
     *"Use `aapp group spec <group-id>` to inspect the target architecture, or read `.plans/current/P<group>-<slug>.md` strictly up to `<!-- AAPP-GROUP-SPEC:END -->`. Run `aapp group <group-id>` to inspect the group pipeline."*
2. **`.agents/skills/aapp-start/SKILL.md`**:
   - Instruct member agents to run `aapp group spec <group-id>` immediately upon start/resume.

### 2.9 Kit-Wide CLI Grammar Correction Matrix
To eliminate CLI confusion and irregular parameter ordering across the kit, all commands conform to a single deterministic grammar:
```text
aapp <noun> <action> <target> [<keyword> <value>]... ["free text"]
```
- **Rule 1 (Action strictly follows Noun)**: The action subcommand immediately identifies the operational intent without intermediate helper words (e.g. `issue abort <num>` instead of `issue fix <num> abort`).
- **Rule 2 (Target strictly follows Action)**: The subject of the operation (`<id>`, `<num>`, `<slug>`, `<path>`) directly follows the action verb.
- **Rule 3 (Options and keywords anywhere)**: Flag options and `keyword value` pairs are order-independent.
- **Rule 4 (Free text strictly last)**: Bare positional free text (commit messages, reasons, lease rationales, symptoms, titles) is placed strictly at the end of the argument string, preventing collisions between positional strings and subsequent keywords or subcommands.

#### Comparative Grammar Matrix

| Domain | Current Command | Corrected Unified Command | Grammar Defect & Correction |
| :--- | :--- | :--- | :--- |
| **Group Leases** | `aapp group request <gid> "<why>" file <path> [for <owner>]` | `aapp group request <gid> file <path> [for <owner>] [land now] "<why>"` | **Free text in middle**: `"<why>"` separated target from options; moved strictly to end. |
| **Group Headings** | `aapp group request <gid> "<why>" heading "<heading>"` | `aapp group request <gid> heading "<heading>" "<why>"` | **Free text collision**: Heading string collided with rationale; `"<why>"` moved strictly to end. |
| **Group Refusals** | `aapp group refuse <gid> <n> "<reason>"` | `aapp group refuse <gid> <n> "<reason>"` | **Conforms**: Target `<gid>`, item `<n>`, free text reason last. |
| **Group Decisions** | `aapp group decision <gid> <n> "<reason>"` | `aapp group decision <gid> <n> "<reason>"` | **Conforms**: Target `<gid>`, item `<n>`, free text decision reason last. |
| **Group Membership** | `aapp plan join <pid> <gid> [why "<text>"]` | `aapp group add <gid> <pid> [before <id> \| after <id> \| top \| last] [desc "<text>"] [why "<text>"]` | **Scattered noun**: Group membership moved from `plan join` to primary `group` noun with positional ordering. |
| **Group Ordering** | *(manual surgery in §3)* | `aapp group order <gid> <pid> (before <id> \| after <id> \| top \| last)` | **Missing verb**: Reordering members previously required manual file editing; codified into dedicated action. |
| **Group Next** | *(manual scan)* | `aapp group next <gid>` | **Missing verb**: Next actionable unblocked member queried deterministically. |
| **Group Integrity** | *(manual audit)* | `aapp group check <gid>` | **Missing verb**: Lints header vs §3 synchronization, orphan claims, and dangling leases. |
| **Issue Fix Abort** | `aapp issue fix <num> abort` | `aapp issue abort <num>` | **Inverted action & redundancy**: `abort` was trailing behind `<num>` under redundant `fix`. Restored to `<noun> <action> <target>`. |
| **Issue Withdrawal** | `aapp issue abort <num>` *(archived issue)* | `aapp issue withdraw <num> ["<reason>"]` | **Ambiguous dual semantics**: Clarified `abort` (drops open fix, keeps issue queued) vs `withdraw` (retires/archives issue). |
| **Issue Logging** | `aapp issue log <sev> <type> "<symptom>" [file <path>]... [note "<text>"]` | `aapp issue log [sev <sev>] [type <type>] [file <path>]... [note "<text>"] "<symptom>"` | **Rigid positional chain**: `<sev>` and `<type>` slots preceded free text; made keyword-optional with symptom strictly last. |
| **Issue Hotfix** | `aapp issue hotfix "<text>" [plan] [file <path>]...` | `aapp issue hotfix [plan] [file <path>]... "<text>"` | **Free text first**: Symptom string preceded options; moved strictly to end. |
| **Issue Closing** | `aapp issue close <num> [why "<text>"]` | `aapp issue close <num> ["<why>"]` | **Conforms**: Target `<num>`, free text reason optionally bare at end. |
| **Issue Queueing** | `aapp issue queue <num> [urgent \| normal \| low \| top \| before <id> \| remove]` | `aapp issue queue <num> [urgent \| normal \| low \| top \| before <id> \| remove]` | **Conforms**: Target `<num>`, options follow. |
| **Issue Notes** | `aapp issue note <num> "<text>"` | `aapp issue note <num> "<text>"` | **Conforms**: Target `<num>`, free text note last. |
| **Plan Drafting** | `aapp draft <slug> [issue <num>] [group <gid>] [why "<text>"]` | `aapp plan draft <slug> [issue <num>] [group <gid>] [why "<text>"]` | **Noun elevation**: Consolidated standalone lifecycle verb under `plan` noun hierarchy (`aapp plan draft`). |
| **Plan Abort** | `aapp plan abort <id> [reason "<text>"] [force] [keep-branch]` | `aapp plan abort <id> [force] [force-cleanup] [keep-branch] [confirm] ["<reason>"]` | **Keyword vs bare text**: Allows bare free text reason strictly at end without requiring `reason` keyword. |
| **Plan Restore** | `aapp plan restore <id> [group <gid>] [reason "<text>"]` | `aapp plan restore <id> [group <gid>] ["<reason>"]` | **Free text last**: Allows bare free text reason strictly at end. |
| **Plan Commit** | `aapp plan commit <id> "<what changed>"` | `aapp plan commit <id> "<what changed>"` | **Conforms**: Target `<id>`, free text message last. |
| **Plan Closes** | `aapp plan closes add <id> <num>` | `aapp plan closes <id> (add \| remove) <num>` | **Target placement**: Target `<id>` moved before action token. |
| **Code Commit** | `aapp commit "<msg>" [agent <A>] [note "<text>"]` / `aapp commit amendment <n> "<msg>"` | `aapp commit [amendment <n>] [agent <A>] [vendor <V>] [model <M>] [note "<text>"] "<msg>"` | **Variable text position**: Message slot varied between index 0 and 2; free text `"<msg>"` placed strictly at end. |
| **Pickup Add** | `aapp pickup add "<title>: <text>" [cat <category>]` | `aapp pickup add [cat <category>] "<title>: <text>"` | **Free text before options**: Category option previously followed message; options moved before free text. |
| **Pickup Edit** | `aapp pickup edit <id> "<title>: <text>"` | `aapp pickup edit <id> [cat <category>] "<title>: <text>"` | **Conforms**: Target `<id>`, options, free text last. |
| **Pause Circuit** | `aapp pause "<reason>"` vs `aapp pause status` | `aapp pause hold ["<reason>"]` / `aapp pause status` / `aapp pause resume` | **Keyword/subcommand collision**: Bare reason `"status"` collided with status subcommand; disambiguated with explicit `hold`. |
| **Review Finding** | `aapp review flag <id> file <path> line <n> "<finding>"` | `aapp review flag <id> file <path> line <n> "<finding>"` | **Conforms**: Target `<id>`, keywords, free text finding last. |
| **Review Fix** | `aapp review fix <id> <n> "<fix>"` | `aapp review fix <id> <n> "<fix>"` | **Conforms**: Target `<id>`, item `<n>`, free text fix last. |

### 🔄 Migration & Compatibility Strategy
- **Compatibility Mode**: `Backwards Compatible`
- **Fallback Inventory**:
  - Legacy `aapp plan amend group ...` and `aapp plan join ...` remain fully operational. `aapp group ...` provides the idiomatic, concise syntax.
  - Slicing fallback: If an older group plan lacks `<!-- AAPP-GROUP-SPEC:END -->`, the parser slices cleanly before `## 💥 4. Blast Radius` or `## 📋 Amendments Ledger`.

---

## 🔨 3. Implementation Steps & Execution Checklist

### Phase 1: Delimiter & Modular Chapter Model
- [ ] Task 1.1: Insert `<!-- AAPP-GROUP-SPEC:END -->` in `templates/group-template.md` immediately following `## Architecture & Codemap`.
- [ ] Task 1.2: Implement `lib/AAPP/Plan/GroupDoc.pm` (`NEW FILE`) providing chapter-based parsing/writing for group blueprints and specification projection up to the delimiter.
- [ ] Task 1.3: Update `lib/AAPP/Hooks/PreCommit.pm` line 205 to recognize `<!-- AAPP-GROUP-SPEC:END -->`.

### Phase 2: Pipeline Order & Group Runner
- [ ] Task 2.1: Implement `lib/AAPP/Runner/Group.pm` (`NEW FILE`) with default `aapp group <group-id>` Member Execution Pipeline board (parsing member sequence, order index, text-based status parsing, paragraph descriptions, tail formatting with worktrees/SHAs, and progress metrics).
- [ ] Task 2.2: Implement positional `aapp group add` and `aapp group order` in `AAPP::Runner::Plan::Join` and `GroupDoc.pm` to update both header `* **Members:**` and Section 3.
- [ ] Task 2.3: Implement `aapp group next` and `aapp group check` for pipeline guidance and integrity auditing.
- [ ] Task 2.4: Implement `spec <group-id> [json]` and `list [all]` (scanning `current/`, `done/`, and `release/*/plans`).
- [ ] Task 2.5: Add delegation in `AAPP::Runner::Group` for amendments (`ledger`, `request`, `approve`, `refuse`, `decision`) and lifecycle (`draft`, `start`, `done`).
- [ ] Task 2.6: Wire the `group` noun into `aapp` executable dispatcher (`case "$CMD"`).

### Phase 3: Guidelines, Registry & Contracts
- [ ] Task 3.1: Register `group` in `lib/verbs.tsv`.
- [ ] Task 3.2: Author comprehensive contract in `lib/docs/verbs/group.md` (`NEW FILE`) and add cheatsheet entries in `CHEATSHEET.md`.
- [ ] Task 3.3: Update `lib/docs/verbs/plan.md` cross-referencing group noun.
- [ ] Task 3.4: Update `templates/AGENTS.md` and `.agents/skills/aapp-start/SKILL.md` with bounded group reading and pipeline instructions.
- [ ] Task 3.5: Author comprehensive CLI grammar specification in `lib/docs/core/cli-grammar.md` (`NEW FILE`) detailing the unified grammar rules, sub-parser patterns, and comparative command matrix.

### Phase 4: Automated Verification
- [ ] Task 4.1: Author unit test `t/verb/group.t` (`NEW FILE`) covering `group <group-id>` pipeline board, text status parsing, description inclusion, `group add` positioning, `group order`, `group next`, `group check`, `group spec`, delimiter slicing, R-line suppression, D-line inclusion, JSON output, `group list all`, and subcommand delegations.
- [ ] Task 4.2: Verify `./aapp test strict quiet` passes.

---

## 💥 4. Blast Radius & System Boundaries

### 📂 Target Files (Modifications & Additions)
- [ ] `NEW FILE` -> `lib/AAPP/Plan/GroupDoc.pm` -> Modular chapter parser and writer for group blueprints.
- [ ] `NEW FILE` -> `lib/AAPP/Runner/Group.pm` -> Implement `AAPP::Runner::Group` pipeline board, spec extractor, list, order, check, next, and delegations.
- [ ] `NEW FILE` -> `lib/docs/verbs/group.md` -> Author comprehensive contract for the `group` noun.
- [ ] `NEW FILE` -> `lib/docs/core/cli-grammar.md` -> Kit-wide CLI grammar standard specification and migration reference.
- [ ] `NEW FILE` -> `t/verb/group.t` -> Unit and integration tests for `aapp group` commands.
- [ ] `lib/verbs.tsv` -> Register `group` verb and contract path.
- [ ] `templates/group-template.md` -> Add `<!-- AAPP-GROUP-SPEC:END -->` delimiter.
- [ ] `templates/AGENTS.md` -> Update group reading and pipeline commands.
- [ ] `.agents/skills/aapp-start/SKILL.md` -> Update member start workflow to recommend `aapp group spec`.
- [ ] `aapp` -> Ensure primary CLI dispatcher routes `group` noun cleanly.
- [ ] `lib/AAPP/Plan.pm` -> Add integration with GroupDoc chapter parser.
- [ ] `lib/AAPP/Runner/Plan/Join.pm` -> Positional member addition and reordering in header and Section 3.
- [ ] `lib/AAPP/Hooks/PreCommit.pm` -> Allow `<!-- AAPP-GROUP-SPEC:END -->` delimiter in `_lock_group_fences`.
- [ ] `lib/docs/verbs/plan.md` -> Update plan documentation cross-referencing group noun.
- [ ] `CHEATSHEET.md` -> Add cheatsheet section for `aapp group`.

### 🛑 Out of Bounds (Do Not Touch)
- [ ] `lib/AAPP/Hooks/WriteGuard.pm` -> Write guard remains untouched.
- [ ] `lib/AAPP/State.pm` -> State claims checking remains untouched.
- [ ] `lib/AAPP/Runner/Commit.pm` -> Commit engine remains untouched.

---

## ❓ 5. Open Questions (Optional / Gate)
* [x] **Question 1 (Bare Invocation):** Bare `aapp group <group-id>` renders the Member Execution Pipeline board, displaying the ordered member sequence with order index, text-parsed statuses, member descriptions, worktree/commit tails, and progress metrics. `aapp group spec <group-id>` is preserved as the dedicated architectural specification projection command. Decided 2026-11-12.
* [x] **Question 2 (Archived Scope):** `aapp group list` scans `.plans/current/` by default. `aapp group list all` searches `.plans/current/`, `.plans/done/`, and all release bundles (`.plans/release/*/plans/`), tagging bundled releases (e.g. `[v0.9.0]`). Decided 2026-11-12.
* [x] **Question 3 (Pipeline Positioning):** `aapp group add` and `aapp group order` manage Section 3 (`## 3. Members & Order`) and the `* **Members:**` header atomically via `GroupDoc.pm`, supporting `before <id>`, `after <id>`, `top`, and `last` positioning. Decided 2026-11-12.

---

## 📦 6. Change Log & Refinement History
* **2026-11-12:** Plan refined: added comprehensive kit-wide CLI grammar correction matrix across all command domains, addressing parameter ordering, free-text placement, and subcommand collisions.
* **2026-11-12:** Plan refined: adopted strict kit-wide command grammar standard (aapp <noun> <action> <target> [<keyword> <value>]... ["free text"]), moving free text to the end across all group commands.
* **2026-11-12:** Plan refined: added positional `aapp group add`, `aapp group order`, `aapp group next`, and `aapp group check`; explicitly declared `NEW FILE` targets, `lib/verbs.tsv`, and `lib/AAPP/Hooks/PreCommit.pm` delimiter allowance.
* **2026-11-12:** Plan refined: added member order index and description paragraph to member pipeline record; introduced modular chapter reader/writer (`GroupDoc.pm`) for high text plasticity.
* **2026-11-12:** Plan refined: established bare `aapp group <group-id>` Member Execution Pipeline board with text-based status parsing and tails; resolved Q1 and Q2.
* **2026-11-12:** Expanded from single-purpose extraction to comprehensive `aapp group` noun, introducing `spec`, `info`, `ledger`, and streamlined amendment/membership delegations.
* **2026-11-11:** Initial draft: established context delimiter concept and CLI projection.
