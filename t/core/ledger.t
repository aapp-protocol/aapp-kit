package AAPP::T::Core::Ledger;

use strict;
use warnings;
use utf8;
use 5.026;

use AAPP::Constants qw(RETURN_OK RETURN_FAIL);
use AAPP::Ledger ();
use AAPP::Tests ();

# Each test_<name> sub is described by its line in lib/docs/core/ledger.md. Run alone: prove -l t/core/ledger.t
# Fixtures copy the shape of each of the five ledgers and both queues; literal expectations on purpose.

our %LEDGER = (
    archive => <<'END',
# 🏛️ Archival Ledger (Master Release Index)

## 🏷️ Shipped Releases
| Release | Release Date | Tag Ledger | Plans | Issues | Verification Commit | Impact Summary |
| :--- | :--- | :--- | :---: | :---: | :--- | :--- |
| `v0.9.0` | 2026-10-19 | [`v0.9.0 Ledger`](../release/v0.9.0/000-archive-ledger.md) | 105 | 156 | `9319ea3` | Release milestone v0.9.0 |

## ⚡ Current Unreleased Cycle
| Date Completed | Plan ID | Plan File | Target Issue / Milestone | Verification Commit | Impact Summary (Repo-Relative) |
| :--- | :--- | :--- | :--- | :--- | :--- |
| 2026-10-19 | `P-113` | [`P113-slim-the-test-suites.md`](P113-slim-the-test-suites.md) | None | `6cd81b1` | Slim The Test Suites |
| 2026-10-20 | `P-127` | [`P127-perl-foundation.md`](P127-perl-foundation.md) | None | `8e51e53` | Perl Foundation |
END
    release => <<'END',
# 🏛️ Archival Ledger (v0.9.0)

> The plans of release v0.9.0.

| Date Completed | Plan ID | Plan File | Target Issue / Milestone | Verification Commit | Impact Summary (Repo-Relative) |
| :--- | :--- | :--- | :--- | :--- | :--- |
| 2026-10-16 | `P-100` | [`P100-json-errors-and-warnings.md`](plans/P100-json-errors-and-warnings.md) | none | `c388e16` | JSON Errors And Warnings |
END
    aborted => <<'END',
# 🗑️ Aborted Plans Ledger

| Date Aborted | Plan ID | Plan File | Target Issue / Milestone | Reason | Commits |
| :--- | :--- | :--- | :--- | :--- | :--- |
| 2026-10-28 | `P-140` | [`P140-noun-first-plan-commands.md`](P140-noun-first-plan-commands.md) | None | Absorbed into group P-111 | none |
END
    issues => <<'END',
# 🐛 Issues: Active Technical Backlog

### 📋 Schema & Metadata Specification
- one table

| # | Sev | Type | Date | Location | Symptom / Problem | Target Plan / Fix | Status | Branch |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| #12 | `Low` | `CORE` | 2026-12-19 | `lib/AAPP/Plan.pm` | a \| b is split wrong | | 🟠 Incubated |
| #13 | `Medium` | `CLI` | 2026-12-20 | `aapp` | prints twice | [P-9](current/P9-x.md) | 🔵 Planned | develop |
END
    issues_archive => <<'END',
# 🏛️ Master Issue Archive Ledger

| # | Sev | Type | Date Opened | Location | Symptom / Problem | Date Resolved | Target Commit / Release | Plan / Resolution Summary | Branch |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| #313 | `Medium` | `CORE` | 2026-12-20 | `lib/AAPP/Guard.pm` | the guard mangles UTF-8 | 2026-12-20 | `7b798d74` | the guard reads bytes |  |
END
    plans_queue => <<'END',
# 🗺️ Plans Queue

---

## 📋 Queued
### 🔺 Top
### Normal
- `P-12` text
- `P-14` text
### Low
END
    issues_queue => <<'END',
# 🗺️ Issue Work Queue

---

## 🧱 Plan Blockers

## 📋 Queued
### 🔺 Urgent
### Normal
- [ ] #310 -> done archives a plan (queued 2026-12-20)
### Low
END
);

# Usage     : my $file = scratch_ledger($self, 'archive')
# Purpose   : A ledger fixture written into the test's scratch folder.
# Returns   : Its path.
sub scratch_ledger
{
    my ( $self, $name ) = @_;
    my $file = "$self->{scratch}/$name.md";
    AAPP::Tests::write_text( $file, $LEDGER{$name} );
    return $file;
}

# Usage     : my $why = died(sub { ... })
# Purpose   : What a call died with.
# Returns   : The message, or '' when it did not die.
sub died
{
    my ($code) = @_;
    return eval { $code->(); 1 } ? '' : $@;
}

# Usage     : my ( $file, @more ) = project_ledger($self, 'issues' [, 'issues_queue'])
# Purpose   : An initialised project (hooks off) with ledger fixtures committed in .plans.
# Returns   : Their paths, relative to the project.
sub project_ledger
{
    my ( $self, @names ) = @_;
    $self->init_project();
    $self->hookless();
    $self->hookless('.plans');
    AAPP::Tests::write_text( ".plans/$_.md", $LEDGER{$_} ) for @names;
    $self->ok_cmd( 'git', '-C', '.plans', 'add', map {"$_.md"} @names );
    $self->ok_cmd( 'git', '-C', '.plans', 'commit', '-qm', 'test: ledgers' );
    return map {".plans/$_.md"} @names;
}

# Usage     : my $code = ledger_code($perl)
# Purpose   : Perl code for kit_run with AAPP::Ledger loaded.
# Returns   : The code.
sub ledger_code
{
    my ($perl) = @_;
    return "require AAPP::Ledger; $perl";
}

sub test_reads_each_ledger
{
    my ($self) = @_;
    my $archive = scratch_ledger( $self, 'archive' );
    my @cycle   = AAPP::Ledger::rows( $archive, '⚡ Current Unreleased Cycle' );
    $self->eq_or_die( join( ' ', map { $_->{'Plan ID'} } @cycle ), '`P-113` `P-127`', 'the archive table under its heading, in file order' );
    my ($shipped) = AAPP::Ledger::rows( $archive, '🏷️ Shipped Releases' );
    $self->eq_or_die( $shipped->{Plans}, '105', 'the other table of the archive by its heading' );
    my ($rel) = AAPP::Ledger::rows( scratch_ledger( $self, 'release' ) );
    $self->eq_or_die( AAPP::Ledger::cell_link( $rel->{'Plan File'} ), 'plans/P100-json-errors-and-warnings.md', 'a release ledger\'s only table, its link read' );
    my ($ab) = AAPP::Ledger::rows( scratch_ledger( $self, 'aborted' ) );
    $self->eq_or_die( $ab->{Reason}, 'Absorbed into group P-111', 'the aborted ledger' );
    my @issues = AAPP::Ledger::rows( scratch_ledger( $self, 'issues' ) );
    $self->eq_or_die( $issues[0]{'Symptom / Problem'}, 'a \| b is split wrong', 'ISSUES.md: an escaped pipe stays in its cell' );
    $self->eq_or_die( $issues[0]{Branch}, '', 'a cell the row lacks is empty' );
    $self->eq_or_die( $issues[1]{Branch}, 'develop', 'a full row has its last cell' );
    my ($arch) = AAPP::Ledger::rows( scratch_ledger( $self, 'issues_archive' ) );
    $self->eq_or_die( $arch->{'Target Commit / Release'}, '`7b798d74`', 'the issues archive' );
    my @found = AAPP::Ledger::find( $archive, '⚡ Current Unreleased Cycle', 'Plan File', 'P127-perl-foundation.md' );
    $self->eq_or_die( scalar(@found) . ' ' . $found[0]{'Plan ID'}, '1 `P-127`', 'find compares the cell text, the link and backticks taken off' );
    my $n = 0;
    AAPP::Ledger::each_row( $archive, '⚡ Current Unreleased Cycle', sub { $n++; return 0 } );
    $self->eq_or_die( $n, 1, 'each_row stops when the sub says so' );
    $self->eq_or_die( AAPP::Ledger::column( '| # | Sev | Type |', 'Type' ), 2, 'column: the position by header name' );
    return 1;
}

sub test_read_refusals
{
    my ($self) = @_;
    my $archive = scratch_ledger( $self, 'archive' );
    $self->match_or_die( died( sub { AAPP::Ledger::rows($archive) } ), qr/^AAPP: several tables in .*; name the heading/, 'two tables and no heading: refused' );
    $self->match_or_die( died( sub { AAPP::Ledger::rows( $archive, 'Nowhere' ) } ), qr/^AAPP: no heading 'Nowhere'/, 'a missing heading' );
    $self->match_or_die( died( sub { AAPP::Ledger::rows( scratch_ledger( $self, 'plans_queue' ) ) } ), qr/^AAPP: no table in /, 'no table' );
    $self->match_or_die( died( sub { AAPP::Ledger::find( $archive, '⚡ Current Unreleased Cycle', 'Branch', 'x' ) } ), qr/^AAPP: the table has no column 'Branch'/, 'a missing column, named' );
    my $bad = "$self->{scratch}/bad.md";
    AAPP::Tests::write_text( $bad, "| a | b |\n| :--- | :--- |\n| 1 | 2 | 3 |\n" );
    $self->match_or_die( died( sub { AAPP::Ledger::rows($bad) } ), qr/^AAPP: a row in .* has more cells than its header/, 'a row wider than its header' );
    AAPP::Tests::write_text( $bad, "| a | b |\n| :--- | :--- |\n| 1 | 2\n" );
    $self->match_or_die( died( sub { AAPP::Ledger::rows($bad) } ), qr/^AAPP: malformed table row: \| 1 \| 2/, 'a row not closed by |' );
    $self->match_or_die( died( sub { AAPP::Ledger::rows("$self->{scratch}/none.md") } ), qr/^System: cannot read /, 'a missing file: System' );
    return 1;
}

sub test_cells
{
    my ($self) = @_;
    $self->eq_or_die( AAPP::Ledger::cell_text('[`P12-x.md`](P12-x.md)'), 'P12-x.md', 'cell_text: a link\'s text, backticks off' );
    $self->eq_or_die( AAPP::Ledger::cell_text('`P-12`'),                 'P-12',     'cell_text: backticks off' );
    $self->eq_or_die( AAPP::Ledger::cell_link('see [a](b/c.md)'),       'b/c.md',   'cell_link: the target' );
    $self->eq_or_die( AAPP::Ledger::cell_link('plain') // 'undef',      'undef',    'cell_link: none' );
    $self->eq_or_die( AAPP::Ledger::cell_render('a | b \| c'),          'a \| b \| c', 'cell_render escapes a bare pipe, an escaped one kept' );
    return 1;
}

sub test_one_row_writes
{
    my ($self) = @_;
    my ($file) = project_ledger( $self, 'archive' );
    my $before = AAPP::Tests::read_text($file);
    my $row    = { 'Date Completed' => '2026-12-21', 'Plan ID' => '`P-167`', 'Plan File' => '[`P167-x.md`](P167-x.md)', 'Target Issue / Milestone' => 'none', 'Verification Commit' => '`abc1234`', 'Impact Summary (Repo-Relative)' => 'a | b' };
    $self->eq_or_die( $self->lib_call( 'ledger', 'append', $file, '⚡ Current Unreleased Cycle', $row )->{ret}[0], RETURN_OK, 'append to the table that ends the file' );
    $self->eq_or_die( AAPP::Tests::read_text($file), $before . "| 2026-12-21 | `P-167` | [`P167-x.md`](P167-x.md) | none | `abc1234` | a \\| b |\n", 'one line appended, the rest byte for byte, the pipe escaped' );
    $self->lib_call( 'ledger', 'append', $file, '🏷️ Shipped Releases', { Release => '`v1.0.0`', Plans => '3' } );
    my $text = AAPP::Tests::read_text($file);
    $self->true_or_die( index( $text, "| `v0.9.0` | 2026-10-19 | [`v0.9.0 Ledger`](../release/v0.9.0/000-archive-ledger.md) | 105 | 156 | `9319ea3` | Release milestone v0.9.0 |\n| `v1.0.0` |  |  | 3 |  |  |  |\n\n## ⚡" ) >= 0, 'append to a table in the middle: at its end, missing cells empty', $text );
    my ($p113) = AAPP::Ledger::find( $file, '⚡ Current Unreleased Cycle', 'Plan ID', 'P-113' );
    $self->lib_call( 'ledger', 'replace', $file, '⚡ Current Unreleased Cycle', $p113, { 'Verification Commit' => '`fff0000`' } );
    $self->true_or_die( index( AAPP::Tests::read_text($file), '| 2026-10-19 | `P-113` | [`P113-slim-the-test-suites.md`](P113-slim-the-test-suites.md) | None | `fff0000` | Slim The Test Suites |' ) >= 0, 'replace: the cell given, the others kept' );
    my ($p127) = AAPP::Ledger::find( $file, '⚡ Current Unreleased Cycle', 'Plan ID', 'P-127' );
    $self->lib_call( 'ledger', 'remove', $file, '⚡ Current Unreleased Cycle', $p127 );
    $self->eq_or_die( join( ' ', map { $_->{'Plan ID'} } AAPP::Ledger::rows( $file, '⚡ Current Unreleased Cycle' ) ), '`P-113` `P-167`', 'remove: the row is gone, the others in order' );
    $self->match_or_die( died( sub { $self->lib_call( 'ledger', 'remove', $file, '⚡ Current Unreleased Cycle', $p127 ) } ), qr/AAPP: no such row/, 'a row no longer there: refused' );
    $self->match_or_die( died( sub { $self->lib_call( 'ledger', 'append', $file, '⚡ Current Unreleased Cycle', { Nope => 1 } ) } ), qr/AAPP: the table has no column 'Nope'/, 'a cell naming no column: refused' );
    $self->eq_or_die( scalar( AAPP::Tests::lock_lines('ledgers') ), 0, 'every lease released' );
    return 1;
}

sub test_column_add
{
    my ($self) = @_;
    my ($file) = project_ledger( $self, 'archive' );
    my $before = AAPP::Tests::read_text($file);
    $self->eq_or_die( $self->lib_call( 'ledger', 'column_add', $file, '🏷️ Shipped Releases', 'Branch' )->{ret}[0], RETURN_OK, 'column_add to a table in the middle' );
    my $want = $before =~ s/(\| Impact Summary \|)\n/$1 Branch |\n/r =~ s/(\| :--- \| :--- \|)\n(\| `v0\.9\.0`)/$1 :--- |\n$2/r =~ s/(Release milestone v0\.9\.0 \|)\n/$1  |\n/r;
    $self->eq_or_die( AAPP::Tests::read_text($file), $want, 'header, separator and every row get the column; the other lines byte for byte' );
    $self->lib_call( 'ledger', 'append', $file, '🏷️ Shipped Releases', { Release => '`v1.0.0`', Branch => 'release/1' } );
    $self->eq_or_die( join( ' ', map { "$_->{Release}=$_->{Branch}" } AAPP::Ledger::rows( $file, '🏷️ Shipped Releases' ) ), '`v0.9.0`= `v1.0.0`=release/1', 'an append fills the new column' );
    $self->match_or_die( died( sub { $self->lib_call( 'ledger', 'column_add', $file, '🏷️ Shipped Releases', 'Branch' ) } ), qr/AAPP: the table in .* has a column 'Branch' already/, 'a column the table has: refused' );
    $self->eq_or_die( scalar( AAPP::Tests::lock_lines('ledgers') ), 0, 'every lease released' );
    return 1;
}

sub test_list_sections
{
    my ($self) = @_;
    my ( $file, $queue ) = project_ledger( $self, 'plans_queue', 'issues_queue' );
    $self->eq_or_die( join( '|', AAPP::Ledger::lines( $file, 'Normal' ) ), '- `P-12` text|- `P-14` text', 'lines: the section\'s list lines in order' );
    $self->eq_or_die( scalar( AAPP::Ledger::lines( $file, 'Low' ) ), 0, 'an empty section' );
    $self->lib_call( 'ledger', 'line_add', $file, 'Normal', '- `P-15` text' );
    $self->lib_call( 'ledger', 'line_add', $file, 'Normal', '- `P-13` text', sub { $_[0] =~ /P-14/ } );
    $self->lib_call( 'ledger', 'line_add', $file, 'Low', '- `P-20` text' );
    $self->eq_or_die( join( '|', AAPP::Ledger::lines( $file, 'Normal' ) ), '- `P-12` text|- `P-13` text|- `P-14` text|- `P-15` text', 'line_add: at the end, or before the line matched' );
    $self->true_or_die( index( AAPP::Tests::read_text($file), "### Low\n- `P-20` text\n" ) >= 0, 'line_add into an empty section: under its heading' );
    $self->lib_call( 'ledger', 'line_replace', $file, 'Normal', sub { $_[0] =~ /P-13/ }, '- `P-13` moved' );
    $self->lib_call( 'ledger', 'line_remove',  $file, 'Normal', sub { $_[0] =~ /P-12/ } );
    $self->eq_or_die( join( '|', AAPP::Ledger::lines( $file, 'Normal' ) ), '- `P-13` moved|- `P-14` text|- `P-15` text', 'line_replace and line_remove: the line matched' );
    $self->match_or_die( died( sub { $self->lib_call( 'ledger', 'line_remove', $file, 'Normal', sub {0} ) } ), qr/AAPP: no matching line under 'Normal'/, 'no line matched: refused' );
    $self->match_or_die( died( sub { $self->lib_call( 'ledger', 'line_add', $file, 'Later', '- x' ) } ), qr/AAPP: no heading 'Later'/, 'a missing heading: refused' );
    $self->eq_or_die( join( '|', AAPP::Ledger::lines( $queue, 'Normal' ) ), '- [ ] #310 -> done archives a plan (queued 2026-12-20)', 'the issue queue\'s level read alike' );
    return 1;
}

sub test_headings_match_by_name
{
    my ($self) = @_;
    project_ledger( $self, 'plans_queue' );
    my $file = '.plans/by-name.md';
    AAPP::Tests::write_text( $file, "# Queue\n\n## 🧱 Plan Blockers\n- a\n\n## 📋 Queued\n### 🟥 Urgent\n- b\n### Normal\n- c\n\n## 🏷️ Shipped Releases\n| Release | Plans |\n| :--- | :--- |\n| `v1` | 2 |\n" );
    $self->eq_or_die( join( '|', AAPP::Ledger::lines( $file, 'Plan Blockers' ) ), '- a', 'a name without its emoji finds the heading that has one' );
    $self->eq_or_die( join( '|', AAPP::Ledger::lines( $file, '🔺 Urgent' ) ), '- b', 'another emoji on the heading: the same section' );
    $self->eq_or_die( join( '|', AAPP::Ledger::lines( $file, '🔹 Normal' ) ), '- c', 'an emoji asked for, none on the heading: the same section' );
    $self->eq_or_die( scalar( AAPP::Ledger::rows( $file, 'Shipped Releases' ) ), 1, 'tables found by name alike' );
    my $r = $self->lib_call( 'ledger', 'line_add', $file, '🔺 Urgent', '- d' );
    $self->eq_or_die( $r->{ret}[0], RETURN_OK, 'line_add by name: ' . ( $r->{ret}[1] // '' ) );
    $self->true_or_die( index( AAPP::Tests::read_text($file), "### 🟥 Urgent\n- b\n- d\n" ) >= 0, 'a write keeps the heading as the file has it' );
    $self->match_or_die( died( sub { AAPP::Ledger::lines( $file, 'Urgen' ) } ), qr/AAPP: no heading 'Urgen'/, 'the name matches whole' );
    return 1;
}

sub test_write_reads_fresh
{
    my ($self) = @_;
    my ($file) = project_ledger( $self, 'issues_archive' );
    AAPP::Tests::write_text( $file, AAPP::Tests::read_text($file) =~ s/the guard reads bytes/edited meanwhile/r );
    $self->lib_call( 'ledger', 'append', $file, undef, { '#' => '#314' } );
    my $text = AAPP::Tests::read_text($file);
    $self->true_or_die( index( $text, 'edited meanwhile' ) >= 0 && index( $text, '| #314 |' ) >= 0, 'the write applies to the file as it is now', $text );
    my $r = $self->kit_run( ledger_code("AAPP::Ledger::append('$file', undef, { '#' => '#315' }); AAPP::Ledger::append('$file', undef, { '#' => '#316' }); AAPP::Lease::lease_release(AAPP::Lease::lease_files());") );
    $text = AAPP::Tests::read_text($file);
    $self->true_or_die( index( $text, "| #315 |" ) >= 0 && index( $text, "| #316 |" ) >= 0, 'a second write in one command reads the first one\'s result', $r->{all} . $text );
    return 1;
}

sub test_rewrite_whole_file
{
    my ($self) = @_;
    my ($file) = project_ledger( $self, 'issues_queue' );
    AAPP::Tests::write_text( $file, AAPP::Tests::read_text($file) . "edited meanwhile\n" );
    my $up = sub { my ($lines) = @_; require AAPP::Lease; return [ ( map { s/#310/#410/gr } @{$lines} ), 'leased: ' . ( AAPP::Lease::lease_of($file) ? 1 : 0 ) ] };
    $self->eq_or_die( $self->lib_call( 'ledger', 'rewrite', $file, $up )->{ret}[0], RETURN_OK, 'rewrite writes' );
    my $text = AAPP::Tests::read_text($file);
    $self->true_or_die( index( $text, '#410' ) >= 0 && index( $text, '#310' ) < 0 && index( $text, "edited meanwhile\n" ) >= 0, 'the change applies to the file as it is now', $text );
    $self->match_or_die( $text, qr/^leased: 1$/m, 'under the file\'s lease in ledgers' );
    $self->lib_call( 'ledger', 'rewrite', $file, sub {return} );
    $self->eq_or_die( AAPP::Tests::read_text($file), $text, 'a change that returns nothing writes nothing' );
    $self->eq_or_die( scalar( AAPP::Tests::lock_lines('ledgers') ), 0, 'every lease released' );
    return 1;
}

sub test_command_without_commit_restores
{
    my ($self) = @_;
    my ($file) = project_ledger( $self, 'issues_archive' );
    my $before = AAPP::Tests::read_text($file);
    my $r      = $self->kit_run( ledger_code("AAPP::Ledger::append('$file', undef, { '#' => '#314' }); die \"boom\\n\";") );
    $self->true_or_die( $r->{exit} != 0, 'the command dies after its write', $r->{all} );
    $self->eq_or_die( AAPP::Tests::read_text($file), $before, 'the ledger is as before the command' );
    $self->eq_or_die( scalar( AAPP::Tests::lock_lines('ledgers') ), 0, 'and its lease released' );
    $r = $self->kit_run( ledger_code( "(AAPP::Ledger::append('$file', undef, { '#' => '#314' }))[0] == RETURN_OK or exit 3; " . AAPP::Tests::plans_commit_code( 'test: ledger row', 'issues_archive.md' ) ) );
    $self->eq_or_die( $r->{exit}, 0, 'a command that commits keeps its row', $r->{all} );
    $self->true_or_die( index( AAPP::Tests::read_text($file), '| #314 |' ) >= 0 && !scalar( AAPP::Tests::lock_lines('ledgers') ), 'and the commit releases the lease' );
    return 1;
}

sub test_held_ledger_refused_after_wait
{
    my ($self) = @_;
    my ($file) = project_ledger( $self, 'issues_archive' );
    my $ready  = "$self->{scratch}/ledger-ready-$$";
    my $holder = $self->kit_start( "(AAPP::Lease::lease('ledgers', '$file'))[0] == RETURN_OK or die \"no lease\\n\"; open(my \$f, '>', '$ready'); close(\$f); sleep 4;", $ready );
    my $r      = $self->lib_call( { config => { 'aapp.lockWait' => '1' } }, 'ledger', 'append', $file, undef, { '#' => '#314' } );
    waitpid( $holder, 0 );
    $self->eq_or_die( $r->{ret}[0], RETURN_FAIL, 'the write is refused after the wait' );
    $self->match_or_die( $r->{ret}[1], qr/is held by PID [0-9]+/, 'naming the holder', $r->{ret}[1] );
    $self->true_or_die( index( AAPP::Tests::read_text($file), '#314' ) < 0, 'nothing written' );
    return 1;
}

AAPP::Tests::run_file(__FILE__) unless caller;

1;
