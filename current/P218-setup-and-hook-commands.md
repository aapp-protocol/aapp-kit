# 🗺️ Plan P-218: Setup And Hook Commands
* **Created:** 2026-11-24 | **Last Refined:** 2026-11-25
* **Target Issue / Milestone:** none
* **Plan ID:** P-218
* **Changelog:** Changed: the setup commands read the grammar and answer through the result renderer; hooks and plugins are nouns (hooks list, events, test, hash; plugins list); hooks test sets dry_run and AAPP_DRY_RUN; aliases come from one table
* **Commit Mode:** microcommits
* **Changelog Mode:** plan
* **Status:** ⚡ In Development
* **Also Closes:** #275
* **Base:** `ded110a3` (feature/cli-grammar-standardization)
* **Worktree:** .workspace/P218 (plan/P218-setup-and-hook-commands)
* **Group:** P-204
* **Commits:** `a91268ee`, `476c5d84`, `17ae556c`, `48e82b9c`, `5fed921b`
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
The setup commands (`init`, `install`, `upgrade`, `uninstall`, `version`) refuse an argument each in their own words. The hook and plugin commands are top-level verbs with duplicates:
- `hook-run` is `hook-test`; `hook-status` is `hooks`; `plugin-status` is `plugins` (same function, same arguments);
- `hook-run`'s catalog text says it executes a handler; it runs the same test;
- `hook-test` prints "dry-run mode" while the handlers run for real unless they honour an undocumented `"test": true`;
- `hook-hash` takes three optional positional values in a row.

The `aapp` entry rewrites `update`, `-v`, `--version`, `-h` and `--help` in its own lines. `aapp init` stages everything in the plans worktree (#275).

**Goal:** these commands follow P-204 §2. Each declares its spec, reads through `AAPP::Util::args_read` and returns its result to the renderer (P-156). `hooks` and `plugins` become nouns with one name per command, `hooks test` runs a documented dry run, and the conventional aliases live in `lib/aliases.tsv` (P-156).

---

## 2. Technical Blueprint

### 2.1 Command forms
In the help notation of P-204 §2; `[ json ]` and `[ quiet ]` are the trailing flags.

| Today | After |
| :--- | :--- |
| `init`, `install`, `upgrade`, `uninstall`, `version` | unchanged forms, no arguments |
| `hooks [events]`, `hook-status [events]` | `hooks list`, `hooks events` |
| `hook-test <event> [plan-id]`, `hook-run <event> [plan-id]` | `hooks test <event> [ <plan-id> ]` |
| `hook-hash <path> [event] [timeout] [mode]` | `hooks hash <path> [ event <event> ] [ timeout <seconds> ] [ mode <mode> ]` |
| `plugins`, `plugin-status` | `plugins list` |

- `hooks` and `plugins` are nouns: `AAPP::Runner::Hooks` with `Hooks::List`, `Hooks::Events`, `Hooks::Test`, `Hooks::Hash`; `AAPP::Runner::Plugins` with `Plugins::List`. A bare `aapp hooks` or `aapp plugins` prints its help (P-204 §2).
- The targets and their checks (P-156 §2.1): `hooks test`'s `<event>` (`one`) is checked against `AAPP::Hook::events`; its `<plan-id>` (`optional`) by `AAPP::Util::plan_number`; `hooks hash`'s `<path>` (`one`) refuses only an empty argument, the command checks the file. `event` (`optional`) is checked against `AAPP::Hook::events`; the command checks the values of `timeout` (`optional`: a whole number of seconds, 1 or more) and `mode` (`optional`: one of `AAPP::Hook`'s allow-list `gate notify`, at the module's top).
- A handler's mode when none is given comes from one function in `AAPP::Hook`: `notify` for a `post-*` event, else `gate`. `hooks hash`, `hooks list` and `AAPP::HookDispatcher` call it; `$DEFAULT_MODE` leaves, so `hooks hash` no longer writes `gate` for a `post-*` event.
- `HookHash.pm`, `HookRun.pm`, `HookStatus.pm`, `HookTest.pm` and `PluginStatus.pm` leave; their names leave the catalogs, the entry's plugin-step read list and the docs.
- `aapp <plugin-name> …` stays: it runs an installed plugin.

### 2.2 `hooks test`, a documented dry run
- `hooks test` dispatches the event with `"dry_run": true` in the payload, in place of `"test": true`, and with `AAPP_DRY_RUN=1` in the handler's environment (`AAPP::HookDispatcher`'s environment block). Both are set only by `hooks test`.
- The handler contract on a dry run: change nothing (no file writes, commits, network calls or notifications), say what it would do, and exit as it would for real (0 passes, non-zero vetoes), so the test shows the gate's real decision.
- The command says it: "Handlers ran with dry_run set; a handler that ignores it acts for real." The "dry-run mode" line leaves.
- `docs/reference/04-plugin-and-hook-engine.md` gains a section "Dry runs: `aapp hooks test`" with the contract and a short shell and Perl handler that honour it; `docs/reference/09-event-telemetry.md` names `dry_run` in the payload and `AAPP_DRY_RUN` in the environment.
- The hook samples in `examples/hooks/` honour `AAPP_DRY_RUN`.

### 2.3 The aliases move into the table
- `lib/aliases.tsv` (P-156) gains, each with its reason:
  - `update` → `upgrade`, the usual name of a self-update;
  - `-v` and `--version` → `version`, the Unix convention every command line answers;
  - `-h` and `--help` → `help`, the same convention.
- The `aapp` entry's own rewrites (`aapp:88-90`) leave; its lists (`@OUTSIDE_REPO`, `@PLUGIN_STEP_READS`) name canonical commands only (`@HELP_WORDS` left with P-156's trailing `help`) and resolve aliases through `canonical_name`.
- A plugin step may run, of these nouns, exactly `hooks list`, `hooks events`, `hooks hash` (it only prints a line) and `plugins list` (`@PLUGIN_STEP_READS`); `hooks test` runs handlers and is refused.

### 2.4 The results
- `hooks list` returns the registered hooks (event, path, mode, timeout, state), the local overrides and the samples; `hooks events` the catalog (gates, delegates, observers); `hooks test` the event, the handlers and their exits; `hooks hash` the registry line's five fields.
- `plugins list` returns the kit's reserved plugins with their state, your own plugins and the samples.
- `init`, `install`, `upgrade` and `uninstall` return what they wrote, linked or removed; `version` the version.
- `docs/reference/08-output-json.md` gains these documents.

### 2.5 #275: `aapp init` commits only what it wrote
`AAPP::Runner::Init` commits only the paths it wrote, changed or removed, never `['.']` (`Init.pm:303`):
- its write helpers (`write_file`, `_copy`, `_append_line`, `_remove` and its tree removals) record each path in one list per worktree;
- `_commit_worktree` stages that list, deletions included (`AAPP::Git::Index::stage` with `all`), and commits those paths only (`AAPP::Git::Index::commit` with `paths`);
- another session's uncommitted or already staged plan edits and `pickup/` files stay out of its commit.

### 2.6 The group's architecture text
P-204's `## Architecture & Codemap` names the old words under two headings; this plan requests both at start:
- `## 📂 3. Global Structural Mapping`: the tree's `Hook.pm` line names `hooks test` and `hooks hash` in place of `hook-test` and `hook-hash`.
- `` ### 🧱 Core State, Config, Paths, Text & JSON (`lib/AAPP/`) ``: the `Hook.pm` line names `hooks test`, `hooks hash`, the mode allow-list and the default-mode function; the `HookDispatcher.pm` line names `dry_run` in the payload and `AAPP_DRY_RUN` in the handler's environment.

### 🔄 Migration & Compatibility Strategy
- **Compatibility Mode**: `Clean Break`.
- **Fallback Inventory**: `None (Clean Break)`: `hook-test`, `hook-run`, `hook-hash`, `hook-status`, `plugin-status`, the bare `hooks`/`plugins` listings, the payload's `test` field and the entry's own alias lines leave the kit. The conventional aliases are not fallbacks: they are lines of `lib/aliases.tsv`, each with its reason (P-204 §2).

---

## 🔨 3. Implementation Steps & Execution Checklist
Order: step 9 of P-204, alone, after P-211 (both change `t/actions/E6.pm`, `t/core/event_telemetry.t`, `t/verb/commit.t`, `t/verb/issue.t`). Each task moves one command to its spec, `args_read` and its result.

### 🧪 Required Tests (Failure & Boundary Assertions)
> Test assertions that must fail before implementation and pass upon completion. Format: `path::test_name -> asserts <condition>`

Task 1.1, `aapp init`:
- [ ] `t/core/install.t::test_init_commits_only_its_files` -> an uncommitted plan edit, a staged plan edit and a `pickup/` file in the plans worktree stay out of `init`'s commit; a file `init` removes is committed as removed

Task 1.2, `aapp install`:
- [ ] `t/core/install.t::test_install_keeps_folders_it_must_not_consume` -> altered: `install --keep` is refused naming `--keep` and `see 'aapp help install'`; nothing is installed, the folder kept

Task 1.3, `aapp upgrade`:
- [ ] `t/core/install.t::test_update_alias_runs_upgrade` -> `aapp update` runs `upgrade` through the alias table

Task 2.1, the `hooks` noun:
- [ ] `t/verb/hooks.t::test_hooks_bare_prints_help` -> `aapp hooks` prints `aapp help hooks`'s text, its forms included, and exits 0

Task 2.2, `hooks list`:
- [ ] `t/verb/hooks.t::test_hooks_list_states` -> registered hooks with mode, timeout and state, local overrides and samples; under `json` one document
- [ ] `t/core/hooks.t::test_hooks_inspector_audits_hashes` -> altered: `hooks list`
- [ ] `t/core/hooks.t::test_inspectors_show_samples` -> altered: `hooks list`, `plugins list`
- [ ] `t/core/install.t::test_linked_kit_runs_as_real_path` -> altered: `hooks list`

Task 2.3, `hooks events`:
- [ ] `t/core/hooks.t::test_hooks_events_catalog` -> moved from `t/core/install.t` (its line from `lib/docs/core/install.md` to `lib/docs/core/hooks.md`): gates, delegates and observers, in the catalog's order

Task 2.4, `hooks test`:
- [ ] `t/verb/hooks.t::test_hooks_test_sets_dry_run` -> the handler reads `"dry_run": true` on stdin and `AAPP_DRY_RUN=1` in its environment; the command says a handler that ignores it acts for real
- [ ] `t/core/hooks.t::test_dry_run_only_from_hooks_test` -> a real lifecycle event carries neither
- [ ] `t/verb/hooks.t::test_hooks_test_unknown_event_refused` -> an event outside the catalog is refused by its check
- [ ] `t/core/hooks.t::test_event_logger_sample` -> altered: under `hooks test` the sample prints the line it would write and writes no file; the destination checks (the git dir by default, `aapp.logFile`) run on a real lifecycle event
- The helper `hook_test` runs `hooks test`; its readers keep their assertions: `test_gate_hook_receives_envelope_and_environment`, `test_tampered_hook_aborts`, `test_gate_hook_failure_halts`, `test_notify_hook_failure_warns`, `test_exit_two_warns_in_gate_mode`, `test_watchdog_timeout`, `test_malformed_registry_line_refused`, `test_local_config_hooks`

Task 2.5, `hooks hash`:
- [ ] `t/verb/hooks.t::test_hooks_hash_keywords` -> `hash <path> event pre-freeze timeout 30 mode gate` prints the five-column line; positional values after the path are refused; a mode outside `gate notify` and a timeout of 0 are refused; `event post-done` without `mode` writes `notify`
- [ ] `t/core/hooks.t::test_hook_hash_formats_registry_line` -> altered: `hooks hash test_script.sh event pre-freeze timeout 25 mode gate`
- Every other registration moves to `hooks hash <path> event … timeout … mode …` and keeps its assertions: the helpers `tg_lines`, `act` and `draft_with` and `test_post_amend_in_catalog` of `t/core/hooks.t`; A044 and A043 (`t/actions/E1.pm`), A082 (`t/actions/E3.pm`), A107 and A120 (`t/actions/E6.pm`); the fixture of `t/core/event_telemetry.t`; `register_hook` and `test_parent_group_done_leaves_no_worktree` of `t/core/integrate.t`; `t/verb/commit.t::test_land_now_runs_pre_done_gate` and the helper `gate`; `t/verb/issue.t::test_close_runs_pre_done_after_rebase`; the helper `register` of `t/verb/group.t`; `t/verb/amend.t::test_subjects_and_event`; `t/verb/plan/draft.t::test_post_draft_payload_has_no_group`

Task 3.1, `plugins list`:
- [ ] `t/verb/plugins.t::test_plugins_list` -> the kit's reserved plugins, your own and the samples; under `json` one document
- [ ] `t/verb/plugins.t::test_plugins_bare_prints_help` -> `aapp plugins` prints its help, its form included
- [ ] `t/core/hooks.t::test_plugins_inspector_discovers_plugins` -> altered: `plugins list`
- [ ] `t/core/hooks.t::test_plugin_registry_listing` -> altered: `plugins list` (four calls)

Task 4.1, the aliases:
- [ ] `t/core/install.t::test_help_aliases` -> `aapp -h` and `aapp --help` print the catalog
- [ ] `t/core/plugin_protocol.t::test_hooks_reads_inside_plugin` -> during a plugin step `aapp hooks list` and `aapp plugins list` run; `aapp hooks test <event>` is refused and pointed to the `do` list

### Phase 1: The setup commands, one task each
- [ ] Task 1.1: `aapp init`; #275. Tests: Required Tests, Task 1.1. Checked unchanged: the other `test_init_*` tests of `t/core/install.t`, `test_front_door_repository_check`.
- [ ] Task 1.2: `aapp install`. Tests: Required Tests, Task 1.2. Checked unchanged: `t/core/install.t::test_install_creates_and_consumes`, `test_installed_kit_runs_from_path`, `test_install_fresh_bin_advises_relogin`, `test_install_keeps_develop_kit_folder`, `test_install_after_develop`, `test_install_copies_examples_and_docs`.
- [ ] Task 1.3: `aapp upgrade`. Tests: Required Tests, Task 1.3. Checked unchanged: `t/core/install.t::test_agents_protocol_block_adopt_upgrade_migrate`.
- [ ] Task 1.4: `aapp uninstall`. Tests: checked unchanged: `t/core/install.t::test_uninstall_leaves_no_trace`, `test_uninstall_cleans_dangling_links`.
- [ ] Task 1.5: `aapp version`. Tests: checked unchanged: `t/core/install.t::test_version_and_help` (`version`, `-v`, `--version` through the alias table).

### Phase 2: The `hooks` noun, one task per word
- [ ] Task 2.1: `lib/AAPP/Runner/Hooks.pm`, the noun; a bare `aapp hooks` prints its help. Tests: Required Tests, Task 2.1.
- [ ] Task 2.2: `hooks list`. Tests: Required Tests, Task 2.2.
- [ ] Task 2.3: `hooks events`. Tests: Required Tests, Task 2.3.
- [ ] Task 2.4: `hooks test`, the dry run (§2.2). Tests: Required Tests, Task 2.4.
- [ ] Task 2.5: `hooks hash`, its keywords. Tests: Required Tests, Task 2.5.

### Phase 3: The `plugins` noun
- [ ] Task 3.1: `lib/AAPP/Runner/Plugins.pm`, the noun, and `plugins list`. Tests: Required Tests, Task 3.1.

### Phase 4: The aliases and the old names
- [ ] Task 4.1: `lib/aliases.tsv` gains `update`, `-v`, `--version`, `-h`, `--help`; the entry's own rewrites leave; its lists name canonical commands (§2.3). Tests: Required Tests, Task 4.1. Checked unchanged: `t/core/install.t::test_manifest_and_help_tiers`, `test_cheatsheet_lists_every_verb`; `t/core/plugin_protocol.t::test_write_verb_refused_inside_plugin`.
- [ ] Task 4.2: `HookHash.pm`, `HookRun.pm`, `HookStatus.pm`, `HookTest.pm`, `PluginStatus.pm` deleted; every caller in the kit's code and tests uses the new words: `AAPP::Adoption`'s hint, `AAPP::Hook`'s sample hint, the test files of Task 2.5. No test names the old words (clean break). Tests: checked unchanged: `t/core/adoption.t`.

### Phase 5: Contracts and documentation
- [ ] Task 5.1: Verb contracts `lib/docs/verbs/hooks.md` and `lib/docs/verbs/plugins.md` (each form in the help notation on the first line, the verb contract shape, their tests in `t/verb/hooks.t` and `t/verb/plugins.t`); core contracts `lib/docs/core/hooks.md`, `lib/docs/core/install.md`, `lib/docs/core/adoption.md`; `lib/verbs.tsv` (the `hooks` and `plugins` rows name their contracts, the old rows leave); `lib/plugins.tsv` (its comment names `aapp plugins list`); `CHEATSHEET.md`.
- [ ] Task 5.2: The user pages this plan's change touches (P-204 §2): `docs/reference/02-cli-commands-and-verbs.md` (the forms and the alias list), `docs/reference/03-configuration-matrix.md`, `docs/reference/04-plugin-and-hook-engine.md` (the dry-run section), `docs/reference/06-plugin-protocol.md`, `docs/reference/08-output-json.md`, `docs/reference/09-event-telemetry.md`, `docs/recipes/plugins-and-hooks/01-deploy-on-done-hook.md`, `docs/recipes/plugins-and-hooks/02-custom-pre-gate-hooks.md`, `docs/recipes/plugins-and-hooks/04-authoring-custom-action-plugins.md`, `docs/recipes/workflows/plan-and-code-review.md`; each re-checked against the code at refine.
- [ ] Task 5.3: The samples in `examples/hooks/` name `aapp hooks hash` and honour `AAPP_DRY_RUN`; the kit's own `scripts/kit-on-release.sh` honours `AAPP_DRY_RUN` in place of the payload's `test` field.
- [ ] Task 5.4: The final member of P-204 gets the clean-up task for `templates/skills/aapp-hooks/registry.tsv` (its comment names `aapp hooks list` and `aapp hooks hash`).
- [ ] Task 5.5: Nothing in `ARCHITECTURE.md` or `.agents/CODEMAP.md`: P-204's `## Architecture & Codemap` holds the changes, changed only through Task 5.6's requests.
- [ ] Task 5.6: At start, the two heading requests of §2.6 on P-204 (`aapp amend request P-218 heading "<heading>" "<reason>"`). No test: a group plan's text.

### Phase 6: Verification
- [ ] Task 6.1: Full suite (`aapp test strict quiet`); log every finding outside the Target Files as an issue (`aapp issue log`).

---

## 💥 4. Blast Radius & System Boundaries

### 📂 Target Files (Modifications & Additions)
> **Rule for Execution Agent:** You are strictly forbidden from modifying any files outside of this explicit list without prior human approval.
>
> **Authoring rule:** the **first** `backticked path` on a line is the target. Everything after it is prose.
- [ ] `lib/AAPP/Runner/Init.pm` -> Spec and result; stages only its own paths (#275).
- [ ] `lib/AAPP/Runner/Install.pm` -> Spec and result.
- [ ] `lib/AAPP/Runner/Upgrade.pm` -> Spec and result.
- [ ] `lib/AAPP/Runner/Uninstall.pm` -> Spec and result.
- [ ] `lib/AAPP/Runner/Version.pm` -> Spec and result.
- [ ] `lib/AAPP/Runner/Hooks.pm` -> The `hooks` noun.
- [ ] `NEW FILE` -> `lib/AAPP/Runner/Hooks/List.pm` -> `hooks list`.
- [ ] `NEW FILE` -> `lib/AAPP/Runner/Hooks/Events.pm` -> `hooks events`.
- [ ] `NEW FILE` -> `lib/AAPP/Runner/Hooks/Test.pm` -> `hooks test`.
- [ ] `NEW FILE` -> `lib/AAPP/Runner/Hooks/Hash.pm` -> `hooks hash`.
- [ ] `lib/AAPP/Runner/Plugins.pm` -> The `plugins` noun.
- [ ] `NEW FILE` -> `lib/AAPP/Runner/Plugins/List.pm` -> `plugins list`.
- [ ] `lib/AAPP/Runner/HookHash.pm` -> Deleted.
- [ ] `lib/AAPP/Runner/HookRun.pm` -> Deleted.
- [ ] `lib/AAPP/Runner/HookStatus.pm` -> Deleted.
- [ ] `lib/AAPP/Runner/HookTest.pm` -> Deleted.
- [ ] `lib/AAPP/Runner/PluginStatus.pm` -> Deleted.
- [ ] `lib/AAPP/Hook.pm` -> `hooks` split into list and catalog values; `test_hook` sets `dry_run`; `hash_line` from keywords; the mode allow-list and the default-mode function; results.
- [ ] `lib/AAPP/HookDispatcher.pm` -> `AAPP_DRY_RUN` in the handler's environment; a blank mode from `AAPP::Hook`'s default-mode function.
- [ ] `lib/AAPP/Adoption.pm` -> Its hint names `aapp hooks hash`.
- [ ] `lib/aliases.tsv` -> The conventional aliases.
- [ ] `aapp` -> Its own alias rewrites leave; its lists name canonical commands.
- [ ] `lib/verbs.tsv` -> The `hooks` and `plugins` rows; the old rows leave.
- [ ] `lib/docs/core/hooks.md` -> The forms and tests.
- [ ] `lib/docs/core/install.md` -> The forms and tests.
- [ ] `lib/docs/core/adoption.md` -> The hint's form.
- [ ] `t/core/hooks.t` -> The nouns, the dry run.
- [ ] `t/core/install.t` -> The setup commands, the aliases, #275.
- [ ] `t/actions/E1.pm` -> `aapp hooks hash` calls.
- [ ] `t/actions/E3.pm` -> `aapp hooks hash` calls.
- [ ] `t/actions/E6.pm` -> `aapp hooks hash` calls.
- [ ] `t/core/event_telemetry.t` -> `aapp hooks hash` calls.
- [ ] `t/core/integrate.t` -> `aapp hooks hash` calls.
- [ ] `t/verb/group.t` -> `aapp hooks hash` calls.
- [ ] `t/verb/commit.t` -> `aapp hooks hash` call.
- [ ] `t/verb/issue.t` -> `aapp hooks hash` call.
- [ ] `t/verb/amend.t` -> `aapp hooks hash` call.
- [ ] `t/verb/plan/draft.t` -> `aapp hooks hash` call.
- [ ] `NEW FILE` -> `t/verb/hooks.t` -> The `hooks` command tests.
- [ ] `NEW FILE` -> `t/verb/plugins.t` -> The `plugins` command tests.
- [ ] `NEW FILE` -> `lib/docs/verbs/hooks.md` -> The `hooks` verb contract.
- [ ] `NEW FILE` -> `lib/docs/verbs/plugins.md` -> The `plugins` verb contract.
- [ ] `lib/plugins.tsv` -> Its comment names `aapp plugins list`.
- [ ] `t/core/plugin_protocol.t` -> The plugin step's reads of `hooks` and `plugins`.
- [ ] `lib/docs/core/plugin_protocol.md` -> Its test line.
- [ ] `scripts/kit-on-release.sh` -> Honours `AAPP_DRY_RUN`.
- [ ] `docs/recipes/workflows/plan-and-code-review.md` -> `aapp hooks hash`.
- [ ] `examples/hooks/event-logger.sample` -> `aapp hooks hash`; honours `AAPP_DRY_RUN`.
- [ ] `examples/hooks/fallback-ratchet.sh.sample` -> `aapp hooks hash`; honours `AAPP_DRY_RUN`.
- [ ] `examples/hooks/on-done-sync.sh.sample` -> `aapp hooks hash`; honours `AAPP_DRY_RUN`.
- [ ] `examples/hooks/pickup-sync.sh.sample` -> `aapp hooks hash`; honours `AAPP_DRY_RUN`.
- [ ] `examples/hooks/test-gate.sh.sample` -> `aapp hooks hash`; honours `AAPP_DRY_RUN`.
- [ ] `examples/hooks/doc-write-check.sample` -> Honours `AAPP_DRY_RUN`.
- [ ] `examples/hooks/plan-calls-check.sample` -> Honours `AAPP_DRY_RUN`.
- [ ] `examples/hooks/on-release.sh.sample` -> Honours `AAPP_DRY_RUN`.
- [ ] `CHEATSHEET.md` -> The forms.
- [ ] `docs/reference/02-cli-commands-and-verbs.md` -> The forms and the alias list.
- [ ] `docs/reference/03-configuration-matrix.md` -> `aapp hooks list`.
- [ ] `docs/reference/04-plugin-and-hook-engine.md` -> The nouns; "Dry runs: `aapp hooks test`".
- [ ] `docs/reference/06-plugin-protocol.md` -> `aapp plugins list`.
- [ ] `docs/reference/08-output-json.md` -> The setup, hooks and plugins documents.
- [ ] `docs/reference/09-event-telemetry.md` -> `dry_run` and `AAPP_DRY_RUN`.
- [ ] `docs/recipes/plugins-and-hooks/01-deploy-on-done-hook.md` -> `aapp hooks hash`, `aapp hooks test`.
- [ ] `docs/recipes/plugins-and-hooks/02-custom-pre-gate-hooks.md` -> `aapp hooks hash`, `aapp hooks test`.
- [ ] `docs/recipes/plugins-and-hooks/04-authoring-custom-action-plugins.md` -> `aapp plugins list`.
- [x] `t/core/hooks.t` -> R28 (by P-217)
- [x] `lib/docs/core/hooks.md` -> R29 (by P-217)

### 🧪 Required Test Files
> Test files that must prove this plan's failure cases. Frozen with the blast radius.
- `t/core/install.t`
- `t/core/hooks.t`
- `t/verb/hooks.t`
- `t/verb/plugins.t`
- `t/core/plugin_protocol.t`

### 🛑 Out of Bounds (Do Not Touch)
- [ ] `lib/AAPP/Hooks/WriteGuard.pm` -> Unchanged.
- [ ] `templates/` -> The shared texts are the final member's (Task 5.4).

### Amendments
- R28 2026-11-27 · `t/core/hooks.t` · P-217 help is catalog only: test_action_plugin_fallthrough drops its 'help <plugin>', 'help <plugin> full' and 'aapp <plugin> help' checks; the plugin run checks stay (by P-217, landed `22596726`)
- R29 2026-11-27 · `lib/docs/core/hooks.md` · P-217 help is catalog only: the fallthrough test line names the plugin runs only (by P-217, landed `22596726`)
- **DEV-1** 2026-12-12 · `lib/AAPP/Hook.pm` · The catalog gains the 17 events the kit dispatches but did not list (pre-release, on-release, on-integrate, post-release, pre-pickup, post-pickup, post-ai-mode, post-restore, post-note-<status|stage|push|pull>, post-companion-<add|remove|status|push>): hooks hash and hooks test check the event against AAPP::Hook::events, which would refuse registering them, the kit's own on-release hook included.
- **DEV-2** 2026-12-12 · `t/core/install.t` · test_manifest_and_help_tiers (checked unchanged in Task 4.1) now asks for 27 verbs rows, not 28: the plan removes hook-test, hook-run and hook-hash from lib/verbs.tsv, which leaves 27.
- **DEV-3** 2026-12-12 · `lib/AAPP/Runner/Hooks/Hash.pm` · hooks hash prints its title line on stderr and the registry line alone on stdout: the documented 'aapp hooks hash … >> registry.tsv' otherwise appends the title as a broken registry row.

---

## ❓ 5. Open Questions (Optional / Gate)
*(None — design is fully specified)*

---

## 📦 6. Change Log & Refinement History
* **2026-12-12:** Plan activated into ⚡ In Development via start.
* **2026-12-12:** Plan locked and frozen into 🔷 Frozen via freeze.
* **2026-12-12:** Verb contracts for `hooks` and `plugins`, their tests in `t/verb/`; the missing `hooks hash` callers, `scripts/kit-on-release.sh`, `lib/plugins.tsv` and the review recipe join the Target Files; no test names the old words; `hooks hash` checks `timeout` and `mode`, one default-mode function; a plugin step reads `hooks list`, `events`, `hash` and `plugins list` only; `init` commits only the paths it wrote or removed; the group's two architecture headings requested at start.
* **2026-11-25:** Test inventory: new and altered tests in §3 Required Tests by task, the tests kept green named per task; existing `install.t` tests cover `version` and the install refusal; `test_hooks_events_catalog` moves to `t/core/hooks.t`, beside the command it tests; `test_event_logger_sample` checks the dry run and moves its destination checks to a real event; `t/verb/commit.t` and `t/verb/issue.t` join the Target Files; the test files in §4.
* **2026-11-24:** Drafted for group P-204: the setup commands one task each; `hooks` (`list`, `events`, `test`, `hash`) and `plugins` (`list`) as nouns, the duplicate names leave; `hooks test` sets `dry_run` and `AAPP_DRY_RUN`, documented, the samples honour it; the conventional aliases move into `lib/aliases.tsv`; #275.
