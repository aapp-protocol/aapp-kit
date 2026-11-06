# 🗺️ Plan P-151: Governance Path Scope Analysis
* **Created:** 2026-11-06 | **Last Refined:** 2026-11-06
* **Target Issue / Milestone:** none
* **Plan ID:** P-151
* **Changelog:** Added: governance path scope analyzer and terminal lease reconciliation step in plan done
* **Commit Mode:** microcommits
* **Changelog Mode:** plan
<!-- The plan's single CHANGELOG.md entry: `<Added|Changed|Fixed>: <one line>`. `aapp draft` pre-fills it
     from the title; reword it and pick the section while refining. `aapp commit` writes it into
     CHANGELOG.md on the plan's first code commit; `aapp freeze` refuses a missing or malformed field. -->
* **Status:** 🟣 Under Review
* **Base:** none
* **Commits:** none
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

### 📜 Background & Problem Statement
External governance authorities (remote dashboards, web-based review consoles, CI gatekeepers, or daemon scripts invoked via `aapp.governanceHandler`) do not author code, nor do they clone or inspect raw repository source diffs. Their authoritative domain is **blast radius governance, file ownership, and lease tracking**:
1. *Has this agent modified only the paths it was authorized to touch?*
2. *Are file leases held by this plan released when the plan finishes?*

Currently, Plan 131 established the IPC conduit and lifecycle gates (`freeze`, `start`, `done`, `abort`, `verify_amendment`), but lacked path fingerprinting. Plan 130 settles group amendments and file leases, but avoids entangling complex path-hashing lifecycle mechanics into its own deliverable.

### 🎯 Architectural Goal
This plan introduces a dedicated, standalone module—`AAPP::Governance::Scope`—responsible for canonical path normalization, deterministic scope fingerprinting (`scope_hash`), and terminal scope reconciliation:
- **Fast-Path Performance Invariant**: If `aapp.governanceHandler` is not configured, AAPP skips all path hashing and external IPC completely. Zero performance overhead for standard local developer runs.
- **Pre-Commit Enforcement**: When the governance handler is set, `pre-commit` evaluates staged paths against the allowed scope, computes the `scope_hash`, and passes it in the verification payload.
- **Done Step Reconciliation & Lease Release**: Right before a plan archives in `aapp plan done`, the module performs a terminal scope audit across all commits recorded by the plan and sends a `scope_released` notification to the external handler, freeing any held leases.

---

## 2. Technical Blueprint

### 2.1 The Scope Engine (`lib/AAPP/Governance/Scope.pm`)
`AAPP::Governance::Scope` encapsulates all path analysis and hashing logic:

1. **Activation Guard (`is_active()`)**:
   - Returns true **only** if `AAPP::Governance::governance_handler()` is set and non-empty.
   - If false, all calling hooks immediately return without computing hashes or inspecting diffs.

2. **Path Normalization (`normalize_paths(@paths)`)**:
   - Strips leading `./` and redundant slashes.
   - Normalizes repository-relative paths.
   - Drops duplicate paths.
   - Sorts byte-for-byte in standard ASCII order.

3. **Deterministic Fingerprint (`scope_hash(@paths)`)**:
   - Takes a list of normalized paths.
   - Computes hex-encoded SHA-256 over paths joined by newlines:
     ```perl
     my $data = join("\n", @sorted_normalized_paths);
     return Digest::SHA::sha256_hex($data);
     ```
   - Language-agnostic: an external handler in Go, Python, Node, or Bash computes the identical hash.

4. **Staged Scope Analysis (`analyze_staged_scope($plan_file)`)**:
   - Reads declared Target Files (§4) from the plan file.
   - Gathers currently staged files via `git diff --cached --name-only`.
   - Computes:
     - `staged_paths`: sorted list of staged paths.
     - `declared_paths`: sorted list of allowed target paths.
     - `scope_hash`: hash of the plan's authorized scope.
     - `staged_hash`: hash of currently staged files.

5. **Terminal Scope Reconciliation (`reconcile_done_scope($plan_id, $plan_file)`)**:
   - Queries all commits recorded in the plan header (`* **Commits:**`).
   - Collects the union of all files committed by those commits (`git diff-tree --no-commit-id --name-only -r <sha>`).
   - Compares the committed union against the plan's declared Target Files (and approved amendment leases).
   - If `aapp.governanceHandler` is configured, invokes the handler with action `scope_released`:
     ```json
     {
       "protocol_version": "1.0",
       "event": "lifecycle_gate",
       "action": "scope_released",
       "plan_id": "P-XX",
       "scope_hash": "...",
       "committed_files": ["lib/Foo.pm", "t/foo.t"],
       "repo_root": "/path/to/repo"
     }
     ```
   - Handler exit `0` confirms terminal reconciliation and lease release.
   - Emits structured logging telemetry via `AAPP::Logger::log_event('governance', 'scope_release', {...})` recording `plan_id`, `scope_hash`, `delivery` status (`sent`|`failed`|`timeout`), handler exit code, and fault-tracing diagnostics in `.git/aapp.log`.

### 2.2 Hook & Verb Wiring

#### A. Pre-Commit Integration (`lib/AAPP/Hooks/PreCommit.pm`)
- At the start of pre-commit governance validation:
  ```perl
  return RETURN_OK unless AAPP::Governance::Scope::is_active();
  my $analysis = AAPP::Governance::Scope::analyze_staged_scope($plan_file);
  ```
- Injects `scope_hash` and `staged_paths` into the `amendment_gate` / `verify_amendment` payload.

#### B. Done Verb Integration (`lib/AAPP/Runner/Plan/Done.pm`)
- During the pre-flight checks of `aapp plan done <id>`:
  ```perl
  if ( AAPP::Governance::Scope::is_active() ) {
      my $ok = AAPP::Governance::Scope::reconcile_done_scope($pid, $pf);
      return RETURN_FAIL unless $ok;
  }
  ```
- Notifies the external handler that all file leases held by `$pid` are now released.

### 2.3 Governance Core Protocol Updates (`lib/AAPP/Governance.pm`)
This plan also updates `lib/AAPP/Governance.pm` to resolve two protocol gaps identified during real-world usage:
1. **Lifecycle Mode Parity for `verify_amendment`**:
   Currently, `verify_amendment` allows in every mode when no handler is set. It must follow the exact same mode rules as `check_gate`:
   - `autonomous`: Approves automatically with `decision => 'allow'`.
   - `strict` (with no handler): Refuses fail-closed (`RETURN_FAIL`) and prints `AAPP::Output::gate_refusal_banner`.
   - `lax` (with no handler): Emits `AAPP::Output::gate_warning_banner` and permits execution (`decision => 'warn'`).
   - `hitl` (with no handler): Falls back to ledger verification.
2. **Comprehensive Payload Fields**:
   Instead of conflating `id`, `plan_id`, and `group_id` to the group ID, `verify_amendment` accepts and passes:
   - `subaction`: `approve`, `decision`, `deviation`, or `join`.
   - `scope`: `group` or `plan`.
   - `plan_id`: The requester or standalone plan's ID.
   - `group_id`: The group plan's ID (or empty string for standalone plan scope).
   - `r_num`: The request number if applicable.
   - `file`: Path associated with the request or deviation.
   - `why`: The mandatory rationale string.
   - `land_now`: Boolean indicating immediate landing via mini-plan vs landing with `done`.
   - `governance_mode`: The active mode string (`hitl`, `strict`, `lax`, `autonomous`).
   - `scope_hash`: The deterministic SHA-256 fingerprint of the plan's authorized paths.

### 🔄 Migration & Compatibility Strategy
- **Compatibility Mode**: `Clean Break` (Default).
- **Fallback Inventory**: `None`. If `aapp.governanceHandler` is not configured, the module is inert and does not execute.

---

## 🔨 3. Implementation Steps & Execution Checklist

### Phase 1: Core Engine (`AAPP::Governance::Scope` & Protocol Updates)
- [ ] Task 1.1: Author `lib/AAPP/Governance/Scope.pm` with `is_active`, `normalize_paths`, and deterministic `scope_hash`.
- [ ] Task 1.2: Implement `analyze_staged_scope` computing staged vs declared path sets.
- [ ] Task 1.3: Implement `reconcile_done_scope` gathering plan commit unions and dispatching `scope_released` IPC.
- [ ] Task 1.4: Update `lib/AAPP/Governance.pm` to align `verify_amendment` with lifecycle mode rules (strict fails closed without handler, lax warns, autonomous approves) and expand payload fields (`subaction`, `scope`, `plan_id`, `group_id`, `r_num`, `file`, `why`, `land_now`, `governance_mode`, `scope_hash`).

### Phase 2: Hook & Verb Integration
- [ ] Task 2.1: Wire `AAPP::Governance::Scope` into `lib/AAPP/Hooks/PreCommit.pm` (fast exit when no handler).
- [ ] Task 2.2: Wire `reconcile_done_scope` into `lib/AAPP/Runner/Plan/Done.pm` prior to archival.

### Phase 3: Verification & Documentation
- [ ] Task 3.1: Author dedicated test suite `t/core/governance_scope.t` testing normalization, hash determinism, and fast-exit bypass when handler is unset.
- [ ] Task 3.2: Author documentation contract in `lib/docs/core/governance_scope.md`.
- [ ] Task 3.3: Update `MANUAL.md` documenting the `scope_hash` recipe, payload schemas, and `scope_released` event for external handler authors.
- [ ] Task 3.4: Run full kit test suite (`aapp test`) confirming zero regressions.

---

## 💥 4. Blast Radius & System Boundaries

### 📂 Target Files (Modifications & Additions)
> **Rule for Execution Agent:** You are strictly confined to the files listed under `### 📂 Target Files`.
- [ ] `NEW FILE` -> `lib/AAPP/Governance/Scope.pm` -> Scope normalization, hashing, and reconciliation engine.
- [ ] `NEW FILE` -> `lib/docs/core/governance_scope.md` -> Core test contract for scope analysis.
- [ ] `NEW FILE` -> `t/core/governance_scope.t` -> Unit tests for path normalization, hashing, and reconciliation.
- [ ] `lib/AAPP/Governance.pm` -> Mode rules parity and comprehensive payload fields for verify_amendment.
- [ ] `lib/AAPP/Hooks/PreCommit.pm` -> Integrate scope hash evaluation on commit when handler is configured.
- [ ] `lib/AAPP/Runner/Plan/Done.pm` -> Invoke terminal scope reconciliation and lease release on plan done.
- [ ] `MANUAL.md` -> External authority documentation for scope hashing and lease release lifecycle.

### 🛑 Out of Bounds (Do Not Touch)
- [ ] `lib/AAPP/JSON.pm` -> Core JSON parser is complete.
- [ ] `lib/AAPP/Text.pm` -> Text normalizer is locked.
- [ ] `.githooks/blast-radius-guard` -> Tool-use interceptor remains unchanged.

---

## ❓ 5. Open Questions (Optional / Gate)
* [x] **Question 1 (Telemetry Payload vs IPC)**: Decided with developer (2026-11-06): Both stdio IPC and structured telemetry (`command => "governance", event => "scope_release"`), capturing delivery status, handler response, and failure diagnostics for offline fault tracing.
* [x] **Question 2 (Group Placement)**: Decided with developer (2026-11-06): Standalone plan executed after Group P-111, preserving the focus of the main Perl port.

---

## 📦 6. Change Log & Refinement History
* **2026-11-06:** Added Governance.pm updates: verify_amendment mode rule parity with check_gate, and rich payload fields (subaction, scope, plan_id, group_id, r_num, file, why, land_now, governance_mode).
* **2026-11-06:** Refined with developer: Q1 decided (both stdio IPC and structured telemetry for fault tracing) and Q2 decided (standalone plan executed post-P-111).
* **2026-11-06:** Initial draft scaffolded per user architectural brief: standalone `AAPP::Governance::Scope` module with fast bypass when no handler is configured, pre-commit scope hashing, and terminal lease release in `done`.
