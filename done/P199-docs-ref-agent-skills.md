# 🗺️ Plan P-199: Docs Ref Agent Skills
* **Created:** 2026-11-22 | **Last Refined:** 2026-11-22
* **Target Issue / Milestone:** none
* **Plan ID:** P-199
* **Changelog:** Changed: verify and update docs/reference/14-agent-skills-and-slash-commands.md against .agents/skills/ and Perl CLI
* **Commit Mode:** microcommits
* **Changelog Mode:** plan
* **Status:** ✅ Done
* **Base:** `5435d43a` (feature/post-port-docs-overhaul)
* **Worktree:** .workspace/P199 (plan/P199-docs-ref-agent-skills)
* **Group:** P-187
* **Commits:** `700c3902`
<!-- AAPP-PROTOCOL:START v0.9.0 -->
<!-- AAPP-PROTOCOL:END -->

---

## 1. Context & Architectural Goal
Wave 2 member of `P-187`. Verifies and updates `docs/reference/14-agent-skills-and-slash-commands.md` against `.agents/skills/*/SKILL.md`, `lib/docs/core/template_sync.md`, and the noun-first CLI.

---

## 2. Technical Blueprint
- **Sources of truth to inspect:**
  - `.agents/skills/*/SKILL.md`
  - `lib/docs/core/template_sync.md`, `lib/docs/verbs/*.md`
  - `lib/AAPP/Runner/Init.pm`, `lib/AAPP/Sync.pm`
- **Verification rules (per `P-187 §2`):**
  - Verify every listed skill name, slash command, and underlying `aapp` verb matches `.agents/skills/` and `lib/AAPP/Runner/`.
  - Remove all stale `aapp refine` / bash references.
  - Note coordination with `P-173` (done: agent lifecycle checklists) and group `P-204` (`P-205` `aapp amend`, `P-153` `aapp group` & spec delimiter, `P-206` `group landing`).

### 🔄 Migration & Compatibility Strategy
- **Compatibility Mode**: `Clean Break` (Default)
- **Fallback Inventory**: `None (Clean Break)`

---

## 🔨 3. Implementation Steps & Execution Checklist

### Phase 1: Check Against Code & Contracts
- [x] Task 1.1: Audit `docs/reference/14-agent-skills-and-slash-commands.md` against `.agents/skills/*/SKILL.md` and `lib/docs/verbs/*.md`.

### Phase 2: Update Documentation
- [x] Task 2.1: Update `docs/reference/14-agent-skills-and-slash-commands.md` with verified skills, commands, and zero legacy references.

### Phase 3: Verification
- [x] Task 3.1: Verify zero broken relative links, zero machine paths, and zero stale `.sh`/`aapp refine` references.
- [x] Task 3.2: Log any out-of-bounds code or `lib/docs/` discrepancies via `aapp issue log`.

---

## 💥 4. Blast Radius & System Boundaries

### 📂 Target Files (Modifications & Additions)
- [ ] `docs/reference/14-agent-skills-and-slash-commands.md` -> Verify and update agent skills and slash commands reference.

### 🛑 Out of Bounds (Do Not Touch)
- [ ] `lib/AAPP/` -> Read-only reference; log bugs via `aapp issue log`.
- [ ] `lib/docs/` -> Read-only reference; do not edit contracts.

---

## ❓ 5. Open Questions (Optional / Gate)
*(None — design is fully specified)*

---

## 📦 6. Change Log & Refinement History
* **2026-11-23:** Plan implementation completed and archived to done/.
* **2026-11-23:** Updated `14-agent-skills-and-slash-commands.md` (`aapp plan commit`, `P-173` scratch checklists, removed `state_matrix.md`); `core/doc_links` passed (`4/4`).
* **2026-11-23:** Plan activated into ⚡ In Development via start.
* **2026-11-23:** Plan locked and frozen into 🔷 Frozen via freeze.
* **2026-11-23:** Updated coordination references to `P-173` (done) and group `P-204` (`P-205`, `P-153`, `P-206`).
* **2026-11-22:** Plan drafted as Wave 2 member of `P-187`.
