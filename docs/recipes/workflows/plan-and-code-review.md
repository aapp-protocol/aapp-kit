---
title: "Plan and Code Review"
description: "Practical workflow for human-in-the-loop multi-agent RFC design reviews, implementation-review handoffs, and pre-done gating."
category: "workflows"
difficulty: "intermediate"
tags: [review, rfc, multi-agent, hitl, flag, fix, check]
---

# 🍳 Recipe: Plan and Code Review

## 🎯 Goal
Run disciplined, low-churn reviews across two distinct phases with you (the human) steering one or more agent chats:
1. **Planning (Design) Review** (`🟣 Under Review` or `📝 Refining`, or a topic slug) — stress-test the blueprint in one shared local RFC (`aapp review draft`) before `aapp freeze`.
2. **Implementation Review** (`⚡ In Development` or `🏁 Implemented`) — audit the code with signed findings (`aapp review flag`) that the owning worktree resolves (`aapp review fix`) before `aapp done`.

When you invoke `/aapp-review <id>`, the skill reads the plan's `Status` and **auto-detects** which phase applies.

## 📋 Prerequisites
- For Design Review: a plan in `🟣 Under Review` or `📝 Refining` (or a topic slug).
- For Implementation Review: a plan in `⚡ In Development` or `🏁 Implemented` with code commits to inspect.
- Familiarity with [21. Review Process](../../reference/21-review-process.md) and [Refining a Plan to Freeze](refining-a-plan-to-freeze.md).

---

## 👤 Part 1: Your Role (Human in the Loop)

Agents in separate chat windows never talk to each other directly — **you** pass the turn, decide what is settled, and tell an agent when it may edit the plan.

1. **Start & pass turns:** Run `/aapp-review P-204` in each agent's chat (or ask plainly, e.g. *"Draft a review RFC for P-204"*). When one reviewer finishes, point the next chat to the same RFC (e.g. *"The RFC has an update — check it against the code"*).
2. **Keep context in the RFC & expect pushback:** Under `hitl` governance, the RFC header already tells agents to record your chat reasoning; if an agent forgets, remind it (*"Include my chat inputs in the RFC"*). Expect agents to challenge your directions in `§3` with code evidence and alternatives rather than silently agreeing.
3. **Settle, approve, then carry:** Talk through open points until you agree, then approve them into `§4` (e.g. *"I agree — add both to the RFC, I approve"*). Under `hitl`, the agent waits there until you explicitly tell it to carry `§4` into the plan. Because RFCs live locally in `.plans/pickup/scratch/review/` and are removed at `done`/`abort`, anything you want to keep must go into the plan (or be saved via a `pre-done` hook, Part 4).
4. **Implementation handoff:** While **Chat A** builds the plan in its worktree, **Chat B** runs `/aapp-review P-204` and flags defects (`aapp review flag`). Tell **Chat A** *"The review has findings — answer them"* — you never run `aapp review fix` yourself.

---

## 🛠️ Part 2: What Agents Do (Design Review)

1. **Open one shared RFC** (`aapp review draft P-204`) and read the plan first — the plan is the source of truth; the RFC is the discussion.
2. **Verify claims against the code ("Agreement Is Not Evidence"):** Inspect callers, defaults, and tests (`grep`, `prove`) and record verified facts in `## 2. Current State` with file paths and line numbers.
3. **Append one signed block to `§3`:**
   ```markdown
   ### 2026-11-25 — Antigravity (Google, Gemini) — Caller and lock audit
   - F1: `lib/AAPP/Doc.pm:364` replaces the inode on `save()`, so the write lock must track `<dev>:<ino>` per save.
   ```
   Never edit another reviewer's block, and never rewrite `§4`.
4. **Carry settled `§4` decisions into the plan (`§5`)** only when explicitly instructed, then stop — do not re-review settled items unless asked.

---

## 🛠️ Part 3: What Agents Do (Implementation Review)

1. **Reviewer flags defects without touching code** (from any checkout):
   ```bash
   aapp review flag P-204 file lib/AAPP/Util.pm "missing error check on empty token"
   ```
   If the file is outside `### 📂 Target Files`, `flag` marks it `(outside targets: needs an amendment)`. **The reviewer never opens an amendment request.**
2. **Implementer plans and resolves findings** (from the plan's owning worktree):
   ```bash
   aapp review fix P-204 F1 "check empty token and add unit test"
   # ... implement fix, run tests, commit with aapp commit ...
   aapp review fix done P-204 F1
   ```
   If `F1` was outside Target Files, request and land the amendment (see [16. Group Amendments](../../reference/16-group-amendments.md)), include `(R<n>)` in the task text, then run `aapp review fix done P-204 F1`. Use `aapp review fix decline P-204 F1 "<reason>"` if a finding is invalid or out of scope.
3. **Reviewing an implemented plan before done:** a plan whose tasks are all ticked is `🏁 Implemented` and still open to findings. A finding sends it back; the last one settled returns it:
   ```bash
   aapp review flag P-204 file lib/AAPP/Util.pm "stale comment in parse()"
   # F1 flagged on P-204. P-204 is back ⚡ In Development.
   aapp review fix P-204 F1 "correct the comment"
   # ... fix, commit with aapp commit ...
   aapp review fix done P-204 F1
   # F1 on P-204 is done. P-204 is now 🏁 Implemented.
   aapp done P-204
   ```

---

## 🔌 Part 4: Checking Readiness (`aapp review check`) — Manual or `pre-done` Gate

The general manual command to check readiness at any time (and verify every finding is `done` or `declined` and all `§8` tasks are ticked) is:
```bash
aapp review check P-204
```

Alternatively, wire it into a `pre-done` gate hook so `aapp done` blocks automatically whenever any finding is still open — and, if you want to keep local RFCs after `done`, optionally copy the plan's RFCs to a dedicated folder before `done` removes them. Create `.agents/hooks/review-gate.sh` (executable):
```bash
#!/usr/bin/env bash
set -euo pipefail
payload="$(cat)"
type="$(printf '%s' "$payload" | sed -nE 's/.*"type": *"([^"]*)".*/\1/p' | head -1)"
case "$type" in fix|amendment) exit 0 ;; esac
plan_id="$(printf '%s' "$payload" | sed -nE 's/.*"id": *"([^"]*)".*/\1/p' | head -1)"
[ -n "$plan_id" ] || exit 0

# Optional: preserve the plan's local RFCs before `aapp done` cleans up scratch/review/
num="${plan_id#P-}"
mkdir -p .plans/pickup/saved-rfcs
for rfc in .plans/pickup/scratch/review/p"${num}"-*-rfc.md; do
  [ -f "$rfc" ] && cp "$rfc" .plans/pickup/saved-rfcs/
done

exec aapp review check "$plan_id"
```

Register it as a hash-locked `pre-done` gate:
```bash
chmod +x .agents/hooks/review-gate.sh
aapp hooks hash .agents/hooks/review-gate.sh event pre-done timeout 30 mode gate >> .agents/skills/aapp-hooks/registry.tsv
```

---

## 🧭 Continuous Navigation
- 📖 [Technical Manual](../../../MANUAL.md)
- 🍳 [Cookbook](../../../COOKBOOK.md)
- 🔍 [21. Review Process](../../reference/21-review-process.md)
- 🛠️ [Refining a Plan to Freeze](refining-a-plan-to-freeze.md)
