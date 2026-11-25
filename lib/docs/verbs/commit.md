# commit ["<msg>"] [amend] [adopt <sha>...] [record (<sha>... | none)] [amendment <n>] [agent <A> vendor <V> model <M>] [note "<text>"] [changelog "<text>"]

## Ingress
- positional forms:
    - `"<message>"`: commits staged files in current worktree, attributes commit, and records `sha (branch)` in active plan
    - `amend ["<message>"]`: amends last commit (message kept when omitted), updates recorded SHA in active plan
    - `adopt <sha>...`: records existing commit(s) in active plan without code commit (repair path)
    - `record (<sha>... | none)`: replaces the active plan's `* **Commits:**` with the given SHAs or `none` (post-rewrite repair path)
    - `"<message>" amendment <n>` (P-130): the one commit of approved request R<n> of the active plan's ledger (its group plan's `## 📋 Amendments Ledger`, or its own `### Amendments` when in no group), made by its requester (the active plan); the staged files are R<n>'s file (and `CHANGELOG.md` when the requester owns it); the commit carries `Amendment: R<n>`. `with done` (the default): it stays on the requester's branch and lands with its `done`. `land now` (set at approval): made in R<n>'s amendment mini plan (`.workspace/amend-P<ledger>-R<n>`, bound there), it lands at once on the parent
- optional attribution tokens:
    - `agent <Agent>`: AI agent name override
    - `vendor <Vendor>`: AI vendor name override
    - `model <Model>`: AI model ID override
    - `note "<text>"`: note text attached to commit (routes with identity to `refs/notes/ai`, without identity to `refs/notes/commits`; operates across all modes)
- `changelog "<text>"` (bare token, issue fixes only, P-66): the fix's changelog entry, written into its mini plan's empty `Changelog: Fixed:` line at its first commit; what the fix changed, in one line
- reads: active execution buffer `$(git rev-parse --git-path aapp_active_plan)` (or the single `⚡ In Development` plan not held by another worktree's buffer, P-52)
- reads: `.plans/current/<plan>.md` (`* **Commits:**` header line)
- reads config: `aapp.aiAttribution` (attribution mode: `none`, `lax`, `strict`, `notes`)
- reads config: `aapp.aiNotes` (parallel AI git notes: `true`, `false`)

## Preconditions
- Inside a Git worktree of an AAPP-governed repository
- An active plan is bound in the current worktree's buffer (or exactly one `⚡ In Development` plan is not held by another worktree; plans held elsewhere are skipped, P-52)
- The active plan is `⚡ In Development`
- For standard commit: at least one file is staged (`git diff --cached --quiet` exits non-zero)
- For `amend`: HEAD exists and has not been pushed to shared remote
- For `adopt`: each specified `<sha>` must exist and be contained in some branch
- In `strict` attribution mode: valid AI identity must resolve (via tokens, env, or worktree config)

## Failure modes
- no active plan in development -> exit 1, stderr `[Commit Refusal] No plan is currently ⚡ In Development` (or names choices with `aapp active <id>`)
- plan bound in another worktree -> exit 1, stderr naming the holding worktree
- standard commit with nothing staged -> exit 1, stderr `Nothing staged to commit`
- `amendment <n>` (P-130), each refusing before any commit: R<n> is not in the plan's ledger, not a file request, not approved, already committed or landed (`R<n> already has its commit`), or requested by another plan; a `land now` request committed outside its mini plan (`R<n> lands now: make it in <worktree>`); in a mini plan, another number than its own; the staged files are not exactly R<n>'s file (each other one named); `amend` or `adopt` with it; the owner's or the requester's changelog entry missing from the staged `CHANGELOG.md` in `plan` mode -> the pre-commit hook refuses. A `land now` landing that fails (the parent gone, a dirty worktree holding it, a rebase that stops) leaves the commit in the mini plan's worktree and names what to fix
- the plan's commit mode (`aapp.commitMode`) is `atomic` (default) and the active plan already records a commit -> a standard commit exits 1, stderr `aapp.commitMode=atomic: <id> already has commit <sha>. Fold changes in with 'aapp commit amend', or set aapp.commitMode=microcommits.`; `amend`, `adopt` and `amendment <n>` are not affected (P-51)
- code commit hook refusal -> exit non-zero with hook output; active plan header remains untouched
- plan commit index lock timeout -> retry up to 5 times; if exhausted, exit non-zero and print `aapp commit adopt <sha>` repair command
- `strict` mode without identity -> exit 1 during pre-flight before code commit
- `adopt` with unknown or branchless SHA -> exit 1, active plan header untouched
- `plan` mode, the plan's rendered changelog bullet exceeds `aapp.changelogMaxLen` -> exit 1 before committing
- `plan` mode, `CHANGELOG.md` has no `## [Unreleased]` heading, or has unstaged edits -> exit 1 before committing
- `plan` mode, the plan declares no `**Changelog:**` entry (or there is no `CHANGELOG.md`) -> no failure: a notice, `CHANGELOG.md` left to the author (P-48)
- an issue fix (`#<n>`) with no entry yet and no `changelog` -> exit 1 before committing, stderr names `aapp commit "<msg>" changelog "<what the fix changed>"` (P-66)
- `changelog` on a plan (not a fix), or on a fix that already has a commit -> exit 1 before committing, pointing at `aapp plan commit` (P-66)

## Effects (happy path)
- the plan header records the modes in effect, `* **Commit Mode:** <atomic|microcommits>` and `* **Changelog Mode:** <plan|commit>` (inserted when absent); a value that changed since the plan's previous record adds a dated §6 line `<Field> switched to <value> (config) for <sha>.` The record is data only (P-51)
- `plan` mode (`aapp.changelogMode`, default): `CHANGELOG.md` carries the plan's declared entry `- <text> (\`<plan-id>\`)` exactly once under `## [Unreleased]`, staged with the commit — inserted as the first bullet of its section when absent, that one line replaced when worded differently, untouched when current; `commit` mode leaves `CHANGELOG.md` alone (P-48)
- code commit:
    - staged files are committed in current worktree
    - commit message is decorated with emailless trailers per attribution mode (`lax`, `strict`)
    - note is attached in parallel when `note "<text>"` is provided or when `aapp.aiNotes` is `true`
- plan recording:
    - active plan's `* **Commits:**` header line is updated with the new commit's hash (`` `<sha>` ``; an amend replaces the hash it amended)
    - plan file is committed alone in `.plans/` worktree with subject `plan(record): record <short-sha> for P-NN` (or `plan(record): adopt <n> commit(s) for P-NN`) via `plans_commit`
- for `amend`:
    - old recorded SHA is replaced with new SHA in `* **Commits:**` header line
- for `adopt`:
    - existing SHAs not already in header are appended with their containing branch; prints a warning that commits did not pass through helper
- for `amendment <n>` (P-130):
    - the commit is not recorded in the requester's `* **Commits:**`, and the requester's `CHANGELOG.md` entry is written only when the requester owns R<n>
    - `with done`: the commit stays on the requester's branch; R<n> becomes `committed` in one plans commit `plan(record): R<n> committed for <id>`; the requester's `done` closes and records it (lib/docs/verbs/plan.md), whoever owns it
    - `land now`: the commit is made in the mini plan's worktree and lands through `AAPP::MiniPlan` under the lock `integrate/<parent>` (rebased when the parent moved, one commit, the parent fast-forwarded; the worktree and branch go). In one plans commit `plan(record): R<n> landed on <parent>`: R<n> becomes `closed · landed \`<sha>\``, the owner gains `- [x] \`<path>\` -> R<n> (by <requester>)` in `### 📂 Target Files` and `- R<n> <date> · \`<path>\` · <summary> (by <requester>, landed \`<sha>\`)` under `### Amendments` at the end of its §4 (in `current/` or, archived, in `done/`), and the mini plan file goes. The requester's worktree is rebased onto the parent through `AAPP::Rebase`; `post-land` fires (`group_id`: the ledger's plan, `amendment_id`, `feature_branch`: the parent, `commit_sha`); stdout names the other plans on that parent whose branch lacks the new tip: `aapp plan rebase <id>`
    - the request's file is no longer the requester's to write: a further change is a new request

## Exit
- 0 on success
- non-zero on any pre-flight failure, hook refusal, or git error

## Tests
Run: `aapp test verb commit`

- `t/verb/commit.t::test_records_sha` -> code commit's SHA appears in plan header, no branch with it, plan committed
- `t/verb/commit.t::test_plan_commit_is_pathspec_limited` -> another plan staged in `.plans` is not swept into commit
- `t/verb/commit.t::test_refuses_without_active_plan` -> no `⚡` plan: exit 1, no commit
- `t/verb/commit.t::test_preflight_fails_before_code_commit` -> missing identity in `strict`: exit 1, nothing committed
- `t/verb/commit.t::test_commit_refuses_dirty_plan_first` -> a plan with uncommitted edits refuses before the code commit, naming `aapp plan commit`: no code commit, the plan as it was
- `t/verb/commit.t::test_detached_head_recorded` -> commit on detached HEAD recorded by its SHA
- `t/verb/commit.t::test_refuses_nothing_staged` -> empty index: exit 1, no commit, header unchanged
- `t/verb/commit.t::test_rejected_commit_records_nothing` -> refusing hook: exit non-zero, header unchanged
- `t/verb/commit.t::test_amend_replaces_recorded_sha` -> amend swaps old SHA for new SHA in header
- `t/verb/commit.t::test_strict_attributes_both_commits` -> trailers on code and plan commits
- `t/verb/commit.t::test_lax_human_commit_needs_no_identity` -> lax without identity commits without trailers
- `t/verb/commit.t::test_note_token_attached_in_notes_mode` -> notes mode attaches git note
- `t/verb/commit.t::test_linked_worktree_records_its_own_plan` -> linked worktrees record into respective plans
- `t/verb/commit.t::test_adopt_records_existing_commit` -> adopt records SHA with branch and warning
- `t/verb/commit.t::test_adopt_refuses_unknown_sha` -> unknown SHA exits 1
- `t/verb/commit.t::test_adopt_skips_recorded_sha` -> already-recorded SHA not duplicated
- `t/verb/commit.t::test_first_code_commit_writes_declared_entry` -> first commit writes the plan's entry under its section, in the same commit
- `t/verb/commit.t::test_later_commit_leaves_changelog_alone` -> a later commit adds no bullet and leaves `CHANGELOG.md` out of the commit
- `t/verb/commit.t::test_reworded_declaration_replaces_the_line` -> a reworded declaration replaces the one plan line
- `t/verb/commit.t::test_commit_discovery_skips_plan_held_elsewhere` -> with no buffer, a plan bound in another worktree is not adopted; the other in-development plan records the commit (P-52)
- `t/verb/commit.t::test_atomic_refuses_second_commit` -> a second standard commit for a plan with a recorded commit is refused with the amend hint (P-51)
- `t/verb/commit.t::test_atomic_amend_keeps_one_commit` -> `amend` passes and the plan keeps one recorded commit (P-51)
- `t/verb/commit.t::test_commit_stamps_modes` -> the plan header records both modes (P-51)
- `t/verb/commit.t::test_microcommits_allows_and_switch_is_logged` -> `microcommits` allows another commit; the switch is logged in §6 (P-51)
- `t/verb/commit.t::test_mini_plan_commit_refuses_empty_changelog` -> a fix's first commit without `changelog`: exit 1 naming the token, nothing committed (P-66)
- `t/verb/commit.t::test_mini_plan_commit_writes_supplied_entry` -> `changelog "<text>"` lands in the mini plan and as the fix's `CHANGELOG.md` bullet (P-66)
- `t/verb/commit.t::test_mini_plan_commit_retry_after_refusal_takes_changelog` -> after a refused first commit, the retry's `changelog "<text>"` replaces the entry: one bullet, one commit
- `t/verb/commit.t::test_mini_plan_commit_refuses_changelog_after_first_commit` -> `changelog` on a fix that has a commit: exit 1 pointing at `aapp plan commit`, nothing committed
- `t/verb/commit.t::test_note_token_attached_in_none_mode` -> `note "<text>"` in `none` mode: no trailer, the text in `refs/notes/commits`
- `t/verb/commit.t::test_note_token_attached_in_strict_mode` -> `note "<text>"` in `strict` mode: trailers kept, the text in `refs/notes/ai`
- `t/verb/commit.t::test_amend_commit_for_itself` -> under `atomic` the amendment commit carries `Amendment: R<n>`, holds the file, is not recorded in the plan, and the plan's own first commit still passes; the request is `committed` (P-130)
- `t/verb/commit.t::test_amend_commit_takes_its_file_once` -> another staged file is refused, naming it; a second commit of the same request is refused, and the write guard no longer lets the file be written (P-130)
- `t/verb/commit.t::test_amend_commit_for_another_plan_waits_for_done` -> for the group plan, `with done`: the commit stays on the requester's branch, the feature branch unchanged, the request `committed`, no record in the group plan yet (P-130)
- `t/verb/commit.t::test_amend_land_now_lands_through_its_mini_plan` -> `approve <n> land now` opens `.workspace/amend-P<group>-R<n>`; a commit from the requester's worktree is refused; the commit in the mini plan lands on the feature branch (followed by a worktree holding it), the request `closed · landed`, the group plan gains both record lines, the mini plan's file and worktree go, and the requester is rebased onto the feature branch (P-130)
- `t/verb/commit.t::test_amend_commit_for_an_archived_plan` -> for an archived member: the requester's `done` lands it, closes R3 and R5 with their hashes, and records each in its owner (the group plan, the archived plan in `done/` still `✅ Done`, the requester's own archive) (P-130)
- `t/verb/commit.t::test_amend_group_done_refuses_open_requests` -> a member's `done` closes its pending request; a line left open by hand refuses the group's `done`, listed (P-130)
- `t/verb/commit.t::test_record_replaces_commits` -> `aapp commit record <sha>...` replaces existing `* **Commits:**` (dropping stale SHAs) without printing `[Adopt Warning]`, `aapp commit record none` sets `none`, and unknown/unreachable SHAs or missing args refuse
- `t/verb/commit.t::test_land_now_runs_pre_done_gate` -> `land now` amendment commit fires `pre-done` with `type: "amendment"` and `files`; a veto leaves the commit in the mini-plan worktree
