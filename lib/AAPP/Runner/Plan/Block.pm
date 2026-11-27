package AAPP::Runner::Plan::Block;

use strict;
use warnings;
use utf8;
use 5.026;

use File::Basename ();
use AAPP::Constants qw(RETURN_OK RETURN_FAIL);
use AAPP::Issue  ();
use AAPP::Logger ();
use AAPP::Plan   ();
use AAPP::Runner ();
use AAPP::Runner::Plan ();
use AAPP::State  ();
use AAPP::Util   ();

# 'block <id> <num>': an issue's id without the '#', a number or a tracker's key (101, PROJ-101).
our %SPEC = (
    verb    => 'plan block',
    targets => [ $AAPP::Runner::Plan::PLAN, $AAPP::Runner::Plan::ISSUE ],
    texts   => 0,
);

# Usage     : AAPP::Runner::Plan::Block->run($id, $num)
# Purpose   : 'aapp plan block': the plan waits for an active issue: its Status becomes 🟥 BLOCKED and the
#             issue joins its '* **Blocked On:**' line (the status it had is kept there), one commit.
# Returns   : The result: plan_id, issue, commit ('' when already blocked on it); a refusal on error.
sub run
{
    my ( $class, @args ) = @_;
    my ( $rc, $parsed ) = AAPP::Util::args_read( \%SPEC, @args );
    if ( $rc != RETURN_OK ) {
        return AAPP::Runner::refusal($parsed);
    }
    my %data;
    return AAPP::Runner::Plan::outcome( sub { return block( @{ $parsed->{targets} }, \%data ) }, 'The plan was not blocked.', sub { return \%data } );
}

# Usage     : my $rc = block($id, $num, \%data)
# Purpose   : The checks, the Blocked On line and its commit; %data gets plan_id, issue and commit.
# Returns   : RETURN_OK; RETURN_FAIL after an [ ERROR ] line.
sub block
{
    my ( $query, $raw, $data ) = @_;
    my $num = AAPP::State::issue_id_body($raw);
    my $pf  = AAPP::Plan::plan_file( $query, 'block' );
    if ( !defined $pf ) {
        return RETURN_FAIL;
    }
    my $pid  = AAPP::Plan::id_of($pf);
    my %edit = ( kind => 'blocked', sub => 'blocked', pid => $pid, args => [ 'blocked', $raw ] );
    if ( AAPP::Plan::edit_event( 'pre-refine', \%edit ) != RETURN_OK ) {
        return RETURN_FAIL;
    }
    my $subject = "plan(block): $pid on #$num";
    if ( AAPP::Plan::check_subject( $subject, "on #$num" ) != RETURN_OK ) {
        return RETURN_FAIL;
    }
    if ( !defined AAPP::State::ledger_row($num) ) {
        AAPP::Logger::print_msg( 'ERROR', "[Plan] #$num is not an active issue in ISSUES.md." );
        return RETURN_FAIL;
    }
    %{$data} = ( plan_id => $pid, issue => "#$num", commit => '' );
    my ($ids) = AAPP::Issue::blocked_on_parse( AAPP::State::plan_field( $pf, 'Blocked On' ) // '' );
    if ( grep { $_ eq "#$num" } @{$ids} ) {
        AAPP::Logger::print_msg( 'INFO', "[Plan] $pid is already blocked on #$num; nothing changed." );
        return RETURN_OK;
    }
    if ( AAPP::Issue::plan_block_on( $pf, $num ) != RETURN_OK ) {
        AAPP::Logger::print_msg( 'ERROR', '[Plan] Could not write the BLOCKED status into current/' . File::Basename::basename($pf) . '.' );
        return RETURN_FAIL;
    }
    AAPP::State::forget($pf);
    my ( $rc, $sha ) = AAPP::Plan::edit_commit( $subject, \%edit, 'current/' . File::Basename::basename($pf) );
    if ( $rc != RETURN_OK ) {
        return RETURN_FAIL;
    }
    $data->{commit} = $sha;
    AAPP::Logger::print_msg( 'NOTICE', "📝 [Plan] $pid committed ($sha): blocked on #$num" );
    return RETURN_OK;
}

1;
