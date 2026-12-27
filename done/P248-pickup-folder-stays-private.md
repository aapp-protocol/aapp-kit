# 🗺️ Plan P-248: Pickup Folder Stays Private
* **Created:** 2026-12-27
* **Last Refined:** 2026-12-27
* **Target Issue:** none
* **Plan ID:** P-248
* **Changelog:** Added: the pre-commit hook refuses any file staged under .plans/pickup/ but its .gitignore and .gitkeep; pickup draft, delete and commit commit pickup.md only
* **Commit Mode:** microcommits
* **Changelog Mode:** plan
* **Status:** ✅ Done
* **Also Closes:** #340
* **Base:** `fb3e60d3` (develop)
* **Worktree:** .workspace/P248 (plan/P248-pickup-folder-stays-private)
* **Commits:** `25aa28ef`
<!-- AAPP-PROTOCOL:START v0.9.0 -->
<!-- AAPP-PROTOCOL:END -->

---

## 1. Context & Architectural Goal
`.plans/pickup/` is the project's private store: transcripts, chat dumps, customer data, private notes, review RFCs and scratch files that feed the ideas in `pickup.md` but must never be published. Today only `.gitignore` rules keep it out of Git (`.plans/.gitignore` and `pickup/.gitignore`, both written by `aapp init`). An ignore rule is no gate: `git add -f`, an edited or deleted `.gitignore`, or a tool that stages ignored files publishes the folder with the next `aapp push`.

Goal:
1. **A gate:** the pre-commit hook refuses a commit that stages any file under `pickup/` except `pickup/.gitignore` and `pickup/.gitkeep`, in the `.plans` worktree and in a single checkout (`.plans/pickup/`), on every branch.
2. **The pickup commands never stage the folder (#340):** `pickup draft`, `pickup delete` and `pickup commit` commit `pickup.md` (and the plan or ledgers they write), never a file under `pickup/`.
3. **The docs say what the folder is for:** private material that feeds ideas (and hooks) and stays local; what may be copied out of it, and that nothing publishes it.

`pickup.md`, the idea list, stays tracked and published: it holds the ideas, not the material behind them.

---

## 2. Technical Blueprint

### 2.1 The gate (`AAPP::Hooks::PreCommit::run`)
- Before the `SKIP_BLAST_RADIUS=1` switch (which skips the rest of the hook), in the pattern of the `.offline/` protection (P-75): for each staged path matching `^(?:\.plans/)?pickup/` (the `.plans/` prefix only outside the `.plans` worktree, as `$plans_pre`) other than `pickup/.gitignore` and `pickup/.gitkeep`, refuse with `hook_refuse`:
  - `'<path>' is private: files under .plans/pickup/ are never committed.`
  - `Keep it there untracked; copy into pickup.md only what may be published.`
  - `Unstage it with: git restore --staged -- '<path>'`
- A staged deletion passes: removing a file that was once committed by mistake must stay possible.
- The allow-list (`pickup/.gitignore`, `pickup/.gitkeep`) is a constant at the top of `AAPP::Hooks::PreCommit`.

### 2.2 The pickup commands (#340)
- `AAPP::Runner::Pickup::Draft` (plan): the idea's detail file is still copied to `pickup/P<n>-<slug>-rfc<ext>` and named in the plan's context, but it is not in the commit's paths: it stays local.
- `AAPP::Runner::Pickup::Delete`: the commit names `pickup.md` only; the idea's detail file is removed after that commit lands, so a refused commit loses nothing.
- `AAPP::Runner::Pickup::Commit`: reads and commits `pickup.md` only; with no change there it refuses `Nothing to commit: .plans/pickup.md has no changes.`

### 2.3 Documentation
- `docs/concepts/04-security-and-threat-model.md`: a short section *Private material stays local*: what `.plans/pickup/` holds, the gate, and that `--no-verify` and the deployment (Layer 0) are outside it.
- `docs/reference/02-cli-commands-and-verbs.md` (pickup): the folder's role beside `pickup.md`: detail files, `sort/` categories, scratch and RFCs, private material; never committed.
- `CHEATSHEET.md` pillars table: the Pickup row names `.plans/pickup/` as local and private.
- `templates/seeds/AGENTS.md`: the pickup line says files in `.plans/pickup/` stay local; their contents are never copied into a plan, a ledger, a commit message or any tracked file unless the person says so (as issue notes).
- `lib/docs/core/pre-commit.md`: the test lines.

### 🔄 Migration & Compatibility Strategy
- **Compatibility Mode**: `Clean Break` (Default)
- **Fallback Inventory**: `None (Clean Break)`

---

## 🔨 3. Implementation Steps & Execution Checklist
*Phased progression checklist. Mark tasks completed (`[x]`) as you progress so any interrupted or resumed session knows exactly where to pick up.*

### Phase 1: Tests first
- [x] Task 1.1: `t/core/pre-commit.t`: `test_pickup_file_refused` (a force-added `pickup/notes.md` in the `.plans` worktree, and `.plans/pickup/notes.md` in a single checkout, are refused, naming the path), `test_pickup_keep_files_pass` (`pickup/.gitignore` and `pickup/.gitkeep` commit), `test_pickup_deletion_passes` (a staged deletion of a committed `pickup/` file commits).
- [x] Task 1.2: `t/verb/pickup.t`: `test_draft_detail_file_stays_local` (with `pickup/.gitignore` in place, `draft … plan` commits, and the copied file is untracked), `test_delete_detail_file_after_commit` (the commit holds `pickup.md` alone; the file is gone after it; a refused commit keeps file and line), `test_commit_leaves_pickup_folder` (a changed tracked `pickup/` file is not in the `pickup(commit)` commit).

### Phase 2: Core Implementation
- [x] Task 2.1: §2.1 in `lib/AAPP/Hooks/PreCommit.pm`; contract lines in `lib/docs/core/pre-commit.md`.
- [x] Task 2.2: §2.2 in `lib/AAPP/Runner/Pickup/Draft.pm`, `lib/AAPP/Runner/Pickup/Delete.pm` and `lib/AAPP/Runner/Pickup/Commit.pm`; contract lines in `lib/docs/verbs/pickup.md`.

### Phase 3: Verification & Documentation
- [x] Task 3.1: §2.3 in `docs/concepts/04-security-and-threat-model.md`, `docs/reference/02-cli-commands-and-verbs.md`, `CHEATSHEET.md`, `templates/seeds/AGENTS.md`.
- [x] Task 3.2: `ARCHITECTURE.md`: the pre-commit checks name the pickup gate.
- [x] Task 3.3: Run `./aapp test strict quiet`; verify the `CHANGELOG.md` entry.
- [x] Task 3.4: Log every finding outside the Target Files as an issue (`aapp issue log`); none stays in chat only.

---

## 💥 4. Blast Radius & System Boundaries
*Defines exactly what files may be modified or created. Serves as a strict boundary wall for execution.*

### 📂 Target Files (Modifications & Additions)
> **Rule for Execution Agent:** You are strictly forbidden from modifying any files outside of this explicit list without prior human approval.
>
> **Authoring rule:** the **first** `backticked path` on a line is the target. Everything after it is prose — the pre-commit hook ignores it, so naming another file in a description does *not* grant access to it. To add a second file, give it its own line. (`NEW FILE` and similar markers are skipped, so the path after them is used.)
- [ ] `lib/AAPP/Hooks/PreCommit.pm` -> the pickup gate.
- [ ] `t/core/pre-commit.t` -> the gate's cases.
- [ ] `lib/docs/core/pre-commit.md` -> test lines.
- [ ] `lib/AAPP/Runner/Pickup/Draft.pm` -> the detail copy stays out of the commit.
- [ ] `lib/AAPP/Runner/Pickup/Delete.pm` -> commit `pickup.md`, then remove the file.
- [ ] `lib/AAPP/Runner/Pickup/Commit.pm` -> `pickup.md` only.
- [ ] `t/verb/pickup.t` -> the #340 cases.
- [ ] `lib/docs/verbs/pickup.md` -> effects, refusal, test lines.
- [ ] `docs/concepts/04-security-and-threat-model.md` -> private material stays local.
- [ ] `docs/reference/02-cli-commands-and-verbs.md` -> the folder's role.
- [ ] `CHEATSHEET.md` -> Pickup pillar row.
- [ ] `templates/seeds/AGENTS.md` -> pickup line: contents stay local.
- [ ] `ARCHITECTURE.md` -> pre-commit checks.

### 🛑 Out of Bounds (Do Not Touch)
- [ ] `lib/AAPP/Runner/Init.pm` -> the ignore rules stay as they are.

---

## ❓ 5. Open Questions (Optional / Gate)
*Use this section ONLY for genuine, unresolved decisions requiring human input. If the design is fully determined, write `*(None — design is fully specified)*`.*
*Do NOT populate with already-decided choices or answer questions yourself.*
* [x] **Question 1 (`SKIP_BLAST_RADIUS=1`):** that switch skips the whole hook today. The pickup gate runs before it, so the switch never publishes private files. Decided 2026-12-27.

---

## 📦 6. Change Log & Refinement History
* **2026-12-27:** Plan implementation completed and archived to done/.
* **2026-12-27:** Plan frozen and activated into ⚡ In Development via freeze-start.
*Tracks how the plan evolved across sessions.*
* **2026-12-27:** Drafted.
