---
title: Three-Tier Document Governance Model
description: Templates read from the kit, managed documents with HTML delimiter blocks, and project data in AAPP.
---

# 📜 Three-Tier Document Governance Model

AAPP keeps the kit's files and the project's files apart, across upgrades and re-initializations. Templates stay in the kit and are never copied into a project; what `aapp init` writes into a project is either a managed document, whose kit block it refreshes, or project data, which it never overwrites.

---

## Templates, Managed Documents and Seeds

```text
┌────────────────────────────────────────────────────────────────────────┐
│  TEMPLATES (the kit's, read in place, never copied)                    │
│   • templates/documents/  plan, group plan and RFC templates           │
│   • templates/checklists/ the checklists the kit renders               │
│   Strategy: replaced by every `aapp install`; never edited.            │
├────────────────────────────────────────────────────────────────────────┤
│  TIER 2: MANAGED DOCUMENTS (from templates/seeds/)                     │
│   • .agents/AGENTS.md   • .plans/pickup.md                             │
│   • .plans/release/release_checklist.md                                │
│   Strategy: copied when absent; then only the block between the        │
│   protocol markers is refreshed. The rest is the project's.            │
├────────────────────────────────────────────────────────────────────────┤
│  TIER 3: PROJECT DATA (from templates/seeds/)                          │
│   • .plans/ISSUES.md      • .plans/issues_road_map.md                  │
│   • .plans/plans_road_map.md   • .plans/done/000-archive-ledger.md     │
│   • .agents/CODEMAP.md    • .agents/PROJECT.MD   • ARCHITECTURE.md     │
│   Strategy: copied once when absent. NEVER overwritten.                │
└────────────────────────────────────────────────────────────────────────┘
```

---

## Templates

The documents the kit renders again and again live only in the installed kit, under `templates/`, and are read through one resolver (`AAPP::Paths::template_path`):
- `templates/documents/plan-template.md`, `group-template.md`, `rfc-template.md`
- `templates/checklists/` (the checklists the kit writes for agents)

No project holds a copy, so nothing drifts. `aapp install` replaces the installed `templates/` on every upgrade: never edit them. A project customizes in two places:
- **Its own rules for agents:** `.agents/PROJECT.MD` (project-owned, never synced, read by every agent).
- **The shape of new plans:** an `on-refine` handler for kind `draft` edits the new plan inside the draft's commit ([Shaping New Plans](04-plugin-and-hook-engine.md#shaping-new-plans)).

The hook engines in `.githooks/` (`aapp-*`, `blast-radius-guard`) and the kit's skills are links to the installed kit, ignored by Git: an upgrade reaches them at once, and `aapp init` sets them in each clone. The hook wrappers (`pre-commit` and the others), the hook registry and the Claude settings are files of the project, written by `aapp init`.

---

## Tier 2: Managed Documents

Managed documents hold a kit-managed protocol block and the project's own text around it:
- `.agents/AGENTS.md` (agent rules and behavioral contracts)
- `.plans/pickup.md` (unstructured brainstorms and incoming ideas)
- `.plans/release/release_checklist.md` (the kit's versioning conventions in the block; the project's own release steps, deploy commands and hooks outside it)

### Protocol Delimiter Markers
AAPP manages protocol sections strictly between standardized HTML comments:

```markdown
<!-- AAPP-PROTOCOL:START v1.0.0 -->
<!-- DO NOT EDIT THIS BLOCK DIRECTLY - IT IS MANAGED BY AAPP INIT. PLACE CUSTOM RULES OUTSIDE. -->

## 🚦 Code Verification & Changelog Rule
...

<!-- AAPP-PROTOCOL:END -->
```

During every `aapp init`:
- Content inside `<!-- AAPP-PROTOCOL:START -->` ... `<!-- AAPP-PROTOCOL:END -->` is replaced with the kit's current block, so the managed blocks follow the kit as it evolves.
- Everything outside the markers (custom persona rules, organization-specific linters, brainstormed ideas, release steps) is preserved byte-for-byte.
- A START marker without its END marker is reported and the file left as it is.

---

## Tier 3: Project Data

Live ledgers, roadmaps and project ownership documents belong exclusively to the project:
- `.plans/ISSUES.md` (active issue ledger)
- `.plans/issues_road_map.md` (work queue)
- `.plans/plans_road_map.md` (plans queue)
- `.plans/done/000-archive-ledger.md` (archive ledger)
- `.agents/CODEMAP.md` (repository architecture and ownership map)
- `.agents/PROJECT.MD` (project-specific domain rules)
- `ARCHITECTURE.md` (system constraints)

**Invariant**: `aapp init` and `aapp upgrade` **NEVER** overwrite Tier 3 files. If they already exist, they are preserved untouched.

**Settings on this page:** [Release & Templates](03-configuration-matrix.md#release--templates)

## 🧭 Continuous Navigation
- 📖 [Technical Manual](../../MANUAL.md)
- 🍳 [Cookbook Catalog](../../COOKBOOK.md)
- 🏠 [Repository Overview](../../README.md)
