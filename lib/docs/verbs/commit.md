# commit [ changelog "<text>" ] [ note "<text>" ] [ agent <A> vendor <V> model <M> ] "<msg>" | commit request <n> [ note "<text>" ] [ agent <A> vendor <V> model <M> ] "<msg>" | commit amend [ msg "<msg>" ] [ changelog "<text>" ] [ note "<text>" ] [ agent <A> vendor <V> model <M> ] | commit adopt <sha> [ <sha> ]... [ plan <id> ] | commit record ( <sha> [ <sha> ]... | none )

## Ingress
- forms (P-211): a first argument `request`, `amend`, `adopt` or `record` runs that word's module (`AAPP::Runner::Commit::<Word>`); any other first argument is the commit of the staged change; a message equal to one of those words is that word. A bare `aapp commit` answers `aapp commit <word>: request, amend, adopt, record; see 'aapp help commit'`
    - `[ options ] "<msg>"`: commits the staged files in the current worktree, attributes the commit, and records its hash in the active plan; the message is the one text, last
    - `request <n> [ options ] "<msg>"` (P-130): the one commit of approved request R<n> of the active plan's ledger (its group plan's `## 📋 Amendments Ledger`, or its own `### Amendments` when in no group), made by its requester (the active plan); the staged files are R<n>'s file (and `CHANGELOG.md`, the requester's entry); the commit carries `Amendment: R<n>`. `with done` (the default): it stays on the requester's branch and lands with its `done`. `land-now` (set at approval): made in R<n>'s amendment mini plan (`.workspace/amend-P<ledger>-R<n>`, bound there), it lands at once on the parent. In a correction's mini plan (P-208) `<n>` is the correction C<n>. Takes no `changelog`
    - `amend [ msg "<msg>" ] [ options ]`: amends the last commit, its message kept unless `msg` gives one, and replaces its recorded hash in the active plan
    - `adopt <sha> [ <sha> ]... [ plan <id> ]`: checks commits that did not pass the kit's checks against the plan's Target Files, records them (`AAPP::CommitRecord`), and lists them in the active plan; no code commit (repair path). With `plan <id>`: the check and the record only, for the plan named, whatever its status and wherever it is bound, archived too; no active plan is needed and its file stays as it is. It is the command a refused `done` names
    - `record ( <sha> [ <sha> ]... | none )`: replaces the active plan's `* **Commits:**` with the given hashes or `none` (post-rewrite repair path)
- keywords, in any order before the message; the help writes them as `changelog`, `note`, then the attribution:
    - `changelog "<text>"` (issue fixes only, P-66): the fix's changelog entry, written into its mini plan's empty `Changelog: Fixed:` line at its first commit; what the fix changed, in one line
    - `note "<text>"`: note text attached to the commit (routes with identity to `refs/notes/ai`, without identity to `refs/notes/commits`; operates across all modes)
    - `agent <A> vendor <V> model <M>`: the AI identity, all three or none (`AAPP::Attribution::identity_keywords`)
- `json` and `quiet` are read from the end; any other argument refuses the command before any write, naming `aapp help commit`
- reads: active execution buffer `$(git rev-parse --git-path aapp_active_plan)` (or the single `⚡ In Development` plan not held by another worktree's buffer, P-52)
- reads: `.plans/current/<plan>.md` (`* **Commits:**` header line)
- reads config: `aapp.aiAttribution` (attribution mode: `none`, `lax`, `strict`, `notes`)
- reads config: `aapp.aiNotes` (parallel AI git notes: `true`, `false`)

## Preconditions
- Inside a Git worktree of an AAPP-governed repository
- An active plan is bound in the current worktree's buffer (or exactly one `⚡ In Development` or `🏁 Implemented` plan is not held by another worktree; plans held elsewhere are skipped, P-52)
- The active plan is `⚡ In Development` (`AAPP::Implemented::write_refusal`; a `🏁 Implemented` plan commits only its own group docs during `done`)
- For the commit form: at least one file is staged (`git diff --cached --quiet` exits non-zero)
- For `amend`: HEAD exists and has not been pushed to shared remote
- For `adopt`: each specified `<sha>` must exist and be contained in some branch
- In `strict` attribution mode: valid AI identity must resolve (via keywords, env, or worktree config)

## Failure modes
- a message before an option, a bare text for `amend`, one or two of `agent`, `vendor`, `model` (`agent, vendor and model come together`), an unknown word or a missing message -> exit 1 before any write, naming `aapp help commit`
- no active plan in development -> exit 1, `No plan is currently ⚡ In Development` (or names choices with `aapp active <id>`)
- plan bound in another worktree -> exit 1, naming the holding worktree
- the active plan `🏁 Implemented` (the commit form and `request <n>`) -> exit 1, `Plan '<file>' is 🏁 Implemented: it writes and commits no code. Untick a §3 task (aapp plan commit) or flag a review finding to take it back ⚡ In Development.`; nothing committed
- the commit form with nothing staged -> exit 1, `Nothing staged to commit`
- `request <n>` (P-130), each refusing before any commit: R<n> is not in the plan's ledger, not a file request, not approved, already committed or landed (`R<n> already has its commit`), or requested by another plan; a `land-now` request committed outside its mini plan (`R<n> lands now: make it in <worktree>`); in a mini plan, another number than its own; the staged files are not exactly R<n>'s file (each other one named); the owner's or the requester's changelog entry missing from the staged `CHANGELOG.md` in `plan` mode -> the pre-commit hook refuses. A `land-now` landing that fails (the parent gone, a dirty worktree holding it, a rebase that stops) leaves the commit in the mini plan's worktree and names what to fix and the retry, `aapp commit amend`
- the staged files of the commit form or `amend` hold an approved request's file, or `amend` would change a request's commit (`Amendment: R<n>` in HEAD) -> exit 1 before any write, naming `aapp commit request <n>` or the commit form; a second commit of an `atomic` plan needs `microcommits`
- `amend` in an amendment's mini plan with `msg` or `changelog`, or with no commit waiting to land -> exit 1, naming `aapp commit request <n> "<msg>"`
- the plan's commit mode (`aapp.commitMode`) is `atomic` (default) and the active plan already records a commit -> the commit form exits 1, `aapp.commitMode=atomic: <id> already has commit <sha>. Fold changes in with 'aapp commit amend', or set aapp.commitMode=microcommits.`; `amend`, `adopt` and `request <n>` are not affected (P-51)
- code commit hook refusal -> exit non-zero with hook output; active plan header remains untouched
- the plan commit waits for another command committing in `.plans` (the `.plans index lock`, up to `aapp.lockWait`), and retries up to 5 times while git's own `index.lock` exists; at either limit -> exit non-zero naming the `aapp commit adopt <sha>` repair command
- `strict` mode without identity -> exit 1 during pre-flight before code commit
- `adopt` or `record` with unknown or branchless SHA -> exit 1, active plan header untouched; `record none` with a hash -> exit 1
- `adopt` of a commit without a record that changes a file outside the plan's Target Files and granted requests -> exit 1, `Outside the Target Files of <id>; nothing is recorded:` with each commit and file; none of the commits given is recorded or listed. Of a merge only the files it changes itself count. For a group every member's Target Files count
- `adopt … plan <id>` of a plan neither in `current/` nor archived -> exit 3
- `plan` mode, the plan's rendered changelog bullet exceeds `aapp.changelogMaxLen` -> exit 1 before committing
- `plan` mode, `CHANGELOG.md` has no `## [Unreleased]` heading, or has unstaged edits -> exit 1 before committing
- `plan` mode, the plan declares no `**Changelog:**` entry (or there is no `CHANGELOG.md`) -> no failure: a step line says so, `CHANGELOG.md` left to the author (P-48)
- an issue fix (`#<n>`) with no entry yet and no `changelog` -> exit 1 before committing, naming `aapp commit changelog "<what the fix changed>" "<msg>"` (P-66)
- `changelog` on a plan (not a fix), or on a fix that already has a commit -> exit 1 before committing, pointing at `aapp plan commit` (P-66)

## Effects (happy path)
- every form answers through the result renderer (P-156); git's own lines and its hooks' go to standard error under `json`, so stdout holds one document. Its steps print as they happen (a warning among them makes the result a warning); the final message is the result's. Result: for the commit form and `amend`, `plan_id`, `sha`, `branch`; for `request`, also `record` (`R<n>` or `C<n>`) and `landed_on` (`""` when it lands with the requester's `done`); for `adopt` and `record`, `plan_id` and `commits` (the plan's `* **Commits:**` afterwards)
- the plan header records the modes in effect, `* **Commit Mode:** <atomic|microcommits>` and `* **Changelog Mode:** <plan|commit>` (inserted when absent); a value that changed since the plan's previous record adds a dated §6 line `<Field> switched to <value> (config) for <sha>.` The record is data only (P-51)
- `plan` mode (`aapp.changelogMode`, default): `CHANGELOG.md` carries the plan's declared entry `- <text> (\`<plan-id>\`)` exactly once under `## [Unreleased]`, staged with the commit — inserted as the first bullet of its section when absent, that one line replaced when worded differently, untouched when current; `commit` mode leaves `CHANGELOG.md` alone (P-48)
- code commit:
    - staged files are committed in current worktree
    - commit message is decorated with emailless trailers per attribution mode (`lax`, `strict`)
    - note is attached in parallel when `note "<text>"` is provided or when `aapp.aiNotes` is `true`
- plan recording:
    - active plan's `* **Commits:**` header line is updated with the new commit's hash (`` `<sha>` ``; an amend replaces the hash it amended)
    - plan file is committed alone in `.plans/` worktree with subject `plan(record): record <short-sha> for P-NN` (or `plan(record): adopt <n> commit(s) for P-NN`) via `plans_commit`
    - the implemented switch (`AAPP::Implemented`, trigger `commit`) rides in that commit for the commit form, `amend`, `adopt` and `record`: in atomic mode a plan with every §3 task ticked turns 🏁 Implemented once its commit is recorded; the message names it (`P-NN is now 🏁 Implemented.`), `post-implemented` is dispatched after the commit
- for `amend`:
    - old recorded SHA is replaced with new SHA in `* **Commits:**` header line
- for `adopt`:
    - the commits without a record are checked and recorded in `<common git dir>/aapp-commits`, those listed already too
    - existing SHAs not already in header are appended with their containing branch; a warning step says the commits did not pass through the helper
    - with `plan <id>`: the record only; no plan file is written or committed
- for `request <n>` (P-130):
    - the commit is not recorded in the requester's `* **Commits:**`; the requester's `CHANGELOG.md` entry is written as on its own commits; the pre-commit hook reads `AAPP_AMENDMENT` (`R<n>`)
    - `with done`: the commit stays on the requester's branch; R<n> becomes `committed` in one plans commit `plan(record): R<n> committed for <id>`; the requester's `done` closes it and records it in the requester, its owner (lib/docs/verbs/plan.md)
    - `land-now`: the commit is made in the mini plan's worktree and lands through `AAPP::MiniPlan` under the lock `integrate/<parent>` (rebased when the parent moved, one commit, the parent fast-forwarded; the worktree and branch go). In one plans commit `plan(record): R<n> landed on <parent>`: R<n> becomes `closed · landed \`<sha>\``, the requester, its owner, gains `- [x] \`<path>\` -> R<n> (by <requester>)` in `### 📂 Target Files` and `- R<n> <date> · \`<path>\` · <summary> (by <requester>, landed \`<sha>\`)` under `### Amendments` at the end of its §4 (in `current/` or, archived, in `done/`), and the mini plan file goes. The requester's worktree is rebased onto the parent through `AAPP::Rebase`; `post-amend` reports it, event `land` (`plan_id` the requester, `ledger`, `record` `request`, `record_id` `R<n>`, `by`, `reason`, `file`, `branch` the parent, `landed` the code commit, `commit` the plans commit); a step line names the other plans on that parent whose branch lacks the new tip: `aapp plan rebase <id>`
    - the request's file is no longer the requester's to write: a further change is a new request
    - a correction (P-208), in its mini plan `amend-P<n>-C<k>`: the staged change holds the correction's paths and nothing else but `CHANGELOG.md`; the commit writes its own line, `- <reason>, correction C<k> (`P-<n>`)` under `## [Unreleased]` / `### Fixed` (the archived plan's own entry is left alone), with the trailer `Amendment: C<k>` (`AAPP_AMENDMENT` `C<k>`, which the hook's request bypass does not cover). It lands on the development branch, its mini plan's Base, through `AAPP::MiniPlan` and the `pre-done` gate (`type` `correction`, the changed `files`). In one plans commit `plan(record): C<k> landed on <branch>`: the C line becomes `landed `<sha>``, its `## 🔧 Corrections` queue line and the mini plan file go; nothing else is written in the archived plan. `post-amend` reports it, event `land` (`plan_id` and `ledger` the archived plan, `record` `correction`, `record_id` `C<k>`, `by` the requester, `reason`, `file` the paths, `branch`, `landed`, `commit`)
- for `amend` in an amendment's mini plan (a correction, or a `land-now` request) whose one commit did not land (a `pre-done` veto, a branch that moved): the staged fix is folded into that commit, its message kept, and the landing runs again; it takes no `msg`. A refused correction landing leaves the C line `committed` (`plan(record): C<k> committed for <pid>`) and the mini plan open, naming this retry

## Exit
- 0 on success (a warning included: the plan's `* **Commits:**` or modes not written, a requester not rebased, `adopt`)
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
- `t/verb/commit.t::test_amend_replaces_recorded_sha` -> `amend msg "<msg>"` swaps old SHA for new SHA in header
- `t/verb/commit.t::test_strict_attributes_both_commits` -> the attribution before the message: trailers on code and plan commits
- `t/verb/commit.t::test_lax_human_commit_needs_no_identity` -> lax without identity commits without trailers
- `t/verb/commit.t::test_note_token_attached_in_notes_mode` -> the attribution before the message; notes mode attaches git note
- `t/verb/commit.t::test_linked_worktree_records_its_own_plan` -> linked worktrees record into respective plans
- `t/verb/commit.t::test_adopt_records_existing_commit` -> adopt records SHA with branch and warning
- `t/verb/commit.t::test_adopt_refuses_unknown_sha` -> unknown SHA exits 1
- `t/verb/commit.t::test_adopt_skips_recorded_sha` -> already-recorded SHA not duplicated
- `t/verb/commit.t::test_first_code_commit_writes_declared_entry` -> first commit writes the plan's entry under its section, in the same commit
- `t/verb/commit.t::test_later_commit_leaves_changelog_alone` -> a later commit adds no bullet and leaves `CHANGELOG.md` out of the commit
- `t/verb/commit.t::test_reworded_declaration_replaces_the_line` -> a reworded declaration replaces the one plan line (`amend msg "<msg>"`)
- `t/verb/commit.t::test_commit_discovery_skips_plan_held_elsewhere` -> with no buffer, a plan bound in another worktree is not adopted; the other in-development plan records the commit (P-52)
- `t/verb/commit.t::test_atomic_refuses_second_commit` -> a second standard commit for a plan with a recorded commit is refused with the amend hint (P-51)
- `t/verb/commit.t::test_atomic_amend_keeps_one_commit` -> `amend msg "<msg>"` passes and the plan keeps one recorded commit (P-51)
- `t/verb/commit.t::test_commit_stamps_modes` -> the plan header records both modes (P-51)
- `t/verb/commit.t::test_microcommits_allows_and_switch_is_logged` -> `microcommits` allows another commit; the switch is logged in §6 (P-51)
- `t/verb/commit.t::test_mini_plan_commit_refuses_empty_changelog` -> a fix's first commit without `changelog`: exit 1 naming the keyword, nothing committed (P-66)
- `t/verb/commit.t::test_mini_plan_commit_writes_supplied_entry` -> `changelog "<text>"` before the message lands in the mini plan and as the fix's `CHANGELOG.md` bullet (P-66)
- `t/verb/commit.t::test_mini_plan_commit_retry_after_refusal_takes_changelog` -> after a refused first commit, the retry's `changelog "<text>"` replaces the entry: one bullet, one commit
- `t/verb/commit.t::test_mini_plan_commit_refuses_changelog_after_first_commit` -> `changelog` on a fix that has a commit: exit 1 pointing at `aapp plan commit`, nothing committed
- `t/verb/commit.t::test_note_token_attached_in_none_mode` -> `note "<text>"` before the message in `none` mode: no trailer, the text in `refs/notes/commits`
- `t/verb/commit.t::test_note_token_attached_in_strict_mode` -> `note "<text>"` and the attribution before the message in `strict` mode: trailers kept, the text in `refs/notes/ai`
- `t/verb/commit.t::test_commit_turns_atomic_plan_implemented` -> atomic, every §3 task ticked and no commit recorded: the plan is still ⚡ In Development and `aapp commit` succeeds; its `plan(record):` commit carries 🏁 Implemented, the message names it, `plan.implemented` is logged with trigger `commit`
- `t/verb/commit.t::test_adopt_turns_atomic_plan_implemented` -> `adopt` on such a plan turns it 🏁 Implemented in its `plan(record):` commit, the message naming it
- `t/verb/commit.t::test_implemented_plan_commits_no_code` -> a code commit and a `request <n>` commit of a `🏁 Implemented` plan are refused naming the way back; nothing committed (P-242)
- `t/verb/commit.t::test_amend_commit_for_itself` -> under `atomic` the `request 1` commit carries `Amendment: R<n>`, holds the file, is not recorded in the plan, and the plan's own first commit still passes; the request is `committed` (P-130)
- `t/verb/commit.t::test_amend_commit_takes_its_file_once` -> another staged file is refused, naming it; a second commit of the same request is refused, and the write guard no longer lets the file be written (P-130)
- `t/verb/commit.t::test_request_file_commits_alone` -> a plain commit holding an approved request's file is refused naming the file and `aapp commit request`; `amend` of a request's commit is refused naming it
- `t/verb/commit.t::test_amend_land_now_lands_through_its_mini_plan` -> `aapp amend approve <pid> <n> land-now` opens `.workspace/amend-P<group>-R<n>`; a `request <n>` commit from the requester's worktree is refused; the commit in the mini plan lands on the feature branch (followed by a worktree holding it), the request `closed · landed`, its requester gains both record lines, the group plan none, the mini plan's file and worktree go, and the requester is rebased onto the feature branch (P-130)
- `t/verb/commit.t::test_amend_group_done_refuses_open_requests` -> a member's `done` closes its pending request; a line left open by hand refuses the group's `done`, listed (P-130)
- `t/verb/commit.t::test_record_replaces_commits` -> `aapp commit record <sha>...` replaces existing `* **Commits:**` (dropping stale SHAs) without the adopt warning, `aapp commit record none` sets `none`, and unknown/unreachable SHAs or missing args refuse
- `t/verb/commit.t::test_correction_commit_lands_on_dev_branch` -> `request 1` in a correction's mini plan lands on the development branch with `Amendment: C1`; the C line becomes `landed `<sha>``, the queue line and the mini plan go; no other line is added to the archived plan (P-208)
- `t/verb/commit.t::test_correction_commit_writes_its_changelog_line` -> the commit adds `- <reason>, correction C1 (`P-152`)` under `## [Unreleased]` / `### Fixed`; the archived plan's released entry is unchanged (P-208)
- `t/verb/commit.t::test_correction_commit_refuses_other_files` -> a staged file outside the correction's paths and `CHANGELOG.md` is refused, naming it; nothing recorded (P-208)
- `t/verb/commit.t::test_correction_landing_vetoed_by_pre_done` -> a `pre-done` veto (payload `type` `correction`, `files`) lands nothing; the C line becomes `committed`, the mini plan stays, the retry named (#286, P-208)
- `t/verb/commit.t::test_correction_refused_when_file_moved` -> a path changed on the development branch meanwhile is refused; the branch keeps its change (P-208)
- `t/verb/commit.t::test_correction_landing_reports_post_amend` -> `post-amend` event `land`: `record` `correction`, `record_id` `C1`, `branch` the development branch, `landed` the code commit, `commit` the plans commit recording it (P-208)
- `t/verb/commit.t::test_land_now_lone_plan_records_once` -> a plan in no group lands its `land-now` request: the records commit through the design lock, its own request line `closed · landed `<sha>`` is the one `### Amendments` line for it (no owner record line), with its Target Files line `- [x] `<path>` -> R1 (by P-1)` (P-246)
- `t/verb/commit.t::test_land_now_reports_post_amend` -> an R request's `land-now`: `post-amend` event `land`, `record` `request`, `record_id` `R<n>`, `branch` the ledger plan's parent, `landed` (P-208)
- `t/verb/commit.t::test_vetoed_landing_retries_with_commit_amend` -> after a `pre-done` veto, a staged fix and `aapp commit amend` in the mini plan fold into the one commit and land it, for a C and for an R `land-now`: one commit on the branch, the line `landed`, the mini plan gone (P-208)
- `t/verb/commit.t::test_land_now_runs_pre_done_gate` -> `land-now` `request 1` commit fires `pre-done` with `type: "amendment"` and `files`; a veto leaves the commit in the mini-plan worktree
- `t/verb/commit.t::test_commit_message_last` -> options in any order before the message; a message before an option is refused before any write; a bare `aapp commit` answers the advisory (P-211)
- `t/verb/commit.t::test_commit_attribution_keywords_together` -> one or two of `agent`, `vendor`, `model` refuse the commit, `amend` and `request` forms before any write, naming the rule (P-211)
- `t/verb/commit.t::test_commit_json_document` -> `aapp commit "<msg>" json` prints one document with `plan_id`, `sha` and `branch`; git's lines on stderr (P-211)
- `t/verb/commit.t::test_request_number_then_message` -> `request <n>` before the message; a message before the number, the word `amendment` and `changelog` are refused before any write (P-211)
- `t/verb/commit.t::test_amend_keeps_message` -> `amend` without `msg` keeps the amended commit's message (P-211)
- `t/verb/commit.t::test_amend_msg_keyword` -> `amend msg "<msg>"` replaces it; a bare text is refused; `note` and the attribution are taken (P-211)
- `t/verb/commit.t::test_adopt_checks_unrecorded` -> a commit inside the plan is adopted and recorded; one outside refuses, naming commit and file, and of several none is recorded or listed; a listed commit without a record is checked; a merge with a file of its own outside refuses, a clean one from the parent passes
- `t/verb/commit.t::test_adopt_for_any_plan` -> `plan <id>` records for an implemented plan, one bound in another worktree, an archived one and a group, the plan's file unchanged; a file outside refuses; an unknown plan refuses
- `t/verb/commit.t::test_adopt_one_or_more` -> one hash and several are recorded in order, `commits` in the document; none is refused (P-211)
- `t/verb/commit.t::test_hints_name_message_last` -> a land retry without a waiting commit names `aapp commit request <n> "<msg>"`; a fix without an entry names `aapp commit changelog "<what the fix changed>" "<msg>"` (P-211)
