# 🗺️ Plan P-265: Hook Registry
* **Created:** 2026-12-28
* **Last Refined:** 2026-12-30
* **Target Issue:** none
* **Plan ID:** P-265
* **Changelog:** Changed: the hook registry left the project for a folder of the `aapp` user (a home install: the user's settings folder); `aapp hooks add` and `remove` register hooks, with `sudo` on a system install; `aapp.hook.<event>` is gone, `hooks add … local` registers a hook of your own
* **Commit Mode:** microcommits
* **Changelog Mode:** plan
* **Status:** ⚡ In Development
* **Base:** `1d268ee3` (develop)
* **Worktree:** .workspace/P265 (plan/P265-hook-registry)
* **Commits:** `3928c5c4`, `5e0ed04d`, `b8b99890`, `99791580`
<!-- AAPP-PROTOCOL:START v0.9.0 -->
<!-- AAPP-INVARIANTS v0.9.0 -->
> ### ⚡ Critical Execution Invariants (Read Before Writing Code)
> 1. **Blast Radius Lock**: You are strictly confined to the files listed under `### 📂 Target Files`. If write-guard refuses an edit, **do NOT bypass it** with shell scripts or sed — ask the user to add the file to Target Files first.
> 2. **Changelog Requirement**: Every commit touching source code **must** update `CHANGELOG.md` (or `.plans/CHANGELOG.md`). Run syntax checks and automated tests *before* updating the changelog.
> 3. **Attribution Trailer**: Respect configured repo attribution (`git config aapp.aiAttribution`: `none | lax | strict | notes`). When operating in `lax` or `strict` mode, AI commits must carry standard emailless semantic trailers (`AI-Agent:`, `AI-Vendor:`, `AI-Model:`). Synthetic emails are forbidden.
> 4. **Plan-Bound Commits**: Commit implementation with `aapp commit [ note "<text>" ] [ agent <Agent> vendor <Vendor> model <Model> ] "<msg>"` (or set `AAPP_AGENT_*`) so the plan records its commits. Never stage or commit the plan file yourself — the helper commits it alone. `aapp done` archives only recorded work.
> 5. **Mid-Execution Bugs**:
>    - *Non-blocking* (a bug, gap or stale text, including outside your Target Files): do not fix it; log it as an issue (`aapp issue log <sev> <type> file <path> [ file <path> ]... "<symptom>"`) and continue your plan.
>    - *Blocking and unrelated to this plan's change* (even in one of your own Target Files): run `aapp issue hotfix file <path> [ file <path> ]... "<symptom>"` (`plan` after `hotfix` when it clearly needs its own plan) and stop; it logs the issue, queues it and blocks this plan (in a single checkout it also stashes your uncommitted work in those files). The fix runs in the main checkout (`aapp issue fix next-blocker`).
>    - *Caused by this plan's change, or in code it must rewrite anyway*: that is plan work; fix it here.
> 6. **User Documentation Sync**: If your implementation introduces or alters user-facing behavior, CLI commands/options, configuration flags, or operational workflows, you **must** update documentation in accordance with the locations and conventions defined in `.agents/PROJECT.MD` (e.g. `MANUAL.md`, `README.md`, or `docs/`). End users and adopters must never be left guessing about new or changed system behavior. Documentation files and `.agents/PROJECT.MD` are always-allowed workspace invariants.
> 7. **Architecture & Codemap Sync**: If your implementation introduces new files, functions, CLI verbs, or alters architectural boundaries, you **must** update `ARCHITECTURE.md` and `.agents/CODEMAP.md` (or repo-root `CODEMAP.md`). Both files are always-allowed workspace invariants. A group member (`* **Group:**`) leaves both to its group plan's `## Architecture & Codemap` section, which the group's `done` applies.
> 8. **Fail-Closed Invariant**: Silent fallbacks (`|| true`, `|| pwd`, unchecked defaults, empty catch blocks) are strictly prohibited. Every operation must fail closed with a clear diagnostic unless a fallback is explicitly justified in code comments and registered under §2's Fallback Inventory.
> 9. **Execution Scratchpad (Optional Helper)**: Use `.plans/pickup/scratch/<plan-id>.md` as a shared working board when a task benefits from it—jotting notes, edge cases, or breaking a large §3 task into micro-tasks to resume across sessions or delegate to subagents (tick the §3 task only once its micro-tasks are verified). Check it when resuming if non-empty, and update its `Handoff State` before yielding. Out-of-scope findings still follow Invariant 5 at once, and anything that must last goes into the plan or a commit before done/abort removes the file; never cite the scratch file in a plan, a commit or the changelog.
> 10. **Project Rules**: Apply every rule in `.agents/PROJECT.MD` while implementing: its conventions, checks and documentation targets bind this plan as much as the invariants above.
<!-- AAPP-PROTOCOL:END -->

---

## 1. Context & Architectural Goal
The hook registry decides which programs the kit runs. Today it is `.agents/skills/aapp-hooks/registry.tsv`, in the project and owned by the user, so an agent can change it. `git config aapp.hook.<event>` adds a hook too, without any hash.

**Goal:**
- The registry lies outside the project. On a system install it belongs to the `aapp` user, and registering a hook needs `sudo`.
- Every hook is registered the same way, with its hash. A person's own hooks too: they only observe, and an administrator can turn them off.
- The team tracks the same registry in git. A pull says when it differs from what this machine runs, a push when a hook of this clone changed.

**Needs P-263** (the system install, the `aapp` user, switching the user, the repository's name): it starts after that plan is done.

---

## 2. Technical Blueprint
### 2.1 Where the registry lies
| Install | File | Owner |
| :--- | :--- | :--- |
| System | `<system config folder>/hooks/<project>.tsv` (`/etc/aapp/hooks/` on Linux) | `aapp`; readable by all, writable by the owner only |
| Home | `<user config folder>/hooks/<project>.tsv` (`~/.config/aapp/hooks/`) | the user |

- The folders come from `AAPP::Paths::sys_conf_dir` and `user_conf_dir`. `main.conf` beside `hooks` stays root's.
- **The system's `hooks` folder** (0755, owned by `aapp`) is made by `AAPP::SystemInstall`, on `install` and `upgrade`. When it is missing `hooks add` refuses, naming `aapp upgrade`. A registry file there gets mode 0644 after writing, whatever the `umask`.
- Which row holds is P-263's one answer to "is this a system install", so a clone's `./aapp` beside a system kit uses the system registry too.
- `<project>` is the repository's name as in the log, `<name>.<hash>` (P-263 §2.6, the same sub); the file's first line is `# <path>`. Linked worktrees use the main checkout's file.
- One accessor, `AAPP::Hook::registry_file`, and one reader; `HookDispatcher`, `Hook`, `Sync`, `Plan`, `Adoption` and `Init` each build the path or read the file themselves today.
- The five columns stay; the hash is no longer optional. The mode is `gate`, `notify` or, in the machine's registry only, `local` (2.2).

### 2.2 Registering
- `aapp hooks add <path> event <event> [ timeout <seconds> ] [ mode <gate|notify> ]` takes the script's hash and writes its line, replacing the one of the same script and event.
- `event` is mandatory with a path. A script outside the project and one that is not executable are refused.
- **The script goes with its line:** one that lies in `.agents` is committed together with the team's registry. One on the code branch that is not committed as it is on disk is registered with a warning, since the others get the hash without the script.
- **A hook of one's own:** `aapp hooks add <path> event <event> [ timeout <seconds> ] local`, in place of `mode`.
    - It is written to the machine's registry only, with the mode `local`; nothing is committed, and `.agents` need not be mounted.
    - The script may lie outside the project, for example in the home; its path is then absolute. It must be executable, and its hash is compared before each run like any other.
    - It observes as `notify` does and never stops a step. `on-*` events are refused, since their hook does the step's work; `on-pickup` is taken, as it blocks nothing and the ideas are private to the clone.
    - The team's registry is not compared with it, and it does not count as this machine's registration of a team hook.
- `aapp hooks add` alone registers what the team's registry (2.3) has and this machine lacks or has otherwise, printing each: the one command for a new clone, CI, or after a sync. A script whose hash is not the team's is refused. It leaves the team's registry as it is.
- `aapp hooks remove <path> event <event>` takes the line out of both registries; one that no longer has it is no failure. For a `local` line the team's is not touched.
- **On a system install both need root:** the effective user is 0, by `sudo` or in an admin script that runs as root already; no caller is needed. They join the commands allowed under `sudo`.
    - The project's part (reading it, the hash, the team's registry) runs as the owner of the project's git folder, taken from the file system, with that user's `HOME` from the user database. When root owns it, root does it.
    - A process that is `aapp`, real and effective, writes the machine's registry. Root only starts the two, with P-263's `switch_user`.
    - `aapp` does not look for the repository as root for these two; the owner's process does.
    - Another user is refused with the full line to run, from P-263's accessor (`sudo /usr/local/bin/aapp hooks add …`).
- **Order:** the team's registry is written and committed first (`rules(agents): …`, in the `.agents` folder `AAPP::Paths` names), then the machine's. When the second fails, `aapp hooks add` completes it. Where `.agents` is not mounted, the forms with a path refuse, `local` apart.
- The commit is the kit's own, so `aapp.aiAttribution` does not stop it.
- `aapp hooks hash`, which prints a line to append by hand, is dropped.

### 2.3 The team's registry
- `.agents/hooks/registry.tsv`, in git: the same five columns, hashes included, read by the same reader. `add` and `remove` write it too, as the project's owner or the user, and commit it.
- **It runs nothing.** Only the machine's registry (2.1) does, so a change that arrives from git, or that an agent makes, waits for a person.
- **The pull step** compares the two registries once the files have arrived. `aapp sync` runs that step, so it has no check of its own. Each difference is printed with the remote and its command:
    - new, or another hash, timeout or mode: `aapp hooks add` (with `sudo` on a system install)
    - gone from the team's: `aapp hooks remove <path> event <event>`; until then it still runs here
- **The push step** looks at the hooks of this clone before they go out (in `aapp sync`, after its pull; before the handler when `on-sync` does both), and names:
    - a script whose hash is not the one in the team's registry: the others would have it refused; `aapp hooks add <path> event <event>` brings the registry up to date
    - each hook the commits to be pushed add, change or remove in the team's registry; on the first push, every one
- Both only report: the pull or push goes on. A script can differ because the code branch is behind, which is no reason to stop.
- Neither runs when `aapp.syncWorktrees` leaves `.agents` out.
- They hold for every remote (`aapp.remote`, or the one named), and when an `on-sync` handler moves the files.
- **A separate repository:** a team can keep the kit's branches in another repository than the code, where only reviewers may push. A registry change an agent commits in its clone then does not reach the team. The kit needs nothing for this; the documents describe it.
- `aapp status` shows one line while they differ.
- **At a step:** when the team's registry has an event and path that this machine has not registered, the step refuses, naming `aapp hooks add`; a `post-*` event warns. With another timeout or mode the hook runs as registered here; pull and status name the difference. This also catches a moved project folder, whose registry is not found under the new path.
- A hook registered here runs whether or not the team's registry names it, so removing a line there switches nothing off.

### 2.4 Running
- The script's hash is compared before each run, as today: a changed script does not run until it is registered again, and the step is refused. With a `local` hook the step goes on: a warning names the script and the `hooks add` line.
- **In the log** the event of each hook names its `mode` (`gate`, `notify`, `local`). A hook that did not run has `called` 0 and says why in `skip_reason`: `sha_mismatch`, `missing`, `not_executable`, or `local_disabled` for `aapp.allowLocalHooks`.
- The registry is the only source of hooks: `aapp.hook.<event>` is dropped on every install, from git config and from the keys of a `main.conf`. `aapp.hookTimeout` goes with it, since the timeout is part of the registration.
- **`aapp.allowLocalHooks`** (default `true`, in `AAPP::Constants`) decides whether `local` hooks run. On a system install only the system `main.conf` sets it; on a home install git config or a `main.conf`. With `false` they stay registered and do not run, `aapp hooks list` says so, and `hooks add … local` refuses, naming the setting. The team's hooks are not affected.
- `init` seeds `aapp.syncStrategy` from this machine's registry only.

### 2.5 The write guard
- Edit tools are refused in the kit's settings folders, the user's and the system's, before the allowlist is read: it lets them into `~/.config` today.
- The list of the kit's own files (`AAPP::KitFiles`) names no hook registry any more; its rule for `aapp-*` folders stays, for the plugins.

### 2.6 What it does not stop
- On a home install an agent with a shell can write the registry; the write guard refuses its edit tools.
- `sudo` without a password (many containers) registers for an agent as well.

### 🔄 Migration & Compatibility Strategy
- **Compatibility Mode**: `Clean Break`: nothing reads, names or removes the registry in the project or `aapp.hook.<event>`. A project registers its hooks again, those from git config too, and deletes the old folder and settings by hand; the release notes say so.
- **Fallback Inventory**: `None (Clean Break)`

---

## 🔨 3. Implementation Steps & Execution Checklist
*Phased progression checklist. Mark tasks completed (`[x]`) as you progress so any interrupted or resumed session knows exactly where to pick up. A task given up is closed by a deviation (`aapp amend deviation <id> task <n.m> "<reason>"`, written `[-]`); `aapp done` refuses open tasks.*

### Phase 1: The registry
- [x] Task 1.1: `registry_file` and the one reader; every reader uses them. Tests: `test_registry_place`, `test_registry_readers`.
- [x] Task 1.2: The test helper `AAPP::Tests` registers through them; the suites that write the old path follow.

### Phase 2: Commands
- [x] Task 2.1: `hooks add` and `hooks remove`; `hooks hash` goes. Tests: `test_hooks_add`, `test_hooks_add_local`, `test_hooks_remove`, `test_hooks_add_from_team`.
- [x] Task 2.2: On a system install: root, the `hooks` folder, the project's owner, the two processes. Tests: `test_hooks_add_on_system_install`, `test_system_hooks_folder`.

### Phase 3: Running
- [x] Task 3.1: The team's registry at a step. Test: `test_team_hook_not_registered`.
- [x] Task 3.2: The checks in the pull and the push step, and the line in `status`. Tests: `test_pull_names_registry_changes`, `test_push_names_changed_hooks`, `test_status_names_registry_difference`.
- [x] Task 3.3: Hooks from git config go, with `aapp.hookTimeout`; `local` hooks and `aapp.allowLocalHooks`. Tests: `test_local_hooks`, `test_hook_event_mode_and_reason`, `test_allow_local_hooks_place`; `test_local_config_hooks` goes.
- [x] Task 3.4: The write guard; the list of the kit's own files. Tests: `test_settings_folders_refused`, `test_kit_files_list` (altered).
- [x] Task 3.5: `init` ships and seeds no hooks folder below the skills; its lines for the old one go, and what the tests hold of it.

### Phase 4: Verification & Documentation
- [x] Task 4.1: Update the documents in Target Files.
- [ ] Task 4.2: In a throwaway container with `sudo`: add, run, change the script (refused), add again, remove; the file belongs to `aapp` and the user cannot write it, and what is committed in `.agents` belongs to the user. The same as root without `sudo`.
- [x] Task 4.3: The full suite passes (`aapp test`).
- [ ] Task 4.4: Before this plan's own `done`, whose test gate is one of them: the developer registers this repository's hooks (`test-gate.sh`, `kit-on-release.sh`) again and deletes the old registry folder and `aapp.hook.on-release` in git config.
- [ ] Task 4.5: Log every finding outside the Target Files as an issue (`aapp issue log`).

### Required Tests
*The suite never runs as root: the user switch is passed in, as in P-263.*
- `t/core/hooks.t::test_registry_place` (new): the file for a system and a home install; the same from a linked worktree and from a clone's `./aapp` beside a system kit; two projects of one name differ.
- `t/core/hooks.t::test_registry_readers` (new): a registered `on-sync` and `on-integrate` handler is found by sync and by `done`; a line without a hash is refused.
- `t/verb/hooks.t::test_hooks_add` (new): the line has the script's hash and the defaults; adding again replaces it; a path without an event, an unknown event, a bad mode, and a script that is missing, not executable or outside the project refuse, writing nothing; so does an unmounted `.agents`. A script in `.agents` is in the commit with the line and nothing else is; an uncommitted one on the code branch gives the warning.
- `t/verb/hooks.t::test_hooks_add_local` (new): the line is in the machine's registry only and nothing is committed, also with `.agents` unmounted; a script outside the project is taken; `on-pickup` is taken; any other `on-*` event, `mode` beside `local` and a script that is not executable refuse; with `aapp.allowLocalHooks` `false` it refuses, naming the setting.
- `t/verb/hooks.t::test_hooks_remove` (new): only that line goes, a `local` one without a commit, from the machine's and the team's registry; one gone from the team's already leaves the machine's without a commit; one in neither refuses.
- `t/verb/hooks.t::test_hooks_add_from_team` (new): a missing and a changed hook are registered; a script with another hash refuses; with no team registry it refuses, naming the form with a path; no commit is made.
- `t/verb/hooks.t::test_hooks_add_on_system_install` (new): refused for another user than root, with the full line to run; as root, with and without a caller, the hash is taken as the project's owner and the file written as `aapp`, mode 0644; root runs no git; a missing `hooks` folder refuses, naming `aapp upgrade`.
- `t/core/system_install.t::test_system_hooks_folder` (new): made on `install` and on `upgrade`, with owner and mode; an existing registry is kept.
- `t/core/config.t::test_allow_local_hooks_place` (new): on a system install the system `main.conf` counts, git config and the user's file do not; on a home install each does.
- `t/core/hooks.t::test_team_hook_not_registered` (new): a `pre-*` and an `on-*` step refuse, a `post-*` warns; a registered hook missing from the team's registry still runs; a team hook that is not registered never runs; one with another mode runs as registered here; a `local` line does not stand for the team's hook.
- `t/core/sync.t::test_pull_names_registry_changes` (new): after `pull`, and once only after `sync`, a new, a changed and a removed hook are each named with the command; the machine's registry is as it was; nothing is printed when they agree, or for a `local` hook. The same from a second remote, named in the output, and through an `on-sync` handler.
- `t/core/sync.t::test_push_names_changed_hooks` (new): a changed script not registered again, and a registry line added by a commit to be pushed, are each named and the push succeeds; nothing is printed when no hook changed, for a hook `sync` has just pulled, or when `.agents` is not synced; a first push names every hook.
- `t/verb/status.t::test_status_names_registry_difference` (new).
- `t/core/hooks.t::test_local_hooks` (new): a `local` hook runs, and its failure stops nothing; a changed or missing script does not run, gives a warning and stops nothing; with `aapp.allowLocalHooks` `false` it does not run, the list says so, and the team's hooks run.
- `t/core/event_telemetry.t::test_hook_event_mode_and_reason` (new): the mode of each kind, the exit code of a failed `local` hook, and each reason of a hook that did not run.
- `t/core/write-guard.t::test_settings_folders_refused` (new): inside and outside a repository; another file in `~/.config` is allowed as today.
- `t/core/kit_files.t::test_kit_files_list` (altered): the example of a project's `aapp-*` folder is a plugin, not the registry.

---

## 💥 4. Blast Radius & System Boundaries
*Defines exactly what files may be modified or created. Serves as a strict boundary wall for execution.*

### 📂 Target Files (Modifications & Additions)
> **Rule for Execution Agent:** You are strictly forbidden from modifying any files outside of this explicit list without prior human approval.
>
> **Authoring rule:** the **first** `backticked path` on a line is the target. Everything after it is prose — the pre-commit hook ignores it, so naming another file in a description does *not* grant access to it. To add a second file, give it its own line. (`NEW FILE` and similar markers are skipped, so the path after them is used.)
- [ ] `NEW FILE` -> `lib/AAPP/Runner/Hooks/Add.pm` -> `aapp hooks add`.
- [ ] `NEW FILE` -> `lib/AAPP/Runner/Hooks/Remove.pm` -> `aapp hooks remove`.
- [ ] `lib/AAPP/Runner/Hooks/Hash.pm` -> removed.
- [ ] `lib/AAPP/Runner/Hooks.pm` -> the words; the list.
- [ ] `lib/AAPP/Hook.pm` -> the accessor, the reader, the comparison.
- [ ] `lib/AAPP/HookDispatcher.pm` -> the reader, the team's registry, `local` hooks; none from git config.
- [ ] `lib/AAPP/Sync.pm` -> the reader; the checks in the pull and the push step.
- [ ] `lib/AAPP/Plan.pm` -> the reader.
- [ ] `lib/AAPP/Adoption.pm` -> the reader; its setup tasks.
- [ ] `lib/AAPP/Runner/Init.pm` -> nothing of the old registry folder.
- [ ] `lib/AAPP/SystemInstall.pm` -> the `hooks` folder (P-263 creates the file).
- [ ] `lib/AAPP/Config.pm` -> the keys of a `main.conf`: no hooks, `aapp.allowLocalHooks`.
- [ ] `lib/AAPP/Runner/Status.pm` -> the line while the registries differ.
- [ ] `aapp` -> `hooks add` and `hooks remove` under `sudo`, without looking for the repository as root; `hooks hash` leaves the plugin reads.
- [ ] `lib/AAPP/Tests.pm` -> the test helper.
- [ ] `templates/skills/aapp-hooks/` -> removed.
- [ ] `lib/AAPP/Hooks/WriteGuard.pm` -> the settings folders.
- [ ] `lib/AAPP/KitFiles.pm` -> its comment on the registry goes.
- [ ] `lib/AAPP/Constants.pm` -> the default of `aapp.allowLocalHooks`.
- [ ] `t/core/kit_files.t` -> test above.
- [ ] `lib/docs/core/kit_files.md` -> no hook registry on the list.
- [ ] `t/core/write-guard.t` -> test above.
- [ ] `lib/docs/core/write-guard.md` -> test contract.
- [ ] `lib/verbs.tsv` -> the words of `hooks`.
- [ ] `examples/hooks/test-gate.sh.sample` -> how it is registered.
- [ ] `examples/hooks/event-logger.sample` -> how it is registered.
- [ ] `examples/hooks/fallback-ratchet.sh.sample` -> how it is registered.
- [ ] `examples/hooks/on-done-sync.sh.sample` -> how it is registered.
- [ ] `examples/hooks/pickup-sync.sh.sample` -> how it is registered.
- [ ] `examples/hooks/plan-calls-check.sample` -> how it is registered.
- [ ] `examples/hooks/registry.tsv.sample` -> the team's registry as an example.
- [ ] `t/core/hooks.t` -> tests above.
- [ ] `t/verb/hooks.t` -> tests above.
- [ ] `t/core/install.t` -> its parts on the old registry folder go.
- [ ] `t/core/system_install.t` -> test above (P-263 creates the file).
- [ ] `t/core/config.t` -> test above.
- [ ] `t/verb/status.t` -> test above.
- [ ] `t/actions/E1.pm` -> the registry's place in its fixtures.
- [ ] `t/actions/E3.pm` -> the registry's place in its fixtures.
- [ ] `t/actions/E6.pm` -> the registry's place in its fixtures.
- [ ] `t/core/event_telemetry.t` -> test above; the registry's place in its fixtures.
- [ ] `lib/docs/core/event_telemetry.md` -> test contract.
- [ ] `t/core/kit_release_hook.t` -> registers its hook.
- [ ] `t/core/integrate.t` -> the registry's place in its fixtures.
- [ ] `t/core/release.t` -> the registry's place in its fixtures.
- [ ] `t/core/sync.t` -> test above; the registry's place in its fixtures.
- [ ] `t/verb/amend.t` -> the registry's place in its fixtures.
- [ ] `t/verb/commit.t` -> the registry's place in its fixtures.
- [ ] `t/verb/group.t` -> the registry's place in its fixtures.
- [ ] `t/verb/issue.t` -> the registry's place in its fixtures.
- [ ] `t/verb/plan/commit.t` -> the registry's place in its fixtures.
- [ ] `t/verb/plan/draft.t` -> the registry's place in its fixtures.
- [ ] `t/verb/plan/freeze-start.t` -> the registry's place in its fixtures.
- [ ] `lib/docs/core/hooks.md` -> test contract.
- [ ] `lib/docs/core/install.md` -> test contract.
- [ ] `lib/docs/core/system_install.md` -> the `hooks` folder, test contract (P-263 creates the file).
- [ ] `lib/docs/core/config.md` -> the keys of a `main.conf`, test contract.
- [ ] `lib/docs/core/sync.md` -> the checks, test contract.
- [ ] `lib/docs/verbs/status.md` -> the line, test contract.
- [ ] `lib/docs/verbs/hooks.md` -> test contract.
- [ ] `MANUAL.md` -> the registry's place and the commands.
- [ ] `CHEATSHEET.md` -> the registry's place and the commands.
- [ ] `ARCHITECTURE.md` -> the registry's place and the commands.
- [ ] `.agents/CODEMAP.md` -> the registry's place and the commands.
- [ ] `docs/concepts/01-worktree-architecture.md` -> the registry's place.
- [ ] `docs/concepts/04-security-and-threat-model.md` -> the registry's place and the commands.
- [ ] `docs/reference/02-cli-commands-and-verbs.md` -> the registry's place and the commands.
- [ ] `docs/reference/03-configuration-matrix.md` -> the registry's place and the commands.
- [ ] `docs/reference/04-plugin-and-hook-engine.md` -> the registry's place and the commands.
- [ ] `docs/reference/08-output-json.md` -> the `hooks` documents.
- [ ] `docs/reference/15-configuration-hierarchy.md` -> no `aapp.hook.<event>`, its example included; `aapp.allowLocalHooks`.
- [ ] `docs/reference/09-event-telemetry.md` -> the registry's place and the commands; `mode` and `skip_reason`.
- [ ] `docs/reference/14-agent-skills-and-slash-commands.md` -> the registry's place and the commands.
- [ ] `docs/recipes/getting-started/adopt-existing-repo.md` -> the registry's place and the commands.
- [ ] `docs/recipes/integrations/github-actions-ci.md` -> the registry's place and the commands.
- [ ] `docs/recipes/plugins-and-hooks/01-deploy-on-done-hook.md` -> the registry's place and the commands.
- [ ] `docs/recipes/plugins-and-hooks/02-custom-pre-gate-hooks.md` -> the registry's place and the commands.
- [ ] `docs/recipes/workflows/plan-and-code-review.md` -> the registry's place and the commands.

Shares files with P-263 and P-268: not in development at the same time.

### 🛑 Out of Bounds (Do Not Touch)
- [ ] `lib/plugins.tsv` -> the kit's plugin registry is another file and stays.

### Amendments
- **DEV-1** 2026-12-30 · `lib/AAPP/HookDispatcher.pm` · skip_reason has a fifth value, not_registered: a team hook this machine has not registered is logged too, not only refused or warned about
- **DEV-2** 2026-12-30 · `lib/AAPP/HookDispatcher.pm` · skip_reason has a fifth value, not_registered: a team hook this machine has not registered is logged too, not only refused or warned about — withdrawn: duplicate of DEV-1
- **R1** 2026-12-30 · P-265 · `lib/AAPP/Runner/Hooks/List.pm` · hooks list reads the registry through the one reader, which can refuse a malformed file; the git config overrides leave its result — committed
- **DEV-3** 2026-12-30 · Task 4.2 ran in a throwaway Debian 12 virtual machine, not a container: no container tool is installed here, and the machine is a full system with real users and sudo

---

## ❓ 5. Open Questions (Optional / Gate)
*Use this section ONLY for genuine, unresolved decisions requiring human input. Write `*(None — design is fully specified)*` only when a plan has no open questions at draft time.*
*Do NOT invent already-decided questions or answer questions yourself.*
*Once the developer answers a question, do NOT delete it — check it off and record the decision taken (`* [x] **Question N:** ... — **Decision:** <decision taken>`) so the decision trail stays in the plan.*
*(None — design is fully specified)*

---

## 📦 6. Change Log & Refinement History
* **2026-12-30:** Plan activated into ⚡ In Development via start.
* **2026-12-30:** Plan locked and frozen into 🔷 Frozen via freeze.
*Tracks how the plan evolved across sessions.*
* **2026-12-30:** Target Files completed: the list of the kit's own files, `Constants`, the worktree page.
* **2026-12-30:** A changed `local` script stops nothing; hook events name the mode and why a hook did not run.
* **2026-12-30:** `hooks add` commits a script in `.agents` with its line; `on-pickup` takes a `local` hook.
* **2026-12-29:** Hooks from git config dropped on every install; `hooks add … local` for a person's own, `aapp.allowLocalHooks` in the system `main.conf`.
* **2026-12-29:** Second review carried in: root without a caller, the project's owner, the `hooks` folder on upgrade, no hooks in `main.conf`, nothing left of the old registry.
* **2026-12-28:** Review carried in: the write guard, the order of the two writes, which scripts, one helper for git config hooks, the checks around a sync.
* **2026-12-28:** Designed: the registry outside the project, owned by `aapp`; `hooks add` and `remove`; the team's registry in git, checked at pull and push.
* **2026-12-28:** Plan initialized from `pickup.md`.
* **2026-12-28:** Refined blast radius and locked module boundaries.

