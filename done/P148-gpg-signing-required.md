# 🗺️ Plan P-148: Gpg Signing Required
* **Created:** 2026-11-05
* **Last Refined:** 2026-12-27
* **Target Issue:** none
* **Milestone:** none
* **Plan ID:** P-148
* **Changelog:** Added: `aapp.requireGpgSigning` refuses commits that would not be signed and reports unsigned ones
* **Commit Mode:** microcommits
* **Changelog Mode:** plan
* **Status:** ✅ Done
* **Base:** `a9641267` (develop)
* **Worktree:** .workspace/P148 (plan/P148-gpg-signing-required)
* **Commits:** `122faee9`
<!-- AAPP-PROTOCOL:START v0.9.0 -->
<!-- AAPP-PROTOCOL:END -->

---

## 1. Context & Architectural Goal

### Problem
- Git signs a commit only when `commit.gpgsign` is true where the commit runs. A repository-local `false` beats the user's global `true`, and git then commits unsigned without a word.
- Any process that writes the repository's config (a script, a tool, a git command run in a linked worktree or a copy of the checkout) can set that `false`, and it holds for every branch and worktree of the clone. The developer's own `~/.gitconfig` cannot prevent it.

### Goal
- A developer who requires signing says so once, outside the repository, in the user or system `main.conf` (P-132). A higher level always wins, so nothing written into `.git/config` lifts the requirement, as P-131 keeps `aapp.governance*` there.
- With the requirement on: a commit that would not be signed is refused before it is made; an unsigned commit that gets through (`--no-verify`, `--no-gpg-sign`) is reported at once; `aapp status` lists unsigned local commits at session start.
- Scope: accidents. A determined actor who can edit hooks or `main.conf` is the deployment's concern, not the kit's. The kit reports; it never rewrites a commit.

---

## 2. Technical Blueprint

### 2.1 Setting
| Key | Values | Default | Where |
| :--- | :--- | :--- | :--- |
| `aapp.requireGpgSigning` | boolean | `false` | User or system `main.conf` (`[aapp] requireGpgSigning = true`, or a `[aapp "repo:<path>"]` block); also read from the repository level, where it can add the requirement but never remove one set above it |

- Added to `%UPPER_ALLOWLIST` in `AAPP::Config`; the default `DEFAULT_REQUIRE_GPG_SIGNING` lives in `AAPP::Constants`.
- Read through `AAPP::Config::get_bool`, so precedence is P-132's (system > user > repository). A value that is not a boolean refuses the check naming the setting, as other invalid settings refuse; it never counts as off.

### 2.2 One module: `AAPP::Signing`
Every check below calls this module; no hook keeps its own copy.
- `required()`: the effective `aapp.requireGpgSigning`.
- `will_sign($dir)`: whether a commit made in `$dir` would be signed: git's effective `commit.gpgsign` (as `git config --show-scope --show-origin --get` resolves it, so `-c` values in `GIT_CONFIG_PARAMETERS` count) is true. Returns the answer with the value, scope and file that decided it. The key is git's concern: with `commit.gpgsign` true, git aborts the commit loudly when no key works (gpg, x509, ssh), so the kit runs no key lookup.
- `is_signed($sha)`: the commit object carries a `gpgsig` (or `gpgsig-sha256`) header. Presence only: key trust and validity are the deployment's concern.
- `unsigned_local($dir)`: unsigned commits on each local branch not reachable from any remote-tracking ref, grouped by branch; the `offline` branch (the `.offline` worktree's orphan branch, never pushed, committed unsigned by `AAPP::Issue::offline_commit` on purpose) is left out; one `git cat-file --batch` pass (`AAPP::Git::History::show_many`).
- All git calls go through the `AAPP::Git` family, which gains two subs: `AAPP::Git::Config::config_origin($key, \%opt)` (`git config --show-scope --show-origin --get`: value, scope, file) and `AAPP::Git::History::local_only($branch, \%opt)` (`git rev-list <branch> --not --remotes`: the branch's commits no remote-tracking ref holds).

### 2.3 Checks
| Where | When `required()` | Result |
| :--- | :--- | :--- |
| `AAPP::Hooks::PreCommit` | `will_sign` is false | Refuse; name the key, its value, scope and file (e.g. `commit.gpgsign=false in local /…/.git/config`) and the fix (`git config --local --unset commit.gpgsign`). Runs beside the `.plans/pickup/` check, before the `SKIP_BLAST_RADIUS` block, so skipping the blast radius never lets an unsigned commit through |
| `AAPP::Hooks::PostCommit` | the new `HEAD` is unsigned | One error on stderr naming the commit and the fix (`git commit --amend -S --no-edit`); the commit stays as made. Runs first in `run`, before the return taken when no note is pending |
| `aapp status` (`AAPP::Runner::Status`) | `will_sign` false or `unsigned_local` not empty | One warning line for the setting, and one per branch with the count and the oldest unsigned commit: notices of section `issues`, place `after` (the full briefing, above Plans; step lines under `json`). The `short` and `plans` views are unchanged |

- The pre-commit hook cannot see `git commit -S`: with `commit.gpgsign` false such a commit is refused too; the message names the setting to fix.
- `--no-verify` skips the pre-commit hook but not post-commit, so the slip is reported, and `aapp status` lists it until it is signed or pushed.
- With `required()` false nothing runs: no git calls, no output.

### 2.4 Telemetry
- `signing.veto`: the pre-commit refusal: `reason` (`gpgsign_off`, `invalid_setting`), `scope`, `file`.
- `signing.unsigned`: the post-commit report: `sha`.

### 2.5 Test sandbox
- The sandbox already replaces `HOME` and `XDG_CONFIG_HOME` (so the user `main.conf` stays out) and writes `commit.gpgsign = false` into its own global git config.
- It also sets `AAPP_SYS_CONF_DIR` inside the sandbox, so a system `main.conf` (`/etc/aapp`) with `requireGpgSigning = true` never reaches kit tests. Tests that need the requirement write it into the sandbox `main.conf`.
- Signing tests use a fake signer: `gpg.program` pointing at a sandbox script that writes a dummy signature; no real key is needed.

### 🔄 Migration & Compatibility Strategy
- **Compatibility Mode**: `Clean Break` (Default)
- **Fallback Inventory**: `None (Clean Break)`: the setting is new and off by default.

---

## 🔨 3. Implementation Steps & Execution Checklist

### Phase 1: Tests first
- [x] Task 1.1: `t/core/signing.t` (contract `lib/docs/core/signing.md`): `test_required_from_upper_level` (user `main.conf` true; a repository `false` cannot lift it), `test_will_sign_local_false_under_global_true` (names value, scope `local`, file), `test_will_sign_config_parameter` (`-c commit.gpgsign=false`), `test_required_invalid_value_refuses` (a non-boolean value refuses naming the setting), `test_is_signed` (fake signer vs plain commit), `test_unsigned_local` (local-only unsigned commits by branch; pushed ones and the `offline` branch left out), `test_post_commit_reports_unsigned` (`--no-gpg-sign` with no note pending: one error naming the commit and the fix, `signing.unsigned`, the commit kept).
- [x] Task 1.2: `t/core/pre-commit.t`: `test_signing_required_refuses_unsigned_setting` (refused naming key, value, scope, file and fix; `signing.veto`) and `test_signing_not_required_runs_nothing` (unsigned commit passes, no output), `test_signing_refused_under_skip_blast_radius` (`SKIP_BLAST_RADIUS=1` still refuses).
- [x] Task 1.3: `t/verb/status.t`: `test_status_warns_unsigned_local` (one line for the setting, one per branch with count and oldest commit, above Plans; none in `short` or `plans`; none when not required).
- [x] Task 1.4: `t/core/git/config.t`: `test_config_origin` (value, scope and file; a `-c` value has scope `command`); `t/core/git/history.t`: `test_local_only` (a branch's commits no remote-tracking ref holds; empty once pushed).

### Phase 2: Core Implementation
- [x] Task 2.1: Setting: `%UPPER_ALLOWLIST` in `lib/AAPP/Config.pm`, `DEFAULT_REQUIRE_GPG_SIGNING` in `lib/AAPP/Constants.pm`.
- [x] Task 2.2: `config_origin` in `lib/AAPP/Git/Config.pm` and `local_only` in `lib/AAPP/Git/History.pm`; then `lib/AAPP/Signing.pm` (§2.2).
- [x] Task 2.3: Pre-commit refusal and post-commit report (§2.3, §2.4).
- [x] Task 2.4: `aapp status` warning lines.
- [x] Task 2.5: Sandbox: `AAPP_SYS_CONF_DIR` inside it; fake `gpg.program` helper in `lib/AAPP/Tests.pm`.

### Phase 3: Verification & Documentation
- [x] Task 3.1: Contracts: `lib/docs/core/signing.md`, `lib/docs/core/pre-commit.md`, `lib/docs/verbs/status.md`, `lib/docs/core/config.md`, `lib/docs/core/git.md`.
- [x] Task 3.2: `docs/reference/03-configuration-matrix.md`: the key, where it may be set, what it refuses and reports.
- [x] Task 3.3: `ARCHITECTURE.md` and `.agents/CODEMAP.md`: `AAPP::Signing` and the checks.
- [x] Task 3.4: Run `./aapp test strict quiet`; verify the `CHANGELOG.md` entry.
- [x] Task 3.5: Log every finding outside the Target Files as an issue (`aapp issue log`); none stays in chat only.

---

## 💥 4. Blast Radius & System Boundaries
*Defines exactly what files may be modified or created. Serves as a strict boundary wall for execution.*

### 📂 Target Files (Modifications & Additions)
> **Rule for Execution Agent:** You are strictly forbidden from modifying any files outside of this explicit list without prior human approval.
>
> **Authoring rule:** the **first** `backticked path` on a line is the target. Everything after it is prose — the pre-commit hook ignores it, so naming another file in a description does *not* grant access to it. To add a second file, give it its own line. (`NEW FILE` and similar markers are skipped, so the path after them is used.)
- [ ] `NEW FILE` -> `lib/AAPP/Signing.pm` -> Signing requirement, effective git setting, signed check, local unsigned scan.
- [ ] `NEW FILE` -> `t/core/signing.t` -> Module and post-commit tests.
- [ ] `NEW FILE` -> `lib/docs/core/signing.md` -> Contract for the signing checks.
- [ ] `lib/AAPP/Config.pm` -> `aapp.requireGpgSigning` on the upper-level allow-list.
- [ ] `lib/AAPP/Git/Config.pm` -> `config_origin`.
- [ ] `lib/AAPP/Git/History.pm` -> `local_only`.
- [ ] `t/core/git/config.t` -> `config_origin` case.
- [ ] `t/core/git/history.t` -> `local_only` case.
- [ ] `lib/docs/core/git.md` -> The two subs and their test lines.
- [ ] `lib/AAPP/Constants.pm` -> `DEFAULT_REQUIRE_GPG_SIGNING`.
- [ ] `lib/AAPP/Hooks/PreCommit.pm` -> Refusal when the commit would not be signed.
- [ ] `lib/AAPP/Hooks/PostCommit.pm` -> Report an unsigned new commit.
- [ ] `lib/AAPP/Runner/Status.pm` -> Status warning lines.
- [ ] `lib/AAPP/Tests.pm` -> Sandbox system conf dir; fake `gpg.program`.
- [ ] `t/core/pre-commit.t` -> Refusal cases.
- [ ] `t/verb/status.t` -> Status warning case.
- [ ] `lib/docs/core/pre-commit.md` -> The refusal.
- [ ] `lib/docs/verbs/status.md` -> The warning lines.
- [ ] `lib/docs/core/config.md` -> The new key.
- [ ] `docs/reference/03-configuration-matrix.md` -> How to require signing.
- [ ] `ARCHITECTURE.md` -> The signing checks.
- [ ] `.agents/CODEMAP.md` -> `AAPP::Signing`.
- [x] `t/actions/E0.pm` -> R1 (by P-148)

### 🛑 Out of Bounds (Do Not Touch)
- [ ] `lib/AAPP/Hooks/PostRewrite.pm` -> Rewrites are reported by `aapp status`, not by the hook.
- [ ] `.githooks/blast-radius-guard` -> The write guard is unrelated.

### Amendments
- **R1** 2026-12-27 · P-148 · `t/actions/E0.pm` · status scenario A220: signing required, unsigned local commits, for test_status_warns_unsigned_local — closed · landed `122faee9`

---

## ❓ 5. Open Questions (Optional / Gate)
* [x] **Question 1 (sandbox refusing a git dir outside it):** not in this plan; it guards a different trap and gets its own plan. Decided 2026-12-27.
* [x] **Question 2 (post-commit undo):** report only; the kit never resets or rewrites a commit. `aapp status` lists the slip until it is signed or pushed. Decided 2026-12-27.
* [x] **Question 3 (HEAD-unsigned refusal and post-rewrite report):** left out: the pre-commit setting check, the post-commit report and the status line cover the accident; refusing every later commit adds friction for no further catch. Decided 2026-12-27.

---

## 📦 6. Change Log & Refinement History
* **2026-12-27:** Plan implementation completed and archived to done/.
* **2026-12-27:** Plan frozen and activated into ⚡ In Development via freeze-start.
*Tracks how the plan evolved across sessions.*
* **2026-12-27:** Design review taken in: `AAPP::Git` gains `config_origin` and `local_only`; no key lookup; `offline` branch left out; hook placements and status section named; an invalid value refuses.
* **2026-12-27:** Refined: scope to accidents; no HEAD-unsigned refusal, no post-rewrite report; report only; sandbox system conf; tests named.
* **2026-11-05:** Drafted: `aapp.requireGpgSigning` in `main.conf`, pre-commit refusal, post-commit and post-rewrite reports, status warning.
<!-- An implementation review adds `## 🔍 7. Implementation Review` (findings, `aapp review flag`) and
     `## 🧩 8. Review Fixes` (the implementer's answers, `aapp review fix`) here, written on first use.
     Neither is written by hand; `aapp review check <id>` lists what is still open (exit 1), so a
     `pre-done` gate can refuse a plan with open findings or unticked fixes. -->

