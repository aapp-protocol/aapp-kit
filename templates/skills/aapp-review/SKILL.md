---
name: aapp-review
description: Review a plan. In design, through its RFC; in development or implemented, through signed findings the implementer answers with fixes before done.
disable-model-invocation: false
argument-hint: "[plan-id or topic-slug]"
---

# AAPP Review

Review one plan, or a topic that has no plan yet. The plan's Status decides the kind of review; the `aapp review` verb enforces it.

## Execution Procedure

### Step 1: Read the Status
1. Run `aapp help review` once, then `aapp plan status <id>` and read the plan's Status.
2. **No plan yet** (a topic or a pickup idea): go to Step 2 with its slug.
3. **🟣 Under Review or 📝 Refining:** a design review (Step 2).
4. **⚡ In Development or 🏁 Implemented:** an implementation review (Step 3).
5. **🔷 Frozen, 🟥 BLOCKED, ✅ Done:** stop; tell the user the plan is not open to review in that Status.

### Step 2: Design review (the plan's RFC)
1. Create the RFC once: `aapp review draft <id>` (or `aapp review draft <slug>` for a topic). It is a local file in `.plans/pickup/scratch/review/`, never committed. If it exists, open it instead. Read its *How to take part* block for governance-mode and RFC-specific rules.
2. Read the plan, then check every claim it makes against the code: the files, functions and behaviour it relies on. `.plans/pickup/scratch/<plan-id>.md`, the refine checklist, helps here: read it through before finishing the review.
3. Fill §2 with the current state you checked, and append one signed block to §3: `### <date> — <agent> (<vendor>, <model>) — <subject>`, each finding checked against the code. Never edit another block.
4. Never write §4: decisions are the user's (or orchestrator's), recorded from their own words. User directions and §4 decisions remain open to counter-argument in §3 (with reason and alternative); never silently comply and never rewrite §4.
5. Report the findings to the user in chat, short, as options to refine the plan, keeping its defaults. Never edit the plan until explicitly instructed to carry §4 decisions into it, through its usual commit.

### Step 3: Implementation review (findings and fixes)
1. Read the plan's §2 (design) and §4 (Target Files), then the code it changed (`aapp plan status <id>` lists the commits).
2. For each defect, flag one finding, from any checkout:
   ```bash
   aapp review flag <id> [ file <path> ] "<what is wrong, where, why>"
   ```
   Name the `file` the finding is about. A file outside the plan's Target Files is marked as needing an amendment: **never open the amendment request yourself**; the implementer does.
3. Do not fix anything: the implementer answers each finding from the plan's own checkout:
   - `aapp review fix <id> F<n> "<task>"`: a task in §8 (name its amendment request as `(R<n>)` when the file is outside the targets);
   - `aapp review fix done <id> F<n>`: the task done;
   - `aapp review fix decline <id> F<n> "<reason>"`: declined, with the reason.
4. The Status follows the findings: a finding flagged on a 🏁 Implemented plan takes it back ⚡ In Development; the last finding settled (`fix done` or `fix decline`) on a plan whose §3 tasks are all ticked turns it 🏁 Implemented again. The command's message names the switch.
5. `aapp review check <id>` lists what is still open (exit 1); a `pre-done` gate that runs it refuses `done` until every finding is answered.
6. Report the findings flagged to the user.

---
*Canonical Specification: Refer to `.agents/AGENTS.md` for full protocol governance.*
