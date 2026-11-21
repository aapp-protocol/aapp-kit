# 🗺️ Plan P-179: Done Landing Words
* **Created:** 2026-11-19 | **Last Refined:** 2026-11-22
* **Target Issue / Milestone:** #245
* **Plan ID:** P-179
* **Changelog:** Changed: aapp done lands per aapp.integrate or a strategy word (squash, ff, hook); the integrate word and aapp.integrateTarget are gone; plans, members and groups land in their Base's parent; target <branch> is for a plan in no group only
* **Commit Mode:** microcommits
* **Changelog Mode:** plan
* **Status:** ✅ Done
* **Base:** `9fbf6b72` (develop)
* **Worktree:** .workspace/P179 (plan/P179-done-landing-words)
* **Commits:** `5031500b`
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
Every plan goes back to the branch it was cut from: a member to its group's feature branch, a group to its parent, a plan in no group to its parent. That branch is recorded at `start` in `* **Base:**`. `aapp.integrateTarget` (P-55) changes the landing branch for every `done` in the repository (`dev`, or a named branch), groups and members included: a group can land outside its parent and a member can bypass its group's feature branch (#245; `AAPP::Plan::group_done_prepare` reads `AAPP::State::integrate_target` too). A repository-wide override has no use case now that `start` records the Base.

The per-run `done … integrate target <branch>` does have one, for a plan in no group: when the branch it was cut from is merged and deleted before the plan is done, its Base names a branch that is gone, and `target <branch>` lands it without editing the Base by hand. It is already safe: `ig_preflight` refuses unless the plan branch contains the target (or `aapp.autoRebase` rebases it).

**`done`'s words carry ceremony too.** A strategy word already means "integrate" (`ig_tokens` sets the request for `squash`, `ff`, `hook`), so the `integrate` word has two jobs left: "land now with the setting's strategy, even under `manual`", where the code then falls back to squash silently (`ig_decide`), and retrying an already archived plan (`Done.pm:35`). Both are said better without it: `aapp done 111` follows `aapp.integrate`, `aapp done 111 ff` names the strategy, and `aapp done 111` on an archived plan retries its landing.

**Goal:** the landing branch is the parent from the plan's Base; `aapp.integrateTarget` leaves the kit; `target <branch>` stays as a deliberate one-run choice for a plan in no group, refused for a group and for a member. `aapp done <id>` lands per `aapp.integrate`, a strategy word lands that way, and `integrate` leaves the kit; under `manual` a person is asked how to land, and without a terminal the command refuses with an error naming the choices; no hidden default and no new setting. No plan lands anywhere else than today with the default.

---

## 2. Technical Blueprint
- **One accessor:** `AAPP::State::integrate_target($file)` returns the parent from the plan's Base (`plan_base_branch`), undef when the Base names no branch (or `detached`); no setting is read. Its callers (`group_done_prepare`, `ig_preflight`, `sq_decide`) keep their shape.
- **`target <branch>` for a plan in no group only:** `ig_tokens` keeps reading `target <branch>`; `ig_preflight` refuses it, before any change, for a group plan (*a group lands in its parent from its Base; `target` is for a plan in no group*) and for a member (*a member lands on its group's feature branch; `target` is for a plan in no group*). For a plan in no group it names the landing branch as today, with the same containment check (the plan branch contains the target, else `rebase it first`, or `aapp.autoRebase`). `$ig->{target}` and `$ig->{target_br}` stay.
- **The setting goes:** `DEFAULT_INTEGRATE_TARGET` (`AAPP::Constants`, and its import in `AAPP::State` and `AAPP::Runner::Init`), the seed in `AAPP::Runner::Init`, its entry in `docs/reference/03-configuration-matrix.md` and `CHEATSHEET.md`.
- **`done`'s grammar:** `aapp done <id> [squash | ff | hook] [target <branch>] [no-cleanup] [force-cleanup] [override-hotfix-cap] | no-integrate`. `integrate` goes (clean break: an unknown word, never named in a message or a test).
  | Setting | `aapp done <id>` | `aapp done <id> ff` (or `squash`, `hook`) |
  | :--- | :--- | :--- |
  | `squash` / `ff` / `hook` | archives and lands with the setting's strategy | archives and lands with ff |
  | `manual`, in a terminal | asks: *Land P-<n> with: squash / ff / hook / none (archive only)?* and goes on with the answer | archives and lands with ff |
  | `manual`, without a terminal (an agent, CI, a hook) | refuses with an error, never quietly: *aapp.integrate is manual: name how to land: `aapp done <id> squash \| ff \| hook`, or `aapp done <id> no-integrate` to archive only* | archives and lands with ff |
  - **`manual` means a person decides:** no fallback, no hidden default, no new setting. Archiving without landing is said explicitly, `no-integrate`.
  - **The same rule for every request to land without a strategy** under `manual`: plain `done`, `target <branch>` with no strategy word, and `done <id>` on an archived plan: asked in a terminal, refused with the error without one.
  - **The question comes first,** before any check, write or lock: a prompt waiting for a person never holds a plan's lease (P-180).
  - **An archived plan** (its landing left for later, refused by a handler, or failed): `aapp done <id>` retries its landing with the setting's strategy or the one given; the `standalone` path is reached by `done` on a plan in `done/`, no word needed.
  - **Every message that names a retry or a next step** names the strategy word instead of `integrate`: the kept worktree (`Done.pm:412`), the hotfix cap (`Plan.pm:2327`), a refused handler and a failed landing (`Plan.pm:2624`, `2631`, with the mode that was tried), the cleanup refusal (`Plan.pm:2667`). The squash fallback of `ig_decide` goes.
- **Refusal text:** *No integration target: the plan's Base names no branch* (without the key); for a plan in no group it adds *name one with `target <branch>`*.
- **Nothing detects the old key** (clean break): a repository that still has `aapp.integrateTarget` set keeps a git config line the kit no longer reads; no test names it.

### Order
First of the three: P-179, then P-180, then group P-173. All three change `lib/AAPP/Plan.pm`; P-180 and the group build on `done`'s words as this plan leaves them.

### 🔄 Migration & Compatibility Strategy
- **Compatibility Mode**: `Clean Break`
- **Fallback Inventory**: `None (Clean Break)` — `aapp.integrateTarget` leaves the kit; no reader, no migration message. `target <branch>` is no fallback: it stays as a current word for a plan in no group.

---

## 🔨 3. Implementation Steps & Execution Checklist

### 🧪 Test inventory
**New:** `t/core/integrate.t::test_done_refuses_base_without_branch` (the refusal text, naming `target <branch>`); `t/core/integrate.t::test_target_refused_for_group_and_member` (chain G's group and a member, each refused before any change); `t/core/integrate.t::test_target_rescues_plan_with_gone_base` (a plan in no group whose parent branch was deleted lands with `target <branch>`, after the containment check); `t/core/integrate.t::test_manual_refuses_without_a_strategy` (under `manual`, without a terminal: plain `done <id>`, `target <branch>` without a strategy and `done <id>` on an archived plan each refuse with the error naming `squash | ff | hook` and `no-integrate`, nothing changed; `done <id> ff` lands; `done <id> no-integrate` archives only); `t/core/integrate.t::test_manual_asks_in_a_terminal` (under `manual` in a terminal the question is asked and its answer taken; the implementer drives it the way `draft`'s interactive choice and group `abort`'s confirmation are tested); `t/core/integrate.t::test_done_retries_archived_plan` (an archived plan lands with plain `done <id>` under a strategy setting). `t/core/integrate.t` runs its own actions. Each sits on its task below.

**Altered** (the `integrate` word removed; each call keeps its intent: the strategy named when the setting is `manual` or unset, the word dropped when the setting names one):
| Test call | Change |
| :--- | :--- |
| `t/core/integrate.t` A513 (`done P-51 integrate`), the hotfix-cap case (`done P-53 integrate override-hotfix-cap`), A534's hook case (`done P-61 integrate`) | the word dropped (each runs under a strategy setting) or the strategy named |
| `t/actions/E6.pm` A106 (`done … integrate ff`, `done … integrate squash`), the later-integration case (`done … integrate squash`) | `done … ff`, `done … squash` |
| `t/verb/issue.t` (two `plan done P-<n> integrate` calls) | the word dropped or the strategy named, per the fixture's setting |
| `t/core/integrate.t::test_manual_default_archives_without_integrating` | under `manual` a plain `done` now refuses without a terminal: the case archives with `done <id> no-integrate`, and asserts the refusal of plain `done` first |
| `lib/docs/verbs/plan.md` `test_later_integration_corrects_records` line (`done <id> integrate squash`) | `done <id> squash` |

**Checked, unchanged**
| Test | Why it stays |
| :--- | :--- |
| `t/core/integrate.t::test_member_integrates_into_feature_branch`, `test_group_done_gates_merges_and_writes_docs`, the squash, ff and module-parent cases | they land in the Base's parent; their strategy comes from a word or the setting, which stays |
| `t/verb/plan/done.t` checks | they read action facts; only the calls in `E6.pm` change |

**Clean break:** no test names `aapp.integrateTarget` or the `integrate` word.

### Phase 1: The setting goes, the words narrow
- [x] Task 1.1: `AAPP::State::integrate_target` returns the Base's branch only; the `DEFAULT_INTEGRATE_TARGET` import goes. **Tests:** `t/core/integrate.t::test_done_refuses_base_without_branch`.
- [x] Task 1.2: `AAPP::Plan::ig_preflight` refuses `target <branch>` for a group and for a member; the refusal text without the key. **Tests:** `t/core/integrate.t::test_target_refused_for_group_and_member`, `t/core/integrate.t::test_target_rescues_plan_with_gone_base`.
- [x] Task 1.3: `AAPP::Constants` and `AAPP::Runner::Init`: the default, its import and the seed go.
- [x] Task 1.4: `AAPP::Plan::ig_tokens` without `integrate`; `ig_decide` without the squash fallback: under `manual` a request to land without a strategy asks in a terminal, before any check, write or lock, and refuses with the error without one. **Tests:** `t/core/integrate.t::test_manual_refuses_without_a_strategy`, `t/core/integrate.t::test_manual_asks_in_a_terminal`; `test_manual_default_archives_without_integrating` altered.
- [x] Task 1.5: `AAPP::Runner::Plan::Done`: `done <id>` on an archived plan reaches `standalone` without a word. **Tests:** `t/core/integrate.t::test_done_retries_archived_plan`.
- [x] Task 1.6: Every message naming `done … integrate` names the strategy word instead (`Done.pm:412`; `Plan.pm:2237`, `2327`, `2624`, `2631`, `2667`).
- [x] Task 1.7: The altered test calls (inventory), with their contract lines.

### Phase 2: Verification & Documentation
- [x] Task 2.1: `lib/docs/verbs/plan.md` (`done`'s grammar, the table's behaviour, the refusals), `docs/reference/02-cli-commands-and-verbs.md`, `docs/reference/03-configuration-matrix.md`, `docs/reference/04-plugin-and-hook-engine.md`, `docs/reference/10-integration-and-rebase.md`, the recipes (`docs/recipes/getting-started/solo-developer-workflow.md`, `docs/recipes/workflows/multi-agent-worktrees.md`, `docs/recipes/troubleshooting/worktree-collision-recovery.md`), `templates/skills/aapp-done/SKILL.md`, `CHEATSHEET.md`, `ARCHITECTURE.md` (*Plan Worktrees*); the contract lines of the new tests in `lib/docs/core/integrate.md`.
- [x] Task 2.1a: **`CHEATSHEET.md` is the short reference kept true** whatever state the longer docs are in: its `done` rows become exactly
  ```markdown
  | `aapp done <id> [squash\|ff\|hook]` | **✅ Yes** | Archive an implemented plan, repair its issue links, and land a worktree plan in its Base's parent: by `aapp.integrate`, or the strategy named; under `manual` it asks in a terminal and errors without one (name a strategy, or `no-integrate`); on an archived plan it retries the landing |
  | `aapp done <id> … [target <b>] [no-cleanup] [force-cleanup] [override-hotfix-cap]` / `no-integrate` | **✅ Yes** | `target <b>`: land a plan in no group elsewhere when its parent is gone (must contain `<b>`); `no-integrate`: archive only |
  ```
  and its Integration settings row drops `integrateTarget`.
- [x] Task 2.2: A grep of `lib/`, `t/`, `docs/`, `templates/`, `scripts/` and the root docs finds no `integrateTarget`, no `INTEGRATE_TARGET`, and no `done … integrate` (the setting `aapp.integrate` stays).
- [x] Task 2.3: `./aapp test strict quiet` passes.
- [x] Task 2.4: Log every finding outside the Target Files as an issue (`aapp issue log`); none stays in chat only.

---

## 💥 4. Blast Radius & System Boundaries
*Defines exactly what files may be modified or created. Serves as a strict boundary wall for execution.*

### 📂 Target Files (Modifications & Additions)
> **Rule for Execution Agent:** You are strictly forbidden from modifying any files outside of this explicit list without prior human approval.
>
> **Authoring rule:** the **first** `backticked path` on a line is the target. Everything after it is prose — the pre-commit hook ignores it, so naming another file in a description does *not* grant access to it. To add a second file, give it its own line. (`NEW FILE` and similar markers are skipped, so the path after them is used.)
- [ ] `lib/AAPP/State.pm` -> `integrate_target` reads the Base only; the default's import goes.
- [ ] `lib/AAPP/Plan.pm` -> `target <branch>` refused for a group and a member; no `integrate` word, no squash fallback; messages; refusal text.
- [ ] `lib/AAPP/Runner/Plan/Done.pm` -> An archived plan retried by plain `done`; its messages.
- [ ] `t/actions/E6.pm` -> The `done` calls without `integrate`.
- [ ] `t/verb/issue.t` -> Its two `plan done … integrate` calls.
- [ ] `lib/AAPP/Constants.pm` -> `DEFAULT_INTEGRATE_TARGET` goes.
- [ ] `lib/AAPP/Runner/Init.pm` -> The seed goes.
- [ ] `t/core/integrate.t` -> The three new cases.
- [ ] `lib/docs/core/integrate.md` -> Their contract lines.
- [ ] `lib/docs/verbs/plan.md` -> `done`: `target <branch>` for a plan in no group; the refusals.
- [ ] `docs/reference/02-cli-commands-and-verbs.md` -> `aapp done`'s usage and its `target` sentence.
- [ ] `docs/reference/04-plugin-and-hook-engine.md` -> `done` without `integrate`.
- [ ] `docs/reference/10-integration-and-rebase.md` -> `done` without `integrate`.
- [ ] `docs/recipes/getting-started/solo-developer-workflow.md` -> `done` without `integrate`.
- [ ] `docs/recipes/workflows/multi-agent-worktrees.md` -> `done` without `integrate`.
- [ ] `docs/recipes/troubleshooting/worktree-collision-recovery.md` -> `done` without `integrate`.
- [ ] `templates/skills/aapp-done/SKILL.md` -> `done` without `integrate`.
- [ ] `docs/reference/03-configuration-matrix.md` -> The key's entry goes.
- [ ] `CHEATSHEET.md` -> The two `done` rows (Task 2.1a, exact text); `integrateTarget` leaves the Integration row.
- [ ] `ARCHITECTURE.md` -> *Plan Worktrees*: the parent from the Base.
- [x] `t/verb/commit.t` -> R1 (by P-179)

### 🛑 Out of Bounds (Do Not Touch)
- [ ] `lib/AAPP/Runner/Plan/Start.pm` -> How `start` records the Base is unchanged.

### Amendments
- **R1** 2026-11-21 · P-179 · `t/verb/commit.t` · Two member done calls run under manual without a strategy and now refuse; they name no-integrate, as before they archived only — closed · landed `5031500b`
- **DEV-1** 2026-11-21 · `lib/AAPP/Plan.pm` · target is refused for a group and a member in ig_decide, not ig_preflight: ig_decide runs first, before group_done_prepare merges the parent in, so the refusal changes nothing
- R1 2026-11-21 · `t/verb/commit.t` · Two member done calls run under manual without a strategy and now refuse; they name no-integrate, as before they archived only (by P-179, landed `5031500b`)

---

## ❓ 5. Open Questions (Optional / Gate)
*Use this section ONLY for genuine, unresolved decisions requiring human input. If the design is fully determined, write `*(None — design is fully specified)*`.*
*Do NOT populate with already-decided choices or answer questions yourself.*
*(None — design is fully specified)*

---

## 📦 6. Change Log & Refinement History
* **2026-11-21:** Plan implementation completed and archived to done/.
* **2026-11-21:** Plan activated into ⚡ In Development via start.
* **2026-11-21:** Plan locked and frozen into 🔷 Frozen via freeze.
* **2026-11-21:** File renamed from P179-remove-integrate-target.md to P179-done-landing-words.md.
*Tracks how the plan evolved across sessions.*
* **2026-11-19:** Drafted for #245: the landing branch is always the parent from the Base.
* **2026-11-22:** `aapp.integrateTarget` goes; `target <branch>` stays for a plan in no group (the rescue when its parent branch is gone), refused for groups and members; test inventory (no test names the old key); `docs/reference/02-cli-commands-and-verbs.md` added; order after P-180 and P-173.
* **2026-11-22:** Order: P-179 first, then P-180, then group P-173.
* **2026-11-22:** The `integrate` word goes: `done <id>` follows `aapp.integrate`, a strategy word names the landing, an archived plan is retried by plain `done`; under `manual` a landing without a strategy is asked in a terminal and refused with an error without one, archive-only being `no-integrate` (no squash fallback, no new setting); messages, altered test calls and docs listed; `CHEATSHEET.md`'s `done` rows written out as the short reference kept true.
<!-- An implementation review adds `## 🔍 7. Implementation Review` (findings, `aapp review flag`) and
     `## 🧩 8. Review Fixes` (the implementer's answers, `aapp review fix`) here, written on first use.
     Neither is written by hand; `aapp review check <id>` lists what is still open (exit 1), so a
     `pre-done` gate can refuse a plan with open findings or unticked fixes. -->

