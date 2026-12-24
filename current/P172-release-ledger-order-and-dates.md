# 🗺️ Plan P-172: Release Ledger Order And Dates
* **Created:** 2026-11-18
* **Last Refined:** 2026-12-24
* **Target Issue:** #241
* **Plan ID:** P-172
* **Changelog:** Changed: Release Ledger Order And Dates
* **Commit Mode:** microcommits
* **Changelog Mode:** plan
* **Status:** 🟣 Under Review
* **Base:** none
* **Group:** P-166
* **Commits:** none
<!-- AAPP-PROTOCOL:START v0.9.0 -->
<!-- AAPP-PROTOCOL:END -->

---

## 1. Context & Architectural Goal
A member of group `P-166` (Ledger Documents) resolving `#241`, and the group's last member, carrying its clean-up (§2.4).

`lib/AAPP/Runner/Release.pm` currently:
1. Collects `done/*.md` via `sort glob(...)` (lexicographical filename order, so `P100` sorts before `P10`), producing out-of-order `000-archive-ledger.md` and `manifest.md` entries.
2. Writes `* **Created:**` into the `Date Completed` column of `release/<tag>/000-archive-ledger.md` instead of the plan's completion date.
3. Falls back silently when a bundled plan cannot be read (`AAPP::Doc::Head->from_text( AAPP::Runner::Init::read_file(...) // '', '' )`, then `Created` and an empty title), violating `.agents/PROJECT.MD` §4 fail-closed error handling.

The fix reads the archive ledger through `AAPP::Ledger::Archive` (`P-168`), as every caller does after `P-171`: its rows come oldest first, each with its completion date, so the release keeps completion order with no parsing, sorting or epoch conversion of its own. Reads and writes fail closed (`die "System: ..."` / `die "AAPP: ..."`).

---

## 2. Technical Blueprint

### 2.1 Ledger-Order Collection in `phase_a`
`phase_a` reads the plan rows of Current Unreleased Cycle once, `AAPP::Ledger::Archive::plans( AAPP::Paths::archive_ledger( $r->{plans} ) )` (oldest first; a missing file, table, column or malformed row dies through the module). It builds `plans_out` in that order from each row's `plan_id`, `file` and `date` (`done_date`), and fails closed when the ledger and `done/` disagree:
- a row whose `done/<file>` does not exist: `AAPP: <id> is in done/000-archive-ledger.md but done/<file> is missing`;
- a `done/*.md` plan (not `000-*`) no row names: `AAPP: done/ plans missing from done/000-archive-ledger.md: <files>`.

The plan id comes from the row, the commit from `AAPP::State::plan_commits` as today, the slug from the file name. The reachability checks run over `plans_out` unchanged. No hand-written ledger reader is added: the source scan (`t/core/ledger_calls.t`, its allow-list empty since `P-171`) refuses one.

```perl
    if ( !$opt->{'no-archive'} && -d "$r->{plans}/done" ) {
        my %listed;
        foreach my $row ( AAPP::Ledger::Archive::plans( AAPP::Paths::archive_ledger( $r->{plans} ) ) ) {
            my $file = "$r->{plans}/done/$row->{file}";
            -f $file or die "AAPP: $row->{plan_id} is in done/000-archive-ledger.md but done/$row->{file} is missing\n";
            $listed{ $row->{file} } = 1;
            my $sha = ( AAPP::State::plan_commits($file) )[0] // 'none';
            push @{ $r->{plans_out} }, { file => $file, name => $row->{file}, id => $row->{plan_id}, sha => $sha,
                done_date => $row->{date}, slug => $row->{file} =~ s/\.md$//r =~ s/^[pP]-?[0-9]+-//r };
        }
        my @extra = grep { !/^000-/ && !$listed{$_} } map { File::Basename::basename($_) } glob("$r->{plans}/done/*.md");
        die 'AAPP: done/ plans missing from done/000-archive-ledger.md: ' . join( ', ', sort @extra ) . "\n" if @extra;
        # The reachability loop of today runs over @{ $r->{plans_out} }, unchanged.
    }
```

### 2.2 Fail-Closed Plan Read & `Date Completed` in `bundle`
`bundle` reads each moved plan with `AAPP::Doc::Head->plan_read` and dies when it cannot (`AAPP: cannot read <path>: <message>`), instead of the silent `from_text(... // '')` fallback. The release ledger row, written by `AAPP::Ledger::Archive::plan_add` as today, takes `date => $p->{done_date}` (the completion date from §2.1), the plan's `Target Issue` header and its title:

```perl
    foreach my $p (@plans) {
        my $path = "$dir/plans/$p->{name}";
        my ( $d_rc, $doc ) = AAPP::Doc::Head->plan_read($path);
        $d_rc == RETURN_OK or die "AAPP: cannot read $path: $doc\n";
        my $issue = $doc->header('Target Issue') // '';
        my $title = $doc->title_name();
        my ( $a_rc, $a_why ) = AAPP::Ledger::Archive::plan_add(
            $ledger,
            {   date         => $p->{done_date},
                plan_id      => $p->{id},
                file         => $p->{name},
                link         => "plans/$p->{name}",
                target_issue => $issue eq '' ? 'none' : $issue,
                commit       => $p->{sha},
                summary      => $title eq '' ? $p->{name} : $title,
            }
        );
        $a_rc == RETURN_OK or die "Cannot add $p->{id} to $ledger: $a_why\n";
    }
```

### 2.3 Manifest order
`manifest.md` and `manifest.json` list `plans_out` as they do today, so they follow the ledger order of §2.1 with no change of their own.

### 2.4 Group Clean-up
The group's last member takes the leftovers its members could not finish:
- `P-171` DEV-1: `AAPP::Ledger::IssueQueue` calls `AAPP::IssueId::issue_id_body` (two calls) and `AAPP::State::issue_id_body`, the one-line forwarder kept for it, goes.

### 🔄 Migration & Compatibility Strategy
- **Compatibility Mode**: `Clean Break` (Default)
- **Fallback Inventory**: `None (Clean Break)`

---

## 🔨 3. Implementation Steps & Execution Checklist
*Phased progression checklist. Mark tasks completed (`[x]`) as you progress so any interrupted or resumed session knows exactly where to pick up.*

### Phase 1: Core Implementation
- [ ] Task 1.1: `phase_a` builds `plans_out` from `AAPP::Ledger::Archive::plans`, oldest first, with each row's completion date, failing closed on a ledger/folder mismatch (§2.1).
- [ ] Task 1.2: `bundle` reads plans with `AAPP::Doc::Head->plan_read` (failing closed) and writes the completion date into `Date Completed` (§2.2).

### Phase 1b: Group Clean-up
- [ ] Task 1.3: `IssueQueue.pm`'s two `AAPP::State::issue_id_body` calls go to `AAPP::IssueId`; State's forwarder removed (§2.4, `P-171` DEV-1).

### Phase 2: Verification
- [ ] Task 2.1: Add/update tests in `t/core/release.t` and `lib/docs/core/release.md` covering ledger-order (oldest first) bundling with `P10` before `P100` when completed so, `Date Completed` from the archive row, and the fail-closed errors: a row without its file, a plan no row names, an unreadable plan.
- [ ] Task 2.2: Run `aapp test strict quiet` and verify `CHANGELOG.md` updates.

---

## 💥 4. Blast Radius & System Boundaries
*Defines exactly what files may be modified or created. Serves as a strict boundary wall for execution.*

### 📂 Target Files (Modifications & Additions)
> **Rule for Execution Agent:** You are strictly forbidden from modifying any files outside of this explicit list without prior human approval.
>
> **Authoring rule:** the **first** `backticked path` on a line is the target. Everything after it is prose — the pre-commit hook ignores it, so naming another file in a description does *not* grant access to it. To add a second file, give it its own line. (`NEW FILE` and similar markers are skipped, so the path after them is used.)
- [ ] `lib/AAPP/Runner/Release.pm` -> `plans_out` from `AAPP::Ledger::Archive::plans` in ledger order, failing closed on a mismatch; fail-closed `plan_read` and the completion date in `bundle`.
- [ ] `t/core/release.t` -> Verify completion-date order, `Date Completed` column, and fail-closed behaviour.
- [ ] `lib/docs/core/release.md` -> Declare contract tests for release ledger ordering and dates.
- [ ] `lib/AAPP/Ledger/IssueQueue.pm` -> Its issue-id calls go to `AAPP::IssueId` (§2.4).
- [ ] `lib/AAPP/State.pm` -> The `issue_id_body` forwarder removed (§2.4).

### 🛑 Out of Bounds (Do Not Touch)
- [ ] `.plans/release/v0.9.0/000-archive-ledger.md` -> Historical shipped release ledger stays untouched.

---

## ❓ 5. Open Questions (Optional / Gate)
* [x] **P-227 names (gate, before freeze):** §2.2 reads plans through `AAPP::Doc::Head->plan_read` and `header('Target Issue')`; the release ledger keeps the group's oldest-first order (no reverse) and names the `Target Issue` column.

---

## 📦 6. Change Log & Refinement History
*Tracks how the plan evolved across sessions.*
* **2026-11-18:** Plan initialized from `pickup.md`.
* **2026-11-18:** Refined blast radius and locked module boundaries.
* **2026-12-24:** Last in the group; carries the group clean-up (§2.4).
* **2026-12-24:** §2.1 reads the archive ledger through `AAPP::Ledger::Archive` (the source scan's allow-list is empty since `P-171`); `_done_rows` dropped; the bundle keeps `plan_add`.
<!-- An implementation review adds `## 🔍 7. Implementation Review` (findings, `aapp review flag`) and
     `## 🧩 8. Review Fixes` (the implementer's answers, `aapp review fix`) here, written on first use.
     Neither is written by hand; `aapp review check <id>` lists what is still open (exit 1), so a
     `pre-done` gate can refuse a plan with open findings or unticked fixes. -->

