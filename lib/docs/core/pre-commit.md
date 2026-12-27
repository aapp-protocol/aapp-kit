# pre-commit

## Tests
Run: `aapp test pre-commit`

- `t/core/pre-commit.t::test_spaced_target_path` -> a target path with spaces commits
- `t/core/pre-commit.t::test_target_line_parsing` -> a path named only in a target's prose stays blocked; `NEW FILE` and `MODIFY` markers, backticked or not, resolve to the path after them
- `t/core/pre-commit.t::test_concurrent_plans_and_shared_docs` -> invariant anchors and shared docs commit without being targets; the bound plan's targets commit despite another plan's Out of Bounds; a file in no plan, or two plans in development with no binding, is refused
- `t/core/pre-commit.t::test_own_out_of_bounds_wins` -> a plan's own Out of Bounds wins over its broad target
- `t/core/pre-commit.t::test_out_of_bounds_only_plan` -> with no targets, Out of Bounds still refuses and other files commit
- `t/core/pre-commit.t::test_decides_from_text` -> the pre-commit decision, given plan text and staged paths, refuses and grants with no repository
- `t/core/pre-commit.t::test_blocked_plan_refused` -> work bound to a blocked plan, or unbound work targeting a halted (`was ⚡ In Development`) plan, is refused (`blocked`)
- `t/core/pre-commit.t::test_implemented_plan_refused` -> work bound to a `🏁 Implemented` plan, or unbound work adopting it, is refused (`implemented`): the plan writes and commits no code
- `t/core/pre-commit.t::test_blocked_plan_does_not_block_active_plan` -> a `🟥 BLOCKED` plan (pre-start or halted) does not block a different active `⚡ In Development` plan from committing its own targets
- `t/core/pre-commit.t::test_pre_start_blocked_restricts_nothing` -> a plan blocked before starting (`was 🟣 Under Review`) restricts no unbound commits
- `t/core/pre-commit.t::test_hook_follows_adopter_statuses` -> adopter statuses from `aapp.planState.*` block or grant as the kit's do
- `t/core/pre-commit.t::test_syntax_check_spaced_path` -> broken Python in a spaced path is refused by the syntax check
- `t/core/pre-commit.t::test_deleting_out_of_bounds_file_refused` -> deleting an Out of Bounds file is refused
- `t/core/pre-commit.t::test_skip_blast_radius_escape` -> `SKIP_BLAST_RADIUS=1` commits code without a changelog line
- `t/core/pre-commit.t::test_plans_changelog_satisfies_rule` -> a staged `.plans/CHANGELOG.md`, or one changed in the `.plans` worktree, satisfies the changelog rule
- `t/core/pre-commit.t::test_hook_runs_without_exec_bit` -> the dispatcher runs `aapp-pre-commit` even without its exec bit and reports the violation
- `t/core/pre-commit.t::test_branch_protection` -> with a development branch present, commits to `main` are refused unless `ALLOW_MAIN_COMMIT=1` or `aapp.protectStable false`; `aapp.devBranch` names the development branch
- `t/core/pre-commit.t::test_roadmap_auto_prune` -> a commit prunes ticked road map lines and keeps unticked lines (even with `✅` or `Resolved` in the title) and prose
- `t/core/pre-commit.t::test_resolved_issue_row_refused` -> a row with `✅` and `resolved` in its Symptom cell passes, while a row with a non-active Status cell left in the active `ISSUES.md` is refused
- `t/core/pre-commit.t::test_glob_targets` -> `*`, `**`, `?`, bracket classes and directory prefixes match as globs, in targets and Out of Bounds
- `t/core/pre-commit.t::test_frozen_design_lock` -> a frozen plan takes ticks, change log lines and answered questions, refuses §2 and §4 edits, unfreezes only with the design unchanged; a draft plan takes any edit (committed in the main checkout)
- `t/core/pre-commit.t::test_design_lock_inside_plans_worktree` -> committed inside a real `.plans` worktree (`current/<plan>.md`), a plan in development takes a tick and refuses §2 and §4 edits
- `t/core/pre-commit.t::test_remove_lines_lock` -> in a group in development a `### Remove` line is added, changed or deleted only with a Decisions line naming its heading; a deleted fenced section too; a base line changes freely (P-175)
- `t/core/pre-commit.t::test_lock_keys_sections_by_file` -> the same heading under both files is compared per file (P-175)
- `t/core/pre-commit.t::test_no_changes_line_follows_entries` -> `No changes.` in place of a deleted last section, and the `### Remove` heading going with its lines, pass with their Decisions lines; other text outside the entries is refused (P-175)
- `t/core/pre-commit.t::test_spec_delimiter_passes_fence_lock` -> `<!-- AAPP-GROUP-SPEC:END -->` after the Architecture & Codemap fences of an in-development group passes the fence lock; other text there is refused (P-153)
- `t/core/pre-commit.t::test_group_and_amendments_lock` -> a group's Architecture & Codemap section (and its §2, by its heading) changes only with a decision naming that heading in its own Amendments Ledger, whose requests may be added and change state; a plan's `### Amendments` takes deviations, requests and an owner's landed records (each Target Files line with its record: an owner record line, or the plan's own request line for that `R<n>`, path and requester ending `closed · landed`, P-246; one not landed or naming another file is no record), and keeps every deviation; no other §4 or §2 change passes
- `t/core/pre-commit.t::test_active_plan_buffer` -> a kit repository without `.plans/current` is quarantined; a frozen plan restricts nothing; the binding, auto-discovery, `active <id>` and `active swap` decide which plan's targets commit
- `t/core/pre-commit.t::test_portability_paths` -> a `file:///` URI or a home path in a staged file is refused; relative links and `file://` named in prose commit
- `t/core/pre-commit.t::test_pause_blocks_code_commits` -> while paused, code, `.agents` and `.plans/done` commits are refused and pickup commits pass; pause is refused during a merge; after resume code commits again (committed in the main checkout)
- `t/core/pre-commit.t::test_pause_inside_plans_worktree` -> committed inside a real `.plans` worktree while paused, `current/` drafts, pickup and issue files pass (and the shared marker `PAUSED.md`, which `pause hold shared` commits) and `done/` is refused (P-21); after resume `done/` commits; a shared `.plans/PAUSED.md` alone pauses it too
- `t/core/pre-commit.t::test_pause_quarantines_every_worktree` -> pause leaves every worktree clean, and resume restores each one's changes
- `t/core/pre-commit.t::test_resume_conflict_loses_nothing` -> a conflicting resume fails and keeps both the pause buffer and the stash
- `t/core/pre-commit.t::test_runtime_reachability` -> with no reachable `aapp` the hook refuses in inspection-only mode, even with `SKIP_BLAST_RADIUS=1`; `aapp` on the path or in `~/.local/bin` commits; `--no-verify` always does
- `t/core/pre-commit.t::test_parser_boundaries` -> quoted and foreign-section paths are refused; Required Test Files commit
- `t/core/pre-commit.t::test_missing_library_refuses_commit` -> without the Perl core modules beside it the hook refuses every commit and names what is missing
- `t/core/pre-commit.t::test_failure_test_declaration` -> a plan without required tests commits freely; §3 and §4 test lists that differ, or a declared test file missing in development, refuse; a refining plan tolerates unwritten tests
- `t/core/pre-commit.t::test_reminder_outside_helper_is_warning_only` -> a raw commit for a plan passes with a reminder to record it; the helper's commit prints none
- `t/core/pre-commit.t::test_changelog_bullet_rules` -> a changelog bullet over 300 characters (or `aapp.changelogMaxLen`) or an unbulleted continuation line is refused
- `t/core/pre-commit.t::test_amendment_commit_names_r_number` -> an amendment commit (`AAPP_AMENDMENT` holding `R<n>`) passes the changelog check before its requester's entry is written; a value that is no `R<n>`, or `AAPP_AMENDMENT_OWNER`, does not; a correction's commit (`C1`) without its `CHANGELOG.md` line does not (P-208); the requester's entry, once written, is read
- `t/core/pre-commit.t::test_plan_declared_changelog_entry` -> in `plan` mode code commits pass once the plan's entry is in the changelog, naming `aapp commit` otherwise; `commit` mode and a commit with no plan need a changelog change
- `t/core/pre-commit.t::test_plans_held_by_another_worktree` -> an unbound checkout cannot commit a plan held elsewhere and commits other files freely
- `t/core/pre-commit.t::test_gitattributes_always_allowed` -> `.gitattributes` commits while a plan is in development
- `t/core/pre-commit.t::test_atomic_commit_mode` -> in `atomic` mode a raw commit is refused once the plan has a commit, the helper's passes, and nothing changes without a plan; `microcommits` allows more
- `t/core/pre-commit.t::test_member_leaves_architecture_to_group` -> a group member's commit touching `ARCHITECTURE.md` is refused naming the group; a plan without a group commits it
