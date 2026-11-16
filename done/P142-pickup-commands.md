# 🗺️ Plan P-142: Pickup Commands
* **Created:** 2026-10-27 | **Last Refined:** 2026-11-02
* **Target Issue / Milestone:** none
* **Plan ID:** P-142
* **Changelog:** Added: `aapp pickup` CLI suite with a 4-field ledger line (`Date : Title : file : description`), dynamic category discovery under `sort/`, flagless `stdin` JSON ingress, age sorting/triage, and atomic `draft` promotion bridge
* **Commit Mode:** microcommits
* **Changelog Mode:** plan
<!-- The plan's single CHANGELOG.md entry: `<Added|Changed|Fixed>: <one line>`. `aapp draft` pre-fills it
     from the title; reword it and pick the section while refining. `aapp commit` writes it into
     CHANGELOG.md on the plan's first code commit; `aapp freeze` refuses a missing or malformed field. -->
* **Status:** ✅ Done
* **Base:** `6c2a05c` (feature/perl-port-of-the-kit)
* **Worktree:** .workspace/P142 (plan/P142-pickup-commands)
* **Group:** P-111
* **Commits:** `7175d68` (feature/perl-port-of-the-kit)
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
A member of group P-111 (Perl Port Of The Kit). Pickup ideas have no dedicated CLI noun today: `aapp status` lists only the first five, the rest must be inspected in `.plans/pickup.md`, and ideas are added by hand and committed with `aapp refine pickup`. Furthermore, ideas accumulate without timestamps, making it impossible to identify stale ideas in long-lived projects.

This plan gives pickup its own noun, `aapp pickup`, with:
1. **Date-First Ledger Line**: A 4-field line (`Date : Title : file : description`) that auto-stamps creation dates, aligns visually in markdown, and enables age-based triage.
2. **Flexible Subfolder Taxonomy (`sort/<category>/`)**: Dynamically discovers categories under `.plans/pickup/sort/` without hardcoded enums, keeping top-level RFCs clean.
3. **Flagless `stdin` JSON Ingress**: `aapp pickup add stdin` accepts single or batch JSON, allowing atomic creation of the detail file (`"content"`) and pickup line in one shot.
4. **Addressing & Promotion Bridge**: Support both title and 1-based positional index keys; `aapp pickup draft` promotes ideas directly into plans or issues.

- **Port Findings:** `.plans/pickup/perl-port-findings.md`. Check it for rows this plan owns, before start and before done.
- **Execution Order:** Runs after P-119 (Plan Lifecycle) and P-145 (Plan Restore), so the promotion bridge (`aapp pickup draft`) delegates directly to the native Perl `AAPP::Runner::Plan::Draft` and `AAPP::Runner::Issue::Log` engines with zero bash bridging.

---

## 2. Technical Blueprint

### 2.1 The Line Format (Date-First Cell)
```markdown
- [ ] <Date> : <Title> : <file> : <description>
```
- Exactly four fields, split on the first three colons by position (`index` / `substr`, no complex regex); spaces around each field are trimmed.
- **Date:** Fixed-width ISO 8601 date (`YYYY-MM-DD`). Automatically stamped with today's UTC date on `add`. Enables visual alignment across lines and age calculations (`older-than <N>d`).
- **Title:** Required, no colons, unique in `pickup.md` (serves as the primary key alongside fingerprint-guarded 1-based index); maximum length capped at `aapp.pickupTitleMax` characters (default 72).
- **File:** Relative path inside `.plans/pickup/`. Either a top-level note (`note.md`) or a categorized file under `sort/<category>/<file>`. Empty when there is no detail file (`- [ ] 2026-11-02 : Title :  : description`). Traversal (`..` or leading `/`) is strictly rejected. `list` marks missing files as `file_missing` without failing.
- **Description:** Free text, required, single line (no newlines). Everything after the third colon is preserved verbatim (may contain colons, URLs, or markdown formatting).
- **Single Canonical Parser:** Parser module `AAPP::Pickup` serves all readers: CLI verbs, `status` (`AAPP::Runner::Status`), `health` (`AAPP::Health`), and `draft`. `Health.pm`, `Text.pm`, and `Status.pm` delegate directly to `AAPP::Pickup::parse_line($line)` rather than maintaining duplicate parsing regexes.

### 2.1a Dynamic Category Taxonomy (`sort/<category>/`)
1. The `.plans/pickup/sort/` directory houses categorized notes. Any folder existing or created under `sort/` (e.g. `sort/auth/`, `sort/cli/`, `sort/features/`, `sort/issues/`) is recognized dynamically.
2. The kit ships with optional starter directories (`sort/feature/`, `sort/issue/`, `sort/improvement/`, `sort/idea/`), but projects are free to delete, rename, or structure by module/domain (`sort/auth/`, `sort/billing/`).
3. `aapp pickup categories`: Scans `sort/` and outputs discovered categories and their associated idea counts.
4. When `aapp pickup add` receives a path in `sort/<category>/`, it automatically creates the category folder if it does not yet exist.

### 2.1b Flagless `stdin` Ingress & Strict JSON Schema
`aapp pickup add stdin` reads from standard input without double-dash flags. It parses structured JSON exclusively:

```json
{
  "title": "OAuth Token Refresh",
  "category": "auth",
  "file": "token-refresh.md",
  "description": "Rotate refresh tokens with grace period",
  "content": "# OAuth Token Refresh\n\nFull detailed RFC markdown text..."
}
```
- **`title`** *(required)*: Idea title.
- **`description`** *(required)*: One-line summary.
- **`date`** *(optional)*: Defaults to current UTC `YYYY-MM-DD`.
- **`category`** *(optional)*: Resolves to `.plans/pickup/sort/<category>/`.
- **`file`** *(optional)*: File name. If category is given, resolved under that category.
- **`content`** *(optional)*: If supplied, `aapp pickup` automatically writes this markdown text to `.plans/pickup/sort/<category>/<file>`.
- **Batch Import**: Also accepts a JSON array of objects `[ {...}, {...} ]`, writing all files, appending all lines, and committing atomically.
- **Strict JSON Ingress (Clean Break)**: In accordance with the kit's clean-break and fail-closed invariants, `add stdin` strictly parses JSON via `AAPP::JSON`. Non-JSON input fails closed with a clear diagnostic (`RETURN_FAIL`). Heuristic plain-text fallback parsing is completely omitted.

### 2.2 Commands & Addressing

#### Addressing & Content Fingerprint Guard
Addressing for mutating commands (`edit`, `delete`, `draft`) accepts an exact `<Title>` (case-insensitive) or a 1-based index `<n>` from the latest listing:
- **Index Addressing Guarded by Fingerprint**: `aapp pickup list` records the Git blob SHA of `.plans/pickup.md` in the checkout buffer `$(git rev-parse --git-path aapp_pickup_fingerprint)`. When an index `<n>` is passed to `edit`, `delete`, or `draft`, the command compares the current content SHA of `pickup.md` against this recorded fingerprint. If the file has changed since the listing, the command refuses (`RETURN_FAIL`) and prints the fresh listing so the user or agent can re-run with the correct index.
- **Exact Title Addressing**: The full title must match exactly (case-insensitive). Titles do not shift on edits, so title addressing skips the fingerprint check. If no idea matches the full title, the command refuses.
- **Search vs Mutation Boundary**: Substring/fragment matching is strictly reserved for search and filtering in `aapp pickup list`. Mutating commands (`edit`, `delete`, `draft`) never guess on partial title matches.
- **Sole Commit Command (`aapp pickup commit`)**: In alignment with P-111 §2 clean break, `refine` is eliminated across the kit; `aapp pickup commit` is the sole command for committing manual pickup edits, validating all 4 fields before committing.

| Command | Effect |
|---|---|
| `aapp pickup list [<n> \| all] [category <cat>] [older-than <N>d] [sort age] [json]` | Lists open ideas. Displays relative age (e.g. `today`, `14d ago`). Filter by category, fragment, or age; records content fingerprint; default cap 20. |
| `aapp pickup categories [json]` | Scans `.plans/pickup/sort/` and lists discovered categories and idea counts. |
| `aapp pickup add "<title>" "<file>" "<description>"` | Prepend today's date, writes the line, and commits. `""` as file: no detail file. |
| `aapp pickup add stdin [json]` | Ingests idea(s) via standard input (strict JSON). Writes optional `"content"` file, appends line(s), and commits atomically. |
| `aapp pickup edit "<key>" "<new title>" "<file>" "<description>"` | Edits idea by exact title or fingerprint-guarded 1-based index. `""` keeps existing field; `none` removes and unlinks file; commits changes. |
| `aapp pickup delete "<key>"` | Removes idea by exact title or fingerprint-guarded 1-based index, deletes associated file if present, and commits. |
| `aapp pickup draft "<key>" [plan <slug> \| issue <sev> <type>]` | **Promotion Bridge:** Scaffolds a new plan or issue from the idea (exact title or guarded index), copies detail file, and removes the pickup line in one atomic commit. |
| `aapp pickup commit "<msg>"` | Validates manual edits to `.plans/pickup.md` (all 4 cells valid) and commits. Sole successor to legacy `refine pickup`. |

### 2.2a Event Telemetry
Pickup actions emit `pre-pickup` and `post-pickup` events with command telemetry:
- `pre-pickup`: `data.command = "pickup"`, `data.event = <word>`, `data.args = [...]`. Registered as a gate, can refuse the action.
- `post-pickup`: Emits payload with affected idea (`date`, `title`, `file`, `description`), `commit` SHA, `shown`/`total` for list.
- Event schemas and payloads are formally documented in `docs/reference/09-event-telemetry.md`.

### 2.3 Migration & Conversion
1. Existing entries in `.plans/pickup.md` are converted to the 4-field format:
   - Date is extracted from Git history (`git log -S "<title>" --format='%as'`) or defaulted to current date.
   - Any referenced detail files are kept in place; new categories go into `sort/`.
2. `templates/pickup.md` and the `aapp-digest` skill are updated to the 4-field date-first format; `templates/AGENTS.md` is updated via P-112 amendment once in-flight P-119 completes or releases its lease.

### 2.4 Test Engine Integration & Pool Assignment (Pool L)
1. **Harness Registration (`lib/AAPP/Tests.pm`)**:
   - `pickup => 'AAPP::Pickup'` is added to `%LIBRARIES` for sandboxed `lib_call` execution.
   - `'verb/pickup' => ['L']` is registered in `%POOLS` to assign the verb suite to **Pool L** (the Incubator and Planning Lifecycle pool).
   - `pickup` is a 100% native Perl verb and is omitted from `@BASH_VERBS`.
2. **Prepared Repository Epoch Actions (`Single Repo Schema`)**:
   - `t/verb/pickup.t` executes in **Epoch E1** alongside `draft.t` and `refine.t`.
   - Actions `A018a`–`A018f` execute mutations (`add`, `add stdin`, `edit`, `delete`, `draft`, `categories`) against `$sandbox/repo/.plans/pickup.md` and capture structured telemetry and event logs (`pre-pickup`, `post-pickup`).
   - Self-restoring invariant: refusal checks restore `.plans/pickup.md` state within the same action.
3. **Core Unit Isolation**:
   - `t/core/pickup.t` tests pure functions (`parse_line`, `format_line`, `calculate_age`, `scan_categories`, traversal protection) without requiring the prepared repo fixture, running in sub-second core isolation.

### 🔄 Migration & Compatibility Strategy
- **Compatibility Mode**: `Clean Break`
- **Fallback Inventory**: `None (Clean Break)`

---

## 🔨 3. Implementation Steps & Execution Checklist

### Phase 1: Core Library & Parser (`lib/AAPP/Pickup.pm`)
- [x] Task 1.1: Add `AAPP_PICKUP_SORT_DIR` (`sort/`) and date validation regex to `lib/AAPP/Constants.pm`.
- [x] Task 1.2: Implement `lib/AAPP/Pickup.pm`:
  - 4-field parser (`parse_line`, `format_line`) split on first 3 colons.
  - Safe file resolution inside `.plans/pickup/` rejecting `..` and leading `/`.
  - Dynamic category discovery under `.plans/pickup/sort/`.
  - Date stamping (`YYYY-MM-DD`) and relative age calculation.
- [x] Task 1.3: Contract lines in `lib/docs/core/pickup.md` and unit tests in `t/core/pickup.t`: parse valid 4-field lines; reject malformed lines; category discovery; path traversal guard; date calculations.

### Phase 2: CLI Runner Modules (`lib/AAPP/Runner/Pickup/`)
- [x] Task 2.1: Router in `lib/AAPP/Runner/Pickup.pm`.
- [x] Task 2.2: Implement `List.pm` with cap, `category <cat>`, `older-than <N>d`, `sort age`, content fingerprint recording, and JSON output.
- [x] Task 2.3: Implement `Add.pm` with positional args and flagless `stdin` JSON/batch parser (strict JSON via `AAPP::JSON`, auto-writing `"content"` to file).
- [x] Task 2.4: Implement `Edit.pm` and `Delete.pm` supporting exact Title and fingerprint-guarded 1-based index addressing.
- [x] Task 2.5: Implement `Categories.pm` for discovered category inspection.
- [x] Task 2.6: Implement `Commit.pm` for validated manual pickup edits.

### Phase 3: Promotion Bridge & Event Telemetry
- [x] Task 3.1: Implement `Draft.pm` (`aapp pickup draft <key> [plan <slug> | issue <sev> <type>]`) connecting pickup directly to plan drafting and issue logging with exact Title or fingerprint-guarded index addressing.
- [x] Task 3.2: Integrate `pre-pickup` and `post-pickup` event dispatching with payload telemetry.
- [x] Task 3.3: Contract lines in `lib/docs/verbs/pickup.md` and integration tests in `t/verb/pickup.t` under Pool L (Epoch E1): add via CLI and stdin; edit by index; delete with file unlink; draft promotion; event emissions.

### Phase 4: Migration, Templates & Documentation
- [x] Task 4.1: Convert existing `.plans/pickup.md` lines to 4-field format with historical dates.
- [x] Task 4.2: Update `templates/pickup.md` pickup rules; update `templates/AGENTS.md` via P-112 amendment.
- [x] Task 4.3: Update `lib/AAPP/Health.pm`, `lib/AAPP/Text.pm`, and `lib/AAPP/Runner/Status.pm` to delegate line parsing to `AAPP::Pickup::parse_line`; update status to render relative age.
- [x] Task 4.4: Register `pickup` in `lib/AAPP/Tests.pm` (`%LIBRARIES` and `%POOLS` mapping `'verb/pickup' => ['L']`) via P-112 amendment (`aapp refine P-112 request … file lib/AAPP/Tests.pm`).
- [x] Task 4.5: Update `ARCHITECTURE.md` and `.agents/CODEMAP.md` via group P-111's architecture section; document `pre-pickup` and `post-pickup` in `docs/reference/09-event-telemetry.md`.

---

## 💥 4. Blast Radius & System Boundaries

### 📂 Target Files (Modifications & Additions)
> **Rule for Execution Agent:** You are strictly forbidden from modifying any files outside of this explicit list without prior human approval.
>
> **Authoring rule:** the **first** `backticked path` on a line is the target. Everything after it is prose.
- [ ] `lib/AAPP/Constants.pm` -> Add pickup sort directory and date constants.
- [ ] `lib/AAPP/Pickup.pm` -> Core parser, validator, category scanner, and file resolver.
- [ ] `lib/AAPP/Runner/Pickup.pm` -> CLI verb router.
- [ ] `lib/AAPP/Runner/Pickup/List.pm` -> Listing with age filters, category grouping, and fingerprint recording.
- [ ] `lib/AAPP/Runner/Pickup/Add.pm` -> CLI and flagless strict JSON stdin ingress.
- [ ] `lib/AAPP/Runner/Pickup/Edit.pm` -> Field editing with exact Title and fingerprint-guarded index addressing.
- [ ] `lib/AAPP/Runner/Pickup/Delete.pm` -> Deletion with detail file unlink and fingerprint guard.
- [ ] `lib/AAPP/Runner/Pickup/Categories.pm` -> Category scanner and report.
- [ ] `lib/AAPP/Runner/Pickup/Draft.pm` -> Promotion bridge to plan draft or issue log.
- [ ] `lib/AAPP/Runner/Pickup/Commit.pm` -> Validation and commit for manual edits (sole successor to refine pickup).
- [ ] `lib/AAPP/Runner/Status.pm` -> Status briefing renders pickup pillar via AAPP::Pickup with relative age.
- [ ] `lib/AAPP/Text.pm` -> Delegate pickup line parsing to AAPP::Pickup.
- [ ] `lib/AAPP/Health.pm` -> Planning health checks delegating to AAPP::Pickup.
- [ ] `templates/pickup.md` -> Seed header and 4-field line template.
- [ ] `lib/docs/core/pickup.md` -> Contract documentation for AAPP::Pickup core library.
- [ ] `lib/docs/verbs/pickup.md` -> Contract documentation for aapp pickup.
- [ ] `docs/reference/09-event-telemetry.md` -> Specifications for pre-pickup and post-pickup hook events.
- [ ] `examples/hooks/pickup-sync.sh.sample` -> Sample hook for pre/post-pickup sync.
- [ ] `t/core/pickup.t` -> Unit tests for AAPP::Pickup.
- [ ] `t/verb/pickup.t` -> Integration tests for aapp pickup verbs (Pool L).
- [x] `lib/verbs.tsv` -> R116 (by P-142)
- [x] `lib/AAPP/Tests.pm` -> R117 (by P-142)
- [x] `t/core/install.t` -> R121 (by P-142)
- [x] `t/core/template_sync.t` -> R122 (by P-142)
- [x] `templates/AGENTS.md` -> R123 (by P-142)
- [x] `docs/reference/09-event-telemetry.md` -> R166 (by P-121)
- [x] `lib/docs/core/pickup.md` -> R238 (by P-125)
- [x] `lib/docs/verbs/pickup.md` -> R252 (by P-125)

### 🛑 Out of Bounds (Do Not Touch)
- [ ] `lib/*.sh` -> Bash kit legacy commands retire with P-122; not changed here.

### Amendments
- R116 2026-11-05 · `lib/verbs.tsv` · register pickup verb in verbs.tsv (by P-142, landed `7175d68`)
- R117 2026-11-05 · `lib/AAPP/Tests.pm` · register pickup in Tests.pm libraries and pools (by P-142, landed `7175d68`)
- R121 2026-11-05 · `t/core/install.t` · update pickup template expectations to 4-field format (by P-142, landed `7175d68`)
- R122 2026-11-05 · `t/core/template_sync.t` · match onboarding item in 4-field format (by P-142, landed `7175d68`)
- R123 2026-11-05 · `templates/AGENTS.md` · pickup CLI reference in templates/AGENTS.md (by P-142, landed `7175d68`)
- R166 2026-11-12 · `docs/reference/09-event-telemetry.md` · pause CLI: aapp pause [shared] [<reason>], aapp pause status, aapp pause resume; the resume and unpause verbs go (P-121) (by P-121, landed `c8963ae`)
- R238 2026-11-16 · `lib/docs/core/pickup.md` · F3: replace deleted t/test-run Run: line with aapp test (by P-125, landed `8e6e9dc1`)
- R252 2026-11-16 · `lib/docs/verbs/pickup.md` · F3: update Run line from t/test-run to aapp test (by P-125, landed `8e6e9dc1`)

---

## ❓ 5. Open Questions (Optional / Gate)
* [x] **Question 1:** Line format and date position? Decided: 4-field line with Date first (`Date : Title : file : description`). Date is ISO `YYYY-MM-DD`, auto-stamped on creation.
* [x] **Question 2:** Category taxonomy structure? Decided: Dynamic subfolders under `.plans/pickup/sort/<category>/`. Any subfolder is recognized; no hardcoded enums.
* [x] **Question 3:** Stdin ingress convention? Decided: Bare-word `stdin` (no double dashes: `aapp pickup add stdin`). Ingests JSON (single or batch) with optional inlined markdown `"content"` to write detail files automatically.
* [x] **Question 4:** Addressing mechanism? Decided: Exact `<Title>` (case-insensitive) or 1-based index `<n>`. Index addressing is guarded by content fingerprinting (git blob hash recorded on list; mutation refuses if `pickup.md` changed); fragments are strictly for search in `list`.
* [x] **Question 5:** Test engine integration and pool assignment? Decided: Assigned to **Pool L** (`'verb/pickup' => ['L']` in `lib/AAPP/Tests.pm`, Epoch E1 actions in single-repo schema); `t/core/pickup.t` executes in fixture-free core isolation.
* [x] **Question 6:** Stdin plain-text fallback vs strict JSON? Decided: Strict JSON only via `AAPP::JSON` (fail closed). Plain-text fallback dropped per clean-break invariant.

---

## 📦 6. Change Log & Refinement History
* **2026-11-05:** Plan implementation completed and archived to done/.
* **2026-11-04:** Plan activated into ⚡ In Development via start.
* **2026-11-04:** Plan locked and frozen into 🔷 Frozen via freeze.
* **2026-11-04:** Deferred templates/AGENTS.md to P-112 amendment to resolve activation gate collision with in-flight P-119.
* **2026-11-03:** `lib/AAPP/Tests.pm` leaves Out of Bounds (the guard vetoes an out-of-bounds file before an approved request); it is in neither list, and its change goes through a P-112 amendment.
* **2026-11-03:** `lib/AAPP/Tests.pm` moves from Target Files to Out of Bounds; its change goes through a P-112 amendment.
*Tracks how the plan evolved across sessions.*
* **2026-11-03:** Refined blueprint: added content fingerprint guard for index addressing, restricted title search fragments to list, established strict JSON ingress for stdin, delegated Health/Text/Status parsers to AAPP::Pickup, and added Status.pm and event telemetry documentation targets.
* **2026-11-02:** Integrated test engine mapping: assigned `verb/pickup` to Pool L in `lib/AAPP/Tests.pm` and Epoch E1 in single-repo schema; added `t/core/pickup.t` contract and updated Target Files.
* **2026-11-02:** Refined blueprint with 4-field date-first line format (`Date : Title : file : description`), dynamic category discovery under `sort/<category>/`, flagless `stdin` JSON ingress with automatic detail file creation, age triage filters, and atomic `draft` promotion bridge; resolved Questions 1–4; established execution checklist and blast radius target files.
* **2026-10-28:** Plan absorbed into group P-111 from P-140.
* **2026-10-27:** Drafted as the pickup member of P-140; line format and commands settled in chat.
