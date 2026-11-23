# 🗺️ Plan P-197: Docs Ref Plugins Hooks Telemetry
* **Created:** 2026-11-22 | **Last Refined:** 2026-11-22
* **Target Issue / Milestone:** none
* **Plan ID:** P-197
* **Changelog:** Changed: verify and update docs/reference/04-plugin-and-hook-engine.md, 06-plugin-protocol.md, and 09-event-telemetry.md against Perl hook/plugin/logger modules
* **Commit Mode:** microcommits
* **Changelog Mode:** plan
* **Status:** ✅ Done
* **Base:** `58c3cd88` (feature/post-port-docs-overhaul)
* **Worktree:** .workspace/P197 (plan/P197-docs-ref-plugins-hooks-telemetry)
* **Group:** P-187
* **Commits:** `24201a1a`
<!-- AAPP-PROTOCOL:START v0.9.0 -->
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
* **2026-11-23:** Plan implementation completed and archived to done/.
* **2026-11-23:** Updated `04-plugin-and-hook-engine.md`, `06-plugin-protocol.md`, and `09-event-telemetry.md`; `core/doc_links` passed (`4/4`).
* **2026-11-23:** Plan activated into ⚡ In Development via start.
* **2026-11-23:** Plan locked and frozen into 🔷 Frozen via freeze.
* **2026-11-23:** Added coordination references for `P-173` (done), `P-207`, and group `P-204` (`P-205`, `P-153`, `P-206`).
* **2026-11-22:** Plan drafted as Wave 2 member of `P-187`.
