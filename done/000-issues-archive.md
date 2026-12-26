# 🏛️ Master Issue Archive Ledger

Append-only historical ledger of verified and resolved issues.

| # | Sev | Type | Date Opened | Date Resolved | Target Commit / Release | Plan / Resolution Summary | Branch |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| #182 | `Low` | `CORE` | 2026-10-20 | 2026-10-20 | `3090f15` | Fixed: AAPP::Logger's print sub is print_msg, no longer the Perl built-in name say (#182) | `feature/perl-port-of-the-kit` |
| #186 | `Medium` | `HOOK` | 2026-10-21 | 2026-10-21 | `30ce996` | Fixed: the design lock no longer reads a numbered heading inside a fenced block as the plan's own section (#186) |  |
| #190 | `High` | `CLI` | 2026-10-22 | 2026-10-22 | `b6a0c50` | refine approve no longer refuses a file the amendments member's own Target Files list |  |
| #195 | `Low` | `DOCS` | 2026-10-25 | 2026-10-25 | `c13ee7a` | the plan and amendments templates name aapp issue log, not aapp refine issues, for logging non-blocking findings |  |
| #201 | `Medium` | `HOOK` | 2026-10-28 | 2026-10-28 | `aborted` | Aborted: not a defect: P-136 plan text error |  |
| #203 | `Medium` | `CORE` | 2026-10-29 | 2026-10-29 | `aborted` | Aborted: belongs to P-119 |  |
| #211 | `High` | `CORE` | 2026-10-31 | 2026-11-01 | `9baf4ab` | Perl id allocation no longer gives two processes the same id; unblocks P-117 |  |
| #212 | `High` | `CORE` | 2026-11-01 | 2026-11-01 | `772eb40` | aapp test is listed under setup, not as a daily verb; the rules-file check finds skills in the CLI Reference table; unblocks P-117 |  |
| #217 | `Medium` | `BUG` | 2026-11-05 | 2026-11-05 | `e22627b` | the hook dispatcher decodes a handler's output before printing it on a UTF-8 stream |  |
| #221 | `Medium` | `BUG` | 2026-11-06 | 2026-11-06 | `c8ba698` | plan start ignores an amendments member's Target Files line whose request is closed |  |
| #223 | `Low` | `CORE` | 2026-11-11 | 2026-11-11 | `abf3003` | the aapp.amendmentApprovalRequired default is declared in AAPP::Constants |  |
| #222 | `Low` | `CORE` | 2026-11-06 | 2026-11-11 | `964e0fb` | [P-154](P154-fix-mini-plan-via-open-plan.md) - Fix Mini Plan Via Open Plan |  |
| #226 | `Low` | `CORE` | 2026-11-12 | 2026-11-12 | `c8963ae` | [P-121](P121-perl-setup-and-release.md) - Perl Setup And Release |  |
| #227 | `Low` | `TEST` | 2026-11-12 | 2026-11-12 | `e73cb7d` | t/core/miniplan.t ends with the run_file line, so it runs alone |  |
| #228 | `Medium` | `PLAN` | 2026-11-12 | 2026-11-12 | `aborted` | Aborted: duplicate of #220 |  |
| #209 | `Low` | `HOOK` | 2026-10-31 | 2026-11-12 | `6b42dc3` | [P-155](P155-one-git-call-per-question.md) - One Git Call Per Question |  |
| #229 | `Low` | `PERF` | 2026-11-12 | 2026-11-13 | `9b45018` | [P-157](P157-remaining-git-calls-via-accessors.md) - Remaining Git Calls Via Accessors |  |
| #86 | `Low` | `CORE` | 2026-09-27 | 2026-11-17 | `f8f5b49b` | [P-163](P163-plan-document-module.md) - Plan Document Module |  |
| #218 | `Medium` | `BUG` | 2026-11-05 | 2026-11-18 | `0458af9a` | [P-149](P149-ledger-status-by-name.md) - Ledger Status By Name |  |
| #224 | `Medium` | `CORE` | 2026-11-11 | 2026-11-19 | `aborted` | Aborted: Obsolete: bash kit removed |  |
| #219 | `Medium` | `GAP` | 2026-11-05 | 2026-11-19 | `aborted` | Aborted: Obsolete: bash kit removed |  |
| #215 | `Medium` | `BUG` | 2026-11-04 | 2026-11-19 | `aborted` | Aborted: Obsolete: bash kit removed |  |
| #213 | `Medium` | `CORE` | 2026-11-03 | 2026-11-19 | `aborted` | Aborted: Obsolete: bash kit removed |  |
| #202 | `Medium` | `CLI` | 2026-10-28 | 2026-11-19 | `aborted` | Aborted: Obsolete: bash kit removed |  |
| #191 | `Low` | `CORE` | 2026-10-23 | 2026-11-19 | `aborted` | Aborted: Obsolete: bash kit removed |  |
| #188 | `Medium` | `HOOK` | 2026-10-21 | 2026-11-19 | `aborted` | Aborted: Obsolete: bash kit removed | `develop` |
| #187 | `Low` | `CLI` | 2026-10-21 | 2026-11-19 | `aborted` | Aborted: Obsolete: bash kit removed |  |
| #185 | `Medium` | `CLI` | 2026-10-21 | 2026-11-19 | `aborted` | Aborted: Obsolete: bash kit removed |  |
| #184 | `Low` | `CLI` | 2026-10-20 | 2026-11-19 | `aborted` | Aborted: Obsolete: bash kit removed |  |
| #183 | `Low` | `CORE` | 2026-10-20 | 2026-11-19 | `aborted` | Aborted: Obsolete: bash kit removed |  |
| #180 | `Low` | `TEST` | 2026-10-19 | 2026-11-19 | `aborted` | Aborted: Obsolete: bash kit removed |  |
| #179 | `High` | `TEST` | 2026-10-19 | 2026-11-19 | `aborted` | Aborted: Obsolete: bash kit removed |  |
| #178 | `Medium` | `TEST` | 2026-10-19 | 2026-11-19 | `aborted` | Aborted: Obsolete: bash kit removed |  |
| #177 | `Medium` | `TEST` | 2026-10-19 | 2026-11-19 | `aborted` | Aborted: Obsolete: bash kit removed |  |
| #175 | `Low` | `CORE` | 2026-10-19 | 2026-11-19 | `aborted` | Aborted: Obsolete: bash kit removed |  |
| #59 | `Medium` | `CLI` | 2026-09-10 | 2026-11-19 | `aborted` | Aborted: Obsolete: bash kit removed |  |
| #60 | `Medium` | `HOOK` | 2026-09-10 | 2026-11-19 | `aborted` | Aborted: Obsolete: bash kit removed |  |
| #238 | `Medium` | `CLI` | 2026-11-17 | 2026-11-19 | `123974c0` | plan amend request/approve/refuse/deviation now refuse pre-existing uncommitted edits in the plan or group file before modifying or committing |  |
| #237 | `Low` | `UX` | 2026-11-16 | 2026-11-19 | `abc66b78` | design-lock and amend decision refusals now name the changed sections or fenced Architecture & Codemap headings instead of hardcoded Section 2 and Section 4 text |  |
| #236 | `Medium` | `CORE` | 2026-11-16 | 2026-11-19 | `9cb8c573` | allow aapp commit ... amendment <n> through pre-commit before either plan has written its CHANGELOG.md entry |  |
| #250 | `Medium` | `CORE` | 2026-11-19 | 2026-11-19 | `d5b14356` | [P-176](P176-group-done-preflight-and-doc-writes.md) - Group Done Preflight And Doc Writes |  |
| #249 | `Low` | `CORE` | 2026-11-19 | 2026-11-19 | `d5b14356` | [P-176](P176-group-done-preflight-and-doc-writes.md) - Group Done Preflight And Doc Writes |  |
| #246 | `Medium` | `CORE` | 2026-11-19 | 2026-11-19 | `d5b14356` | [P-176](P176-group-done-preflight-and-doc-writes.md) - Group Done Preflight And Doc Writes |  |
| #247 | `Low` | `CORE` | 2026-11-19 | 2026-11-19 | `d5b14356` | [P-176](P176-group-done-preflight-and-doc-writes.md) - Group Done Preflight And Doc Writes |  |
| #235 | `Medium` | `HOOK` | 2026-11-15 | 2026-11-19 | `9a29301f` | PreCommit no longer requires CHANGELOG.md when committing scripts or hooks inside the .agents worktree or .agents/ paths |  |
| #243 | `High` | `CORE` | 2026-11-19 | 2026-11-20 | `43660c2d` | [P-177](P177-amendment-request-lifecycle.md) - Amendment Request Lifecycle |  |
| #244 | `Medium` | `CORE` | 2026-11-19 | 2026-11-20 | `43660c2d` | [P-177](P177-amendment-request-lifecycle.md) - Amendment Request Lifecycle |  |
| #232 | `Low` | `DOCS` | 2026-11-15 | 2026-11-20 | `43660c2` | Replaced 6 rewritten commit SHAs in v0.9.0 release ledgers with their landed commits |  |
| #254 | `Low` | `CORE` | 2026-11-20 | 2026-11-20 | `4537ac17` | write_active_buffer and plan active clear reuse release_buffer for the '.prev' save |  |
| #231 | `Low` | `BUG` | 2026-11-14 | 2026-11-20 | `a54f9f42` | Plan start now reuses Issue::issue_dev_branch and accepts remote-tracking main/master refs |  |
| #255 | `Medium` | `CORE` | 2026-11-20 | 2026-11-21 | `42d3d3ed` | group done commits its docs through AAPP::Runner::Commit in-process, paths resolved in the group worktree |  |
| #259 | `Medium` | `TEST` | 2026-11-21 | 2026-11-21 | `93352512` | [P-181](P181-kit-real-path-gates-test-own-code.md) - Kit Real Path And Gates Test Their Own Code |  |
| #256 | `Medium` | `CORE` | 2026-11-20 | 2026-11-21 | `f1b88dba` | issue hotfix … plan drafts its plan through AAPP::Runner::Plan::Draft in-process |  |
| #257 | `Medium` | `CORE` | 2026-11-20 | 2026-11-21 | `45ffc62b` | issue abort aborts the issue's promoted plan through AAPP::Runner::Plan::Abort in-process |  |
| #258 | `Medium` | `CORE` | 2026-11-20 | 2026-11-21 | `aborted` | Aborted: plugin do keeps the subprocess: commands a plugin asks for run isolated (own caches, locks, muted env, contained failure) |  |
| #264 | `Low` | `HOOK` | 2026-11-21 | 2026-11-21 | `bc5c137e` | plugin do splits a do line through do_words, which keeps an empty quoted word |  |
| #265 | `Low` | `TEST` | 2026-11-21 | 2026-11-21 | `2c836db0` | a test checks that each command in lib/plugin_do.tsv names an AAPP::Runner module |  |
| #267 | `Low` | `HOOK` | 2026-11-21 | 2026-11-21 | `2c836db` | stale bash files removed from .githooks after the Perl port (githooks 2f74ae7a) |  |
| #268 | `Medium` | `CLI` | 2026-11-21 | 2026-11-21 | `9fbf6b72` | [P-184](P184-close-fixes-in-kit-worktrees.md) - Close Fixes In Kit Worktrees |  |
| #245 | `Medium` | `CORE` | 2026-11-19 | 2026-11-21 | `5031500b` | [P-179](P179-done-landing-words.md) - Done Landing Words |  |
| #252 | `Medium` | `CORE` | 2026-11-19 | 2026-11-21 | `44e8d9eb` | plan rebase updates the plan's Base SHA and commits it to .plans (#252) |  |
| #261 | `Low` | `CLI` | 2026-11-21 | 2026-11-21 | `ce43c5ec` | plan rename updates the plan's H1 title to match the new slug (#261) |  |
| #240 | `High` | `BUG` | 2026-11-17 | 2026-11-21 |  | unreleased rows moved to Current Unreleased Cycle (plans b6a8c72e); Plan.pm split to #269 |  |
| #269 | `High` | `CORE` | 2026-11-21 | 2026-11-21 | `567eca82` | archive_ledger_add appends rows to the end of the archive ledger instead of inserting under Shipped Releases (#269) |  |
| #216 | `Medium` | `GAP` | 2026-11-04 | 2026-11-22 | `e31d0aac` | [P-188](P188-target-under-out-of-bounds.md) - Target Under Out Of Bounds |  |
| #271 | `Medium` | `BUG` | 2026-11-22 | 2026-11-22 | `f7c3ac37` | [P-194](P194-restore-clears-start-fields.md) - Restore Clears Start Fields |  |
| #277 | `High` | `BUG` | 2026-11-22 | 2026-11-23 | `5a7a0f3c` | [P-207](P207-plans-commit-gate.md) - Plans Commit Gate |  |
| #278 | `Medium` | `BUG` | 2026-11-22 | 2026-11-23 | `5a7a0f3c` | [P-207](P207-plans-commit-gate.md) - Plans Commit Gate |  |
| #285 | `Medium` | `BUG` | 2026-11-23 | 2026-11-23 | `67f38799` | [P-209](P209-scratch-in-pickup.md) - Scratch In Pickup |  |
| #284 | `Medium` | `BUG` | 2026-11-23 | 2026-11-23 | `9f8bdf0a` | allow refining unstarted members of an in-development group from any checkout and align AGENTS.md locked/permitted regions |  |
| #289 | `Medium` | `DOCS` | 2026-11-24 | 2026-11-24 | `37c5a700` | clarify RFC counter-argument and plan-edit gate in rfc-template and aapp-review skill |  |
| #288 | `High` | `HOOK` | 2026-11-23 | 2026-11-24 | `4810add9` | [P-216](P216-blocked-plan-guard-scope.md) - Blocked Plan Guard Scope |  |
| #281 | `High` | `BUG` | 2026-11-23 | 2026-11-24 | `55e86037` | allow heading requests from a group checkout and point GroupDocs drift refusals to decision |  |
| #282 | `High` | `BUG` | 2026-11-23 | 2026-11-24 | `9a26a275` | [P-221](P221-group-done-checks-before-merge.md) - Group Done Checks Before Merge |  |
| #283 | `Medium` | `GAP` | 2026-11-23 | 2026-11-25 | `69395957` | [P-222](P222-commit-record-after-rewrite.md) - Commit Record After Rewrite |  |
| #286 | `High` | `GAP` | 2026-11-23 | 2026-11-25 | `066fdcf0` | [P-226](P226-pre-done-miniplan-and-payload.md) - Pre Done Miniplan And Payload |  |
| #295 | `High` | `HOOK` | 2026-11-26 | 2026-11-26 | `8bf8da65` | Direct fix (no plan) |  |
| #294 | `High` | `CORE` | 2026-11-26 | 2026-11-26 | `7a63903d` | a group fix's mini plan keeps its Group field in its header (#294); unblocks P-206 |  |
| #293 | `Medium` | `CLI` | 2026-11-26 | 2026-11-26 |  | Duplicate of #276 |  |
| #296 | `Medium` | `BUG` | 2026-11-27 | 2026-11-27 |  | Duplicate of #276 |  |
| #276 | `Low` | `BUG` | 2026-11-22 | 2026-11-27 | `70d7a085` | a committed file request no longer holds its file: the next change to it is a new request |  |
| #302 | `Medium` | `CORE` | 2026-12-13 | 2026-12-13 | `06743aa9` | aapp amend request: a committed request no longer holds its file against its own requester's next request | `feature/cli-grammar-standardization` |
| #306 | `High` | `CORE` | 2026-12-14 | 2026-12-14 | `c8d3ebea` | group done reads a stale .prev beside the active-plan buffer with buffer_value; unblocks P-204 |  |
| #307 | `Medium` | `CORE` | 2026-12-14 | 2026-12-14 | `99efe520` | [P-231](P231-group-parent-merge.md) - Group Parent Merge |  |
| #304 | `Low` | `CORE` | 2026-12-13 | 2026-12-16 | `c717daa3` | The hooks' hints name 'aapp plan active clear' and 'aapp plan active <id>'. |  |
| #308 | `Medium` | `CORE` | 2026-12-15 | 2026-12-16 | `b527f92b` | [P-232](P232-amend-step-tag-and-file-hints.md) - Amend Step Tag And File Hints |  |
| #305 | `Medium` | `CORE` | 2026-12-14 | 2026-12-18 | `4cbc787e` | [P-233](P233-signals-module-and-ask.md) - Signals Module And Ask |  |
| #311 | `Low` | `CORE` | 2026-12-18 | 2026-12-18 | `ea887104` | note stage keeps its observed result in a variable of its own, so loading Note::Stage no longer warns |  |
| #309 | `Low` | `CORE` | 2026-12-15 | 2026-12-18 | `266091ae` | [P-234](P234-plain-message-lines.md) - Plain Message Lines |  |
| #292 | `High` | `CORE` | 2026-11-25 | 2026-12-18 | `080c1150` | [P-228](P228-fence-items-in-the-document.md) - Fence Items In The Document |  |
| #248 | `Medium` | `CORE` | 2026-11-19 | 2026-12-20 | `717c4f8b` | [P-175](P175-group-docs-removals-and-overlap.md) - Group Docs Removals And Overlap |  |
| #196 | `Medium` | `CORE` | 2026-10-27 | 2026-12-20 |  | Duplicate of #310 |  |
| #313 | `Medium` | `CORE` | 2026-12-20 | 2026-12-20 | `7b798d74` | the write guard reads its payload as bytes and decodes UTF-8 itself, so a payload holding a bare Latin-1 byte is decided instead of crashing |  |
| #316 | `Medium` | `CORE` | 2026-12-25 | 2026-12-25 | `c52b1009` | P-13 row joined onto one line |  |
| #241 | `Medium` | `CLI` | 2026-11-18 | 2026-12-25 | `80027d2c` | [P-172](P172-release-ledger-order-and-dates.md) - Release Ledger Order And Dates |  |
| #317 | `Low` | `CORE` | 2026-12-25 | 2026-12-25 | `e988c747` | issues seed and Two-Lane page: issue log usage names branch, unknown types are refused |  |
| #303 | `Medium` | `CORE` | 2026-12-13 | 2026-12-25 | `328e7f89` | a failed plans commit leaves nothing staged in .plans |  |
| #326 | `High` | `CORE` | 2026-12-25 | 2026-12-25 | `9d11476c` | [P-239](P239-a-documents-sub-blocks-break-after-edits.md) - A Documents Sub Blocks Break After Edits |  |
| #239 | `Medium` | `BUG` | 2026-11-17 | 2026-12-25 | `5513cda5` | Direct fix (no plan) |  |
| #322 | `Low` | `CORE` | 2026-12-25 | 2026-12-26 | `7563195a` | [P-165](P165-plan-status-shows-the-whole-plan.md) - Plan Status Shows The Whole Plan |  |
| #318 | `Medium` | `CORE` | 2026-12-25 | 2026-12-26 | `bebcc902` | [P-236](P236-json-output-conformance.md) - Json Output Conformance |  |
| #319 | `Low` | `CORE` | 2026-12-25 | 2026-12-26 | `bebcc902` | [P-236](P236-json-output-conformance.md) - Json Output Conformance |  |
| #320 | `Low` | `CORE` | 2026-12-25 | 2026-12-26 | `bebcc902` | [P-236](P236-json-output-conformance.md) - Json Output Conformance |  |
| #321 | `Low` | `CORE` | 2026-12-25 | 2026-12-26 | `bebcc902` | [P-236](P236-json-output-conformance.md) - Json Output Conformance |  |
| #323 | `Low` | `CORE` | 2026-12-25 | 2026-12-26 | `bebcc902` | [P-236](P236-json-output-conformance.md) - Json Output Conformance |  |
| #324 | `Low` | `CORE` | 2026-12-25 | 2026-12-26 | `bebcc902` | [P-236](P236-json-output-conformance.md) - Json Output Conformance |  |
| #331 | `Low` | `CORE` | 2026-12-26 | 2026-12-26 | `9ae04453` | hooks list json gives timeout as a number |  |
| #328 | `Low` | `CORE` | 2026-12-26 | 2026-12-26 | `93628c26` | ai credits json keeps its key order; updated is a boolean |  |
| #329 | `Low` | `CORE` | 2026-12-26 | 2026-12-26 | `aad666a3` | [P-241](P241-json-missing-keys-and-codes.md) - Json Missing Keys And Codes |  |
| #330 | `Low` | `CORE` | 2026-12-26 | 2026-12-26 | `aad666a3` | [P-241](P241-json-missing-keys-and-codes.md) - Json Missing Keys And Codes |  |
