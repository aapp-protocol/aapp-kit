# 🗺️ Plan P-267: Pickup Promote
* **Created:** 2026-12-29
* **Last Refined:** 2026-12-29
* **Target Issue:** #[Issue ID] *(`aapp draft <slug> issue <num>` writes the issue ID here and links this plan in the issue's `Target Plan / Fix` cell — the issue stays open until the fix ships)*
* **Plan ID:** P-267
* **Changelog:** Changed: Pickup Promote
* **Commit Mode:** microcommits
* **Changelog Mode:** plan
* **Status:** ❌ Aborted
* **Aborted:** 2026-12-29
* **Abort Reason:** aapp pickup draft already exists
* **Base:** none
* **Commits:** none
<!-- AAPP-PROTOCOL:START v0.9.0 -->
<!-- AAPP-PROTOCOL:END -->

---

## 1. Context & Architectural Goal
*Provide a concise summary of WHAT is being built, WHY it is being designed this way, and key technical constraints.*

---

## 2. Technical Blueprint
*Detailed technical architecture, interfaces, data models, or algorithms written for both human and agent understanding.*

### 🔄 Migration & Compatibility Strategy
- **Compatibility Mode**: `Clean Break` (Default) | `Backwards Compatible`
- **Fallback Inventory**: `None (Clean Break)`
  *If Backwards Compatible, list every legacy alias, schema shim, or fallback retained, along with its explicit deprecation/retirement date. Unlisted fallbacks are forbidden.*

---

## 🔨 3. Implementation Steps & Execution Checklist
*Phased progression checklist. Mark tasks completed (`[x]`) as you progress so any interrupted or resumed session knows exactly where to pick up. A task given up is closed by a deviation (`aapp amend deviation <id> task <n.m> "<reason>"`, written `[-]`); `aapp done` refuses open tasks.*

### Phase 1: Foundation & Setup
- [ ] Task 1.1: ...
- [ ] Task 1.2: ...

### Phase 2: Core Implementation
- [ ] Task 2.1: ...
- [ ] Task 2.2: ...

### Phase 3: Verification & Documentation
- [ ] Task 3.1: Run automated test suites and verify edge cases.
- [ ] Task 3.2: Update user-facing documentation per `.agents/PROJECT.MD` (`MANUAL.md`, `README.md`, or `docs/`) if CLI verbs, configuration, or workflows were introduced or changed.
- [ ] Task 3.3: Update `ARCHITECTURE.md` and `.agents/CODEMAP.md` if new modules, commands, or interface contracts were introduced.
- [ ] Task 3.4: Verify `CHANGELOG.md` updates and run syntax/build checks.
- [ ] Task 3.5: Log every finding outside the Target Files as an issue (`aapp issue log`); none stays in chat only.

*A group's last member adds `### Clean-up`: one task per leftover a member logged, naming its deviation (`P-<n>` DEV-<k>).*

---

## 💥 4. Blast Radius & System Boundaries
*Defines exactly what files may be modified or created. Serves as a strict boundary wall for execution.*

### 📂 Target Files (Modifications & Additions)
> **Rule for Execution Agent:** You are strictly forbidden from modifying any files outside of this explicit list without prior human approval.
>
> **Authoring rule:** the **first** `backticked path` on a line is the target. Everything after it is prose — the pre-commit hook ignores it, so naming another file in a description does *not* grant access to it. To add a second file, give it its own line. (`NEW FILE` and similar markers are skipped, so the path after them is used.)
- [ ] `src/path/to/file.ext` -> Description of specific modification.
- [ ] `NEW FILE` -> `src/path/to/new_file.ext` -> Purpose of the new component.

### 🛑 Out of Bounds (Do Not Touch)
- [ ] `src/core/critical_module.ext` -> Core module is frozen; do not refactor.
- [ ] `src/auth/` -> Authentication flow must remain completely isolated.

---

## ❓ 5. Open Questions (Optional / Gate)
*Use this section ONLY for genuine, unresolved decisions requiring human input. Write `*(None — design is fully specified)*` only when a plan has no open questions at draft time.*
*Do NOT invent already-decided questions or answer questions yourself.*
*Once the developer answers a question, do NOT delete it — check it off and record the decision taken (`* [x] **Question N:** ... — **Decision:** <decision taken>`) so the decision trail stays in the plan.*
* [ ] **Question 1:** [Describe genuine ambiguity or fork in the road requiring human decision]

---

## 📦 6. Change Log & Refinement History
* **2026-12-29:** Plan aborted: aapp pickup draft already exists
*Tracks how the plan evolved across sessions.*
* **2026-12-29:** Plan initialized from `pickup.md`.
* **2026-12-29:** Refined blast radius and locked module boundaries.

