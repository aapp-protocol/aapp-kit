# 🗺️ Plan P-229: State Reports Never Parses
* **Created:** 2026-11-26
* **Last Refined:** 2026-11-26
* **Target Issue:** none
* **Plan ID:** P-229
* **Changelog:** Changed: AAPP::State reports repository facts only; plan documents are read through their type modules, with no State step between
* **Commit Mode:** microcommits
* **Changelog Mode:** plan
* **Status:** 🟣 Under Review
* **Base:** none
* **Commits:** none
<!-- AAPP-PROTOCOL:START v0.9.0 -->
<!-- AAPP-PROTOCOL:END -->

---

## 1. Context & Architectural Goal
`AAPP::State` (2,529 lines, 126 subs) holds work that is not its own. About 40 of its subs read plans: a per-process copy of each document (`_view`, bare lines per section, flattened from the document) and readers that parse what the type modules own: header values, ledger lines, Target Files and Out of Bounds, required tests, sections and progress, with fence scans of their own. Callers go through State to read one header value, and State's tests check parsing that belongs to the type modules.

**Goal:** one cleaning pass of `AAPP::State`. Its plan readers leave; callers read a plan through its type modules (`Doc::Head`, `Doc::Targets`, `Doc::Ledger`, `Doc::Plan`, `Doc::Group`, as P-227 builds them), e.g. a header value by `$doc->header($name)`, with no State step between. The document is read once, by the `AAPP::Doc` reader: its type's module holds the full list of lines, and the sections `cut_sections` gives are passed as lists to the parsers that own them (`Doc::Targets`, `Doc::Ledger`, the type's body parser). No module reads a plan again or keeps a copy of it: the caller that read the document holds it and passes it on. State holds facts about the repository and the process at that moment, never a worker distribution engine: the repository's state (the plans root, the plan lists, branches, worktrees, buffers), never plan lines or header values; it may compound numbers (counts across plans) from what the `Doc::` modules answer, and parses nothing. The tests written for the readers that leave go with them. Runs after P-227 and after group P-166 (ledger files to `AAPP::Ledger`), so one pass covers what both leave in State.

---

## 2. Technical Blueprint

### 2.1 What leaves `AAPP::State` (snapshot 2026-11-26, develop; calls in `lib/` and `t/`)
| Group | State subs today | Calls |
| :--- | :--- | :--- |
| Header values | `plan_field` (91), `plan_id` (12), `plan_commits` (14), `plan_base` (5), `plan_base_branch` (13), `plan_worktree` (11), `plan_also_closes` (2), `plan_emergency_hotfix_count` (1), `plan_changelog_decl` (9), `effective_status` (2), `header_lines` | ~165 |
| Type | `is_group_plan` (36), `plan_kind` | 36 |
| Ledger lines | `amend_requests` (17), `amend_decisions` (3), `amend_deviations` (2), `parse_request` (4), `request_holders` (5), `granted_paths` (2), `claims_for_path` (3), `open_ledgers` (1), `ledger_file` | ~37 |
| Target Files and Out of Bounds | `plan_target_paths` (36), `plan_oob_paths` (1), `oob_covered` (2), `text_section_paths` (2), `_section_paths`, `_paths_in` | ~41 |
| Required tests | `plan_required_test_files` (2), `plan_has_required_test_files` (2), `plan_required_tests`, `plan_tdd_correspondence` (3) | ~7 |
| Sections and progress | `plan_section` (3), `plan_progress` (1), `group_members` (8), `_subsection_lines`, `_sub_lines` | ~12 |
| The copy | `_view` | — |

The issue ledger and work queue readers and the issue id counters leave State with group P-166 (`P-171` §2.2, §2.2a, §2.2c).

A sub that only counts (`plan_emergency_hotfix_count`, `plan_progress`) may stay in State as a number it compounds from the `Doc::` modules' answers (§2.3); its parsing leaves.

### 2.2 One read, no copy
- `_view` and its cache (`%plan_views`) leave: no second list of a document exists anywhere.
- A caller reads a plan with `AAPP::Doc::Head->plan_read` and holds the document; what it needs it asks of the document (`header()`, `type()`) or of the parser owning a section, given that section's list. `status` reads each plan once and takes most of what it shows from `header()`.
- `forget` keeps only the repository facts' cache.

### 2.3 What stays in `AAPP::State`
- Each document's facts at load time (its file, type, Status as read), so a later change in the same process cannot use a changed header to escape its lock: a document loaded frozen or in development may not change its locked sections even if its Status was set later (the save path asks State; §5).
- Numbers it compounds from the parsers' answers, as statistics of that moment (a plan's progress, its emergency hotfix count, its amendment requests by state from `Doc::Ledger`, the board's totals): it asks, it never parses, and keeps no rows.
- The repository facts: `plans_root`, the plan lists (`current_plans`), branches, worktrees, buffers.

### 2.4 Settings readers go to `AAPP::Config`
Reading a setting is configuration, not repository state: `commit_mode`, `changelog_mode` and `subject_max_len` move from `AAPP::State` to `AAPP::Config`, names and behaviour unchanged, with every caller. `plan_commit_mode` returns `commit_mode()` (one setting for every plan): it leaves, and its callers call `AAPP::Config::commit_mode`. Their tests in `t/core/aapp_lib.t` follow to `AAPP::Config`'s contract.

### 2.5 Other work that is not State's
Each moves with every caller, names and behaviour unchanged, its tests to the new module's contract:
- **Plan id allocators** (`next_plan_id`, `allocate_plan_id` with its `aapp-planid` provider step, `normalize_plan_id`) go to `AAPP::Plan`, on `AAPP::Util`'s counter (`P-171` §2.2c).
- **The issue text store** (`issue_text_file`, `issue_text_get`, `issue_text_counts`, `issue_notes_counted`, `_issue_meta`) goes to `AAPP::Issue`; `state_file`, the per-machine state path, goes to `AAPP::Paths`.
- **The file cache** (`file_lines`, `forget`'s file part) goes to `AAPP::Util`; `forget` keeps only the repository facts' cache (§2.2).
- **Shared documents:** `is_shared_doc`, a path rule, goes to `AAPP::Paths`.
- **The plan resolver** (`resolve_plan_path`, `_scope_files`, `_name_glob`, `_find_plan_path`), as `P-170` leaves it, goes to `AAPP::Plan`.

### 🔄 Migration & Compatibility Strategy
- **Compatibility Mode**: `Clean Break` (Default)
- **Fallback Inventory**: `None (Clean Break)` — no forwarding subs in State; every caller reads through the type modules.

---

## 🔨 3. Implementation Steps & Execution Checklist

### 🧪 Required Tests (Failure & Boundary Assertions)
> Test assertions that must fail before implementation and pass upon completion. Format: `path::test_name -> asserts <condition>`
- [ ] Written with the design (§5).

### Phase 1: One read
- [ ] Task 1.1: `_view` and `%plan_views` leave; callers read the document once and hold it (§2.2).

### Phase 2: The readers, one group at a time (§2.1)
- [ ] Task 2.1: Header values and the type: callers read `header()` / `type()` on the cached document.
- [ ] Task 2.2: Ledger lines.
- [ ] Task 2.3: Target Files and Out of Bounds.
- [ ] Task 2.4: Required tests, sections and progress.
- [ ] Task 2.5: The settings readers to `AAPP::Config`; `plan_commit_mode` leaves (§2.4).
- [ ] Task 2.6: The plan id allocators to `AAPP::Plan`, the issue text store to `AAPP::Issue`, `state_file` and `is_shared_doc` to `AAPP::Paths`, the file cache to `AAPP::Util`, the plan resolver to `AAPP::Plan` (§2.5).

### Phase 3: Verification & Documentation
- [ ] Task 3.1: State's tests for the readers that left go; the type modules' tests cover them.
- [ ] Task 3.2: `ARCHITECTURE.md` and `.agents/CODEMAP.md`: State's line.
- [ ] Task 3.3: Full suite (`./aapp test strict quiet`); log every finding outside the Target Files as an issue (`aapp issue log`).

---

## 💥 4. Blast Radius & System Boundaries

### 📂 Target Files (Modifications & Additions)
> Written from the caller scan after P-227 and group P-166 land (§5).
- [ ] `lib/AAPP/State.pm` -> Its plan readers leave; the cache holds the document.
- [ ] `ARCHITECTURE.md` -> State's role.
- [ ] `.agents/CODEMAP.md` -> State's line.
- [ ] `t/core/aapp_lib.t` -> The plan reader tests (`test_blockquote_not_parsed` … `test_extract_plan_section`, `test_parse_plan_commits`: `plan_target_paths`, `plan_oob_paths`, `plan_required_test_files`, `plan_required_tests`, `plan_has_required_test_files`, `plan_tdd_correspondence`, `plan_section`, `plan_commits`) go where `t/core/doc_targets.t` and `t/core/doc_plan.t` cover the same shapes, else move there; `test_subject_max_len` moves to `t/core/config.t`; `test_aapp_os_branches` and `test_pickup_entry_split` stay.
- [ ] `lib/docs/core/aapp_lib.md` -> Its test lines.
- [ ] `t/core/doc_targets.t` -> Takes the Target Files, Out of Bounds and Required Test Files shapes `aapp_lib.t` checks and it lacks.
- [ ] `lib/docs/core/doc_targets.md` -> Their test lines.
- [ ] `t/core/doc_plan.t` -> Takes the required tests, TDD correspondence, section and commit shapes `aapp_lib.t` checks and it lacks.
- [ ] `lib/docs/core/doc_plan.md` -> Their test lines.
- [ ] `t/core/config.t` -> `test_subject_max_len`; new tests for `commit_mode` and `changelog_mode`, which have no direct test (§2.4).
- [ ] `lib/docs/core/config.md` -> Their test lines.
- [ ] `t/core/plan_resolver.t` -> `test_get_plan_id` goes (`plan_id` leaves; `t/core/doc_head.t` reads header values); the resolver tests and the plan counter tests (`test_plan_counter_peek_and_allocate`, `test_normalize_plan_id`, `test_plan_id_provider`) call `AAPP::Plan`; `test_pair7_shared_docs_exempt` takes `is_shared_doc` from `AAPP::Paths` (§2.5).
- [ ] `lib/docs/core/plan_resolver.md` -> Its test lines name the new modules.
- [ ] `t/core/doc_group.t` -> `test_plan_kind` reads the type from the document, if `plan_kind` leaves with `is_group_plan`.
- [ ] `t/core/integrate.t` -> Its `AAPP::State::plan_field` read (the group's `Worktree`) through `header()`.
- [ ] `lib/AAPP/Tests.pm` -> The per-test reset clears the file cache in `AAPP::Util`; `%AAPP::State::plan_views` goes with `_view` (§2.2, §2.5).
- [ ] `t/actions/E0.pm` -> Checked: `plan_progress` stays a number State compounds (§2.3).

### 🛑 Out of Bounds (Do Not Touch)
- [ ] `lib/AAPP/Ledger.pm` -> Ledger files (P-167) have no `Doc` layer.

---

## ❓ 5. Open Questions (Optional / Gate)
* [ ] **Where each group goes:** for every group of §2.1, the document method that serves it and its owning module (e.g. ledger readers as `Doc::Ledger` functions over a document's section, Target Files paths in `Doc::Targets`, required tests and progress in `Doc::Plan`), and how a caller that holds no document today gets one (read it once where the command starts, and pass it on).
* [ ] **The load-time snapshot:** what State records per document at load (Status; a hash of each locked section?), who checks it at save (`AAPP::Doc::save`, `plan_edit`), and whether it lands here or in a plan of its own.
* [ ] **Caller scan (gate, before freeze):** after P-227 and group P-166 land, every call of the subs in §2.1 in `lib/`, `t/`, `aapp`; Target Files and the test inventory (new, altered, removed, checked unchanged) follow.

---

## 📦 6. Change Log & Refinement History
* **2026-11-26:** Drafted: State's plan readers and its copy of each document leave; a plan is read once by the `AAPP::Doc` reader and its sections passed as lists to the parsers that own them; State keeps the repository facts; after P-227 and group P-166.
