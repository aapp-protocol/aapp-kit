# 🗺️ Plan P-156: Argument Order
* **Created:** 2026-11-12 | **Last Refined:** 2026-11-24
* **Target Issue / Milestone:** none
* **Plan ID:** P-156
* **Changelog:** Changed: one argument reader for every command: action, target, keyword pairs and bare tokens, free text last
* **Commit Mode:** microcommits
* **Changelog Mode:** plan
* **Status:** 🟣 Under Review
* **Base:** none
* **Group:** P-204
* **Commits:** none
<!-- AAPP-PROTOCOL:START v0.9.0 -->
<!-- AAPP-PROTOCOL:END -->

---

## 1. Context & Architectural Goal
Every runner in `lib/AAPP/Runner/` reads its own arguments, each in its own way, so the grammar of P-204 §2 (`aapp <noun> <action> <target> [<keyword> <value>]… ["free text"]`) is a convention each runner may break: a free text in the middle, a keyword mistaken for text, an unknown token taken as a reason.

**Goal:** one argument reader, `AAPP::Util::args_read`, that every command of group P-204 reads its arguments through. It is first in the group: P-205, P-208, P-153, P-206 and the plans cut from this one (P-210 to P-214) use it for every command they add or change.

---

## 2. Technical Blueprint

### 2.1 `AAPP::Util::args_read($spec, @args)`
- **The spec**, declared at the top of each runner: the command's usage/synopsis string, the keywords that take a value (`file`, `branch`, `note`, `sev`, …; repeatable or once; required or optional; whether empty `""` is allowed), the bare tokens (`force`, `json`, `'land now'` as a space-separated multi-word token, …), and the number of trailing texts (0, 1 or 2; optional or required).
- **The reading**, after the runner took its action and target: keyword pairs and bare tokens in any order, then the trailing texts. Multi-word bare tokens are matched by longest-match lookahead before single-word tokens or trailing text. A keyword consumes the next argument unconditionally (quoted text included, so `note "force"` holds `"force"` without treating it as a bare token or trailing text).
- **Refusals**, each before any write, printing `[ ERROR ]` via `AAPP::Logger::print_msg` naming the command's usage from `$spec`: an unknown token, a keyword without its value (or empty `""` unless allowed), a keyword given twice that is not repeatable, a required keyword missing, a text that is not last (a known keyword or token after it), too many or too few trailing texts.
- **The answer**: returns `(RETURN_OK, \%parsed)` on success (hash of keywords with list refs for repeatable ones, bare tokens set, and trailing texts in order) or `(RETURN_FAIL, undef)` on refusal.
- One implementation in `AAPP::Util`, beside `plan_number` and `plan_sort`; no runner keeps a parser of its own for the commands the group changes.

### 2.2 The grammar contract
`lib/docs/core/util.md` holds the reader's contract; P-204 §2 holds the grammar. The members' verb contracts name their forms.

### 🔄 Migration & Compatibility Strategy
- **Compatibility Mode**: `Clean Break`.
- **Fallback Inventory**: `None (Clean Break)`: a new function; the runners move to it with the member that changes them.

---

## 🔨 3. Implementation Steps & Execution Checklist

### Phase 1: The reader
- [ ] Task 1.1: `AAPP::Util::args_read` (§2.1), its spec form and its refusals.

### Phase 2: Contract and verification
- [ ] Task 2.1: Contract `lib/docs/core/util.md`; tests `t/core/util.t`:
  - `t/core/util.t::test_args_read_keywords_and_tokens` -> parses single/repeatable keyword pairs and bare tokens (including multi-word `'land now'`) in any order, plus 0/1/2 trailing texts last.
  - `t/core/util.t::test_args_read_keyword_value_quoting` -> a keyword value matching a token name (`note "force"`) stays a keyword value and is not read as a bare token.
  - `t/core/util.t::test_args_read_refusals` -> refuses unknown token, missing/empty keyword value, duplicate non-repeatable keyword, missing required keyword, text before keyword/token, and wrong trailing text count, printing `[ ERROR ]` with usage and returning `RETURN_FAIL`.
- [ ] Task 2.2: Nothing in `ARCHITECTURE.md` or `.agents/CODEMAP.md`: P-204's `## Architecture & Codemap` holds the reader.
- [ ] Task 2.3: Full suite (`aapp test strict quiet`); log every finding outside the Target Files as an issue.


### Phase 3: User documentation
- [ ] Task 3.1: The user pages this plan's change touches, in its own Target Files (P-204 §2): `docs/reference/02-cli-commands-and-verbs.md`; each re-checked against the code at refine.
---

## 💥 4. Blast Radius & System Boundaries

### 📂 Target Files (Modifications & Additions)
> **Rule for Execution Agent:** You are strictly forbidden from modifying any files outside of this explicit list without prior human approval.
>
> **Authoring rule:** the **first** `backticked path` on a line is the target. Everything after it is prose.
- [ ] `lib/AAPP/Util.pm` -> `args_read`.
- [ ] `NEW FILE` -> `lib/docs/core/util.md` -> Its contract.
- [ ] `NEW FILE` -> `t/core/util.t` -> Its tests.
- [ ] `docs/reference/02-cli-commands-and-verbs.md` -> The grammar every command follows and the refusals of the reader.

### 🛑 Out of Bounds (Do Not Touch)
- [ ] `lib/AAPP/Runner/` -> No runner changes here; each member moves its own commands to the reader.

---

## ❓ 5. Open Questions (Optional / Gate)
* [x] **Question 1 (Commands no member changes):** they keep their own parsing after the group (`AAPP::Sync::parse_args`, `AAPP::Tests::parse_args` among them); a later plan moves them to the reader. Decided 2026-11-23.

---

## 📦 6. Change Log & Refinement History
* **2026-11-24:** Design review refinements: dropped `lib/AAPP/Tests.pm` (already in `%LIBRARIES`), specified `args_read` return/error contract and multi-word token matching, and added §3 test inventory.
* **2026-11-23:** The user documentation its change touches is this plan's own work: the pages join the Target Files, with a task (P-204 §2).
* **2026-11-23:** Q1: the commands no member changes move to the reader in a later plan.
* **2026-11-23:** Cut down for group P-204: the shared argument reader only, first in the group; the command changes went to P-210 (issue lane), P-211 (commit), P-212 (pause), P-213 (pickup), P-214 (plan and review arguments, subjects).
* **2026-11-22:** File renamed from P156-cli-grammar-standardization.md to P156-argument-order.md.
* **2026-11-19:** Aligned with P-153: group joining (`plan join`/`leave`, `draft … group`, `restore … group`) leaves `aapp plan`; `GroupDoc.pm` is `lib/AAPP/Doc/Group.pm`.
* **2026-11-18:** §2.4 and Phase 5: plans commit subjects name the event that wrote them.
* **2026-11-12:** Initial blueprint authoring: codified kit-wide unified command grammar (`aapp <noun> <action> <target> [<keyword> <value>]... ["free text"]`), disambiguated `issue abort` from `withdraw`, established `pause hold`, and constructed the comparative command matrix.
