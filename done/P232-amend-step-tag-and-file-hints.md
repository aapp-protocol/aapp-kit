# 🗺️ Plan P-232: Amend Step Tag And File Hints
* **Created:** 2026-12-16 | **Last Refined:** 2026-12-16
* **Target Issue / Milestone:** #308
* **Plan ID:** P-232
* **Changelog:** Changed: amend's lines are tagged with their step ([ amend:approve ]), and the approve hints name the request's file
* **Commit Mode:** microcommits
* **Changelog Mode:** plan
* **Status:** ✅ Done
* **Base:** `c717daa3` (develop)
* **Worktree:** .workspace/P232 (plan/P232-amend-step-tag-and-file-hints)
* **Commits:** `b527f92b`
<!-- AAPP-PROTOCOL:START v0.9.0 -->
<!-- AAPP-PROTOCOL:END -->

---

## 1. Context & Architectural Goal
`aapp amend` adds its action word itself (`push @AAPP::Runner::words`) without the Logger tag, so its lines read `[ amend ]`, never `[ amend:approve ]`. Its approve hints name the requester ("P-231 makes it") and not the request's file, though the commit holds that file alone. Over the fix limits (4 files, 37 lines), #308 is a plan.

---

## 2. Technical Blueprint
1. **One word adder:** `AAPP::Runner::word_add($word)` pushes the word and sets `$AAPP::Logger::command`; `delegate` and `Runner::Amend::run` both call it.
2. **Approve hints:** each names the file and where its one commit is made: "R<n> approved: its one commit holds `<path>` alone, made in <worktree> (or: from <requester>'s worktree): aapp commit request <n> "<msg>"". The same for the auto-approved request, `land-now`, and a correction's approval (its files).

### 🔄 Migration & Compatibility Strategy
- **Compatibility Mode**: `Clean Break` (Default) | `Backwards Compatible`
- **Fallback Inventory**: `None (Clean Break)`
  *If Backwards Compatible, list every legacy alias, schema shim, or fallback retained, along with its explicit deprecation/retirement date. Unlisted fallbacks are forbidden.*

---

## 🔨 3. Implementation Steps & Execution Checklist
*Phased progression checklist. Mark tasks completed (`[x]`) as you progress so any interrupted or resumed session knows exactly where to pick up.*

### Phase 1: Tag and hints
- [x] Task 1.1: `word_add` in `Runner.pm`, used by `delegate` and `Amend.pm`; the four approve hints name the file. Test: `t/verb/amend.t::test_approve_names_step_and_file`.

### Phase 2: Verification
- [x] Task 2.1: Full suite (`aapp test strict quiet`); log every finding outside the Target Files as an issue.

---

## 💥 4. Blast Radius & System Boundaries
*Defines exactly what files may be modified or created. Serves as a strict boundary wall for execution.*

### 📂 Target Files (Modifications & Additions)
> **Rule for Execution Agent:** You are strictly forbidden from modifying any files outside of this explicit list without prior human approval.
>
> **Authoring rule:** the **first** `backticked path` on a line is the target. Everything after it is prose — the pre-commit hook ignores it, so naming another file in a description does *not* grant access to it. To add a second file, give it its own line. (`NEW FILE` and similar markers are skipped, so the path after them is used.)
- [ ] `lib/AAPP/Runner.pm` -> `word_add`.
- [ ] `lib/AAPP/Runner/Amend.pm` -> `word_add`; the approve hints.
- [ ] `t/verb/amend.t` -> `test_approve_names_step_and_file`.
- [ ] `lib/docs/verbs/amend.md` -> The test's line.

### 🛑 Out of Bounds (Do Not Touch)
- [ ] `lib/AAPP/Logger.pm` -> The tag format stays.

---

## ❓ 5. Open Questions (Optional / Gate)
*Use this section ONLY for genuine, unresolved decisions requiring human input. If the design is fully determined, write `*(None — design is fully specified)*`.*
*Do NOT populate with already-decided choices or answer questions yourself.*
*(None — design is fully specified)*

---

## 📦 6. Change Log & Refinement History
* **2026-12-16:** Plan implementation completed and archived to done/.
* **2026-12-16:** Plan frozen and activated into ⚡ In Development via freeze-start.
*Tracks how the plan evolved across sessions.*
* **2026-12-16:** Plan initialized from `pickup.md`.
* **2026-12-16:** Refined blast radius and locked module boundaries.

