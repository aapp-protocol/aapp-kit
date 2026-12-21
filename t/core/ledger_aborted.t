package AAPP::T::Core::LedgerAborted;

use strict;
use warnings;
use utf8;
use 5.026;

use AAPP::Constants qw(RETURN_OK);
use AAPP::Ledger::Aborted ();
use AAPP::Tests ();

# Each test_<name> sub is described by its line in lib/docs/core/ledger_aborted.md. Run alone:
# prove -l t/core/ledger_aborted.t
# The fixture copies rows of the kit's own aborted ledger (written by today's abort), oldest first, with
# the Target Issue header (P-168 §2.2a); literal expectations on purpose.

our $ABORTED = <<'END';
# 🗑️ Aborted Plans Ledger

Append-only ledger of plans abandoned with `aapp plan abort`.

| Date Aborted | Plan ID | Plan File | Target Issue | Reason | Commits |
| :--- | :--- | :--- | :--- | :--- | :--- |
| 2026-10-13 | `P-70` | [`P70-help.md`](P70-help.md) | None | drafted by mistake (#120) | none |
| 2026-10-24 | `P-124` | [`P124-perl-lifecycle-verb-test-modules.md`](P124-perl-lifecycle-verb-test-modules.md) | none | redraft after the port: tests against Perl functions | `7a1b6c1`, `0116f30`, `0d653b1` |
| 2026-10-28 | `P-140` | [`P140-noun-first-plan-commands.md`](P140-noun-first-plan-commands.md) | None | Absorbed into group P-111 | none |
| 2026-10-28 | `P-141` | [`P141-noun-first-plan-commands-amendments.md`](P141-noun-first-plan-commands-amendments.md) | None | Group P-140 aborted: Absorbed into group P-111 | none |
| 2026-11-19 | `P-178` | [`P178-plans-write-lock.md`](P178-plans-write-lock.md) | #251 | Lock first for plan documents only; #251 waits for the ledger plans (P-166) | none |
END

# The row today's abort wrote for P-144 (real).
our $P144 = '| 2026-10-28 | `P-144` | [`P144-issue-ledger-words.md`](P144-issue-ledger-words.md) | none | Group P-140 aborted: Absorbed into group P-111 | none |';

# Usage     : my $file = scratch_aborted($self [, $text])
# Purpose   : An aborted ledger in the test's scratch folder, for reads.
# Returns   : Its path.
sub scratch_aborted
{
    my ( $self, $text ) = @_;
    my $file = "$self->{scratch}/aborted.md";
    AAPP::Tests::write_text( $file, $text // $ABORTED );
    return $file;
}

# Usage     : my $file = project_aborted($self)
# Purpose   : An initialised project (hooks off) whose .plans holds the aborted ledger fixture, committed.
# Returns   : Its path, relative to the project.
sub project_aborted
{
    my ($self) = @_;
    $self->init_project();
    $self->hookless();
    $self->hookless('.plans');
    my $file = '.plans/aborted/000-aborted-ledger.md';
    AAPP::Tests::write_text( $file, $ABORTED );
    $self->ok_cmd( 'git', '-C', '.plans', 'add', 'aborted' );
    $self->ok_cmd( 'git', '-C', '.plans', 'commit', '-qm', 'test: aborted ledger' );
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
# Purpose   : A hash of cells as one comparable line (a list value joined).
# Returns   : The text.
sub cells_text
{
    my ($cells) = @_;
    return join( ' ; ', map { "$_=" . ( ref $cells->{$_} ? join( ',', @{ $cells->{$_} } ) : $cells->{$_} ) } sort keys %{$cells} );
}

sub test_rows
{
    my ($self) = @_;
    my $file = scratch_aborted($self);
    my @rows = AAPP::Ledger::Aborted::plans($file);
    $self->eq_or_die( join( ' ', map { $_->{plan_id} } @rows ), 'P-70 P-124 P-140 P-141 P-178', 'the rows in file order' );
    $self->eq_or_die( cells_text( $rows[1] ), 'commits=7a1b6c1,0116f30,0d653b1 ; date=2026-10-24 ; file=P124-perl-lifecycle-verb-test-modules.md ; link=P124-perl-lifecycle-verb-test-modules.md ; plan_id=P-124 ; reason=redraft after the port: tests against Perl functions ; target_issue=none', 'a row with commits parsed into its fields' );
    $self->eq_or_die( scalar( @{ $rows[0]{commits} } ), 0, '"none" is no commit' );
    $self->eq_or_die( $rows[4]{target_issue}, '#251', 'an issue target' );
    foreach my $row ( AAPP::Ledger::rows($file) ) {
        $self->eq_or_die( cells_text( AAPP::Ledger::Aborted::row_render( AAPP::Ledger::Aborted::row_parse($row) ) ), cells_text($row), 'render gives back the cells parse read' );
    }
    $self->eq_or_die( join( "\n", AAPP::Ledger::Aborted::table() ), "| Date Aborted | Plan ID | Plan File | Target Issue | Reason | Commits |\n| :--- | :--- | :--- | :--- | :--- | :--- |", 'a new table' );
    $self->match_or_die( died( sub { AAPP::Ledger::Aborted::plans( scratch_aborted( $self, $ABORTED =~ s/\| Target Issue \|/| Target Issue \/ Milestone |/r ) ) } ), qr/^AAPP: the table has no column 'Target Issue'/, 'a table without a column the row needs: refused, the column named' );
    return 1;
}

sub test_lookups
{
    my ($self) = @_;
    my $file = scratch_aborted($self);
    $self->eq_or_die( AAPP::Ledger::Aborted::find_by_id( $file, 'P-140' )->{file}, 'P140-noun-first-plan-commands.md', 'find_by_id' );
    $self->eq_or_die( AAPP::Ledger::Aborted::find_by_id( $file, 'P-999' ) // 'undef', 'undef', 'find_by_id: no row' );
    $self->eq_or_die( join( ' ', map { $_->{plan_id} } AAPP::Ledger::Aborted::find_by_slug( $file, 'P140-noun-first-plan-commands' ) ), 'P-140', 'find_by_slug: the exact stem' );
    $self->eq_or_die( join( ' ', map { $_->{plan_id} } AAPP::Ledger::Aborted::find_by_slug( $file, 'noun-first' ) ), 'P-140 P-141', 'find_by_slug: else every stem holding it' );
    return 1;
}

sub test_writes
{
    my ($self) = @_;
    my $file   = project_aborted($self);
    my $before = AAPP::Tests::read_text($file);
    $self->eq_or_die( $self->lib_call( 'ledger_aborted', 'add', $file, { date => '2026-12-21', plan_id => 'P-200', file => 'P200-x.md', target_issue => '#12', reason => 'a | b', commits => [ 'abc1234', 'def5678' ] } )->{ret}[0], RETURN_OK, 'add' );
    $self->eq_or_die( AAPP::Tests::read_text($file), $before . "| 2026-12-21 | `P-200` | [`P200-x.md`](P200-x.md) | #12 | a \\| b | `abc1234`, `def5678` |\n", 'one row at the end, the pipe escaped' );
    $self->lib_call( 'ledger_aborted', 'drop', $file, 'P140-noun-first-plan-commands.md' );
    $self->eq_or_die( join( ' ', map { $_->{plan_id} } AAPP::Ledger::Aborted::plans($file) ), 'P-70 P-124 P-141 P-178 P-200', 'drop takes out the row linking the file' );
    $self->match_or_die( died( sub { $self->lib_call( 'ledger_aborted', 'drop', $file, 'P140-noun-first-plan-commands.md' ) } ), qr/AAPP: no row of P140-noun-first-plan-commands.md/, 'a file no row links: refused' );
    $self->eq_or_die( scalar( AAPP::Tests::lock_lines('ledgers') ), 0, 'every lease released' );
    return 1;
}

sub test_matches_todays_code
{
    my ($self) = @_;
    project_aborted($self);
    my ( $old_file, $new_file ) = map {".plans/aborted/$_.md"} qw(eqa eqb);
    AAPP::Tests::write_text( $_, $ABORTED ) for $old_file, $new_file;
    $self->perl_call( {}, 'AAPP::Plan', 'archive_ledger_add', $old_file, $P144 );
    my ($p144) = grep { $_->{'Plan ID'} eq '`P-144`' } AAPP::Ledger::rows( scratch_aborted( $self, $ABORTED . "$P144\n" ) );
    $self->lib_call( 'ledger_aborted', 'add', $new_file, AAPP::Ledger::Aborted::row_parse($p144) );
    $self->eq_or_die( AAPP::Tests::read_text($new_file), AAPP::Tests::read_text($old_file), 'add writes the row abort wrote, where archive_ledger_add puts it' );
    $self->perl_call( {}, 'AAPP::Plan', '_aborted_ledger_drop', $old_file, 'P-124' );
    $self->lib_call( 'ledger_aborted', 'drop', $new_file, 'P124-perl-lifecycle-verb-test-modules.md' );
    $self->eq_or_die( AAPP::Tests::read_text($new_file), AAPP::Tests::read_text($old_file), 'drop drops the row _aborted_ledger_drop drops' );
    return 1;
}

AAPP::Tests::run_file(__FILE__) unless caller;

1;
