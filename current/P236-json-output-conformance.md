# 🗺️ Plan P-236: Json Output Conformance
* **Created:** 2026-12-25
* **Last Refined:** 2026-12-25
* **Target Issue:** #318
* **Plan ID:** P-236
* **Changelog:** Fixed: JSON output conformance across error messages, `ai status`, `offline status`, `hooks list`, `plan active`, and `docs/reference/08-output-json.md`
* **Commit Mode:** microcommits
* **Changelog Mode:** plan
* **Status:** ⚡ In Development
* **Also Closes:** #319, #320, #321, #323, #324
* **Base:** `9dbcca76` (develop)
* **Worktree:** .workspace/P236 (plan/P236-json-output-conformance)
* **Commits:** `0f1455fa`, `df53c5de`, `2eef6f7f`, `cbffa3e2`, `a49df9d9`, `55f95aad`, `25e3678b`, `ed3c212a`, `d90db847`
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
A read-only audit of all `aapp` view/status/list/inspect commands confirmed that stdout is strictly valid JSON across the CLI, using the trailing `json` token and shared `AAPP::Runner::render()`. However, several commands diverge from `docs/reference/08-output-json.md` in error-message sanitization, JSON field types, emoji prefixes, in-repo absolute paths, command names, key ordering, and documentation.

This plan brings findings `#318`–`#321`, `#323` (`plan active` `buffer`), and `#324` into conformance with `docs/reference/08-output-json.md` in one cohesive pass, keeping the existing external-path behavior for `hooks list` (`samples.dir`) and `plugins list` (`skills`, `samples.dir`) since hooks and plugins may legitimately reside outside the repository. `#322` (`status` slug + `status_label`, emoji stripped from `title`) and the `file` half of `#323` moved to `P-165` so the two plans do not collide on `lib/AAPP/Runner/Plan/Status.pm`. Sequencing order: `P-229` → `P-165` → `P-236`.

---

## 2. Technical Blueprint
1. **`#318` — Preserve `<` in `AAPP::JSON::plain()` (`lib/AAPP/JSON.pm`, `lib/AAPP/Util.pm`)**
   - `AAPP::JSON::plain()` (`lib/AAPP/JSON.pm`) runs `$text =~ s/^[^\]\[A-Za-z0-9(#`.]+//;` which strips leading `<` from `AAPP::Util::args_read()` error messages (e.g. `<id> is missing` → `id> is missing`).
   - Add `<` to the kept leading character class in `plain()`.
2. **`#319` — Numeric/boolean types in `aapp ai status json` (`lib/AAPP/Runner/Ai/Status.pm`)**
   - `subject_max_len` is currently serialized as a string (`"72"`) rather than a number (`72`), and `ai_notes`/`credits` as strings (`"false"`/`"true"`) rather than JSON booleans (`false`/`true`).
   - Ensure `subject_max_len` is emitted as an integer (`$max + 0`) and `ai_notes`/`credits` as `AAPP::JSON` booleans in the JSON payload while keeping the human status view readable.
3. **`#320` — `aapp offline status json` conformance (`lib/AAPP/Runner/Offline.pm`, `lib/docs/verbs/offline.md`, `docs/reference/08-output-json.md`)**
   - Emit `mounted` as a JSON boolean (`false`/`true`) instead of integer `0`/`1`.
   - Report `command` as `"offline status"` (instead of `"offline"`), emit keys in verb-doc order (`word`, `mounted`, `mode`, `staged`), and document `offline status` in `docs/reference/08-output-json.md`.
4. **`#321` — Numeric `timeout` in `aapp hooks list json` (`lib/AAPP/Hook.pm`)**
   - `hook_list()` splits registry lines (`split(/\t/, $line)`) and passes `$timeout` straight into `AAPP::JSON::set_key()` as a string (e.g. `"900"`), inconsistent with `aapp hooks hash json` (`10`). Coerce it to a number (`+ 0`).
5. **`#323` — Repo-relative path in `plan active` (`lib/AAPP/Runner/Plan/Active.pm`)**
   - Convert in-repo `buffer` (`plan active`) to a repository-relative path in JSON output (keeping human view unchanged). The `file` half of `#323` (`plan status <id>`) and `#322` are handled in `P-165`.
6. **`#324` — Reference doc updates (`docs/reference/08-output-json.md`)**
   - Add `corrections` to the `aapp status json` summary line (~line 498).
   - Clarify under the path rule (~line 23) that `hooks list` (`samples.dir`) and `plugins list` (`skills`, `samples.dir`) may return absolute paths when those directories live outside the repository.
7. **Sweep of every `json` view**
   - Every form that takes `json` (the ingress lines of `lib/docs/verbs/*.md`) runs in a kit sandbox once, P-165's `plan status` / `plan list` and P-240's `issue list queue` included.
   - Each document is checked against `docs/reference/08-output-json.md`: it parses, its fields and key order match the page, numbers and booleans are typed, in-repo paths are repo-relative, labels carry no emoji.
   - A gap in this plan's Target Files is fixed here; any other gap is logged as an issue (Task 3.6).
8. **Field tables for the new listings**
   - `plan status`, `plan list`, `plan list queue` and `issue list queue` are documented as prose today; each gets its `### \`<command>\`` field table in `08-output-json.md`, with a table per nested object (`plan status` sections, lanes, levels, blockers).
   - `t/core/output_json.t` builds a fixture object for each, so `test_fields_match_reference` checks their keys and order against the tables and fails on a table it never sees.
9. **One error, one place (`lib/AAPP/Runner.pm`)**
   - Under `json` a failed run prints the error document on stdout only; `AAPP::Runner::render` no longer repeats its message on stderr. Step and progress lines stay on stderr.
   - `08-output-json.md` (Stream rule), `runner.md`, `output_json.md`, `status.md` and `issue.md` drop the stderr copy; `runner.t`, `output_json.t` and `status.t` assert stderr holds no copy of the message.
10. **Plan resolver messages (`lib/AAPP/Plan.pm`)**
    - A numeric query above the last id drafted (`aapp.planId` holds the next): `No plan P-500: the last plan drafted is P-240.`
    - A query in the id range, a slug or a file name found nowhere: `No plan P-225 in current/, done/, aborted/ or the release ledgers.` (the scopes searched, by the query's scope).
    - No message lists plan files, and none carries the `Plan resolver:` prefix; a missing plan name for `freeze` and `done` names the command and the scope only.
    - `AAPP::JSON::error_document` takes the result's rc: `RETURN_NOT_FOUND` gives `error.code` `not-found`, documented with the other codes.
11. **Number types found by the sweep**
    - `plan status json`: `commits.count` a number when the plan has no commits (`lib/AAPP/Runner/Plan/Status.pm`).
    - `plugins list json`: `kit[].counter_value` a number (`lib/AAPP/Runner/Plugins/List.pm`).

### 🔄 Migration & Compatibility Strategy
- **Compatibility Mode**: `Clean Break` (Default)
- **Fallback Inventory**: `None (Clean Break)`

---

## 🔨 3. Implementation Steps & Execution Checklist
*Phased progression checklist. Mark tasks completed (`[x]`) as you progress so any interrupted or resumed session knows exactly where to pick up.*

### Phase 1: Shared Helper & Error Formatting
- [x] Task 1.1: Fix `AAPP::JSON::plain()` so leading `<` is preserved in `error.message` (`#318`).

### Phase 2: Command JSON Payloads
- [x] Task 2.1: Fix `subject_max_len`, `ai_notes`, and `credits` JSON types in `lib/AAPP/Runner/Ai/Status.pm` (`#319`).
- [x] Task 2.2: Fix `mounted` boolean, `command` string, and key order in `lib/AAPP/Runner/Offline.pm` (`#320`).
- [ ] Task 2.3: Coerce `hooks[].timeout` to a number in `lib/AAPP/Hook.pm` (`hook_list()`, `#321`).
- [x] Task 2.4: Normalize `buffer` to a repo-relative path in `lib/AAPP/Runner/Plan/Active.pm` (`#323`).
- [x] Task 2.5: No stderr copy of the error under `json` (§2.9); `test_render_failure_error_document`, `test_failure_is_error_document`, `test_short_json_refused` updated; contract lines.
- [x] Task 2.6: Resolver messages and the `not-found` code (§2.10); `plan_resolver.t` cases for an id above the counter, an id in range, a slug; `plan/status.t` `not-found` json; contract lines.
- [x] Task 2.7: `commits.count` and `counter_value` numbers (§2.11); assertions in `plan/status.t` and `plugins.t`.

### Phase 3: Verification & Documentation
- [x] Task 3.1: Update `docs/reference/08-output-json.md` (add `offline status`, add `corrections` to `status` summary line, document external-path exception for `hooks list` and `plugins list`) and align `lib/docs/verbs/offline.md` (`#320`, `#324`).
- [x] Task 3.2: Run automated test suites and update any JSON contract assertions impacted by the corrected types, relative paths, and stripped emojis.
- [ ] Task 3.3: Verify `aapp status json`, `aapp ai status json`, `aapp offline status json`, `aapp hooks list json`, `aapp plan active json`, and missing-arg error messages via `python3 -m json.tool`.
- [x] Task 3.4: Sweep every `json` view against `08-output-json.md` (§2.7).
- [x] Task 3.5: Field tables for `plan status`, `plan list`, `plan list queue` and `issue list queue`, checked by `output_json.t` fixtures (§2.8).
- [x] Task 3.6: Log every finding outside the Target Files as an issue (`aapp issue log`); none stays in chat only.

---

## 💥 4. Blast Radius & System Boundaries
*Defines exactly what files may be modified or created. Serves as a strict boundary wall for execution.*

### 📂 Target Files (Modifications & Additions)
> **Rule for Execution Agent:** You are strictly forbidden from modifying any files outside of this explicit list without prior human approval.
>
> **Authoring rule:** the **first** `backticked path` on a line is the target. Everything after it is prose — the pre-commit hook ignores it, so naming another file in a description does *not* grant access to it. To add a second file, give it its own line. (`NEW FILE` and similar markers are skipped, so the path after them is used.)
- [ ] `lib/AAPP/JSON.pm` -> Preserve leading `<` in `plain()` (`#318`).
- [ ] `lib/AAPP/Util.pm` -> Review `args_read()` error formatting alongside `plain()` if needed (`#318`).
- [ ] `lib/AAPP/Runner/Ai/Status.pm` -> Emit `subject_max_len` as number and `ai_notes`/`credits` as booleans (`#319`).
- [ ] `lib/AAPP/Runner/Offline.pm` -> Emit boolean `mounted`, `command: "offline status"`, and doc-order keys (`#320`).
- [ ] `lib/docs/verbs/offline.md` -> Align `offline status` verb documentation (`#320`).
- [ ] `lib/AAPP/Hook.pm` -> Coerce `hooks[].timeout` to a number in `hook_list()` (`#321`).
- [ ] `lib/AAPP/Runner/Plan/Active.pm` -> Emit repo-relative `buffer` (`#323`).
- [ ] `docs/reference/08-output-json.md` -> Document `offline status`, add `corrections` to `status` summary, and note external-path exception for `hooks list` and `plugins list` (`#320`, `#324`); field tables for `plan status`, `plan list`, `plan list queue` and `issue list queue` (§2.8).
- [ ] `t/core/output_json.t` -> Covers the new `offline status` table and the tables of §2.8: the test keeps the page equal to the code and fails on a documented table it never sees (`#320`, `#324`).
- [ ] `t/verb/offline.t` -> `offline status json`: boolean `mounted`, `command` `"offline status"`, key order (`#320`).
- [ ] `t/verb/hooks.t` -> `hooks list json` `timeout` is a number; today's joined-text check passes for a string too (`#321`).
- [ ] `t/verb/ai.t` -> `ai status json` types: `subject_max_len` a number, `ai_notes` and `credits` booleans (`#319`).
- [ ] `lib/AAPP/Runner.pm` -> No stderr copy of the error under `json` (§2.9).
- [ ] `lib/docs/core/runner.md` -> The render contract without the stderr copy.
- [ ] `t/core/runner.t` -> `test_render_failure_error_document`: stdout the document, stderr no copy.
- [ ] `lib/docs/core/output_json.md` -> Contract lines of §2.8–§2.10.
- [ ] `lib/docs/verbs/status.md` -> `short json` refusal without the stderr copy.
- [ ] `t/verb/status.t` -> `test_short_json_refused`.
- [ ] `lib/docs/verbs/issue.md` -> `list … json` failure without the stderr copy.
- [ ] `lib/AAPP/Plan.pm` -> Resolver messages: id above the counter, not found, no file list (§2.10).
- [ ] `lib/docs/core/plan_resolver.md` -> Contract lines of the new messages.
- [ ] `t/core/plan_resolver.t` -> Cases: id above the counter, id in range, slug.
- [ ] `lib/AAPP/Runner/Plan/Status.pm` -> `commits.count` a number (§2.11).
- [ ] `lib/docs/verbs/plan.md` -> Contract lines of the `plan/status.t` cases.
- [ ] `t/verb/plan/status.t` -> `not-found` json for an unknown plan; `commits.count` a number.
- [ ] `lib/AAPP/Runner/Plugins/List.pm` -> `counter_value` a number (§2.11).
- [ ] `lib/docs/verbs/plugins.md` -> Contract line of the `plugins.t` case.
- [ ] `t/verb/plugins.t` -> `counter_value` a number.

### 🛑 Out of Bounds (Do Not Touch)
- [ ] `lib/AAPP/Runner/Plugins.pm` -> External plugin/skills paths remain absolute by design.
- [ ] `lib/AAPP/Runner/Hooks.pm` -> External `samples.dir` remains absolute by design.

### Amendments
- **R1** 2026-12-26 · P-236 · `lib/AAPP/Runner/Ai.pm` · settings() is the one reader of ai_notes and credits for every ai json document: it gives them as booleans (#319) — committed
- **R2** 2026-12-26 · P-236 · `t/verb/plan/commit.t` · test_plan_commit_refusals matches the resolver's old 'not found' wording; it reads 'No plan' (§2.10) — committed
- **R3** 2026-12-26 · P-236 · `t/verb/plan/abort.t` · test_abort_refuses_archived_plan matches the resolver's old 'not found' wording; it reads 'No plan' (§2.10) — committed
- **R4** 2026-12-26 · P-236 · `t/actions/E0.pm` · A002 calls plan status json on a plan with no commits, for the commits.count 0 check — committed
- **DEV-1** 2026-12-26 · `t/verb/hooks.t` · timeout number assertion not added: Hooks.pm (Out of Bounds) view stringifies it; #331

---

## ❓ 5. Open Questions (Optional / Gate)
*Use this section ONLY for genuine, unresolved decisions requiring human input. If the design is fully determined, write `*(None — design is fully specified)*`.*
*Do NOT populate with already-decided choices or answer questions yourself.*
*(None — design is fully specified)*

---

## 📦 6. Change Log & Refinement History
* **2026-12-26:** Plan frozen and activated into ⚡ In Development via freeze-start.
*Tracks how the plan evolved across sessions.*
* **2026-12-25:** Plan initialized from `#318` with `#319`–`#324` attached via `Also Closes`.
* **2026-12-25:** Authored initial blueprint, target files, and open questions from the read-only JSON output audit.
* **2026-12-25:** Resolved Q1: `aapp plan status <id> json` emits `status` (slug) + `status_label` (plain text) to match `aapp status json`.
* **2026-12-25:** Replaced `lib/AAPP/Runner/Hooks/List.pm` with `lib/AAPP/Hook.pm` (where `hook_list()` serializes `timeout`) and narrowed remaining open question to candidate `t/` test files.
* **2026-12-25:** Moved `#322` and `plan status` repo-relative `file` (half of `#323`) to `P-165`, removing `lib/AAPP/Runner/Plan/Status.pm` from Target Files; sequencing order `P-229` → `P-165` → `P-236`.
* **2026-12-25:** Resolved Q1 from the code: `t/core/output_json.t`, `t/verb/offline.t`, `t/verb/hooks.t`, `t/verb/ai.t` join Target Files; `t/core/aapp_lib.t` tests the `subject_max_len` function, not the JSON, and stays out. `P-237` shares `lib/AAPP/Runner/Offline.pm` and `t/verb/offline.t` and follows this plan.
* **2026-12-26:** Added the sweep of every `json` view (§2.7, Task 3.4); runs after `P-240`.
* **2026-12-26:** Added field tables for `plan status`, `plan list`, `plan list queue` and `issue list queue` (§2.8, Task 3.5).
* **2026-12-26:** Sweep findings added: one error place under `json` (§2.9), resolver messages with the id check and `not-found` (§2.10), number types (§2.11); Tasks 2.5–2.7.

