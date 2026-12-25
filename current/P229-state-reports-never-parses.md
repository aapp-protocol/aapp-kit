# 🗺️ Plan P-229: State Reports Never Parses
* **Created:** 2026-11-26
* **Last Refined:** 2026-12-25
* **Target Issue:** none
* **Plan ID:** P-229
* **Changelog:** Changed: AAPP::State reports repository facts only; plan documents are read through their type modules, with no State step between
* **Commit Mode:** microcommits
* **Changelog Mode:** plan
* **Status:** ⚡ In Development
* **Base:** `328e7f89` (develop)
* **Worktree:** .workspace/P229 (plan/P229-state-reports-never-parses)
* **Commits:** `adac134c`, `87f471bc`, `88c75fd9`, `3be1a2b5`, `d3bc3a83`, `69ce8c3e`, `63c24fae`, `83fd392a`, `2d4c062e`, `52e682c1`, `bf71bfce`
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
`AAPP::State` (2,529 lines, 126 subs) holds work that is not its own. About 40 of its subs read plans: a per-process copy of each document (`_view`, bare lines per section, flattened from the document) and readers that parse what the type modules own: header values, ledger lines, Target Files and Out of Bounds, required tests, sections and progress, with fence scans of their own. Callers go through State to read one header value, and State's tests check parsing that belongs to the type modules.

**Goal:** one cleaning pass of `AAPP::State`. Its plan readers leave; callers read a plan through its type modules (`Doc::Head`, `Doc::Targets`, `Doc::Ledger`, `Doc::Plan`, `Doc::Group`, as P-227 builds them), e.g. a header value by `$doc->header($name)`, with no State step between. The document is read once, by the `AAPP::Doc` reader: its type's module holds the full list of lines, and the sections `cut_sections` gives are passed as lists to the parsers that own them (`Doc::Targets`, `Doc::Ledger`, the type's body parser). No module reads a plan again or keeps a copy of it: the caller that read the document holds it and passes it on. State holds facts about the repository and the process at that moment, never a worker distribution engine: the repository's state (the plans root, the plan lists, branches, worktrees, buffers), never plan lines or header values; it may compound numbers (counts across plans) from what the `Doc::` modules answer, and parses nothing. The tests written for the readers that leave go with them. Runs after P-227 and after group P-166 (ledger files to `AAPP::Ledger`), so one pass covers what both leave in State.

---

## 2. Technical Blueprint

### 2.1 What leaves `AAPP::State`, and where it goes (snapshot 2026-12-25, develop; calls outside State in `lib/`, `t/`, `aapp`)
| Group | State subs today (calls) | Goes to |
| :--- | :--- | :--- |
| Header values | `plan_field` (93), `plan_id` (13), `plan_worktree` (13), `plan_base` (7), `plan_base_branch` (17), `plan_commits` (15), `_base_parts` | `$doc->header($name)`; `Base` and `Commits` through `Doc::Head`'s `base_parse` and `commits_parse` |
| Header facts | `effective_status` (2), `is_in_flight` (9), `plan_also_closes` (2), `plan_changelog_decl` (9) | New `Doc::Head` methods on the document |
| Type | `is_group_plan` (36), `plan_kind` (2) | `$doc->type` |
| Group | `group_members` (6), `group_landing` (12), `group_branch` (10) | `Doc::Group` (`members_order` serves `group_members`) |
| Target Files and Out of Bounds | `plan_target_paths` (35), `plan_oob_paths` (1), `oob_covered` (2), `text_section_paths` (2), `plan_required_test_files` (2), `plan_has_required_test_files` (2), `_section_paths`, `_section_views`, `_paths_in` | `Doc::Targets`, over the document's `section_list(...)` |
| Required tests and sections | `plan_required_tests` (0), `plan_tdd_correspondence` (3), `plan_section` (3), `_subsection_lines`, `_sub_lines` | `Doc::Plan` |
| Counts | `plan_progress` (1), `plan_emergency_hotfix_count` (1) | Stay in State as numbers compounded from the `Doc::` answers (§2.3) |
| Ledger lines and claims | `amend_requests` (19), `amend_corrections` (6), `amend_decisions` (3), `amend_refreshes` (7), `amend_deviations` (2), `parse_request` (4), `request_holders` (5), `granted_paths` (2), `claims_for_path` (3), `open_ledgers` (1), `ledger_file` (7) | New `AAPP::Amend` (§2.6) |
| The copy | `_view` | Leaves (§2.2) |

A caller with no document today reads the plan once where its command or hook starts (`AAPP::Doc::Head->plan_read`) and passes the document on (§2.2).

The issue ledger and work queue readers and the issue id counters leave State with group P-166 (`P-171` §2.2, §2.2a, §2.2c).

### 2.2 One read, no copy
- `_view` and its cache (`%plan_views`) leave: no second list of a document exists anywhere.
- A caller reads a plan with `AAPP::Doc::Head->plan_read` and holds the document; what it needs it asks of the document (`header()`, `type()`) or of the parser owning a section, given that section's list. `status` reads each plan once and takes most of what it shows from `header()`.
- `forget` leaves with the file cache (§2.5): it forgets one file, and State keeps no other per-file cache.

### 2.3 What stays in `AAPP::State`
- Each document's facts at load time (its file, type, Status as read), so a later change in the same process cannot use a changed header to escape its lock, is the design of a plan of its own; this plan adds none.
- Numbers it compounds from the parsers' answers, as statistics of that moment (a plan's progress, its emergency hotfix count, its amendment requests by state from `Doc::Ledger`, the board's totals): it asks, it never parses, and keeps no rows.
- The repository facts: `plans_root`, the plan lists (`current_plans`), branches, worktrees, buffers.

### 2.4 Settings readers go to `AAPP::Config`
Reading a setting is configuration, not repository state: `commit_mode`, `changelog_mode` and `subject_max_len` move from `AAPP::State` to `AAPP::Config`, names and behaviour unchanged, with every caller. `plan_commit_mode` returns `commit_mode()` (one setting for every plan): it leaves, and its callers call `AAPP::Config::commit_mode`. Their tests in `t/core/aapp_lib.t` follow to `AAPP::Config`'s contract.

### 2.5 Other work that is not State's
Each moves with every caller, names and behaviour unchanged, its tests to the new module's contract:
- **Plan id allocators** (`next_plan_id`, `allocate_plan_id` with its `aapp-planid` provider step, `normalize_plan_id`) go to `AAPP::Plan`, on `AAPP::Util`'s counter (`P-171` §2.2c).
- **The issue text store** (`issue_text_file`, `issue_text_get`, `issue_text_counts`, `issue_notes_counted`) goes to `AAPP::Issue`; `state_file`, the per-machine state path, goes to `AAPP::Paths`.
- **The file cache** (`%files`, `file_lines`, `forget`) goes to `AAPP::Util`, with its 33 `forget` callers (§2.2).
- **Shared documents:** `is_shared_doc`, a path rule, goes to `AAPP::Paths`.
- **The plan resolver** (`resolve_plan_path`, `_scope_files`, `_name_glob`, `_find_plan_path`, `_find_in_current`, `_find_in_ledgers`, `_scope_plans`, `_scope_ledgers`, `_ledger_call`, `_linked_file`), as `P-170` leaves it, goes to `AAPP::Plan`.

### 2.6 `AAPP::Amend`
The library of amendment requests across plans, named as `AAPP::Issue`, `AAPP::Pickup` and `AAPP::Review` are. It takes the ledger-line readers and the claims of §2.1: which ledger holds a plan's requests (`ledger_file`), a plan's requests, corrections, decisions, refreshes and deviations, and who holds a file (`claims_for_path`, `request_holders`, `granted_paths`, `open_ledgers`). Each line is parsed by `Doc::Ledger`; `AAPP::Amend` gathers the rows across documents and returns them. It calls the readers moved before it (header, type, Target Files), never State's plan readers. `AAPP::Runner::Amend` and every other caller call it. The ledger's heading names (`$LEDGER_HEADING`, `$REQUESTS_HEADING`, `$DECISIONS_HEADING`, `$REFRESHES_HEADING`, `$AMENDS_HEADING`) and `$HOLDING_STATE` move with it; `AAPP::Plan`, `AAPP::Hooks::PreCommit` and `AAPP::Tests` read them there.

### 🔄 Migration & Compatibility Strategy
- **Compatibility Mode**: `Clean Break` (Default)
- **Fallback Inventory**: `None (Clean Break)` — no forwarding subs in State; every caller reads through the type modules.

---

## 🔨 3. Implementation Steps & Execution Checklist

### 🧪 Required Tests (Failure & Boundary Assertions)
> Test assertions that must fail before implementation and pass upon completion. Format: `path::test_name -> asserts <condition>`
- [x] `t/core/doc_head.t::test_header_facts` -> asserts `effective_status`, `is_in_flight`, the Also Closes list and the declared changelog entry read from a document (a blocked plan with `(was ⚡ In Development)`, a plan in development, a frozen one).
- [x] `t/core/doc_group.t::test_group_landing_and_branch` -> asserts a group document's landing (`feature` when the field is missing) and its landing branch (the Feature Branch under `feature`, the Base branch under `parent`).
- [x] `t/core/config.t::test_commit_and_changelog_mode` -> asserts `AAPP::Config::commit_mode` and `changelog_mode`: their defaults and a set value.
- [x] `t/core/aapp_lib.t::test_state_parses_nothing` -> asserts none of the subs of §2.1 (but the counts), §2.4 and §2.5 is defined in `AAPP::State`.

**Test inventory**
- New: the four above.
- Moved: `aapp_lib.t`'s plan reader tests to `doc_targets.t` (`test_blockquote_not_parsed`, `test_foreign_subsection_ends_region`, `test_foreign_heading_after_oob`, `test_required_test_files_is_parsed`, `test_required_tests_checklist_not_parsed`, `test_new_file_marker_skipped`, `test_fenced_example_not_parsed`, `test_heading_outside_section4_not_parsed`, `test_oob_paths_parsed`, `test_parse_required_test_files`) and `doc_plan.t` (`test_parse_required_tests`, `test_validate_tdd_correspondence_matches`, `test_validate_tdd_correspondence_opted_out`, `test_extract_plan_section`, `test_parse_plan_commits`), each dropped where the target file already checks the same shape; `test_subject_max_len` to `config.t`.
- Removed: `plan_resolver.t::test_get_plan_id` (`doc_head.t` reads header values).
- Altered: `plan_resolver.t` (`test_plan_counter_peek_and_allocate`, `test_normalize_plan_id`, `test_plan_id_provider` and the resolver tests call `AAPP::Plan`; `test_pair7_shared_docs_exempt` calls `AAPP::Paths`); `doc_group.t::test_plan_kind` reads `$doc->type`; `integrate.t`'s group `Worktree` read goes through `header()`.
- Checked unchanged: `t/actions/E0.pm` (`plan_progress` stays in State); the verb suites (`t/verb/`), which run every moved reader through its command.

### Phase 1: One read
- [x] Task 1.1: `_view` and `%plan_views` leave; callers read the document once and hold it (§2.2).

### Phase 2: The readers, one group at a time (§2.1), each calling only readers already moved
- [x] Task 2.1: Header values, header facts, the type and the group readers: callers read `header()` / `type()` and the `Doc::Head` / `Doc::Group` methods on the document they hold.
- [x] Task 2.2: Target Files, Out of Bounds and required test files to `Doc::Targets`; required tests and sections to `Doc::Plan`; the counts stay in State, compounded from their answers.
- [x] Task 2.3: `AAPP::Amend` (§2.6): the ledger lines and claims, on the readers of Tasks 2.1 and 2.2.
- [x] Task 2.4: The settings readers to `AAPP::Config`; `plan_commit_mode` leaves (§2.4).
- [x] Task 2.5: The plan id allocators to `AAPP::Plan`, the issue text store to `AAPP::Issue`, `state_file` and `is_shared_doc` to `AAPP::Paths`, the file cache to `AAPP::Util`, the plan resolver to `AAPP::Plan` (§2.5).

### Phase 3: Verification & Documentation
- [x] Task 3.1: The test inventory of §3: moved, removed and altered tests with their contract lines; `grep` finds no call of a moved sub through `AAPP::State` in `lib/`, `t/`, `aapp`.
- [x] Task 3.2: `ARCHITECTURE.md`, `.agents/CODEMAP.md` and the verb contracts that name a moved sub (`amend.md`, `issue.md`, `status.md`), `doc.md` (`forget`), `util.md`, `doc_group.md`.
- [x] Task 3.3: Full suite (`./aapp test strict quiet`); log every finding outside the Target Files as an issue (`aapp issue log`).

---

## 💥 4. Blast Radius & System Boundaries

### 📂 Target Files (Modifications & Additions)
> From the caller scan of 2026-12-25 (every call of the subs of §2.1, §2.4, §2.5 through `AAPP::State` in `lib/`, `t/`, `aapp`, by name and through `lib_call('state', …)`).

**The modules that give and take**
- [ ] `lib/AAPP/State.pm` -> Its plan readers, settings readers, allocators, issue text store, file cache, shared-doc rule and resolver leave; the counts and the repository facts stay.
- [ ] `NEW FILE` -> `lib/AAPP/Amend.pm` -> The ledger lines and claims (§2.6).
- [ ] `lib/AAPP/Doc/Head.pm` -> The header facts (§2.1).
- [ ] `lib/AAPP/Doc/Group.pm` -> The group landing and landing branch.
- [ ] `lib/AAPP/Doc/Targets.pm` -> Target Files, Out of Bounds and required test file paths over a section list.
- [ ] `lib/AAPP/Doc/Plan.pm` -> Required tests, TDD correspondence, sections.
- [ ] `lib/AAPP/Config.pm` -> The settings readers (§2.4).
- [ ] `lib/AAPP/Paths.pm` -> `state_file`, `is_shared_doc`.
- [ ] `lib/AAPP/Util.pm` -> The file cache.
- [ ] `lib/AAPP/Plan.pm` -> The plan id allocators and the resolver; its own calls and the ledger heading names.
- [ ] `lib/AAPP/Issue.pm` -> The issue text store; its own calls.

**The callers (read the document once, call the new homes)**
- [ ] `lib/AAPP/CommitEngine.pm` -> `forget`.
- [ ] `lib/AAPP/Doc.pm` -> `forget`.
- [ ] `lib/AAPP/Lease.pm` -> `forget`.
- [ ] `lib/AAPP/Ledger.pm` -> Its one `forget` call only; ledger files keep no `Doc` layer (P-167).
- [ ] `lib/AAPP/Pickup.pm` -> `forget`.
- [ ] `lib/AAPP/Governance.pm` -> Its State call.
- [ ] `lib/AAPP/Health.pm` -> `file_lines` and its plan reads.
- [ ] `lib/AAPP/MiniPlan.pm` -> Its plan reads.
- [ ] `lib/AAPP/Review.pm` -> Its plan reads.
- [ ] `lib/AAPP/Hooks/PreCommit.pm` -> Its plan reads and the ledger heading.
- [ ] `lib/AAPP/Hooks/WriteGuard.pm` -> Its plan reads and claims.
- [ ] `lib/AAPP/Hooks/PostRewrite.pm` -> Its State call.
- [ ] `lib/AAPP/Runner/Amend.pm` -> `AAPP::Amend`.
- [ ] `lib/AAPP/Runner/Commit.pm` -> Its plan reads.
- [ ] `lib/AAPP/Runner/Commit/Adopt.pm` -> Its State call.
- [ ] `lib/AAPP/Runner/Commit/Request.pm` -> Its plan reads and claims.
- [ ] `lib/AAPP/Runner/Group.pm` -> Its plan reads.
- [ ] `lib/AAPP/Runner/Group/Add.pm` -> Its plan reads.
- [ ] `lib/AAPP/Runner/Group/Check.pm` -> Its plan reads.
- [ ] `lib/AAPP/Runner/Group/Done.pm` -> Its plan reads.
- [ ] `lib/AAPP/Runner/Group/Info.pm` -> Its plan reads.
- [ ] `lib/AAPP/Runner/Group/Landing.pm` -> Its plan reads.
- [ ] `lib/AAPP/Runner/Group/List.pm` -> Its plan reads.
- [ ] `lib/AAPP/Runner/Group/Merge.pm` -> Its plan reads.
- [ ] `lib/AAPP/Runner/Group/Refresh.pm` -> Its plan reads.
- [ ] `lib/AAPP/Runner/Group/Remove.pm` -> Its plan reads.
- [ ] `lib/AAPP/Runner/Group/Start.pm` -> Its plan reads.
- [ ] `lib/AAPP/Runner/Issue/Abort.pm` -> Its State call.
- [ ] `lib/AAPP/Runner/Issue/Branch.pm` -> Its State call.
- [ ] `lib/AAPP/Runner/Issue/Close.pm` -> Its plan reads.
- [ ] `lib/AAPP/Runner/Issue/Fix.pm` -> Its plan reads.
- [ ] `lib/AAPP/Runner/Issue/Hotfix.pm` -> Its plan reads.
- [ ] `lib/AAPP/Runner/Offline.pm` -> Its State calls.
- [ ] `lib/AAPP/Runner/Pickup.pm` -> Its State call.
- [ ] `lib/AAPP/Runner/Pickup/Commit.pm` -> Its State call.
- [ ] `lib/AAPP/Runner/Pickup/Draft.pm` -> Its State call.
- [ ] `lib/AAPP/Runner/Plan.pm` -> Its plan reads.
- [ ] `lib/AAPP/Runner/Plan/Abort.pm` -> Its plan reads and claims.
- [ ] `lib/AAPP/Runner/Plan/Active.pm` -> Its plan reads.
- [ ] `lib/AAPP/Runner/Plan/Block.pm` -> Its plan reads.
- [ ] `lib/AAPP/Runner/Plan/Closes.pm` -> Its plan read.
- [ ] `lib/AAPP/Runner/Plan/Commit.pm` -> Its plan reads.
- [ ] `lib/AAPP/Runner/Plan/ConflictCheck.pm` -> Its plan reads.
- [ ] `lib/AAPP/Runner/Plan/ConflictFree.pm` -> Its plan reads.
- [ ] `lib/AAPP/Runner/Plan/Done.pm` -> Its plan reads.
- [ ] `lib/AAPP/Runner/Plan/Draft.pm` -> Its plan reads and the allocator.
- [ ] `lib/AAPP/Runner/Plan/Freeze.pm` -> Its plan reads.
- [ ] `lib/AAPP/Runner/Plan/FreezeStart.pm` -> Its plan reads.
- [ ] `lib/AAPP/Runner/Plan/Rebase.pm` -> Its plan reads.
- [ ] `lib/AAPP/Runner/Plan/Start.pm` -> Its plan reads.
- [ ] `lib/AAPP/Runner/Plan/Status.pm` -> Its plan reads.
- [ ] `lib/AAPP/Runner/Plan/Unblock.pm` -> Its plan reads.
- [ ] `lib/AAPP/Runner/Review/Draft.pm` -> `file_lines` and its plan reads.
- [ ] `lib/AAPP/Runner/Status.pm` -> Its plan reads.
- [ ] `lib/AAPP/Tests.pm` -> The per-test reset clears `AAPP::Util`'s file cache; `%AAPP::State::plan_views` goes; the ledger heading from `AAPP::Amend`.

**Tests and their contracts**
- [ ] `t/core/aapp_lib.t` -> The plan reader tests and `test_subject_max_len` leave (§3 inventory); `test_state_parses_nothing`; `test_aapp_os_branches` and `test_pickup_entry_split` stay.
- [ ] `lib/docs/core/aapp_lib.md` -> Its test lines; it no longer names State's readers.
- [ ] `t/core/doc_targets.t` -> The moved Target Files, Out of Bounds and required test file tests.
- [ ] `lib/docs/core/doc_targets.md` -> Their test lines.
- [ ] `t/core/doc_plan.t` -> The moved required tests, TDD, section and commit tests.
- [ ] `lib/docs/core/doc_plan.md` -> Their test lines.
- [ ] `t/core/doc_head.t` -> `test_header_facts`.
- [ ] `lib/docs/core/doc_head.md` -> Its test line.
- [ ] `t/core/doc_group.t` -> `test_group_landing_and_branch`; `test_plan_kind` reads `$doc->type`.
- [ ] `lib/docs/core/doc_group.md` -> Their test lines.
- [ ] `t/core/config.t` -> `test_subject_max_len`, `test_commit_and_changelog_mode`.
- [ ] `lib/docs/core/config.md` -> Their test lines.
- [ ] `t/core/plan_resolver.t` -> `test_get_plan_id` goes; the allocator and resolver tests call `AAPP::Plan`, `test_pair7_shared_docs_exempt` calls `AAPP::Paths`.
- [ ] `lib/docs/core/plan_resolver.md` -> Its test lines name the new modules.
- [ ] `t/core/integrate.t` -> The group's `Worktree` through `header()`.
- [ ] `t/actions/E0.pm` -> Checked: `plan_progress` stays in State.

**Documentation**
- [ ] `ARCHITECTURE.md` -> State's role; `AAPP::Amend`; the subs it names by their new modules.
- [ ] `.agents/CODEMAP.md` -> State's line, `AAPP::Amend`, the issue text store and `state_file` entries.
- [ ] `lib/docs/core/doc.md` -> `forget` in `AAPP::Util`.
- [ ] `lib/docs/core/util.md` -> The file cache; the resolver and allocators in `AAPP::Plan`.
- [ ] `lib/docs/verbs/amend.md` -> `ledger_file` in `AAPP::Amend`.
- [ ] `lib/docs/verbs/issue.md` -> `group_branch` in `Doc::Group`.
- [ ] `lib/docs/verbs/status.md` -> The board reads the plan documents.

### 🛑 Out of Bounds (Do Not Touch)
- [ ] `lib/AAPP/Ledger/` -> The ledger type modules (P-166) are not part of this pass.

### Amendments
- **DEV-1** 2026-12-25 · `lib/AAPP/Doc/Head.pm` · Doc::Head also gives plan_doc (empty document for a missing file), plan_id, status_slug, base, base_branch, commits, worktree and emergency_hotfixes, so the parsed header values have one reader each
- **DEV-2** 2026-12-25 · `lib/AAPP/Doc/Head.pm` · Doc::Head gains sub_lines (the lines under a level-3 heading, by name, in one section or all): the one reader Doc::Targets, Doc::Plan and AAPP::Amend share, as State's _sub_lines and _subsection_lines were
- **DEV-3** 2026-12-25 · `t/core/doc_head.t` · test_parse_plan_commits moves to doc_head.t, beside commits(), which Doc::Head owns, not doc_plan.t
- **DEV-4** 2026-12-25 · `lib/AAPP/Doc/Group.pm` · Doc::Group gains group_doc($file): a group's document, else an empty group (landing feature, no branch, no members), so the group readers serve any file as State's group_* did
- **DEV-5** 2026-12-25 · `lib/AAPP/Config.pm` · The Config plan_status_line/slug/text/is readers keep their file argument and read through plan_doc; callers holding a document use status_slug or header('Status')
- **DEV-6** 2026-12-25 · `lib/AAPP/State.pm` · plan_held_by takes the document, not the file; plan_progress keeps its file argument (t/actions/E0.pm calls it by file)
- **DEV-7** 2026-12-25 · `lib/AAPP/State.pm` · _view and the State readers leave after every caller reads the document, not first as Phase 1 orders, so each step keeps the suites green
- **DEV-8** 2026-12-25 · `lib/AAPP/Governance.pm` · check_gate reads title and Status from the document: it called AAPP::State::plan_title and plan_status, which do not exist, so a governance handler died
- **DEV-9** 2026-12-25 · `lib/AAPP/State.pm` · integrate_target leaves State: every caller reads base_branch() from the document, so it had none left
- **DEV-10** 2026-12-25 · `lib/AAPP/Health.pm` · The pickup routing check calls AAPP::IssueId::issue_id_body: it called AAPP::State::_id_body, which does not exist
- **DEV-11** 2026-12-25 · `lib/AAPP/Issue.pm` · plan_blocked_ids takes the document, and plan_progress takes the document its caller holds (file argument kept): status read each plan four times with no cache, 0.40s against 0.30s; now twice, 0.33s
- **R1** 2026-12-25 · P-229 · `t/core/issue_ledger.t` · Its state_call helper calls AAPP::State readers that P-229 moved out; nothing uses it now, so it goes — approved (Lorand Veres)

---

## ❓ 5. Open Questions (Optional / Gate)
* [x] **Where each group goes:** §2.1's last column, `AAPP::Amend` (§2.6), and the order of Phase 2.
* [x] **The load-time snapshot:** a plan of its own (§2.3).
* [x] **Caller scan:** done 2026-12-25; §4 Target Files and the §3 test inventory follow it.

---

## 📦 6. Change Log & Refinement History
* **2026-12-25:** Plan frozen and activated into ⚡ In Development via freeze-start.
* **2026-12-25:** Caller scan: §4 Target Files and the §3 Required Tests and test inventory written; `forget` leaves with the file cache; the ledger heading names move to `AAPP::Amend`; `lib/AAPP/Ledger.pm` is a target for its `forget` call.
* **2026-12-25:** Where each group goes (§2.1, `AAPP::Amend` §2.6) and Phase 2 order settled; the load-time snapshot goes to a plan of its own; §2.1 refreshed against develop.
* **2026-11-26:** Drafted: State's plan readers and its copy of each document leave; a plan is read once by the `AAPP::Doc` reader and its sections passed as lists to the parsers that own them; State keeps the repository facts; after P-227 and group P-166.
