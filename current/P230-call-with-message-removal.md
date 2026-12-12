# 🗺️ Plan P-230: Call With Message Removal
* **Created:** 2026-12-12 | **Last Refined:** 2026-12-12
* **Target Issue / Milestone:** none
* **Plan ID:** P-230
* **Changelog:** Changed: the commands build their results from the values the engine functions return, no longer from their printed lines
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
While group P-204 moved each command to the result renderer, engine functions that print their own lines stayed as they were: `AAPP::Util::call_with_message` catches their output and rebuilds a message and notices from the `[ ERROR ]` and `[ <LEVEL> ]` text, and `AAPP::Runner::Plan::outcome` builds a result from that. A result built from parsed log text breaks silently when the Logger's format changes, and the kit keeps two output paths.

**Goal:** the engine functions return their message and data; every caller builds its result from them; `call_with_message` and `outcome` leave the kit. It stays 🟣 Under Review until its turn (P-204 §3, after P-220).

---

## 2. Technical Blueprint

### 2.1 The wrapped helpers return their message
- `AAPP::Util::call_with_message` leaves (P-205, DEV-1): it turns the `[ ERROR ]` text of a shared helper that prints its own refusal into a result's message. The helpers still wrapped return `(RETURN_FAIL, $message)` instead, and their callers take it; the modules they live in join the Target Files at this plan's turn.
- `AAPP::Runner::Commit::changelog_sync` stops printing (P-211): it prints its `[Commit]` lines (the entry written or updated, no declaration, no `CHANGELOG.md`) and returns `(rc, written)`. P-211 wraps it in `call_with_message`, because a group's `done` also calls it (`lib/AAPP/Plan.pm`, the `changelog_sync( $gf, $gid, $wt )` call) and `lib/AAPP/Plan.pm` is out of P-211's bounds. It returns its lines as notices instead; both callers, `AAPP::Runner::Commit` and `AAPP::Plan`, take them.

### 2.2 `outcome` leaves
- `AAPP::Runner::Plan::outcome` leaves with `call_with_message` (P-214): the `plan` and `review` runners wrap the engine functions that print their own lines (`start`, `freeze`, `done_steps`, `abort_plan`, `rename_plan` and the others) and take the first caught line as the message. Those functions return `(rc, message, data)` instead and the runners build the result from it; `outcome` and its wrapping leave. Tests unchanged: the `t/verb/plan/` and `t/verb/review.t` checks of each command's message and data.
- `AAPP::Runner::Issue::outcome` leaves with it: it calls `AAPP::Runner::Plan::outcome` for the issue runners (`log`, `commit`, `hotfix`, `branch` and the others). Their engine functions return `(rc, message, data)` the same way. Tests unchanged: the `t/verb/issue/` checks of each command's message and data.

### 🔄 Migration & Compatibility Strategy
- **Compatibility Mode**: `Clean Break`.
- **Fallback Inventory**: `None (Clean Break)`.

---

## 🔨 3. Implementation Steps & Execution Checklist
Order: P-204 §3, after P-220; the group's `done` follows.

### 🧪 Required Tests (Failure & Boundary Assertions)
> Test assertions that must fail before implementation and pass upon completion. Format: `path::test_name -> asserts <condition>`

Written at this plan's turn (§5).

### Phase 1: The wrapped helpers
- [ ] Task 1.1: No caller of `AAPP::Util::call_with_message` remains; the wrapped helpers return their message, `changelog_sync` among them for both its callers, and the wrapper, its test and its contract line leave (§2.1, P-205, P-211).

### Phase 2: `outcome`
- [ ] Task 2.1: The `plan` and `review` engine functions return `(rc, message, data)`; `AAPP::Runner::Plan::outcome` leaves (§2.2, P-214). Checked unchanged: the message and data checks of `t/verb/plan/` and `t/verb/review.t`.
- [ ] Task 2.2: The issue engine functions return `(rc, message, data)`; `AAPP::Runner::Issue::outcome` leaves (§2.2). Checked unchanged: the message and data checks of `t/verb/issue/`.

### Phase 3: Verification
- [ ] Task 3.1: Full suite (`aapp test strict quiet`), on the feature branch; log every finding outside the Target Files as an issue (`aapp issue log`).
- [ ] Task 3.2: Nothing in `ARCHITECTURE.md` or `.agents/CODEMAP.md`: P-204's `## Architecture & Codemap` holds the changes.

---

## 💥 4. Blast Radius & System Boundaries

### 📂 Target Files (Modifications & Additions)
> **Rule for Execution Agent:** You are strictly forbidden from modifying any files outside of this explicit list without prior human approval.
>
> **Authoring rule:** the **first** `backticked path` on a line is the target. Everything after it is prose.
- [ ] `lib/AAPP/Util.pm` -> `call_with_message` leaves (Task 1.1).
- [ ] `t/core/util.t` -> Its test leaves (Task 1.1).
- [ ] `lib/docs/core/util.md` -> Its contract line leaves (Task 1.1).
- [ ] `lib/AAPP/Runner/Commit.pm` -> Takes `changelog_sync`'s notices (Task 1.1).
- [ ] `lib/AAPP/Plan.pm` -> Takes `changelog_sync`'s notices; its engine functions return their message (Tasks 1.1, 2.1).
- [ ] `lib/AAPP/Runner/Plan.pm` -> `outcome` leaves (Task 2.1).
- [ ] `lib/AAPP/Runner/Issue.pm` -> `outcome` leaves (Task 2.2).

### 🛑 Out of Bounds (Do Not Touch)
- [ ] `.agents/` -> The installed copies follow the templates through `aapp init`.

---

## ❓ 5. Open Questions (Optional / Gate)
* [ ] Write the test inventory and complete the Target Files at this plan's turn, after P-220 has landed: every caller of `call_with_message` and `outcome` (runners and the engine modules they wrap), their tests and contract lines.

---

## 📦 6. Change Log & Refinement History
* **2026-12-12:** Drafted as a P-204 member: `call_with_message` (P-220's Task 4.1) and `outcome` (P-220's Task 4.7) moved here from P-220; `AAPP::Runner::Issue::outcome` added.
