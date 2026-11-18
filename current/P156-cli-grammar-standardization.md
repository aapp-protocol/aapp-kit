# 🗺️ Plan P-156: Unified CLI Grammar Standardization & Subsystem Alignment
* **Created:** 2026-11-12 | **Last Refined:** 2026-11-18
* **Target Issue / Milestone:** none
* **Plan ID:** P-156
* **Changelog:** Changed: unify kit-wide CLI grammar with strict free-text-last parsing and action-target consistency; plans commit subjects name their event
* **Commit Mode:** microcommits
* **Changelog Mode:** plan
* **Status:** 🟣 Under Review
* **Base:** none
* **Group:** P-111
* **Commits:** none
<!-- AAPP-PROTOCOL:START v0.9.0 -->
<!-- DO NOT EDIT THIS BLOCK DIRECTLY - IT IS MANAGED BY AAPP INIT. PLACE CUSTOMIZATIONS OUTSIDE. -->
<!-- Status must be exactly ONE of: 🟣 Under Review | 📝 Refining | 🔷 Frozen | ⚡ In Development | 🟥 BLOCKED | ✅ Done
     The pre-commit hook and write-guard read this line. A 🔷 Frozen plan is an approved backlog
     specification. A ⚡ In Development plan enforces the locked blast radius during implementation.
     A plan whose Status says BLOCKED grants no commit rights at all. A ✅ Done plan is archived in
     .plans/done/ and records terminal completion in the archive ledger. -->

> ### ⚡ Critical Execution Invariants (Read Before Writing Code)
> 1. **Blast Radius Lock**: You are strictly confined to the files listed under `### 📂 Target Files`. If write-guard refuses an edit, **do NOT bypass it** with shell scripts or sed — ask the user to add the file to Target Files first.
> 2. **Changelog Requirement**: Every commit touching source code **must** update `CHANGELOG.md` (or `.plans/CHANGELOG.md`). Run syntax checks and automated tests *before* updating the changelog.
> 3. **Attribution Trailer**: Respect configured repo attribution (`git config aapp.aiAttribution`: `none | lax | strict | notes`). When operating in `lax` or `strict` mode, AI commits must carry standard emailless semantic trailers (`AI-Agent:`, `AI-Vendor:`, `AI-Model:`). Synthetic emails are forbidden.
> 4. **Plan-Bound Commits**: Commit implementation with `aapp commit "<msg>" [agent <Agent> vendor <Vendor> model <Model>] [note "<text>"]` (or set `AAPP_AGENT_*`) so the plan records its commits. Never stage or commit the plan file yourself — the helper commits it alone. `aapp done` archives only recorded work.
> 5. **Mid-Execution Bugs**:
>    - *Non-blocking* (a bug, gap or stale text, including outside your Target Files): do not fix it; log it as an issue (`aapp issue log <sev> <type> "<symptom>" file <path>…`) and continue your plan.
>    - *Blocking and unrelated to this plan's change* (even in one of your own Target Files): run `aapp issue hotfix "<text>" file <path>…` (add `plan` when it clearly needs its own plan) and stop; it logs the issue, queues it and blocks this plan (in a single checkout it also stashes your uncommitted work in those files). The fix runs in the main checkout (`aapp issue fix next-blocker`).
>    - *Caused by this plan's change, or in code it must rewrite anyway*: that is plan work; fix it here.
> 6. **User Documentation Sync**: If your implementation introduces or alters user-facing behavior, CLI commands/options, configuration flags, or operational workflows, you **must** update documentation in accordance with the locations and conventions defined in `.agents/PROJECT.MD` (e.g. `MANUAL.md`, `README.md`, or `docs/`). End users and adopters must never be left guessing about new or changed system behavior. Documentation files and `.agents/PROJECT.MD` are always-allowed workspace invariants.
> 7. **Architecture & Codemap Sync**: If your implementation introduces new files, functions, CLI verbs, or alters architectural boundaries, you **must** update `ARCHITECTURE.md` and `.agents/CODEMAP.md` (or repo-root `CODEMAP.md`). Both files are always-allowed workspace invariants. A group member (`* **Group:**`) leaves both to its group plan's `## Architecture & Codemap` section, which the group's `done` applies.
> 8. **Fail-Closed Invariant**: Silent fallbacks (`|| true`, `|| pwd`, unchecked defaults, empty catch blocks) are strictly prohibited. Every operation must fail closed with a clear diagnostic unless a fallback is explicitly justified in code comments and registered under §2's Fallback Inventory.
<!-- AAPP-PROTOCOL:END -->

---

## 1. Context & Architectural Goal

While the kit largely adheres to a "noun-first" CLI philosophy under `lib/AAPP/Runner/`, the parameter sequencing across individual commands exhibits notable inconsistencies and ergonomic defects:
1. **Inverted Action and Target**: Some commands position the action after the target (e.g. `aapp issue fix <num> abort`), where `abort` is the operative verb but reads like an option under `fix`.
2. **Ambiguous Dual Semantics**: `aapp issue abort <num>` currently withdraws and archives an issue, while `aapp issue fix <num> abort` drops the open fix worktree while keeping the issue queued. Having two different abort semantics causes confusion and data-loss risks.
3. **Keyword and Free-Text Collisions**: Free-text arguments compete with subcommand keywords for the same parameter slot. For instance, `aapp pause <reason>` versus `aapp pause status` required fragile workarounds so that a pause reason of `"status"` was not misparsed as the `status` inspection subcommand.
4. **Scattered Free-Text Placement**: Free text appears in different positional slots across commands:
   - At position 1: `aapp commit "<msg>" amendment <n>`, `aapp issue hotfix "<text>" file <path>...`
   - In the middle: `aapp group request <gid> "<why>" file <path>`
   - At the end: `aapp group refuse <gid> <n> "<reason>"`, `aapp issue note <num> "<text>"`
5. **Rigid Positional Chains**: `aapp issue log <sev> <type> "<symptom>"` enforces a strict positional slot sequence that forces the user to remember arbitrary parameter positions.

**Goal:** Establish a single, kit-wide deterministic grammar:
```text
aapp <noun> <action> <target> [<keyword> <value>]... ["free text"]
```
- Standardize all command parsers in `lib/AAPP/Runner/` to follow this grammar.
- Separate `issue abort <num>` (drop fix worktree) from `issue withdraw <num>` (archive issue to done ledger).
- Disambiguate `aapp pause` by introducing `aapp pause hold ["<reason>"]`.
- Ensure free text strictly comes last across all command domains, completely eliminating collision bugs and simplifying CLI documentation for P-137.

---

## 2. Technical Blueprint

### 2.1 The Universal Deterministic Grammar Rule
All kit commands follow the canonical 5-part structure:
```text
aapp <noun> <action> <target> [<keyword> <value>]... ["free text"]
```
1. **Noun**: Top-level dispatcher namespace (`issue`, `plan`, `group`, `pickup`, `review`, `pause`, `commit`, `status`).
2. **Action**: The operative subcommand verb immediately following the noun (`log`, `abort`, `withdraw`, `fix`, `close`, `add`, `order`, `hold`, `draft`, `freeze`, `start`, `done`).
3. **Target**: The primary subject of the operation (`<id>`, `<num>`, `<slug>`, `<path>`) immediately following the action.
4. **Keyword/Value Pairs**: Options, flags, and keyword pairs (`file <path>`, `for <owner>`, `land now`, `before <id>`, `cat <category>`) parsed in any order.
5. **Free Text**: Positional, unkeyed prose strings (commit messages, reasons, lease rationales, symptoms, note bodies) placed strictly at the end of the argument string.

### 2.2 Comparative Grammar Matrix

| Domain | Current Command | Corrected Unified Command | Grammar Defect & Correction |
| :--- | :--- | :--- | :--- |
| **Issue Fix Abort** | `aapp issue fix <num> abort` | `aapp issue abort <num>` | **Inverted action & redundancy**: `abort` was trailing behind `<num>` under redundant `fix`. Restored to `<noun> <action> <target>`. |
| **Issue Withdrawal** | `aapp issue abort <num>` *(archived issue)* | `aapp issue withdraw <num> ["<reason>"]` | **Ambiguous dual semantics**: Clarified `abort` (drops open fix, keeps issue queued) vs `withdraw` (retires/archives issue to done ledger). |
| **Issue Logging** | `aapp issue log <sev> <type> "<symptom>" [file <path>]... [note "<text>"]` | `aapp issue log [sev <sev>] [type <type>] [file <path>]... [note "<text>"] "<symptom>"` | **Rigid positional chain**: `<sev>` and `<type>` slots preceded free text; made keyword-optional with symptom strictly last. |
| **Issue Hotfix** | `aapp issue hotfix "<text>" [plan] [file <path>]...` | `aapp issue hotfix [plan] [file <path>]... "<text>"` | **Free text first**: Symptom string preceded options; moved strictly to end. |
| **Issue Closing** | `aapp issue close <num> [why "<text>"]` | `aapp issue close <num> ["<why>"]` | **Conforms**: Target `<num>`, free text reason optionally bare at end. |
| **Issue Queueing** | `aapp issue queue <num> [urgent \| normal \| low \| top \| before <id> \| remove]` | `aapp issue queue <num> [urgent \| normal \| low \| top \| before <id> \| remove]` | **Conforms**: Target `<num>`, options follow. |
| **Issue Notes** | `aapp issue note <num> "<text>"` | `aapp issue note <num> "<text>"` | **Conforms**: Target `<num>`, free text note last. |
| **Code Commit** | `aapp commit "<msg>" [agent <A>] [note "<text>"]` / `aapp commit amendment <n> "<msg>"` | `aapp commit [amendment <n>] [agent <A>] [vendor <V>] [model <M>] [note "<text>"] "<msg>"` | **Variable text position**: Message slot varied between index 0 and 2; free text `"<msg>"` placed strictly at end. |
| **Pause Circuit** | `aapp pause "<reason>"` vs `aapp pause status` | `aapp pause hold ["<reason>"]` / `aapp pause status` / `aapp pause resume` | **Keyword/subcommand collision**: Bare reason `"status"` collided with status subcommand; disambiguated with explicit `hold`. |
| **Pickup Add** | `aapp pickup add "<title>: <text>" [cat <category>]` | `aapp pickup add [cat <category>] "<title>: <text>"` | **Free text before options**: Category option previously followed message; options moved before free text. |
| **Pickup Edit** | `aapp pickup edit <id> "<title>: <text>"` | `aapp pickup edit <id> [cat <category>] "<title>: <text>"` | **Conforms**: Target `<id>`, options, free text last. |
| **Plan Drafting** | `aapp draft <slug> [issue <num>] [group <gid>] [why "<text>"]` | `aapp plan draft <slug> [issue <num>] [group <gid>] [why "<text>"]` | **Noun elevation**: Consolidated standalone lifecycle verb under `plan` noun hierarchy (`aapp plan draft`). |
| **Plan Abort** | `aapp plan abort <id> [reason "<text>"] [force] [keep-branch]` | `aapp plan abort <id> [force] [force-cleanup] [keep-branch] [confirm] ["<reason>"]` | **Keyword vs bare text**: Allows bare free text reason strictly at end without requiring `reason` keyword. |
| **Plan Restore** | `aapp plan restore <id> [group <gid>] [reason "<text>"]` | `aapp plan restore <id> [group <gid>] ["<reason>"]` | **Free text last**: Allows bare free text reason strictly at end. |
| **Plan Commit** | `aapp plan commit <id> "<what changed>"` | `aapp plan commit <id> "<what changed>"` | **Conforms**: Target `<id>`, free text message last. |
| **Plan Closes** | `aapp plan closes add <id> <num>` | `aapp plan closes <id> (add \| remove) <num>` | **Target placement**: Target `<id>` moved before action token. |
| **Review Finding** | `aapp review flag <id> file <path> line <n> "<finding>"` | `aapp review flag <id> file <path> line <n> "<finding>"` | **Conforms**: Target `<id>`, keywords, free text finding last. |
| **Review Fix** | `aapp review fix <id> <n> "<fix>"` | `aapp review fix <id> <n> "<fix>"` | **Conforms**: Target `<id>`, item `<n>`, free text fix last. |

### 2.3 Sub-Parser Architecture & Unpacker Helpers
In `lib/AAPP/Runner/`, runner modules implement deterministic unpacking:
1. Extract free text if trailing:
   ```perl
   my $free_text = (@args && $args[-1] !~ /^(?:--?[a-zA-Z]|urgent|normal|low|top|last|before|after|all|force|plan|keep-branch)$/)
                 ? pop @args : undef;
   ```
2. Extract action and target from the head of `@args`.
3. Process remaining `@args` as key/value pairs or boolean flags.

### 2.4 Commit Subjects Name Their Event
A plans commit subject is `<noun>(<event>): <text>`: `<noun>` is the noun of the verb that wrote it, `<event>` the word that ran, so `git log --grep '<noun>(<event>)'` finds every such event. `refine` stays the event of a plain text edit (`aapp plan commit`).

| Verb | Current Subject | Corrected Subject |
| :--- | :--- | :--- |
| `aapp plan block` / `unblock` | `plan(refine): <id> blocked on #<n>` / `unblocked from #<n>` | `plan(block): <id> on #<n>` / `plan(unblock): <id> from #<n>` |
| `aapp plan rename` | `plan(refine): <id> renamed to <file>` | `plan(rename): <id> to <file>` |
| `aapp plan join` / `leave` | `plan(refine): <id> joins group <g>` / `leaves group <g>` | `plan(join): <id> to group <g>` / `plan(leave): <id> from group <g>` |
| `aapp plan closes` | `plan(refine): <id> <what>` | `plan(closes): <id> <what>` |
| `aapp plan tdd` | `plan(refine): declare failure tests for <id>` | `plan(tdd): <id> declare failure tests` |
| `aapp plan queue` | `roadmap: queue <id>` / `roadmap: queue <id> removed` | `plan(queue): <id> …` / `plan(queue): <id> removed` |
| `aapp pickup add` / `edit` / `delete` / `commit` | `plan(refine): pickup …` | `pickup(add): …` / `pickup(edit): …` / `pickup(delete): …` / `pickup(commit): …` |

The `issue(…)`, `plan(draft|freeze|start|done|abort|restore|amend|review|record)` subjects already match and stay.

### 🔄 Migration & Compatibility Strategy
- **Compatibility Mode**: `Clean Break`
- **Fallback Inventory**: `None (Clean Break)`
- Per project rules, clean break is mandatory during the Perl port. Legacy ambiguous command invocations (such as `aapp issue fix <num> abort` or `aapp pause <reason>` without `hold`) are retired cleanly without dual-syntax shim regexes.

---

## 🔨 3. Implementation Steps & Execution Checklist

### Phase 1: Canonical Specification
- [ ] Task 1.1: Author comprehensive CLI grammar specification in `lib/docs/core/cli-grammar.md` (`NEW FILE`) defining the 5-element sequence, unpacker logic, and comparative matrix.

### Phase 2: Issue Lane Refactoring
- [ ] Task 2.1: Update `lib/AAPP/Runner/Issue/Abort.pm` so `aapp issue abort <num>` drops active fix worktrees without archiving the issue.
- [ ] Task 2.2: Implement `lib/AAPP/Runner/Issue/Withdraw.pm` (`NEW FILE`) for `aapp issue withdraw <num> ["<reason>"]` archiving issues to the done ledger.
- [ ] Task 2.3: Update `lib/AAPP/Runner/Issue/Log.pm` to accept `sev <S>` and `type <T>` keyword options, placing symptom free-text strictly at the end.
- [ ] Task 2.4: Update `lib/AAPP/Runner/Issue/Hotfix.pm` to position free-text symptom strictly last after options.
- [ ] Task 2.5: Remove deprecated `fix <num> abort` routing from `lib/AAPP/Runner/Issue/Fix.pm`.

### Phase 3: Commit, Pause & Pickup Refactoring
- [ ] Task 3.1: Update `lib/AAPP/Runner/Commit.pm` to parse trailing free-text commit message after keyword options.
- [ ] Task 3.2: Update `lib/AAPP/Runner/Pause.pm` to require `aapp pause hold ["<reason>"]`, completely separating pause activation from `status` and `resume`.
- [ ] Task 3.3: Update `lib/AAPP/Runner/Pickup/Add.pm` to position idea free text strictly last after `[cat <category>]`.

### Phase 4: Verification & Contracts
- [ ] Task 4.1: Author unit test `t/core/cli_grammar.t` (`NEW FILE`) verifying grammar conformance, unpacker edge cases, and clean break enforcement across all updated runners.
- [ ] Task 4.2: Update contracts in `lib/docs/verbs/{issue,commit,pause,pickup,plan}.md`.
- [ ] Task 4.3: Verify `./aapp test strict quiet` passes across all test suites.

### Phase 5: Commit Subjects (§2.4)
- [ ] Task 5.1: `plan(block|unblock|rename|join|leave|closes|tdd):` subjects in `lib/AAPP/Runner/Plan/{Block,Unblock,Rename,Join,Closes,Tdd}.pm`.
- [ ] Task 5.2: `plan(queue):` subjects in `lib/AAPP/Runner/Plan/Queue.pm`.
- [ ] Task 5.3: `pickup(add|edit|delete|commit):` subjects in `lib/AAPP/Runner/Pickup/{Add,Edit,Delete,Commit}.pm`.
- [ ] Task 5.4: `t/verb/plan/rename.t` and `t/verb/plan/tdd.t` assert the new subjects; `lib/docs/verbs/plan.md` and `lib/docs/verbs/pickup.md` name them.
- [ ] Task 5.5: The lifecycle prefix table in `templates/AGENTS.md` lists the new prefixes.

---

## 💥 4. Blast Radius & System Boundaries

### 📂 Target Files (Modifications & Additions)
- [ ] `NEW FILE` -> `lib/docs/core/cli-grammar.md` -> Canonical kit-wide CLI grammar specification.
- [ ] `NEW FILE` -> `lib/AAPP/Runner/Issue/Withdraw.pm` -> Dedicated runner for issue withdrawal and archival.
- [ ] `NEW FILE` -> `t/core/cli_grammar.t` -> Test suite verifying unified CLI grammar.
- [ ] `lib/AAPP/Runner/Issue.pm` -> Register `withdraw` action and update action dispatching.
- [ ] `lib/AAPP/Runner/Issue/Abort.pm` -> Refactor `abort` to drop fix worktree and leave issue queued.
- [ ] `lib/AAPP/Runner/Issue/Fix.pm` -> Remove legacy trailing abort syntax.
- [ ] `lib/AAPP/Runner/Issue/Log.pm` -> Allow keyword-based `sev`/`type` and free text last.
- [ ] `lib/AAPP/Runner/Issue/Hotfix.pm` -> Position free text symptom last.
- [ ] `lib/AAPP/Runner/Commit.pm` -> Position free text commit message last.
- [ ] `lib/AAPP/Runner/Pause.pm` -> Implement `hold` action to disambiguate reason from subcommands.
- [ ] `lib/AAPP/Runner/Pickup/Add.pm` -> Position idea free text last.
- [ ] `lib/docs/verbs/issue.md` -> Update contract with `abort` vs `withdraw` and new grammar.
- [ ] `lib/docs/verbs/commit.md` -> Update contract with free text message last.
- [ ] `lib/docs/verbs/pause.md` -> Update contract with `hold` action.
- [ ] `lib/docs/verbs/pickup.md` -> Update contract with options before text.
- [ ] `CHEATSHEET.md` -> Update cheatsheet with standardized command forms.
- [ ] `lib/AAPP/Runner/Plan/Block.pm` -> `plan(block):` subject.
- [ ] `lib/AAPP/Runner/Plan/Unblock.pm` -> `plan(unblock):` subject.
- [ ] `lib/AAPP/Runner/Plan/Rename.pm` -> `plan(rename):` subject.
- [ ] `lib/AAPP/Runner/Plan/Join.pm` -> `plan(join):` and `plan(leave):` subjects.
- [ ] `lib/AAPP/Runner/Plan/Closes.pm` -> `plan(closes):` subject.
- [ ] `lib/AAPP/Runner/Plan/Tdd.pm` -> `plan(tdd):` subject.
- [ ] `lib/AAPP/Runner/Plan/Queue.pm` -> `plan(queue):` subjects.
- [ ] `lib/AAPP/Runner/Pickup/Edit.pm` -> `pickup(edit):` subject.
- [ ] `lib/AAPP/Runner/Pickup/Delete.pm` -> `pickup(delete):` subject.
- [ ] `lib/AAPP/Runner/Pickup/Commit.pm` -> `pickup(commit):` subject.
- [ ] `t/verb/plan/rename.t` -> Asserts `plan(rename):`.
- [ ] `t/verb/plan/tdd.t` -> Asserts `plan(tdd):`.
- [ ] `lib/docs/verbs/plan.md` -> Names the new plan subjects.
- [ ] `templates/AGENTS.md` -> Lifecycle prefix table lists the new prefixes.

### 🛑 Out of Bounds (Do Not Touch)
- [ ] `lib/AAPP/Plan/GroupDoc.pm` -> Owned by P-153.
- [ ] `lib/AAPP/Runner/Group.pm` -> Owned by P-153.
- [ ] `lib/AAPP/Hooks/PreCommit.pm` -> Pre-commit hook remains untouched.
- [ ] `lib/AAPP/Hooks/WriteGuard.pm` -> Write guard remains untouched.

---

## ❓ 5. Open Questions (Optional / Gate)
*(None — design is fully specified)*

---

## 📦 6. Change Log & Refinement History
* **2026-11-18:** §2.4 and Phase 5: plans commit subjects name the event that wrote them.
* **2026-11-12:** Initial blueprint authoring: codified kit-wide unified command grammar (`aapp <noun> <action> <target> [<keyword> <value>]... ["free text"]`), disambiguated `issue abort` from `withdraw`, established `pause hold`, and constructed the comparative command matrix.
