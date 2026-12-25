# 🗺️ Plan P-236: Json Output Conformance
* **Created:** 2026-12-25
* **Last Refined:** 2026-12-25
* **Target Issue:** #318
* **Plan ID:** P-236
* **Changelog:** Fixed: JSON output conformance across error messages, `ai status`, `offline status`, `hooks list`, `plan status`, `plan active`, and `docs/reference/08-output-json.md`
* **Commit Mode:** microcommits
* **Changelog Mode:** plan
* **Status:** 🟣 Under Review
* **Also Closes:** #319, #320, #321, #322, #323, #324
* **Base:** none
* **Commits:** none
<!-- AAPP-PROTOCOL:START v0.9.0 -->
<!-- AAPP-PROTOCOL:END -->

---

## 1. Context & Architectural Goal
A read-only audit of all `aapp` view/status/list/inspect commands confirmed that stdout is strictly valid JSON across the CLI, using the trailing `json` token and shared `AAPP::Runner::render()`. However, several commands diverge from `docs/reference/08-output-json.md` in error-message sanitization, JSON field types, emoji prefixes, in-repo absolute paths, command names, key ordering, and documentation.

This plan brings all seven findings (`#318`–`#324`) into conformance with `docs/reference/08-output-json.md` in one cohesive pass, keeping the existing external-path behavior for `hooks list` (`samples.dir`) and `plugins list` (`skills`, `samples.dir`) since hooks and plugins may legitimately reside outside the repository.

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
5. **`#322` — Match `aapp status json` in `aapp plan status <id> json` (`lib/AAPP/Runner/Plan/Status.pm`)**
   - Emit `status` as the registry slug (`AAPP::Config::plan_status_slug($pf)`) and `status_label` as the plain label without emoji (matching `aapp status json` in `docs/reference/08-output-json.md`).
   - Strip leading emoji prefixes from `title` in the JSON payload (keep emojis in the human terminal view).
6. **`#323` — Repo-relative paths in `plan status <id>` and `plan active` (`lib/AAPP/Runner/Plan/Status.pm`, `lib/AAPP/Runner/Plan/Active.pm`)**
   - Convert in-repo `file` (`plan status <id>`) and `buffer` (`plan active`) fields to repository-relative paths in JSON output (keeping human view unchanged).
7. **`#324` — Reference doc updates (`docs/reference/08-output-json.md`)**
   - Add `corrections` to the `aapp status json` summary line (~line 498).
   - Clarify under the path rule (~line 23) that `hooks list` (`samples.dir`) and `plugins list` (`skills`, `samples.dir`) may return absolute paths when those directories live outside the repository.

### 🔄 Migration & Compatibility Strategy
- **Compatibility Mode**: `Clean Break` (Default)
- **Fallback Inventory**: `None (Clean Break)`

---

## 🔨 3. Implementation Steps & Execution Checklist
*Phased progression checklist. Mark tasks completed (`[x]`) as you progress so any interrupted or resumed session knows exactly where to pick up.*

### Phase 1: Shared Helper & Error Formatting
- [ ] Task 1.1: Fix `AAPP::JSON::plain()` so leading `<` is preserved in `error.message` (`#318`).

### Phase 2: Command JSON Payloads
- [ ] Task 2.1: Fix `subject_max_len`, `ai_notes`, and `credits` JSON types in `lib/AAPP/Runner/Ai/Status.pm` (`#319`).
- [ ] Task 2.2: Fix `mounted` boolean, `command` string, and key order in `lib/AAPP/Runner/Offline.pm` (`#320`).
- [ ] Task 2.3: Coerce `hooks[].timeout` to a number in `lib/AAPP/Hook.pm` (`hook_list()`, `#321`).
- [ ] Task 2.4: Emit `status` (slug) + `status_label` (plain text) and strip emoji from `title` in `aapp plan status <id> json` (`#322`).
- [ ] Task 2.5: Normalize `file` and `buffer` to repo-relative paths in `lib/AAPP/Runner/Plan/Status.pm` and `lib/AAPP/Runner/Plan/Active.pm` (`#323`).

### Phase 3: Verification & Documentation
- [ ] Task 3.1: Update `docs/reference/08-output-json.md` (add `offline status`, add `corrections` to `status` summary line, document external-path exception for `hooks list` and `plugins list`) and align `lib/docs/verbs/offline.md` (`#320`, `#324`).
- [ ] Task 3.2: Run automated test suites and update any JSON contract assertions impacted by the corrected types, relative paths, and stripped emojis.
- [ ] Task 3.3: Verify `aapp status json`, `aapp ai status json`, `aapp offline status json`, `aapp hooks list json`, `aapp plan status <id> json`, `aapp plan active json`, and missing-arg error messages via `python3 -m json.tool`.
- [ ] Task 3.4: Log every finding outside the Target Files as an issue (`aapp issue log`); none stays in chat only.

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
- [ ] `lib/AAPP/Runner/Plan/Status.pm` -> Emit `status` slug + `status_label`, strip emoji from `title`, and emit repo-relative `file` (`#322`, `#323`).
- [ ] `lib/AAPP/Runner/Plan/Active.pm` -> Emit repo-relative `buffer` (`#323`).
- [ ] `docs/reference/08-output-json.md` -> Document `offline status`, add `corrections` to `status` summary, and note external-path exception for `hooks list` and `plugins list` (`#320`, `#324`).

### 🛑 Out of Bounds (Do Not Touch)
- [ ] `lib/AAPP/Runner/Plugins.pm` -> External plugin/skills paths remain absolute by design.
- [ ] `lib/AAPP/Runner/Hooks.pm` -> External `samples.dir` remains absolute by design.

---

## ❓ 5. Open Questions (Optional / Gate)
*Use this section ONLY for genuine, unresolved decisions requiring human input. If the design is fully determined, write `*(None — design is fully specified)*`.*
*Do NOT populate with already-decided choices or answer questions yourself.*
* [ ] **Question 1:** Which of these candidate test files should be added to Target Files before freeze if they assert old JSON shapes/types: `t/verb/ai.t`, `t/verb/offline.t`, `t/verb/hooks.t`, `t/verb/plan/status.t`, `t/verb/plan.t`, `t/core/hooks.t`, `t/core/runner.t`, `t/core/ai_attribution.t`?

---

## 📦 6. Change Log & Refinement History
*Tracks how the plan evolved across sessions.*
* **2026-12-25:** Plan initialized from `#318` with `#319`–`#324` attached via `Also Closes`.
* **2026-12-25:** Authored initial blueprint, target files, and open questions from the read-only JSON output audit.
* **2026-12-25:** Resolved Q1: `aapp plan status <id> json` emits `status` (slug) + `status_label` (plain text) to match `aapp status json`.
* **2026-12-25:** Replaced `lib/AAPP/Runner/Hooks/List.pm` with `lib/AAPP/Hook.pm` (where `hook_list()` serializes `timeout`) and narrowed remaining open question to candidate `t/` test files.

