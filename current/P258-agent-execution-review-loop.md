# 🗺️ Plan P-258: Agent Execution And Review Loop
* **Created:** 2026-12-27
* **Last Refined:** 2026-12-27
* **Target Issue:** none
* **Plan ID:** P-258
* **Changelog:** Added: bounded implementer-reviewer execution loop for plans and issues with vendor/model tier config for Antigravity and Claude
* **Commit Mode:** atomic
* **Changelog Mode:** plan
* **Status:** 🟣 Under Review
* **Base:** none
* **Commits:** none
<!-- AAPP-PROTOCOL:START v0.9.0 -->
<!-- AAPP-PROTOCOL:END -->

---

## 1. Context & Architectural Goal
Automate the repetitive handoff between an **implementer** agent (running on a lower, faster model) and a **reviewer** agent (running on a higher, stronger model) for both **plans** (`P-<num>`) and **issues** (`#<num>`), without turning the loop into an unbounded autonomous cycle.

**Goals:**
1. **Small vendor/model config file** defining supported vendors (`antigravity`, `claude`), their CLI invocation templates, and two role tiers: `implementer` (lower model) and `reviewer` (higher model), allowing same-vendor or cross-vendor pairing.
2. **Single loop driver** that accepts either a frozen/in-development plan (`P-<num>`) or a queued/open issue (`#<num>`), prompts the implementer to start and implement it, then prompts the reviewer to audit the implementation.
3. **Hard 2-round cap per agent**: at most 2 review passes by the reviewer and at most 2 fix passes by the implementer. If findings remain after round 2, the loop stops fail-closed and reports remaining findings to the human.
4. **Protocol fidelity**: respects `aapp pause`, Blast Radius enforcement, worktree isolation (`.workspace/P<num>` and `.workspace/fix-<num>`), and `aapp.*` completion governance (`aapp.governance`, `aapp.integrate`, and a dedicated `aapp.issueAutoClose` key for issue fixes).

---

## 2. Technical Blueprint

### 2.1 Agent Vendor & Model Configuration (`templates/seeds/agents.conf` → `.agents/agents.conf`)
A minimal, zero-dependency key/value (INI-style) config file so teams can pick vendors and model tiers without editing code:

```ini
# Default role assignments (vendor:tier or vendor:model)
[roles]
implementer = claude:low
reviewer    = antigravity:high

[limits]
max_rounds   = 2        # max review/fix rounds per agent (hard ceiling: 2)
turn_timeout = 600      # seconds per agent invocation

[vendor.antigravity]
cmd        = agy
model_low  = <default-low-model-id>
model_high = <default-high-model-id>

[vendor.claude]
cmd        = claude
model_low  = <default-low-model-id>
model_high = <default-high-model-id>
```

- **Resolution rules:**
  - Role values accept `<vendor>:low` or `<vendor>:high` (or an explicit `<vendor>:<model-id>` override).
  - Enforces tier discipline by default: warns or refuses if `reviewer` is configured to a lower tier than `implementer` unless explicitly overridden.
  - Validates that the selected vendor binary exists on `PATH` before starting any worktree or prompt (fail-fast).
  - Config path resolution: `.agents/agents.conf` (repo-local), with optional CLI override `config <path>`.

### 2.2 Loop State Machine (Plans & Issues)
The same bounded state machine governs both lanes:

```text
  [Pre-flight]
     │  check not paused, target valid (plan frozen/in-dev OR issue queued/open),
     │  config valid, vendor binaries on PATH
     ▼
  [Implementer Turn 0 — Initial Implementation (lower model)]
     │  Plan : prompt implementer to run /aapp-start <id>, complete §3, test, aapp commit
     │  Issue: prompt implementer to run /aapp-fix #<num>, fix, test, aapp commit changelog
     ▼
  for round in 1..max_rounds (max 2):
     ├── [Reviewer Turn r (higher model)]
     │      Read-only audit against plan §2/§4 (or mini-plan + git diff in .workspace/fix-<num>)
     │      Plan : flag findings via `aapp review flag <id> [file <path>] "<finding>"`
     │      Issue: record findings via chosen issue-review store (see §5 Question 2)
     │
     ├── [Check Gate]
     │      0 open findings? ──► Completion handoff (§2.4):
     │                           • Plan : run `aapp done <id>` only if `aapp.governance` and
     │                             `aapp.integrate` permit unattended landing; else stop cleanly.
     │                           • Issue: run `aapp issue close <num>` only if `aapp.issueAutoClose`
     │                             is true (and governance permits); else stop cleanly.
     │
     ├── if round == max_rounds:
     │      EXIT 2 (fail-closed): "Cap reached (2 rounds); open findings remain for human review."
     │
     └── [Implementer Fix Turn r (lower model)]
            Address open findings (`aapp review fix` / `fix done` / `fix decline` + code fix
            + tests + `aapp commit amend` or `aapp commit`).
            (Note: bounded to at most 2 implementer fix passes if a final verification pass
            is not needed, or 1 initial + 1 fix pass within the 2-round review cap; exact
            round-counting semantics confirmed in §2.3.)
```

### 2.3 Round Counting & Termination Guarantees
- **Per-agent cap (<= 2 rounds each):**
  - Reviewer runs at most **2** times (`Review 1`, `Review 2`).
  - Implementer runs at most **2** times (`Implement 1` [initial], `Fix 1` [after Review 1]) — or `Implement 1` + up to 2 fix turns if a final post-Fix-2 check is manual. To strictly guarantee **no more than 2 rounds per agent** *and* never leave an unreviewed fix silently marked clean:
    - Round 1: Implementer builds → Reviewer audits (`Review 1`). If 0 findings → done.
    - Round 2: Implementer fixes (`Fix 1`) → Reviewer audits (`Review 2`). If 0 findings → done; if findings remain → stop fail-closed and hand off to human.
  - Every agent invocation is capped by `turn_timeout` (default 600s) and non-zero exit aborts the loop immediately without retrying.

### 2.4 Prompt Contracts, Completion Governance & Safety Boundaries
- **Implementer prompt** (lower model):
  - Names the exact target (`P-<num>` or `#<num>`), worktree path, and open findings (on Round 2).
  - Explicitly forbids calling `aapp freeze`, `aapp done`, or `aapp issue close` (completion belongs to the loop's final gate, never the agent).
- **Reviewer prompt** (higher model):
  - Names the exact target, worktree path, diff/commits to inspect, and how to record findings.
  - Explicitly forbids editing repository code or committing fixes.
- **Config-driven completion handoff (no separate CLI auto-close flag):**
  - **Plans:** governed entirely by existing kit config (`aapp.governance` + `aapp.integrate`). When `aapp.governance` is `hitl` (default) or `aapp.integrate` is `manual` (default), the loop stops cleanly and hands off `aapp done <id>` to the human. When `aapp.governance` is `autonomous` (or `strict` with a configured `aapp.governanceHandler`) and `aapp.integrate` is non-manual (`squash`, `ff`, `hook`), the loop invokes `aapp done <id>` and lets the kit's own gates decide.
  - **Issues:** governed by a dedicated config key `aapp.issueAutoClose` (boolean, default `false`), independent of `aapp.fixMaxFiles` / `aapp.fixMaxLines` (so adopters who raise fix size limits do not accidentally enable unattended issue closure). When `aapp.issueAutoClose = false`, the loop stops cleanly after review and leaves `aapp issue close <num>` to the human; when `true` (and `aapp.governance` permits), the loop invokes `aapp issue close <num>`.
- **Audit trail:**
  - Each turn logs timestamp, target, role, vendor, model, round number, exit code, and duration to `aapp.logFile` (when configured) and prints a concise summary table on exit.

### 🔄 Migration & Compatibility Strategy
- **Compatibility Mode**: `Clean Break` (Default)
- **Fallback Inventory**: `None (Clean Break)`

---

## 🔨 3. Implementation Steps & Execution Checklist

### Phase 1: Configuration & Vendor Adapter
- [ ] Task 1.1: Add `templates/seeds/agents.conf` with `[roles]`, `[limits]`, `[vendor.antigravity]`, and `[vendor.claude]` sections.
- [ ] Task 1.2: Implement config parser, role/tier resolver, and vendor CLI command builder (`lib/AAPP/Loop.pm` or standalone module per §5 Question 1).
- [ ] Task 1.3: Add unit tests for config parsing, tier validation, vendor resolution, and missing-binary refusal.

### Phase 2: Bounded Loop Engine (Plans & Issues)
- [ ] Task 2.1: Implement pre-flight checks (pause check, plan/issue state validation, worktree resolution).
- [ ] Task 2.2: Implement the bounded Implementer → Reviewer loop with hard 2-round cap, per-turn timeout, and structured summary output.
- [ ] Task 2.3: Wire issue-review findings support per the decision in §5 Question 2.
- [ ] Task 2.4: Add end-to-end tests using mock vendor CLIs covering: clean on round 1, fixed on round 2, cap reached after round 2 (fail-closed), paused repo refusal, and both plan + issue flows.

### Phase 3: Verification & Documentation
- [ ] Task 3.1: Run automated test suites and verify all edge cases.
- [ ] Task 3.2: Document the config file and loop usage in `docs/` (and `lib/docs/verbs/` + `lib/verbs.tsv` if packaged as a CLI verb).
- [ ] Task 3.3: Update `ARCHITECTURE.md` and `.agents/CODEMAP.md` with the new module/entry point.
- [ ] Task 3.4: Verify `CHANGELOG.md` entry and log any out-of-scope findings via `aapp issue log`.

---

## 💥 4. Blast Radius & System Boundaries
*(Exact file paths will be finalized once §5 Open Questions 1 and 2 are decided before freeze.)*

### 📂 Target Files (Modifications & Additions)
> **Rule for Execution Agent:** You are strictly forbidden from modifying any files outside of this explicit list without prior human approval.
- [ ] `NEW FILE` -> `templates/seeds/agents.conf` -> Default vendor/model tier config template (Antigravity and Claude).
- [ ] `NEW FILE` -> `lib/AAPP/Loop.pm` -> Config parser, vendor adapter, and bounded 2-round implementer/reviewer loop engine.
- [ ] `NEW FILE` -> `lib/AAPP/Runner/Loop.pm` -> CLI entry point for running the loop on a plan or issue (subject to §5 Question 1).
- [ ] `NEW FILE` -> `t/core/loop.t` -> Unit and mock-CLI integration tests for config parsing, round caps, and plan/issue loops.
- [ ] `lib/AAPP/Review.pm` -> Optional mini-plan (`fix-<num>`) support if §5 Question 2 chooses unified `aapp review` for issues.
- [ ] `lib/verbs.tsv` -> Register `loop` verb (if §5 Question 1 chooses a kit verb).
- [ ] `lib/AAPP/Config.pm` -> Register `aapp.issueAutoClose` (boolean, default `false`) in allowed config keys.
- [ ] `docs/reference/03-configuration-matrix.md` -> Document `aapp.issueAutoClose`.
- [ ] `ARCHITECTURE.md` -> Document the loop module and vendor config boundary.
- [ ] `.agents/CODEMAP.md` -> Register canonical owner for loop orchestration and vendor config.

### 🛑 Out of Bounds (Do Not Touch)
- [ ] `.githooks/` -> Blast Radius and pre-commit enforcement hooks remain untouched.
- [ ] `.agents/skills/aapp-*` -> Guard Section 2 self-protected.
- [ ] `lib/AAPP/Hooks/` -> Existing hook execution and write-guard behavior remain unchanged.

---

## ❓ 5. Open Questions (Optional / Gate)
*List ONLY genuine, unresolved decisions requiring human input when drafting — do not invent already-decided questions or answer them yourself.*
*Once the developer answers a question, **do NOT delete it**: mark it resolved (`* [x] **Question N:** ... — **Decision:** <decision taken>`) so the decision trail stays in the plan.*
* [ ] **Question 1 (Packaging):** Should the loop be a kit CLI verb (`aapp loop plan <id>` / `aapp loop issue <num>`) or a standalone script under `examples/` (keeping external vendor CLI invocation out of the zero-dependency core kit)?
* [ ] **Question 2 (Issue review findings):** For plans, `aapp review flag`/`fix`/`check` records findings in §7/§8 of the plan file. For issues (`current/fix-<num>.md`), should we extend `AAPP::Review` to support mini-plans so issues use the exact same `aapp review` verbs, OR keep issue review findings in a local scratch file (`.plans/pickup/scratch/review/fix-<num>.md`)?
* [ ] **Question 3 (Vendor CLI flags & default model IDs):** What exact non-interactive CLI flags and default `model_low` / `model_high` IDs should `templates/seeds/agents.conf` ship with for `antigravity` (`agy`) and `claude` (`claude -p`)?
* [x] **Question 4 (Completion handoff):** When the reviewer returns 0 findings, should the loop always stop and leave `aapp done` / `aapp issue close` to the human (strict HITL), or also support an opt-in flag for unattended completion? — **Decision:** No separate CLI flag. Drive plan completion strictly from existing `aapp.*` config (`aapp.governance` and `aapp.integrate`), and add a dedicated config key (`aapp.issueAutoClose`, default `false`) for `aapp issue close` so users who raise `aapp.fixMaxFiles`/`aapp.fixMaxLines` keep independent control over unattended issue closure.

---

## 📦 6. Change Log & Refinement History
* **2026-12-27:** Plan initialized via `aapp draft agent-execution-review-loop`.
* **2026-12-27:** Authored initial blueprint for bounded 2-round implementer/reviewer loop (plans & issues) with Antigravity/Claude vendor-tier config and four open design questions.
* **2026-12-27:** Resolved Question 4: completion handoff driven by existing `aapp.governance`/`aapp.integrate` for plans and a new `aapp.issueAutoClose` config key (default `false`) for issues; no separate CLI flag.
