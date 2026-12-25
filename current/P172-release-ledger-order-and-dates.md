# 🗺️ Plan P-172: Release Ledger Order And Dates
* **Created:** 2026-11-18
* **Last Refined:** 2026-12-25
* **Target Issue:** #241
* **Plan ID:** P-172
* **Changelog:** Fixed: release builds from the archive ledger: plans in completion order with their completion date and recorded commit; a plan a done hook moved out is released with its link as written
* **Commit Mode:** microcommits
* **Changelog Mode:** plan
* **Status:** ⚡ In Development
* **Base:** `16f141e6` (feature/ledger-documents)
* **Worktree:** .workspace/P172 (plan/P172-release-ledger-order-and-dates)
* **Group:** P-166
* **Commits:** `bcf2dcd0`, `6e443b47`, `b50afde0`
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
A member of group `P-166` (Ledger Documents) resolving `#241`, and the group's last member, carrying its clean-up (§2.4).

`lib/AAPP/Runner/Release.pm` currently:
1. Collects `done/*.md` via `sort glob(...)` (lexicographical filename order, so `P100` sorts before `P10`), producing out-of-order `000-archive-ledger.md` and `manifest.md` entries.
2. Writes `* **Created:**` into the `Date Completed` column of `release/<tag>/000-archive-ledger.md` instead of the plan's completion date.
3. Falls back silently when a bundled plan cannot be read (`AAPP::Doc::Head->from_text( AAPP::Runner::Init::read_file(...) // '', '' )`, then `Created` and an empty title), violating `.agents/PROJECT.MD` §4 fail-closed error handling.
4. Checks reachability with a plan's **first** recorded commit, while `done` records its **last** (or, after a squash, the squash commit) in the archive ledger's Verification Commit.
5. Needs every plan file in `done/`: a plan a `done` hook moved out of the repository stops the release.

The release is built from the archive ledger alone, read through `AAPP::Ledger::Archive` (`P-168`) as every caller does after `P-171`. Its rows come oldest first and hold everything a release needs: completion date, id, file, link, target issue, commit and summary. No plan file is read; one still in `done/` is moved into the bundle. Errors fail closed (`die "System: ..."` / `die "AAPP: ..."`).

---

## 2. Technical Blueprint

### 2.1 The release's plans from the archive rows (`phase_a`)
`phase_a` reads the plan rows of Current Unreleased Cycle once, `AAPP::Ledger::Archive::plans( AAPP::Paths::archive_ledger( $r->{plans} ) )` (oldest first; a missing file, table, column or malformed row dies through the module), and builds `plans_out` in that order, one entry per row:
- `id`, `name` (the row's file), `done_date`, `sha` (the row's commit), `issue`, `summary`, `link`;
- `file`: `done/<name>` when that file exists, else undef (moved out by a hook; §2.2).

Reachability checks each entry's `sha`, the commit `done` recorded, as today's loop does (a `none` commit skips it). The one refusal on the folder: a `done/*.md` plan (not `000-*`) that no row names, `AAPP: done/ plans missing from done/000-archive-ledger.md: <files>`. No hand-written ledger reader is added: the source scan (`t/core/ledger_calls.t`, its allow-list empty since `P-171`) refuses one.

```perl
    if ( !$opt->{'no-archive'} && -d "$r->{plans}/done" ) {
        my %listed;
        foreach my $row ( AAPP::Ledger::Archive::plans( AAPP::Paths::archive_ledger( $r->{plans} ) ) ) {
            my $file = "$r->{plans}/done/$row->{file}";
            $listed{ $row->{file} } = 1;
            push @{ $r->{plans_out} }, {
                id => $row->{plan_id}, name => $row->{file}, file => ( -f $file ? $file : undef ),
                done_date => $row->{date}, sha => $row->{commit}, issue => $row->{target_issue},
                summary => $row->{summary}, link => $row->{link},
                slug => $row->{file} =~ s/\.md$//r =~ s/^[pP]-?[0-9]+-//r,
            };
        }
        my @extra = grep { !/^000-/ && !$listed{$_} } map { File::Basename::basename($_) } glob("$r->{plans}/done/*.md");
        die 'AAPP: done/ plans missing from done/000-archive-ledger.md: ' . join( ', ', sort @extra ) . "\n" if @extra;
        # The reachability loop of today runs over @{ $r->{plans_out} }, unchanged.
    }
```

### 2.2 The bundle (`bundle`)
- **Plan files:** an entry with a `file` is moved into `release/<tag>/plans/` (`AAPP::Plan::plan_move`) as today; one without is skipped with a notice naming the plan (`P-12: not in done/, its link kept as written`). The issue archive's `done/<name>` links are rewritten for the moved plans only.
- **The release ledger rows** are written by `AAPP::Ledger::Archive::plan_add` from the entry alone: `date => done_date`, the row's `issue`, `sha` and `summary`. No plan is read, so the silent `from_text(... // '')` fallback goes with it.
- **Links:** the kit rewrites only the links it owns. A moved plan gets `plans/<name>`. Any other link is copied as written: a hook that moved a plan out may have written a URL or a server path, and the kit neither reads nor checks it. How a plan kept outside the repository is linked is not settled here (pickup: *Plans kept outside the repository*).

```perl
    foreach my $p (@plans) {
        my ( $a_rc, $a_why ) = AAPP::Ledger::Archive::plan_add(
            $ledger,
            {   date         => $p->{done_date},
                plan_id      => $p->{id},
                file         => $p->{name},
                link         => defined $p->{file} ? "plans/$p->{name}" : $p->{link},
                target_issue => $p->{issue},
                commit       => $p->{sha},
                summary      => $p->{summary},
            }
        );
        $a_rc == RETURN_OK or die "Cannot add $p->{id} to $ledger: $a_why\n";
    }
```

### 2.3 Manifest
`manifest.md` and `manifest.json` list `plans_out` as they do today, so they follow the ledger order and name each plan's recorded commit, with no change of their own.

### 2.4 Group Clean-up
The group's last member takes the leftovers its members could not finish:
- `P-171` DEV-1: `AAPP::Ledger::IssueQueue`'s two calls of `AAPP::State::issue_id_body` move to `AAPP::IssueId::issue_id_body`, and State's one-line forwarder, kept only for them, goes.

### 🔄 Migration & Compatibility Strategy
- **Compatibility Mode**: `Clean Break` (Default)
- **Fallback Inventory**: `None (Clean Break)`

---

## 🔨 3. Implementation Steps & Execution Checklist
*Phased progression checklist. Mark tasks completed (`[x]`) as you progress so any interrupted or resumed session knows exactly where to pick up.*

### Phase 1: Core Implementation
- [ ] Task 1.1: `phase_a` builds `plans_out` from the archive rows, oldest first, reachability on the recorded commit, refusing a `done/` plan no row names (§2.1).
- [ ] Task 1.2: `bundle` moves the plan files still in `done/` (a notice for the others) and writes the release rows from the entries, links rewritten only for moved plans (§2.2).

### Phase 1b: Group Clean-up
- [ ] Task 1.3: `IssueQueue.pm`'s two `AAPP::State::issue_id_body` calls go to `AAPP::IssueId`; State's forwarder removed (§2.4, `P-171` DEV-1).

### Phase 2: Verification
- [ ] Task 2.1: Add/update tests in `t/core/release.t` and `lib/docs/core/release.md` covering: ledger order (oldest first, `P10` before `P100` when completed so); `Date Completed`, commit and summary from the archive row; reachability on the last recorded commit; a plan moved out of `done/` released with a notice and its link kept as written; a `done/` plan no row names refused.
- [ ] Task 2.2: `docs/reference/02-cli-commands-and-verbs.md`: the `aapp release` section says the release takes the plans the archive ledger lists, in completion order, and that a plan moved out of `done/` is released with a notice and its link as written.
- [ ] Task 2.3: Run `aapp test strict quiet` and verify `CHANGELOG.md` updates.

---

## 💥 4. Blast Radius & System Boundaries
*Defines exactly what files may be modified or created. Serves as a strict boundary wall for execution.*

### 📂 Target Files (Modifications & Additions)
> **Rule for Execution Agent:** You are strictly forbidden from modifying any files outside of this explicit list without prior human approval.
>
> **Authoring rule:** the **first** `backticked path` on a line is the target. Everything after it is prose — the pre-commit hook ignores it, so naming another file in a description does *not* grant access to it. To add a second file, give it its own line. (`NEW FILE` and similar markers are skipped, so the path after them is used.)
- [ ] `lib/AAPP/Runner/Release.pm` -> The release built from the archive rows (§2.1, §2.2): ledger order, recorded commit, plan files moved when present, links kept unless the kit moved the file.
- [ ] `t/core/release.t` -> Verify completion-date order, `Date Completed` column, and fail-closed behaviour.
- [ ] `lib/docs/core/release.md` -> Declare contract tests for release ledger ordering and dates.
- [ ] `lib/AAPP/Ledger/IssueQueue.pm` -> Its issue-id calls go to `AAPP::IssueId` (§2.4).
- [ ] `lib/AAPP/State.pm` -> The `issue_id_body` forwarder removed (§2.4).
- [ ] `docs/reference/02-cli-commands-and-verbs.md` -> The `aapp release` section: ledger order, a plan moved out of `done/` (Task 2.2).

**Group text:** the group's `ARCHITECTURE.md` section `## Milestone Release Bundling, Tag Ledgers & Hook Versioning (P-38)` says the completed plans in `.plans/done/` are moved into the bundle. It changes at implementation through a heading request and its decision in `P-166` (`aapp amend request P-172 heading "…"`, then `aapp amend decision`): the release takes the plans the archive ledger lists; a plan moved out of `done/` keeps its link.

### 🛑 Out of Bounds (Do Not Touch)
- [ ] `.plans/release/v0.9.0/000-archive-ledger.md` -> Historical shipped release ledger stays untouched.

### Amendments
- **DEV-1** 2026-12-25 · `lib/AAPP/Runner/Release.pm` · 2.1: phase_a runs outside an eval, so the ledger read and the unlisted-plan check refuse through _refuse (same messages) in _plans_from_ledger instead of die

---

## ❓ 5. Open Questions (Optional / Gate)
* [x] **P-227 names (gate, before freeze):** the release reads no plan (§2.2); the release ledger keeps the group's oldest-first order (no reverse) and names the `Target Issue` column.

---

## 📦 6. Change Log & Refinement History
* **2026-12-25:** Plan frozen and activated into ⚡ In Development via freeze-start.
*Tracks how the plan evolved across sessions.*
* **2026-11-18:** Plan initialized from `pickup.md`.
* **2026-11-18:** Refined blast radius and locked module boundaries.
* **2026-12-24:** Last in the group; carries the group clean-up (§2.4).
* **2026-12-24:** §2.1 reads the archive ledger through `AAPP::Ledger::Archive` (the source scan's allow-list is empty since `P-171`); `_done_rows` dropped; the bundle keeps `plan_add`.
* **2026-12-24:** The release is built from the archive rows alone: the recorded commit, plans moved out by a hook released with their link as written (defects 4 and 5).
* **2026-12-25:** Freeze check: the CLI reference joins the targets; the group's release section is named for a heading request; §2.4 worded as the change it makes.
<!-- An implementation review adds `## 🔍 7. Implementation Review` (findings, `aapp review flag`) and
     `## 🧩 8. Review Fixes` (the implementer's answers, `aapp review fix`) here, written on first use.
     Neither is written by hand; `aapp review check <id>` lists what is still open (exit 1), so a
     `pre-done` gate can refuse a plan with open findings or unticked fixes. -->

