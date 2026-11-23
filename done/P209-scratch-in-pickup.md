# 🗺️ Plan P-209: Scratch In Pickup
* **Created:** 2026-11-23 | **Last Refined:** 2026-11-23
* **Target Issue / Milestone:** #285
* **Plan ID:** P-209
* **Changelog:** Changed: a plan's scratch file lives in .plans/pickup/scratch/, kept out of git by pickup/*; aapp init no longer adds a scratch/ ignore line
* **Commit Mode:** microcommits
* **Changelog Mode:** plan
* **Status:** ✅ Done
* **Base:** `5a7a0f3c` (develop)
* **Worktree:** .workspace/P209 (plan/P209-scratch-in-pickup)
* **Commits:** `67f38799`
<!-- AAPP-PROTOCOL:START v0.9.0 -->
<!-- AAPP-PROTOCOL:END -->

---

## 1. Context & Architectural Goal
P-152 put a plan's scratch file at `.plans/scratch/<plan-id>.md`, with its own `scratch/` line in `.plans/.gitignore` written by `aapp init` (#285). The intent was `.plans/pickup/scratch/`: `.plans/pickup/` is the plans worktree's local area (`pickup/*` is ignored; `doc-hashes/` already lives there), so the scratch file needs no ignore line of its own. The tests also name the path literally in seven files, each with its own copy of a reader.

**Goal:** the scratch file at `<plans>/pickup/scratch/<plan-id>.md`, through the one accessor `AAPP::Paths::scratch_path`; `aapp init` adds no `scratch/` line; every text naming the old path follows; the tests read the path through the accessor, one helper in `AAPP::Tests`.

---

## 2. Technical Blueprint
- **The accessor:** `AAPP::Paths::scratch_path($plan_id [, $plans])` gives `<plans>/pickup/scratch/<plan-id>.md`, beside `doc_hash_dir` (`<plans>/pickup/doc-hashes`). Its callers (`draft`, `plan commit`, `start`, `done`, `abort`, `offline sync`) are unchanged: they already make the folder when missing.
- **`aapp init`:** `_plans_phase` writes no `scratch/` line in a new `.plans/.gitignore` and adds none to an existing one; `pickup/*` covers the file.
- **The texts:** `templates/checklists/execution-invariants.md` (item 9), the `aapp-digest`, `aapp-review` and `aapp-freeze` skills, `MANUAL.md`, `ARCHITECTURE.md`, `.agents/CODEMAP.md`, and the contract docs (`lib/docs/verbs/plan.md`, `lib/docs/verbs/offline.md`, `lib/docs/core/paths.md`, `lib/docs/core/install.md`) name `.plans/pickup/scratch/<plan-id>.md`.
- **The tests read the path in one place:** `AAPP::Tests::scratch_file($id)` (through `AAPP::Paths::scratch_path`, the sandbox's plans worktree) and `AAPP::Tests::scratch_read($id)` (its text, or undef); the copies of `scratch_text` in `t/actions/E1.pm` and `t/actions/E2.pm`, and the literal paths in `t/actions/E6.pm`, `t/verb/offline.t` and `t/verb/plan/commit.t`, use them.

### 🔄 Migration & Compatibility Strategy
- **Compatibility Mode**: `Clean Break`: nothing moves, detects or names an existing `.plans/scratch/` or its ignore line; the developer removes them by hand (local notes, disposable).
- **Fallback Inventory**: `None (Clean Break)`

---

## 🔨 3. Implementation Steps & Execution Checklist

### 🧪 Test inventory
**Altered:**
- `t/core/paths.t::test_scratch_path`: the path is `<plans>/pickup/scratch/<plan-id>.md`.
- `t/core/install.t::test_init_plans_gitignore_lists_scratch` becomes `t/core/install.t::test_init_writes_no_scratch_ignore`: `aapp init` writes no `scratch/` line, new `.plans/.gitignore` or existing.
- The scratch readers of `t/actions/E1.pm`, `t/actions/E2.pm`, `t/actions/E6.pm`, `t/verb/offline.t` and `t/verb/plan/commit.t`: through `AAPP::Tests::scratch_file` / `scratch_read`; their tests' assertions unchanged.

**Checked, unchanged:** every test reading those facts (`t/verb/plan/start.t`, `t/verb/plan/draft.t`, `t/verb/plan/done.t`, `t/verb/plan/abort.t`, `t/verb/plan/commit.t`, `t/verb/offline.t`): they compare texts, not paths.

### Phase 1: The path
- [x] Task 1.1: `AAPP::Paths::scratch_path` gives `<plans>/pickup/scratch/<plan-id>.md`. **Tests:** `t/core/paths.t::test_scratch_path` altered.
- [x] Task 1.2: `aapp init` writes no `scratch/` ignore line. **Tests:** `t/core/install.t::test_init_writes_no_scratch_ignore`.
- [x] Task 1.3: `AAPP::Tests::scratch_file` and `scratch_read`; the five test files use them.

### Phase 2: The texts
- [x] Task 2.1: The invariants template's item 9 and the three skills.
- [x] Task 2.2: `MANUAL.md`, `ARCHITECTURE.md`, `.agents/CODEMAP.md`, the four contract docs.

### Phase 3: Verification
- [x] Task 3.1: `./aapp test strict quiet`; `grep` finds `.plans/scratch` nowhere in `lib/`, `templates/`, `t/`, the docs.
- [x] Task 3.2: Log every finding outside the Target Files as an issue (`aapp issue log`).

---

## 💥 4. Blast Radius & System Boundaries

### 📂 Target Files (Modifications & Additions)
> **Rule for Execution Agent:** You are strictly forbidden from modifying any files outside of this explicit list without prior human approval.
>
> **Authoring rule:** the **first** `backticked path` on a line is the target. Everything after it is prose.
- [ ] `lib/AAPP/Paths.pm` -> `scratch_path` under `pickup/`.
- [ ] `lib/AAPP/Runner/Init.pm` -> No `scratch/` ignore line.
- [ ] `lib/AAPP/Tests.pm` -> `scratch_file`, `scratch_read`.
- [ ] `templates/checklists/execution-invariants.md` -> Item 9's path.
- [ ] `templates/skills/aapp-digest/SKILL.md` -> The path.
- [ ] `templates/skills/aapp-review/SKILL.md` -> The path.
- [ ] `templates/skills/aapp-freeze/SKILL.md` -> The path.
- [ ] `MANUAL.md` -> The path.
- [ ] `ARCHITECTURE.md` -> The path.
- [ ] `.agents/CODEMAP.md` -> The path.
- [ ] `lib/docs/verbs/plan.md` -> The path in behaviour and test lines.
- [ ] `lib/docs/verbs/offline.md` -> The path.
- [ ] `lib/docs/core/paths.md` -> The test line.
- [ ] `lib/docs/core/install.md` -> The test line.
- [ ] `t/core/paths.t` -> The path.
- [ ] `t/core/install.t` -> No `scratch/` line.
- [ ] `t/actions/E1.pm` -> The shared reader.
- [ ] `t/actions/E2.pm` -> The shared reader.
- [ ] `t/actions/E6.pm` -> The shared reader.
- [ ] `t/verb/offline.t` -> The shared reader.
- [ ] `t/verb/plan/commit.t` -> The shared reader.

### 🛑 Out of Bounds (Do Not Touch)
- [ ] `lib/AAPP/Runner/Plan/Start.pm` -> Reaches the file through `scratch_path` only; unchanged.

---

## ❓ 5. Open Questions (Optional / Gate)
*(None — design is fully specified)*

---

## 📦 6. Change Log & Refinement History
* **2026-11-23:** Plan implementation completed and archived to done/.
* **2026-11-23:** Plan activated into ⚡ In Development via start.
* **2026-11-23:** Plan locked and frozen into 🔷 Frozen via freeze.
* **2026-11-23:** Drafted from #285: the scratch file under `.plans/pickup/scratch/`, no ignore line of its own, the texts following, the tests reading the path in one place.
