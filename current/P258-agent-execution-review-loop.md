# 🗺️ Plan P-258: Agent Execution And Review Loop
* **Created:** 2026-12-27
* **Last Refined:** 2026-12-27
* **Target Issue:** none
* **Plan ID:** P-258
* **Changelog:** Added: kit config and review hooks supporting the bounded implementer-reviewer loop in the aapp-adm companion repository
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

### 2.1 Repository Boundary (`agent-planning-kit` vs. `aapp-adm` Companion)
- **`aapp-adm` (companion repository, registered via `aapp companion add aapp-adm <path|url>`):** owns the `aapp-adm loop` command, the vendor/model config (`agents.conf`), vendor CLI adapters (`antigravity` / `claude`), prompt templates, and bounded 2-round loop engine. This keeps `agent-planning-kit` (`aapp`) zero-dependency, vendor-agnostic, and prevents agents running `aapp` from self-spawning loops.
- **`agent-planning-kit` (this repository):** owns only the core protocol primitives the loop relies on:
  - `aapp.issueAutoClose` config key (boolean, default `false`) in `lib/AAPP/Config.pm` and `docs/reference/03-configuration-matrix.md`.
  - Optional mini-plan (`fix-<num>`) support in `lib/AAPP/Review.pm` (pending §5 Question 2).

### 2.2 Agent Vendor & Model Configuration (`agents.conf` in `aapp-adm`)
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

### 2.3 Loop State Machine (Plans & Issues — `aapp-adm loop`)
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
     │      0 open findings? ──► Completion handoff (§2.5):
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
            round-counting semantics confirmed in §2.4.)
```

### 2.4 Round Counting & Termination Guarantees
- **Per-agent cap (<= 2 rounds each):**
  - Reviewer runs at most **2** times (`Review 1`, `Review 2`).
  - Implementer runs at most **2** times (`Implement 1` [initial], `Fix 1` [after Review 1]) — or `Implement 1` + up to 2 fix turns if a final post-Fix-2 check is manual. To strictly guarantee **no more than 2 rounds per agent** *and* never leave an unreviewed fix silently marked clean:
    - Round 1: Implementer builds → Reviewer audits (`Review 1`). If 0 findings → done.
    - Round 2: Implementer fixes (`Fix 1`) → Reviewer audits (`Review 2`). If 0 findings → done; if findings remain → stop fail-closed and hand off to human.
  - Every agent invocation is capped by `turn_timeout` (default 600s) and non-zero exit aborts the loop immediately without retrying.

### 2.5 Prompt Contracts, Completion Governance & Safety Boundaries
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

### Phase 1: Companion Setup & Core Kit Primitives
- [ ] Task 1.1: Register the `aapp-adm` repository as a companion (`aapp companion add aapp-adm <path|url>`).
- [ ] Task 1.2: Register `aapp.issueAutoClose` (boolean, default `false`) in `lib/AAPP/Config.pm` and document it in `docs/reference/03-configuration-matrix.md`.
- [ ] Task 1.3: Wire issue-review findings support per §5 Question 2 (either mini-plan support in `lib/AAPP/Review.pm` or scratch storage in `aapp-adm`).

### Phase 2: Loop & Vendor Config (in `aapp-adm` Companion)
- [ ] Task 2.1: Add default `agents.conf` template (`[roles]`, `[limits]`, `[vendor.antigravity]`, `[vendor.claude]`) and config/tier validator in `aapp-adm`.
- [ ] Task 2.2: Implement `aapp-adm loop` pre-flight checks (pause check, plan/issue state validation, worktree resolution) and the bounded 2-round Implementer → Reviewer loop with config-driven completion handoff (`aapp.governance`, `aapp.integrate`, `aapp.issueAutoClose`).
- [ ] Task 2.3: Add unit and mock-CLI integration tests covering config parsing, tier validation, clean on round 1, fixed on round 2, fail-closed cap after round 2, paused repo refusal, and both plan + issue flows.

### Phase 3: Verification & Documentation
- [ ] Task 3.1: Run automated test suites in both `agent-planning-kit` and `aapp-adm` and verify all edge cases.
- [ ] Task 3.2: Document the `aapp-adm loop` boundary in `ARCHITECTURE.md` and `.agents/CODEMAP.md`.
- [ ] Task 3.3: Verify `CHANGELOG.md` entry and log any out-of-scope findings via `aapp issue log`.

---

## 💥 4. Blast Radius & System Boundaries
*(Kit target files below; `aapp-adm` loop implementation files live in the registered `aapp-adm` companion repository. Finalize `lib/AAPP/Review.pm` once §5 Question 2 is decided before freeze.)*

### 📂 Target Files (Modifications & Additions)
> **Rule for Execution Agent:** You are strictly forbidden from modifying any files outside of this explicit list without prior human approval.
- [ ] `lib/AAPP/Config.pm` -> Register `aapp.issueAutoClose` (boolean, default `false`) in allowed config keys.
- [ ] `lib/AAPP/Review.pm` -> Optional mini-plan (`fix-<num>`) support if §5 Question 2 chooses unified `aapp review` for issues.
- [ ] `t/core/config.t` -> Add unit tests for `aapp.issueAutoClose` default and boolean parsing.
- [ ] `docs/reference/03-configuration-matrix.md` -> Document `aapp.issueAutoClose`.
- [ ] `ARCHITECTURE.md` -> Document the `aapp` vs `aapp-adm` companion boundary for agent orchestration loops.
- [ ] `.agents/CODEMAP.md` -> Note `aapp.issueAutoClose` ownership and `aapp-adm` companion boundary.

### 🛑 Out of Bounds (Do Not Touch)
- [ ] `.githooks/` -> Blast Radius and pre-commit enforcement hooks remain untouched.
- [ ] `.agents/skills/aapp-*` -> Guard Section 2 self-protected.
- [ ] `lib/AAPP/Hooks/` -> Existing hook execution and write-guard behavior remain unchanged.

---

## ❓ 5. Open Questions (Optional / Gate)
*List ONLY genuine, unresolved decisions requiring human input when drafting — do not invent already-decided questions or answer them yourself.*
*Once the developer answers a question, **do NOT delete it**: mark it resolved (`* [x] **Question N:** ... — **Decision:** <decision taken>`) so the decision trail stays in the plan.*
* [x] **Question 1 (Packaging):** Should the loop be a kit CLI verb (`aapp loop plan <id>` / `aapp loop issue <num>`) or a standalone script under `examples/` (keeping external vendor CLI invocation out of the zero-dependency core kit)? — **Decision:** Develop the loop in `aapp-adm` and register `aapp-adm` as a companion repository (`aapp companion add aapp-adm <path|url>`), keeping vendor CLI invocation and loop orchestration out of core `aapp`.
* [ ] **Question 2 (Issue review findings):** For plans, `aapp review flag`/`fix`/`check` records findings in §7/§8 of the plan file. For issues (`current/fix-<num>.md`), should we extend `AAPP::Review` to support mini-plans so issues use the exact same `aapp review` verbs, OR keep issue review findings in a local scratch file (`.plans/pickup/scratch/review/fix-<num>.md`)?
* [ ] **Question 3 (Vendor CLI flags & default model IDs):** What exact non-interactive CLI flags and default `model_low` / `model_high` IDs should `templates/seeds/agents.conf` ship with for `antigravity` (`agy`) and `claude` (`claude -p`)?
* [x] **Question 4 (Completion handoff):** When the reviewer returns 0 findings, should the loop always stop and leave `aapp done` / `aapp issue close` to the human (strict HITL), or also support an opt-in flag for unattended completion? — **Decision:** No separate CLI flag. Drive plan completion strictly from existing `aapp.*` config (`aapp.governance` and `aapp.integrate`), and add a dedicated config key (`aapp.issueAutoClose`, default `false`) for `aapp issue close` so users who raise `aapp.fixMaxFiles`/`aapp.fixMaxLines` keep independent control over unattended issue closure.

---

## 📦 6. Change Log & Refinement History
* **2026-12-27:** Plan initialized via `aapp draft agent-execution-review-loop`.
* **2026-12-27:** Authored initial blueprint for bounded 2-round implementer/reviewer loop (plans & issues) with Antigravity/Claude vendor-tier config and four open design questions.
* **2026-12-27:** Resolved Question 4: completion handoff driven by existing `aapp.governance`/`aapp.integrate` for plans and a new `aapp.issueAutoClose` config key (default `false`) for issues; no separate CLI flag.
* **2026-12-27:** Resolved Question 1: loop and vendor config live in the `aapp-adm` companion repository (`aapp companion add aapp-adm`); scoped `agent-planning-kit` §4 Target Files strictly to core kit primitives (`aapp.issueAutoClose`, optional `Review.pm` mini-plan support, docs, and tests).
