---
title: "Refining a Plan to Freeze"
description: "How to bring a large plan to a settled, freeze-ready design that lands with no surprises."
category: "workflows"
difficulty: "advanced"
tags: [planning, refining, freeze, inventory, testing, review]
---

# 🍳 Recipe: Refining a Plan to Freeze

## 🎯 Goal
Bring a large plan from first draft to a design that is settled before anyone writes code. Implementation then follows the plan task by task, with no amendment requests and no decisions left to make halfway through.

The worked example throughout is a real plan: a write lock for plan documents. It had 65 tasks in 9 phases and about 47 Target Files. From freeze it went through all of its phases in one evening, with no amendment requests and two small recorded deviations.

## 📋 Prerequisites
- A drafted plan in `🟣 Under Review` or `📝 Refining` (`aapp draft <slug>`).
- An agent that can read the codebase and run `aapp` commands.
- Time. Refining a plan is not urgent; the plan lives in git.

## 🛠️ Step-by-Step Instructions

### 1. Check Readiness Against the Code, Not the Gate
Ask the agent whether the plan is ready to freeze, not to freeze it. Have it check the plan against the code: the callers, writers, defaults, settings and files the plan names.

`aapp freeze` checks form: no open questions, and valid Target Files. It can't tell whether the code agrees with the plan. Only a check against the code can.

> **Worked example:** the freeze gate would have passed. The check against the code found six gaps: a second implementation next to an existing one, two defaults for one setting, writers missing from the plan, no way to create a file, rollbacks that skipped the save path, and moves outside the move function.

### 2. Correct One Point at a Time, and Give the Reason
Correct one thing per prompt, and say why. After each correction, the agent restates the whole design in plain words. The next correction starts from that restatement.

The reason does more work than the correction. A correction without its reason gets applied too narrowly. With the reason, the agent can carry it to every place it applies.

> **Worked example:** the reason "one command's edits must never ride along in another command's commit" turned a lock held for a single write into a lease held from the first write to the commit. That was the real purpose of the plan.

### 3. Take a Full Inventory; Leave No Tie-Breaking to Implementation
List every place the change touches, with file and line. Unify on one implementation of each operation, one setting and one recovery path. Make every decision in the plan, so the implementer never has to pick a way.

"Update the callers" is a hope. A list of callers, each with its file and line, can be checked.

> **Worked example:** every write of a plan file, grouped into five operations (edit, create, move, delete, restore). The inventory found stray writers no one had listed, and the five operations became the only way to write a plan file.

### 4. Log Bad Code Found Along the Way as Issues
Refining reads a lot of code, and finds defects that are not the plan's job. Log each one, and have it fixed before the plan starts:
```bash
aapp issue log High CORE file <path> "<symptom>"
aapp issue queue <num>
```
The plan stays on its own job, and each fix lands small and separately.

> **Worked example:** four places where the tool ran itself as a subprocess. They became four issues, fixed before the plan started. That also kept the plan's speed baseline clean.

### 5. Take a Test Inventory Before Freezing
List three groups of tests, by name:
- **New tests,** each with what it proves.
- **Existing tests that change or are removed,** each with why.
- **Existing tests checked and kept,** each with why they still pass.

Then attach each test to the task it proves. A phase is done when its tests and every earlier phase's tests pass. The last phase only checks that every test exists.

This step is often the most valuable. Every existing test is a caller of the code being changed, so the inventory reviews the design a second time, from the side of the code that uses it.

> **Worked example:** 37 new tests, 4 altered and 1 removed. The inventory found three design holes no earlier step had caught: the save guard could be bypassed through a base class, test helpers would deadlock the commands they run, and fixture copies would carry stale lock records.

### 6. Pause, Then Compare Before and After
Leave the plan for a while, then ask the agent two things: how the plan differs from its first proposal, and whether it actually improved. Have it name what was gained and what it costs.

The plan lives in git. Every settled point survives the pause, whether it lasts a night or a weekend. The only rush is to get the design right, not to start implementing.

> **Worked example:** after a night's pause, the comparison showed that the first proposal would not have prevented the problem it was written for.

### 7. Run One Review Round
Have a second agent review the finished plan. Check each finding against the code before it goes in. Answering a review often turns up more findings.

> **Worked example:** four findings from the reviewer were accepted, and the planning agent found two more while answering.

### Throughout: Commit Settled Points, Park Open Ones
- Commit each point once it is agreed:
  ```bash
  aapp plan commit P-<n> "<what changed>"
  ```
  Never commit in the middle of a disagreement.
- A point not yet settled goes into §5 as an open question. `aapp freeze` refuses while one is open.
- Before freezing, re-check the plan against plans settled after it. Where Target Files overlap:
  ```bash
  aapp plan conflict-check P-<n> P-<m>
  ```

## 💡 Why It Works
AAPP stands for **Asymmetric Agent Planning Protocol**. Effort goes into the design first, and implementation follows a settled plan. Settled design is committed, so time spent on it is never lost. Implementation then runs fast, because nothing is left to decide. That is how a 65-task plan landed in one evening.

Not every part of the example carries over. In the example, the design changed halfway because the developer had a better idea than the one the agent proposed, and plain-words explanations exposed the agent's thinking so it could be corrected. In many plans, the agent's first or second proposal is good. What carries over is the method: one point at a time, with its reason.

## ⚠️ Critical Invariants & Gotchas
- **Passing the freeze gate doesn't make a plan ready.** The gate checks form, not agreement with the code.
- **A finding outside the plan's job is an issue,** not a new task in the plan.
- **Commit only settled points.** A half-agreed design in git looks settled to the next session.
- **A test inventory that leaves out the kept tests misses the callers that break.**

## 🔗 Related References
- 🍳 [Recipe: Planning a Plan Group](planning-a-plan-group.md)
- 🍳 [Recipe: Failure-First TDD Workflows](tdd-failure-assertions.md)
- ⚡ [CLI Cheatsheet](../../../CHEATSHEET.md)

## 🧭 Continuous Navigation
- 🍳 [Cookbook Catalog](../../../COOKBOOK.md)
- 📖 [Technical Manual](../../../MANUAL.md)
- 🏠 [Repository Overview](../../../README.md)
