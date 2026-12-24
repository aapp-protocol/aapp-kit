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
A member of group `P-166` (Ledger Documents) resolving `#241`.

`lib/AAPP/Runner/Release.pm` currently:
1. Collects `done/*.md` via `sort glob(...)` (lexicographical filename order, so `P100` sorts before `P10`), producing out-of-order `000-archive-ledger.md` and `manifest.md` entries.
2. Writes `* **Created:**` into the `Date Completed` column of `release/<tag>/000-archive-ledger.md` instead of the plan's completion date.
3. Falls back silently when a bundled plan cannot be read (`AAPP::Doc::Head->from_text( AAPP::Runner::Init::read_file(...) // '', '' )`, then `Created` and an empty title), violating `.agents/PROJECT.MD` §4 fail-closed error handling.

This plan fixes `#241` and serves as the reference implementation pattern for `P-166` ledger plans: fast single-pass `substr`/`index` parsing over fixed-format ledger rows (reading `done/000-archive-ledger.md` in append order after `$parse_line`, oldest first as every ledger holds its rows, with no epoch conversion or sorting) and strict fail-closed I/O (`die "System: ..."` / `die "AAPP: ..."`).

---

## 2. Technical Blueprint

### 2.1 Fast Single-Pass Ledger Row Extraction (`_done_rows`)
Read `done/000-archive-ledger.md` once using native `open` and `<$fh>`. Skip headings until the 3rd `#`-prefixed heading (`## ⚡ Current Unreleased Cycle`), set `$parse_line = $. + 2` to skip the table header and separator, and once `$heading >= 3` stop checking for headings (`if ($heading < 3) { ... } elsif ($parse_line < $.) { ... }`). Extract `Date Completed` and `Plan ID` via `substr`/`index`. `done` appends rows in completion order, so the rows come out oldest first, the order the release ledger keeps (group §2). `_done_rows` is on the source scan's allow-list (`P-167`); `P-171` moves it onto `AAPP::Ledger::Archive`:

```perl
# Usage     : my $rows = _done_rows($ledger_file)
# Purpose   : Read (date, id) entries under '## ⚡ Current Unreleased Cycle' in
#             done/000-archive-ledger.md, oldest first.
# Returns   : Arrayref of { id => $id, date => $ymd }; dies on I/O or malformed row.
sub _done_rows
{
    my ($ledger_file) = @_;
    open my $fh, '<:encoding(UTF-8)', $ledger_file
        or die "System: cannot open $ledger_file: $!\n";

    my @rows;
    my $heading    = 0;
    my $parse_line = 0;

    while ( my $line = <$fh> ) {
        if ( $heading < 3 ) {
            if ( substr( $line, 0, 1 ) eq '#' ) {
                $heading++;
                $parse_line = $. + 2 if $heading == 3;
            }
        } elsif ( $parse_line < $. ) {
            next if substr( $line, 0, 2 ) ne '| ';

            my $ymd = substr( $line, 2, 10 );
            my $end = index( $line, '`', 16 );
            die "AAPP: malformed ledger row at $ledger_file line $.\n" if $end < 0;
            my $id = substr( $line, 16, $end - 16 );
            push @rows, { id => $id, date => $ymd };
        }
    }

    close $fh or die "System: cannot close $ledger_file: $!\n";
    return \@rows;
}
```

### 2.2 Ledger-Order Collection in `phase_a`
Call `_done_rows("$r->{plans}/done/000-archive-ledger.md")` once in `phase_a`, map `done/*.md` by Plan ID, fail closed if any archived plan is missing from the ledger (or vice versa), and build `plans_out` in ledger order before the reachability checks, which stay as they are today:

```perl
    if ( !$opt->{'no-archive'} && -d "$r->{plans}/done" ) {
        my %by_id;
        foreach my $file ( glob("$r->{plans}/done/*.md") ) {
            my $name = File::Basename::basename($file);
            next if index( $name, '000-' ) == 0;
            my $id = ( ( AAPP::State::plan_field( $file, 'Plan ID' ) // '' ) =~ /^(\S+)/ )[0]
                // substr( $name, 0, length($name) - 3 );
            my $sha  = ( AAPP::State::plan_commits($file) )[0] // 'none';
            my $slug = $name;
            $slug =~ s/\.md$//;
            $slug =~ s/^[pP]-?[0-9]+-//;
            $by_id{$id} = { file => $file, name => $name, id => $id, sha => $sha, slug => $slug };
        }

        my $done_rows = _done_rows("$r->{plans}/done/000-archive-ledger.md");
        foreach my $row ( @{$done_rows} ) {
            my $entry = delete $by_id{ $row->{id} }
                // die "AAPP: $row->{id} is in done/000-archive-ledger.md but missing from done/\n";
            $entry->{done_date} = $row->{date};
            push @{ $r->{plans_out} }, $entry;
        }
        if (%by_id) {
            my $extra = join( ', ', sort keys %by_id );
            die "AAPP: done/ plans missing from done/000-archive-ledger.md: $extra\n";
        }

        # The reachability loop of today runs over @{ $r->{plans_out} }, unchanged.
    }
```

### 2.3 Fail-Closed Plan Read & `Date Completed` in `bundle`
Replace the silent fallback in `bundle` with `AAPP::Doc::Head->plan_read` (failing closed) and write `$p->{done_date}` into the `Date Completed` column; the release ledger's header names the `Target Issue` column (P-168 §2.2a):

```perl
    my @rows;
    foreach my $p (@plans) {
        my $plan_path = "$dir/plans/$p->{name}";
        my ( $d_rc, $doc ) = AAPP::Doc::Head->plan_read($plan_path);
        $d_rc == RETURN_OK or die "AAPP: cannot read $plan_path: $doc\n";
        my $issue = $doc->header('Target Issue') // '';
        my $title = $doc->title_name();
        push @rows, "| $p->{done_date} | `$p->{id}` | [`$p->{name}`](plans/$p->{name}) | "
            . ( $issue eq '' ? 'none' : $issue )
            . " | `$p->{sha}` | "
            . ( $title eq '' ? $p->{name} : $title ) . " |\n";
    }
```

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
- [ ] Task 1.1: Add `_done_rows` in `lib/AAPP/Runner/Release.pm` using native `open`, `$heading < 3` / `$parse_line < $.` and `substr`/`index`, rows oldest first (no epoch conversion, sorting or reversing).
- [ ] Task 1.2: Update `phase_a` in `lib/AAPP/Runner/Release.pm` to build `plans_out` in `_done_rows` order (failing closed on ledger/folder mismatch).
- [ ] Task 1.3: Update `bundle` in `lib/AAPP/Runner/Release.pm` to read plans via `AAPP::Doc::Head->plan_read` (failing closed), write `$p->{done_date}` into `Date Completed` and the `Target Issue` header.

### Phase 1b: Group Clean-up
- [ ] Task 1.4: `IssueQueue.pm`'s two `AAPP::State::issue_id_body` calls go to `AAPP::IssueId`; State's forwarder removed (§2.4, `P-171` DEV-1).

### Phase 2: Verification
- [ ] Task 2.1: Add/update tests in `t/core/release.t` and `lib/docs/core/release.md` covering ledger-order (oldest first) bundling, `Date Completed` rendering, and fail-closed missing ledger/unreadable plan errors.
- [ ] Task 2.2: Run `aapp test strict quiet` and verify `CHANGELOG.md` updates.

---

## 💥 4. Blast Radius & System Boundaries
*Defines exactly what files may be modified or created. Serves as a strict boundary wall for execution.*

### 📂 Target Files (Modifications & Additions)
> **Rule for Execution Agent:** You are strictly forbidden from modifying any files outside of this explicit list without prior human approval.
>
> **Authoring rule:** the **first** `backticked path` on a line is the target. Everything after it is prose — the pre-commit hook ignores it, so naming another file in a description does *not* grant access to it. To add a second file, give it its own line. (`NEW FILE` and similar markers are skipped, so the path after them is used.)
- [ ] `lib/AAPP/Runner/Release.pm` -> Add `_done_rows`, build `plans_out` in ledger order (oldest first), fail-closed `plan_read`, `Date Completed` and the `Target Issue` header in `bundle`.
- [ ] `t/core/release.t` -> Verify completion-date order, `Date Completed` column, and fail-closed behaviour.
- [ ] `lib/docs/core/release.md` -> Declare contract tests for release ledger ordering and dates.
- [ ] `lib/AAPP/Ledger/IssueQueue.pm` -> Its issue-id calls go to `AAPP::IssueId` (§2.4).
- [ ] `lib/AAPP/State.pm` -> The `issue_id_body` forwarder removed (§2.4).

### 🛑 Out of Bounds (Do Not Touch)
- [ ] `.plans/release/v0.9.0/000-archive-ledger.md` -> Historical shipped release ledger stays untouched.

---

## ❓ 5. Open Questions (Optional / Gate)
* [x] **P-227 names (gate, before freeze):** §2.3 reads plans through `AAPP::Doc::Head->plan_read` and `header('Target Issue')`; the release ledger keeps the group's oldest-first order (no reverse) and names the `Target Issue` column.

---

## 📦 6. Change Log & Refinement History
*Tracks how the plan evolved across sessions.*
* **2026-11-18:** Plan initialized from `pickup.md`.
* **2026-11-18:** Refined blast radius and locked module boundaries.
* **2026-12-24:** Last in the group; carries the group clean-up (§2.4).
<!-- An implementation review adds `## 🔍 7. Implementation Review` (findings, `aapp review flag`) and
     `## 🧩 8. Review Fixes` (the implementer's answers, `aapp review fix`) here, written on first use.
     Neither is written by hand; `aapp review check <id>` lists what is still open (exit 1), so a
     `pre-done` gate can refuse a plan with open findings or unticked fixes. -->

