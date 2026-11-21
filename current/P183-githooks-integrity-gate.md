# 🗺️ Plan P-183: Githooks Integrity Gate
* **Created:** 2026-11-21 | **Last Refined:** 2026-11-21
* **Target Issue / Milestone:** #[Issue ID or Milestone] *(`aapp draft <slug> issue <num>` writes the issue ID here and links this plan in the issue's `Target Plan / Fix` cell — the issue stays open until the fix ships)*
* **Plan ID:** P-183
* **Changelog:** Added: .githooks integrity gate with read-only permissions, manifest SHA-256 verification, core.hooksPath check, and retired-file cleanup
* **Commit Mode:** microcommits
* **Changelog Mode:** plan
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
`.githooks/` is the enforcement root for AAPP (`blast-radius-guard`, `aapp-pre-commit`, `aapp-commit-msg`, `aapp-post-commit`, `aapp-post-rewrite`). Today `WriteGuard` blocks structured `Write`/`Edit` tool calls to `.githooks/*`, but there is no mechanical gate against shell commands, user mistakes, third-party hook installers, or commits inside the `.githooks` worktree deleting, adding, or altering files—and `aapp init` leaves retired kit files (such as `aapp-lib.sh`, `attribution.sh`, `commit_engine.sh`, `plan_states.sh`) behind on upgrade.

**Goal:** Enforce active integrity over `.githooks/` and `core.hooksPath`:
1. Keep `.githooks/` and kit-owned engines read-only (`0555`) outside `aapp init` / `aapp develop`.
2. Verify `.githooks/` against a SHA-256 manifest (and `core.hooksPath == '.githooks'`) fail-closed in `PreCommit` and `aapp`.
3. Gate commits inside the `.githooks` worktree and clean retired kit files during `aapp init`.

---

## 2. Technical Blueprint

### 2.1 Manifest & Integrity Verifier (`AAPP::Runner::Init` + `AAPP::Hooks::PreCommit` + `AAPP::Runner`)
- `aapp init` (and `aapp develop` for `aapp-pre-commit-develop`) writes `.githooks/.manifest` recording the exact set of kit-managed engines and wrappers with **whole-file** SHA-256 hashes (including any user-owned `# 2. Project-Specific Checks` tail in wrappers; intentional edits to project checks are re-hashed by re-running `aapp init`).
- `aapp init` removes retired kit hook files from `.githooks/` (`aapp-lib.sh`, `attribution.sh`, `commit_engine.sh`, `plan_states.sh`, or any file not in the manifest and not explicitly user-owned).
- Before running, `AAPP::Hooks::PreCommit` and `AAPP::Runner` (every `aapp` verb except `init`, `develop`, `help`, `version`) verify:
  1. `git config core.hooksPath` still points to `.githooks`.
  2. Every file in `.githooks/.manifest` exists with the expected permissions and whole-file SHA-256 hash, and no unexpected files were added to `.githooks/`.
  3. On mismatch, fail closed with a clear diagnostic instructing the user to inspect or run `aapp init`.

### 2.2 Active Read-Only Protection
- Unconditionally on POSIX systems outside `aapp init` and `aapp develop`, `.githooks/` and its kit-owned files are set read-only (`0555` for `.githooks/` and executable engines/wrappers; `0444` for `.githooks/.manifest`) so accidental `rm`, `mv`, or third-party hook managers cannot delete, overwrite, or append to them.
- `aapp init` and `aapp develop` temporarily `chmod u+w` before syncing and restore `0555`/`0444` afterward. (Because `.git/worktrees/.githooks/` lives under `.git/`, git index/commit operations in `.githooks` still work.)

### 2.3 `.githooks` Worktree & `Bash` Guardrails
- `PreCommit` refuses manual commits inside the `.githooks` worktree unless invoked by an authorized `aapp init` / `aapp develop` operation and passing manifest verification.
- `WriteGuard` extends `PreToolUse` protection to flag `Bash` commands targeting `.githooks/` or `.git/hooks/` (best-effort agent guard alongside the authoritative OS/manifest gates).

### 🔄 Migration & Compatibility Strategy
- **Compatibility Mode**: `Clean Break` (Default)
- **Fallback Inventory**: `None (Clean Break)`

---

## 🔨 3. Implementation Steps & Execution Checklist
*Phased progression checklist. Mark tasks completed (`[x]`) as you progress so any interrupted or resumed session knows exactly where to pick up.*

### Phase 1: Manifest & `aapp init` / `aapp develop` Hardening
- [ ] Task 1.1: Write `.githooks/.manifest` during `aapp init` and `aapp develop`, recording expected filenames and whole-file SHA-256 hashes.
- [ ] Task 1.2: Remove retired kit hook scripts (`aapp-lib.sh`, `attribution.sh`, `commit_engine.sh`, `plan_states.sh`) during `aapp init`.
- [ ] Task 1.3: Unconditionally apply `chmod 0555` on `.githooks/` and kit-owned files (`0444` on `.manifest`) after sync (temporarily `chmod u+w` during `init` / `develop`).

### Phase 2: Fail-Closed Verification & Gates
- [ ] Task 2.1: Add `.githooks/.manifest` + `core.hooksPath` verification in `AAPP::Hooks::PreCommit` and `AAPP::Runner` (every verb except `init`, `develop`, `help`, `version`).
- [ ] Task 2.2: Gate commits inside the `.githooks` worktree in `AAPP::Hooks::PreCommit`.
- [ ] Task 2.3: Extend `AAPP::Hooks::WriteGuard` to guard against `Bash` tool calls targeting `.githooks/` or `.git/hooks/`.

### Phase 3: Verification & Documentation
- [ ] Task 3.1: Add tests for manifest verification, missing/extra/tampered hook files, `core.hooksPath` tampering, read-only permissions, and retired-file cleanup.
- [ ] Task 3.2: Run `./aapp test strict quiet` and verify `CHANGELOG.md` updates.
- [ ] Task 3.3: Update `ARCHITECTURE.md`, `.agents/CODEMAP.md`, and `docs/reference/` for `.githooks/` integrity enforcement.
- [ ] Task 3.4: Log every finding outside the Target Files as an issue (`aapp issue log`); none stays in chat only.

---

## 💥 4. Blast Radius & System Boundaries *(PROPOSED — not locked)*
*Defines exactly what files may be modified or created. Serves as a strict boundary wall for execution.*

### 📂 Target Files (Modifications & Additions)
> **Rule for Execution Agent:** You are strictly forbidden from modifying any files outside of this explicit list without prior human approval.
>
> **Authoring rule:** the **first** `backticked path` on a line is the target. Everything after it is prose — the pre-commit hook ignores it, so naming another file in a description does *not* grant access to it. To add a second file, give it its own line. (`NEW FILE` and similar markers are skipped, so the path after them is used.)
- [ ] `lib/AAPP/Runner/Init.pm` -> Manifest generation, retired `.sh` cleanup, and `0555` permission enforcement.
- [ ] `lib/AAPP/Runner/Develop.pm` -> Update manifest and permissions for `aapp-pre-commit-develop`.
- [ ] `lib/AAPP/Hooks/PreCommit.pm` -> Verify manifest, `core.hooksPath`, and gate `.githooks` worktree commits.
- [ ] `lib/AAPP/Hooks/WriteGuard.pm` -> Best-effort `Bash` tool guard for `.githooks/` and `.git/hooks/`.
- [ ] `lib/AAPP/Runner.pm` -> Fail-closed integrity check on every verb except `init`, `develop`, `help`, `version`.
- [ ] `t/core/init.t` -> Retired-file cleanup, manifest, and `0555` tests.
- [ ] `t/core/pre_commit.t` -> Tampered/missing/extra `.githooks` and `core.hooksPath` tests.
- [ ] `ARCHITECTURE.md` -> Document `.githooks/` integrity gate and manifest.
- [ ] `.agents/CODEMAP.md` -> Document manifest/integrity owner.

### 🛑 Out of Bounds (Do Not Touch)
- [ ] `.githooks/` -> Never listed in Target Files (Pair 5 self-protection).

---

## ❓ 5. Open Questions (Optional / Gate)
*Use this section ONLY for genuine, unresolved decisions requiring human input. If the design is fully determined, write `*(None — design is fully specified)*`.*
*Do NOT populate with already-decided choices or answer questions yourself.*
* [x] **Question 1 (Read-only `.githooks/` permissions):** `chmod 0555` on `.githooks/` (`0444` on `.manifest`) is the unconditional default on POSIX systems; `aapp init` / `aapp develop` temporarily unlock to sync. Decided 2026-11-21.
* [x] **Question 2 (Which `aapp` entrypoints fail closed):** `.githooks/.manifest` + `core.hooksPath` verification runs in `PreCommit` and in `AAPP::Runner` on every `aapp` verb except `init`, `develop`, `help`, and `version`. Decided 2026-11-21.
* [x] **Question 3 (Wrapper hooks with project-specific checks):** `.githooks/.manifest` hashes the whole file for every file in `.githooks/` (protecting against silent appends); intentional edits to `# 2. Project-Specific Checks` are re-hashed by `aapp init`. Decided 2026-11-21.

---

## 📦 6. Change Log & Refinement History
*Tracks how the plan evolved across sessions.*
* **2026-11-21:** Plan initialized from `pickup.md`.
* **2026-11-21:** Refined blast radius and locked module boundaries.
* **2026-11-21:** Resolved Q1–Q3 (`0555` unconditional default, fail-closed in `PreCommit` + `Runner.pm`, whole-file SHA-256 manifest).
<!-- An implementation review adds `## 🔍 7. Implementation Review` (findings, `aapp review flag`) and
     `## 🧩 8. Review Fixes` (the implementer's answers, `aapp review fix`) here, written on first use.
     Neither is written by hand; `aapp review check <id>` lists what is still open (exit 1), so a
     `pre-done` gate can refuse a plan with open findings or unticked fixes. -->

