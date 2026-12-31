# write-guard

- **Two paths:** the written path (`AAPP::Paths::abs_path`) and the real path (`real_path`), the file the
  write lands in. Self-protection reads the written path, the credentials list both, every later
  decision the real path only; the folders it is compared with are real paths too.
- **Self-protection:** the kit's own paths come from `AAPP::KitFiles` (`refusal`) and are compared with the
  absolute written path, so a mounted `.githooks` or `.agents` changes nothing. An edit in the
  home-installed kit is refused by either path (`home_kit_refusal`).
- **Settings folders:** an edit in the kit's settings folder of the user or the system, which hold the hook
  registries, is refused by either path (`settings_refusal`), before the allowlist, in a repository or not.
- **Links:** a link is decided as the file it leads to: another file of the repository by the plan, a
  companion's file by the companion's guard, anything else by the allowlist. Listing the link as a
  Target File grants nothing. A loop is denied. A denial names both paths when they differ.
- **Companions:** the project names them (`aapp.companion.<name>.path`), so on a system install one without a
  guard of its own is open only through the system's `aapp.allowPath`; on a home install it is open.

## Tests
Run: `aapp test write-guard`

- `t/core/write-guard.t::test_targets_and_shared_docs_decide` -> declared targets, `.plans/`, `.agents/` rules, invariant anchors and shared docs are allowed; Out of Bounds, prose-only and undeclared files are denied, by command line and by JSON payload alike
- `t/core/write-guard.t::test_self_protection` -> the hook settings, the kit's governance skills, the hooks, `.git/hooks` and other agents' rule files are denied; a user's own skill is allowed
- `t/core/write-guard.t::test_self_protection_in_mounted_worktrees` -> with `.githooks` and `.agents` mounted as worktrees, a hook, the guard, a kit skill and the agent settings are denied, also from inside `.agents`; `PROJECT.MD`, `CODEMAP.md` and a project's own skill are allowed
- `t/core/write-guard.t::test_home_kit_refused` -> an edit in the home-installed kit is denied, by its path and through a link; a checkout linked there by `aapp develop` is decided by the plan
- `t/core/write-guard.t::test_settings_folders_refused` -> inside and outside a repository an edit in the kit's settings folder, the user's or the system's, is denied, by its path, through a link and with `aapp.allowPath`; another file in `~/.config` is allowed
- `t/core/write-guard.t::test_active_buffer_picks_the_plan` -> the bound plan's targets and Out of Bounds apply, not another plan's; two plans in development with no binding deny
- `t/core/write-guard.t::test_blocked_plan_grants_nothing` -> work bound to a blocked plan, or unbound work targeting a halted (`was ⚡ In Development`) plan, is denied (`blocked`)
- `t/core/write-guard.t::test_implemented_plan_writes_nothing` -> work bound to a `🏁 Implemented` plan, or unbound work adopting it, is denied (`implemented`); its targets stay held for other checkouts (`held`)
- `t/core/write-guard.t::test_blocked_plan_does_not_block_active_plan` -> a `🟥 BLOCKED` plan (pre-start or halted) does not block a different active `⚡ In Development` plan from writing its own targets
- `t/core/write-guard.t::test_pre_start_blocked_restricts_nothing` -> a plan blocked before starting (`was 🟣 Under Review`) restricts no unbound writes
- `t/core/write-guard.t::test_guard_follows_adopter_statuses` -> adopter statuses from `aapp.planState.*` block or grant as the kit's do
- `t/core/write-guard.t::test_fails_open_on_bad_input` -> with no plans, garbage, empty or non-file payloads, and `SKIP_BLAST_RADIUS=1`, the guard allows; self-protection still holds
- `t/core/write-guard.t::test_deny_payload_schema` -> a denial prints the decision with `hookSpecificOutput` for PreToolUse and names the violation on stderr
- `t/core/write-guard.t::test_large_payload_denied` -> a payload over 300 KB is still denied with exit 2
- `t/core/write-guard.t::test_latin1_byte_payload_decides` -> a payload holding a bare Latin-1 byte (not UTF-8) is read and decided, not a crash
- `t/core/write-guard.t::test_external_paths_and_precedence` -> agent memory, scratch and `aapp.allowPath` paths are allowed; other external paths are denied; self-protection and the hard-deny list win over the allowlist; traversal is closed; MultiEdit is enforced
- `t/core/write-guard.t::test_companion_without_guard` -> on a home install it is open; on a system install denied, though the project's `aapp.allowPath` names it, and allowed once the system's file does
- `t/core/write-guard.t::test_glob_targets` -> `*`, `**`, `?`, bracket classes and directory prefixes match as globs, in targets and Out of Bounds
- `t/core/write-guard.t::test_parser_boundaries` -> quoted and foreign-section paths are denied; Required Test Files are allowed
- `t/core/write-guard.t::test_only_in_development_plans_grant` -> a frozen plan restricts nothing on its own and grants nothing beside a plan in development; a retired status grants nothing
- `t/core/write-guard.t::test_active_verb_switches_plan` -> `aapp active <id>`, `swap` and `clear` move the guard from plan to plan
- `t/core/write-guard.t::test_freeze_start_grants_at_once` -> after `freeze-start` the plan's targets are allowed and other files denied
- `t/core/write-guard.t::test_linked_worktree_and_held_plans` -> a linked worktree reads the primary's plans; an unbound checkout neither writes nor adopts a plan held elsewhere
- `t/core/write-guard.t::test_workspace_worktree_reads_its_buffer` -> a `.workspace` worktree and the primary each follow their own binding, for files in subdirectories too
- `t/core/write-guard.t::test_plans_as_linked_worktree` -> with `.plans` a linked worktree, planning writes inside it are allowed and code outside the plan still denied
- `t/core/write-guard.t::test_pause_blocks_code_writes` -> while paused only pickup, issues and `current/` plans (and external scratch) are writable; after resume the targets are allowed again
- `t/core/write-guard.t::test_links_decide_by_real_file` -> a link to a target is allowed; one to an Out of Bounds, undeclared or outside file (dangling or through a linked folder too), to a credentials file, or in a loop is denied, though the link is a target; the denial names both paths; a bridged governance skill stays denied
- `t/core/write-guard.t::test_linked_roots_still_match` -> a repository opened through a link and an `aapp.allowPath` folder that is a link decide as their real folders do
