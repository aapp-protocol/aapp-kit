# 🗺️ Plan P-227: Plan Document Header Module
* **Created:** 2026-11-25 | **Last Refined:** 2026-11-25
* **Target Issue / Milestone:** none
* **Plan ID:** P-227
* **Changelog:** Changed: plan documents split into a shared header module, Blast Radius and ledger line modules, and per-kind body modules
* **Commit Mode:** microcommits
* **Changelog Mode:** plan
* **Status:** 🟣 Under Review
* **Base:** none
* **Commits:** none
<!-- AAPP-PROTOCOL:START v0.9.0 -->
<!-- AAPP-PROTOCOL:END -->

---

## 1. Context & Architectural Goal
A plan, a group plan and a mini plan share almost the whole header (a few fields differ per kind), the Blast Radius section (plans, groups, mini plans) and the amendment lines (plans and groups). Today all of it lives in `AAPP::Doc::Plan`: about 23 of its 58 functions (~460 of ~1,430 lines) are header or generic work, so reading a group plan loads the whole plan body, and the group kind (P-153's `AAPP::Doc::Group`) can only sit on `Doc::Plan`.

**Goal:** each shared part in one module, each body in its kind's module; save writes the header, then the body. A pure move: function bodies, names, arguments and returns stay as they are; only callers change their package prefix or reader. Runs after group P-204 lands and after P-228 (fences held as one item in the cut, #292), so the move works on a document already cut into sections and fence items.

---

## 2. Technical Blueprint

### 2.1 Modules
| Module | Parent | Owns |
| :--- | :--- | :--- |
| `AAPP::Doc` | — | Generic, unchanged: read, lines, headings, fences, the forms, save, move, the hash record |
| `AAPP::Doc::Head` (`NEW`) | `AAPP::Doc` | The plan-document header and the section access every kind shares (§2.2) |
| `AAPP::Doc::Targets` (`NEW`) | functions | The Blast Radius lines: `target_path`, `target_parse`, `target_render`, `owner_target_parse`, `$TARGETS_HEADING`, `$OOB_HEADING` |
| `AAPP::Doc::Ledger` (`NEW`) | functions | The amendment lines: `request_parse`, `request_render`, `%LEDGER_SERIES`, `ledger_number`, `decision_parse`, `decision_render`, `deviation_parse`, `deviation_render`, `owner_record_parse`, and any line kind P-204's members add (P-208's correction lines) |
| `AAPP::Doc::Plan` | `AAPP::Doc::Head` | The plan body: `@HEADERS`, `section_key`, `default_heading`, `add_section`, `lock_marked`, `order_check`, `_lines_check`, `finding_*`, `fix_*` (plans and mini plans) |
| `AAPP::Doc::Group` | `AAPP::Doc::Head` | The group body (P-153); only its parent line changes |

### 2.2 `AAPP::Doc::Head`
Moved from `Doc::Plan` unchanged:
- **Kinds and fields:** `@KINDS`, `%FIELDS` (each kind's ordered field list), `kind_of_title`, `kind`, `title`, `title_name`.
- **The head block:** `cut`, `_cut_head`, `_index_head`, `_head_item`, `field_parse`, `field_render`, `render_item`, `field`, `field_names`, `set_field`, `_dirty`, `_field_slot`.
- **Header values:** `blocked_on_parse`, `blocked_on_render`, `commits_parse`, `commits_render`, `base_parse`, `base_render`, `_sha_entry`.
- **The protocol block:** `$PROTOCOL_START`, `$PROTOCOL_END`, `protocol_lines`, `protocol_version`, `marker_pair`, `protocol_fill`, `protocol_filled`, `protocol_empty`.
- **Custom fields and save:** `$CUSTOM_MARKER`, `$CUSTOM_HEADING`, `save`, `_move_custom_fields`.
- **Sections by name:** `section_of_line`, `section`, `sections`, `section_lines`, `section_list`, `remove_section`, `sub_blocks`, `sub_block`, `_content_end`, `sub_append`, `add_sub`, `add_section_before`, `replace_line`, `remove_line`, `_line_at`, `change_log_add`, `open_questions`.

New, the only new code:
- **The one reader:** `AAPP::Doc::Head->plan_read($file)` and `from_text($text, $file)` read the title and bless the document into its kind's class: `plan`, `fix` and `amendment` into `AAPP::Doc::Plan`, `group` into `AAPP::Doc::Group`; an unknown title stays `AAPP::Doc::Head`. `plan_read` keeps its name (`read` is a Perl built-in).
- **A default `section_key`:** the heading's own name, glyph and number removed; a kind with default sections overrides it (`Doc::Plan` with `@HEADERS`, `Doc::Group` with its own).

### 2.3 Callers
- Function calls change their package prefix only: about 155 in `lib/` and 85 in `t/` (snapshot 2026-11-25; P-204 changes the callers, so the scan is redone before freeze).
- Every `AAPP::Doc::Plan->plan_read` / `from_text` becomes `AAPP::Doc::Head->plan_read` / `from_text` (about 21 in `lib/`, 25 in `t/`).
- Method calls on a document (`->field`, `->set_field`, `->sub_block`, … about 230) stay unchanged: inherited.
- A group read loads `Doc`, `Doc::Head`, `Doc::Targets`, `Doc::Ledger` and `Doc::Group`, never `Doc::Plan`.

### 2.4 Out of scope
- `AAPP::State` keeps its view and readers (`_view`, `_subsection_lines`, …); "State reports, never parses" is a plan of its own.
- `AAPP::Ledger` (P-167, ledger files) is unrelated: no `Doc` layer.
- The doc-header updater (missing protocol markers and doc-header lines across `current/`, `done/`, `aborted/`) is the first plan of the `aapp-adm` companion, an administrative tool outside the kit; it runs before this plan's strict reader lands.

### 🔄 Migration & Compatibility Strategy
- **Compatibility Mode**: `Clean Break` (Default)
- **Fallback Inventory**: `None (Clean Break)` — no forwarding subs or package aliases in `Doc::Plan`; every caller names the new module.

---

## 🔨 3. Implementation Steps & Execution Checklist

### 🧪 Required Tests (Failure & Boundary Assertions)
> Test assertions that must fail before implementation and pass upon completion. Format: `path::test_name -> asserts <condition>`
- [ ] `t/core/doc_head.t::test_reader_blesses_by_kind` -> a plan, fix and amendment read as `AAPP::Doc::Plan`, a group as `AAPP::Doc::Group`
- [ ] `t/core/doc_head.t::test_group_read_loads_no_plan_body` -> after reading a group in a fresh process, `AAPP/Doc/Plan.pm` is not in `%INC`
- [ ] `t/core/doc_head.t::test_save_writes_head_then_body` -> a plan and a group save byte-identical after a read
- [ ] `t/core/doc_head.t::test_default_section_key` -> without a kind's override, the key is the heading's own name

Moved with their functions, names unchanged: from `t/core/doc_plan.t` to `t/core/doc_head.t`: `test_headings_by_name`, `test_level3_inside_their_section`, `test_sections_added_and_removed_keep_sub_blocks`, `test_head_block_fields`, `test_kind_from_the_title`, `test_custom_block`, `test_protocol_fill_replaces_exactly`, `test_protocol_fill_writes_version_line`, `test_protocol_fill_is_idempotent`, `test_protocol_refuses_missing_duplicate_or_misordered_markers`, `test_protocol_empty_keeps_markers`; to `t/core/doc_ledger.t`: `test_ledger_number_forms`, `test_request_line_has_no_owner_part` and P-208's correction tests; `test_line_kinds_round_trip` is cut into one per module (`doc_head.t` header values, `doc_targets.t` Target Files lines, `doc_ledger.t` amendment lines, `doc_plan.t` findings and fixes).

Checked unchanged: the other tests of `t/core/doc_plan.t` (sections by `@HEADERS`, order check, standard plan round trip, the lease tests), `t/core/doc.t`, and every test file whose only change is a package prefix (the full suite).

### Phase 1: `AAPP::Doc::Head`
- [ ] Task 1.1: Move the header, protocol, custom-field and section functions (§2.2) into `lib/AAPP/Doc/Head.pm`; `Doc::Plan` and `Doc::Group` take it as parent; the reader and the default `section_key`. Tests: `t/core/doc_head.t` (new and moved), contract `lib/docs/core/doc_head.md`.
- [ ] Task 1.2: Every reader call and every header function prefix to `AAPP::Doc::Head` (§2.3). Suite green.

### Phase 2: `AAPP::Doc::Targets`
- [ ] Task 2.1: Move the Blast Radius lines; every caller's prefix. Tests: `t/core/doc_targets.t`, contract `lib/docs/core/doc_targets.md`. Suite green.

### Phase 3: `AAPP::Doc::Ledger`
- [ ] Task 3.1: Move the amendment lines (P-208's included); every caller's prefix. Tests: `t/core/doc_ledger.t`, contract `lib/docs/core/doc_ledger.md`. Suite green.

### Phase 4: Verification & Documentation
- [ ] Task 4.1: `lib/docs/core/doc_plan.md` and `lib/docs/core/doc.md` follow the moved tests; `lib/docs/verbs/amend.md` its module name.
- [ ] Task 4.2: `ARCHITECTURE.md` (structure tree, the plan text owner) and `.agents/CODEMAP.md` (`Doc::Head`, `Doc::Targets`, `Doc::Ledger`, `Doc::Plan`, `Doc::Group` lines).
- [ ] Task 4.3: Full suite (`./aapp test strict quiet`); log every finding outside the Target Files as an issue (`aapp issue log`).

---

## 💥 4. Blast Radius & System Boundaries

### 📂 Target Files (Modifications & Additions)
> Snapshot of 2026-11-25; the caller scan is redone on the development branch after P-204 lands (§5).
- [ ] `NEW FILE` -> `lib/AAPP/Doc/Head.pm` -> The header, protocol block, custom fields, sections by name, the reader.
- [ ] `NEW FILE` -> `lib/AAPP/Doc/Targets.pm` -> The Blast Radius lines.
- [ ] `NEW FILE` -> `lib/AAPP/Doc/Ledger.pm` -> The amendment lines.
- [ ] `NEW FILE` -> `lib/docs/core/doc_head.md` -> Its contract.
- [ ] `NEW FILE` -> `lib/docs/core/doc_targets.md` -> Its contract.
- [ ] `NEW FILE` -> `lib/docs/core/doc_ledger.md` -> Its contract.
- [ ] `NEW FILE` -> `t/core/doc_head.t` -> Its tests.
- [ ] `NEW FILE` -> `t/core/doc_targets.t` -> Its tests.
- [ ] `NEW FILE` -> `t/core/doc_ledger.t` -> Its tests.
- [ ] `lib/AAPP/Doc/Plan.pm` -> The plan body only.
- [ ] `lib/AAPP/Doc/Group.pm` -> Parent `AAPP::Doc::Head`.
- [ ] `lib/AAPP/Doc.pm` -> The reader reference in its comments.
- [ ] `lib/AAPP/State.pm` -> Reader and prefixes.
- [ ] `lib/AAPP/Plan.pm` -> Reader and prefixes.
- [ ] `lib/AAPP/Config.pm` -> Reader and prefixes.
- [ ] `lib/AAPP/Health.pm` -> Reader and prefixes.
- [ ] `lib/AAPP/GroupDocs.pm` -> Reader.
- [ ] `lib/AAPP/Issue.pm` -> Prefixes.
- [ ] `lib/AAPP/MiniPlan.pm` -> Reader and prefixes.
- [ ] `lib/AAPP/Review.pm` -> Prefixes.
- [ ] `lib/AAPP/TestRepo.pm` -> Reader and prefixes.
- [ ] `lib/AAPP/Tests.pm` -> Reader and prefixes; `%LIBRARIES` gains `doc_head`, `doc_targets`, `doc_ledger`.
- [ ] `lib/AAPP/Hooks/PreCommit.pm` -> Reader and prefixes.
- [ ] `lib/AAPP/Hooks/PostRewrite.pm` -> Reader and prefixes.
- [ ] `lib/AAPP/Runner/Amend.pm` -> Prefixes.
- [ ] `lib/AAPP/Runner/Offline.pm` -> Reader.
- [ ] `lib/AAPP/Runner/Release.pm` -> Reader.
- [ ] `lib/AAPP/Runner/Plan/Commit.pm` -> Reader.
- [ ] `lib/AAPP/Runner/Plan/Done.pm` -> Reader and prefixes.
- [ ] `lib/AAPP/Runner/Plan/Freeze.pm` -> Prefixes.
- [ ] `lib/AAPP/Runner/Plan/Rebase.pm` -> Prefixes.
- [ ] `lib/AAPP/Runner/Plan/Start.pm` -> Reader.
- [ ] `lib/docs/core/doc.md` -> Moved test lines.
- [ ] `lib/docs/core/doc_plan.md` -> Moved test lines.
- [ ] `lib/docs/verbs/amend.md` -> Module name.
- [ ] `t/core/doc_plan.t` -> Tests moved out.
- [ ] `t/core/pre-commit.t` -> Prefixes.
- [ ] `t/core/plan_resolver.t` -> Prefixes.
- [ ] `t/core/write-guard.t` -> Prefixes.
- [ ] `t/core/test_repo.t` -> Reader and prefixes.
- [ ] `t/core/install.t` -> Reader and prefixes.
- [ ] `t/core/miniplan.t` -> Prefixes.
- [ ] `t/core/issue_id.t` -> Prefixes.
- [ ] `t/core/hooks.t` -> Prefixes.
- [ ] `t/core/event_telemetry.t` -> Prefixes.
- [ ] `t/core/worktree_hooks.t` -> Prefixes.
- [ ] `t/actions/E0.pm` -> Prefixes.
- [ ] `t/actions/E1.pm` -> Prefixes.
- [ ] `t/actions/E6.pm` -> Prefixes.
- [ ] `t/verb/commit.t` -> Reader and prefixes.
- [ ] `t/verb/review.t` -> Reader and prefixes.
- [ ] `t/verb/plan_restore.t` -> Reader and prefixes.
- [ ] `t/verb/amend.t` -> Prefixes.
- [ ] `t/verb/issue.t` -> Prefixes.
- [ ] `t/verb/offline.t` -> Prefixes.
- [ ] `t/verb/companion.t` -> Prefixes.
- [ ] `t/verb/plan/commit.t` -> Reader and prefixes.
- [ ] `t/verb/plan/done.t` -> Prefixes.
- [ ] `t/verb/plan/start.t` -> Reader and prefixes.
- [ ] `t/verb/plan/draft.t` -> Reader and prefixes.
- [ ] `t/verb/plan/freeze-start.t` -> Reader and prefixes.
- [ ] `t/verb/plan/rename.t` -> Reader.
- [ ] `t/verb/plan/tdd.t` -> Reader.
- [ ] `t/verb/plan/rebase.t` -> Prefixes.
- [ ] `t/verb/plan/block.t` -> Prefixes.
- [ ] `t/verb/plan/unblock.t` -> Prefixes.
- [ ] `ARCHITECTURE.md` -> Structure tree and the plan text owner.
- [ ] `.agents/CODEMAP.md` -> The document modules' lines.

### 🧪 Required Test Files
- [ ] `t/core/doc_head.t` -> The header module and the reader.
- [ ] `t/core/doc_targets.t` -> The Blast Radius lines.
- [ ] `t/core/doc_ledger.t` -> The amendment lines.
- [ ] `t/core/doc_plan.t` -> The plan body.

### 🛑 Out of Bounds (Do Not Touch)
- [ ] `lib/AAPP/Ledger.pm` -> Ledger files (P-167) have no `Doc` layer.

---

## ❓ 5. Open Questions (Optional / Gate)
* [ ] **Caller scan (gate, before freeze):** after P-204 lands, redo the scan on the development branch (every `AAPP::Doc::Plan::` call, every `AAPP::Doc::Plan->plan_read` / `from_text`, in `lib/`, `t/`, `aapp`); Target Files and §2.3's counts follow it; add what P-204's members put into `Doc::Plan` to §2.1; refine P-165 and P-172 to the new module names if they are still open.

---

## 📦 6. Change Log & Refinement History
* **2026-11-25:** Runs after P-228 (fence items in the cut).
* **2026-11-25:** Drafted while P-153 builds `AAPP::Doc::Group` on `AAPP::Doc::Plan`: the header to `AAPP::Doc::Head`, the Blast Radius lines to `AAPP::Doc::Targets`, the amendment lines to `AAPP::Doc::Ledger`, the bodies in their kind modules; a pure move after group P-204 lands.
