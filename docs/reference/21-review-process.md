---
title: Review Process
description: Design reviews via local RFCs (aapp review draft) and implementation reviews via signed findings, fixes, and pre-done checks (flag, fix, check).
---

# 🔍 21. Review Process

AAPP separates **Design Review** (while a blueprint is open for design) from **Implementation Review** (while a blueprint is in development or implemented). The plan's `Status` enforces which phase is active; `/aapp-review` follows the same split.

| Plan Status | Phase | Entry Command | Where Output Lives |
| :--- | :--- | :--- | :--- |
| `🟣 Under Review`, `📝 Refining`, or no plan yet | **Design Review** | `aapp review draft ( <id> \| <slug> )` | `.plans/pickup/scratch/review/` (local, not committed) |
| `⚡ In Development` or `🏁 Implemented` | **Implementation Review** | `aapp review flag <id> [ file <path> ] "<finding>"` | `## 🔍 7. Implementation Review` & `## 🧩 8. Review Fixes` in the plan |
| `🔷 Frozen`, `🟥 BLOCKED`, `✅ Done` | **Closed to Review** | — | Refused (`check` remains readable) |

---

## 1. Design Review (RFCs)

Use `aapp review draft` before `aapp freeze` to stress-test a plan's architecture, callers, defaults, and Blast Radius:
```bash
aapp review draft P-204      # RFC for a plan in Under Review or Refining
aapp review draft my-topic   # RFC for a topic or pickup idea with no plan yet
```
- **Storage & lifecycle:** Writes `.plans/pickup/scratch/review/p<n>-<slug>-rfc.md` (or `<slug>-rfc.md`) from `templates/documents/rfc-template.md`. Because `.plans/pickup/` is local and ignored by Git, RFCs are never committed, and `aapp done` / `aapp abort` automatically clean up a plan's RFCs unless `keep-review` is passed.
- **Five sections:**
  1. `## 1. Scope & Question` — what is being reviewed (for a topic slug, quotes the matching open line in `pickup.md`).
  2. `## 2. Current State` — facts verified directly against the codebase (files, functions, defaults, callers).
  3. `## 3. Findings Log` — append-only, signed blocks (`### <date> — <agent> (<vendor>, <model>) — <subject>`). Reviewers never edit another agent's block.
  4. `## 4. User Decisions` — recorded only from the user's (or orchestrator's) own words (`D<n>`). Directions and `D<n>` decisions remain open to counter-argument in §3 (with reason and alternative).
  5. `## 5. Carried Into Plans` — records which plans absorbed each settled decision, because nothing a plan relies on may remain only in `.plans/pickup/`.
- **Mode-aware guidance:** `aapp review draft` reads `aapp.governance` (`hitl`, `lax`, `strict`, `autonomous`) and renders the corresponding participation and stopping guidance into the RFC header ([20. Lifecycle Governance](20-lifecycle-governance.md)).

---

## 2. Implementation Review (`flag` → `fix` → `check`)

Once a plan is `⚡ In Development`, design findings are closed and review shifts to signed findings in the plan file itself. A plan whose work is finished is `🏁 Implemented`: ready for review or `done`, and still open to findings.

### Flagging Findings (`aapp review flag`)
Any checkout may flag a defect in an in-development or implemented plan:
```bash
aapp review flag P-12 file lib/Parser.pm "missing null guard in parse()"
```
- Appends `- **F<n>** <date> · <reviewer> · \`<path>\` · <finding> — open` under `## 🔍 7. Implementation Review` (creating §7 on first use, or `## Implementation Review` beside a custom `## 7.` section) in a single `.plans/` commit `plan(review): <id> F<n> flagged`.
- **Reopens:** a finding flagged on a `🏁 Implemented` plan takes it back `⚡ In Development`, in the same commit; the message says `P-12 is back ⚡ In Development.`
- **Outside Target Files:** If `file <path>` is not in the plan's `### 📂 Target Files`, the finding is marked `` `<path>` (outside targets: needs an amendment) ``. The reviewer never opens an amendment request; the implementer does.

### Answering Findings (`aapp review fix`)
Only the checkout/worktree that owns the plan answers findings:
```bash
aapp review fix P-12 F1 "add guard and unit test"
aapp review fix done P-12 F1
aapp review fix decline P-12 F1 "already handled by caller"
```
- `fix <id> F<n> "<task>"` appends `- [ ] F<n>: <task>` under `## 🧩 8. Review Fixes` and sets `F<n>` to `planned` (`plan(review): <id> F<n> planned`).
- `fix done <id> F<n>` ticks the task and sets `F<n>` to `done` (`plan(review): <id> F<n> done`). For a finding outside Target Files, the task must name its amendment request `(R<n>)`, and `fix done` refuses until `R<n>` has landed (`committed`, `landed`, `closed · landed`, or `applied`).
- `fix decline <id> F<n> "<reason>"` sets `F<n>` to `declined: <reason>` (`plan(review): <id> F<n> declined`).
- **Settling all returns:** when the last finding is settled (`done` or `declined`, every §8 task ticked) and every §3 task is ticked (in atomic commit mode, with its commit recorded), the plan turns `🏁 Implemented` again in the same commit. While a Target File is uncommitted, that last answer is refused, naming the files: commit the fix first.

### Checking Readiness (`aapp review check`)
```bash
aapp review check P-12
```
- Read-only check usable in any status. Exits `0` (`review check: <id> clear`) when the plan has no §7 or every finding is `done`/`declined` and every §8 task is ticked; exits `1` listing open/planned findings and unticked tasks so a `pre-done` gate hook can block `aapp done`.

---

## 3. Telemetry Events

When `aapp.logFile` is configured, `aapp review` emits:
- `review.draft` (`target`, `file`)
- `review.flag` (`plan_id`, `finding`, `file`, `outside_targets`)
- `review.fix` (`plan_id`, `finding`, `action`: `task`, `done`, or `decline`)

---

## 🧭 Continuous Navigation
- 📖 [Technical Manual](../../MANUAL.md)
- 🏛️ [Lifecycle Governance](20-lifecycle-governance.md)
- 🍳 [Plan & Code Review Recipe](../recipes/workflows/plan-and-code-review.md)
- 🏠 [Repository Overview](../../README.md)

