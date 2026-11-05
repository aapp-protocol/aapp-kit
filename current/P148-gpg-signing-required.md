# 🗺️ Plan P-148: Gpg Signing Required
* **Created:** 2026-11-05 | **Last Refined:** 2026-11-05
* **Target Issue / Milestone:** Milestone: after the Perl port (P-111)
* **Plan ID:** P-148
* **Changelog:** Added: `aapp.requireGpgSigning` refuses commits that would not be signed and reports unsigned ones
* **Commit Mode:** microcommits
* **Changelog Mode:** plan
<!-- The plan's single CHANGELOG.md entry: `<Added|Changed|Fixed>: <one line>`. `aapp draft` pre-fills it
     from the title; reword it and pick the section while refining. `aapp commit` writes it into
     CHANGELOG.md on the plan's first code commit; `aapp freeze` refuses a missing or malformed field. -->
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
<!-- * **Blocked On:** #<num>        <- written by verbs: 'aapp issue hotfix' or 'aapp refine <id> blocked <num>' adds it; 'aapp issue close' removes it -->
<!-- * **Emergency Hotfixes:** #<num> <- append-only, written by 'aapp issue hotfix'; more than aapp.maxEmergencyHotfixes blocks the plan for good -->
<!-- * **Also Closes:** #<n>, #<m>  <- written by 'aapp refine <id> closes <num> [remove]': further issues this plan sorts; 'aapp done' closes them with the plan's commit -->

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

### Problem
- A git command run in a copy of the checkout can write the real repository's config: `.plans/.git` and each `.workspace/*` worktree link to the main `.git` through an absolute path.
- One `git config commit.gpgsign false` written that way turned signing off for every branch and every session. Nothing noticed: 44 commits across three branches were unsigned before anyone saw it, and an earlier run left the whole `plans` history unsigned.
- Git signs only when `commit.gpgsign` is true where the commit runs; a repo-local value beats the user's global one, so the developer's own `~/.gitconfig` cannot protect them.

### Goal
- A developer who requires signing says so once, outside the repository, in the user or system `main.conf` (P-132). A higher level always wins, so nothing written into `.git/config` can lift the requirement — the same reason P-131 keeps `aapp.governance*` there.
- With the requirement on, a commit that would not be signed is refused before it is made, an unsigned commit that slips through (`--no-gpg-sign`) is reported at once, and `aapp status` shows any unsigned local commit at session start.
- Not part of the P-111 group; delivered after the port, on the Perl hooks only.

---

## 2. Technical Blueprint

### 2.1 Setting
| Key | Values | Default | Where |
| :--- | :--- | :--- | :--- |
| `aapp.requireGpgSigning` | boolean | `false` | User or system `main.conf` (`[aapp] requireGpgSigning = true`, or a `[aapp "repo:<path>"]` block); also honoured from the repository level, where it can add the requirement but never remove one set above it |

- Added to `%UPPER_ALLOWLIST` in `AAPP::Config`; the default lives in `AAPP::Constants`.
- Read through `AAPP::Config::get_bool`, so precedence is P-132's (system > user > repository).

### 2.2 One module: `AAPP::Signing`
Every check below calls this module; no hook keeps its own copy (one implementation, reused).
- `required()` — the effective `aapp.requireGpgSigning`.
- `will_sign($dir)` — whether a commit made in `$dir` would be signed: git's effective `commit.gpgsign` (as `git config --show-scope --show-origin --get` resolves it, so `-c` values in `GIT_CONFIG_PARAMETERS` count) is true and a signing key resolves (`user.signingkey`, or the default key for `gpg.format`). Returns the answer plus the scope and file of the value that decided it.
- `is_signed($sha)` — the commit object carries a `gpgsig` (or `gpgsig-sha256`) header. Presence only: key trust and validity are the deployment's concern, not the kit's.
- `unsigned_local($dir)` — commits on local branches not reachable from any remote-tracking ref (`git rev-list --branches --not --remotes`) that are not signed, grouped by branch. One `git cat-file --batch` pass.

### 2.3 Gates
| Where | When `required()` | Result |
| :--- | :--- | :--- |
| `AAPP::Hooks::PreCommit` | `will_sign` is false | Refuse; name the key, its value, its scope and file (e.g. `commit.gpgsign=false in local /…/.git/config`) and the fix (`git config --local --unset commit.gpgsign`) |
| `AAPP::Hooks::PreCommit` | `HEAD` exists, is local-only and unsigned | Refuse until it is signed (`git commit --amend -S --no-edit`), so one slip cannot become a chain |
| `AAPP::Hooks::PostCommit` | the new `HEAD` is unsigned (`--no-gpg-sign` passes the pre-commit check) | Error on stderr naming the commit and the fix; the next commit is refused by the row above |
| `AAPP::Hooks::PostRewrite` | a rewritten commit is unsigned | Same error, listing each new SHA |
| `aapp status` (`AAPP::Runner::Status`) | `will_sign` false or `unsigned_local` non-empty | A warning line per branch with the count and the oldest unsigned commit |

- `--no-verify` skips the pre-commit hook but not post-commit, so the slip is still reported and the next normal commit refuses.
- With `required()` false nothing runs: no git calls, no output.

### 2.4 Telemetry
- `signing.veto` — pre-commit refusal: `reason` (`gpgsign_off`, `no_key`, `head_unsigned`), `scope`, `file`.
- `signing.unsigned` — post-commit or post-rewrite: `sha`, `hook`.

### 2.5 Test sandbox
- The kit sandbox writes `commit.gpgsign = false` into its own `$HOME/.gitconfig` and points `AAPP_USER_CONF_DIR`/`AAPP_SYS_CONF_DIR` inside the sandbox, so the developer's `requireGpgSigning = true` never reaches kit tests. Tests that need the requirement set it in the sandbox `main.conf`.
- Signing tests use a fake signer: `gpg.program` pointing at a sandbox script that writes a dummy signature, so no real key is needed.

### 🔄 Migration & Compatibility Strategy
- **Compatibility Mode**: `Clean Break` (Default)
- **Fallback Inventory**: `None (Clean Break)` — the setting is new and off by default.

---

## 🔨 3. Implementation Steps & Execution Checklist

### Phase 1: Setting & Module
- [ ] Task 1.1: Add `aapp.requireGpgSigning` to `%UPPER_ALLOWLIST` (`AAPP::Config`) and its default to `AAPP::Constants`.
- [ ] Task 1.2: Author `AAPP::Signing` (`required`, `will_sign`, `is_signed`, `unsigned_local`) and `t/core/signing.t` failure-first: repo-local `false` under a global `true`, `-c commit.gpgsign=false`, missing key, signed and unsigned objects, local-only scan.

### Phase 2: Gates
- [ ] Task 2.1: Pre-commit refusals (`gpgsign_off`, `no_key`, `head_unsigned`) with `signing.veto`.
- [ ] Task 2.2: Post-commit and post-rewrite reports with `signing.unsigned`.
- [ ] Task 2.3: `aapp status` warning lines from `will_sign` and `unsigned_local`.
- [ ] Task 2.4: Sandbox keeps the developer's `requireGpgSigning` out (§2.5); fake `gpg.program` helper for the signing tests.

### Phase 3: Verification & Documentation
- [ ] Task 3.1: Run automated test suites and verify edge cases.
- [ ] Task 3.2: Update user-facing documentation per `.agents/PROJECT.MD` (`MANUAL.md`, `README.md`, or `docs/`) if CLI verbs, configuration, or workflows were introduced or changed.
- [ ] Task 3.3: Update `ARCHITECTURE.md` and `.agents/CODEMAP.md` if new modules, commands, or interface contracts were introduced.
- [ ] Task 3.4: Verify `CHANGELOG.md` updates and run syntax/build checks.
- [ ] Task 3.5: Log every finding outside the Target Files as an issue (`aapp issue log`); none stays in chat only.

---

## 💥 4. Blast Radius & System Boundaries
*Defines exactly what files may be modified or created. Serves as a strict boundary wall for execution.*

### 📂 Target Files (Modifications & Additions)
> **Rule for Execution Agent:** You are strictly forbidden from modifying any files outside of this explicit list without prior human approval.
>
> **Authoring rule:** the **first** `backticked path` on a line is the target. Everything after it is prose — the pre-commit hook ignores it, so naming another file in a description does *not* grant access to it. To add a second file, give it its own line. (`NEW FILE` and similar markers are skipped, so the path after them is used.)
- [ ] `NEW FILE` -> `lib/AAPP/Signing.pm` -> Signing requirement, effective git setting, signed check, local unsigned scan.
- [ ] `NEW FILE` -> `t/core/signing.t` -> Signing module and gate tests.
- [ ] `NEW FILE` -> `lib/docs/core/signing.md` -> Contract for the signing checks.
- [ ] `lib/AAPP/Config.pm` -> `aapp.requireGpgSigning` on the upper-level allow-list.
- [ ] `lib/AAPP/Constants.pm` -> `aapp.requireGpgSigning` default.
- [ ] `lib/AAPP/Hooks/PreCommit.pm` -> Refusals when the commit would not be signed or HEAD is unsigned.
- [ ] `lib/AAPP/Hooks/PostCommit.pm` -> Report an unsigned new commit.
- [ ] `lib/AAPP/Hooks/PostRewrite.pm` -> Report unsigned rewritten commits.
- [ ] `lib/AAPP/Runner/Status.pm` -> Status warning lines.
- [ ] `lib/AAPP/Tests.pm` -> Sandbox keeps the developer's `main.conf` out; fake `gpg.program`.
- [ ] `lib/docs/core/config.md` -> The new key.
- [ ] `lib/docs/core/pre-commit.md` -> The new refusals.
- [ ] `MANUAL.md` -> How to require signing.
- [ ] `ARCHITECTURE.md` -> The signing checks.
- [ ] `.agents/CODEMAP.md` -> `AAPP::Signing`.

### 🛑 Out of Bounds (Do Not Touch)
- [ ] `.githooks/blast-radius-guard` -> The write guard is unrelated.
- [ ] `.plans/current/P111-perl-port-of-the-kit.md` -> This plan is not a group member.

---

## ❓ 5. Open Questions (Optional / Gate)
* [ ] **Question 1:** Should the sandbox also refuse to run when `git rev-parse --git-common-dir` resolves outside it (the copy-of-the-checkout trap that caused this), here or in its own plan?
* [ ] **Question 2:** Should the post-commit report also undo the slip (`git reset --soft HEAD~1`, keeping the changes staged), or only report and let the next pre-commit refuse?

---

## 📦 6. Change Log & Refinement History
* **2026-11-05:** Drafted: `aapp.requireGpgSigning` in `main.conf`, pre-commit refusal, post-commit and post-rewrite reports, status warning.
<!-- An implementation review adds `## 🔍 7. Implementation Review` (findings, `aapp review flag`) and
     `## 🧩 8. Review Fixes` (the implementer's answers, `aapp review fix`) here, written on first use.
     Neither is written by hand; `aapp review check <id>` lists what is still open (exit 1), so a
     `pre-done` gate can refuse a plan with open findings or unticked fixes. -->

