# 🗺️ Plan P-172: Release Ledger Order And Dates
* **Created:** 2026-11-18 | **Last Refined:** 2026-11-18
* **Target Issue / Milestone:** #241
* **Plan ID:** P-172
* **Changelog:** Changed: Release Ledger Order And Dates
* **Commit Mode:** microcommits
* **Changelog Mode:** plan
* **Status:** 🟣 Under Review
* **Base:** none
* **Group:** P-166
* **Commits:** none
<!-- AAPP-PROTOCOL:START v0.9.0 -->
<!-- DO NOT EDIT THIS BLOCK DIRECTLY - IT IS MANAGED BY AAPP INIT. PLACE CUSTOMIZATIONS OUTSIDE. -->
<!-- Status must be exactly ONE of: 🟣 Under Review | 📝 Refining | 🔷 Frozen | ⚡ In Development | 🟥 BLOCKED | ✅ Done
     The pre-commit hook and write-guard read this line. A 🔷 Frozen plan is an approved backlog
     specification. A ⚡ In Development plan enforces the locked blast radius during implementation.
     A plan whose Status says BLOCKED grants no commit rights at all. A ✅ Done plan is archived in
     .plans/done/ and records terminal completion in the archive ledger. -->
<!-- * **Blocked On:** #<num>        <- written by verbs: 'aapp issue hotfix' or 'aapp refine <id> blocked <num>' adds it; 'aapp issue close' removes it -->
<!-- * **Emergency Hotfixes:** #<num> <- append-only, written by 'aapp issue hotfix'; more than aapp.maxEmergencyHotfixes blocks the plan for good -->
<!-- * **Also Closes:** #<n>, #<m>  <- written by 'aapp refine <id> closes <num> [remove]': further issues this plan sorts; 'aapp done' closes them with the plan's commit -->

> ### ⚡ Critical Execution Invariants (Read Before Writing Code)
> 1. **Blast Radius Lock**: You are strictly confined to the files listed under `### 📂 Target Files`. If write-guard refuses an edit, **do NOT bypass it** with shell scripts or sed — ask the user to add the file to Target Files first.
> 2. **Changelog Requirement**: Every commit touching source code **must** update `CHANGELOG.md` (or `.plans/CHANGELOG.md`). Run syntax checks and automated tests *before* updating the changelog.
> 3. **Attribution Trailer**: Respect configured repo attribution (`git config aapp.aiAttribution`: `none | lax | strict | notes`). When operating in `lax` or `strict` mode, AI commits must carry standard emailless semantic trailers (`AI-Agent:`, `AI-Vendor:`, `AI-Model:`). Synthetic emails are forbidden.
> 4. **Plan-Bound Commits**: Commit implementation with `aapp commit "<msg>" [agent <Agent> vendor <Vendor> model <Model>] [note "<text>"]` (or set `AAPP_AGENT_*`) so the plan records its commits. Never stage or commit the plan file yourself — the helper commits it alone. `aapp done` archives only recorded work.
> 5. **Mid-Execution Bugs**:
>    - *Non-blocking* (a bug, gap or stale text, including outside your Target Files): do not fix it; log it as an issue (`aapp issue log <sev> <type> "<symptom>" file <path>…`) and continue your plan.
>    - *Blocking and unrelated to this plan's change* (even in one of your own Target Files): run `aapp issue hotfix "<text>" file <path>…` (add `plan` when it clearly needs its own plan) and stop; it logs the issue, queues it and blocks this plan (in a single checkout it also stashes your uncommitted work in those files). The fix runs in the main checkout (`aapp issue fix next-blocker`).
>    - *Caused by this plan's change, or in code it must rewrite anyway*: that is plan work; fix it here.
> 6. **User Documentation Sync**: If your implementation introduces or alters user-facing behavior, CLI commands/options, configuration flags, or operational workflows, you **must** update documentation in accordance with the locations and conventions defined in `.agents/PROJECT.MD` (e.g. `MANUAL.md`, `README.md`, or `docs/`). End users and adopters must never be left guessing about new or changed system behavior. Documentation files and `.agents/PROJECT.MD` are always-allowed workspace invariants.
> 7. **Architecture & Codemap Sync**: If your implementation introduces new files, functions, CLI verbs, or alters architectural boundaries, you **must** update `ARCHITECTURE.md` and `.agents/CODEMAP.md` (or repo-root `CODEMAP.md`). Both files are always-allowed workspace invariants. A group member (`* **Group:**`) leaves both to its group plan's `## Architecture & Codemap` section, which the group's `done` applies.
> 8. **Fail-Closed Invariant**: Silent fallbacks (`|| true`, `|| pwd`, unchecked defaults, empty catch blocks) are strictly prohibited. Every operation must fail closed with a clear diagnostic unless a fallback is explicitly justified in code comments and registered under §2's Fallback Inventory.
<!-- AAPP-PROTOCOL:END -->

---

## 1. Context & Architectural Goal
A member of group `P-166` (Ledger Documents) resolving `#241`.

`lib/AAPP/Runner/Release.pm` currently:
1. Collects `done/*.md` via `sort glob(...)` (lexicographical filename order, so `P100` sorts before `P10`), producing out-of-order `000-archive-ledger.md` and `manifest.md` entries.
2. Writes `* **Created:**` into the `Date Completed` column of `release/<tag>/000-archive-ledger.md` instead of the plan's completion date.
3. Uses a silent `// ''` fallback when reading bundled plans (`AAPP::Doc::Plan->from_text( AAPP::Runner::Init::read_file(...) // '', '' )`), violating `.agents/PROJECT.MD` §4 fail-closed error handling.

This plan fixes `#241` and serves as the reference implementation pattern for `P-166` ledger plans: fast single-pass `substr`/`index` parsing over fixed-format ledger rows (reading `done/000-archive-ledger.md` in append order after `$parse_line` and reversing for the one-shot release ledger, with no epoch conversion or sorting) and strict fail-closed I/O (`die "System: ..."` / `die "AAPP: ..."`).

---

## 2. Technical Blueprint

### 2.1 Fast Single-Pass Ledger Row Extraction (`_done_rows`)
Read `done/000-archive-ledger.md` once using native `open` and `<$fh>`. Skip headings until the 3rd `#`-prefixed heading (`## ⚡ Current Unreleased Cycle`), set `$parse_line = $. + 2` to skip the table header and separator, and once `$heading >= 3` stop checking for headings (`if ($heading < 3) { ... } elsif ($parse_line < $.) { ... }`). Extract `Date Completed` and `Plan ID` via `substr`/`index`. Because `done` appends rows in chronological order, reversing the collected list puts the newest implementation at the top for the one-shot release ledger:

```perl
# Usage     : my $rows = _done_rows($ledger_file)
# Purpose   : Read (date, id) entries under '## ⚡ Current Unreleased Cycle' in
#             done/000-archive-ledger.md in newest-first order.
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
    return [ reverse @rows ];
}
```

### 2.2 Ledger-Order Collection in `phase_a`
Call `_done_rows("$r->{plans}/done/000-archive-ledger.md")` once in `phase_a`, map `done/*.md` by Plan ID, fail closed if any archived plan is missing from the ledger (or vice versa), and build `plans_out` in the reversed ledger order before running reachability checks:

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

        foreach my $p ( @{ $r->{plans_out} } ) {
            my ( $id, $sha ) = @{$p}{qw(id sha)};
            if ( $sha eq 'none' ) {
                _say( $r, "ℹ️  [Reachability] Plan $id has no recorded code commits; skipping reachability check." );
                next;
            }
            next if reachable( $sha, $id, $branch );
            if ( !$opt->{unverified} ) {
                print STDERR "❌ [Release Refusal] Plan $id commit '$sha' is not reachable in $branch (Tier 1 ancestry and Tier 2 trailer checks failed).\n",
                    "   Run with 'unverified' token to override reachability verification.\n";
                return 0;
            }
            _say( $r, "⚠️  [Reachability Warning] Plan $id commit '$sha' not reachable in $branch; bypassing via 'unverified' token." );
        }
    }
```

### 2.3 Fail-Closed Plan Read & `Date Completed` in `bundle`
Replace the silent `// ''` fallback in `bundle` with `AAPP::Doc::Plan->plan_read` and write `$p->{done_date}` directly into the `Date Completed` column:

```perl
    my @rows;
    foreach my $p (@plans) {
        my $plan_path = "$dir/plans/$p->{name}";
        my $doc       = AAPP::Doc::Plan->plan_read($plan_path)
            // die "System: cannot read $plan_path\n";
        my $issue = $doc->field('Target Issue / Milestone') // '';
        my $title = $doc->title_name();
        push @rows, "| $p->{done_date} | `$p->{id}` | [`$p->{name}`](plans/$p->{name}) | "
            . ( $issue eq '' ? 'none' : $issue )
            . " | `$p->{sha}` | "
            . ( $title eq '' ? $p->{name} : $title ) . " |\n";
    }
```

### 🔄 Migration & Compatibility Strategy
- **Compatibility Mode**: `Clean Break` (Default) | `Backwards Compatible`
- **Fallback Inventory**: `None (Clean Break)`

---

## 🔨 3. Implementation Steps & Execution Checklist
*Phased progression checklist. Mark tasks completed (`[x]`) as you progress so any interrupted or resumed session knows exactly where to pick up.*

### Phase 1: Core Implementation
- [ ] Task 1.0: Move the unreleased plan rows currently under `## 🏷️ Shipped Releases` in `.plans/done/000-archive-ledger.md` into `## ⚡ Current Unreleased Cycle` in chronological append order.
- [ ] Task 1.1: Add `_done_rows` in `lib/AAPP/Runner/Release.pm` using native `open`, `$heading < 3` / `$parse_line < $.`, `substr`/`index`, and `reverse` (no epoch conversion or sorting).
- [ ] Task 1.2: Update `phase_a` in `lib/AAPP/Runner/Release.pm` to build `plans_out` in `_done_rows` order (failing closed on ledger/folder mismatch).
- [ ] Task 1.3: Update `bundle` in `lib/AAPP/Runner/Release.pm` to read plans via `AAPP::Doc::Plan->plan_read` (failing closed) and write `$p->{done_date}` into `Date Completed`.

### Phase 2: Verification
- [ ] Task 2.1: Add/update tests in `t/core/release.t` and `lib/docs/core/release.md` covering reversed append-order bundling, `Date Completed` rendering, and fail-closed missing ledger/unreadable plan errors.
- [ ] Task 2.2: Run `aapp test strict quiet` and verify `CHANGELOG.md` updates.

---

## 💥 4. Blast Radius & System Boundaries
*Defines exactly what files may be modified or created. Serves as a strict boundary wall for execution.*

### 📂 Target Files (Modifications & Additions)
> **Rule for Execution Agent:** You are strictly forbidden from modifying any files outside of this explicit list without prior human approval.
>
> **Authoring rule:** the **first** `backticked path` on a line is the target. Everything after it is prose — the pre-commit hook ignores it, so naming another file in a description does *not* grant access to it. To add a second file, give it its own line. (`NEW FILE` and similar markers are skipped, so the path after them is used.)
- [ ] `.plans/done/000-archive-ledger.md` -> Move unreleased plan rows from `## 🏷️ Shipped Releases` to `## ⚡ Current Unreleased Cycle` in append order.
- [ ] `lib/AAPP/Runner/Release.pm` -> Add `_done_rows`, build `plans_out` in reversed append order, fail-closed `plan_read` and `Date Completed` in `bundle`.
- [ ] `t/core/release.t` -> Verify completion-date order, `Date Completed` column, and fail-closed behaviour.
- [ ] `lib/docs/core/release.md` -> Declare contract tests for release ledger ordering and dates.

### 🛑 Out of Bounds (Do Not Touch)
- [ ] `.plans/release/v0.9.0/000-archive-ledger.md` -> Historical shipped release ledger stays untouched.

---

## ❓ 5. Open Questions (Optional / Gate)
*(None — design is fully specified)*

---

## 📦 6. Change Log & Refinement History
*Tracks how the plan evolved across sessions.*
* **2026-11-18:** Plan initialized from `pickup.md`.
* **2026-11-18:** Refined blast radius and locked module boundaries.
<!-- An implementation review adds `## 🔍 7. Implementation Review` (findings, `aapp review flag`) and
     `## 🧩 8. Review Fixes` (the implementer's answers, `aapp review fix`) here, written on first use.
     Neither is written by hand; `aapp review check <id>` lists what is still open (exit 1), so a
     `pre-done` gate can refuse a plan with open findings or unticked fixes. -->

