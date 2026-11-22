# 🗺️ Plan P-186: Docs Only Test Gate
* **Created:** 2026-11-22 | **Last Refined:** 2026-11-22
* **Target Issue / Milestone:** none
* **Plan ID:** P-186
* **Changelog:** Added: the sample test gate runs a shorter test command when a plan changed documentation only (`DOCS_PATHS`, `DOCS_TEST_CMD`)
* **Commit Mode:** microcommits
* **Changelog Mode:** plan
* **Status:** ✅ Done
* **Base:** `178b78e1` (develop)
* **Commits:** `e0eb2ac7`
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
The `pre-done` test gate (`examples/hooks/test-gate.sh.sample`, and this repository's copy `.agents/hooks/test-gate.sh`) always runs `TEST_CMD`. Here that is the full kit suite, about five minutes, even for a plan that changed only documentation.

Documentation still has tests of its own. Here, `t/core/doc_links.t` checks front matter, navigation, links that resolve, and that no page holds a `file:///` URI or a home path. That one file is what a docs-only plan needs.

This plan gives the gate an opt-in second command for plans whose commits touch only documentation. The adopter declares which paths count as documentation, because the kit serves many projects and can't know their docs layout.

---

## 2. Technical Blueprint

### 2.1 Two new settings in the gate script
- **`DOCS_PATHS`:** space-separated patterns naming the documentation files. Empty by default, which turns the feature off; the gate then behaves as today.
  - A pattern ending in `/` matches every file below that folder, from the repository root: `docs/` matches `docs/a.md`, but not `lib/docs/a.md`.
  - A pattern without `/` matches top-level files only, as a shell glob: `*.md` matches `README.md`, but not `docs/a.md`.
- **`DOCS_TEST_CMD`:** the command run when every changed file matches `DOCS_PATHS`. When `DOCS_PATHS` is set and `DOCS_TEST_CMD` is empty, the gate refuses (exit 1), naming the setting, just as it refuses an empty `TEST_CMD`. It never skips testing silently.

### 2.2 Which files the plan changed
- The `pre-done` payload's `commits` is a JSON list of the plan's recorded commit hashes.
- The gate takes the hashes from that list and runs `git diff-tree --no-commit-id --name-only -r <sha>` for each, in the plan's checkout (the same folder the tests run in). The union of the names is the plan's changed files.
- **When it can't tell:** if there are no hashes, a `git diff-tree` fails, or the list comes out empty, the gate runs `TEST_CMD` and says why. Doubt leads to more testing, never less.

### 2.3 The decision and its output
- **`DOCS_PATHS` empty:** `TEST_CMD`, as today.
- **Every changed file matches:** `DOCS_TEST_CMD`. The success line says so: `✅ [Test Gate] docs only (<n> files): '<DOCS_TEST_CMD>' green for <plan>`.
- **Any file doesn't match:** `TEST_CMD`. The line names the first file that didn't match, so the choice is visible.
- The review check (open findings refuse `done`) and the clean-tree check run before either command, unchanged.
- A failing command reports as today: the test summary or the last 20 lines, under the name of the command that ran.

### 2.4 This repository's gate
- `.agents/hooks/test-gate.sh` gets the same logic, with:
  - `DOCS_PATHS='docs/ *.md'`: the `docs/` pages and the top-level manuals (`README.md`, `MANUAL.md`, `COOKBOOK.md`, `CHEATSHEET.md`, `CHANGELOG.md`). `lib/docs/` (the test contracts), `templates/` and `.agents/` stay out, because tests read them.
  - `DOCS_TEST_CMD='./aapp test strict quiet file doc_links'`.
- Its registry line in `.agents/skills/aapp-hooks/registry.tsv` is re-pinned (`aapp hook-hash`), in the same commit as the script.

### 🔄 Migration & Compatibility Strategy
- **Compatibility Mode**: `Clean Break` (Default)
- **Fallback Inventory**: `None (Clean Break)`. An empty `DOCS_PATHS` is the feature switched off, not a fallback. "Can't tell → `TEST_CMD`" (§2.2) is the stricter path, printed when taken.

### 🧪 Test inventory
| Test | Kind | Proves |
| :--- | :--- | :--- |
| `t/core/hooks.t::test_pre_done_test_gate_docs_only` | new | with `DOCS_PATHS` set, a plan whose commits touch only matching files runs `DOCS_TEST_CMD` and not `TEST_CMD`; a plan touching another file runs `TEST_CMD`; `lib/docs/x.md` doesn't match `docs/`; a set `DOCS_PATHS` with an empty `DOCS_TEST_CMD` refuses |
| `t/core/hooks.t::test_pre_done_test_gate_sample` | kept | the sample's defaults leave `DOCS_PATHS` empty, so its passing, failing, dirty, unset and timeout cases run as today |
| `t/actions/E6.pm` (test gate step) | kept | it replaces only the `TEST_CMD` line of the sample; with `DOCS_PATHS` empty the recorded facts stay the same |

---

## 🔨 3. Implementation Steps & Execution Checklist
Each test is written with its task, together with its contract line in `lib/docs/core/hooks.md`.

### Phase 1: The sample
- [x] Task 1.1: Add `DOCS_PATHS` and `DOCS_TEST_CMD` (both empty) to `examples/hooks/test-gate.sh.sample`, with a header note on what they do and the pattern rules (§2.1).
- [x] Task 1.2: Add the changed-files step (§2.2) and the decision and output (§2.3), after the review check.
  **Tests:** `test_pre_done_test_gate_docs_only`; `test_pre_done_test_gate_sample` still passes.

### Phase 2: This repository's gate
- [x] Task 2.1: Bring `.agents/hooks/test-gate.sh` in line with the sample, with the values in §2.4.
- [x] Task 2.2: Re-pin its line in `.agents/skills/aapp-hooks/registry.tsv` with `aapp hook-hash`, in the same commit.

### Phase 3: Docs and verification
- [x] Task 3.1: `docs/reference/04-plugin-and-hook-engine.md` §7: a "Docs-only plans" bullet (the two settings, the pattern rules, doubt runs `TEST_CMD`).
- [x] Task 3.2: `CHEATSHEET.md` Test gate row: name `DOCS_PATHS` / `DOCS_TEST_CMD`.
- [x] Task 3.3: Run `./aapp test strict quiet`; all green.
- [x] Task 3.4: Log every finding outside the Target Files as an issue (`aapp issue log`); none stays in chat only.

---

## 💥 4. Blast Radius & System Boundaries

### 📂 Target Files (Modifications & Additions)
> **Rule for Execution Agent:** You are strictly forbidden from modifying any files outside of this explicit list without prior human approval.
>
> **Authoring rule:** the **first** `backticked path` on a line is the target. Everything after it is prose — the pre-commit hook ignores it, so naming another file in a description does *not* grant access to it. To add a second file, give it its own line. (`NEW FILE` and similar markers are skipped, so the path after them is used.)
- [ ] `examples/hooks/test-gate.sh.sample` -> the two settings, changed files, decision.
- [ ] `.agents/hooks/test-gate.sh` -> the same, with this repository's values.
- [ ] `.agents/skills/aapp-hooks/registry.tsv` -> re-pinned gate line.
- [ ] `t/core/hooks.t` -> `test_pre_done_test_gate_docs_only`.
- [ ] `lib/docs/core/hooks.md` -> its contract line.
- [ ] `docs/reference/04-plugin-and-hook-engine.md` -> §7 bullet.
- [ ] `CHEATSHEET.md` -> Test gate row.

### 🛑 Out of Bounds (Do Not Touch)
- [ ] `lib/AAPP/` -> no kit code changes; the gate is an adopter-side script.
- [ ] `t/actions/E6.pm` -> unchanged; the feature is off by default.

---

## ❓ 5. Open Questions (Optional / Gate)
*(None — design is fully specified)*

---

## 📦 6. Change Log & Refinement History
* **2026-11-22:** Plan implementation completed and archived to done/.
* **2026-11-22:** Plan frozen and activated into ⚡ In Development via freeze-start.
* **2026-11-22:** Plan restored: Out of Bounds narrowed to lib/AAPP/
* **2026-11-22:** Plan aborted: Out of Bounds lib/ covers a Target File; redrafting section 4
* **2026-11-22:** Plan frozen and activated into ⚡ In Development via freeze-start.
*Tracks how the plan evolved across sessions.*
* **2026-11-22:** Drafted: an opt-in docs-only command for the sample test gate; this repository runs `doc_links` for docs-only plans.
<!-- An implementation review adds `## 🔍 7. Implementation Review` (findings, `aapp review flag`) and
     `## 🧩 8. Review Fixes` (the implementer's answers, `aapp review fix`) here, written on first use.
     Neither is written by hand; `aapp review check <id>` lists what is still open (exit 1), so a
     `pre-done` gate can refuse a plan with open findings or unticked fixes. -->

