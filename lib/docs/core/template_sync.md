# template_sync

## Tests
Run: `aapp test template_sync`

- `t/core/template_sync.t::test_init_provisions_templates` -> `aapp init` installs the release checklist and the archive ledger from the kit's seeds
- `t/core/template_sync.t::test_init_writes_no_template_copies` -> `aapp init` copies no plan template into the project and writes no `*.new` line into `.plans/.gitignore`
- `t/core/template_sync.t::test_block_update_keeps_custom_sections` -> a rerun updates the release checklist's protocol block in place and keeps the sections outside it
- `t/core/template_sync.t::test_release_checklist_block_refreshed` -> a release checklist with an older kit block between its own steps gets the kit's block; the steps before and after it are unchanged
- `t/core/template_sync.t::test_inline_marker_mention_ignored` -> a marker named inside backticks is not taken for an unclosed block
- `t/core/template_sync.t::test_pickup_sync_keeps_ideas` -> syncing `pickup.md` keeps the user's ideas
- `t/core/template_sync.t::test_agents_sync_keeps_project_rules` -> syncing `.agents/AGENTS.md` keeps the project's own rules
- `t/core/template_sync.t::test_unclosed_marker_fails_safe` -> an unclosed protocol block is reported and the file left intact
- `t/core/template_sync.t::test_project_data_never_overwritten` -> `ISSUES.md`, `.agents/CODEMAP.md` and `.agents/PROJECT.MD` are never overwritten
- `t/core/template_sync.t::test_status_reports_synced` -> `aapp status` reports all templates synced
- `t/core/template_sync.t::test_status_reports_no_template_drift` -> a `.plans/plan-template.md` left in a project is not reported: `aapp status` reports all templates synced
- `t/core/template_sync.t::test_status_reports_drift` -> a drifted protocol block in `.agents/AGENTS.md` is counted by `aapp status`, which names the file and points to `aapp init`
- `t/core/template_sync.t::test_templates_have_no_comments` -> no template under `templates/documents/` or `templates/checklists/` holds an HTML comment but its protocol lines (the marker pair or the version line) and the group template's spec delimiter (`<!-- AAPP-GROUP-SPEC:END -->`)
- `t/core/template_sync.t::test_start_skill_text` -> the start skill names itself, the rules file, `aapp status` and `aapp help`, and no machine path or tool
- `t/core/template_sync.t::test_init_installs_start_skill_and_onboarding` -> `aapp init` installs the start skill for every agent and seeds the onboarding pickup item with its instruction
