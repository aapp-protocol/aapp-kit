# Lifecycle Governance (`AAPP::Governance`)

Decoupled external governance protocol, human-in-the-loop lifecycle enforcement, and amendment gate verification.

## Configuration Keys

- `aapp.governance`: Governance policy mode: `hitl` (default), `strict`, `lax`, `autonomous`.
- `aapp.governanceHandler`: Path or command string to the external authority executable.
- `aapp.governanceTimeout`: Timeout in seconds for external handler execution (default: 10s).

## Policy Definitions

1. **`hitl` (Human-in-the-Loop, Default)**: Standard collaborative pairing. Enforces skill turn-yield boundaries. Queries `aapp.governanceHandler` if configured; allows internal pairing when unconfigured.
2. **`strict`**: Mandatory external gatekeeping. Gates (`freeze`, `start`, `done`, `abort`) fail closed unless `aapp.governanceHandler` returns Exit 0.
3. **`lax`**: Advisory prototyping. Emits warnings on non-zero handler exit, but permits execution.
4. **`autonomous`**: Headless batch execution (`/goal`, CI). Automatically approves provided internal invariants pass.

## Protocol Contracts

### A. Lifecycle Gate Ingress (`lifecycle_gate`)

Passed to external handler STDIN:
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

### B. Lifecycle Gate Egress

- **Approved**: Exit 0 (optional STDOUT: `{"approved": true}`).
- **Refused / Pending**: Exit non-zero (e.g. Exit 1) with JSON payload:
  ```json
  {
    "approved": false,
    "reason": "awaiting_human_review",
    "review_url": "https://...",
    "prompt_instruction": "Stop calling tools and yield turn."
  }
  ```

### C. Amendment Gate (`amendment_gate`)

Passed to external handler STDIN for group or standalone plan amendment decisions:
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
Exit 0 indicates token approval and allows pre-commit to record the change without `--no-verify`.

## Tests
- `t/core/pre-commit.t::test_governance_modes_and_gates` -> lifecycle governance modes, gate checks and amendment token verification
