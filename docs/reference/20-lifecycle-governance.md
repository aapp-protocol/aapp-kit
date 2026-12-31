---
title: Lifecycle Governance
description: Governance modes (hitl, lax, strict, autonomous), external handler JSON IPC contracts, and mode-aware RFC review guidance.
---

# 🏛️ 20. Lifecycle Governance

AAPP controls how lifecycle transitions (`freeze`, `start`, `done`, `abort`, and group/plan amendments) are authorized via `aapp.governance`, `aapp.governanceHandler`, and `aapp.governanceTimeout`.

Set them with `aapp config set governance strict`. With a machine install they count from the system's `main.conf` only, so neither the project nor an agent working in it can loosen them; with an install in your home they may stand in Git configuration too ([15. Configuration Hierarchy](15-configuration-hierarchy.md)).

---

## 1. Governance Modes (`aapp.governance`)

`aapp.governance` accepts four values (default: `hitl`). Unset or unrecognized values fall back to `hitl`.

| Mode | Behavior | Typical Use |
| :--- | :--- | :--- |
| **`hitl`** *(default)* | Human-in-the-Loop pairing. Enforces skill turn-yield boundaries. Queries `aapp.governanceHandler` if configured; allows internal pairing when unconfigured. | Interactive development with a human reviewer |
| **`lax`** | Advisory mode. Emits warnings when an external handler exits non-zero, but allows the transition to proceed. | Prototyping or non-blocking audits |
| **`strict`** | Fail-closed external gatekeeping. `freeze`, `start`, `done`, and `abort` are refused unless `aapp.governanceHandler` is configured and exits `0`. | CI-enforced or policy-gated repositories |
| **`autonomous`** | Headless batch execution. Auto-approves transitions when internal invariants pass. | Unattended `/goal` runs and automated pipelines |

---

## 2. External Handler IPC (`aapp.governanceHandler`)

When `aapp.governanceHandler` is set to an executable path or command, AAPP invokes it with a JSON payload on `stdin` and enforces `aapp.governanceTimeout` (default: `10` seconds).

### Lifecycle Gate (`lifecycle_gate`)
Sent before `freeze`, `start`, `done`, or `abort`:
```json
{
  "protocol_version": "1.0",
  "event": "lifecycle_gate",
  "action": "freeze|start|done|abort",
  "plan_id": "P-XX",
  "plan_title": "...",
  "repo_root": "/path/to/repo",
  "caller": "agent",
  "governance_mode": "hitl|strict|lax|autonomous",
  "current_status": "...",
  "target_status": "...",
  "target_files": ["..."],
  "unresolved_open_questions": 0
}
```
- **Exit `0`**: Approved (optional stdout: `{"approved": true}`).
- **Non-zero exit**: Refused (optional stdout JSON with `reason`, `review_url`, `prompt_instruction`).

### Amendment Gate (`amendment_gate`)
Sent for `verify_amendment` when approving or applying plan/group amendments:
```json
{
  "protocol_version": "1.0",
  "event": "amendment_gate",
  "action": "verify_amendment",
  "id": "P-XX",
  "plan_id": "P-XX",
  "group_id": "P-GG",
  "decision_num": 8,
  "token": "...",
  "heading": "## 2. Shared Decisions",
  "repo_root": "/path/to/repo"
}
```
Exit `0` authorizes the amendment commit in `.plans/` without `--no-verify`.

---

## 3. Mode-Aware RFC Guidance (`aapp review draft`)

When `aapp review draft` creates a new RFC from `templates/documents/rfc-template.md`, it reads `aapp.governance` and populates the *How to take part* header block for that mode:
- **`hitl` / `lax`**: Settle in chat with the user first, record chat context/reasoning in the RFC for other sessions, never edit the plan until instructed, and stop once settled.
- **`strict`**: Same turn-yield and context-sharing rules, allowing either the user or the configured governance orchestrator to authorize carrying §4 decisions into the plan.
- **`autonomous`**: No chat yield; append §3 findings (and counter-arguments to §4 if needed), carry settled §4 decisions into the plan, and stop without re-review loops.

---

## 🧭 Continuous Navigation
- 📖 [Technical Manual](../../MANUAL.md)
- ⚙️ [Configuration Matrix](03-configuration-matrix.md#governance)
- 🏠 [Repository Overview](../../README.md)
