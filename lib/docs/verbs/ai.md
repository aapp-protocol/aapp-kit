# ai ( status | none | lax | strict | credits ) | ai notes [ on | off ]

## Ingress
- `ai status` (no arguments): the attribution mode, enforcement policy, AI notes and credits switches, the subject limit, and pending note buffers
- `ai none`: pure human authoring (`aapp.aiAttribution = none`, `aapp.aiCredits = false`)
- `ai lax`: mixed human/AI mode (`aapp.aiAttribution = lax`)
- `ai strict`: mandatory trailers mode (`aapp.aiAttribution = strict`)
- `ai notes [ on | off ]`: alone, private git notes mode (`aapp.aiAttribution = notes`, `aapp.aiNotes = true`); `on` / `off` toggle parallel AI Git Notes (`aapp.aiNotes = true | false`) beside any mode
- `ai credits`: generates or updates the alphabetical AI Contributors block in README.md
- `aapp ai` alone answers `aapp ai <word>: <its words>; see 'aapp help ai'` and changes nothing; an unknown word is refused, naming the words
- `json` and `quiet` are read from the end; any other argument refuses the command before any write
- configuration keys read:
    - `aapp.aiAttribution`: current attribution policy mode (`none`, `lax`, `strict`, `notes`), `none` when unset (`DEFAULT_AI_ATTRIBUTION`)
    - `aapp.aiNotes`: toggle for parallel AI Git Notes recording (`true`, `false`)
    - `aapp.aiCredits`: toggle for contributors block generation
    - `aapp.subjectMaxLen`: commit subject line conciseness limit
    - `aapp.aiAlias`: alias mapping for contributors reconciliation
- configuration keys written:
    - `aapp.aiAttribution`: set to the selected mode (`none`, `lax`, `strict`, `notes`)
    - `aapp.aiNotes`: set to `true` or `false` via `aapp ai notes [ on | off ]`

## Preconditions
- Inside a Git worktree of a Git repository

## Failure modes
- an unknown word -> exit 1, `Unknown ai word '<word>'. Known: status, none, lax, strict, notes, credits; see 'aapp help ai'`
- an argument the word's spec does not name (any after `status`, `none`, `lax`, `strict`, `credits`; both `on` and `off`) -> exit 1, the argument named, ending `see 'aapp help ai'`
- `credits` with corrupted or inverted markers in README.md -> exit 1, naming the corrupted block; README.md unchanged
- a setting that cannot be written -> exit 1, naming it

## Effects (happy path)
- `status`: the status block as text. Result: `mode`, `ai_notes`, `credits`, `subject_max_len`, `pending` (each `hash`, `age_minutes`)
- `none`, `lax`, `strict`, `notes`: the settings written and a confirmation. Result: `mode`, `ai_notes`, `credits`
- `credits`: parses git log for attribution trailers, matches alias mappings, and updates `README.md`; in `none` or `notes` mode nothing changes. Result: `mode`, `ai_notes`, `credits`, `roster`, `updated`
- `post-ai-mode` hook (observer) after a change; events `ai.mode`, `ai.notes`, `ai.credits`, `ai.status`

## Exit
- 0 on success
- 1 on a refusal, a setting not written, or corrupted markdown in credits

## Tests
Run: `aapp test verb ai`

- `t/verb/ai.t::test_ai_bare_advisory` -> `aapp ai` answers the advisory, exit 0; `aapp ai status` the mode
- `t/verb/ai.t::test_ai_status_default` -> `aapp ai status` prints status block and exits 0
- `t/verb/ai.t::test_ai_mode_transitions` -> `aapp ai none/lax/strict/notes` sets git config and exits 0
- `t/verb/ai.t::test_ai_refuses_invalid_subcommand` -> unknown subcommand exits 1 with diagnostic
- `t/verb/ai.t::test_ai_credits_runs_cleanly` -> `aapp ai credits` updates README.md or reports no-op; `json` keeps `mode`, `ai_notes`, `credits`, `roster`, `updated` in order, `updated` a boolean, also when nothing changes
- `t/verb/ai.t::test_ai_notes_preserves_notes_config` -> `aapp ai notes` preserves pre-existing rewriteRef and mergeStrategy
- `t/verb/ai.t::test_ai_notes_toggle` -> `aapp ai notes on` / `off` set `aapp.aiNotes` to `true` / `false`
- `t/verb/ai.t::test_ai_status_reports_dual_policy` -> `aapp ai status` reports both Commit Trailers and AI Git Notes
