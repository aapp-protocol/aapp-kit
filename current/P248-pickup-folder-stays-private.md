# 🗺️ Plan P-248: Pickup Folder Stays Private
* **Created:** 2026-12-27
* **Last Refined:** 2026-12-27
* **Target Issue:** none
* **Plan ID:** P-248
* **Changelog:** Added: the pre-commit hook refuses any file staged under .plans/pickup/ but its .gitignore and .gitkeep; pickup draft, delete and commit commit pickup.md only
* **Commit Mode:** microcommits
* **Changelog Mode:** plan
* **Status:** ⚡ In Development
* **Also Closes:** #340
* **Base:** `fb3e60d3` (develop)
* **Worktree:** .workspace/P248 (plan/P248-pickup-folder-stays-private)
* **Commits:** `6c2f6699`, `056ed33b`, `5178d255`
<!-- AAPP-PROTOCOL:START v0.9.0 -->
<!-- AAPP-INVARIANTS v0.9.0 -->
> ### ⚡ Critical Execution Invariants (Read Before Writing Code)
> 1. **Blast Radius Lock**: You are strictly confined to the files listed under `### 📂 Target Files`. If write-guard refuses an edit, **do NOT bypass it** with shell scripts or sed — ask the user to add the file to Target Files first.
> 2. **Changelog Requirement**: Every commit touching source code **must** update `CHANGELOG.md` (or `.plans/CHANGELOG.md`). Run syntax checks and automated tests *before* updating the changelog.
> 3. **Attribution Trailer**: Respect configured repo attribution (`git config aapp.aiAttribution`: `none | lax | strict | notes`). When operating in `lax` or `strict` mode, AI commits must carry standard emailless semantic trailers (`AI-Agent:`, `AI-Vendor:`, `AI-Model:`). Synthetic emails are forbidden.
> 4. **Plan-Bound Commits**: Commit implementation with `aapp commit [ note "<text>" ] [ agent <Agent> vendor <Vendor> model <Model> ] "<msg>"` (or set `AAPP_AGENT_*`) so the plan records its commits. Never stage or commit the plan file yourself — the helper commits it alone. `aapp done` archives only recorded work.
> 5. **Mid-Execution Bugs**:
>    - *Non-blocking* (a bug, gap or stale text, including outside your Target Files): do not fix it; log it as an issue (`aapp issue log <sev> <type> file <path> [ file <path> ]... "<symptom>"`) and continue your plan.
>    - *Blocking and unrelated to this plan's change* (even in one of your own Target Files): run `aapp issue hotfix file <path> [ file <path> ]... "<symptom>"` (`plan` after `hotfix` when it clearly needs its own plan) and stop; it logs the issue, queues it and blocks this plan (in a single checkout it also stashes your uncommitted work in those files). The fix runs in the main checkout (`aapp issue fix next-blocker`).
>    - *Caused by this plan's change, or in code it must rewrite anyway*: that is plan work; fix it here.
> 6. **User Documentation Sync**: If your implementation introduces or alters user-facing behavior, CLI commands/options, configuration flags, or operational workflows, you **must** update documentation in accordance with the locations and conventions defined in `.agents/PROJECT.MD` (e.g. `MANUAL.md`, `README.md`, or `docs/`). End users and adopters must never be left guessing about new or changed system behavior. Documentation files and `.agents/PROJECT.MD` are always-allowed workspace invariants.
> 7. **Architecture & Codemap Sync**: If your implementation introduces new files, functions, CLI verbs, or alters architectural boundaries, you **must** update `ARCHITECTURE.md` and `.agents/CODEMAP.md` (or repo-root `CODEMAP.md`). Both files are always-allowed workspace invariants. A group member (`* **Group:**`) leaves both to its group plan's `## Architecture & Codemap` section, which the group's `done` applies.
> 8. **Fail-Closed Invariant**: Silent fallbacks (`|| true`, `|| pwd`, unchecked defaults, empty catch blocks) are strictly prohibited. Every operation must fail closed with a clear diagnostic unless a fallback is explicitly justified in code comments and registered under §2's Fallback Inventory.
> 9. **Execution Scratchpad (Optional Helper)**: Use `.plans/pickup/scratch/<plan-id>.md` as a shared working board when a task benefits from it—jotting notes, edge cases, or breaking a large §3 task into micro-tasks to resume across sessions or delegate to subagents (tick the §3 task only once its micro-tasks are verified). Check it when resuming if non-empty, and update its `Handoff State` before yielding. Out-of-scope findings still follow Invariant 5 at once, and anything that must last goes into the plan or a commit before done/abort removes the file; never cite the scratch file in a plan, a commit or the changelog.
> 10. **Project Rules**: Apply every rule in `.agents/PROJECT.MD` while implementing: its conventions, checks and documentation targets bind this plan as much as the invariants above.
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
- [ ] Task 1.1: `t/core/pre-commit.t`: `test_pickup_file_refused` (a force-added `pickup/notes.md` in the `.plans` worktree, and `.plans/pickup/notes.md` in a single checkout, are refused, naming the path), `test_pickup_keep_files_pass` (`pickup/.gitignore` and `pickup/.gitkeep` commit), `test_pickup_deletion_passes` (a staged deletion of a committed `pickup/` file commits).
- [ ] Task 1.2: `t/verb/pickup.t`: `test_draft_detail_file_stays_local` (with `pickup/.gitignore` in place, `draft … plan` commits, and the copied file is untracked), `test_delete_detail_file_after_commit` (the commit holds `pickup.md` alone; the file is gone after it; a refused commit keeps file and line), `test_commit_leaves_pickup_folder` (a changed tracked `pickup/` file is not in the `pickup(commit)` commit).

### Phase 2: Core Implementation
- [ ] Task 2.1: §2.1 in `lib/AAPP/Hooks/PreCommit.pm`; contract lines in `lib/docs/core/pre-commit.md`.
- [ ] Task 2.2: §2.2 in `lib/AAPP/Runner/Pickup/Draft.pm`, `lib/AAPP/Runner/Pickup/Delete.pm` and `lib/AAPP/Runner/Pickup/Commit.pm`; contract lines in `lib/docs/verbs/pickup.md`.

### Phase 3: Verification & Documentation
- [ ] Task 3.1: §2.3 in `docs/concepts/04-security-and-threat-model.md`, `docs/reference/02-cli-commands-and-verbs.md`, `CHEATSHEET.md`, `templates/seeds/AGENTS.md`.
- [ ] Task 3.2: `ARCHITECTURE.md`: the pre-commit checks name the pickup gate.
- [ ] Task 3.3: Run `./aapp test strict quiet`; verify the `CHANGELOG.md` entry.
- [ ] Task 3.4: Log every finding outside the Target Files as an issue (`aapp issue log`); none stays in chat only.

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
* **2026-12-27:** Plan frozen and activated into ⚡ In Development via freeze-start.
*Tracks how the plan evolved across sessions.*
* **2026-12-27:** Drafted.
