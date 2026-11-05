# 🗺️ Plan P-120: Perl Commit And Integration
* **Created:** 2026-10-19 | **Last Refined:** 2026-11-03
* **Target Issue / Milestone:** none
* **Plan ID:** P-120
* **Changelog:** Changed: Port commit, branch integration, note, and AI attribution verbs (`commit`, `note`, `ai`) to `lib/AAPP/Runner/` (`Commit.pm`, `Note.pm`, `Ai.pm`) with structured telemetry per spec
* **Commit Mode:** microcommits
* **Changelog Mode:** plan
<!-- The plan's single CHANGELOG.md entry: `<Added|Changed|Fixed>: <one line>`. `aapp draft` pre-fills it
     from the title; reword it and pick the section while refining. `aapp commit` writes it into
     CHANGELOG.md on the plan's first code commit; `aapp freeze` refuses a missing or malformed field. -->
* **Status:** ✅ Done
* **Base:** `e22627b` (feature/perl-port-of-the-kit)
* **Worktree:** .workspace/P120 (plan/P120-perl-commit-and-integration)
* **Group:** P-111
* **Commits:** `cde7c50` (feature/perl-port-of-the-kit)
<!-- AAPP-PROTOCOL:START v1.0.0 -->
<!-- DO NOT EDIT THIS BLOCK DIRECTLY - IT IS MANAGED BY AAPP INIT. PLACE CUSTOMIZATIONS OUTSIDE. -->
<!-- Status must be exactly ONE of: 🟣 Under Review | 📝 Refining | 🔷 Frozen | ⚡ In Development | 🟥 BLOCKED | ✅ Done
     The pre-commit hook and write-guard read this line. A 🔷 Frozen plan is an approved backlog
     specification. A ⚡ In Development plan enforces the locked blast radius during implementation.
     A plan whose Status says BLOCKED grants no commit rights at all. A ✅ Done plan is archived in
     .plans/done/ and records terminal completion in the archive ledger. -->
<!-- * **Blocked On:** #<num>        <- written by verbs: 'aapp issue hotfix' or 'aapp refine <id> blocked <num>' adds it; 'aapp issue close' removes it -->
<!-- * **Emergency Hotfixes:** #<num> <- append-only, written by 'aapp issue hotfix'; more than aapp.maxEmergencyHotfixes blocks the plan for good -->
<!-- * **Also Closes:** #<n>, #<m>  <- written by 'aapp refine <id> closes <num> [remove]': further issues this plan sorts; 'aapp done' closes them with the plan's commit -->

> ### ⚡ Critical Execution Invariants (Read Before Writing Code)
> 1. **Blast Radius Lock**: You are strictly confined to the files listed under `### 📂 Target Files`. If write-guard refuses an edit, **do NOT bypass it** with shell scripts or sed — ask the user to add the file to Target Files first.
> 2. **Changelog Requirement**: Every commit touching source code **must** update `CHANGELOG.md` (or `.plans/CHANGELOG.md`). Run syntax checks and automated tests *before* updating the changelog.
> 3. **Attribution Trailer**: Respect configured repo attribution (`git config aapp.aiAttribution`: `none | lax | strict | notes`). When operating in `lax` or `strict` mode, AI commits must carry standard emailless semantic trailers (`AI-Agent:`, `AI-Vendor:`, `AI-Model:`). Synthetic emails are forbidden.
> 4. **Plan-Bound Commits**: Commit implementation with `aapp commit "<msg>" [agent <Agent> vendor <Vendor> model <Model>] [note "<text>"]` (or set `AAPP_AGENT_*`) so the plan records its commits. Never stage or commit the plan file yourself — the helper commits it alone. `aapp done` archives only recorded work.
> 5. **Mid-Execution Bugs**:
>    - *Non-blocking* (a bug, gap or stale text, including outside your Target Files): do not fix it; log it as an issue (`aapp issue log`) and continue your plan.
>    - *Blocking and unrelated to this plan's change* (even in one of your own Target Files): run `aapp issue hotfix "<text>" file <path>…` (add `plan` when it clearly needs its own plan) and stop; it logs the issue, queues it and blocks this plan (in a single checkout it also stashes your uncommitted work in those files). The fix runs in the main checkout (`aapp issue fix next-blocker`).
>    - *Caused by this plan's change, or in code it must rewrite anyway*: that is plan work; fix it here.
> 6. **User Documentation Sync**: If your implementation introduces or alters user-facing behavior, CLI commands/options, configuration flags, or operational workflows, you **must** update documentation in accordance with the locations and conventions defined in `.agents/PROJECT.MD` (e.g. `MANUAL.md`, `README.md`, or `docs/`). End users and adopters must never be left guessing about new or changed system behavior. Documentation files and `.agents/PROJECT.MD` are always-allowed workspace invariants.
> 7. **Architecture & Codemap Sync**: If your implementation introduces new files, functions, CLI verbs, or alters architectural boundaries, you **must** update `ARCHITECTURE.md` and `.agents/CODEMAP.md` (or repo-root `CODEMAP.md`). Both files are always-allowed workspace invariants. A group member (`* **Group:**`) leaves both to its group plan's `## Architecture & Codemap` section, which the group's `done` applies.
> 8. **Fail-Closed Invariant**: Silent fallbacks (`|| true`, `|| pwd`, unchecked defaults, empty catch blocks) are strictly prohibited. Every operation must fail closed with a clear diagnostic unless a fallback is explicitly justified in code comments and registered under §2's Fallback Inventory.
<!-- AAPP-PROTOCOL:END -->

---

## 1. Context & Architectural Goal
Plan `P-120` is the sixteenth member of group `P-111` (*Perl Port Of The Kit*). It ports the plan-bound commit helper (`lib/cmd_commit.sh`, 567 lines), developer/AI Git notes manager (`lib/cmd_note.sh`, 386 lines), and AI attribution switchboard (`lib/cmd_ai.sh`, 374 lines) into the noun-first command hierarchy under `lib/AAPP/Runner/Commit.pm`, `lib/AAPP/Runner/Note.pm`, and `lib/AAPP/Runner/Ai.pm`.

**Disambiguation Contract:** `aapp commit` is the workspace code commit helper, binding staged application changes to the active plan and recording attribution trailers/notes. It is strictly distinguished from `aapp plan commit`, which commits modifications made to plan specification files alone under `plan(refine):`.

In bash, `aapp commit` and `aapp note stage` shell out to `shasum`/`sha256sum` and `awk` to stage pending notes, splice `CHANGELOG.md` under `## [Unreleased]`, and rewrite `* **Commits:**` in the active plan. In Perl, `Digest::SHA::sha256_hex` computes note buffer hashes in-process, and `AAPP::State` / `AAPP::Plan` update `CHANGELOG.md` and `* **Commits:**` directly.

**Strict Tests-vs-Code Boundary:** This plan touches **only** kit code (`lib/AAPP/Runner/*.pm`, `lib/cmd_commit.sh`, `lib/cmd_note.sh`, `lib/cmd_ai.sh`, `aapp`). `tests/`, `t/` and `lib/docs/verbs/*.md` are out of bounds and must pass unchanged.

**Strict Implementation References (`D7`):**
- **Logging Events Spec (§4.6 `commit`, `note`, `ai` verbs, §3 Layer 1 `commits.plans`, `commits.decorate`, `notes.attach`):** `.plans/pickup/perl-port-logging-events-spec.md`
- **Tabular Verification Matrix (Epoch E3 `commit`, `note`, `ai` verbs):** `.plans/pickup/perl-port-test-matrix-tabular-check.md`
- **Single Prepared Repository Schema (Epoch E3, `Pool C` & `Pool S`, Actions A026–A033):** `.plans/pickup/perl-port-single-repo-schema.md`
- **Port Findings:** `.plans/pickup/perl-port-findings.md`. Check it for rows this plan owns, before start and before done.
- **Execution Order:** Runs after P-146 (`AAPP::Rebase`) and P-119 (`aapp plan rebase`): the amendment landing is written against both from the start (§2.5).

---

## 2. Technical Blueprint

### 2.1 `AAPP::Runner::Commit` (`lib/AAPP/Runner/Commit.pm`) — `aapp commit` (`lib/cmd_commit.sh`, 567 lines)
Ports `cmd_commit` from `lib/cmd_commit.sh`:
- Authoritative syntax, flags, failure modes, and effects: `aapp help commit full` and `lib/docs/verbs/commit.md` (standard plan-bound commit, `amend`, `adopt`, trailers, staged notes, and changelog splicing), verified under the unchanged bash suite `tests/verbs/commit.sh`.
- Commits workspace implementation changes, validates active plan status (`⚡ In Development`), updates `* **Commits:**` header in the plan file, and splices the plan's declared changelog entry into `CHANGELOG.md`.

### 2.2 `AAPP::Runner::Note` (`lib/AAPP/Runner/Note.pm`) — `aapp note` (`lib/cmd_note.sh`, 386 lines)
Ports `cmd_note` from `lib/cmd_note.sh`:
- Authoritative syntax, flags, failure modes, and effects: `aapp help note full` and `lib/docs/verbs/note.md` (`status`, `stage`, `push`, `pull`, `sync`).
- Stages out-of-band developer notes and manages `refs/notes/commits` and `refs/notes/ai`.

### 2.3 `AAPP::Runner::Ai` (`lib/AAPP/Runner/AI.pm`) — `aapp ai` (`lib/cmd_ai.sh`, 374 lines)
Ports `cmd_ai` from `lib/cmd_ai.sh`:
- Authoritative syntax, flags, failure modes, and effects: `aapp help ai full` and `lib/docs/verbs/ai.md` (`status`, `none`, `lax`, `strict`, `notes`, `credits`).
- Configures repository attribution mode and verifies trailer/notes consistency.

### 2.4 Logging Telemetry (`AAPP::Logger::log_event`)
Per `.plans/pickup/perl-port-logging-events-spec.md` §4.6:
- `AAPP::Runner::Commit`: emits `post-commit` (`plan_id`, `sha`, `branch`, `amend => 0|1`, `adopt => 0|1`, `trailers => \@trailers`).
- `AAPP::Runner::Note`: emits `post-note` (`action`, `target_ref`, `bytes`).
- `AAPP::Runner::AI`: emits `post-ai` (`mode`, `notes_enabled => 0|1`).

### 2.5 Amendment Landing Rebase (`AAPP::Rebase`, P-146)
- **Requester's rebase:** after R<n> lands on the parent, `aapp commit … amendment <n>` rebases the requester's worktree with `AAPP::Rebase::rebase_onto($worktree, $parent, $plan_id)` (work set aside as a named stash pinned by `refs/aapp/stash/<id>`, put back by id), in place of `git rebase -q --autostash`. A rebase that stops is aborted by the module; R<n> stays landed, and the message names `aapp plan rebase <id>`, not `git rebase --continue`.
- **Refusals:** "`<path>` changed on `<parent>` … rebase onto `<parent>` first" ends with `aapp plan rebase <id>`, never `git rebase --autostash`.
- **Other members:** the "`<id>` must rebase" lines name `aapp plan rebase <id>`.
- No `git rebase` or `git stash` runs in `AAPP::Runner::Commit`.

### 🔄 Migration & Compatibility Strategy
- **Compatibility Mode**: `Clean Break` (Default)
- **Fallback Inventory**: `None (Clean Break)`

---

## 🔨 3. Implementation Steps & Execution Checklist

### Phase 1: Port Commit, Note & AI into `lib/AAPP/Runner/`
- [x] Task 1.1: Implement `lib/AAPP/Runner/Commit.pm` (`lib/cmd_commit.sh`) with `post-commit` telemetry.
- [x] Task 1.2: Implement `lib/AAPP/Runner/Note.pm` (`lib/cmd_note.sh`) with `post-note` telemetry.
- [x] Task 1.3: Implement `lib/AAPP/Runner/Ai.pm` (`lib/cmd_ai.sh`) with `post-ai` telemetry.
- [x] Task 1.4: Wire `commit`, `note`, and `ai` in `./aapp` to `AAPP::Runner::*`.
- [x] Task 1.5: The amendment landing rebases through `AAPP::Rebase`; its refusals and "must rebase" lines name `aapp plan rebase <id>`, and `lib/docs/verbs/commit.md` says so (§2.5).

### Phase 2: Verification & Documentation
- [x] Task 2.1: Run `prove -l` and syntax check `perl -c` across new `lib/AAPP/Runner/*.pm` modules.
- [x] Task 2.2: Verify `CHANGELOG.md` updates and telemetry emission.
- [x] Task 2.3: Log every finding outside the Target Files as an issue (`aapp issue log`).
- [x] Task 2.4: Take `commit`, `note` and `ai` off `@BASH_VERBS` in `lib/AAPP/Tests.pm` (`P-135`) via P-112 amendment (`aapp refine P-112 request … file lib/AAPP/Tests.pm`); the event checks waiting for them in `ported_events` must then pass.

---

## 💥 4. Blast Radius & System Boundaries

### 📂 Target Files (Modifications & Additions)
> **Rule for Execution Agent:** You are strictly forbidden from modifying any files outside of this explicit list without prior human approval.
>
> **Authoring rule:** the **first** `backticked path` on a line is the target. Everything after it is prose — the pre-commit hook ignores it, so naming another file in a description does *not* grant access to it. To add a second file, give it its own line. (`NEW FILE` and similar markers are skipped, so the path after them is used.)
- [ ] `NEW FILE` -> `lib/AAPP/Runner/Commit.pm` -> `aapp commit` (`amend`, `adopt`, changelog splice, trailers, staged notes).
- [ ] `NEW FILE` -> `lib/AAPP/Runner/Note.pm` -> `aapp note` (`status`, `stage`, `push`, `pull`) developer and AI Git notes management.
- [ ] `NEW FILE` -> `lib/AAPP/Runner/Ai.pm` -> `aapp ai` (`status`, `none`, `lax`, `strict`, `notes`, `credits`) attribution switchboard.
- [ ] `aapp` -> Dispatch `commit`, `note`, and `ai` directly to `AAPP::Runner::*`.
- [ ] `lib/cmd_commit.sh` -> Transitional shim delegating to `AAPP::Runner::Commit` until `P-122`.
- [ ] `lib/cmd_note.sh` -> Transitional shim delegating to `AAPP::Runner::Note` until `P-122`.
- [ ] `lib/cmd_ai.sh` -> Transitional shim delegating to `AAPP::Runner::AI` until `P-122`.
- [ ] `lib/docs/verbs/commit.md` -> The amendment landing's rebase and messages only (§2.5); its test lines stay.
- [x] `lib/AAPP/Runner/Ai.pm` -> R124 (by P-120)
- [x] `lib/AAPP/Tests.pm` -> R125 (by P-120)

### 🛑 Out of Bounds (Do Not Touch)
- [ ] `lib/docs/core/` -> Core contracts stay as they are.
- [ ] `lib/docs/verbs/note.md` -> The note contract stays as it is.
- [ ] `lib/docs/verbs/ai.md` -> The ai contract stays as it is

### Amendments
- R124 2026-11-05 · `lib/AAPP/Runner/Ai.pm` · the ai runner under the name the dispatcher derives (ai -> Ai), in place of AI.pm (by P-120, landed `cde7c50`)
- R125 2026-11-05 · `lib/AAPP/Tests.pm` · take commit, note and ai off @BASH_VERBS (Task 2.4) (by P-120, landed `cde7c50`)

---

## ❓ 5. Open Questions (Optional / Gate)
*(None — design is fully specified)*

---

## 📦 6. Change Log & Refinement History
* **2026-11-05:** Plan implementation completed and archived to done/.
* **2026-11-05:** Deviation: the ai runner is `lib/AAPP/Runner/Ai.pm` (R124), the name `aapp` derives from `ai`; `aapp` needs no edit, as it runs a verb in Perl once its runner exists.
* **2026-11-05:** Plan frozen and activated into ⚡ In Development via freeze-start.
* **2026-11-03:** `lib/AAPP/Tests.pm` leaves Out of Bounds (the guard vetoes an out-of-bounds file before an approved request); it is in neither list, and its change goes through a P-112 amendment.
* **2026-11-03:** `lib/AAPP/Tests.pm` moves from Target Files to Out of Bounds; its change goes through a P-112 amendment.
* **2026-11-03:** Runs after P-146 and P-119: the amendment landing rebases through `AAPP::Rebase` and names `aapp plan rebase` (§2.5); `lib/docs/verbs/commit.md` added to Target Files for those lines.
* **2026-10-29:** Takes `commit`, `note` and `ai` off `@BASH_VERBS` (`P-135`); `lib/AAPP/Tests.pm` moves from Out of Bounds to Target Files for that line.
* **2026-10-28:** Aligned module layout with `lib/AAPP/Runner/` (`Commit.pm`, `Note.pm`, `AI.pm`) and documented explicit disambiguation from `aapp plan commit`.
* **2026-10-24:** Refined technical blueprint, implementation references (D7), and execution checklist with exact structured logging telemetry per logging events spec (§4.6) and test matrix (§3.6).
* **2026-10-19:** Plan initialized from `pickup.md` and `.plans/pickup/perl-port-rfc.md`.
* **2026-10-19:** Refined technical blueprint and blast radius per `§5.1.4` to match `lib/cmd_commit.sh`, `lib/cmd_note.sh`, and `lib/cmd_ai.sh` contracts.
