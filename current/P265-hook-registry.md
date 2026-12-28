# 🗺️ Plan P-265: Hook Registry
* **Created:** 2026-12-28
* **Last Refined:** 2026-12-28
* **Target Issue:** none
* **Plan ID:** P-265
* **Changelog:** Changed: the hook registry left the project for a folder of the `aapp` user (a home install: the user's settings folder); `aapp hooks add` and `remove` register hooks, with `sudo` on a system install
* **Commit Mode:** microcommits
* **Changelog Mode:** plan
* **Status:** 🟣 Under Review
* **Base:** none
* **Commits:** none
<!-- AAPP-PROTOCOL:START v0.9.0 -->
<!-- AAPP-PROTOCOL:END -->

---

## 1. Context & Architectural Goal
The hook registry decides which programs the kit runs. Today it is `.agents/skills/aapp-hooks/registry.tsv`, in the project and owned by the user, so an agent can change it. `git config aapp.hook.<event>` adds a hook too, without any hash.

**Goal:**
- The registry lies outside the project. On a system install it belongs to the `aapp` user, and registering a hook needs `sudo`.
- The team tracks the same registry in git. A pull says when it differs from what this machine runs, a push when a hook of this clone changed.

**Needs P-263** (the system install, the `aapp` user, switching the user): it starts after that plan is done.

---

## 2. Technical Blueprint
### 2.1 Where the registry lies
| Install | File | Owner |
| :--- | :--- | :--- |
| System | `<system config folder>/hooks/<project>.tsv` (`/etc/aapp/hooks/` on Linux) | `aapp`; readable by all, writable by the owner only |
| Home | `<user config folder>/hooks/<project>.tsv` (`~/.config/aapp/hooks/`) | the user |

- The folders come from `AAPP::Paths::sys_conf_dir` and `user_conf_dir`. The `hooks` folder is created by `sudo aapp install`; `main.conf` beside it stays root's.
- `<project>` is the folder name and the first 12 characters of the SHA-256 of the main checkout's real path; any other character than a letter, digit, `.`, `_` or `-` in the folder name becomes `-`; the file's first line is `# <path>`. Linked worktrees use the main checkout's file.
- One accessor, `AAPP::Hook::registry_file`, and one reader; `HookDispatcher`, `Hook`, `Sync`, `Plan`, `Adoption` and `Init` each build the path or read the file themselves today.
- The five columns stay; the hash is no longer optional.

### 2.2 Registering
- `aapp hooks add <path> event <event> [ timeout <seconds> ] [ mode <gate|notify> ]` takes the script's hash and writes its line, replacing the one of the same script and event.
- `event` is mandatory with a path. A script outside the project and one that is not executable are refused.
- `aapp hooks add` alone registers what the team's registry (2.3) has and this machine lacks or has otherwise, printing each: the one command for a new clone, CI, or after a sync. A script whose hash is not the team's is refused. It leaves the team's registry as it is.
- `aapp hooks remove <path> event <event>` takes the line out of both registries; one that no longer has it is no failure.
- **On a system install both need `sudo`** and join the commands allowed under it. The user's process reads the project and takes the hash; a process that is `aapp`, real and effective, writes the registry. Root only starts the two. The user's process has the user's own `HOME`.
- **Order:** the team's registry is written and committed first (`rules(agents): …`, in the `.agents` folder `AAPP::Paths` names), then the machine's. When the second fails, `aapp hooks add` completes it. Where `.agents` is not mounted, the forms with a path refuse.
- The commit is the kit's own, so `aapp.aiAttribution` does not stop it.
- `aapp hooks hash`, which prints a line to append by hand, is dropped.

### 2.3 The team's registry
- `.agents/hooks/registry.tsv`, in git: the same five columns, hashes included, read by the same reader. `add` and `remove` write it too, as the user, and commit it.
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
- The script's hash is compared before each run, as today: a changed script is refused until it is registered again.
- `aapp.hook.<event>` in the git config: on a system install it is not run, and `aapp hooks list` says so, apart from hooks turned off by `aapp.allowLocalHooks`; on a home install it works as today. One helper in `AAPP::Hook` answers for the dispatcher, `Sync`, `Plan` and `Adoption`.
- `init` seeds `aapp.syncStrategy` from this machine's registry only.

### 2.5 The write guard
- Edit tools are refused in the kit's settings folders, the user's and the system's, before the allowlist is read: it lets them into `~/.config` today.

### 2.6 What it does not stop
- On a home install an agent with a shell can write the registry; the write guard refuses its edit tools.
- `sudo` without a password (many containers) registers for an agent as well.

### 🔄 Migration & Compatibility Strategy
- **Compatibility Mode**: `Clean Break`: `init` removes `.agents/skills/aapp-hooks/`; nothing reads it. A project registers its hooks again.
- **Fallback Inventory**: `None (Clean Break)`

---

## 🔨 3. Implementation Steps & Execution Checklist
*Phased progression checklist. Mark tasks completed (`[x]`) as you progress so any interrupted or resumed session knows exactly where to pick up. A task given up is closed by a deviation (`aapp amend deviation <id> task <n.m> "<reason>"`, written `[-]`); `aapp done` refuses open tasks.*

### Phase 1: The registry
- [ ] Task 1.1: `registry_file` and the one reader; every reader uses them. Tests: `test_registry_place`, `test_registry_readers`.
- [ ] Task 1.2: The test helper `AAPP::Tests` registers through them; the suites that write the old path follow.

### Phase 2: Commands
- [ ] Task 2.1: `hooks add` and `hooks remove`; `hooks hash` goes. Tests: `test_hooks_add`, `test_hooks_remove`, `test_hooks_add_from_team`.
- [ ] Task 2.2: On a system install: `sudo`, the owner, the two processes. Test: `test_hooks_add_on_system_install`.

### Phase 3: Running
- [ ] Task 3.1: The team's registry at a step. Test: `test_team_hook_not_registered`.
- [ ] Task 3.2: The checks in the pull and the push step, and the line in `status`. Tests: `test_pull_names_registry_changes`, `test_push_names_changed_hooks`, `test_status_names_registry_difference`.
- [ ] Task 3.3: Git config hooks on a system install. Test: `test_config_hooks_not_run_on_system_install`.
- [ ] Task 3.4: The write guard. Test: `test_settings_folders_refused`.
- [ ] Task 3.5: `init` ships and seeds no `aapp-hooks` folder and removes the old one. Test: `test_init_removes_project_registry`.

### Phase 4: Verification & Documentation
- [ ] Task 4.1: Update the documents in Target Files.
- [ ] Task 4.2: In a throwaway container with `sudo`: add, run, change the script (refused), add again, remove; the file belongs to `aapp` and the user cannot write it.
- [ ] Task 4.3: The full suite passes (`aapp test`).
- [ ] Task 4.4: The developer registers this repository's own hooks (`test-gate.sh`, `kit-on-release.sh`) again.
- [ ] Task 4.5: Log every finding outside the Target Files as an issue (`aapp issue log`).

### Required Tests
*The suite never runs as root: the user switch is passed in, as in P-263.*
- `t/core/hooks.t::test_registry_place` (new): the file for a system and a home install; the same from a linked worktree; two projects of one name differ.
- `t/core/hooks.t::test_registry_readers` (new): a registered `on-sync` and `on-integrate` handler is found by sync and by `done`; a line without a hash is refused.
- `t/verb/hooks.t::test_hooks_add` (new): the line has the script's hash and the defaults; adding again replaces it; a path without an event, an unknown event, a bad mode, and a script that is missing, not executable or outside the project refuse, writing nothing; so does an unmounted `.agents`.
- `t/verb/hooks.t::test_hooks_remove` (new): only that line goes, from the machine's and the team's registry; one gone from the team's already leaves the machine's without a commit; one in neither refuses.
- `t/verb/hooks.t::test_hooks_add_from_team` (new): a missing and a changed hook are registered; a script with another hash refuses; with no team registry it refuses, naming the form with a path; no commit is made.
- `t/verb/hooks.t::test_hooks_add_on_system_install` (new): refused without `sudo`; with it the hash is taken as the user and the file written as `aapp`.
- `t/core/hooks.t::test_team_hook_not_registered` (new): a `pre-*` and an `on-*` step refuse, a `post-*` warns; a registered hook missing from the team's registry still runs; a team hook that is not registered never runs; one with another mode runs as registered here.
- `t/core/sync.t::test_pull_names_registry_changes` (new): after `pull`, and once only after `sync`, a new, a changed and a removed hook are each named with the command; the machine's registry is as it was; nothing is printed when they agree. The same from a second remote, named in the output, and through an `on-sync` handler.
- `t/core/sync.t::test_push_names_changed_hooks` (new): a changed script not registered again, and a registry line added by a commit to be pushed, are each named and the push succeeds; nothing is printed when no hook changed, for a hook `sync` has just pulled, or when `.agents` is not synced; a first push names every hook.
- `t/verb/status.t::test_status_names_registry_difference` (new).
- `t/core/hooks.t::test_config_hooks_not_run_on_system_install` (new): not run by the dispatcher, sync or `done`, and the list says so; run on a home install.
- `t/core/write-guard.t::test_settings_folders_refused` (new): inside and outside a repository; another file in `~/.config` is allowed as today.
- `t/core/install.t::test_init_removes_project_registry` (new).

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
- [ ] `lib/AAPP/HookDispatcher.pm` -> the reader, the team's registry, git config hooks.
- [ ] `lib/AAPP/Sync.pm` -> the reader; the checks in the pull and the push step.
- [ ] `lib/AAPP/Plan.pm` -> the reader.
- [ ] `lib/AAPP/Adoption.pm` -> the reader; its setup tasks.
- [ ] `lib/AAPP/Runner/Init.pm` -> no `aapp-hooks` folder.
- [ ] `lib/AAPP/Runner/Install.pm` -> the `hooks` folder.
- [ ] `lib/AAPP/Runner/Status.pm` -> the line while the registries differ.
- [ ] `aapp` -> `hooks add` and `hooks remove` under `sudo`; `hooks hash` leaves the plugin reads.
- [ ] `lib/AAPP/Tests.pm` -> the test helper.
- [ ] `templates/skills/aapp-hooks/` -> removed.
- [ ] `lib/AAPP/Hooks/WriteGuard.pm` -> the settings folders.
- [ ] `t/core/write-guard.t` -> test above.
- [ ] `lib/docs/core/write-guard.md` -> test contract.
- [ ] `lib/verbs.tsv` -> the words of `hooks`.
- [ ] `examples/hooks/test-gate.sh.sample` -> how it is registered.
- [ ] `examples/hooks/event-logger.sample` -> how it is registered.
- [ ] `examples/hooks/fallback-ratchet.sh.sample` -> how it is registered.
- [ ] `examples/hooks/on-done-sync.sh.sample` -> how it is registered.
- [ ] `examples/hooks/pickup-sync.sh.sample` -> how it is registered.
- [ ] `t/core/hooks.t` -> tests above.
- [ ] `t/verb/hooks.t` -> tests above.
- [ ] `t/core/install.t` -> tests above.
- [ ] `t/verb/status.t` -> test above.
- [ ] `t/actions/E1.pm` -> the registry's place in its fixtures.
- [ ] `t/actions/E3.pm` -> the registry's place in its fixtures.
- [ ] `t/actions/E6.pm` -> the registry's place in its fixtures.
- [ ] `t/core/event_telemetry.t` -> the registry's place in its fixtures.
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
- [ ] `lib/docs/core/sync.md` -> the checks, test contract.
- [ ] `lib/docs/verbs/status.md` -> the line, test contract.
- [ ] `lib/docs/verbs/hooks.md` -> test contract.
- [ ] `MANUAL.md` -> the registry's place and the commands.
- [ ] `CHEATSHEET.md` -> the registry's place and the commands.
- [ ] `ARCHITECTURE.md` -> the registry's place and the commands.
- [ ] `.agents/CODEMAP.md` -> the registry's place and the commands.
- [ ] `docs/concepts/04-security-and-threat-model.md` -> the registry's place and the commands.
- [ ] `docs/reference/02-cli-commands-and-verbs.md` -> the registry's place and the commands.
- [ ] `docs/reference/03-configuration-matrix.md` -> the registry's place and the commands.
- [ ] `docs/reference/04-plugin-and-hook-engine.md` -> the registry's place and the commands.
- [ ] `docs/reference/08-output-json.md` -> the `hooks` documents.
- [ ] `docs/reference/15-configuration-hierarchy.md` -> `aapp.hook.<event>` on a system install.
- [ ] `docs/reference/09-event-telemetry.md` -> the registry's place and the commands.
- [ ] `docs/reference/14-agent-skills-and-slash-commands.md` -> the registry's place and the commands.
- [ ] `docs/recipes/getting-started/adopt-existing-repo.md` -> the registry's place and the commands.
- [ ] `docs/recipes/integrations/github-actions-ci.md` -> the registry's place and the commands.
- [ ] `docs/recipes/plugins-and-hooks/01-deploy-on-done-hook.md` -> the registry's place and the commands.
- [ ] `docs/recipes/plugins-and-hooks/02-custom-pre-gate-hooks.md` -> the registry's place and the commands.
- [ ] `docs/recipes/workflows/plan-and-code-review.md` -> the registry's place and the commands.

### 🛑 Out of Bounds (Do Not Touch)
- [ ] `lib/plugins.tsv` -> the kit's plugin registry is another file and stays.

---

## ❓ 5. Open Questions (Optional / Gate)
*Use this section ONLY for genuine, unresolved decisions requiring human input. Write `*(None — design is fully specified)*` only when a plan has no open questions at draft time.*
*Do NOT invent already-decided questions or answer questions yourself.*
*Once the developer answers a question, do NOT delete it — check it off and record the decision taken (`* [x] **Question N:** ... — **Decision:** <decision taken>`) so the decision trail stays in the plan.*
*(None — design is fully specified)*

---

## 📦 6. Change Log & Refinement History
*Tracks how the plan evolved across sessions.*
* **2026-12-28:** Review carried in: the write guard, the order of the two writes, which scripts, one helper for git config hooks, the checks around a sync.
* **2026-12-28:** Designed: the registry outside the project, owned by `aapp`; `hooks add` and `remove`; the team's registry in git, checked at pull and push.
* **2026-12-28:** Plan initialized from `pickup.md`.
* **2026-12-28:** Refined blast radius and locked module boundaries.

