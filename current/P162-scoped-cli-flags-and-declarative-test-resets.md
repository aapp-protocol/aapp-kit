# 🗺️ Plan P-162: Scoped Cli Flags And Declarative Test Resets
* **Created:** 2026-11-15
* **Last Refined:** 2026-11-15
* **Target Issue:** none
* **Milestone:** Post-`P-111` (Perl port of the kit)
* **Plan ID:** P-162
* **Changelog:** Changed: Scope CLI flags with local in Runner and add per-file declarative test resets in Tests
* **Commit Mode:** microcommits
* **Changelog Mode:** plan
* **Status:** 🟣 Under Review
* **Base:** none
* **Commits:** none
<!-- AAPP-PROTOCOL:START v0.9.0 -->
<!-- AAPP-PROTOCOL:END -->

---

## 1. Context & Architectural Goal
- **Problem:**
  1. `AAPP::Runner::run` mutates package globals (`$AAPP::Logger::quiet`, `$global_quiet`, `$global_json`) rather than scoping them with `local`. When `P-125` moved `aapp test` inside `AAPP::Runner::run`, `$AAPP::Logger::quiet = 1` leaked into `AAPP::Tests::perl_call` forks and silenced `verb_call` output.
  2. `AAPP::Tests::perl_call` hardcodes manual resets for internal hashes/scalars across 6 modules (`%AAPP::Paths::paths`, `%AAPP::Paths::held_locks`, `%AAPP::State::files`, `%AAPP::Adoption::init_files_changed`, `AAPP::Git::forget`, `AAPP::Config::reset`, `$AAPP::Logger::quiet`), which is brittle when new stateful globals are added or when an individual test file needs extra cleanup.
- **Goal:** Scope CLI flags with `local` in `AAPP::Runner::run` for nested calls, replace ad-hoc inline resets in `AAPP::Tests` with a declarative reset table, and allow each test file in `t/` to declare its own extra resets right in the test file.

---

## 2. Technical Blueprint

### 2.1 Scoped CLI Flags (`AAPP::Runner`)
- Scope `$AAPP::Logger::quiet`, `$global_quiet`, `$global_json`, and `@args` with `local` in `AAPP::Runner::run` around `delegate(...)`, so nested or in-process calls never permanently mutate process-wide CLI state.
- Pass `quiet` / `json` cleanly (or preserve the `quiet` token for `AAPP::Runner::Test` without needing ad-hoc unshifting/clearing workarounds).

### 2.2 Declarative Reset Tables (`AAPP::Tests` + Per-File Declarations)
- **Core kit reset table in `AAPP::Tests`:** Replace the inline variable-clearing block in `perl_call` with a single declarative `@CORE_RESETS` table (reset callbacks / `reset()` subs per stateful module).
- **Per-test-file declarative resets:** Allow any test module (`t/core/*.t`, `t/verb/*.t`) to declare its own file-specific reset list alongside `fixture()` / `%NEEDS`, so extra module state or test-local globals are declared in the test file itself where a developer looks for them.
- **Verification contract:** Document the per-file reset declaration in `lib/docs/core/test_engine.md` and cover both `Runner::run` nested flag scoping and per-file declarative resets in `t/core/test_engine.t`.

### 🔄 Migration & Compatibility Strategy
- **Compatibility Mode**: `Clean Break` (Default)
- **Fallback Inventory**: `None (Clean Break)`

---

## 🔨 3. Implementation Steps & Execution Checklist

### Phase 1: Scoped CLI Flags
- [ ] Task 1.1: Scope CLI flags (`$AAPP::Logger::quiet`, `$global_quiet`, `$global_json`, `@args`) with `local` in `lib/AAPP/Runner.pm` and simplify `lib/AAPP/Runner/Test.pm`.

### Phase 2: Declarative Reset Tables
- [ ] Task 2.1: Replace ad-hoc global clearing in `lib/AAPP/Tests.pm` (`perl_call`) with a declarative core reset table.
- [ ] Task 2.2: Add per-test-file declarative reset support in `lib/AAPP/Tests.pm` so dedicated test files can declare file-specific resets.

### Phase 3: Verification & Documentation
- [ ] Task 3.1: Add tests in `t/core/test_engine.t` (and contract lines in `lib/docs/core/test_engine.md`) for nested CLI flag scoping and per-file declarative resets.
- [ ] Task 3.2: Run `./aapp test strict quiet` and verify all suites pass.
- [ ] Task 3.3: Update `ARCHITECTURE.md` and `.agents/CODEMAP.md` if interfaces change, and log any out-of-scope findings as issues.

---

## 💥 4. Blast Radius & System Boundaries

### 📂 Target Files (Modifications & Additions)
- [ ] `lib/AAPP/Runner.pm` -> Scope CLI flags with `local` in `run()`.
- [ ] `lib/AAPP/Runner/Test.pm` -> Remove ad-hoc `$AAPP::Logger::quiet` workaround once `Runner::run` scopes flags cleanly.
- [ ] `lib/AAPP/Tests.pm` -> Declarative core reset table and per-test-file reset hook support in `perl_call`.
- [ ] `t/core/test_engine.t` -> Tests for nested CLI flag isolation and per-file declarative resets.
- [ ] `lib/docs/core/test_engine.md` -> Contract lines for declarative test resets.

### 🛑 Out of Bounds (Do Not Touch)
- [ ] `lib/AAPP/Git.pm` -> With `lib/AAPP/Git/*.pm`: git wrapper internals stay untouched (`AAPP::Git::forget()` is already exposed).

---

## ❓ 5. Open Questions (Optional / Gate)
* [ ] **Question 1 (Per-file declaration shape):** Should a test file declare its extra resets as a package variable (e.g. `our @RESETS = (...)`) or a sub (e.g. `sub resets { ... }`, matching `sub fixture`)?
* [ ] **Question 2 (Reset scope):** Should `AAPP::Tests` apply the core + per-file reset table only inside `perl_call` forks, or also between sequential tests in `%POOLS` files? *(Observed in `P-125` parallel runs: `core/hooks::test_event_envelope` and `verb/offline::test_former_id_lookup_resolves_to_canonical` call `build_event_envelope` / `ledger_locate` directly in-process and are sensitive to stale `AAPP::Paths::resolve()` cache across tests in a worker; `test_event_envelope` also mutates `ENV{REPO_ROOT}` mid-test.)*

---

## 📦 6. Change Log & Refinement History
*Tracks how the plan evolved across sessions.*
* **2026-11-15:** Plan initialized from `pickup.md`.
* **2026-11-15:** Refined blast radius and locked module boundaries.
<!-- An implementation review adds `## 🔍 7. Implementation Review` (findings, `aapp review flag`) and
     `## 🧩 8. Review Fixes` (the implementer's answers, `aapp review fix`) here, written on first use.
     Neither is written by hand; `aapp review check <id>` lists what is still open (exit 1), so a
     `pre-done` gate can refuse a plan with open findings or unticked fixes. -->

