package AAPP::T::Core::LedgerArchive;

use strict;
use warnings;
use utf8;
use 5.026;

use File::Path ();
use AAPP::Constants qw(RETURN_OK);
use AAPP::Ledger::Archive ();
use AAPP::Tests ();

# Each test_<name> sub is described by its line in lib/docs/core/ledger_archive.md. Run alone:
# prove -l t/core/ledger_archive.t
# The fixtures copy rows of the kit's own archive and release ledgers (written by today's done and
# release), with the Target Issue header (P-168 §2.2a); literal expectations on purpose.

our $ARCHIVE = <<'END';
# 🏛️ Archival Ledger (Master Release Index)

## 🏷️ Shipped Releases
| Release | Release Date | Tag Ledger | Plans | Issues | Verification Commit | Impact Summary |
| :--- | :--- | :--- | :---: | :---: | :--- | :--- |
| `v0.9.0` | 2026-10-19 | [`v0.9.0 Ledger`](../release/v0.9.0/000-archive-ledger.md) | 105 | 156 | `9319ea3` | Release milestone v0.9.0 |

## ⚡ Current Unreleased Cycle
| Date Completed | Plan ID | Plan File | Target Issue | Verification Commit | Impact Summary (Repo-Relative) |
| :--- | :--- | :--- | :--- | :--- | :--- |
| 2026-10-19 | `P-113` | [`P113-slim-the-test-suites.md`](P113-slim-the-test-suites.md) | None | `6cd81b1` | Slim The Test Suites |
| 2026-10-20 | `P-127` | [`P127-perl-foundation.md`](P127-perl-foundation.md) | None | `8e51e53` | Perl Foundation |
| 2026-10-25 | `P-132` | [`P132-layered-configuration.md`](P132-layered-configuration.md) | Group P-111 (Perl port) | `9ad7108` | Layered Configuration |
| 2026-12-20 | `P-227` | [`P227-plan-document-header-module.md`](P227-plan-document-header-module.md) | none | `4f74a7f1` | Plan Document Header Module (tdd (11/11)) |
| 2026-12-20 | `P-175` | [`P175-group-docs-removals-and-overlap.md`](P175-group-docs-removals-and-overlap.md) | #248 | `717c4f8b` | Group Docs Removals And Overlap (tdd (47/47)) |
END

our $RELEASE = <<'END';
# 🏛️ Archival Ledger (v0.9.0)

Verified, shipped, and archived architecture blueprints for milestone `v0.9.0`.

| Date Completed | Plan ID | Plan File | Target Issue | Verification Commit | Impact Summary (Repo-Relative) |
| :--- | :--- | :--- | :--- | :--- | :--- |
| 2026-10-16 | `P-100` | [`P100-json-errors-and-warnings.md`](plans/P100-json-errors-and-warnings.md) | none | `c388e16` | JSON Errors And Warnings |
| 2026-10-16 | `P-101` | [`P101-group-amendments-member.md`](plans/P101-group-amendments-member.md) | none | `913c44b` | Group Amendments Member |
END

# The row today's done wrote for P-167 (real).
our $P167 = '| 2026-12-21 | `P-167` | [`P167-ledger-line-base.md`](P167-ledger-line-base.md) | none | `303f8008` | Ledger Line Base |';

# Usage     : my $file = scratch_plans($self, 'name' [, archive => $text] [, release => $text])
# Purpose   : A plans root in the test's scratch folder holding an archive ledger and a v0.9.0 release
#             ledger, for reads.
# Returns   : The plans root.
sub scratch_plans
{
    my ( $self, $name, %text ) = @_;
    my $plans = "$self->{scratch}/$name";
    File::Path::make_path( "$plans/done", "$plans/release/v0.9.0" );
    AAPP::Tests::write_text( "$plans/done/000-archive-ledger.md",           $text{archive} // $ARCHIVE );
    AAPP::Tests::write_text( "$plans/release/v0.9.0/000-archive-ledger.md", $text{release} // $RELEASE );
    return $plans;
}

# Usage     : my ( $archive, $release ) = project_plans($self)
# Purpose   : An initialised project (hooks off) whose .plans holds the fixtures, committed.
# Returns   : The two ledger paths, relative to the project.
sub project_plans
{
    my ($self) = @_;
    $self->init_project();
    $self->hookless();
    $self->hookless('.plans');
    my @files = ( '.plans/done/000-archive-ledger.md', '.plans/release/v0.9.0/000-archive-ledger.md' );
    File::Path::make_path('.plans/release/v0.9.0');
    AAPP::Tests::write_text( $files[0], $ARCHIVE );
    AAPP::Tests::write_text( $files[1], $RELEASE );
    $self->ok_cmd( 'git', '-C', '.plans', 'add', 'done', 'release' );
    $self->ok_cmd( 'git', '-C', '.plans', 'commit', '-qm', 'test: ledgers' );
    return @files;
}

# Usage     : my $file = copy_ledger($self, 'eqa', $text)
# Purpose   : An archive ledger copy under .plans/<dir>/done/ (untracked), for one side of a comparison.
# Returns   : Its path.
sub copy_ledger
{
    my ( $self, $dir, $text ) = @_;
    File::Path::make_path(".plans/$dir/done");
    my $file = ".plans/$dir/done/000-archive-ledger.md";
    AAPP::Tests::write_text( $file, $text );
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

# Usage     : my $text = cells_text($cells)
# Purpose   : A hash of cells as one comparable line.
# Returns   : The text.
sub cells_text
{
    my ($cells) = @_;
    return join( ' ; ', map {"$_=$cells->{$_}"} sort keys %{$cells} );
}

sub test_plan_rows
{
    my ($self) = @_;
    my $plans = scratch_plans( $self, 'p' );
    my @rows  = AAPP::Ledger::Archive::plans("$plans/done/000-archive-ledger.md");
    $self->eq_or_die( join( ' ', map { $_->{plan_id} } @rows ), 'P-113 P-127 P-132 P-227 P-175', 'the plan rows of Current Unreleased Cycle, in file order' );
    my $p132 = $rows[2];
    $self->eq_or_die( cells_text($p132), 'commit=9ad7108 ; date=2026-10-25 ; file=P132-layered-configuration.md ; link=P132-layered-configuration.md ; plan_id=P-132 ; summary=Layered Configuration ; target_issue=Group P-111 (Perl port)', 'a plan row parsed into its fields' );
    $self->eq_or_die( $rows[3]{summary}, 'Plan Document Header Module (tdd (11/11))', 'a summary with its badge' );
    my ($r100) = AAPP::Ledger::Archive::plans("$plans/release/v0.9.0/000-archive-ledger.md");
    $self->eq_or_die( "$r100->{file} $r100->{link}", 'P100-json-errors-and-warnings.md plans/P100-json-errors-and-warnings.md', 'a release ledger\'s only table; its link into plans/' );
    foreach my $file ( "$plans/done/000-archive-ledger.md", "$plans/release/v0.9.0/000-archive-ledger.md" ) {
        my $heading = $file =~ m{/done/} ? $AAPP::Ledger::Archive::UNRELEASED : undef;
        foreach my $row ( AAPP::Ledger::rows( $file, $heading ) ) {
            $self->eq_or_die( cells_text( AAPP::Ledger::Archive::plan_row_render( AAPP::Ledger::Archive::plan_row_parse($row) ) ), cells_text($row), 'render gives back the cells parse read' );
        }
    }
    my ($raw) = AAPP::Ledger::rows( "$plans/done/000-archive-ledger.md", $AAPP::Ledger::Archive::UNRELEASED );
    my $piped = AAPP::Ledger::Archive::plan_row_parse( { %{$raw}, 'Impact Summary (Repo-Relative)' => 'a \| b' } );
    $self->eq_or_die( $piped->{summary}, 'a | b', 'an escaped pipe is a pipe in the field' );
    $self->eq_or_die( AAPP::Ledger::Archive::plan_row_render( { date => 'd', plan_id => 'P-1', file => 'P1-x.md', target_issue => 'none', commit => 'abc', summary => 's' } )->{'Plan File'}, '[`P1-x.md`](P1-x.md)', 'the link is the file name unless given' );
    return 1;
}

sub test_release_rows
{
    my ($self) = @_;
    my $plans = scratch_plans( $self, 'r' );
    my ($row) = AAPP::Ledger::rows( "$plans/done/000-archive-ledger.md", $AAPP::Ledger::Archive::SHIPPED );
    my $rel = AAPP::Ledger::Archive::release_row_parse($row);
    $self->eq_or_die( cells_text($rel), 'commit=9319ea3 ; date=2026-10-19 ; issues=156 ; ledger=../release/v0.9.0/000-archive-ledger.md ; plans=105 ; summary=Release milestone v0.9.0 ; tag=v0.9.0', 'a release row parsed into its fields' );
    my %given = %{$rel};
    delete $given{summary};
    $self->eq_or_die( cells_text( AAPP::Ledger::Archive::release_row_render( \%given ) ), cells_text($row), 'render gives back the row: the ledger link from AAPP::Paths, the summary by default' );
    return 1;
}

sub test_tables_and_refusals
{
    my ($self) = @_;
    $self->eq_or_die( join( "\n", AAPP::Ledger::Archive::plan_table() ), "| Date Completed | Plan ID | Plan File | Target Issue | Verification Commit | Impact Summary (Repo-Relative) |\n| :--- | :--- | :--- | :--- | :--- | :--- |", 'a new plan table' );
    $self->eq_or_die( join( "\n", AAPP::Ledger::Archive::release_table() ), "| Release | Release Date | Tag Ledger | Plans | Issues | Verification Commit | Impact Summary |\n| :--- | :--- | :--- | :---: | :---: | :--- | :--- |", 'a new Shipped Releases table' );
    my $plans = scratch_plans( $self, 'old', archive => $ARCHIVE =~ s/\| Target Issue \|/| Target Issue \/ Milestone |/r );
    $self->match_or_die( died( sub { AAPP::Ledger::Archive::plans("$plans/done/000-archive-ledger.md") } ), qr/^AAPP: the table has no column 'Target Issue'/, 'a table without a column a plan row needs: refused, the column named' );
    $self->match_or_die( died( sub { AAPP::Ledger::Archive::plans("$self->{scratch}/none/done/000-archive-ledger.md") } ), qr/^System: cannot read /, 'a missing ledger: System' );
    return 1;
}

sub test_lookups
{
    my ($self) = @_;
    my $two     = $ARCHIVE =~ s/(Release milestone v0\.9\.0 \|\n)/$1| `v1.0.0` | 2026-12-01 | [`v1.0.0 Ledger`](..\/release\/v1.0.0\/000-archive-ledger.md) | 3 | 4 | `abc1234` | Release milestone v1.0.0 |\n/r;
    my $plans   = scratch_plans( $self, 'l', archive => $two . "| 2026-12-21 | `P-12` | [`P12-ledger.md`](P12-ledger.md) | none | `1111111` | Twelve |\n| 2026-12-21 | `P-2` | [`P2-ledger.md`](P2-ledger.md) | none | `2222222` | Two |\n" );
    my $archive = "$plans/done/000-archive-ledger.md";
    $self->eq_or_die( AAPP::Ledger::Archive::find_by_id( $archive, 'P-127' )->{file}, 'P127-perl-foundation.md', 'find_by_id' );
    $self->eq_or_die( AAPP::Ledger::Archive::find_by_id( $archive, 'P-999' ) // 'undef', 'undef', 'find_by_id: no row' );
    $self->eq_or_die( join( ' ', map { $_->{plan_id} } AAPP::Ledger::Archive::find_by_slug( $archive, 'P2-ledger' ) ), 'P-2', 'find_by_slug: the exact stem wins over one holding it' );
    $self->eq_or_die( join( ' ', map { $_->{plan_id} } AAPP::Ledger::Archive::find_by_slug( $archive, 'P2-ledger.md' ) ), 'P-2', 'find_by_slug: a file name' );
    $self->eq_or_die( join( ' ', map { $_->{plan_id} } AAPP::Ledger::Archive::find_by_slug( $archive, 'ledger' ) ), 'P-12 P-2', 'find_by_slug: else every stem holding it, in file order' );
    $self->eq_or_die( scalar( AAPP::Ledger::Archive::find_by_slug( $archive, 'nowhere' ) ), 0, 'find_by_slug: none' );
    $self->eq_or_die( join( ' ', AAPP::Ledger::Archive::plan_ids($archive) ), 'P-113 P-127 P-132 P-227 P-175 P-12 P-2', 'plan_ids of the archive ledger' );
    $self->eq_or_die( join( ' ', AAPP::Ledger::Archive::plan_ids("$plans/release/v0.9.0/000-archive-ledger.md") ), 'P-100 P-101', 'plan_ids of a release ledger' );
    $self->eq_or_die( join( ' ', map { $_->{tag} } AAPP::Ledger::Archive::releases($archive) ), 'v1.0.0 v0.9.0', 'releases: newest first' );
    return 1;
}

sub test_writes
{
    my ($self) = @_;
    my ( $archive, $release ) = project_plans($self);
    my $before = AAPP::Tests::read_text($archive);
    my $plan   = { date => '2026-12-21', plan_id => 'P-168', file => 'P168-plan-ledgers.md', target_issue => 'none', commit => 'abc1234', summary => 'Plan Ledgers | rows' };
    $self->eq_or_die( $self->lib_call( 'ledger_archive', 'plan_add', $archive, $plan )->{ret}[0], RETURN_OK, 'plan_add' );
    $self->eq_or_die( AAPP::Tests::read_text($archive), $before . "| 2026-12-21 | `P-168` | [`P168-plan-ledgers.md`](P168-plan-ledgers.md) | none | `abc1234` | Plan Ledgers \\| rows |\n", 'one row at the end of Current Unreleased Cycle, the pipe escaped' );
    $self->lib_call( 'ledger_archive', 'plan_add', $release, { %{$plan}, link => 'plans/P168-plan-ledgers.md' } );
    $self->eq_or_die( ( AAPP::Ledger::Archive::plans($release) )[-1]{link}, 'plans/P168-plan-ledgers.md', 'plan_add to a release ledger: its only table' );
    $self->lib_call( 'ledger_archive', 'plan_commit_swap', $archive, 'P-127', '8e51e53', 'fff0000' );
    $self->eq_or_die( AAPP::Ledger::Archive::find_by_id( $archive, 'P-127' )->{commit}, 'fff0000', 'plan_commit_swap names the new commit' );
    $self->match_or_die( died( sub { $self->lib_call( 'ledger_archive', 'plan_commit_swap', $archive, 'P-127', '8e51e53', 'eee0000' ) } ), qr/AAPP: the row of P-127 in .* names commit fff0000, not 8e51e53/, 'a commit the row does not name: refused' );
    $self->match_or_die( died( sub { $self->lib_call( 'ledger_archive', 'plan_commit_swap', $archive, 'P-999', 'a', 'b' ) } ), qr/AAPP: no row of P-999/, 'an id with no row: refused' );
    $self->lib_call( 'ledger_archive', 'release_add', $archive, { tag => 'v1.0.0', date => '2026-12-22', plans => 6, issues => 2, commit => 'abc1234' } );
    $self->true_or_die( index( AAPP::Tests::read_text($archive), "Release milestone v0.9.0 |\n| `v1.0.0` | 2026-12-22 | [`v1.0.0 Ledger`](../release/v1.0.0/000-archive-ledger.md) | 6 | 2 | `abc1234` | Release milestone v1.0.0 |\n\n## ⚡" ) >= 0, 'release_add: at the end of Shipped Releases' );
    $self->eq_or_die( $self->lib_call( 'ledger_archive', 'unreleased_clear', $archive )->{ret}[0], RETURN_OK, 'unreleased_clear' );
    $self->eq_or_die( scalar( AAPP::Ledger::Archive::plans($archive) ), 0, 'Current Unreleased Cycle is empty' );
    $self->true_or_die( AAPP::Tests::read_text($archive) =~ /\| :--- \| :--- \| :--- \| :--- \| :--- \| :--- \|\n\z/, 'its table kept, the file ending with it' );
    $self->eq_or_die( scalar( AAPP::Tests::lock_lines('ledgers') ), 0, 'every lease released' );
    return 1;
}

sub test_matches_todays_code
{
    my ($self) = @_;
    project_plans($self);
    my $old_file = copy_ledger( $self, 'eqa', $ARCHIVE );
    my $new_file = copy_ledger( $self, 'eqb', $ARCHIVE );
    $self->perl_call( {}, 'AAPP::Plan', 'archive_ledger_add', $old_file, $P167 );
    my ($p167) = grep { $_->{'Plan ID'} eq '`P-167`' } AAPP::Ledger::rows( copy_ledger( $self, 'row', $ARCHIVE . "$P167\n" ), $AAPP::Ledger::Archive::UNRELEASED );
    $self->lib_call( 'ledger_archive', 'plan_add', $new_file, AAPP::Ledger::Archive::plan_row_parse($p167) );
    $self->eq_or_die( AAPP::Tests::read_text($new_file), AAPP::Tests::read_text($old_file), 'plan_add writes the row done wrote, where archive_ledger_add puts it' );
    $self->perl_call( {}, 'AAPP::Plan', 'archive_ledger_swap', $old_file, 'P-132', '9ad7108', '9ad7999' );
    $self->lib_call( 'ledger_archive', 'plan_commit_swap', $new_file, 'P-132', '9ad7108', '9ad7999' );
    $self->eq_or_die( AAPP::Tests::read_text($new_file), AAPP::Tests::read_text($old_file), 'plan_commit_swap changes the cell archive_ledger_swap changes' );
    my %r = ( tag => 'v1.0.0', day => '2026-12-22', plans_out => [ 1 .. 6 ], issues => [ 1, 2 ], head => 'abc1234', opt => { 'no-archive' => 1 } );
    my $roll = $self->perl_call( {}, 'AAPP::Runner::Release', 'roll_ledgers', { %r, plans => '.plans/eqa' } );
    $self->eq_or_die( $roll->{died} // '', '', 'roll_ledgers ran', $roll->{err} );
    $self->lib_call( 'ledger_archive', 'release_add', $new_file, { tag => 'v1.0.0', date => '2026-12-22', plans => 6, issues => 2, commit => 'abc1234' } );
    $self->lib_call( 'ledger_archive', 'unreleased_clear', $new_file );
    my @old = AAPP::Ledger::Archive::releases($old_file);
    my @new = AAPP::Ledger::Archive::releases($new_file);
    $self->eq_or_die( join( ' ', sort map { cells_text($_) } @new ), join( ' ', sort map { cells_text($_) } @old ), 'release_add writes the release row roll_ledgers writes' );
    $self->eq_or_die( join( "\n", sort split( /\n/, AAPP::Tests::read_text($new_file) ) ), join( "\n", sort split( /\n/, AAPP::Tests::read_text($old_file) ) ), 'and with unreleased_clear the same ledger, file order excepted' );
    $self->eq_or_die( join( ' ', map { $_->{tag} } @new ), 'v1.0.0 v0.9.0', 'the new release row last in the file, first in releases' );
    my $plans = scratch_plans( $self, 'ids' );
    my $seed  = $self->perl_call( {}, 'AAPP::Runner::Init', 'seed_plan_id', $plans )->{ret}[0];
    my ($max) = sort { $b <=> $a } map { s/^P-//r } map { AAPP::Ledger::Archive::plan_ids($_) } ( "$plans/done/000-archive-ledger.md", AAPP::Paths::release_ledgers($plans) );
    $self->eq_or_die( $max + 1, $seed, 'plan_ids give the ids the next-id scan of init finds' );
    return 1;
}

AAPP::Tests::run_file(__FILE__) unless caller;

1;
