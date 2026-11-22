# 🗺️ Plan P-182: Template Home And Draft Hooks
* **Created:** 2026-11-21 | **Last Refined:** 2026-11-22
* **Target Issue / Milestone:** #[Issue ID or Milestone] *(`aapp draft <slug> issue <num>` writes the issue ID here and links this plan in the issue's `Target Plan / Fix` cell — the issue stays open until the fix ships)*
* **Plan ID:** P-182
* **Changelog:** Changed: templates are read from the kit's templates folder only, through one resolver; aapp draft runs the refine hooks (kind draft) and post-draft leaves; the refine payload carries r_num and why; aapp.templateSync and .new copies removed
* **Commit Mode:** microcommits
* **Changelog Mode:** plan
* **Status:** ✅ Done
* **Base:** `e31d0aac` (feature/agent-lifecycle-checklists)
* **Worktree:** .workspace/P182 (plan/P182-template-home-and-draft-hooks)
* **Group:** P-173
* **Commits:** `9b7eab13`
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
Member 1 of group P-173 (*Agent Lifecycle Checklists*), before P-152 and P-174: both add templates, and both need to know where templates live and how they are found.

Today templates are copied into every project and found five different ways:
- `aapp init` copies `plan-template.md` into `.plans/` and `release_checklist.md` into `.plans/release/` (tier 1: drift kept as `.new`, flagged by `Adoption.pm`, checked by `Status.pm`).
- `aapp draft` (`AAPP::Plan::template_path`) looks in `AAPP_TEMPLATES`, the kit's `templates/`, this checkout's `templates/`, the primary checkout's `templates/`, and never in the project's `.plans/plan-template.md`, so a customized copy is ignored.
- `aapp pickup draft` (`Pickup/Draft.pm:186`) keeps its own list of four, `.plans/plan-template.md` last; `aapp review draft` (`Review/Draft.pm:18`) reads the kit's `templates/rfc-template.md` only; `Adoption.pm` reads the repository's `templates/`, else `AAPP_TEMPLATES`; `aapp init` reads `AAPP_TEMPLATES`, else the kit's `templates/`.

A template is a standard document the kit renders again and again; it belongs to the installed kit, in one place, read in place. A project customizes what is rendered through the hooks, and its own rules live in `.agents/PROJECT.MD`. `.agents/` holds what agents follow, never templates.

`aapp draft` also commits outside the refine path (`Draft.pm:294`, `plans_commit`), so no refine hook sees a draft; only the `post-draft` observer runs, with a payload of its own. And the refine payload lacks the `r_num` and `why` the logging spec gives it (`.plans/pickup/perl-port-logging-events-spec.md`, `post-refine`), so a strict-mode join through `aapp plan join` (`Join.pm:73`, P-130 §2.7) records its R-line without telling its observers which R it wrote, while `post-draft` does.

**Goal:** one template home, the kit's `templates/` in subfolders, read in place through one resolver; no template copied into a project; `aapp draft` through the refine hooks as kind `draft`, so a project shapes a new plan with `on-refine`; one refine payload for every kind, `r_num` and `why` included.

---

## 2. Technical Blueprint

### 2.1 What is a template, and what is not
| Kind | Files | After this plan |
| :--- | :--- | :--- |
| **Template** (rendered again and again) | `plan-template.md`, `group-template.md`, `rfc-template.md`; later P-152's `execution-invariants.md` and P-174's `refine-checklist.md` | read from the kit only; never copied into a project |
| **Seed** (copied once, then the project's own document) | `000-archive-ledger.md`, `done-issues-archive.md`, `issues.md`, `issues_road_map.md`, `plans_road_map.md`, `adoption.md`, `architecture.md`, `changelog.md`, `codemap.md`, `PROJECT.MD` | still copied when absent (tier 3); they become project data |
| **Managed document** (a project document with a kit-managed block) | `AGENTS.md`, `pickup.md`, `release_checklist.md` | tier 2: copied when absent, then only the kit's block between the protocol markers is refreshed by `aapp init`; the rest is the project's (the release checklist's own steps, deploy commands and hooks) |
| **Installed integration** | hook engines (`aapp-*`, `pre-commit`, `commit-msg`, `post-*`, `blast-radius-guard.sh`), `skills/`, `claude/` | unchanged and not moved in this plan |

### 2.2 The template home: the kit's `templates/`, in subfolders
- `templates/documents/`: `plan-template.md`, `group-template.md`, `rfc-template.md`.
- `templates/checklists/`: the checklists the kit renders (P-152 and P-174 add theirs here).
- `templates/seeds/`: the seeds of §2.1 and the three managed documents (`AGENTS.md`, `pickup.md`, `release_checklist.md`): every file `aapp init` writes into a project from a starter.
- The installed integration stays at the top of `templates/` and in `skills/`, `claude/`, as today (§2.1); moving it is not part of this plan.
- `aapp install` copies `templates/` with its subfolders, as it copies the folder today; its kit signature (`Install.pm`'s `has_kit_signature`, which decides whether an installer clone may be removed) looks for `templates/seeds/AGENTS.md`.
- The kit's release hook (`scripts/kit-on-release.sh`) updates the protocol version in every template under `templates/`, subfolders included (today `"$TEMPLATES_DIR"/*`, the top level only).

### 2.3 One resolver: `AAPP::Paths::template_path($relative)`
- `$relative` is the path under the templates home, subfolder included (`documents/plan-template.md`).
- The home is `$AAPP_TEMPLATES` when set (the tests' sandbox), else the kit's `templates/` (`AAPP::Paths::kit_dir`). Nothing else: no checkout `templates/`, no primary checkout, no project copy.
- A missing template refuses with one message naming the path and `aapp install`.
- Every caller uses it, and their own lists go: `AAPP::Plan::template_path` (removed), `Pickup/Draft.pm:186`, `Review/Draft.pm:18`, `Adoption.pm:272/285/678`, `Init.pm` (`$c->{templates}`), `Plan/Queue.pm:110` (the plans queue seed), `TestRepo.pm:223`.

### 2.4 No template in a project (clean break)
- `aapp init` stops writing `.plans/plan-template.md` (`Init.pm:473`, tier 1). `.plans/release/release_checklist.md` becomes a managed document (tier 2, `_sync_tier2` from `seeds/release_checklist.md`): copied when absent; on every `init` only its kit block (the versioning conventions between the protocol markers) is refreshed, and the project's steps outside it are never touched. Tier 1 sync (`_sync_tier1`) leaves, and with it everything only it served:
  - **`.new` files:** nothing writes one any more (tier 2 never did). `Adoption.pm`'s `TEMPLATE-DRIFT` rule leaves, and `aapp init` no longer writes or adds the `*.new` lines (`Template drift buffers (safe sync)`) in `.plans/.gitignore`.
  - **`aapp.templateSync`:** its `safe` and `strict` values acted on tier 1 only. The key leaves (`sync_mode`): the kit maintains the managed blocks of `AGENTS.md`, `pickup.md` and `release_checklist.md`, so `aapp init` always refreshes them as the kit evolves.
- `Status.pm`'s plan-template drift check (`_collect_templates`, `.plans/plan-template.md`) leaves; its `.agents/AGENTS.md` protocol-block check stays. `Plan/Status.pm`'s skip of a `plan-template.md` in `current/` leaves.
- Nothing detects, names or migrates an existing project copy. The copies in this repository are removed by hand in one manual plans commit when this plan lands (§5 Question 1).

### 2.5 Customization
- **A project's own checklist rules** live in `.agents/PROJECT.MD` (project-owned, never synced, read by every agent). The kit's checklists (P-152, P-174) end by pointing there; no copy, no hook.
- **Installed templates are the kit's:** `aapp install` replaces the installed `templates/` on every upgrade (it removes the folder and copies the new one). Never edit them; a project customizes through `.agents/PROJECT.MD` and the refine hooks.
- **A project's own shape of rendered documents** (extra sections in every new plan): the refine hooks, kind `draft` (§2.6). `on-refine` runs inside the draft, before its commit, and may change the new plan; its changes land in the draft's commit.

### 2.6 `aapp draft` through the refine hooks
- `aapp draft` commits through `AAPP::Plan::edit_commit` with kind `draft`, as every other plan edit does: `pre-refine` (a gate; a refusal writes nothing), `on-refine` (in the transaction; a refusal commits nothing and removes the drafted file), the commit, `post-refine`.
- The draft writes through P-180's operations (`plan_create`), so an `on-refine` handler gets the draft's leases through the envelope (P-180 §2.9) and its edits are part of the draft.
- **`post-draft` leaves** (clean break): `AAPP::Hook`'s observer list, its section in `docs/reference/09-event-telemetry.md`, its cases in `t/core/event_telemetry.t`, the registration loop of `examples/hooks/doc-write-check.sample`. Its facts travel in the refine payload (§2.7). The `draft` log event (`log_event('draft', …)`) and the issue provider's notice (`issue_send_refine`) stay as they are.

### 2.7 One refine payload for every kind
- `edit_event`'s payload: `command`, `event`, `plan_id`, `kind`, `args`, `files`, **`r_num`**, **`why`**, and `commit` for `post-refine`. One shape for every kind; kind-specific facts travel only in `args` and `files`.
- **`r_num` and `why`** (from the logging spec's `post-refine`; P-130 §2.7 and §2.9): the R-line a strict-mode join wrote into the group's ledger, and its why; `""` for an edit that wrote none. Both strict-mode joins fill them: `aapp draft <slug> group <id> why "…"` (kind `draft`, `Draft.pm:275`) and `aapp plan join <id> <group> why "…"` (kind `group`, `Join.pm:73`). The audit link from the event to its ledger entry is then the same on both paths.
- **For kind `draft`:** `args` is the draft's arguments as given (`["<slug>"]`, `["<slug>", "issue", "<num>"]`, `["<slug>", "group", "<id>", "why", "<text>"]`); `files` is every path the draft commits (the new plan; the group plan or `ISSUES.md` when involved).
- `owner` (also in the spec's `post-refine` row) belongs to the amendment edits, which report through `post-amend`; it is not added here.

### 🔄 Migration & Compatibility Strategy
- **Compatibility Mode**: `Clean Break` (template copies, the tier 1 sync, `.new` files, `aapp.templateSync`, the checkout lookups and `post-draft` leave the kit)
- **Fallback Inventory**: `None (Clean Break)`

---

## 🔨 3. Implementation Steps & Execution Checklist
### 🧪 Test inventory
**New:** `t/core/paths.t::test_template_path_reads_kit_only`, `::test_template_path_missing_refuses`; `t/core/template_sync.t::test_init_writes_no_template_copies`, `::test_status_reports_no_template_drift`, `::test_release_checklist_block_refreshed`; `t/core/event_telemetry.t::test_refine_payload_shape`; `t/verb/plan/join.t::test_strict_join_reports_r_num`; `t/core/hooks.t::test_draft_runs_refine_hooks`, `::test_draft_on_refine_shapes_plan`, `::test_draft_pre_refine_refusal_writes_nothing`; `t/verb/plan/draft.t::test_strict_draft_reports_r_num`. Each sits on its task below.

**Removed** (they test tier 1, its `.new` files or `aapp.templateSync`): `t/core/template_sync.t::test_safe_mode_writes_new_buffer` (action A591), `::test_strict_mode_overwrites` (A592), `::test_manual_mode_leaves_templates` (A593); the actions A591–A593 and the `new_buffer` fact go with them.

**Altered:** `t/core/template_sync.t::test_init_provisions_templates` (asserts the release checklist and the archive ledger, no plan-template copy); action A590 (its custom section goes into the release checklist outside its block instead of the plan-template copy; its file list without the plan-template copy); `::test_block_update_keeps_custom_sections` (asserts on the release checklist: the custom section kept, the block there); `::test_inline_marker_mention_ignored` unchanged in what it asserts (the release checklist stays a project file); `t/core/template_sync.t::test_status_reports_drift` (it drifts `.agents/AGENTS.md`'s protocol block instead of the plan-template copy); `t/core/install.t::test_template_shapes` (reads `seeds/issues.md`, `documents/plan-template.md`, `seeds/000-archive-ledger.md`, `seeds/pickup.md`); `t/core/adoption.t::test_project_file_rules` (its contract line without `[TEMPLATE-DRIFT]`); `t/core/event_telemetry.t::test_plan_lifecycle_events` (`post-draft` cases become `post-refine` with kind `draft`); `t/core/kit_release_hook.t` (its mock kit's templates in subfolders); `t/core/install.t::test_install_creates_and_consumes` (a file in each subfolder; the installer clone, signed by `templates/seeds/AGENTS.md`, consumed); the tests reading seeds from the kit, on their `seeds/` paths: `t/core/plan_resolver.t::test_seed_issue_id` (`issues.md`, `done-issues-archive.md`), `t/core/verb_contracts.t::test_daily_verbs_in_agent_reference`, `::test_rules_file_has_no_walkthroughs`, `::test_rules_file_points_to_help`, `::test_every_skill_in_rules_index` (`AGENTS.md`), `t/verb/issue.t::test_agent_docs_rules` (`AGENTS.md`, `issues.md`).

**Checked, unchanged**
| Test | Why it stays |
| :--- | :--- |
| `t/verb/plan/draft.t` (all cases) | the render reads the same template text through the resolver; the commit goes through `edit_commit` with the same paths, so `test_commit_takes_only_its_paths` and the `porcelain` facts hold |
| `t/verb/plan/commit.t::test_commit_refuses_vetoing_pre_refine` | a `plan commit` veto, unchanged; drafts in its fixture register no refine hook |
| `t/core/hooks.t` refine cases (A580, A583–A585) | the handlers are registered only around the refine they test; the draft in A580 runs before them |
| `t/verb/pickup.t`, `t/verb/review.t`, `t/verb/plan/queue.t`, `t/core/adoption.t` | their sandboxes set `AAPP_TEMPLATES` to the kit's templates (`AAPP::Tests` copies the whole `templates/` folder); the resolver reads the moved files there |
| `t/core/template_sync.t` A590/A594 block cases (`test_pickup_sync_keeps_ideas`, `test_agents_sync_keeps_project_rules`, `test_unclosed_marker_fails_safe`, `test_project_data_never_overwritten`), `test_status_reports_synced` | tier 2 and tier 3 keep their behaviour; the block refresh no longer asks for a mode |
| `t/core/output_json.t` (`status.templates.drifted[]`) | the list keeps its shape; `.agents/AGENTS.md` is still reported there |
| `t/core/event_telemetry.t` other events, `t/verb/plan/draft.t` subject facts | `edit_commit` takes the draft's own subject (`plan(draft): scaffold …`) |

**How tests are written:** with the task they belong to (`**Tests:**` on the task); each test's contract line in `lib/docs/<area>/<file>.md` is written with it, because the test engine runs nothing while a test lacks one. A phase is done when its tests and every earlier phase's tests pass.

### Phase 1: The template home
- [x] Task 1.1: Move the templates into `templates/documents/` and `templates/checklists/`, the seeds and managed documents into `templates/seeds/` (§2.2), with `git mv`. **Tests:** the seed readers on their `seeds/` paths: `t/core/plan_resolver.t::test_seed_issue_id`, the four `t/core/verb_contracts.t` cases, `t/verb/issue.t::test_agent_docs_rules`, `t/core/install.t::test_template_shapes`.
- [x] Task 1.2: `AAPP::Paths::template_path($relative)`: `$AAPP_TEMPLATES`, else the kit's `templates/`; a missing template refuses naming the path and `aapp install`. **Tests:** `t/core/paths.t::test_template_path_reads_kit_only`, `t/core/paths.t::test_template_path_missing_refuses`.
- [x] Task 1.3: `scripts/kit-on-release.sh` updates protocol versions in every template under `templates/`, subfolders included. **Tests:** `t/core/kit_release_hook.t` (its mock kit's templates in subfolders; the count covers them).
- [x] Task 1.4: `aapp install` copies the subfolders; `has_kit_signature` looks for `templates/seeds/AGENTS.md`. **Tests:** `t/core/install.t::test_install_creates_and_consumes` (asserts a file in each subfolder and the installer clone consumed).

### Phase 2: Every caller through the resolver
- [x] Task 2.1: `AAPP::Plan::template_path` removed; `aapp draft`'s render uses `AAPP::Paths::template_path('documents/…')`. **Tests:** `t/verb/plan/draft.t` (its existing cases, on the new paths).
- [x] Task 2.2: `Pickup/Draft.pm`, `Review/Draft.pm`, `Plan/Queue.pm` through the resolver; their own lists removed. **Tests:** `t/verb/pickup.t`, `t/verb/review.t`, `t/verb/plan/queue.t` (existing cases, on the new paths).
- [x] Task 2.3: `Adoption.pm` through the resolver (`seeds/codemap.md`, `seeds/architecture.md`, `seeds/adoption.md`); the `TEMPLATE-DRIFT` rule removed. **Tests:** `t/core/adoption.t` (existing cases); `t/core/adoption.t::test_project_file_rules` altered (contract line in `lib/docs/core/adoption.md`).
- [x] Task 2.4: `Init.pm` through the resolver; seeds from `seeds/`; `.plans/plan-template.md` no longer written; `.plans/release/release_checklist.md` synced as a managed document (`_sync_tier2`); `_sync_tier1`, `sync_mode` (`aapp.templateSync`) and the `*.new` lines of `.plans/.gitignore` removed; tier 2 always refreshes the managed blocks (§2.4). **Tests:** `t/core/template_sync.t::test_init_writes_no_template_copies` new (no plan-template copy, no `*.new` line in `.plans/.gitignore`); `::test_release_checklist_block_refreshed` new (a release checklist with an older kit block and its own steps: after `init` the block is the kit's, the steps unchanged); the three removed `template_sync.t` cases and actions A591–A593 gone; `::test_init_provisions_templates`, `::test_block_update_keeps_custom_sections` and action A590 altered; their contract lines in `lib/docs/core/template_sync.md`.
- [x] Task 2.5: `Status.pm`'s plan-template drift check removed; `Plan/Status.pm`'s `plan-template.md` skip removed. **Tests:** `t/core/template_sync.t::test_status_reports_no_template_drift` new (a `.plans/plan-template.md` left in a project is not reported); `t/core/template_sync.t::test_status_reports_drift` altered (drifts `.agents/AGENTS.md`).
- [x] Task 2.6: `TestRepo.pm` through the resolver.
- [x] Task 2.7: A grep of `lib/`, `scripts/`, `t/` finds no other path to a template (`templates/<name>` outside the resolver, `.plans/plan-template.md`).

### Phase 3: One refine payload
- [x] Task 3.1: `edit_event` adds `r_num` and `why` (`""` when none) for every kind. **Tests:** `t/core/event_telemetry.t::test_refine_payload_shape` new (every refine event carries the same keys).
- [x] Task 3.2: `aapp plan join` passes its strict-mode R-line and why to `edit_commit`. **Tests:** `t/verb/plan/join.t::test_strict_join_reports_r_num` new.

### Phase 4: `aapp draft` through the refine hooks
- [x] Task 4.1: `aapp draft` commits through `edit_commit`, kind `draft`, `args` as given, `files` as committed, `r_num` and `why` from its strict-mode join. **Tests:** `t/core/hooks.t::test_draft_runs_refine_hooks` (pre, on, post with kind `draft`), `t/core/hooks.t::test_draft_on_refine_shapes_plan` (an `on-refine` handler's edit lands in the draft's commit), `t/core/hooks.t::test_draft_pre_refine_refusal_writes_nothing` (all three on `hooks.t`'s own refine-hook setup, action A580's handlers); `t/verb/plan/draft.t::test_strict_draft_reports_r_num` (its fact, the `post-refine` payload of the strict-mode join draft, recorded by action A043 in `t/actions/E1.pm`).
- [x] Task 4.2: `post-draft` removed from `AAPP::Hook` and from `examples/hooks/doc-write-check.sample`'s registration loop. **Tests:** `t/core/event_telemetry.t::test_plan_lifecycle_events` altered: its `post-draft` cases become `post-refine` with kind `draft`; `post-draft` leaves `@EVENTS`.

### Phase 5: Documentation & finish
- [x] Task 5.1: `docs/reference/04-plugin-and-hook-engine.md` (the refine payload; `on-refine` with kind `draft` as the way to shape new plans), `docs/reference/09-event-telemetry.md` (`post-draft` removed; `post-refine` with `r_num`, `why`), `docs/reference/11-document-governance.md` (templates read from the kit; tier 1, `.new` files and the update modes gone; seeds and managed documents), `docs/reference/03-configuration-matrix.md` and `CHEATSHEET.md` (`aapp.templateSync` removed), `docs/reference/02-cli-commands-and-verbs.md` and `docs/recipes/getting-started/adopt-existing-repo.md` (`init`: no `.new` copy, no update mode).
- [x] Task 5.2: `lib/docs/verbs/plan.md` (`draft` reads `documents/…` from the kit; the refine hooks at draft; `join`'s payload), `lib/docs/verbs/review.md` (the RFC template's path).
- [x] Task 5.3: `templates/seeds/AGENTS.md` and `templates/skills/aapp-plan/SKILL.md`: the plan template's path in their text.
- [x] Task 5.4: Check group P-173's `## Architecture & Codemap` against the implementation (the template home, the resolver, the refine payload); a difference is a heading request to the group.
- [x] Task 5.5: Checklist: every test named in Phases 1–4 exists, passes and has its contract line.
- [x] Task 5.6: `./aapp test strict quiet` passes.
- [x] Task 5.7: Log every finding outside the Target Files as an issue (`aapp issue log`); none stays in chat only.
- [x] Task 5.8: Hand the developer the exact commands for the manual plans commit that removes `.plans/plan-template.md` from this repository (§5 Question 1); the implementer does not run raw git in `.plans`.

---

## 💥 4. Blast Radius & System Boundaries
*Defines exactly what files may be modified or created. Serves as a strict boundary wall for execution.*

### 📂 Target Files (Modifications & Additions)
> **Rule for Execution Agent:** You are strictly forbidden from modifying any files outside of this explicit list without prior human approval.
>
> **Authoring rule:** the **first** `backticked path` on a line is the target. Everything after it is prose — the pre-commit hook ignores it, so naming another file in a description does *not* grant access to it. To add a second file, give it its own line. (`NEW FILE` and similar markers are skipped, so the path after them is used.)
- [ ] `templates/plan-template.md` -> Moved to `templates/documents/`.
- [ ] `templates/group-template.md` -> Moved to `templates/documents/`.
- [ ] `templates/rfc-template.md` -> Moved to `templates/documents/`.
- [ ] `templates/release_checklist.md` -> Moved to `templates/seeds/`.
- [ ] `NEW FILE` `templates/documents/plan-template.md` -> The plan template's home.
- [ ] `NEW FILE` `templates/documents/group-template.md` -> The group template's home.
- [ ] `NEW FILE` `templates/documents/rfc-template.md` -> The RFC template's home.
- [ ] `NEW FILE` `templates/seeds/release_checklist.md` -> Managed document.
- [ ] `templates/000-archive-ledger.md` -> Moved to `templates/seeds/`.
- [ ] `templates/done-issues-archive.md` -> Moved to `templates/seeds/`.
- [ ] `templates/issues.md` -> Moved to `templates/seeds/`.
- [ ] `templates/issues_road_map.md` -> Moved to `templates/seeds/`.
- [ ] `templates/plans_road_map.md` -> Moved to `templates/seeds/`.
- [ ] `templates/adoption.md` -> Moved to `templates/seeds/`.
- [ ] `templates/architecture.md` -> Moved to `templates/seeds/`.
- [ ] `templates/changelog.md` -> Moved to `templates/seeds/`.
- [ ] `templates/codemap.md` -> Moved to `templates/seeds/`.
- [ ] `templates/PROJECT.MD` -> Moved to `templates/seeds/`.
- [ ] `templates/AGENTS.md` -> Moved to `templates/seeds/`.
- [ ] `templates/pickup.md` -> Moved to `templates/seeds/`.
- [ ] `NEW FILE` `templates/seeds/000-archive-ledger.md` -> Seed.
- [ ] `NEW FILE` `templates/seeds/done-issues-archive.md` -> Seed.
- [ ] `NEW FILE` `templates/seeds/issues.md` -> Seed.
- [ ] `NEW FILE` `templates/seeds/issues_road_map.md` -> Seed.
- [ ] `NEW FILE` `templates/seeds/plans_road_map.md` -> Seed.
- [ ] `NEW FILE` `templates/seeds/adoption.md` -> Seed.
- [ ] `NEW FILE` `templates/seeds/architecture.md` -> Seed.
- [ ] `NEW FILE` `templates/seeds/changelog.md` -> Seed.
- [ ] `NEW FILE` `templates/seeds/codemap.md` -> Seed.
- [ ] `NEW FILE` `templates/seeds/PROJECT.MD` -> Seed.
- [ ] `NEW FILE` `templates/seeds/AGENTS.md` -> Managed document; the plan template's path in its text.
- [ ] `NEW FILE` `templates/seeds/pickup.md` -> Managed document.
- [ ] `lib/AAPP/Paths.pm` -> `template_path`.
- [ ] `lib/AAPP/Plan.pm` -> `template_path` removed; render through the resolver; `edit_event`'s payload.
- [ ] `lib/AAPP/Runner/Plan/Draft.pm` -> Commits through `edit_commit` (kind `draft`); `post-draft` call removed.
- [ ] `lib/AAPP/Runner/Plan/Join.pm` -> `r_num` and `why` to `edit_commit`.
- [ ] `lib/AAPP/Runner/Pickup/Draft.pm` -> Through the resolver.
- [ ] `lib/AAPP/Runner/Review/Draft.pm` -> Through the resolver.
- [ ] `lib/AAPP/Runner/Plan/Queue.pm` -> The queue seed through the resolver.
- [ ] `lib/AAPP/Runner/Init.pm` -> Through the resolver; no template copies; tier 1 removed.
- [ ] `lib/AAPP/Runner/Status.pm` -> The plan-template drift check removed.
- [ ] `lib/AAPP/Runner/Plan/Status.pm` -> The `plan-template.md` skip removed.
- [ ] `lib/AAPP/Runner/Install.pm` -> The kit signature on `templates/seeds/AGENTS.md`.
- [ ] `examples/hooks/doc-write-check.sample` -> `post-draft` out of its registration loop.
- [ ] `templates/skills/aapp-plan/SKILL.md` -> The plan template's path in its text.
- [ ] `t/core/plan_resolver.t` -> Seeds read from `seeds/`.
- [ ] `t/core/verb_contracts.t` -> `AGENTS.md` read from `seeds/`.
- [ ] `t/verb/issue.t` -> `AGENTS.md` and `issues.md` read from `seeds/`.
- [ ] `lib/AAPP/Adoption.pm` -> Through the resolver.
- [ ] `lib/AAPP/Hook.pm` -> `post-draft` removed.
- [ ] `lib/AAPP/TestRepo.pm` -> Through the resolver.
- [ ] `scripts/kit-on-release.sh` -> Subfolders included.
- [ ] `lib/docs/core/paths.md` -> `template_path` contract lines.
- [ ] `lib/docs/core/template_sync.md` -> Contract lines of the altered and new cases.
- [ ] `lib/docs/core/event_telemetry.md` -> Contract lines of the altered and new cases.
- [ ] `lib/docs/core/kit_release_hook.md` -> Contract line for subfolders.
- [ ] `lib/docs/core/install.md` -> Contract line for subfolders.
- [ ] `lib/docs/verbs/plan.md` -> `draft` and `join` contract and test lines.
- [ ] `lib/docs/verbs/review.md` -> The RFC template's path.
- [ ] `t/core/paths.t` -> Resolver cases.
- [ ] `t/core/template_sync.t` -> Template copies gone; new cases.
- [ ] `t/core/event_telemetry.t` -> `post-draft` → `post-refine`; payload shape.
- [ ] `t/core/kit_release_hook.t` -> Templates in subfolders.
- [ ] `t/core/install.t` -> Subfolders installed.
- [ ] `t/verb/plan/draft.t` -> Strict-mode `r_num` at draft.
- [ ] `t/actions/E1.pm` -> A043 records the strict-mode join draft's `post-refine` payload.
- [ ] `t/core/hooks.t` -> The refine hooks at draft.
- [ ] `lib/docs/core/hooks.md` -> Their contract lines.
- [ ] `t/verb/plan/join.t` -> Strict-mode `r_num` in the payload.
- [ ] `docs/reference/04-plugin-and-hook-engine.md` -> The refine payload; shaping new plans with `on-refine`.
- [ ] `docs/reference/09-event-telemetry.md` -> `post-draft` removed; `post-refine` fields.
- [ ] `docs/reference/11-document-governance.md` -> Templates read from the kit; tiers; no `.new`, no update modes.
- [ ] `docs/reference/03-configuration-matrix.md` -> `aapp.templateSync` removed.
- [ ] `docs/reference/02-cli-commands-and-verbs.md` -> `init`: no `.new` copy, no update mode.
- [ ] `docs/recipes/getting-started/adopt-existing-repo.md` -> `init`: no `.new` copy, no update mode.
- [ ] `CHEATSHEET.md` -> `templateSync` out of the configuration row.
- [ ] `lib/docs/core/adoption.md` -> `test_project_file_rules` without `[TEMPLATE-DRIFT]`.
- [x] `aapp` -> R1 (by P-182)
- [x] `lib/AAPP/Constants.pm` -> R3 (by P-182)

### 🛑 Out of Bounds (Do Not Touch)
- [ ] `ARCHITECTURE.md` -> Through group P-173's `## Architecture & Codemap`.
- [ ] `.agents/CODEMAP.md` -> Through group P-173's `## Architecture & Codemap`.

### Amendments
- **DEV-1** 2026-11-22 · `lib/AAPP/Runner/Plan/Draft.pm` · pre-refine runs after the Plan ID is allocated (its payload names plan_id); a vetoed draft loses that number: a provider's id cannot be returned, and a local one may already be passed by concurrent drafts
- R1 2026-11-22 · `aapp` · is_kit checks templates/AGENTS.md, moved to templates/seeds/AGENTS.md: a clone's ./aapp no longer finds its own kit (by P-182, landed `9b7eab13`)
- R3 2026-11-22 · `lib/AAPP/Constants.pm` · DEFAULT_TEMPLATE_SYNC is left unused when aapp.templateSync leaves (clean break) (by P-182, landed `9b7eab13`)

---

## ❓ 5. Open Questions (Optional / Gate)
*Use this section ONLY for genuine, unresolved decisions requiring human input. If the design is fully determined, write `*(None — design is fully specified)*`.*
*Do NOT populate with already-decided choices or answer questions yourself.*
* [x] **Question 1 (the copies already in projects):** removed by hand: when this plan lands the developer removes `.plans/plan-template.md` in one manual plans commit (Task 5.8); no kit code detects or removes it. Decided 2026-11-22.
* [x] **Question 2 (the managed documents' folder):** `AGENTS.md`, `pickup.md` and `release_checklist.md` go in `templates/seeds/` with the plain seeds: one folder for everything `init` writes into a project. Decided 2026-11-22.
* [x] **Question 3 (the release checklist):** a managed document, not a template: a project adds its own steps, deploy commands and hooks to it, so it keeps its copy in `.plans/release/`; `aapp init` refreshes only the kit's block between the protocol markers, the rest is the project's, and no upgrade notice is needed. Decided 2026-11-22.

---

## 📦 6. Change Log & Refinement History
* **2026-11-22:** Plan implementation completed and archived to done/.
* **2026-11-22:** Plan frozen and activated into ⚡ In Development via freeze-start.
*Tracks how the plan evolved across sessions.*
* **2026-11-21:** Drafted into group P-173.
* **2026-11-22:** Test inventory (new, altered, checked and unchanged); the draft-hook tests in `t/core/hooks.t` (its refine-hook setup), the strict-mode draft fact in `t/actions/E1.pm`.
* **2026-11-22:** Installed templates are replaced on every `aapp install`; never edited.
* **2026-11-22:** Written: one template home in the kit, in subfolders, one resolver, no template copies in projects; `aapp draft` through the refine hooks (kind `draft`), `post-draft` removed; `r_num` and `why` in the refine payload (P-130 §2.7, §2.9; the logging spec). Q1 (manual removal of this repository's copies) and Q2 (managed documents in `seeds/`) decided.
* **2026-11-22:** Gaps closed: `Install.pm`'s kit signature on `seeds/AGENTS.md`, `Plan/Status.pm`'s template skip, `post-draft` in the hook example, the `aapp-plan` skill's template path, the seed-reading tests (`plan_resolver.t`, `verb_contracts.t`, `issue.t`); Task 5.4 checks the group's section.
* **2026-11-22:** Test scan by behaviour: removed, altered and unchanged tests listed on their tasks. Clean break of everything tier 1 served: `.new` files (`TEMPLATE-DRIFT`, the `*.new` ignore lines) and `aapp.templateSync` (managed blocks always refreshed).
* **2026-11-22:** The release checklist is a managed document (Q3): in `seeds/`, its project copy kept, only its kit block refreshed; its `template_sync.t` cases stay as tier 2 coverage, `test_release_checklist_block_refreshed` new.
<!-- An implementation review adds `## 🔍 7. Implementation Review` (findings, `aapp review flag`) and
     `## 🧩 8. Review Fixes` (the implementer's answers, `aapp review fix`) here, written on first use.
     Neither is written by hand; `aapp review check <id>` lists what is still open (exit 1), so a
     `pre-done` gate can refuse a plan with open findings or unticked fixes. -->
