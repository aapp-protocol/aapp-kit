# 🗺️ Plan P-220: CLI Grammar Cleanup
* **Created:** 2026-11-24 | **Last Refined:** 2026-11-24
* **Target Issue / Milestone:** none
* **Plan ID:** P-220
* **Changelog:** Changed: every command answers through the result renderer, the temporary second path removed; the seeds, skills and checklists name the new command forms; every help form follows the notation
* **Commit Mode:** microcommits
* **Changelog Mode:** plan
* **Status:** 📝 Refining
* **Base:** none
* **Group:** P-204
* **Commits:** none
<!-- AAPP-PROTOCOL:START v0.9.0 -->
<!-- AAPP-PROTOCOL:END -->

---

## 1. Context & Architectural Goal
Group P-204 moves every command to one reader and one result renderer, member by member. While it does, a command not yet moved still prints and returns a bare number: P-156's second path keeps the suite green on the feature branch. The kit's shared texts (the seeds, skills and checklists every adopter receives) name the command forms of many members at once, so no single member owns them.

**Goal:** the group's last member:
- removes the second path, so every command answers through the renderer;
- brings the shared texts to the new forms in one pass;
- checks that every help form follows the notation;
- holds the clean-up the other members find.

It stays 📝 Refining until its turn (P-204 §2): any member adds a clean-up task to §3, with a line in §2.4 saying what is removed and why.

---

## 2. Technical Blueprint

### 2.1 The second path leaves
- `AAPP::Runner`'s renderer accepts only a result hash (`{ rc, message, data, notices }`). A command returning a bare number is a defect, refused with an `[ ERROR ]` naming the command, exit 1.
- Every runner has been moved by then (P-204 §3, members 1–13); the full suite proves it, since a runner left behind fails its own tests.
- P-156's Fallback Inventory entry for the second path is closed by this plan.

### 2.2 The shared texts, one pass
The texts the members handed to this plan, each brought to the forms their plans set:
- `templates/seeds/AGENTS.md`:
  - the amend commands, `land-now`, and the `aapp commit` (code) vs `aapp plan commit` (plan files) contrast (P-205);
  - section "Plan groups": the target architecture read with `aapp group spec <group-id>`, or up to `<!-- AAPP-GROUP-SPEC:END -->`; the pipeline with `aapp group <group-id>`; the group commands under `aapp group` (P-153 §2.8);
  - the issue commands (P-210), the commit forms (P-211), `pause hold` (P-212);
  - the plan and review commands and the lifecycle prefix table (P-214).
- `templates/seeds/issues.md`: the ledger role note and the fix commit form (P-210, P-211).
- `templates/seeds/plans_road_map.md`: the `## 🔧 Corrections` section and the queue's role note (P-208).
- `templates/checklists/execution-invariants.md`: the `hotfix` and commit forms (P-210, P-211).
- `templates/skills/aapp-fix/SKILL.md`: `issue fix`, `issue abort`, the commit form (P-210, P-211).
- `templates/skills/aapp-digest/SKILL.md` and `templates/skills/aapp-plan/SKILL.md`: the `issue log` form (P-210).
- `templates/skills/aapp-start/SKILL.md`: `issue hotfix` (P-210); member agents run `aapp group spec <group-id>` on start and resume (P-153).
- `templates/skills/aapp-done/SKILL.md`: `aapp done` as the alias of `aapp plan done`, through the kind switch; `land-now` (P-153, P-205).
- `templates/skills/aapp-pause/SKILL.md`: `pause hold`, the commit form (P-211, P-212).
- `templates/skills/aapp-review/SKILL.md`: `review flag` with its finding last (P-214).
- `templates/skills/aapp-hooks/registry.tsv`: its comment names `aapp hooks list` and `aapp hooks hash` (P-218).

At its turn this plan also searches every file under `templates/` for each old form the members' Fallback Inventories list (`hook-hash`, `hook-test`, `hook-run`, `hook-status`, `plugin-status`, `plan-status`, `plan amend`, `plan join`, `plan leave`, `land now`, `why "`, the leading `commit` message, `issue fix <n> abort`, the bare `pause <reason>`); a hit outside the list above joins it, with a §2.4 line. The installed copies under `.agents/` follow the templates through the kit's template sync (`aapp init`); this plan never edits `.agents/` itself.

### 2.3 The notation, checked
A test reads every verb contract's first line (`lib/docs/verbs/*.md`) and every form in `docs/reference/02-cli-commands-and-verbs.md`, and fails on:
- unbalanced `[ ]` or `( )`;
- a bracket without a space inside (`[x]`, `( a|b )`);
- `…` anywhere in a form;
- `...` not right after a `]`.

The same one-line legend stands in `aapp help` (P-217) and `CHEATSHEET.md` (P-156); the test checks they are equal.

### 2.4 The clean-up log
*Each task a member adds to §3 gets a line here: what is removed, why, and the member that found it.*

- None yet.

### 🔄 Migration & Compatibility Strategy
- **Compatibility Mode**: `Clean Break`.
- **Fallback Inventory**: `None (Clean Break)`: P-156's second path leaves the kit here, the last fallback of the group.

---

## 🔨 3. Implementation Steps & Execution Checklist
Order: step 9 of P-204, alone and last; the group's `done` follows.

### 🧪 Required Tests (Failure & Boundary Assertions)
> Test assertions that must fail before implementation and pass upon completion. Format: `path::test_name -> asserts <condition>`

### Phase 1: The second path
- [ ] Task 1.1: The renderer accepts only a result hash (§2.1); P-156's Fallback Inventory entry closed. Tests:
  - `t/core/runner.t::test_bare_number_refused` -> a command returning a bare number is refused naming it, exit 1
  - `t/core/runner.t::test_bare_number_passes_through` -> removed with the second path

### Phase 2: The shared texts
- [ ] Task 2.1: `templates/seeds/AGENTS.md` (§2.2).
- [ ] Task 2.2: `templates/seeds/issues.md` and `templates/seeds/plans_road_map.md`.
- [ ] Task 2.3: `templates/checklists/execution-invariants.md`.
- [ ] Task 2.4: The skills: `aapp-fix`, `aapp-digest`, `aapp-plan`, `aapp-start`, `aapp-done`, `aapp-pause`, `aapp-review`.
- [ ] Task 2.5: `templates/skills/aapp-hooks/registry.tsv`.
- [ ] Task 2.6: The search for old forms under `templates/` (§2.2); each hit outside the list joins it with a §2.4 line. Test: `t/core/template_sync.t::test_templates_name_no_removed_form` -> no file under `templates/` names a form from the members' Fallback Inventories.

### Phase 3: The notation
- [ ] Task 3.1: The notation check (§2.3). Tests:
  - `t/core/doc_links.t::test_forms_follow_notation` -> every contract's first line and every 02 form: balanced brackets, a space inside each, no `…`, `...` only after `]`; a direct read of the files, no repository
  - `t/core/doc_links.t::test_legend_same_everywhere` -> the legend in `aapp help` and in `CHEATSHEET.md` is the same line

### Phase 4: The clean-up log
*Tasks added by the members land here, each with its §2.4 line.*

### Phase 5: Verification
- [ ] Task 5.1: Full suite (`aapp test strict quiet`), on the feature branch with every member landed; log every finding outside the Target Files as an issue (`aapp issue log`).
- [ ] Task 5.2: Nothing in `ARCHITECTURE.md` or `.agents/CODEMAP.md`: P-204's `## Architecture & Codemap` holds the changes.

---

## 💥 4. Blast Radius & System Boundaries

### 📂 Target Files (Modifications & Additions)
> **Rule for Execution Agent:** You are strictly forbidden from modifying any files outside of this explicit list without prior human approval.
>
> **Authoring rule:** the **first** `backticked path` on a line is the target. Everything after it is prose.
- [ ] `lib/AAPP/Runner.pm` -> The renderer accepts only a result hash.
- [ ] `lib/docs/core/runner.md` -> The second path's lines leave; the refusal.
- [ ] `t/core/runner.t` -> The bare number refused.
- [ ] `templates/seeds/AGENTS.md` -> The new command forms.
- [ ] `templates/seeds/issues.md` -> The role note, the fix commit form.
- [ ] `templates/seeds/plans_road_map.md` -> The `## 🔧 Corrections` section, the role note.
- [ ] `templates/checklists/execution-invariants.md` -> The `hotfix` and commit forms.
- [ ] `templates/skills/aapp-fix/SKILL.md` -> `issue fix`, `issue abort`, the commit form.
- [ ] `templates/skills/aapp-digest/SKILL.md` -> `issue log`.
- [ ] `templates/skills/aapp-plan/SKILL.md` -> `issue log`.
- [ ] `templates/skills/aapp-start/SKILL.md` -> `issue hotfix`; `aapp group spec`.
- [ ] `templates/skills/aapp-done/SKILL.md` -> `aapp done` through the kind switch; `land-now`.
- [ ] `templates/skills/aapp-pause/SKILL.md` -> `pause hold`; the commit form.
- [ ] `templates/skills/aapp-review/SKILL.md` -> `review flag`.
- [ ] `templates/skills/aapp-hooks/registry.tsv` -> Its comment.
- [ ] `t/core/template_sync.t` -> No removed form under `templates/`.
- [ ] `lib/docs/core/template_sync.md` -> Its contract line.
- [ ] `t/core/doc_links.t` -> The notation check, the legend.
- [ ] `lib/docs/core/doc_links.md` -> Its contract lines.

### 🧪 Required Test Files
> Test files that must prove this plan's failure cases. Frozen with the blast radius.

### 🛑 Out of Bounds (Do Not Touch)
- [ ] `.agents/` -> The installed copies follow the templates through `aapp init`.
- [ ] `lib/AAPP/Runner/` -> Every runner is its member's; a defect found here is logged, or added to Phase 4 with the user's OK.

---

## ❓ 5. Open Questions (Optional / Gate)
*(None — design is fully specified; the clean-up log grows until this plan's turn)*

---

## 📦 6. Change Log & Refinement History
* **2026-11-24:** Drafted as group P-204's final member: the second path leaves; the shared texts the members handed over (seeds, skills, checklists, the hooks registry template), with a search for old forms; the notation check and the legend; the clean-up log, kept 📝 Refining until its turn.
