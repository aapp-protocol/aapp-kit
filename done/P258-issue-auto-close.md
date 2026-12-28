# 🗺️ Plan P-258: Issue Auto Close
* **Created:** 2026-12-27
* **Last Refined:** 2026-12-28
* **Target Issue:** none
* **Plan ID:** P-258
* **Changelog:** Added: `aapp.issueAutoClose` (default `false`), which tells an unattended runner whether it may close a reviewed issue fix itself
* **Commit Mode:** microcommits
* **Changelog Mode:** plan
* **Status:** ✅ Done
* **Base:** `29a3fb13` (develop)
* **Worktree:** .workspace/P258 (plan/P258-issue-auto-close)
* **Commits:** `a6f9c1a7`
<!-- AAPP-PROTOCOL:START v0.9.0 -->
<!-- AAPP-PROTOCOL:END -->

---

## 1. Context & Architectural Goal
A program that works through queued issues unattended needs to know whether it may land a reviewed fix. For plans, `aapp.governance` and `aapp.integrate` answer that; for issues the kit has no setting.

**Goal:** one repository setting, `aapp.issueAutoClose`, off by default, with one accessor. The program that runs agents (`aapp-loop`, `aapp-adm` plan P-7) lives outside the kit; it only reads this setting.

---

## 2. Technical Blueprint
- **Setting:** `aapp.issueAutoClose`, boolean, default `false` (`DEFAULT_ISSUE_AUTO_CLOSE` in `AAPP::Constants`).
  - `false`: an unattended runner leaves `aapp issue close <num>` to a person.
  - `true`: it may run `aapp issue close <num>` after a clean review, when `aapp.governance` permits it too.
- **Accessor:** `AAPP::Config::issue_auto_close()`, through `get_bool`: `(RETURN_OK, 1 or 0)`, or `(RETURN_FAIL, $message)` naming the key for a value that is not a boolean, so a reader never takes a typing error for a yes.
- **Repository setting only:** not allowed in a system or user `main.conf`, like `aapp.integrate`. An administrator who wants no unattended landing sets `aapp.governance` there.
- **Independent of the fix limits:** raising `aapp.fixMaxFiles` or `aapp.fixMaxLines` does not turn it on.
- **`aapp issue close` does not read it:** the command, its checks and its limits stay the same for people and agents.

### 🔄 Migration & Compatibility Strategy
- **Compatibility Mode**: `Clean Break` (Default)
- **Fallback Inventory**: `None (Clean Break)`

---

## 🔨 3. Implementation Steps & Execution Checklist

### Phase 1: Setting
- [x] Task 1.1: Add `test_issue_auto_close` to `t/core/config.t`, seen failing first: unset gives 0; `true` gives 1; `false` gives 0; another word is refused naming the setting.
- [x] Task 1.2: Add `DEFAULT_ISSUE_AUTO_CLOSE` to `lib/AAPP/Constants.pm` and `issue_auto_close` to `lib/AAPP/Config.pm`.

### Phase 2: Documentation & Verification
- [x] Task 2.1: Document the accessor and its test in `lib/docs/core/config.md`; add the setting to "Issues & Fixes" in `docs/reference/03-configuration-matrix.md` and to its row in `CHEATSHEET.md`.
- [x] Task 2.2: Add the setting to "Issue Fix Safeguards & Size Limits" in `ARCHITECTURE.md` and the accessor to the `Config.pm` entry in `.agents/CODEMAP.md`.
- [x] Task 2.3: Run `aapp test config`, then the full `aapp test`; all pass.

---

## 💥 4. Blast Radius & System Boundaries

### 📂 Target Files (Modifications & Additions)
> **Rule for Execution Agent:** You are strictly forbidden from modifying any files outside of this explicit list without prior human approval.
- [ ] `lib/AAPP/Constants.pm` -> The default.
- [ ] `lib/AAPP/Config.pm` -> The accessor `issue_auto_close`.
- [ ] `t/core/config.t` -> `test_issue_auto_close`.
- [ ] `lib/docs/core/config.md` -> The accessor's contract and its test line.
- [ ] `docs/reference/03-configuration-matrix.md` -> Document the setting.
- [ ] `CHEATSHEET.md` -> Name the setting in the "Issues & Fixes" row.
- [ ] `ARCHITECTURE.md` -> State the setting beside the fix limits.
- [ ] `.agents/CODEMAP.md` -> Name the accessor in the `Config.pm` entry.

### 🛑 Out of Bounds (Do Not Touch)
- [ ] `lib/AAPP/Runner/Issue/Close.pm` -> `aapp issue close` does not read the setting.
- [ ] `lib/AAPP/Review.pm` -> Reviews stay for plans only.
- [ ] `lib/AAPP/Governance.pm` -> The governance modes stay as they are.

---

## ❓ 5. Open Questions (Optional / Gate)
*List ONLY genuine, unresolved decisions requiring human input when drafting — do not invent already-decided questions or answer them yourself.*
*Once the developer answers a question, **do NOT delete it**: mark it resolved (`* [x] **Question N:** ... — **Decision:** <decision taken>`) so the decision trail stays in the plan.*
* [x] **Question 1 (Packaging):** Should the loop be a kit CLI verb (`aapp loop plan <id>` / `aapp loop issue <num>`) or a standalone script under `examples/` (keeping external vendor CLI invocation out of the zero-dependency core kit)? — **Decision:** Outside the kit, in the companion repository `aapp-adm` (its plan P-7).
* [x] **Question 2 (Issue review findings):** For plans, `aapp review flag`/`fix`/`check` records findings in §7/§8 of the plan file. For issues (`current/fix-<num>.md`), should we extend `AAPP::Review` to support mini-plans so issues use the exact same `aapp review` verbs, OR keep issue review findings in a local scratch file (`.plans/pickup/scratch/review/fix-<num>.md`)? — **Decision:** A local scratch file, written by the loop (`aapp-adm` P-7, Question 1); `AAPP::Review` stays for plans only.
* [x] **Question 3 (Vendor CLI flags & default model IDs):** What exact non-interactive CLI flags and default `model_low` / `model_high` IDs should `templates/seeds/agents.conf` ship with for `antigravity` (`agy`) and `claude` (`claude -p`)? — **Decision:** None in the kit; flags and models belong to the loop (`aapp-adm` P-7, Question 2).
* [x] **Question 4 (Completion handoff):** When the reviewer returns 0 findings, should the loop always stop and leave `aapp done` / `aapp issue close` to the human (strict HITL), or also support an opt-in flag for unattended completion? — **Decision:** No separate CLI flag. Drive plan completion strictly from existing `aapp.*` config (`aapp.governance` and `aapp.integrate`), and add a dedicated config key (`aapp.issueAutoClose`, default `false`) for `aapp issue close` so users who raise `aapp.fixMaxFiles`/`aapp.fixMaxLines` keep independent control over unattended issue closure.

---

## 📦 6. Change Log & Refinement History
* **2026-12-28:** Plan implementation completed and archived to done/.
* **2026-12-28:** Commit Mode switched to microcommits (config) for 81cc399e.
* **2026-12-28:** Plan frozen and activated into ⚡ In Development via freeze-start.
* **2026-12-28:** File renamed from P258-agent-execution-review-loop.md to P258-issue-auto-close.md.
* **2026-12-27:** Plan initialized via `aapp draft agent-execution-review-loop`.
* **2026-12-27:** Authored initial blueprint for bounded 2-round implementer/reviewer loop (plans & issues) with Antigravity/Claude vendor-tier config and four open design questions.
* **2026-12-27:** Resolved Question 4: completion handoff driven by existing `aapp.governance`/`aapp.integrate` for plans and a new `aapp.issueAutoClose` config key (default `false`) for issues; no separate CLI flag.
* **2026-12-27:** Resolved Question 1: loop and vendor config live in the `aapp-adm` companion repository (`aapp companion add aapp-adm`); scoped `agent-planning-kit` §4 Target Files strictly to core kit primitives (`aapp.issueAutoClose`, optional `Review.pm` mini-plan support, docs, and tests).
* **2026-12-28:** Cut down to `aapp.issueAutoClose`; the loop is `aapp-adm` P-7. Questions 2 and 3 resolved there.
