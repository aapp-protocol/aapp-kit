# 🗺️ Plan P-122: Remove Bash Clean Break
* **Created:** 2026-10-19 | **Last Refined:** 2026-11-14
* **Target Issue / Milestone:** none
* **Plan ID:** P-122
* **Changelog:** Changed: the log key is `aapp.logFile`; the docs state the Perl 5.26+ runtime
* **Commit Mode:** microcommits
* **Changelog Mode:** plan
<!-- The plan's single CHANGELOG.md entry: `<Added|Changed|Fixed>: <one line>`. `aapp draft` pre-fills it
     from the title; reword it and pick the section while refining. `aapp commit` writes it into
     CHANGELOG.md on the plan's first code commit; `aapp freeze` refuses a missing or malformed field. -->
* **Status:** 🟣 Under Review
* **Base:** none
* **Group:** P-111
* **Commits:** none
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
A member of group `P-111` (*Perl Port Of The Kit*). P-160 removes the bash kit (the `aapp` entry in Perl, `lib/*.sh` deleted, `version` ported, the bash paths of `AAPP::Tests` gone). What remains of the clean break is here:
1. The log key `aapp.perlLogFile` becomes `aapp.logFile`: with bash gone, the Perl logging sink is the only one.
2. `README.md` and `MANUAL.md` state the runtime: `git` and `perl` 5.26+, core modules only. `ARCHITECTURE.md` and `.agents/CODEMAP.md` follow from the group plan's `## Architecture & Codemap` at `aapp done P-111`.

---

## 2. Technical Blueprint

### 2.1 Log key
- `lib/AAPP/Constants.pm` `LOG_KEY` is `aapp.logFile`; `lib/AAPP/Config.pm`'s allow-list takes `aapp.logFile` and drops `aapp.perlLogFile`. Unset by default; logging stays off until configured.
- Contracts and tests naming `aapp.perlLogFile` follow.

### 2.2 Runtime in the user docs
- `README.md` and `MANUAL.md`: requirements `git` and `perl` (`>= 5.26`, core modules only).

### 🔄 Migration & Compatibility Strategy
- **Compatibility Mode**: `Clean Break` (Default)
- **Fallback Inventory**: `None (Clean Break)`

---

## 🔨 3. Implementation Steps & Execution Checklist

### Phase 1: Log key
- [ ] Task 1.1: `aapp.perlLogFile` becomes `aapp.logFile` in `AAPP::Constants` and `AAPP::Config`; every file naming it follows (§4).

### Phase 2: Documentation
- [ ] Task 2.1: `README.md` and `MANUAL.md` state the runtime requirements.

### Phase 3: Verification
- [ ] Task 3.1: `./aapp test strict quiet` green; no `perlLogFile` left outside `CHANGELOG.md`.
- [ ] Task 3.2: Verify `CHANGELOG.md` updates.
- [ ] Task 3.3: Log every finding outside the Target Files as an issue (`aapp issue log`); none stays in chat only.

---

## 💥 4. Blast Radius & System Boundaries

### 📂 Target Files (Modifications & Additions)
> **Rule for Execution Agent:** You are strictly forbidden from modifying any files outside of this explicit list without prior human approval.
>
> **Authoring rule:** the **first** `backticked path` on a line is the target. Everything after it is prose — the pre-commit hook ignores it, so naming another file in a description does *not* grant access to it. To add a second file, give it its own line. (`NEW FILE` and similar markers are skipped, so the path after them is used.)
- [ ] `lib/AAPP/Constants.pm` -> `LOG_KEY` becomes `aapp.logFile`.
- [ ] `lib/AAPP/Config.pm` -> Allow-list: `aapp.logFile` in, `aapp.perlLogFile` out.
- [ ] `lib/AAPP/Logger.pm` -> Names `aapp.logFile`.
- [ ] `lib/AAPP/Tests.pm` -> Names `aapp.logFile`.
- [ ] `t/core/test_repo.t` -> Names `aapp.logFile`.
- [ ] `t/verb/review.t` -> Names `aapp.logFile`.
- [ ] `lib/docs/verbs/review.md` -> Names `aapp.logFile`.
- [ ] `docs/reference/03-configuration-matrix.md` -> Names `aapp.logFile`.
- [ ] `docs/reference/15-configuration-hierarchy.md` -> Names `aapp.logFile`.
- [ ] `.agents/PROJECT.MD` -> Names `aapp.logFile`.
- [ ] `README.md` -> Runtime requirements.
- [ ] `MANUAL.md` -> Runtime requirements.
- [x] `lib/cmd_matrix.sh` -> R162 (by P-121)
- [x] `lib/docs/verbs/review.md` -> R250 (by P-125)

### 🛑 Out of Bounds (Do Not Touch)
- [ ] `CHANGELOG.md` -> Past entries stay.

### Amendments
- R162 2026-11-12 · `lib/cmd_matrix.sh` · pause CLI: aapp pause [shared] [<reason>], aapp pause status, aapp pause resume; the resume and unpause verbs go (P-121) (by P-121, landed `c8963ae`)
- R250 2026-11-16 · `lib/docs/verbs/review.md` · F3: update Run line from t/test-run to aapp test (by P-125, landed `8e6e9dc1`)

---

## ❓ 5. Open Questions (Optional / Gate)
*(None — design is fully specified)*

---

## 📦 6. Change Log & Refinement History
* **2026-11-14:** The bash kit, the `aapp` entry and `version` move to P-160; `templates/state_matrix.md` to P-147; left: the log key and the runtime in the user docs.
* **2026-11-01:** Adds Task 2.2 and `templates/AGENTS.md` to Target Files to remove `state_matrix.md` and `aapp matrix` references upon clean break.
* **2026-10-31:** Deletes `templates/state_matrix.md` (`perl-port-rfc.md` §3).
* **2026-10-29:** Removes the test engine's bash paths (`@BASH_VERBS`, `verb_call`'s bash path, `ported_events`, bash `%LIBRARIES` lines, `$BASH_BASE_LIBRARY`, `P-135`); `lib/AAPP/Tests.pm` moves from Out of Bounds to Target Files. Ports `aapp version`, which no other plan ports (`lib/AAPP/Runner/Version.pm`).
* **2026-10-19:** Plan initialized from `pickup.md` and `.plans/pickup/perl-port-rfc.md`.
* **2026-10-19:** Refined technical blueprint and blast radius per `§5.1.4` to list all 30 real `lib/*.sh` files, `templates/aapp-lib.sh`, and action-plugin fallthrough in `aapp`.
* **2026-10-28:** Aligned CLI dispatcher with noun-first `lib/AAPP/Runner/` hierarchy.
* **2026-10-24:** Refined technical blueprint, D7 references, and checklist with config key migration to aapp.logFile and single-repo schema Epoch E8 final switch.


