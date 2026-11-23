# 🗺️ Plan P-197: Docs Ref Plugins Hooks Telemetry
* **Created:** 2026-11-22 | **Last Refined:** 2026-11-22
* **Target Issue / Milestone:** none
* **Plan ID:** P-197
* **Changelog:** Changed: verify and update docs/reference/04-plugin-and-hook-engine.md, 06-plugin-protocol.md, and 09-event-telemetry.md against Perl hook/plugin/logger modules
* **Commit Mode:** microcommits
* **Changelog Mode:** plan
* **Status:** ⚡ In Development
* **Base:** `58c3cd88` (feature/post-port-docs-overhaul)
* **Worktree:** .workspace/P197 (plan/P197-docs-ref-plugins-hooks-telemetry)
* **Group:** P-187
* **Commits:** `4f2576e3`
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
Wave 2 member of `P-187`. Deep-verifies and updates `docs/reference/04-plugin-and-hook-engine.md` (26 legacy hits), `docs/reference/06-plugin-protocol.md`, and `docs/reference/09-event-telemetry.md` against the Perl hook dispatcher, plugin protocol, governance IPC, and `AAPP::Logger` event stream.

---

## 2. Technical Blueprint
- **Sources of truth to inspect:**
  - `lib/docs/core/{hooks,plugin_protocol,event_telemetry,governance,kit_release_hook}.md`
  - `lib/AAPP/Hook.pm`, `lib/AAPP/HookDispatcher.pm`, `lib/AAPP/Governance.pm`, `lib/AAPP/Logger.pm`, `lib/AAPP/Hooks/*.pm`, `lib/AAPP/Runner/{Hooks,HookRun,HookStatus,HookTest,HookHash,Plugins,PluginStatus}.pm`
- **Verification rules (per `P-187 §2`):**
  - Replace all bash hook/plugin `.sh` internals with Perl `AAPP::HookDispatcher` and `AAPP::Hooks::*` behavior while preserving the language-neutral JSON stdin + POSIX env adopter contract.
  - Verify every `AAPP::Logger::log_event` event name, payload field, and `.git/aapp.log` / `aapp.logFile` detail in `09-event-telemetry.md`.
  - Note coordination with `P-109` (lifecycle event coverage), `P-183` (githooks integrity gate), `P-173` (done: `on-refine` at `draft`), `P-207` (`commits.record` on `post-rewrite` refusal), and group `P-204` (`P-205` `post-amend` payload, `P-153` `pre-group`/`post-group` events, `P-206` `group landing`).

### 🔄 Migration & Compatibility Strategy
- **Compatibility Mode**: `Clean Break` (Default)
- **Fallback Inventory**: `None (Clean Break)`

---

## 🔨 3. Implementation Steps & Execution Checklist

### Phase 1: Check Against Code & Contracts
- [x] Task 1.1: Audit `docs/reference/04-plugin-and-hook-engine.md` against `AAPP::HookDispatcher`, `AAPP::Hook`, `AAPP::Hooks::*`, and `lib/docs/core/hooks.md`.
- [x] Task 1.2: Audit `docs/reference/06-plugin-protocol.md` against `AAPP::HookDispatcher`, `AAPP::Governance`, and `lib/docs/core/{plugin_protocol,governance}.md`.
- [x] Task 1.3: Audit `docs/reference/09-event-telemetry.md` against `AAPP::Logger` callers and `lib/docs/core/event_telemetry.md`.

### Phase 2: Update Documentation
- [x] Task 2.1: Update `docs/reference/04-plugin-and-hook-engine.md`.
- [x] Task 2.2: Update `docs/reference/06-plugin-protocol.md`.
- [x] Task 2.3: Update `docs/reference/09-event-telemetry.md`.

### Phase 3: Verification
- [x] Task 3.1: Verify zero broken relative links, zero machine paths, and zero stale `.sh`/bash references.
- [x] Task 3.2: Log any out-of-bounds code or `lib/docs/` discrepancies via `aapp issue log`.

---

## 💥 4. Blast Radius & System Boundaries

### 📂 Target Files (Modifications & Additions)
- [ ] `docs/reference/04-plugin-and-hook-engine.md` -> Verify and update plugin and hook engine reference.
- [ ] `docs/reference/06-plugin-protocol.md` -> Verify and update JSON stdin / POSIX env plugin protocol.
- [ ] `docs/reference/09-event-telemetry.md` -> Verify and update JSONL event telemetry reference.

### 🛑 Out of Bounds (Do Not Touch)
- [ ] `lib/AAPP/` -> Read-only reference; log bugs via `aapp issue log`.
- [ ] `lib/docs/` -> Read-only reference; do not edit contracts.

---

## ❓ 5. Open Questions (Optional / Gate)
*(None — design is fully specified)*

---

## 📦 6. Change Log & Refinement History
* **2026-11-23:** Updated `04-plugin-and-hook-engine.md`, `06-plugin-protocol.md`, and `09-event-telemetry.md`; `core/doc_links` passed (`4/4`).
* **2026-11-23:** Plan activated into ⚡ In Development via start.
* **2026-11-23:** Plan locked and frozen into 🔷 Frozen via freeze.
* **2026-11-23:** Added coordination references for `P-173` (done), `P-207`, and group `P-204` (`P-205`, `P-153`, `P-206`).
* **2026-11-22:** Plan drafted as Wave 2 member of `P-187`.
