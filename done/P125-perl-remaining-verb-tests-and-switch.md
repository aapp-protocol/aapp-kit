# 🗺️ Plan P-125: Perl Remaining Verb Tests And Switch
* **Created:** 2026-10-19 | **Last Refined:** 2026-11-15
* **Target Issue / Milestone:** none
* **Plan ID:** P-125
* **Changelog:** Changed: the remaining tests move from bash to Perl, checking the kit's logic in-process; `aapp test` runs the Perl test engine; bash test suites and `tests/` removed
* **Commit Mode:** microcommits
* **Changelog Mode:** plan
* **Status:** ✅ Done
* **Base:** `ab714143` (feature/perl-port-of-the-kit)
* **Worktree:** .workspace/P125 (plan/P125-perl-remaining-verb-tests-and-switch)
* **Group:** P-111
* **Commits:** `8e6e9dc1`
<!-- AAPP-PROTOCOL:START v0.9.0 -->
<!-- DO NOT EDIT THIS BLOCK DIRECTLY - IT IS MANAGED BY AAPP INIT. PLACE CUSTOMIZATIONS OUTSIDE. -->
<!-- Status must be exactly ONE of: 🟣 Under Review | 📝 Refining | 🔷 Frozen | ⚡ In Development | 🟥 BLOCKED | ✅ Done
     The pre13-commit hook and write-guard read this line. A 🔷 Frozen plan is an approved backlog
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
- **Scope:** every test still in bash, written straight into the reshaped form; then `aapp test` runs the Perl engine and the bash suites leave the kit. After this plan no kit test is bash.
- **Bash left (`tests/verbs/`):** `issue` and its eleven part suites, `offline`, `commit`, `note`, `ai`, `companion`, `test`, and the contract checker `tests/verb_contracts_test.sh`. Plus the ten plan words P-134 left (DEV-3): `commit`, `rename`, `block`, `unblock`, `closes`, `join`, `leave`, `amend`, `queue`, `rebase`, written from their `lib/docs/verbs/plan.md` lines. The checks that sourced a bash library (`issue.queue.sh` health, `issue.branch.sh` `issue_branch_of`, `offline.sh` `lib`) call Perl since P-160 (DEV-4) and are ported like the rest.
- **Why reshaped:** the kit's work is reading, changing and computing files; P-160 puts every git call behind `AAPP::Git`. Tests check what the kit does, not git: a full Perl run costs 225.9 s wall, 400.8 s CPU, 30.6k processes (P-160 §6, processes of the run's own tree); the aim is a couple of thousand processes. Most of the CPU left is module loading: about 170 ms per commit made with hooks on, about 700 such commits per run.
- **Order:** after P-160 (`AAPP::Git`, logic taking text and paths, git contract in `t/core/git/*.t`). The already-ported Perl tests are reshaped after P-111 (P-159).
- **Reference:** each test's idea is its contract line (`lib/docs/verbs/*.md`, `lib/docs/core/*.md`); `.plans/pickup/test-condensing/git-vs-text.md` classes every line (text, git state, commit, git, plugin). Port findings: `.plans/pickup/perl-port-findings.md` (rows this plan owns, before start and before done).

---

## 2. Technical Blueprint

### 2.1 Three kinds of test
1. **Kit logic (most tests):** in-process, no repository, no git. Fixture text (plans, ledgers, issue rows, pickup, config values) goes in; the module function is called; the returned value, the written text, the output lines and the logged event are checked. Refusals, renders, ledger rows, parsers, guard and hook decisions (staged paths and plan text in), attribution rules (message in). No commit where a text change answers: a test that needs a decision calls it with the plan text and the staged paths (as `t/core/pre-commit.t::test_decides_from_text`).
2. **Git contract:** none added here; `AAPP::Git` is tested once in `t/core/git/*.t` (P-160). A test needing a git answer takes it as input.
3. **End-to-end flows (few):** the full cycle with real `.githooks` wired, one chain per lane, proving the pieces join: the issue lane (log, queue, fix, close), offline (queue, flush), a code commit with an amendment (P-130's checks), plan words that move branches (`rebase`, `join` of a started member), any contract line verifying what a hook enforces during a *kit verb's own* commit (`design lock`, `post-commit` notes, `post-rewrite` after amend), and one commit per worktree kind (main checkout, plan worktree, `.plans`) where git fires the real `.githooks`, proving the wrappers find their hooks. Each flow runs once; its steps' checks read its recorded facts.

### 2.1a Hooks in tests (a measured spike)
- `hookless($dir)` in `AAPP::Tests` sets `core.hooksPath` to `File::Spec->devnull()` in a non-flow repository's config (covering linked `.plans`, `.agents`, and plan worktrees without needing `--no-verify` on setup or kit commits). Opt-in per P-125 test file; existing Perl suites keep wired hooks until P-159 (Q4).
- `commit_with_hooks($self, \%opt)` in `AAPP::Tests`, used in hookless repositories where a test's commit must pass the hooks: stages paths, runs `PreCommit->run` through `perl_call` (a fork: no program start, no compile, fresh caches; refusal stops before git), writes message to a temporary file, runs `CommitMsg->run($file)`, runs `git commit -F <file>` (hooks off by repo config), runs `PostCommit->run`, and for `amend` runs `PostRewrite->run('amend')` with `<old> <new>` on stdin. Hook `env` (`AAPP_COMMIT_HELPER`, `AAPP_AMENDMENT_OWNER`) is passed through `perl_call`.
- Measured on one hook-heavy file switched to it (`t/core/pre-commit.t`, keeping its wiring tests — `test_hook_runs_without_exec_bit` through `.git/hooks` and real `.plans` worktree commits from DEV-1/DEV-2 — as real commits), before and after. Kept when it pays: the new tests use it and P-159 converts the rest; otherwise it is removed and the result recorded in §6.

### 2.2 Plugins
- A plugin test runs the handler with the JSON it would receive and checks its answer and the kit's reaction (provider, tracker, branch plugin, note filter, gates); no repository unless the flow is end to end.

### 2.3 Files
- One file per verb, `t/verb/<verb>.t`, and `t/verb/plan/<word>.t` for the ten words; one `test_*` sub per contract line.
- Contract test lines repointed from `tests/verbs/*.sh` to the new files.
- The contract checker moves to `t/core/verb_contracts.t`, reading files in-process (registry and contracts, contract shape, every test named both ways, daily verbs in the agent reference, rules-file and skill-index checks, `aapp help` of an unknown verb); its contract `lib/docs/core/verb_contracts.md` follows.

### 2.4 The switch (clean break)
- `lib/AAPP/Runner/Test.pm` runs `AAPP::Tests` over `t/` with the runner's selection forms (P-126 §2.1.6) and `strict`, `quiet`, `bail`, `list`, `jobs <n>`; `lib/docs/verbs/test.md` and `CHEATSHEET.md` document them.
- `t/test-run`, `tests/test_helpers.sh`, `tests/verb_contracts_test.sh` and the bash suites are deleted; nothing names them.
- `.agents/hooks/test-gate.sh` `TEST_CMD` returns to `./aapp test strict quiet`; the developer re-registers it with `./aapp hook-hash .agents/hooks/test-gate.sh` before `aapp done`.

### 🔄 Migration & Compatibility Strategy
- **Compatibility Mode**: `Clean Break` (Default)
- **Fallback Inventory**: `None (Clean Break)`

---

## 🔨 3. Implementation Steps & Execution Checklist

### Phase 1: Inventory
- [x] Task 1.1: Per bash suite and per plan word: each contract line, its kind (§2.1), its fixture text or flow step; kept in `.plans/pickup/`, reviewed by the user before any test file (start from §7: push `TEXT`, `TEXT + git state`, and incidental `COMMIT` cases to Kind 1 wherever text/paths answer).
- [x] Task 1.2: The hook spike (§2.1a): `commit_with_hooks` with its test in `t/core/test_engine.t` and line in `lib/docs/core/test_engine.md`; `t/core/pre-commit.t` switched; wall, CPU and processes of that file before and after (targeting the ~170 ms/commit compile tax; verify `perl_call` fork keeps `Paths::resolve`/`Config`/git caches isolated); kept or removed by the result.

### Phase 2: Tests
- [x] Task 2.1: The ten plan words (`t/verb/plan/<word>.t`), following §7.3's four-layer order and shared-fixture chaining (`commit.t` tests `edit_commit` once; non-flow repos set up without `.githooks` wired so setup/incidental commits skip hook processes without needing `--no-verify`).
- [x] Task 2.2: `issue` and its parts (non-flow repos set up without `.githooks` wired; hook-checked commits go through `commit_with_hooks` or Kind 1).
- [x] Task 2.3: `offline`, `commit` (with P-130's checks), `note`, `ai`, `companion` (non-flow repos set up without `.githooks` wired; hook-checked commits go through `commit_with_hooks`).
- [x] Task 2.4: The end-to-end flows (§2.1.3) in repos **with** real `.githooks` wired, including one real-hook commit per worktree kind (`main`, plan worktree, `.plans`) to verify wrapper wiring.
- [x] Task 2.5: Each bash suite deleted once its tests pass; each file measured (wall, CPU, processes).

### Phase 3: The Switch
- [x] Task 3.1: `t/core/verb_contracts.t`.
- [x] Task 3.2: `aapp test` runs the engine; `t/verb/test.t`; `lib/docs/verbs/test.md`, `CHEATSHEET.md`.
- [x] Task 3.3: Delete `t/test-run`, `tests/test_helpers.sh`, `tests/verb_contracts_test.sh`; reset the gate's `TEST_CMD` and ask the user to re-register it.

### Phase 4: Verification
- [x] Task 4.1: `./aapp test strict quiet` green; wall, CPU and processes recorded per kind, against P-134's baseline and P-160's post-refactor run (225.9 s wall, 400.8 s CPU, 30.6k processes).
- [x] Task 4.2: Log every finding outside the Target Files as an issue (`aapp issue log`); none stays in chat only (including a separate issue for runtime hook lazy-loading in `PreCommit` if post-P-125 CPU still warrants it for low-resource VPS runs).

---

## 💥 4. Blast Radius & System Boundaries

### 📂 Target Files (Modifications & Additions)
*Every file is named on its own line, no patterns (#194).*
- [ ] `NEW FILE` -> `t/verb/plan/commit.t` -> `plan commit` tests.
- [ ] `NEW FILE` -> `t/verb/plan/rename.t` -> `plan rename` tests.
- [ ] `NEW FILE` -> `t/verb/plan/block.t` -> `plan block` tests.
- [ ] `NEW FILE` -> `t/verb/plan/unblock.t` -> `plan unblock` tests.
- [ ] `NEW FILE` -> `t/verb/plan/closes.t` -> `plan closes` tests.
- [ ] `NEW FILE` -> `t/verb/plan/join.t` -> `plan join` tests.
- [ ] `NEW FILE` -> `t/verb/plan/leave.t` -> `plan leave` tests.
- [ ] `NEW FILE` -> `t/verb/plan/amend.t` -> `plan amend` tests.
- [ ] `NEW FILE` -> `t/verb/plan/queue.t` -> `plan queue` tests.
- [ ] `NEW FILE` -> `t/verb/plan/rebase.t` -> `plan rebase` tests.
- [ ] `NEW FILE` -> `t/verb/issue.t` -> Tests of `lib/docs/verbs/issue.md`, with its parts.
- [ ] `NEW FILE` -> `t/verb/offline.t` -> Tests of `lib/docs/verbs/offline.md`.
- [ ] `NEW FILE` -> `t/verb/commit.t` -> Tests of `lib/docs/verbs/commit.md`.
- [ ] `NEW FILE` -> `t/verb/note.t` -> Tests of `lib/docs/verbs/note.md`.
- [ ] `NEW FILE` -> `t/verb/ai.t` -> Tests of `lib/docs/verbs/ai.md`.
- [ ] `NEW FILE` -> `t/verb/companion.t` -> Tests of `lib/docs/verbs/companion.md`.
- [ ] `NEW FILE` -> `t/verb/test.t` -> Tests of `lib/docs/verbs/test.md`.
- [ ] `NEW FILE` -> `t/core/verb_contracts.t` -> The contract checker in Perl.
- [ ] `lib/AAPP/Runner/Test.pm` -> `aapp test` runs the test engine over `t/`.
- [ ] `lib/AAPP/Tests.pm` -> Helpers for in-process kit-logic tests; `hookless` and `commit_with_hooks` (§2.1a).
- [ ] `t/core/test_engine.t` -> Tests of the new helpers.
- [ ] `lib/docs/core/test_engine.md` -> Their lines.
- [ ] `t/core/pre-commit.t` -> The spike's file: commits through `commit_with_hooks`.
- [ ] `lib/docs/verbs/plan.md` -> Test lines of the ten words.
- [ ] `lib/docs/verbs/issue.md` -> Test lines point at `t/verb/issue.t`.
- [ ] `lib/docs/verbs/offline.md` -> Test lines point at `t/verb/offline.t`.
- [ ] `lib/docs/verbs/commit.md` -> Test lines point at `t/verb/commit.t`.
- [ ] `lib/docs/verbs/note.md` -> Test lines point at `t/verb/note.t`.
- [ ] `lib/docs/verbs/ai.md` -> Test lines point at `t/verb/ai.t`.
- [ ] `lib/docs/verbs/companion.md` -> Test lines point at `t/verb/companion.t`.
- [ ] `lib/docs/verbs/test.md` -> Test lines; the selection forms.
- [ ] `lib/docs/core/verb_contracts.md` -> Test lines point at `t/core/verb_contracts.t`.
- [ ] `CHEATSHEET.md` -> `aapp test` selection forms.
- [ ] `.agents/hooks/test-gate.sh` -> `TEST_CMD` back to `./aapp test strict quiet`.
- [ ] `DELETE` -> `tests/verbs/issue.sh` -> Ported.
- [ ] `DELETE` -> `tests/verbs/issue.abort.sh` -> Ported.
- [ ] `DELETE` -> `tests/verbs/issue.branch.sh` -> Ported.
- [ ] `DELETE` -> `tests/verbs/issue.branchplugin.sh` -> Ported.
- [ ] `DELETE` -> `tests/verbs/issue.fixes.sh` -> Ported.
- [ ] `DELETE` -> `tests/verbs/issue.keyid.sh` -> Ported.
- [ ] `DELETE` -> `tests/verbs/issue.limits.sh` -> Ported.
- [ ] `DELETE` -> `tests/verbs/issue.notefilter.sh` -> Ported.
- [ ] `DELETE` -> `tests/verbs/issue.onecommit.sh` -> Ported.
- [ ] `DELETE` -> `tests/verbs/issue.provider.sh` -> Ported.
- [ ] `DELETE` -> `tests/verbs/issue.queue.sh` -> Ported.
- [ ] `DELETE` -> `tests/verbs/issue.tracker.sh` -> Ported.
- [ ] `DELETE` -> `tests/verbs/offline.sh` -> Ported.
- [ ] `DELETE` -> `tests/verbs/commit.sh` -> Ported.
- [ ] `DELETE` -> `tests/verbs/note.sh` -> Ported.
- [ ] `DELETE` -> `tests/verbs/ai.sh` -> Ported.
- [ ] `DELETE` -> `tests/verbs/companion.sh` -> Ported.
- [ ] `DELETE` -> `tests/verbs/test.sh` -> Ported.
- [ ] `DELETE` -> `tests/verb_contracts_test.sh` -> Replaced by `t/core/verb_contracts.t`.
- [ ] `DELETE` -> `tests/test_helpers.sh` -> No bash suite left.
- [ ] `DELETE` -> `t/test-run` -> `aapp test` runs the test engine.
- [x] `CONTRIBUTING.md` -> R216 (by P-125)
- [x] `lib/docs/core/aapp_lib.md` -> R218 (by P-125)
- [x] `lib/docs/core/adoption.md` -> R219 (by P-125)
- [x] `lib/docs/core/ai_attribution.md` -> R220 (by P-125)
- [x] `lib/docs/core/doc_links.md` -> R222 (by P-125)
- [x] `lib/docs/core/group_docs.md` -> R226 (by P-125)
- [x] `lib/docs/core/issue_id.md` -> R230 (by P-125)
- [x] `lib/docs/core/kit_release_hook.md` -> R232 (by P-125)
- [x] `lib/docs/core/notes.md` -> R234 (by P-125)
- [x] `lib/docs/core/plan_resolver.md` -> R239 (by P-125)
- [x] `lib/docs/core/plan_states.md` -> R240 (by P-125)
- [x] `lib/docs/core/plugin_protocol.md` -> R241 (by P-125)
- [x] `lib/docs/core/release.md` -> R244 (by P-125)
- [x] `lib/docs/core/sync.md` -> R245 (by P-125)
- [x] `lib/docs/core/template_sync.md` -> R246 (by P-125)
- [x] `lib/docs/core/worktree_hooks.md` -> R248 (by P-125)
- [x] `t/verb/offline.t` -> R261 (by P-163)
- [x] `lib/docs/verbs/commit.md` -> R266 (by P-163)
- [x] `lib/docs/core/worktree_hooks.md` -> R268 (by P-163)

### 🛑 Out of Bounds (Do Not Touch)
- [ ] `lib/AAPP/Git.pm` -> With `lib/AAPP/Git/*.pm`: a missing git operation is a request to the group (`aapp plan amend group P-111 request "<why>" file <path>`).
- [ ] `templates/aapp-pre-commit` -> Hook templates stay untouched.

### Amendments
- R216 2026-11-16 · `CONTRIBUTING.md` · F3: replace deleted t/test-run reference with aapp test in CONTRIBUTING.md (by P-125, landed `8e6e9dc1`)
- R218 2026-11-16 · `lib/docs/core/aapp_lib.md` · F3: replace deleted t/test-run Run: line with aapp test (by P-125, landed `8e6e9dc1`)
- R219 2026-11-16 · `lib/docs/core/adoption.md` · F3: replace deleted t/test-run Run: line with aapp test (by P-125, landed `8e6e9dc1`)
- R220 2026-11-16 · `lib/docs/core/ai_attribution.md` · F3: replace deleted t/test-run Run: line with aapp test (by P-125, landed `8e6e9dc1`)
- R222 2026-11-16 · `lib/docs/core/doc_links.md` · F3: replace deleted t/test-run Run: line with aapp test (by P-125, landed `8e6e9dc1`)
- R226 2026-11-16 · `lib/docs/core/group_docs.md` · F3: replace deleted t/test-run Run: line with aapp test (by P-125, landed `8e6e9dc1`)
- R230 2026-11-16 · `lib/docs/core/issue_id.md` · F3: replace deleted t/test-run Run: line with aapp test (by P-125, landed `8e6e9dc1`)
- R232 2026-11-16 · `lib/docs/core/kit_release_hook.md` · F3: replace deleted t/test-run Run: line with aapp test (by P-125, landed `8e6e9dc1`)
- R234 2026-11-16 · `lib/docs/core/notes.md` · F3: replace deleted t/test-run Run: line with aapp test (by P-125, landed `8e6e9dc1`)
- R239 2026-11-16 · `lib/docs/core/plan_resolver.md` · F3: replace deleted t/test-run Run: line with aapp test (by P-125, landed `8e6e9dc1`)
- R240 2026-11-16 · `lib/docs/core/plan_states.md` · F3: replace deleted t/test-run Run: line with aapp test (by P-125, landed `8e6e9dc1`)
- R241 2026-11-16 · `lib/docs/core/plugin_protocol.md` · F3: replace deleted t/test-run Run: line with aapp test (by P-125, landed `8e6e9dc1`)
- R244 2026-11-16 · `lib/docs/core/release.md` · F3: replace deleted t/test-run Run: line with aapp test (by P-125, landed `8e6e9dc1`)
- R245 2026-11-16 · `lib/docs/core/sync.md` · F3: replace deleted t/test-run Run: line with aapp test (by P-125, landed `8e6e9dc1`)
- R246 2026-11-16 · `lib/docs/core/template_sync.md` · F3: replace deleted t/test-run Run: line with aapp test (by P-125, landed `8e6e9dc1`)
- R248 2026-11-16 · `lib/docs/core/worktree_hooks.md` · F3: replace deleted t/test-run Run: line with aapp test (by P-125, landed `8e6e9dc1`)
- R261 2026-11-17 · `t/verb/offline.t` · reads Blocked On and Plan ID by regex; reads go through AAPP::Doc::Plan (Task 3.2) (by P-163, landed `b15a13b0`)
- R266 2026-11-17 · `lib/docs/verbs/commit.md` · DEV-5: commit's contract records the Commits hash only (no branch); test_records_sha_and_branch renamed test_records_sha, detached line follows (by P-163, landed `864bbf4c`)
- R268 2026-11-17 · `lib/docs/core/worktree_hooks.md` · DEV-5: post-rewrite drops a recorded commit only when it was in the rebased history (ORIG_HEAD); contract line for the new case: a commit adopted from another branch survives a rebase (by P-163, landed `77dd04f5`)

---

## ❓ 5. Open Questions (Optional / Gate)
* [x] **Question 1 (`refine.sh`, `matrix.sh`):** P-147 removes `refine` and the plan board after P-125, but `tests/test_helpers.sh` goes here. **Answer:** P-160 deletes both suites with their verbs, before P-125.
* [x] **Question 2 (Test engine):** in-process kit-logic tests may need small helpers in `lib/AAPP/Tests.pm` (fixture text into a temp folder, a call with fed answers). Add them here, or in P-160? **Answer:** here (P-160 is closed), with `commit_with_hooks` (§2.1a).
* [x] **Question 3 (Flows):** the end-to-end flows of §2.1.3: this list, or fewer? **Answer:** the four lanes, plus one real-hook commit per worktree kind.
* [x] **Question 4 (Existing Perl tests):** the hooked commits are mostly in tests already in Perl; switch them here, or leave them to P-159? **Answer:** P-159; here only the spike's file.

---

## 📦 6. Change Log & Refinement History
* **2026-11-16:** Plan implementation completed and archived to done/.
* **2026-11-15:** Phase 4 verified: `./aapp test strict quiet` passed `76/76` files (`990/990` tests) in `223.3s wall, 561.4s cpu` (`315.79s user, 247.08s sys`), `44,936` `execve` 4..217) vs P-134 (`189.9k` total) and P-160 (`48.4k` total); `R213` updated `t/core/install.t` (`b74c4de0`); `#234` logged for `PreCommit` lazy-loading; remaining pre-existing `t/` hook/git runs belong to `P-159`.
* **2026-11-15:** Hook spike (Task 1.2) kept: `t/core/pre-commit.t` (38/38) under `strace` dropped from `26.1s wall / 18.5s cpu` (`8.80s user`, 2,066 forks) to `23.7s wall / 16.2s cpu` (`5.93s user`, 2,092 forks; `-33%` user CPU, `11.2s wall / 11.6s cpu` un-traced).
* **2026-11-15:** Plan frozen and activated into ⚡ In Development via freeze-start.
* **2026-11-15:** After P-160: the bash-sourcing checks call Perl (DEV-4); P-160's measurement; git contract in `t/core/git/*.t`; no commit where text answers; the hook spike (§2.1a, Task 1.2); real-hook commits per worktree kind; Q2–Q4 answered.
* **2026-11-14:** Q1 answered (P-160 deletes `refine.sh`, `matrix.sh`); takes the three bash-sourcing checks P-160 drops.
* **2026-11-14:** Redrafted: every bash test in the reshaped form (kit logic in-process, git contract in P-160, few end-to-end flows), the ten plan words included; after P-160.
* **2026-10-30:** E5b–E5e run in parallel copies of the repository; no plugin restore.
* **2026-10-30:** Runs under P-134's cross-file scheduler; adds `t/actions/E5.pm`; E7 files run outside it.
* **2026-10-28:** Aligned module reference for test verb with `lib/AAPP/Runner/Test.pm`.
* **2026-10-24:** Refined technical blueprint, D7 references, and checklist with single-repo schema fixture pools (Pools D, F, I, J), byte-offset event slicing, and dual-channel test assertions per salvage RFC and matrix.
* **2026-10-24:** Refined to the RFC (`.plans/pickup/perl-port-test-salvage-rfc.md`, D2–D3): after the verb ports and P-134, verbs tested through Perl functions on fixtures built once, the switch in `lib/AAPP/Cmd/Test.pm` (P-121), every file named.
* **2026-10-19:** Drafted as part 4 of 4 split from P-114 (remaining verbs, `aapp test` switch, cleanup).

---

## 📊 7. Test Rewrite Reference: Text vs. Git Operations

Reference audit of the remaining bash suites (`tests/verb_contracts_test.sh`, `tests/verbs/*.sh`) and the ten `plan` words (`lib/docs/verbs/plan.md`, `lib/AAPP/Runner/Plan/*.pm`), classifying each test group by whether it can run **in-process on text/files** vs. requiring **git state, commits, git movements, or child processes/plugins**.

> **Note:** `tests/verbs/matrix.sh`, `tests/verbs/refine.sh` (deleted by P-160), and `tests/verbs/plan.sh` (already ported to `t/verb/plan.t`) are excluded from the bash-rewrite backlog; surviving `refine` plan-word behaviours map to `t/verb/plan/*.t` below.

### 7.0 Mapping to the Three Test Kinds (§2.1)

When translating the columns below into Phase 1 inventory and Phase 2 Perl tests, map each legacy class to the three test kinds of §2.1 rather than recreating per-test git repos:

| §7 Column | Target §2.1 Kind | Phase 1 / Phase 2 Translation Rule |
| :--- | :--- | :--- |
| **Text (In-Process)** | **Kind 1 (Kit logic)** | Call Perl module functions directly on fixture text, temp files, or config values; zero git calls. |
| **Text + Git State** | **Kind 1 (Kit logic)** | Pass the git answer (staged paths, branch/worktree state, config) as input where separated by P-160; otherwise read once from a shared fixture repo without committing. |
| **Incidental Commit** | **Kind 1** or **Kind 3** | Drop the commit entirely where text/file assertions answer; for full-verb commit verification, chain sequentially on a shared fixture (§7.3) or fold into a lane's Kind 3 flow. |
| **Git Movement / E2E** | **Kind 3 (End-to-end)** | Keep only genuine branch/worktree/stash/rebase/remote movements and real-hook checks (`commit_with_hooks` if §2.1a spike pays off), grouped into one chain per lane + one real-hook commit per worktree kind. |
| **Plugin / Child Proc** | **Kind 1 / §2.2** | Feed mock JSON envelopes to handlers/runners and assert the JSON reaction and kit state without a repository, except in Kind 3 flows. |
| *(Git wrapper checks)* | **Kind 2 (Git contract)** | **None added in P-125** — `AAPP::Git` is already covered in `t/core/git/*.t` (P-160). |

### 7.1 Remaining Verb & Contract Suites (from `tests/`)

| Source Suite | Target File | Total | Text (In-Process) | Text + Git State | Incidental Commit | Git Movement / E2E | Plugin / Child Proc | Implementation & Contract Notes |
| :--- | :--- | ---: | ---: | ---: | ---: | ---: | ---: | :--- |
| `tests/verb_contracts_test.sh` | `t/core/verb_contracts.t` | 11 | 11 | 0 | 0 | 0 | 0 | Scans `lib/docs/verbs/*.md`, CLI dispatch, and Perl modules; zero git calls. |
| `tests/verbs/ai.sh` | `t/verb/ai.t` | 8 | 7 | 1 | 0 | 0 | 0 | Validation, trailers, and modes are pure Perl (`AAPP::Attribution`, `AAPP::Runner::Ai`); `detect` reads `AAPP::Git::History::log_lines` (1 shared fixture repo). |
| `tests/verbs/commit.sh` | `t/verb/commit.t` | 31 | 6 | 6 | 0 | 19 | 0 | Message/trailer/mode validation in-process; `--amend`, `adopt`, `amendment <n>`, `CHANGELOG.md` staging, and real pre-commit hooks use `commit_with_hooks` / shared pools. |
| `tests/verbs/companion.sh` | `t/verb/companion.t` | 8 | 2 | 0 | 0 | 6 | 0 | Arg refusals in-process; `worktree_add`, `clone`, `push_refs`, `worktree_remove`, `ahead_behind`, and `status` exercise real git repos/remotes. |
| `tests/verbs/issue*.sh` (12 files) | `t/verb/issue.t` | 194 | 70 | 5 | 15 | 41 | 63 | Breakdown below; ledger/row/layout/counter/limit/refusal logic in-process; `branch`/`onecommit`/hotfix stash need real git; `provider`/`tracker`/`notefilter` use JSON handlers. |
| `tests/verbs/note.sh` | `t/verb/note.t` | 6 | 4 | 0 | 0 | 2 | 0 | Status, stage validation, buffer creation, and AI header formatting in-process; `push`/`pull` missing-remote checks need git. |
| `tests/verbs/offline.sh` | `t/verb/offline.t` | 23 | 10 | 0 | 3 | 3 | 7 | ID offsets, views, `sync` row/plan promotion, and former-ID lookup in-process; `mount`/`unmount`/exclude need git; timeout/outbox/sync payloads use provider mocks. |
| `tests/verbs/test.sh` | `t/verb/test.t` | 16 | 6 | 0 | 0 | 0 | 10 | Suite listing, filter refusals, `jobs` CPU rounding, and part layout in-process; runner concurrency, timing, isolation, and SIGTERM cleanup spawn mock child suites. |
| **Subtotal (Bash Rewrite)** | **8 target files** | **297** | **116** | **12** | **18** | **71** | **80** | **128 / 297 (43%) need no commits or git movements**; **18 incidental commits** can share fixtures. |

#### Breakdown of `tests/verbs/issue*.sh` (194 tests -> `t/verb/issue.t`)

| Part File | Total | Text | Text + Git State | Commit | Git Movement | Plugin | Primary Concern |
| :--- | ---: | ---: | ---: | ---: | ---: | ---: | :--- |
| `issue.sh` | 54 | 23 | 3 | 8 | 12 | 8 | Core `log`, `close`, `list`, `done`, hotfix stash/unblock, counters |
| `issue.abort.sh` | 10 | 4 | 0 | 2 | 3 | 1 | `issue abort` archiving, worktree cleanup, `post-abort` |
| `issue.branch.sh` | 15 | 3 | 1 | 0 | 11 | 0 | `issue fix` worktree/branch lifecycle and resume |
| `issue.branchplugin.sh` | 17 | 1 | 0 | 0 | 1 | 15 | Branch/worktree plugin hook envelopes |
| `issue.fixes.sh` | 6 | 3 | 0 | 0 | 3 | 0 | `Fixes #n` / `Closes #n` commit trailer scanning |
| `issue.keyid.sh` | 4 | 4 | 0 | 0 | 0 | 0 | Non-numeric tracker key IDs (`#PROJ-101`) |
| `issue.limits.sh` | 8 | 8 | 0 | 0 | 0 | 0 | `list` caps, symptom length, overflow formatting |
| `issue.notefilter.sh` | 7 | 5 | 0 | 0 | 0 | 2 | Out-of-git note filtering & redaction |
| `issue.onecommit.sh` | 9 | 3 | 0 | 0 | 6 | 0 | Single-commit fix enforcement & squash/amend |
| `issue.provider.sh` | 23 | 1 | 1 | 0 | 0 | 21 | External ID allocation & provider error paths |
| `issue.queue.sh` | 23 | 14 | 0 | 3 | 5 | 1 | `issues_road_map.md` queueing, ordering, priority levels |
| `issue.tracker.sh` | 18 | 1 | 0 | 2 | 0 | 15 | Tracker-mode sync, untracked ledgers, `do` lines |

### 7.2 Ten `plan` Words (`lib/docs/verbs/plan.md` -> `t/verb/plan/<word>.t`)

| Target File | Runner (`lib/AAPP/Runner/Plan/`) | Text (In-Process) | Text + Git State | Incidental Commit | Git Movement / E2E | Plugin / Handler |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| `t/verb/plan/commit.t` | `Commit.pm` | Missing args, unknown plan, `subjectMaxLen`, design-lock section diff check | `has_changes` / `diff_text` on `.plans/`, owning-checkout check | `plan(refine): <id> <msg>` + group `Architecture & Codemap` base lines | — | `pre-refine`, `on-refine`, `post-refine` |
| `t/verb/plan/rename.t` | `Rename.pm` | Slug normalization, reserved/empty/collision refusals, `ISSUES.md` / road-map / buffer link rewrites | `has_changes` dirty check, owning-checkout check | `plan(refine): <id> renamed to <file>` | — | `pre-refine`, `on-refine`, `post-refine` |
| `t/verb/plan/block.t` | `Block.pm` | Unknown/closed issue refusal, `* **Blocked On:**` append, previous-status capture, idempotency | Owning-checkout check | `plan(refine): <id> blocked on #<num>` | — | `pre-refine`, `on-refine`, `post-refine` |
| `t/verb/plan/unblock.t` | `Unblock.pm` | Open-issue / not-blocked refusal, removing `#<num>`, restoring kept status (non-permanent) | Owning-checkout check | `plan(refine): <id> unblocked from #<num>` | — | `pre-refine`, `on-refine`, `post-refine` |
| `t/verb/plan/closes.t` | `Closes.pm` | `add`/`remove` `* **Also Closes:**`, active-issue check, own-Target-Issue refusal | — (verb-written kind skips owner check) | `plan(refine): <id>` | — | `pre-refine`, `on-refine`, `post-refine` |
| `t/verb/plan/join.t` | `Join.pm` | Group-in-group / started refusals, `* **Group:**` & `* **Members:**` updates, `strict` `why` + `R<n>` line | Owning-checkout check | `plan(refine): <id> joins group <g>` | — | `governanceHandler` (`strict`), refine hooks |
| `t/verb/plan/leave.t` | `Leave.pm` (`Join.pm`) | Started-plan refusal, removing `* **Group:**` & `* **Members:**`, idempotency | Owning-checkout check | `plan(refine): <id> leaves group <g>` | — | `pre-refine`, `on-refine`, `post-refine` |
| `t/verb/plan/amend.t` | `Amend.pm` | Token/scope parsing, `amendmentApprovalRequired`, `R<n>`/`D<k>`/`DEV-<n>` formats, `status` + `json` (`waits_for`), held-file refusals, freed-file lowest-`R<n>`, `restore_head` lock | Owning-member checkout check, `has_changes` / `unstage` | `plan(amend): <id> <action>` under ledger lock | `approve ... land now` (`.workspace/amend-P<ledger>-R<n>` worktree + branch + `aapp commit ... amendment <n>` lease) | `verify_amendment` governance handler, `post-amend` |
| `t/verb/plan/queue.t` | `Queue.pm` | Token refusals (`before`, `remove`, same level), seeding from `templates/plans_road_map.md`, `Top`/`Normal`/`Low` placement | — | `roadmap: queue <id>` (`… removed`) | — | — |
| `t/verb/plan/rebase.t` | `Rebase.pm` (`AAPP::Rebase`) | Pre-flight refusals (not `⚡`, no worktree, no `* **Base:**`) | — | — | `refs/aapp/stash/<id>`, `git rebase` onto Base, conflict pause & resume | — |

### 7.3 Implementation Order & Commit Grouping for `plan` Words

When implementing `t/verb/plan/*.t`, follow this four-layer order to avoid duplicating `repo_init` and commit setup across files:

1. **Layer 1 — Shared `edit_commit` contract (test once in `t/verb/plan/commit.t`):**
   - `Commit`, `Rename`, `Block`, `Unblock`, `Closes`, `Join`, and `Leave` all commit via `AAPP::Plan::edit_commit($subject, \%edit, @paths)`.
   - Verify the shared commit mechanics **once** in `t/verb/plan/commit.t`: target-only staging (unrelated `.plans/` edits stay unstaged), `pre-refine`/`on-refine`/`post-refine` hook dispatch, `refine.refine` event logging, `check_subject` length enforcement, and `owner_check` (main checkout vs. plan worktree vs. group member worktree). Do not repeat these in the other six files.
2. **Layer 2 — Commit-free refusals & pure text transforms (all 10 files):**
   - Every refusal (`owner_check`, `pre-refine` veto, `check_subject`, missing/bad tokens, unknown plan, invalid issue/slug/group, `amend` scope/held-file/`restore_head` lock, `queue` token/placement checks, `rebase` pre-flight checks) returns **before** any commit helper runs.
   - Test all refusals and text/file formatting (`write_plan_field`, `ledger_relink`, `change_log_add`, `set_member`, `join_record`, `group_stamp`, `amend` line formats & `status json` `waits_for`, `plans_road_map.md` seeding/placement) in-process on temp fixtures with zero commits.
3. **Layer 3 — Chained happy-path commits on shared fixtures:**
   - **`AAPP::Plan::edit_commit` group (one shared fixture per pair):**
     - `rename` → `commit`: rename a plan and verify ledger/buffer relinking, then hand-edit and `commit` the renamed plan.
     - `block` → `unblock`: block a plan on an active issue, then unblock on the same fixture.
     - `closes add` → `closes remove`: add then remove an `* **Also Closes:**` entry on the same fixture.
     - `join` → `leave`: join a group, then leave it on the same fixture.
   - **`AAPP::CommitEngine::plans_commit` group (`Amend.pm`, `Queue.pm`):**
     - `amend`: chain `request` → `refuse`, `request` → `approve` → `decision`, and `deviation` in one shared group/plan fixture.
     - `queue`: chain `top` → `before` → `low` → `remove` on one shared fixture.
4. **Layer 4 — Standalone git-movement / E2E flows (not groupable):**
   - `amend` (`approve ... land now`): creates `.workspace/amend-P<ledger>-R<n>` worktree + branch and enforces the `aapp commit ... amendment <n>` lease.
   - `rebase`: `AAPP::Rebase` stash under `refs/aapp/stash/<id>`, `git rebase` onto Base, and conflict pause/resume.
- **F1** 2026-11-15 · Claude Code · `main.py` (outside targets: needs an amendment) · Stray commit 6ac1417b 'initial commit' (adds main.py with print('hello'), no AI trailers) sits in the plan branch below f75cc766: the init_project fixture shape (lib/AAPP/Tests.pm init_project, t/core/release.t) ran in the real worktree. Drop it from the branch and find which run escaped its sandbox. — declined: Stray commit 6ac1417b (main.py) dropped via rebase; main.py no longer exists on the branch so no amendment is needed
- **F2** 2026-11-15 · Claude Code · `lib/AAPP/Hooks/PreCommitDevelop.pm` (outside targets: needs an amendment) · PreCommitDevelop still runs tests/verb_contracts_test.sh (deleted here) and matches tests/verbs/ paths: after 'aapp develop' every kit commit touching lib/docs, t/core or t/verb is refused with 'Contract check missing'. Point it at t/core/verb_contracts.t. — done
- **F3** 2026-11-15 · Claude Code · §2.4 says nothing names the deleted files, but t/test-run is still named in 36 lib/docs/core/*.md 'Run:' lines, lib/AAPP/Tests.pm comments (MODIFIERS, main, print_help), CONTRIBUTING.md, docs/reference/02, 03 and 19, .agents/PROJECT.MD, and tests/verbs/ in the aapp-tdd skill; ARCHITECTURE.md and CODEMAP.md still describe the bash harness and P-111's Architecture & Codemap section has no P-125 entry. — done
- **F4** 2026-11-15 · Claude Code · `t/verb/issue.t` · Lossy port: many issue.t tests check one clause of their contract line where the bash original checked all: test_failure_falls_back_and_warns (only fix-abort exit; bash checked note/fix/fix-abort/abort/close/list and the warning), test_store_is_private (vacuous when the store is absent; no 0600 file check), test_no_ledger_in_commits_or_push (log only; no close/done, no ls-files), test_text_in_no_tracked_file (mini plan only; no repo files or commit messages), test_switch_refuses_unknown_open_rows (no naming check). Audit every ported test against its bash original. — done
- **F5** 2026-11-15 · Claude Code · `t/verb/issue.t` · test_declined_log_refuses_with_record is defined twice: a dead first body with no assertion and a leftover comment, then replaced through a 'no warnings redefine' glob assignment. Keep one plain sub. — done
- **F6** 2026-11-15 · Claude Code · `t/verb/test.t` · test_interrupt_cleans_up checks only a non-zero exit; the contract line and the bash original also require no temporary files and no worker process left after TERM. — done
- **F7** 2026-11-15 · Claude Code · `t/verb/commit.t` · commit.t runs hookless and never uses commit_with_hooks (no new test file does; Tasks 2.2/2.3 say hook-checked commits go through it), so P-130's hook-enforced clauses pass without the hooks running: e.g. test_amend_commit_for_itself never checks the amendment holds src/extra.py, and 'the plan's own first commit still passes' is checked with pre-commit off. — done
- **F8** 2026-11-15 · Claude Code · `ARCHITECTURE.md` (outside targets: needs an amendment) · F3 left two sections on the bash harness: ARCHITECTURE.md '#### Verb Behaviour Contracts (P-34)' (tests/verbs/<verb>.sh, tests/verb_contracts_test.sh) and .agents/CODEMAP.md '### 📜 Verb Behaviour Contracts (lib/docs/verbs/)' (tests/verbs, suite parts as tests/verbs/<verb>.<part>.sh, suites from $AAPP_BASE/tests). Neither is in P-111's Architecture & Codemap, so the group's done keeps them. — done
- **F9** 2026-11-15 · Claude Code · `t/verb/issue.t` · F4's audit of every ported test was not done: only the five named tests were completed. Others still check one clause of their contract line, e.g. test_close_sends_whole_issue (no row cells), test_plan_abort_sends_refine (no Planned/Incubated), test_failed_sync_changes_nothing (no warning), test_do_issue_log_refused (no refusal report, no 'no row'), test_link_and_planned_derived_from_plans (no plan link). About 40 tests in the issue/offline/commit/note/ai/companion/test files make one check; each needs comparing with its contract line and bash original. — done
- **F10** 2026-11-15 · Claude Code · `t/verb/commit.t` · F7 half done: test_amend_commit_for_itself sends the amendment commit itself through verb_call with hooks off, so the pre-commit check that lets src/extra.py in under R1 never runs; only the plan's second commit goes through commit_with_hooks. 'Holds the file' is checked as 'the commit contains src/extra.py', not as the request holding the file until it is committed. The other P-130 hook-enforced lines in commit.t still run hookless. — done
- **F11** 2026-11-15 · Antigravity · `t/verb/issue.t` · Working tree in .workspace/P125 has uncommitted modifications to t/verb/issue.t and t/verb/offline.t that were not folded into the plan commit via aapp commit. — done
- **F12** 2026-11-15 · Antigravity · `t/core/verb_contracts.t` · test_core_contract_per_suite and test_every_core_test_named_by_contract still glob deleted tests/*_test.sh and skip every lib/docs/core/*.md matching /^- `t\//m, making both checks no-ops on t/core/*.t and violating §2.4 ('nothing names them') and the Clean Break Invariant; test_contracts_follow_the_shape still permits deleted t/test-run; and test_contract_tests_exist_in_suite_or_part computes $verb without checking that tests named in lib/docs/verbs/<verb>.md belong to t/verb/<verb>.t, t/verb/<verb>.*.t, or t/verb/<verb>/*.t. — done
- **F13** 2026-11-15 · Antigravity · `t/verb/test.t` · In t/verb/test.t, test_jobs_one_runs_serially, test_parallel_failure_fails_the_run, test_suite_output_not_interleaved, and test_summary_in_selection_order all build a 1-file _make_mini_kit (which always runs on 1 worker regardless of jobs) instead of multi-file suites across workers; and in lib/AAPP/Tests.pm (run_tests), @rows are pushed as waitpid(-1, 0) reaps workers so summary rows at the end of a parallel multi-file run print in finish order rather than selection order (@modules), violating lib/docs/verbs/test.md. — done
- **F14** 2026-11-15 · Antigravity · `lib/docs/verbs/test.md` · lib/docs/verbs/test.md line 9 claims suite... matches t/<area>/<name>.t or <module>::test_<name> (which AAPP::Tests::select_tests rejects) instead of documenting the engine's selection forms (core | verb, <file>, <n>, <text>, verb [<name>...], and aapp.testMode / aapp.testWorkers per §2.4 and P-126 §2.1.6), and CHEATSHEET.md does not document the selection forms or settings required by §2.4 and §4. — done
- **F15** 2026-11-15 · Antigravity · `t/verb/offline.t` · In t/verb/offline.t: test_former_id_lookup_resolves_to_canonical calls AAPP::State::ledger_locate and AAPP::State::ledger_row directly instead of $self->lib_call('state', ...) (.agents/PROJECT.MD §5) and omits testing lookup of an archived offline issue ('archive'); test_outbox_sent_before_tracker_read omits calling 'issue list' while the close is still queued in .offline/outbox to verify 'the tracker's listing is not applied until it is sent'; and test_sync_commits_by_record omits the 'committed ledgers: the sync commits ledgers and plans' branch of lib/docs/verbs/offline.md. — done
- **F16** 2026-11-15 · Antigravity · `t/verb/commit.t` · In t/verb/commit.t: test_amend_land_now_lands_through_its_mini_plan omits checking that feature/g10 (and a worktree holding it) received the commit with Amendment: R1 and src/land.py, that the group plan gained both record lines (- [x] `src/land.py` -> R1 (by P-2) and the ### Amendments line), that .plans/current/amend-P10-R1.md was removed, and that .workspace/P2 was rebased onto feature/g10; test_amend_commit_for_an_archived_plan omits checking that each amendment is recorded in its owner (.plans/done/P5-arch.md, the group plan, and .plans/done/P2-m.md); and test_amend_group_done_refuses_open_requests omits testing 'a member's done closes its pending request' (as closed · withdrawn). — done
- **F17** 2026-11-15 · Antigravity · `t/verb/issue.t` · In t/verb/issue.t: test_fix_start_failure_removes_worktree never triggers a row-update failure after worktree creation (it just runs a normal fix and aborts); test_sample_maps_paths tests a 1-line inline script instead of the shipped sample examples/skills/aapp-issue-branch/run.sample; test_agent_docs_rules only checks one regex on AGENTS.md instead of checking AGENTS.md, templates/ISSUES.md, and .agents/skills/ for the three contract clauses; test_hotfix_refusals leaves a debug comment and vacuous 'if $own->{exit} != 0' instead of testing refusal when a mini plan is bound; and test_attribution_is_the_last_commit runs a duplicate commit on p1 before passing FirstBot (so FirstBot fails on an empty index). — done
- **F18** 2026-11-15 · Claude Code · `ARCHITECTURE.md` (outside targets: needs an amendment) · F8's answer does not reach the files: D38 and D39 are ledger decision lines, and the group's done applies only the fenced sections under P-111's '## Architecture & Codemap'. ARCHITECTURE.md '#### Verb Behaviour Contracts (P-34)' and .agents/CODEMAP.md '### 📜 Verb Behaviour Contracts (lib/docs/verbs/)' (and '### 🧪 Unified Test Runner Orchestrator', which D39 names) need writing out whole there as fenced sections. — done
- **F19** 2026-11-15 · Claude Code · `t/verb/issue.t` · F9 left three issue.t tests short of their contract line: test_refused_row_never_sent (no refused 'refine issues' case), test_sync_window_counts_attempts (no 'after a failed attempt', no 'list always does'), test_unhandled_text_stays_local (no 'one it named does not'). test_failed_sync_changes_nothing checks the warning with qr/WARN|sync|fail/i, which any output naming sync matches. — done
- **F20** 2026-11-15 · Claude Code · `lib/docs/verbs/test.md` · test.md's line for test_verb_token_selects_one_suite says 'verb <name> runs exactly that verb suite', but select_tests adds every core file to any non-core selection (D9), as test.md's own Ingress now says. The line should say the verb suite plus the core files. — done

## 🧩 8. Review Fixes
- [x] F1: Drop stray commit 6ac1417b (main.py) via git rebase --onto ab714143 6ac1417b; PostRewrite updated P-125 Commits
- [x] F2: Point PreCommitDevelop to t/core/verb_contracts.t and t/verb/ (R215)
- [x] F6: Verify worker process termination and temp dir cleanup after TERM in test_interrupt_cleans_up
- [x] F4: Complete all contract clauses in 5 ported tests in t/verb/issue.t
- [x] F5: Remove duplicate dead sub and redefine glob block in t/verb/issue.t
- [x] F7: Check src/extra.py and run first commit through commit_with_hooks in t/verb/commit.t
- [x] F3: Updated all stale t/test-run and tests/verbs references across docs, comments, .agents, verb_contracts.t, R215-R252, and P-111 Architecture & Codemap (D37)
- [x] F8: Added D38 and D39 to P-111 for ARCHITECTURE.md (P-34) and CODEMAP.md (Verb Behaviour Contracts & Unified Test Runner) in 7a61d04d
- [x] F9: Audited all 7 verb test files against contracts; strengthened thin tests in issue.t, offline.t, and commit.t in 569b383a
- [x] F10: Wired real pre-commit hook across all 5 P-130 amendment tests and added pre-commit WriteGuard hold check in test_amend_commit_for_itself in 569b383a
- [x] F11: Folded all modified files in .workspace/P125 into plan commit 345fee69 via aapp commit amend
- [x] F12: Removed deleted tests/*_test.sh globs, t/test-run fallback, and skip regex in t/core/verb_contracts.t; enforced verb and core contract suite ownership in 345fee69
- [x] F13: Fixed AAPP::Tests::run_tests summary row order to selection order and converted parallel tests in t/verb/test.t to multi-file suites in 345fee69
- [x] F14: Updated lib/docs/verbs/test.md and CHEATSHEET.md to document selection forms and aapp.testMode/aapp.testWorkers in 345fee69
- [x] F15: Updated t/verb/offline.t to use lib_call('state', ...), test archive lookup, queued-outbox issue list, and committed-ledgers sync branch in 345fee69
- [x] F16: Updated t/verb/commit.t to verify feature/g10 Amendment: R1 + rebase, owner records in P5-arch/P10-group/P2-m, and member done withdrawing pending request in 345fee69
- [x] F17: Fixed test_fix_start_failure_removes_worktree, test_sample_maps_paths, test_agent_docs_rules, test_hotfix_refusals, and test_attribution_is_the_last_commit in t/verb/issue.t in 345fee69
- [x] F18: Write out ARCHITECTURE.md '#### Verb Behaviour Contracts (P-34)' and .agents/CODEMAP.md '### 📜 Verb Behaviour Contracts (lib/docs/verbs/)' and '### 🧪 Unified Test Runner Orchestrator' as fenced sections under P-111 Architecture & Codemap (R253)
- [x] F19: Complete contract clauses in test_unhandled_text_stays_local, test_refused_row_never_sent, test_failed_sync_changes_nothing, and test_sync_window_counts_attempts in t/verb/issue.t in 3b559339
- [x] F20: Update test_verb_token_selects_one_suite in lib/docs/verbs/test.md to state verb suite plus core files in 3b559339
