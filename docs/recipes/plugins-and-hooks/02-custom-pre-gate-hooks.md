---
title: "Custom Pre-Gate Validation & Compliance (`pre-*` Hooks)"
description: "How to enforce automated pre-flight quality, security, and compliance gates before blueprints are frozen or archived."
category: "plugins-and-hooks"
difficulty: "advanced"
tags: [hooks, pre-freeze, pre-done, compliance, security, quality-gates]
---

# 🍳 Recipe: Custom Pre-Gate Validation & Compliance (`pre-*` Hooks)

## 🎯 Goal
Author and register project-specific quality gates that intercept lifecycle transitions before any commits are made — preventing blueprints from freezing without compliance review (`pre-freeze`), or blocking plan completion if test coverage or security scans fail (`pre-done`).

## 📋 Prerequisites
- A repository initialized with AAPP.
- Understanding of the AAPP Hook Return Code Contract (Exit 0 = Pass, Exit 1 = Veto, Exit 2 = Advisory Warning).

## 🛠️ Step-by-Step Instructions

### 1. Author the Pre-Gate Compliance Script
Create `.agents/hooks/compliance-gate.sh`. A handler is read from the checkout that runs the verb, and `.agents/` is shared by every checkout, so this is the one copy every plan gets. It starts in the caller's folder: it `cd`s to the plan's worktree (the payload's `worktree`) before checking anything, and calls the project's tools from there, never a global install of them.
```bash
#!/usr/bin/env bash
set -euo pipefail

# Read event payload from STDIN
INPUT_PAYLOAD=$(cat)

# Extract event and plan ID
EVENT=$(echo "$INPUT_PAYLOAD" | jq -r '.event // empty' 2>/dev/null || echo "${AAPP_EVENT:-}")
PLAN_ID=$(echo "$INPUT_PAYLOAD" | jq -r '.plan_id // empty' 2>/dev/null || echo "${AAPP_PLAN_ID:-}")
WORKTREE=$(echo "$INPUT_PAYLOAD" | jq -r '.worktree // empty' 2>/dev/null || echo "")

# Check the plan's code: its worktree when it has one, else the repository root.
cd "${WORKTREE:-$(git rev-parse --show-toplevel)}"

echo "🔍 [Compliance Gate] Evaluating '$EVENT' rules for plan '$PLAN_ID'..."

# Rule 1: Secrets Scanning Check
if command -v gitleaks >/dev/null 2>&1; then
  if ! gitleaks protect --staged --verbose >/dev/null 2>&1; then
    echo "❌ [VETO] Gitleaks detected unencrypted secrets in staged files!" >&2
    echo "   Remediation: Unstage the secret, rotate the credential, and update .gitleaksignore." >&2
    exit 1 # Hard veto aborts transition immediately
  fi
fi

# Rule 2: In-Development / Done Branch Parity Assertion
if [ "$EVENT" = "pre-done" ]; then
  # Verify that primary develop/main is clean and reachable
  UNTRACKED=$(git status --porcelain | grep '^??' | wc -l)
  if [ "$UNTRACKED" -gt 5 ]; then
    echo "⚠️  [ADVISORY] Detected $UNTRACKED untracked scratch files in workspace."
    echo "   Recommendation: Run 'git clean -nd' to verify no unexpected assets are left behind."
    exit 2 # Exit code 2 prints advisory warning but permits completion
  fi
fi

echo "✅ [Compliance Gate] All compliance checks passed."
exit 0 # Pass allows command to proceed
```

Make the script executable:
```bash
chmod +x .agents/hooks/compliance-gate.sh
```

### 2. Register the Gate for `pre-freeze` and `pre-done`
Register the script (with a machine install: `sudo /usr/local/bin/aapp hooks add …`):
```bash
# As a pre-freeze gate with a timeout of 20 seconds
aapp hooks add .agents/hooks/compliance-gate.sh event pre-freeze timeout 20

# As a pre-done gate with a timeout of 30 seconds
aapp hooks add .agents/hooks/compliance-gate.sh event pre-done timeout 30
```
It commits the script and its line in `.agents/hooks/registry.tsv`; after `aapp push`, each teammate registers it with `aapp hooks add` alone. After a change of the script, run the lines again.

### 3. Test Veto and Pass Behaviors
Execute a dry run:
```bash
# Test pre-freeze event
aapp hooks test pre-freeze
```
The gate gets `"dry_run": true` and `AAPP_DRY_RUN=1`; a check that only reads runs as for real, so the test shows its real decision. Observe that exit code 0 prints green success, exit code 1 vetoes and halts the command before touching disk, and exit code 2 displays an advisory warning while continuing.

## ⚠️ Critical Invariants & Gotchas
- **The Pre-Mutation Guarantee**: All `pre-*` hooks run strictly *before* any Git commits, file relocations, or ledger writes happen. If your hook exits with `1`, the entire command aborts with zero modifications made to repository state.
- **Strict Return Codes**:
  - `0`: Pass (greenlight transition).
  - `1`: Fatal Veto (aborts immediately in `gate` mode).
  - `2`: Non-fatal Advisory Warning (logs message and continues).
  - `124`: Watchdog timeout reached (treated as hard failure in `gate` mode).
- **Anti-Circumvention**: The registry that runs hooks lies outside the project, and the write guard refuses the edit tools there. A changed gate does not run, and the step is refused, until it is registered again. With a machine install that takes `sudo`; with an install in your home an agent's shell command could do it ([Security & Threat Model](../../concepts/04-security-and-threat-model.md#the-hook-registry)).

## 🔗 Related References
- 📖 [Technical Manual: Pre-Mutation Quality Gates](../../../MANUAL.md#pre-mutation-quality-gates--return-code-contract)
- 🍳 [Recipe: Continuous Deployment on Plan Done](01-deploy-on-done-hook.md)
- 🍳 [Recipe: Authoring Custom Action Plugins](04-authoring-custom-action-plugins.md)

## 🧭 Continuous Navigation
- 🍳 [Cookbook Catalog](../../../COOKBOOK.md)
- 📖 [Technical Manual](../../../MANUAL.md)
- 🏠 [Repository Overview](../../../README.md)
