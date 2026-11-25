# 🗺️ Plan P-213: Pickup Grammar
* **Created:** 2026-11-23 | **Last Refined:** 2026-11-24
* **Target Issue / Milestone:** none
* **Plan ID:** P-213
* **Changelog:** Changed: every pickup command reads the grammar and answers through the result renderer: the file a keyword, title and description last; pickup commit subjects name their event
* **Commit Mode:** microcommits
* **Changelog Mode:** plan
* **Status:** ✅ Done
* **Base:** `52e8aa77` (feature/cli-grammar-standardization)
* **Worktree:** .workspace/P213 (plan/P213-pickup-grammar)
* **Group:** P-204
* **Commits:** `37e10df4`
<!-- AAPP-PROTOCOL:START v0.9.0 -->
<!-- AAPP-PROTOCOL:END -->

---

## 1. Context & Architectural Goal
Today:
- `pickup add "<title>" "<file>" "<description>"` and `pickup edit "<key>" "<new title>" "<file>" "<description>"` hold the optional file between two texts;
- `pickup draft "<key>" issue <sev> <type>` checks severity and type with its own copies of the lists;
- pickup commits are subjected `plan(refine): pickup …`.

**Goal:** every pickup command follows P-204 §2. Each declares its spec, reads through `AAPP::Util::args_read` and returns its result to the renderer (P-156), and its commits name their event.

---

## 2. Technical Blueprint

### 2.1 Command forms
In the help notation of P-204 §2.

| Today | After |
| :--- | :--- |
| `pickup add "<title>" "<file>" "<description>"` | `pickup add [ file <path> ] "<title>" "<description>"` |
| `pickup add stdin [json]` | `pickup add stdin` |
| `pickup edit "<key>" "<new title>" "<file>" "<description>"` | `pickup edit <key> [ file <path> ] "<title>" "<description>"` |
| `pickup draft "<key>" [plan <slug> \| issue <sev> <type>]` | `pickup draft <key> [ plan <slug> \| issue <sev> <type> ]` |
| `pickup delete "<key>"` | `pickup delete <key>` |
| `pickup [list [<n> \| all] [category <cat>] [older-than <N>d] [sort age] [json]]` | `pickup [ list [ <n> \| all ] [ category <cat> ] [ older-than <N>d ] [ sort age ] ]` |
| `pickup categories [json]` | `pickup categories` |
| `pickup commit "<msg>"` | unchanged form |

- `<key>` is the idea's title or its fingerprint-guarded index, as today: a target, not a text.
- The two trailing texts are the title, then the description; the file is optional, as today.
- `json` is the trailing flag, so `list`, `categories`, `edit` and `add stdin` lose their own `json` checks; their documents stay as `docs/reference/08-output-json.md` describes them.
- `draft … issue <sev> <type>` checks both through `AAPP::Util::snake_word` with `ISSUE_SEVERITIES` and `aapp.issueTypes` (P-156, P-210), as `issue log` does; the type is stored in uppercase. `Draft.pm`'s reading of `@AAPP::Runner::Issue::Log::SEVERITIES` and its type regex leave.

### 2.2 Commit subjects
`pickup(add): …`, `pickup(edit): …`, `pickup(delete): …`, `pickup(draft): …`, `pickup(commit): …` replace `plan(refine): pickup …` (the `<noun>(<event>):` rule).

### 2.3 The result
- `add`, `edit`, `delete` and `draft` return the idea they touched (and, for `draft`, the plan or issue it made).
- `list` and `categories` keep their documents.
- `commit` returns the commit's hash.

### 🔄 Migration & Compatibility Strategy
- **Compatibility Mode**: `Clean Break`.
- **Fallback Inventory**: `None (Clean Break)`: the positional file and `Draft.pm`'s own lists leave the kit.

---

## 🔨 3. Implementation Steps & Execution Checklist
Order: step 2 of P-204, beside P-205. Every test of `t/verb/pickup.t` adds its ideas with the file as the middle text, so each is altered to `add [ file <path> ] "<title>" "<description>"`.

### 🧪 Required Tests (Failure & Boundary Assertions)
> Test assertions that must fail before implementation and pass upon completion. Format: `path::test_name -> asserts <condition>`

Task 1.1, `pickup add`:
- [x] `t/verb/pickup.t::test_add_file_keyword_texts_last` -> `file <path>` before title and description; three texts are refused; the subject is `pickup(add): …`
- [x] `t/verb/pickup.t::test_add_cli_and_stdin` -> altered: `add "CLI Title" "CLI Description"` writes an empty file cell; `add stdin` as before; a duplicate title still refused

Task 1.2, `pickup edit`:
- [x] `t/verb/pickup.t::test_edit_key_file_texts_last` -> `<key>`, then `file`, then title and description; the subject is `pickup(edit): …`
- [x] `t/verb/pickup.t::test_edit_and_delete` -> altered: `add file note.md …`, then `edit "Editable Idea" "Renamed Idea" "New description"` keeps `note.md`; delete as before
- [x] `t/verb/pickup.t::test_fingerprint_guard` -> altered: `edit 1 "Hacked Title" "Desc"` still refused on a fingerprint mismatch

Task 1.3, `pickup draft`:
- [x] `t/verb/pickup.t::test_draft_issue_fields_from_lists` -> `issue high core` makes an issue with `High` and `CORE`; a type off `aapp.issueTypes` is refused before any write
- [x] `t/verb/pickup.t::test_draft_subject` -> the subject is `pickup(draft): …`
- [x] `t/verb/pickup.t::test_draft_promotion_to_plan` -> altered: the idea added without a file
- [x] `t/verb/pickup.t::test_draft_promotion_to_issue` -> altered: the idea added with `file parser.pl`; `issue High CORE` as before

Task 1.4, `pickup delete`:
- [x] `t/verb/pickup.t::test_delete_subject` -> the subject is `pickup(delete): …`

Task 1.5, `pickup list`:
- [x] `t/verb/pickup.t::test_list_empty_and_populated` -> altered: the idea added with `file note.md`; `list` and `list json` as before

Task 1.6, `pickup categories`:
- [x] `t/verb/pickup.t::test_categories_discovery` -> altered: the idea added with `file sort/database/db.md`; `categories` and `categories json` as before

Task 1.7, `pickup commit`:
- [x] `t/verb/pickup.t::test_commit_subject` -> the subject is `pickup(commit): …`

### Phase 1: The commands, one task each
- [x] Task 1.1: `pickup add`, with `file` and `stdin`. Tests: Required Tests, Task 1.1.
- [x] Task 1.2: `pickup edit`. Tests: Required Tests, Task 1.2.
- [x] Task 1.3: `pickup draft`, the issue fields through `snake_word`. Tests: Required Tests, Task 1.3.
- [x] Task 1.4: `pickup delete`. Tests: Required Tests, Task 1.4.
- [x] Task 1.5: `pickup list`. Tests: Required Tests, Task 1.5. Checked unchanged: `t/core/output_json.t::test_pickup_objects`, the pickup tests of `t/verb/status.t` (fixtures written as text), the parser tests of `t/core/pickup.t`.
- [x] Task 1.6: `pickup categories`. Tests: Required Tests, Task 1.6. Checked unchanged: `t/core/pickup.t::test_category_discovery`.
- [x] Task 1.7: `pickup commit`. Tests: Required Tests, Task 1.7. Checked unchanged: `t/verb/pickup.t::test_pickup_commit_validation`.

### Phase 2: Contracts and documentation
- [x] Task 2.1: Contract `lib/docs/verbs/pickup.md`, each form in the help notation; `CHEATSHEET.md`.
- [ ] Task 2.2: The user pages this plan's change touches (P-204 §2): `docs/reference/02-cli-commands-and-verbs.md`, `docs/reference/08-output-json.md`; each re-checked against the code at refine.
- [x] Task 2.3: Nothing in `ARCHITECTURE.md` or `.agents/CODEMAP.md`: P-204's `## Architecture & Codemap` holds the changes.

### Phase 3: Verification
- [x] Task 3.1: Full suite (`aapp test strict quiet`); log every finding outside the Target Files as an issue (`aapp issue log`).

---

## 💥 4. Blast Radius & System Boundaries

### 📂 Target Files (Modifications & Additions)
> **Rule for Execution Agent:** You are strictly forbidden from modifying any files outside of this explicit list without prior human approval.
>
> **Authoring rule:** the **first** `backticked path` on a line is the target. Everything after it is prose.
- [ ] `lib/AAPP/Runner/Pickup.pm` -> The pickup words.
- [ ] `lib/AAPP/Runner/Pickup/Add.pm` -> Form, subject, result.
- [ ] `lib/AAPP/Runner/Pickup/Edit.pm` -> Form, subject, result; its `json` check leaves.
- [ ] `lib/AAPP/Runner/Pickup/Draft.pm` -> The issue fields through `snake_word`; subject, result.
- [ ] `lib/AAPP/Runner/Pickup/Delete.pm` -> Subject, result.
- [ ] `lib/AAPP/Runner/Pickup/List.pm` -> Spec, result.
- [ ] `lib/AAPP/Runner/Pickup/Categories.pm` -> Spec, result.
- [ ] `lib/AAPP/Runner/Pickup/Commit.pm` -> Subject, result.
- [ ] `lib/docs/verbs/pickup.md` -> The forms and subjects.
- [ ] `t/verb/pickup.t` -> The forms and subjects.
- [ ] `CHEATSHEET.md` -> The forms.
- [ ] `docs/reference/02-cli-commands-and-verbs.md` -> The pickup forms.
- [ ] `docs/reference/08-output-json.md` -> The pickup documents.
- [x] `lib/AAPP/Config.pm` -> R10 (by P-213)
- [x] `lib/docs/core/config.md` -> R11 (by P-213)
- [x] `t/core/config.t` -> R12 (by P-213)

### 🧪 Required Test Files
> Test files that must prove this plan's failure cases. Frozen with the blast radius.
- `t/verb/pickup.t`

### 🛑 Out of Bounds (Do Not Touch)
- [ ] `lib/AAPP/Hooks/WriteGuard.pm` -> Unchanged.

### Amendments
- **DEV-1** 2026-11-25 · `lib/AAPP/Runner/Pickup/List.pm` · pickup list keeps its substring search as the keyword [ search <text> [ search <text> ]... ] (optional-plus); free words are refused by the allow-list
- **DEV-2** 2026-11-25 · `lib/AAPP/Runner/Pickup/Draft.pm` · draft … issue <sev> <type> checks both by AAPP::Util::allow_list (exact, no case folding; group R5–R9): severity against ISSUE_SEVERITIES, type against aapp.issueTypes in the list's own letters, not uppercased
- **DEV-3** 2026-11-25 · `docs/reference/08-output-json.md` · the pickup documents in 08-output-json.md and their fixture go to P-220 (Task 4.2): the test file is declared by other members, so P-213 cannot request it
- R10 2026-11-25 · `lib/AAPP/Config.pm` · issue_types: the aapp.issueTypes reader (default DEFAULT_ISSUE_TYPES, each word a snake word), for every module (by P-213, landed `37e10df4`)
- R11 2026-11-25 · `lib/docs/core/config.md` · issue_types: the aapp.issueTypes reader (default DEFAULT_ISSUE_TYPES, each word a snake word), for every module (by P-213, landed `37e10df4`)
- R12 2026-11-25 · `t/core/config.t` · issue_types: the aapp.issueTypes reader (default DEFAULT_ISSUE_TYPES, each word a snake word), for every module (by P-213, landed `37e10df4`)

---

## ❓ 5. Open Questions (Optional / Gate)
*(None — design is fully specified)*

---

## 📦 6. Change Log & Refinement History
* **2026-11-25:** Plan implementation completed and archived to done/.
* **2026-11-25:** Plan frozen and activated into ⚡ In Development via freeze-start.
* **2026-11-25:** Test inventory: the eight tests of `t/verb/pickup.t` altered to the `file` keyword, six new ones, in §3 Required Tests by task; the tests kept green named per task; `t/verb/pickup.t` in §4.
* **2026-11-24:** Aligned with P-204 §2: every pickup command one task each, through `args_read` and the result renderer; `draft … issue <sev> <type>` stays positional, checked by `snake_word`; `json` the trailing flag; the help notation.
* **2026-11-23:** The user documentation its change touches is this plan's own work: the pages join the Target Files, with a task (P-204 §2).
* **2026-11-23:** Cut from P-156 (Argument Order) for group P-204; command forms agreed in chat; the test inventory follows at refine, once the members before it have landed.
