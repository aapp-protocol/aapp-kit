---
title: "Planning a Plan Group"
description: "How to decompose large architectural initiatives into aligned, sequential or parallel plan groups."
category: "workflows"
difficulty: "advanced"
tags: [plan-groups, architecture, planning, decomposition, alignment]
---

# 🍳 Recipe: Planning a Plan Group

## 🎯 Goal
Decompose a large, multi-faceted architectural refactor or epic into a cohesive **Plan Group**: growing related blueprints organically, aligning shared decisions across members, ordering execution waves, and catching interface drift before code touches disk.

## 📋 Prerequisites
- A complex architectural feature or refactor spanning multiple domains or sessions.
- An initialized AAPP repository.

## 🛠️ Step-by-Step Instructions

### 1. Start from One Seed Plan
Begin with a single blueprint for the core initiative:
```bash
aapp draft epic-architecture
```
As you refine the technical blueprint in Section 2, watch for natural fault lines:
- A change that touches two completely different subsystems.
- A foundation (e.g. schema migration or protocol spec) that must freeze before consumer code can be written.
- A task that is too large for a single focused session.

### 2. Split When a Gap Appears
Rather than letting a blueprint swell beyond readable bounds, split out a sibling plan:
```bash
# Sibling 1: Foundational protocol / data structures
aapp draft epic-part-1-protocol

# Sibling 2: CLI integration & daily verbs
aapp draft epic-part-2-cli

# Sibling 3: Documentation & recipes
aapp draft epic-part-3-docs
```

### 3. Establish the Group Blueprint
Draft the group plan, then place each sibling in it, with a one-line description:
```bash
aapp group draft epic
aapp group add P-72 P-73 last "the protocol and its types; lands first"
aapp group add P-72 P-74 last "the CLI and its verbs"
aapp group add P-72 P-75 after P-74 "the documentation, on the shipped system"
```
Each `group add` writes the member's line in the group's `## 3. Members & Order` and its `* **Members:**`; `aapp group order` moves one, `aapp group remove` takes one not started out. In the group plan:
1. **Shared Decisions** (`## 2.`): common conventions (naming standards, error types, exit codes) in one place.
2. **Order with Reasons** (`## 3.`): the member lines, and which can run in parallel and which wait for others.
3. **End-State Architecture** (`## Architecture & Codemap`): every changed section of `ARCHITECTURE.md` and `.agents/CODEMAP.md`, whole. Everything above `<!-- AAPP-GROUP-SPEC:END -->` is the specification a member reads (`aapp group spec P-72`).
4. **Where Members Land** (`* **Landing:**`): choose before freeze. Keep `feature` (the default) when members only work together: they land on the group's feature branch and reach the parent at the group's `done`. Choose `parent` when they are independent plans under one architecture: `aapp group landing P-72 parent` cuts no feature branch, and each member lands on the parent with its own `done`.

### 4. Carry Decisions to Every Member at Once
When an architectural decision evolves during review:
- Update the master group blueprint immediately.
- Refine each member plan (`aapp plan commit <id> "<what>"`) to align target files and interfaces before freezing.
- Never allow one member plan to proceed on outdated assumptions.

### 5. Run Verification Checks
Catch mistakes before freezing or starting:
```bash
# 1. Verify target files do not collide unexpectedly
aapp plan conflict-check P-72A P-72B

# 2. Check which group plans are free to start
aapp plan conflict-free P-72

# 3. The member pipeline, and the group's integrity
aapp group P-72
aapp group check P-72
```
Once frozen, `aapp group start P-72` cuts its feature branch; each member starts from it, reads `aapp group spec P-72`, and lands there with its `done`. `aapp group done P-72` lands the group on its parent once every member is archived. A `parent` group's start cuts nothing: members start from the parent and land there, and `aapp group done P-72` writes the group's sections and changelog entry on the parent.

### 6. When Is Planning Done?
Planning for the group is done when:
- Every member plan has `Status: 🔷 Frozen`.
- Every member has resolved all Open Questions.
- Blast radius target files are disjoint or strictly ordered by wave.
- `aapp status` reports no planning health errors.

## ⚠️ Critical Invariants & Gotchas
- **Never Cross-Amend in Development**: Once a member starts (`⚡ In Development`), never edit its blueprint from another session's worktree. Amend it only from within its own checkout. A file or correction outside a started member goes through the group's amendments ledger: see [Group Amendments](../../reference/16-group-amendments.md).
- **Clean Breaks Over Shims**: If a plan group migrates an API, enforce clean breaks across all member plans. Do not introduce temporary compatibility wrappers between group phases unless explicitly justified in Section 2.

## 🔗 Related References
- 📖 [Technical Manual: Plan Lifecycle Governance](../../../MANUAL.md#plan-lane-governance)
- 🍳 [Recipe: Multi-Agent Worktrees](multi-agent-worktrees.md)
- 🍳 [Recipe: TDD Failure Assertions](tdd-failure-assertions.md)
- 🍳 [Recipe: Refining a Plan to Freeze](refining-a-plan-to-freeze.md)

## 🧭 Continuous Navigation
- 🍳 [Cookbook Catalog](../../../COOKBOOK.md)
- 📖 [Technical Manual](../../../MANUAL.md)
- 🏠 [Repository Overview](../../../README.md)
