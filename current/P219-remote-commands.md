# 🗺️ Plan P-219: Remote Commands
* **Created:** 2026-11-24 | **Last Refined:** 2026-11-28
* **Target Issue / Milestone:** none
* **Plan ID:** P-219
* **Changelog:** Changed: sync, pull, push, companion, note and ai read the grammar and answer through the result renderer; note stage takes its text last
* **Commit Mode:** microcommits
* **Changelog Mode:** plan
* **Status:** ⚡ In Development
* **Also Closes:** #266, #225
* **Base:** `0271f957` (feature/cli-grammar-standardization)
* **Worktree:** .workspace/P219 (plan/P219-remote-commands)
* **Group:** P-204
* **Commits:** `dd410625`, `02ab8a4a`, `9e45b557`, `18f7170a`, `56e4d602`
<!-- AAPP-PROTOCOL:START v0.9.0 -->
<!-- AAPP-INVARIANTS v0.9.0 -->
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
> 9. **Execution Scratchpad (Optional Helper)**: Use `.plans/pickup/scratch/<plan-id>.md` as a shared working board when a task benefits from it—jotting notes, edge cases, or breaking a large §3 task into micro-tasks to resume across sessions or delegate to subagents (tick the §3 task only once its micro-tasks are verified). Check it when resuming if non-empty, and update its `Handoff State` before yielding. Out-of-scope findings still follow Invariant 5 at once, and anything that must last goes into the plan or a commit before done/abort removes the file; never cite the scratch file in a plan, a commit or the changelog.
> 10. **Project Rules**: Apply every rule in `.agents/PROJECT.MD` while implementing: its conventions, checks and documentation targets bind this plan as much as the invariants above.
<!-- AAPP-PROTOCOL:END -->

---

## 1. Context & Architectural Goal
The commands that reach other repositories, or record attribution, read and print each in their own way:
- `sync`, `pull` and `push` take `[remote] [strategy]`, two optional values in a row, read by their own parser (`AAPP::Sync::parse_args`): a strategy word counts as a remote when a remote of that name exists;
- `note stage "<text>"` takes its text before its keywords;
- `note` and `ai` run their `status` when given no word;
- `notes.rewriteRef` names `refs/notes/ai` before the ref exists (#266);
- the defaults of `aapp.aiAttribution`, `aapp.syncWorktrees` and `aapp.protectedBranches` are literals outside `AAPP::Constants` (#225).

**Goal:** these commands follow P-204 §2. Each declares its spec, reads through `AAPP::Util::args_read` and returns its result to the renderer (P-156).

---

## 2. Technical Blueprint

### 2.1 Command forms
In the help notation of P-204 §2; `[ json ]` and `[ quiet ]` are the trailing flags.

| Today | After |
| :--- | :--- |
| `push \| pull \| sync [remote] [builtin \| hook]` | `push [ <remote> ] [ builtin \| hook ]`, the same for `pull` and `sync` |
| `note [status]` | `note status` |
| `note stage "<text>" [agent <A> vendor <V> model <M>] [msg "<msg>" \| msg-file <path>]` | `note stage ( msg "<msg>" \| msg-file <path> ) [ text "<text>" ] [ agent <A> vendor <V> model <M> ]` |
| `note push [remote]`, `note pull [remote]` | `note push [ <remote> ]`, `note pull [ <remote> ]` |
| `companion add <name> <path> [worktree] \| add <name> <url>` | `companion add <name> ( <path> [ worktree ] \| <url> )` |
| `companion list \| ls \| status [name] \| push <name> \| remove \| rm <name> [force]` | `companion list`, `companion status [ <name> ]`, `companion push <name>`, `companion remove <name> [ force ]` |
| `ai [status \| none \| lax \| strict \| notes [on \| off] \| credits]` | `ai ( status \| none \| lax \| strict \| credits )`, `ai notes [ on \| off ]` |

- **The remote is one optional target** (`optional`, the only and last target), the strategy two tokens. `builtin` and `hook` are words of the spec, so they win over a remote of the same name (P-204 §2); the contracts say so in one line. `AAPP::Sync::parse_args` with its remote-or-strategy guess leaves (one reader). Without a remote the default remote applies, as today (`AAPP::Sync::default_remote`).
- **The note's text is a keyword value** (P-204 §2, Texts): `text "<text>"`, optional. Without it the note holds the identity alone, or the text read from STDIN, as today.
- **`note`, `ai` and `companion` are `delegate` layers**, as `pause`: the noun module declares its words (`@WORDS`) and its `run` calls `AAPP::Runner::delegate`; each word is its own module: `Note/Status`, `Note/Stage`, `Note/Push`, `Note/Pull`; `Ai/Status`, `Ai/None`, `Ai/Lax`, `Ai/Strict`, `Ai/Notes`, `Ai/Credits`; `Companion/Add`, `Companion/List`, `Companion/Status`, `Companion/Push`, `Companion/Remove`. Each holds its command's spec and result. The noun modules keep the helpers other modules call (`AAPP::Runner::Note::push_notes` and `pull_notes` for `AAPP::Sync`, `strip_hash_bytes` for `AAPP::Hooks::CommitMsg`, `stripspace_bytes`) and lose their `%ACTIONS` tables, default words, own refusals and `help` actions.
- A bare `aapp note`, `aapp ai` or `aapp companion` prints its help through `delegate` (P-204 §2); `status` is named. The bare noun, the unknown word and their answers live in `delegate` alone.
- `companion`'s `ls` and `rm` leave (one name per command, P-204 §2).
- A hint naming one of these commands points to its help and never spells its form: the notes-mode hint of `AAPP::Hooks::CommitMsg` reads `aapp note stage …; see 'aapp help note'`.
- The targets and their checks (P-156 §2.1): `companion`'s `<name>` by `AAPP::Runner::Companion`'s `$NAME_RE` (a snake word with `-`), its `<path>` and `<url>` refuse only an empty argument (the command checks them); `<remote>` by `AAPP::Config::remotes`' list, refused when unknown, before any fetch.
- `agent`, `vendor` and `model` come together, as in `aapp commit` (P-211).

### 2.2 The results
- `push`, `pull` and `sync` return the remote, the strategy and each worktree's outcome.
- `note status` returns the notes ref, the staged note and the remote; `stage`, `push` and `pull` the ref and the hashes.
- `companion` returns the companion records; `ai` the mode, the notes switch and, for `credits`, the roster.
- `docs/reference/08-output-json.md` gains these documents.

### 2.3 The issues in these runners
- #266: `aapp note` sets `notes.rewriteRef` only once `refs/notes/ai` exists, so git no longer warns on every amend and rebase.
- #225: the defaults of `aapp.aiAttribution`, `aapp.syncWorktrees` and `aapp.protectedBranches` are `AAPP::Constants`' `DEFAULT_AI_ATTRIBUTION`, `DEFAULT_SYNC_WORKTREES` and `DEFAULT_PROTECTED_BRANCHES`; every reader takes them there and no literal default is left: `AAPP::Attribution`, `AAPP::Adoption`, `AAPP::Runner::Ai`, `AAPP::Hooks::CommitMsg`, `AAPP::Hooks::PreCommit`, `AAPP::Runner::Commit`.

### 🔄 Migration & Compatibility Strategy
- **Compatibility Mode**: `Clean Break`.
- **Fallback Inventory**: `None (Clean Break)`: the positional remote, `AAPP::Sync::parse_args`, the bare `stage` text, the bare `note`/`ai`/`companion` default word, the runners' own word tables and `help` actions, and `companion`'s `ls` and `rm` leave the kit.

---

## 🔨 3. Implementation Steps & Execution Checklist
Order: step 7 of P-204, alone (it shares `t/core/hooks.t` with P-153 and P-205, `lib/AAPP/Adoption.pm` with P-210), before P-211 (both change `lib/AAPP/Runner/Ai.pm`, `lib/AAPP/Runner/Commit.pm` and `lib/AAPP/Hooks/PreCommit.pm`). Each task moves one command into its word module, to its spec, `args_read` and its result.

### 🧪 Required Tests (Failure & Boundary Assertions)
> Test assertions that must fail before implementation and pass upon completion. Format: `path::test_name -> asserts <condition>`

Task 1.1, `aapp push`:
- [ ] `t/core/sync.t::test_push_remote_and_strategy` -> `push origin hook` uses that remote and strategy; `push hook` the default remote with the `hook` strategy; `push nosuch` is refused before any push

Task 1.2, `aapp pull`:
- [ ] `t/core/sync.t::test_pull_unknown_remote_refused` -> `pull nosuch` is refused before any fetch

Task 1.3, `aapp sync`:
- [ ] `t/core/sync.t::test_sync_unknown_remote_refused` -> `sync nosuch` is refused before any fetch
- [ ] `t/core/hooks.t::test_pre_hooks_abort_with_no_change` -> altered: `sync` without a remote (the sandbox has no `origin`); `pre-sync` still stops it

Task 2.1, `note status`:
- [ ] `t/verb/note.t::test_note_bare_prints_help` -> `aapp note` prints `aapp help note`'s text

Task 2.2, `note stage`:
- [ ] `t/verb/note.t::test_stage_text_keyword` -> `stage msg <m> text "<t>"` stages the text; a bare text is refused; `stage msg <m>` with the three identity keywords and no `text` passes; `agent` without `vendor` and `model` is refused
- [ ] `t/verb/note.t::test_note_stage_creates_buffer` -> altered: `stage msg … text "hello note"`
- [ ] `t/verb/note.t::test_note_stage_ai_routes_to_ai_ref` -> altered: `msg`, `text`, then the identity
- [ ] `t/core/notes.t::test_notes_land_in_their_own_ref` -> altered: `noted_commit` stages `msg`, `text`, then the identity
- [ ] `t/core/notes.t::test_note_appends_and_survives_amend` -> altered: through `noted_commit`
- [ ] `t/core/notes.t::test_note_push_pull_union_merge` -> altered: A600 through `noted_commit`
- [ ] `t/core/notes.t::test_note_pull_manual_conflict_fails_closed` -> altered: A600 through `noted_commit`
- [ ] `t/core/ai_attribution.t::test_staged_note_attaches_to_its_commit` -> altered: the custom body as `text`, after `msg`
- [ ] `t/core/ai_attribution.t::test_staged_note_kept_when_attaching_fails` -> altered: `agent Claude` with `vendor` and `model`
- [ ] `t/core/ai_attribution.t::test_stale_note_buffer_reaped` -> altered: `agent StaleAgent` with `vendor` and `model`

Task 2.3, `note push`:
- [ ] `t/verb/note.t::test_note_push_remote` -> `note push origin` pushes the notes refs there; an unknown remote is refused before any push

Task 2.4, `note pull`:
- [ ] `t/verb/note.t::test_note_pull_unknown_remote_refused` -> `note pull nosuch` is refused before any fetch

Task 2.5, #266:
- [ ] `t/core/notes.t::test_rewrite_ref_only_once_ref_exists` -> before the first AI note `notes.rewriteRef` holds no `refs/notes/ai`, an amend prints no warning and `note status` reports no rewriteRef finding; after it the ref is listed

Task 3.1, `companion add`:
- [ ] `t/verb/companion.t::test_add_path_or_url` -> a path (with `worktree`) and a URL are added; a third value is refused

Task 3.2, `companion list`:
- [ ] `t/verb/companion.t::test_companion_list_and_bare_help` -> `companion list` lists the added companions; a bare `aapp companion` prints `aapp help companion`'s text

Task 4.1, `ai status`, `none`, `lax`, `strict`, `credits`:
- [ ] `t/verb/ai.t::test_ai_bare_prints_help` -> `aapp ai` prints `aapp help ai`'s text; `aapp ai status` the mode
- [ ] `t/verb/ai.t::test_ai_status_default` -> altered: `ai status` only (the bare form is the help test's)
- [ ] `t/verb/ai.t::test_ai_refuses_legacy_off_alias` -> removed: it names a former form; `test_ai_refuses_invalid_subcommand` covers an unknown word

Task 4.3, #225:
- [ ] `t/core/ai_attribution.t::test_defaults_from_constants` -> with no setting, each of the three reads its `AAPP::Constants` default; a direct call, no repository

### Phase 1: Transport, one task per command
- [ ] Task 1.1: `aapp push`. Tests: Required Tests, Task 1.1. Checked unchanged: `t/core/sync.t::test_push_pull_sync_round_trip` (`push`, `push upstream`), `t/core/sync.t::test_hook_strategy_and_precedence`, `t/verb/offline.t::test_push_verbs_refuse_offline`.
- [ ] Task 1.2: `aapp pull`. Tests: Required Tests, Task 1.2. Checked unchanged: `t/core/sync.t::test_push_pull_sync_round_trip` (`pull`, the dirty refusal).
- [ ] Task 1.3: `aapp sync`; `AAPP::Sync::parse_args` leaves. Tests: Required Tests, Task 1.3. Checked unchanged: `t/core/sync.t::test_push_pull_sync_round_trip` (`sync`), `t/verb/offline.t::test_push_verbs_refuse_offline`, `t/core/event_telemetry.t::test_sync_event` (`sync origin`, the remote added).

### Phase 2: Notes, one task per word
- [ ] Task 2.1: `note status`; a bare `aapp note` prints its help. Tests: Required Tests, Task 2.1. Checked unchanged: `t/verb/note.t::test_note_status_runs_cleanly`, `t/core/notes.t::test_note_audit_guard`.
- [ ] Task 2.2: `note stage`, the text as `text`; the `CommitMsg` notes-mode hint points to `aapp help note`. Tests: Required Tests, Task 2.2. Checked unchanged: `t/verb/note.t::test_note_stage_requires_message` (text alone, still refused naming `msg`).
- [ ] Task 2.3: `note push`. Tests: Required Tests, Task 2.3. Checked unchanged: `t/verb/note.t::test_note_push_refuses_without_remote`.
- [ ] Task 2.4: `note pull`. Tests: Required Tests, Task 2.4. Checked unchanged: `t/verb/note.t::test_note_pull_refuses_without_remote`.
- [ ] Task 2.5: #266. Tests: Required Tests, Task 2.5. Checked unchanged: `t/verb/ai.t::test_ai_notes_preserves_notes_config`.

### Phase 3: Companions, one task per word
- [ ] Task 3.1: `companion add`. Tests: Required Tests, Task 3.1. Checked unchanged: `t/verb/companion.t::test_companion_add_checkout_validates_repo` (the bad name now refused by the reader), `test_companion_add_worktree_non_aapp`, `test_companion_add_worktree_refuses_aapp_repo`, `test_companion_guard_delegation_aapp`.
- [ ] Task 3.2: `companion list`; a bare `aapp companion` prints its help. Tests: Required Tests, Task 3.2.
- [ ] Task 3.3: `companion status`. Tests: checked unchanged: `t/verb/companion.t::test_companion_status_offline_metrics`.
- [ ] Task 3.4: `companion push`. Tests: checked unchanged: `t/verb/companion.t::test_companion_push_bounded`.
- [ ] Task 3.5: `companion remove`. Tests: checked unchanged: `t/verb/companion.t::test_companion_remove_checkout_unlinks_only`, `test_companion_remove_worktree_guards_unpushed`.

### Phase 4: Attribution, one task per word
- [ ] Task 4.1: `ai status`, `none`, `lax`, `strict`, `credits`; a bare `aapp ai` prints its help. Tests: Required Tests, Task 4.1. Checked unchanged: `t/verb/ai.t::test_ai_mode_transitions`, `test_ai_refuses_invalid_subcommand`, `test_ai_credits_runs_cleanly`, `test_ai_status_reports_dual_policy`; `t/core/ai_attribution.t::test_credits_follow_mode_and_history`, `test_credits_refuse_broken_block`, `test_credits_alias_map`.
- [ ] Task 4.2: `ai notes [ on | off ]`. Tests: checked unchanged: `t/verb/ai.t::test_ai_notes_toggle`, `test_ai_notes_preserves_notes_config`; `t/core/ai_attribution.t::test_ai_notes_leaves_remote_refspecs`.
- [ ] Task 4.3: #225, every reader takes the `AAPP::Constants` defaults. Tests: Required Tests, Task 4.3. Checked unchanged: `t/core/ai_attribution.t::test_init_defaults_and_hooks`, `t/core/sync.t::test_init_seeds_sync_defaults`.

### Phase 5: Contracts and documentation
- [ ] Task 5.1: Contracts `lib/docs/verbs/note.md`, `ai.md`, `companion.md`, `lib/docs/core/sync.md`, `lib/docs/core/notes.md`, `lib/docs/core/ai_attribution.md`, each form in the help notation; `CHEATSHEET.md`.
- [ ] Task 5.2: The user pages this plan's change touches (P-204 §2): `docs/reference/02-cli-commands-and-verbs.md`, `docs/reference/03-configuration-matrix.md`, `docs/reference/05-ai-attribution-and-notes.md`, `docs/reference/08-output-json.md`, `docs/reference/12-git-plumbing.md`, `docs/reference/17-companion-development.md`, `docs/concepts/01-worktree-architecture.md`, `README.md`; each re-checked against the code at refine.
- [ ] Task 5.3: Nothing in `ARCHITECTURE.md` or `.agents/CODEMAP.md`: P-204's `## Architecture & Codemap` holds the changes. At start, a heading request on `### 📊 Read-Only, Review, Pickup, Commit, Note, AI, Setup & Release Modules` names the word modules of `AAPP::Runner::Note`, `Ai` and `Companion`, as `Pause` (`Pause::Hold`, …), and their new forms.

### Phase 6: Verification
- [ ] Task 6.1: Full suite (`aapp test strict quiet`); log every finding outside the Target Files as an issue (`aapp issue log`).

---

## 💥 4. Blast Radius & System Boundaries

### 📂 Target Files (Modifications & Additions)
> **Rule for Execution Agent:** You are strictly forbidden from modifying any files outside of this explicit list without prior human approval.
>
> **Authoring rule:** the **first** `backticked path` on a line is the target. Everything after it is prose.
- [ ] `lib/AAPP/Runner/Push.pm` -> Spec and result.
- [ ] `lib/AAPP/Runner/Pull.pm` -> Spec and result.
- [ ] `lib/AAPP/Runner/Sync.pm` -> Spec and result.
- [ ] `lib/AAPP/Sync.pm` -> `parse_args` leaves; results.
- [ ] `lib/AAPP/Runner/Note.pm` -> Words and `delegate`; the shared helpers; #266.
- [ ] `lib/AAPP/Runner/Note/Status.pm` -> New: `note status`.
- [ ] `lib/AAPP/Runner/Note/Stage.pm` -> New: `note stage`, `text`.
- [ ] `lib/AAPP/Runner/Note/Push.pm` -> New: `note push`.
- [ ] `lib/AAPP/Runner/Note/Pull.pm` -> New: `note pull`.
- [ ] `lib/AAPP/Runner/Companion.pm` -> Words and `delegate`; the shared helpers.
- [ ] `lib/AAPP/Runner/Companion/Add.pm` -> New: `companion add`.
- [ ] `lib/AAPP/Runner/Companion/List.pm` -> New: `companion list`.
- [ ] `lib/AAPP/Runner/Companion/Status.pm` -> New: `companion status`.
- [ ] `lib/AAPP/Runner/Companion/Push.pm` -> New: `companion push`.
- [ ] `lib/AAPP/Runner/Companion/Remove.pm` -> New: `companion remove`.
- [ ] `lib/AAPP/Runner/Ai.pm` -> Words and `delegate`; the shared helpers; #225.
- [ ] `lib/AAPP/Runner/Ai/Status.pm` -> New: `ai status`.
- [ ] `lib/AAPP/Runner/Ai/None.pm` -> New: `ai none`.
- [ ] `lib/AAPP/Runner/Ai/Lax.pm` -> New: `ai lax`.
- [ ] `lib/AAPP/Runner/Ai/Strict.pm` -> New: `ai strict`.
- [ ] `lib/AAPP/Runner/Ai/Notes.pm` -> New: `ai notes`.
- [ ] `lib/AAPP/Runner/Ai/Credits.pm` -> New: `ai credits`.
- [ ] `lib/AAPP/Hooks/CommitMsg.pm` -> The notes-mode hint; #225.
- [ ] `lib/AAPP/Hooks/PreCommit.pm` -> #225.
- [ ] `lib/AAPP/Runner/Commit.pm` -> #225.
- [ ] `lib/AAPP/Attribution.pm` -> #225.
- [ ] `lib/AAPP/Adoption.pm` -> #225.
- [ ] `lib/docs/verbs/note.md` -> The forms and tests.
- [ ] `lib/docs/verbs/ai.md` -> The forms and tests.
- [ ] `lib/docs/verbs/companion.md` -> The forms and tests.
- [ ] `lib/docs/core/sync.md` -> The forms and tests.
- [ ] `lib/docs/core/notes.md` -> #266.
- [ ] `lib/docs/core/ai_attribution.md` -> #225.
- [ ] `t/core/sync.t` -> The transport forms.
- [ ] `t/verb/note.t` -> The note forms.
- [ ] `t/verb/companion.t` -> The companion forms.
- [ ] `t/verb/ai.t` -> The ai forms.
- [ ] `t/core/notes.t` -> #266.
- [ ] `t/core/ai_attribution.t` -> #225; the staged notes.
- [ ] `t/core/hooks.t` -> `pre-sync` test without a remote.
- [ ] `CHEATSHEET.md` -> The forms.
- [ ] `docs/reference/02-cli-commands-and-verbs.md` -> The remote forms.
- [ ] `docs/reference/03-configuration-matrix.md` -> The defaults' home.
- [ ] `docs/reference/05-ai-attribution-and-notes.md` -> `note` and `ai` forms.
- [ ] `docs/reference/08-output-json.md` -> The remote documents.
- [ ] `docs/reference/12-git-plumbing.md` -> The transport forms.
- [ ] `docs/reference/17-companion-development.md` -> `companion` forms.
- [ ] `docs/concepts/01-worktree-architecture.md` -> `push`, `pull`, `sync` forms.
- [ ] `README.md` -> The remote commands.

### 🧪 Required Test Files
> Test files that must prove this plan's failure cases. Frozen with the blast radius.
- `t/core/sync.t`
- `t/core/hooks.t`
- `t/verb/note.t`
- `t/core/notes.t`
- `t/core/ai_attribution.t`
- `t/verb/companion.t`
- `t/verb/ai.t`

### 🛑 Out of Bounds (Do Not Touch)
- [ ] `lib/AAPP/Hooks/WriteGuard.pm` -> Unchanged.
- [ ] `lib/AAPP/Runner/Offline.pm` -> P-210's.
- [ ] `templates/` -> The shared texts are the final member's.

### Amendments
- **DEV-1** 2026-11-28 · #266 covers refs/notes/commits too: git warns 'notes ref is invalid' for any missing rewriteRef, so each kit ref joins notes.rewriteRef once it exists

---

## ❓ 5. Open Questions (Optional / Gate)
*(None — design is fully specified)*

---

## 📦 6. Change Log & Refinement History
* **2026-11-28:** Plan activated into ⚡ In Development via start.
* **2026-11-28:** Plan locked and frozen into 🔷 Frozen via freeze.
* **2026-11-28:** Freeze check: `note stage` takes its text as `text`; `note`, `ai` and `companion` become `delegate` layers with one module per word; `ls`, `rm` leave; the `CommitMsg` hint points to the help; #225 is every reader on the existing constants (`CommitMsg`, `PreCommit`, `Commit` join, `Constants` leaves).
* **2026-11-25:** Test inventory: new and altered tests in §3 Required Tests by task, the tests kept green named per task; `note stage` takes `msg` first and its text optional and last; `t/core/hooks.t` joins the Target Files; the test files in §4.
* **2026-11-24:** Drafted for group P-204: `push`, `pull`, `sync`, `note`, `companion` and `ai`, one task each, through `args_read` and the result renderer; the remote one optional target, the strategy tokens, `AAPP::Sync::parse_args` leaves; `note stage` text last; bare nouns print their help; #266, #225.
