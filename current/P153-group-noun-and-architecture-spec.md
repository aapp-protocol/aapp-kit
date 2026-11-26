# 🗺️ Plan P-153: Group Noun & Architecture Specification Projection
* **Created:** 2026-11-11 | **Last Refined:** 2026-11-25
* **Target Issue / Milestone:** none
* **Plan ID:** P-153
* **Changelog:** Added: aapp group noun with pipeline board, ordering, check audit, chapter parser, and spec projection
* **Commit Mode:** microcommits
* **Changelog Mode:** plan
* **Status:** ⚡ In Development
* **Also Closes:** #220
* **Base:** `56591719` (feature/cli-grammar-standardization)
* **Worktree:** .workspace/P153 (plan/P153-group-noun-and-architecture-spec)
* **Group:** P-204
* **Commits:** `232eec19`, `c0ed4d4d`, `54d6cf29`, `c874b22e`, `2d2f35ad`, `24bc6df1`, `9c135ac9`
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
Groups coordinate multi-plan initiatives across concurrent branches and worktrees. Following P-130's clean break, groups embed their `## 📋 Amendments Ledger` directly into `P<group>-<slug>.md`, successfully retiring phantom worktrees and pseudo-plans.

However, in large initiatives (such as P-111 with 140+ amendment rows and dozens of decisions), managing and reading groups currently suffers from four systemic deficiencies:
1. **Context Window Contamination**: When an agent begins or resumes work on a member plan, protocol requires reading the group's architectural contract: §1 Goal, §2 Shared Decisions, and `## Architecture & Codemap`. Because the group file contains both the immutable architectural specification and the dynamic file-lease ledger, agents currently ingest hundreds of lines of closed historical scope requests (`R<n>`), wasting token budget and risking distraction on irrelevant transaction history.
2. **Missing Pipeline Visibility & Manual Order Surgery**: Understanding where a group stands requires tedious manual surgery: scanning `* **Members:**` or §3, cross-referencing `.plans/current/` for active worktrees, and checking `.plans/done/` or release bundles for completed members. Furthermore, adding a member (`plan join`) only tacks the ID onto the header, leaving Section 3 (`## 3. Members & Order`) to be maintained by hand.
3. **Monolithic Document Slicing**: Group plans are currently manipulated via ad-hoc, brittle regexes across various tools. A modular chapter parser/writer model provides high text plasticity, allowing distinct sections (Goal, Decisions, Members, Codemap, Ledger) to be parsed, edited, or projected independently.
4. **Scattered CLI Ergonomics**: Group-specific operations are nested deep under `aapp plan` (e.g. `aapp plan amend group <gid> request ...`, `aapp plan join <plan-id> <gid>`, `aapp draft <slug> group <gid>`).

**Goal:** Establish an explicit context delimiter, a modular chapter parser/writer model, and elevate group operations into a first-class `aapp group` CLI noun:
1. **The Delimiter Boundary**: Introduce `<!-- AAPP-GROUP-SPEC:END -->` in `templates/documents/group-template.md` immediately following `## Architecture & Codemap`. Everything above is the immutable architectural specification; everything below is execution tracking and ledger accounting.
2. **Modular Chapter Reader & Writer (`AAPP::Doc::Group`)**: Implement the group kind on P-163's `AAPP::Doc`, a structured document model for group plans that decomposes the markdown blueprint into distinct chapters (Header, Goal, Shared Decisions, Members & Order, Architecture & Codemap, Blast Radius, Open Questions, Ledger, Change Log), each with its own parser/writer.
3. **Pipeline Order Management**: Support deterministic positioning and descriptions when adding or reordering members (`aapp group add <gid> <pid> <position> "<text>"`, `aapp group order ...`), automatically synchronizing both header `* **Members:**` and Section 3.
4. **First-Class `aapp group` Noun**: Introduce `lib/AAPP/Runner/Group.pm` providing:
   - **`aapp group <group-id>` (or `info <group-id>`)**: Resolves the member sequence, reads member position and descriptions from §3, looks up each member across `current/`, `done/`, and release bundles, and renders the live **Member Execution Pipeline** board with progress statistics.
   - **`aapp group next <group-id>`**: Identifies the next eligible unstarted/unblocked member in the pipeline.
   - **`aapp group check <group-id>`**: Validates group integrity (synchronization between header and §3, orphan members, dangling ledger claims).
   - **`aapp group spec <group-id> [json]`**: Extracts and projects the target specification (§1, §2, Members, and Codemap fences up to the delimiter) along with active `Decisions` (`D<k>`), completely suppressing `### Scope Requests` (`R<n>`).
   - **`aapp group list [all]`**: Lists active groups in `.plans/current/` (with `all`, includes `.plans/done/` and release archives `release/*/plans`).
   - **Amendments stay out of the noun**: requests, approvals, refusals, withdrawals, decisions and the ledger view are `aapp amend` (P-205).
   - **Streamlined Membership & Lifecycle**: `aapp group add`, `remove`, `order`, `draft`, `start`, `done`.
5. **Agent Protocol Sync**: Update `templates/seeds/AGENTS.md` and `templates/skills/aapp-start/SKILL.md` to instruct member agents to read target group architecture via `aapp group spec <group-id>` or strictly up to `<!-- AAPP-GROUP-SPEC:END -->`.

---

## 2. Technical Blueprint

### 2.0 Command Architecture (`lib/AAPP/Runner/Group.pm` & `lib/AAPP/Runner/Group/<Word>.pm`)
Following `P-111` §2's noun-first CLI architecture, `lib/AAPP/Runner/Group.pm` reads only its first parameter (`<word>`). For words without lifecycle events of their own (`info`, `next`, `check`, `spec`, `list`, `add`, `order`, `remove`), `Group.pm` fires `pre-group` (gate) before calling `AAPP::Runner::Group::<Word>->run(@rest)`, and fires `post-group` (observer) + `AAPP::Logger::log_event('group', $word, ...)` after — once at the noun layer, with zero per-word event boilerplate. `group draft`, `group start`, and `group done` keep their own lifecycle events (`post-draft`, `pre-start`/`on-start`/`post-start`, `pre-done`/`post-done`) per `P-111` §2. With no word (or a group ID directly), `Group.pm` delegates to `AAPP::Runner::Group::Info->run(@args)`. Each word module lives in `lib/AAPP/Runner/Group/<Word>.pm` with one public sub `run`, owning the group implementation moved out of `AAPP::Runner::Plan::*`. The `group` noun is cataloged in `lib/verbs.tsv`.

#### 📐 The grammar of P-204 §2
Every group word is built on P-156 from the start: it declares its spec (the allow-list), reads its arguments through `AAPP::Util::args_read` and returns `{ rc, message, data, notices }` to the renderer. `json` and `quiet` are the trailing flags, so no word has a `json` token of its own. The forms, in the help notation:

```text
# 1. Pipeline Status & Specification
aapp group [ info ] <gid> [ verbose ]     # Member Execution Pipeline board (default action)
aapp group next <gid>                     # Identity and status of next unstarted member
aapp group check <gid>                    # Lint group integrity: header vs §3, orphans, claims
aapp group spec <gid>                     # Specification up to the delimiter + D-lines
aapp group list [ all ]                   # Active groups (all adds done/ and release/*)

# 2. Pipeline Membership & Sequencing
aapp group add <gid> <pid> ( before <id> | after <id> | top | last ) "<text>"
aapp group order <gid> <pid> ( before <id> | after <id> | top | last )
aapp group remove <gid> <pid>

# 3. Lifecycle
aapp group draft <slug>                   # Draft a new group plan
aapp group start <gid> [ base <branch> ]  # Cut feature branch; zero worktrees
aapp group done <gid>                     # Verify members, apply codemaps, merge branch
```

Each word's result: `info` the member records of §2.3 as `data`; `next` the next member; `check` its findings; `spec` the projection (`goal`, `shared_decisions`, `members`, `architecture_and_codemap`, `decisions`); `list` the groups; `add`, `order`, `remove` the new §3 order; `draft`, `start`, `done` the group's file, branch and commit. `docs/reference/08-output-json.md` gains these documents.

### 2.1 The Delimiter Standard (`templates/documents/group-template.md`)
In `templates/documents/group-template.md`, the specification boundary is marked with an explicit HTML comment delimiter immediately after the `## Architecture & Codemap` section:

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
- No ledger words: the amendments ledger of every plan, group or lone, is `aapp amend` (P-205), landed before this plan; `Group::*` reads the ledger (`check`, `spec`) and never writes a request or decision.
- `Add`, `Remove`, `Order`: membership and §3 ordering move out of `AAPP::Runner::Plan::Join` / `Leave` into `Group::*` and `AAPP::Doc::Group`; `Join.pm` and `Leave.pm` are removed (`aapp group add` and `aapp group remove` replace `aapp plan join` and `aapp plan leave`).
- **One way into a group:** `aapp group add <gid> <pid> <position> "<text>"`, all four required, for an existing plan only (never a slug). The text is the member's `## 3. Members & Order` description: one line, no ` — `, refused before any write when missing. A new member is two commands, two decisions: `aapp draft <slug>` writes the plan, `aapp group add` places it. `plan draft` loses `group <id>` and `plan restore` loses `group <gid> | group none`: a restored plan comes back bare, whatever happened to its old group, and rejoins with `group add`.
- **Member helpers renamed (no `why`):** in `AAPP::Plan`, `join_why_check` → `member_desc_check` (the text given, one line, no ` — `, in every mode), `join_record` → `member_record` and `join_recorded` → `member_recorded` (a `strict` group in development: the text is also the ledger's `R<n> … new member …` line and goes to `verify_amendment`); called by `Group::Add` only.
- **Hook payloads:** `post-draft` and the `draft` log event lose `group`, `r_num` and `why` (a draft joins no group). `post-group` for `add` carries `group`, `plan_id`, `position`, `r_num` (empty unless recorded) and `text`.
- `Draft`, `Start`, `Done`: group plan drafting (bare `group`), feature-branch start (`FreezeStart.pm`'s group branch included), and group done (codemap application, P-205's `return_requests` before archiving, feature-branch merge) move out of `AAPP::Runner::Plan::Draft` / `Start` / `FreezeStart` / `Done` into `Group::*`. `Plan::Abort` and `Plan::Restore` stay on `aapp plan` (`plan abort <group>` and `plan restore` remain plan-lifecycle archival/recovery actions).
- **Commit subjects name their noun and event** (`<noun>(<event>): <text>`, P-204 §2): `group(draft): scaffold P-<n> <slug>`, `group(start): <gid> on <branch>`, `group(done): archive <gid> to done/`, `group(add): <pid> to <gid>`, `group(remove): <pid> from <gid>`, `group(order): <pid> in <gid>`; they replace `plan(refine): … joins/leaves group` and `plan(start): start group …`. `lib/docs/verbs/group.md` names them.
- **The kind switch:** `aapp plan start`, `aapp plan freeze-start` and `aapp plan done` pass through one switch in `AAPP::Runner::Plan`, in front of their modules:
  1. the id's form, by `AAPP::Util::plan_number`; a malformed id is refused by the switch;
  2. the file, by `AAPP::State::resolve_plan_path`; an unknown id is refused by the switch;
  3. the kind, `AAPP::State::plan_kind($file)`: `group` from the title (the document model's kind, as `is_group_plan` reads it), `mini` from the file name (`AAPP::MiniPlan::is_mini`), else `plan`; no new matching;
  4. the delegate, in process: `Plan::Start` / `Group::Start`, `Plan::FreezeStart` (freeze, then start's delegate), `Plan::Done` / `Group::Done`; from there every error is the right kind's own;
  5. a `mini` plan is refused, naming the command that lands it (`aapp issue close <num>`, the amendment commit).

  No runner holds an `if group` any more: the group branches leave `Plan::Start`, `Plan::FreezeStart` and `Plan::Done` for `Group::Start` and `Group::Done`. The steps both `done`s share (the landing mode, the status check, the worktree check, the test and commit gates) are one helper both call. No second `aapp` process, no shell; the events, locks and leases are the ones the delegate takes, once. `aapp group start|done <pid>` for a plan that is not a group stays refused, naming the `aapp plan` command. `aapp plan freeze` needs no switch: one implementation for both kinds.
- **The short forms are aliases:** `aapp plan <word>` is canonical. `%SHORT_FORMS` and `short_form` leave `AAPP::Runner::Plan`; `lib/aliases.tsv` (P-156) gains `draft`, `tdd`, `freeze`, `start`, `freeze-start`, `done` and `active`, each forwarding to `plan <word>` with its reason (a daily lifecycle verb the skills use). Through the alias, `aapp start <gid>` reaches the switch like `aapp plan start <gid>`. `plan-status` leaves; `aapp plan status` stays.
- **Noun-level events:** `AAPP::Runner::Group->run` dispatches `pre-group` (gate) and `post-group` (observer) for words without lifecycle events of their own, with `{ command => 'group', event => $word, args => \@rest }`, plus `AAPP::Logger::log_event('group', $word, ...)`. `draft`, `start`, and `done` keep their own lifecycle events.

### 2.8 Guideline & Agent Protocol Sync
The shared texts are the final member's (P-204 §2); this plan gives it the clean-up task with the wording:
1. **`templates/seeds/AGENTS.md`**, section "Plan groups": replace *"read its §1 Goal, §2 Shared Decisions and `## Architecture & Codemap`"* with *"Use `aapp group spec <group-id>` to inspect the target architecture, or read `.plans/current/P<group>-<slug>.md` strictly up to `<!-- AAPP-GROUP-SPEC:END -->`. Run `aapp group <group-id>` to inspect the group pipeline."*; the group commands under `aapp group`.
2. **`templates/skills/aapp-start/SKILL.md`**: member agents run `aapp group spec <group-id>` upon start and resume.
3. **`templates/skills/aapp-done/SKILL.md`**: `aapp done <id>` serves plans and groups (it resolves by kind); `aapp plan done` and `aapp group done` named as the distinct commands.

`templates/documents/group-template.md` stays this plan's: its delimiter is part of the design (`group draft` writes it).

### 2.9 `plan draft` and `plan restore` move here
Both lose their `group` options, so this plan changes their commands and moves them whole to their spec, `args_read` and their result (P-204 §2, the first member to change a command):
- `aapp plan draft [ <slug> ] [ issue <num> ]`
- `aapp plan restore <id> [ reason "<text>" ]`

`Plan::Join` and `Plan::Leave` leave. The other `plan` runners this plan edits (`Plan.pm`'s words, `Plan/Commit` for #220, `Plan/Start`, `FreezeStart`, `Done`, where the group branches leave) keep their commands; P-214 moves them.

### 🔄 Migration & Compatibility Strategy
- **Compatibility Mode**: `Clean Break` (Default)
- **Fallback Inventory**: `None (Clean Break)` — group commands leave `aapp plan` (`plan start <group>`, `plan freeze-start <group>`, `plan done <group>`; the short forms `aapp start`, `aapp freeze-start` and `aapp done` stay, resolving a group to its `group` command), `plan join`, `plan leave`, `draft … group <id> [why …]`, `restore … group <gid> | group none`) and move to `aapp group`; the `why` keyword of a join leaves the kit; `<!-- AAPP-GROUP-SPEC:END -->` is added to existing active group plans once with no slicing fallback.

---

## 🔨 3. Implementation Steps & Execution Checklist

### 🧪 Required Tests (Failure & Boundary Assertions)
> Test assertions that must fail before implementation and pass upon completion. Format: `path::test_name -> asserts <condition>`
- [x] `t/core/doc_group.t::test_kind_from_title` -> a title starting `Group Plan P-` selects the group kind; `Plan P-` does not
- [x] `t/core/doc_group.t::test_head_fields_in_definition_order` -> `Members` and `Feature Branch` read and render in the definition order, the protocol block last
- [x] `t/core/doc_group.t::test_chapters_by_name` -> each chapter (goal, decisions, members & order, architecture & codemap, blast radius, open questions, ledger, change log) is found by name
- [x] `t/core/doc_group.t::test_members_order_records` -> §3 entries parse to order, id, slug and description
- [x] `t/core/doc_group.t::test_add_member_positions` -> `before`, `after`, `top`, `last` place the member and renumber
- [x] `t/core/doc_group.t::test_reorder_renumbers` -> a moved member renumbers §3
- [x] `t/core/doc_group.t::test_sync_members_header` -> `* **Members:**` follows §3
- [x] `t/core/doc_group.t::test_fixed_forms_without_regex` -> Members, §3 entries, request and decision lines parse on their separators
- [x] `t/core/doc_group.t::test_block_order_rules` -> default sections once, in order; numbered headings carry their default names; headings inside the fences are text
- [ ] `t/core/doc_group.t::test_nested_fences` -> a four-backtick fence holding a three-backtick block stays one fence
- [x] `t/core/doc_group.t::test_render_spec_stops_at_delimiter` -> `render_spec` holds nothing after `<!-- AAPP-GROUP-SPEC:END -->`
- [x] `t/core/doc_group.t::test_render_spec_appends_decisions` -> the D lines follow the spec; R lines and the change log never
- [x] `t/verb/group.t::test_group_draft_writes_refine_checklist` -> moved from `t/verb/plan/draft.t`: `group draft`
- [x] `t/verb/group.t::test_draft_group_scaffolds_group_plan` -> moved: `group draft` scaffolds the group plan
- [x] `t/verb/group.t::test_draft_group_carries_its_ledger` -> moved: the drafted group has its ledger
- [x] `t/verb/group.t::test_group_start_cuts_feature_branch_from_parent` -> moved from `t/verb/plan/start.t`: `group start`
- [x] `t/verb/group.t::test_group_start_refuses_missing_branch` -> moved: `group start`
- [x] `t/verb/group.t::test_group_start_provisions_no_worktree` -> moved: `group start`
- [x] `t/verb/group.t::test_groups_do_not_nest` -> moved: `group start`
- [x] `t/verb/group.t::test_add_refusals` -> moved from `t/verb/plan/join.t` (`test_join_refusals`): `group add`
- [x] `t/verb/group.t::test_add_updates_header_and_order` -> moved (`test_join_updates_group_and_strict_why`): header and §3 updated, the strict record
- [x] `t/verb/group.t::test_strict_add_reports_r_num` -> moved (`test_strict_join_reports_r_num`)
- [x] `t/verb/group.t::test_add_pre_start_blocked_allowed` -> moved (`test_join_pre_start_blocked_allowed`): a blocked plan not yet started is added
- [x] `t/verb/group.t::test_remove_refuses_started_and_removes_membership` -> moved from `t/verb/plan/leave.t`: `group remove`
- [x] `t/verb/group.t::test_bare_group_runs_info` -> `aapp group <gid>` prints the same board as `group info <gid>`
- [x] `t/verb/group.t::test_info_board_order_and_tails` -> rows in §3 order; tails: worktree, archive folder and commit, blocking issue, `current/`
- [x] `t/verb/group.t::test_info_status_by_name_not_glyph` -> a status is read by its name; a changed glyph changes nothing
- [x] `t/verb/group.t::test_info_finds_done_and_released_members` -> members in `done/` and `release/*/plans/` are found and counted
- [x] `t/verb/group.t::test_info_verbose_shows_descriptions` -> `verbose` adds each member's description
- [x] `t/verb/group.t::test_next_names_first_unstarted` -> `group next` names the first unstarted, unblocked member
- [x] `t/verb/group.t::test_next_none_left` -> `group next` says when none is left
- [x] `t/verb/group.t::test_check_header_order_mismatch` -> `group check` reports `* **Members:**` and §3 out of step
- [x] `t/verb/group.t::test_check_orphans` -> a plan naming the group but not in its roster, and a member not naming it back
- [x] `t/verb/group.t::test_check_dangling_leases` -> an archived member's open file lease is reported
- [x] `t/verb/group.t::test_check_pre_done_readiness` -> open members and drifted sections are reported
- [x] `t/verb/group.t::test_spec_suppresses_requests_and_change_log` -> `group spec` prints up to the delimiter and the D lines; no R line, no change log
- [x] `t/verb/group.t::test_spec_json_envelope` -> `group spec json`: `goal`, `shared_decisions`, `members`, `architecture_and_codemap`, `decisions`
- [x] `t/verb/group.t::test_spec_refuses_missing_delimiter` -> exit 1, the delimiter named
- [x] `t/verb/group.t::test_list_current_groups` -> `group list` shows the groups in `current/`
- [x] `t/verb/group.t::test_list_all_with_release_tags` -> `group list all` adds `done/` and `release/*/plans/`, released ones tagged
- [x] `t/verb/group.t::test_add_positions_keep_header_and_order_in_sync` -> each position writes header and §3 in one commit
- [x] `t/verb/group.t::test_add_refuses_missing_or_dashed_text` -> no text, or text with ` — `: refused before any write
- [x] `t/verb/group.t::test_add_refuses_a_slug` -> only an existing plan id is added
- [x] `t/verb/group.t::test_order_moves_member` -> `group order` moves a member and renumbers
- [x] `t/verb/group.t::test_noun_events_and_log` -> a `pre-group` veto writes nothing; `post-group` and `log_event('group', <word>)` fire for words without lifecycle events
- [x] `t/verb/group.t::test_add_payload` -> `post-group` for `add` carries `group`, `plan_id`, `position`, `r_num`, `text`
- [x] `t/verb/group.t::test_commit_subjects` -> `group(draft|start|done|add|remove|order):` subjects
- [x] `t/verb/group.t::test_template_delimiter_and_commands` -> `group draft` writes the delimiter after `## Architecture & Codemap`; the comment names the `aapp group` commands
- [x] `t/verb/group.t::test_plan_words_lose_join_and_leave` -> `aapp plan join` and `aapp plan leave` are unknown words
- [x] `t/verb/group.t::test_draft_has_no_group_token` -> `aapp draft <slug> group <gid>` is refused
- [x] `t/verb/group.t::test_short_done_resolves_group` -> `aapp done <gid>` runs `group done`: same events and archive as `aapp group done <gid>`
- [x] `t/verb/group.t::test_group_done_refuses_plain_plan` -> `aapp group done <pid>` for a plan that is not a group: exit 1, names `aapp plan done <pid>`
- [x] `t/verb/group.t::test_short_start_resolves_group` -> `aapp start <gid> [base <branch>]` runs `group start`: same branch, events and commit as `aapp group start`
- [x] `t/verb/group.t::test_short_forms_run_in_process` -> `aapp start <gid>` and `aapp done <gid>` start no second `aapp` process: one `start` / `done` event each, no nested dispatch in the log
- [x] `t/verb/group.t::test_short_freeze_start_resolves_group` -> `aapp freeze-start <gid>` freezes the group, then runs `group start`
- [x] `t/verb/group.t::test_group_start_refuses_plain_plan` -> `aapp group start <pid>` for a plan that is not a group: exit 1, names `aapp plan start <pid>`
- [x] `t/verb/plan/freeze-start.t::test_plan_freeze_start_switches_group` -> `aapp plan freeze-start <group>` freezes the group, then delegates to `Group::Start`
- [x] `t/verb/plan/draft.t::test_post_draft_payload_has_no_group` -> `post-draft` and the `draft` event carry no `group`, `r_num` or `why`
- [x] `t/verb/plan/start.t::test_member_start_points_at_group_guide` -> the guide line names `aapp group spec <gid>`
- [x] `t/verb/plan/start.t::test_plan_start_switches_group` -> `aapp plan start <group>` delegates to `Group::Start`: same branch, events and commit as `aapp group start`
- [x] `t/verb/plan/done.t::test_plan_done_switches_group` -> `aapp plan done <group>` delegates to `Group::Done`: same events and archive as `aapp group done`
- [x] `t/verb/plan/start.t::test_switch_refuses_malformed_and_unknown_id` -> a malformed id and an unknown id are refused by the switch, never by a delegate
- [x] `t/verb/plan/done.t::test_switch_refuses_mini_plan_naming_its_command` -> `aapp plan done fix-12` is refused naming `aapp issue close 12`
- [x] `t/core/doc_group.t::test_plan_kind` -> `plan_kind` gives `group` for a group title, `mini` for a mini plan file name, `plan` otherwise; a direct call on fixture text
- [ ] `t/verb/plan.t::test_plan_status_short_form_gone` -> `aapp plan-status` is an unknown command; `aapp plan status` runs
- [x] `t/verb/plan/done.t::test_short_done_resolves_plan` -> `aapp done <pid>` still runs `plan done` for a plan that is not a group
- [x] `t/verb/plan_restore.t::test_restore_comes_back_bare` -> from `test_restore_group_membership`: a restored member has no `Group` field
- [x] `t/verb/plan_restore.t::test_restore_has_no_group_token` -> `restore <id> group <gid>` and `group none` are refused
- [ ] `t/verb/plan/commit.t::test_members_order_commits_while_in_development` -> #220: §3 of an in-development group commits
- [ ] `t/verb/plan/commit.t::test_shared_decisions_still_locked` -> #220: §2 of an in-development group is still refused
- [x] `t/verb/plan/freeze.t::test_group_freeze_refuses_block_order` -> a group with misordered default sections is refused at freeze
- [x] `t/verb/status.t::test_status_member_rereads_group_guide` -> the guide names `aapp group spec <gid>`
- [x] `t/verb/status.t::test_frozen_group_next_action_names_group_start` -> a frozen group's next action is `aapp group start <gid>`
- [x] `t/core/integrate.t::test_member_integrates_into_feature_branch` -> the group's acts use `group start`
- [x] `t/core/integrate.t::test_target_refused_for_group_and_member` -> `target` on `group done` and on a member's `done` is refused
- [x] `t/core/integrate.t::test_group_done_refuses_open_member` -> `group done`
- [x] `t/core/integrate.t::test_group_done_gates_merges_and_writes_docs` -> `group done`
- [x] `t/core/integrate.t::test_group_done_keeps_version_line` -> `group done`
- [x] `t/core/integrate.t::test_group_done_conflict_refuses_unchanged` -> `group done`
- [x] `t/core/integrate.t::test_group_done_commits_nothing_before_every_check_passed` -> `group done`
- [x] `t/core/integrate.t::test_group_done_refuses_feature_branch_checked_out` -> `group done`
- [x] `t/core/integrate.t::test_group_done_releases_buffer_and_writes_utf8` -> `group done`
- [x] `t/verb/issue.t::test_group_done_moves_issues_to_parent` -> through `group done`
- [x] `t/core/output_json.t::test_group_nests_members` -> set up with `group draft`, `draft` and `group add`
- [x] `t/core/pre-commit.t::test_spec_delimiter_passes_fence_lock` -> `<!-- AAPP-GROUP-SPEC:END -->` in a frozen group is not text outside the fences
- [x] `t/core/hooks.t::test_group_noun_events_in_catalog` -> `pre-group` and `post-group` are in the events catalog
- [x] `t/core/event_telemetry.t::test_refine_payload_shape` -> altered: the group drafted by `group draft`, the member placed by `group add`; `post-draft` carries no `group`, `r_num` or `why`; `post-group` for `add` carries its payload

Removed: `t/verb/plan/draft.t::test_draft_member_joins_group`, `t/verb/plan/draft.t::test_draft_strict_join_records_its_why`, `t/verb/plan/draft.t::test_strict_draft_reports_r_num` (`draft … group` leaves; `group add` covers them); `t/verb/plan/join.t` and `t/verb/plan/leave.t` deleted.

New call forms, no new test: the two draft helpers, `t/actions/E0.pm::draft` and `t/actions/E1.pm::drafted`, write a group with `group draft <slug>` and a member with `draft <slug>` then `group add <gid> <pid> last "<text>"`; the actions on them follow: E0 (A002, A203, A218), E1 (A015, A016, A042, A043; the `why` cases leave for `t/verb/group.t`), E4 (A070, A072; its `plan join` becomes `group add`), E6 (A106, A122, through `ab_plan`). `aapp start <gid>` and `aapp done <gid>` in E0 and E6 stay, through the aliases and the kind switch.

Checked unchanged, on those actions: the tests of `t/verb/plan/status.t` (A002); `t/verb/status.t::test_members_listed_under_group` (A203), `t/verb/status.t::test_status_shows_requests_waiting_for_approval` (A218); the tests of `t/verb/plan/conflict-check.t` (A042); `t/verb/plan/done.t::test_done_closes_the_requests`, `t/verb/plan/done.t::test_done_records_own_amendment_in_the_squash` (A106); the group tests of `t/verb/plan/abort.t` (A122) and `t/verb/plan/conflict-free.t`; `t/verb/plan/start.t::test_member_start_branches_from_feature_branch`, `t/verb/plan/start.t::test_member_start_refuses_unstarted_group`; `t/verb/plan/freeze.t::test_group_freeze_refuses_missing_architecture_section`, `t/core/pre-commit.t::test_group_and_amendments_lock`, `t/core/pre-commit.t::test_member_leaves_architecture_to_group`.

### Phase 1: Delimiter & Modular Chapter Model
- [x] Task 1.1: Insert `<!-- AAPP-GROUP-SPEC:END -->` in `templates/documents/group-template.md` immediately following `## Architecture & Codemap`, update its comment's command names (`aapp group start`, `aapp group add`, `aapp group done`), and point its "Read this whole plan" note at the specification above the delimiter (`aapp group spec <group-id>`).
- [x] Task 1.1a: Add `<!-- AAPP-GROUP-SPEC:END -->` once to every group plan in `.plans/current/` when this plan starts, via `aapp plan commit`; a group in development is left to the session that owns it.
- [x] Task 1.2: Implement `lib/AAPP/Doc/Group.pm` (`NEW FILE`, `use parent 'AAPP::Doc'`) providing chapter-based parsing/writing for group blueprints, the head block definition, the fixed forms by `index`/`substr`, the block order check for groups, nested fences (a four-backtick fence holding a three-backtick block stays one fence, a fixture in `t/core/doc_group.t`), and specification projection up to the delimiter; contract `lib/docs/core/doc_group.md`, tests `t/core/doc_group.t`.
- [x] Task 1.2a: Wire the block order check for groups into the `AAPP::Health` plan Pair (`aapp plan commit`, `aapp freeze`).
- [x] Task 1.3: Update `_lock_group_fences` in `lib/AAPP/Hooks/PreCommit.pm` to recognize `<!-- AAPP-GROUP-SPEC:END -->`, and register `doc_group => 'AAPP::Doc::Group'` in `lib/AAPP/Tests.pm`.

### Phase 2: The group noun, one task per word
Each word is built on P-156 (§2.0): its spec, `args_read`, its result.
- [x] Task 2.1: `lib/AAPP/Runner/Group.pm`: the dispatcher, `pre-group` / `post-group` and `log_event('group', …)`; `pre-group` and `post-group` registered in `lib/AAPP/Hook.pm`; `group` in `lib/verbs.tsv`, tier `daily`, and its row in the CLI Reference table of `templates/seeds/AGENTS.md` (P-204 §2's exception; the rest of the seed stays P-220's); the `aapp` entry routes `group`. Tests: `t/verb/group.t::test_noun_events_and_log`, `t/verb/group.t::test_commit_subjects`, `t/core/hooks.t::test_group_noun_events_in_catalog`. Checked unchanged: `t/core/verb_contracts.t::test_daily_verbs_in_agent_reference` (the seed names `aapp group`).
- [ ] Task 2.2: `group info` (and the bare `group <gid>`). Tests: `t/verb/group.t::test_bare_group_runs_info`, `t/verb/group.t::test_info_board_order_and_tails`, `t/verb/group.t::test_info_status_by_name_not_glyph`, `t/verb/group.t::test_info_finds_done_and_released_members`, `t/verb/group.t::test_info_verbose_shows_descriptions`.
- [ ] Task 2.3: `group next`. Tests: `t/verb/group.t::test_next_names_first_unstarted`, `t/verb/group.t::test_next_none_left`.
- [ ] Task 2.4: `group check`. Tests: `t/verb/group.t::test_check_header_order_mismatch`, `t/verb/group.t::test_check_orphans`, `t/verb/group.t::test_check_dangling_leases`, `t/verb/group.t::test_check_pre_done_readiness`.
- [ ] Task 2.5: `group spec`. Tests: `t/verb/group.t::test_spec_suppresses_requests_and_change_log`, `t/verb/group.t::test_spec_json_envelope`, `t/verb/group.t::test_spec_refuses_missing_delimiter`.
- [ ] Task 2.6: `group list`. Tests: `t/verb/group.t::test_list_current_groups`, `t/verb/group.t::test_list_all_with_release_tags`.
- [x] Task 2.7: `group add`, moved out of `Plan::Join`; `join_why_check` / `join_record` / `join_recorded` become `member_desc_check` / `member_record` / `member_recorded` in `lib/AAPP/Plan.pm`. Tests: `t/verb/group.t::test_add_refusals`, `t/verb/group.t::test_add_updates_header_and_order`, `t/verb/group.t::test_add_pre_start_blocked_allowed`, `t/core/event_telemetry.t::test_refine_payload_shape`, `t/verb/group.t::test_strict_add_reports_r_num`, `t/verb/group.t::test_add_positions_keep_header_and_order_in_sync`, `t/verb/group.t::test_add_refuses_missing_or_dashed_text`, `t/verb/group.t::test_add_refuses_a_slug`, `t/verb/group.t::test_add_payload`, `t/core/output_json.t::test_group_nests_members`.
- [ ] Task 2.8: `group order`. Test: `t/verb/group.t::test_order_moves_member`.
- [ ] Task 2.9: `group remove`, moved out of `Plan::Leave`; `Join.pm` and `Leave.pm` deleted, `join` and `leave` leave `Plan.pm`'s words. Tests: `t/verb/group.t::test_remove_refuses_started_and_removes_membership`, `t/verb/group.t::test_plan_words_lose_join_and_leave`.
- [x] Task 2.10: `group draft`, moved out of `Plan::Draft`. Tests: `t/verb/group.t::test_group_draft_writes_refine_checklist`, `t/verb/group.t::test_draft_group_scaffolds_group_plan`, `t/verb/group.t::test_draft_group_carries_its_ledger`, `t/verb/group.t::test_template_delimiter_and_commands`.
- [x] Task 2.11: `group start`, moved out of `Plan::Start` and `Plan::FreezeStart`; a frozen group's next action in `lib/AAPP/Runner/Status.pm` names `aapp group start <gid>`. Tests: `t/verb/group.t::test_group_start_cuts_feature_branch_from_parent`, `t/verb/group.t::test_group_start_refuses_missing_branch`, `t/verb/group.t::test_group_start_provisions_no_worktree`, `t/verb/group.t::test_groups_do_not_nest`, `t/verb/group.t::test_group_start_refuses_plain_plan`, `t/verb/status.t::test_frozen_group_next_action_names_group_start`, `t/core/integrate.t::test_member_integrates_into_feature_branch`.
- [x] Task 2.12: `group done`, moved out of `Plan::Done`, with P-205's `return_requests`. Tests: `t/verb/group.t::test_group_done_refuses_plain_plan`, `t/core/integrate.t::test_target_refused_for_group_and_member`, `t/core/integrate.t::test_group_done_refuses_open_member`, `t/core/integrate.t::test_group_done_gates_merges_and_writes_docs`, `t/core/integrate.t::test_group_done_keeps_version_line`, `t/core/integrate.t::test_group_done_conflict_refuses_unchanged`, `t/core/integrate.t::test_group_done_commits_nothing_before_every_check_passed`, `t/core/integrate.t::test_group_done_refuses_feature_branch_checked_out`, `t/core/integrate.t::test_group_done_releases_buffer_and_writes_utf8`, `t/verb/issue.t::test_group_done_moves_issues_to_parent`.

### Phase 3: The `plan` commands this plan changes
- [x] Task 3.1: `aapp plan draft`, moved to its spec, `args_read` and its result (§2.9); `group` leaves. Tests: `t/verb/group.t::test_draft_has_no_group_token`, `t/verb/plan/draft.t::test_post_draft_payload_has_no_group`.
- [x] Task 3.2: `aapp plan restore`, moved (§2.9); `group` leaves, a restored plan comes back bare (`AAPP::Plan::plan_restore`). Tests: `t/verb/plan_restore.t::test_restore_comes_back_bare`, `t/verb/plan_restore.t::test_restore_has_no_group_token`.
- [x] Task 3.3: The kind switch (§2.7): `AAPP::State::plan_kind`, the switch in `AAPP::Runner::Plan` in front of `start`, `freeze-start` and `done`, the group branches moved out of `Plan::Start`, `Plan::FreezeStart` and `Plan::Done`, `done`'s shared steps one helper. Tests: `t/core/doc_group.t::test_plan_kind`, `t/verb/plan/start.t::test_plan_start_switches_group`, `t/verb/plan/freeze-start.t::test_plan_freeze_start_switches_group`, `t/verb/plan/done.t::test_plan_done_switches_group`, `t/verb/plan/start.t::test_switch_refuses_malformed_and_unknown_id`, `t/verb/plan/done.t::test_switch_refuses_mini_plan_naming_its_command`, `t/verb/plan/done.t::test_short_done_resolves_plan`.
- [ ] Task 3.3a: The short forms become aliases (§2.7): `%SHORT_FORMS` and `short_form` leave, `lib/aliases.tsv` gains `draft`, `tdd`, `freeze`, `start`, `freeze-start`, `done`, `active`; `plan-status` leaves; the `aapp` entry's two `short_form` calls (the rewrite at `aapp:85`, `known_topic` at `aapp:178`) go through P-156's `canonical_name`, so `aapp draft help` stays a help topic. Tests: `t/verb/group.t::test_short_done_resolves_group`, `t/verb/group.t::test_short_start_resolves_group`, `t/verb/group.t::test_short_forms_run_in_process`, `t/verb/group.t::test_short_freeze_start_resolves_group`, `t/verb/plan.t::test_plan_status_short_form_gone`.
- [ ] Task 3.4: #220, `aapp plan commit` lets a group plan's `Members & Order` change while frozen or in development (`locked_change` in `lib/AAPP/Runner/Plan/Commit.pm`). Tests: `t/verb/plan/commit.t::test_members_order_commits_while_in_development`, `t/verb/plan/commit.t::test_shared_decisions_still_locked`.
- [x] Task 3.5: The member guide names `aapp group spec <gid>`. Tests: `t/verb/plan/start.t::test_member_start_points_at_group_guide`, `t/verb/status.t::test_status_member_rereads_group_guide`.

### Phase 4: Contracts and documentation
- [ ] Task 4.1: Contract `lib/docs/verbs/group.md` (`NEW FILE`), each form in the help notation; `lib/docs/verbs/plan.md` (`draft`, `restore`, `join`/`leave` lines); `CHEATSHEET.md`.
- [ ] Task 4.2: The user pages this plan's change touches (P-204 §2): `docs/reference/02-cli-commands-and-verbs.md`, `docs/reference/01-lifecycle-state-machine.md`, `docs/reference/08-output-json.md`, `docs/reference/09-event-telemetry.md`, `docs/reference/10-integration-and-rebase.md`, `docs/reference/14-agent-skills-and-slash-commands.md`, `docs/reference/16-group-amendments.md`, `docs/concepts/01-worktree-architecture.md`, `docs/recipes/workflows/planning-a-plan-group.md`, `README.md`, `MANUAL.md`; each re-checked against the code at refine.
- [ ] Task 4.3: The final member of P-204 gets the clean-up task of §2.8 (`templates/seeds/AGENTS.md`, `templates/skills/aapp-start/SKILL.md`, `templates/skills/aapp-done/SKILL.md`).

### Phase 5: Verification
- [ ] Task 5.1: Full suite (`./aapp test strict quiet`); log every finding outside the Target Files as an issue (`aapp issue log`).

---

## 💥 4. Blast Radius & System Boundaries

### 📂 Target Files (Modifications & Additions)
- [ ] `NEW FILE` -> `lib/AAPP/Doc/Group.pm` -> The group kind on `AAPP::Doc`: chapters, head block definition, fixed forms, block order check for groups.
- [ ] `NEW FILE` -> `lib/docs/core/doc_group.md` -> Contract of the group kind; names the `t/core/doc_group.t` tests.
- [ ] `NEW FILE` -> `t/core/doc_group.t` -> The group kind on fixture text.
- [ ] `lib/AAPP/Health.pm` -> The block order check for groups in the plan Pair.
- [ ] `lib/AAPP/Tests.pm` -> Register `doc_group => 'AAPP::Doc::Group'` in `%LIBRARIES`.
- [ ] `NEW FILE` -> `lib/AAPP/Runner/Group.pm` -> Single-parameter `group` noun dispatcher, `pre-group`/`post-group` events, and `log_event`.
- [ ] `NEW FILE` -> `lib/AAPP/Runner/Group/Info.pm` -> Member Execution Pipeline board (`group <id>` / `info`).
- [ ] `NEW FILE` -> `lib/AAPP/Runner/Group/Next.pm` -> Next eligible member (`group next`).
- [ ] `NEW FILE` -> `lib/AAPP/Runner/Group/Check.pm` -> Group integrity audit (`group check`).
- [ ] `NEW FILE` -> `lib/AAPP/Runner/Group/Spec.pm` -> Bounded spec projection (`group spec`).
- [ ] `NEW FILE` -> `lib/AAPP/Runner/Group/List.pm` -> Group listing (`group list [all]`).
- [ ] `NEW FILE` -> `lib/AAPP/Runner/Group/Add.pm` -> Member add moved out of `Plan::Join`: `<gid> <pid> <position> "<text>"`, all required, via `Doc::Group` and `member_record`.
- [ ] `NEW FILE` -> `lib/AAPP/Runner/Group/Order.pm` -> Member reorder in header and §3 via `Doc::Group`.
- [ ] `NEW FILE` -> `lib/AAPP/Runner/Group/Remove.pm` -> Member removal moved out of `Plan::Leave`, via `Doc::Group`.
- [ ] `NEW FILE` -> `lib/AAPP/Runner/Group/Draft.pm` -> Group draft moved out of `Plan::Draft`.
- [ ] `NEW FILE` -> `lib/AAPP/Runner/Group/Start.pm` -> Group start moved out of `Plan::Start`.
- [ ] `NEW FILE` -> `lib/AAPP/Runner/Group/Done.pm` -> Group done moved out of `Plan::Done`.
- [ ] `NEW FILE` -> `lib/docs/verbs/group.md` -> Author comprehensive contract for the `group` noun.
- [ ] `NEW FILE` -> `t/verb/group.t` -> Unit and integration tests for `aapp group` commands.
- [ ] `lib/verbs.tsv` -> Register `group` verb and contract path.
- [ ] `templates/seeds/AGENTS.md` -> The `aapp group` row of the CLI Reference table only.
- [ ] `templates/documents/group-template.md` -> Add `<!-- AAPP-GROUP-SPEC:END -->` delimiter; its comment names the `aapp group` commands.
- [ ] `aapp` -> Ensure primary CLI dispatcher routes `group` noun cleanly; the `short_form` calls (`aapp:85`, `known_topic` at `aapp:178`) go through `canonical_name`.
- [ ] `lib/AAPP/Plan.pm` -> Use `AAPP::Doc::Group` in `group_start`, `group_done`, `members_of`, `set_member`; keep shared group primitives for `Group::*`; `join_*` helpers renamed `member_*`; `plan_restore` without a group.
- [ ] `lib/AAPP/Hook.pm` -> Register `pre-group` and `post-group` in the event catalog.
- [ ] `lib/AAPP/Runner/Plan.pm` -> Remove `join`, `leave` from `@WORDS` (moved to `Group`); the kind switch; `%SHORT_FORMS` and `short_form` leave.
- [ ] `lib/AAPP/State.pm` -> `plan_kind`, from the document model's kind and `AAPP::MiniPlan::is_mini`; nothing else.
- [ ] `lib/aliases.tsv` -> The short forms' alias lines.
- [ ] `t/verb/plan.t` -> `plan-status` gone.
- [ ] `lib/AAPP/Runner/Status.pm` -> A frozen group's next action names `aapp group start <gid>`.
- [ ] `t/verb/status.t` -> A frozen group's next action names `aapp group start <gid>`.
- [ ] `t/actions/E4.pm` -> Update `plan join` call to `aapp group add`.
- [ ] `lib/AAPP/Runner/Plan/Draft.pm` -> Spec, `args_read` and result; group-plan drafting moves to `Group::Draft` and `group <id> [why …]` leaves (a new member is `draft` then `group add`).
- [ ] `lib/AAPP/Runner/Plan/Restore.pm` -> Spec, `args_read` and result; `group <gid> | group none` leaves, a restored plan comes back bare.
- [ ] `t/verb/plan_restore.t` -> Restore cases without `group`; a restored member comes back bare.
- [ ] `t/actions/E1.pm` -> `draft … group <id>` becomes `draft` then `group add`; the `why` case moves to `t/verb/group.t`.
- [ ] `t/actions/E0.pm` -> The `draft` helper: a group by `group draft`, a member by `draft` then `group add`.
- [ ] `t/actions/E6.pm` -> Its group drafts through the helper.
- [ ] `t/core/event_telemetry.t` -> The refine payload without group fields; `group add`.
- [ ] `lib/docs/core/event_telemetry.md` -> Its contract line.
- [ ] `t/core/integrate.t` -> The group's acts use `group start` and `group done`.
- [ ] `lib/docs/core/integrate.md` -> Its contract lines follow.
- [ ] `lib/AAPP/Runner/Plan/Start.pm` -> Remove group-plan start branch (moved to `Group::Start`).
- [ ] `lib/AAPP/Runner/Plan/FreezeStart.pm` -> Remove `is_group_plan` / `group_start` branch (moved to `Group::Start`).
- [ ] `lib/AAPP/Runner/Plan/Done.pm` -> Remove group-plan done branch (moved to `Group::Done`).
- [ ] `lib/AAPP/Runner/Plan/Join.pm` -> Delete (moved to `Group::Add`).
- [ ] `lib/AAPP/Runner/Plan/Leave.pm` -> Delete (moved to `Group::Remove`).
- [ ] `t/verb/plan/draft.t` -> Move group draft tests to `t/verb/group.t`.
- [ ] `t/verb/plan/start.t` -> Move group start tests to `t/verb/group.t`.
- [ ] `t/verb/plan/done.t` -> `plan done <group>` refused; `aapp done <id>` resolves by kind.
- [ ] `t/verb/plan/freeze-start.t` -> `plan freeze-start <group>` refused.
- [ ] `t/verb/issue.t` -> A group's `done` through `group done`.
- [ ] `lib/docs/verbs/issue.md` -> Its contract line follows.
- [ ] `t/core/output_json.t` -> Group and member set up with `group draft`, `draft` and `group add`.
- [ ] `lib/docs/core/output_json.md` -> Its contract line follows.
- [ ] `t/core/pre-commit.t` -> The spec delimiter passes the fence lock.
- [ ] `lib/docs/core/pre-commit.md` -> Its contract line.
- [ ] `t/core/hooks.t` -> `pre-group` and `post-group` in the catalog.
- [ ] `lib/docs/core/hooks.md` -> Its contract line.
- [ ] `t/verb/plan/freeze.t` -> The group block order check at freeze.
- [ ] `t/verb/plan/join.t` -> Move to `t/verb/group.t`.
- [ ] `t/verb/plan/leave.t` -> Move to `t/verb/group.t`.
- [ ] `lib/AAPP/Hooks/PreCommit.pm` -> Allow `<!-- AAPP-GROUP-SPEC:END -->` delimiter in `_lock_group_fences`.
- [ ] `lib/docs/verbs/plan.md` -> Update plan documentation cross-referencing group noun.
- [ ] `lib/AAPP/Runner/Plan/Commit.pm` -> `locked_change` lets a group plan's `Members & Order` section change (#220).
- [ ] `t/verb/plan/commit.t` -> An in-development group's member order commits; its §2 is still refused (#220).
- [ ] `CHEATSHEET.md` -> Add cheatsheet section for `aapp group`.
- [ ] `docs/reference/02-cli-commands-and-verbs.md` -> The `aapp group` noun; the short forms resolving by kind.
- [ ] `docs/reference/01-lifecycle-state-machine.md` -> Group start and done under `aapp group`.
- [ ] `docs/reference/08-output-json.md` -> `group spec json` and the group records.
- [ ] `docs/reference/09-event-telemetry.md` -> `pre-group`, `post-group`; `post-draft` without group fields.
- [ ] `docs/reference/10-integration-and-rebase.md` -> Group done under `aapp group done`.
- [ ] `docs/reference/14-agent-skills-and-slash-commands.md` -> `aapp-done` and `aapp-start` skills.
- [ ] `docs/reference/16-group-amendments.md` -> Group commands, the spec delimiter, `group add`.
- [ ] `docs/concepts/01-worktree-architecture.md` -> Group feature branch commands.
- [ ] `docs/recipes/workflows/planning-a-plan-group.md` -> `group draft`, `group add`, `group start`, `group spec`.
- [ ] `README.md` -> Group commands in the overview.
- [ ] `MANUAL.md` -> The group noun.
- [x] `lib/docs/core/hooks.md` -> R4 (by P-205)

### 🧪 Required Test Files
> Test files that must prove this plan's failure cases. Frozen with the blast radius.
- [ ] `t/core/doc_group.t` -> The group kind.
- [ ] `t/verb/group.t` -> The noun.
- [ ] `t/verb/plan/draft.t` -> Draft without groups.
- [ ] `t/verb/plan/start.t` -> Member start; plan start refuses a group.
- [ ] `t/verb/plan/done.t` -> Plan done refuses a group; the short form.
- [ ] `t/verb/plan/freeze-start.t` -> Plan freeze-start refuses a group.
- [ ] `t/verb/plan_restore.t` -> Restore comes back bare.
- [ ] `t/verb/plan/commit.t` -> #220.
- [ ] `t/verb/plan/freeze.t` -> Group block order.
- [ ] `t/verb/status.t` -> Guide and next action.
- [ ] `t/core/integrate.t` -> Group start and done.
- [ ] `t/verb/issue.t` -> Group done moves issues.
- [ ] `t/core/output_json.t` -> Group setup.
- [ ] `t/core/pre-commit.t` -> The delimiter.
- [ ] `t/core/hooks.t` -> The noun events.
- [ ] `t/verb/plan.t` -> `plan-status` gone.
- [ ] `t/core/event_telemetry.t` -> The refine payload.

### 🛑 Out of Bounds (Do Not Touch)
- [ ] `lib/AAPP/Hooks/WriteGuard.pm` -> Write guard remains untouched.
- [ ] `lib/AAPP/Runner/Commit.pm` -> Commit engine remains untouched.

### Amendments
- R4 2026-11-25 · `lib/docs/core/hooks.md` · The contract line of hooks.t::test_post_amend_in_catalog (hooks.t is a P-205 Target File, its contract was missed) (by P-205, landed `56591719`)
- **DEV-1** 2026-11-25 · `lib/AAPP/Doc/Group.pm` · §2.2: AAPP::Doc::Group takes the group's body parsing out of Doc::Plan now but subclasses AAPP::Doc::Plan, sharing its header and body line parsers until P-227 adds Doc::Head, Doc::Targets and Doc::Ledger
- **DEV-2** 2026-11-25 · §2.2, Task 1.2, test_nested_fences: nested fences leave P-153; the fence rule is AAPP::Doc's, P-228 (#292)

---

## ❓ 5. Open Questions (Optional / Gate)
* [x] **Question 1 (Bare Invocation):** Bare `aapp group <group-id>` renders the Member Execution Pipeline board, displaying the ordered member sequence with order index, text-parsed statuses, member descriptions, worktree/commit tails, and progress metrics. `aapp group spec <group-id>` is preserved as the dedicated architectural specification projection command. Decided 2026-11-12.
* [x] **Question 2 (Archived Scope):** `aapp group list` scans `.plans/current/` by default. `aapp group list all` searches `.plans/current/`, `.plans/done/`, and all release bundles (`.plans/release/*/plans/`), tagging bundled releases (e.g. `[v0.9.0]`). Decided 2026-11-12.
* [x] **Question 3 (Pipeline Positioning):** `aapp group add` and `aapp group order` manage Section 3 (`## 3. Members & Order`) and the `* **Members:**` header atomically via `AAPP::Doc::Group`, supporting `before <id>`, `after <id>`, `top`, and `last` positioning. Decided 2026-11-12.
* [x] **Question 4 (Slicing fallback):** Clean break — drop the slicing fallback, add `<!-- AAPP-GROUP-SPEC:END -->` to existing active group plans once, and remove group commands from `aapp plan`. Decided 2026-11-19.

---

## 📦 6. Change Log & Refinement History
* **2026-11-25:** Plan frozen and activated into ⚡ In Development via freeze-start.
* **2026-11-25:** The `group` row is tier `daily`; its row in `templates/seeds/AGENTS.md`'s CLI Reference table is this plan's (P-204 §2), so `test_daily_verbs_in_agent_reference` stays green.
* **2026-11-25:** Test inventory checked against the code: `test_join_pre_start_blocked_allowed` moves to `group add`; `test_strict_draft_reports_r_num` removed; `event_telemetry.t`'s refine payload altered; the two draft helpers (E0, E1) carry the new group forms for every action, E0 and E6 join the targets, the tests on those actions kept green; `t/verb/plan.t` and `t/core/event_telemetry.t` in the Required Test Files.
* **2026-11-24:** §2.7: the kind switch in `AAPP::Runner::Plan` in front of `start`, `freeze-start` and `done` (id form, file, `plan_kind`, delegate; a mini plan refused naming its command); the group branches leave the `plan` runners; `done`'s shared steps one helper; the short forms become aliases, `plan-status` leaves. `State.pm` joins the Target Files for `plan_kind`.
* **2026-11-24:** Aligned with P-204 §2: every group word built on P-156's reader and result, `json` the trailing flag, the help notation; one task per command with its tests; `plan draft` and `plan restore` move here (§2.9); the shared texts go to the final member; the Phase 5 block that sat inside §2.1's example moved to §3.
* **2026-11-23:** The user documentation its change touches is this plan's own work: the pages join the Target Files, with a task (P-204 §2).
* **2026-11-23:** `aapp start` and `aapp freeze-start` resolve by kind as `aapp done` does; five tests and `t/verb/plan/freeze-start.t` added; the resolution calls the group modules in process.
* **2026-11-23:** Failure tests declared (76 in 14 files, two removed); `aapp done <id>` resolves by kind to `group done` or `plan done`, both kept distinct; Target Files: group done tests stay in `integrate.t`, the issue, JSON, pre-commit, hooks and freeze tests and their contracts join.
* **2026-11-23:** Task 1.1a names a rule, not plans: every group in `current/` at start, those in development left to their sessions.
* **2026-11-22:** Group done keeps P-205's `return_requests` call when it moves to `Group::Done`.
* **2026-11-22:** The ledger words leave for `aapp amend` (P-205): no `group ledger`, `request`, `approve`, `refuse` or `decision`, nor their modules, subjects and Target Files; status keeps only the group start hint. Template paths as group P-173 declares them (`templates/seeds/`, `templates/documents/`).
* **2026-11-22:** `ARCHITECTURE.md` and `.agents/CODEMAP.md` leave its Target Files and Task 3.5: group P-204's `## Architecture & Codemap` holds them.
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
