package AAPP::Runner::Plan::Unblock;

use strict;
use warnings;
use utf8;
use 5.026;

use File::Basename ();
use AAPP::Constants qw(RETURN_OK RETURN_FAIL RETURN_NOT_FOUND);
use AAPP::Issue  ();
use AAPP::Logger ();
use AAPP::Plan   ();
use AAPP::Runner ();
use AAPP::Runner::Plan ();
use AAPP::State  ();
use AAPP::Util   ();

# 'unblock <id> <num>': an issue's id without the '#', a number or a tracker's key (101, PROJ-101).
our %SPEC = (
    verb    => 'plan unblock',
    targets => [ $AAPP::Runner::Plan::PLAN, $AAPP::Runner::Plan::ISSUE ],
    texts   => 0,
);

# Usage     : AAPP::Runner::Plan::Unblock->run($id, $num)
# Purpose   : 'aapp plan unblock': the manual unblock, for a fix that reached the plan's parent as another
#             commit (a squash, a cherry-pick, a rebase) the kit does not recognise. An open issue is refused.
# Returns   : The result: plan_id, issue, commit, blocked_on (what still blocks it); a refusal on error.
sub run
{
    my ( $class, @args ) = @_;
    my ( $rc, $parsed ) = AAPP::Util::args_read( \%SPEC, @args );
    if ( $rc != RETURN_OK ) {
        return AAPP::Runner::refusal($parsed);
    }
    my %data;
    return AAPP::Runner::Plan::outcome( sub { return unblock( @{ $parsed->{targets} }, \%data ) }, 'The plan was not unblocked.', sub { return \%data } );
}

# Usage     : my $rc = unblock($id, $num, \%data)
# Purpose   : The checks, the Blocked On line and its commit; %data gets plan_id, issue, commit, blocked_on.
# Returns   : RETURN_OK; RETURN_FAIL after an [ ERROR ] line.
sub unblock
{
    my ( $query, $raw, $data ) = @_;
    my $num = AAPP::State::issue_id_body($raw);
    my $pf  = AAPP::Plan::plan_file( $query, 'unblock' );
    if ( !defined $pf ) {
        return RETURN_FAIL;
    }
    my $pid  = AAPP::Plan::id_of($pf);
    my $rel  = 'current/' . File::Basename::basename($pf);
    my %edit = ( kind => 'unblocked', sub => 'unblocked', pid => $pid, args => [ 'unblocked', $raw ] );
    if ( AAPP::Plan::edit_event( 'pre-refine', \%edit ) != RETURN_OK ) {
        return RETURN_FAIL;
    }
    if ( defined AAPP::State::ledger_row($num) ) {
        AAPP::Logger::print_msg( 'ERROR', "[Plan] #$num is still open; a plan is unblocked once its issue is closed ('aapp issue close $num')." );
        return RETURN_FAIL;
    }
    my $rc = AAPP::Issue::plan_unblock( $pf, $num );
    if ( $rc == RETURN_NOT_FOUND ) {
        AAPP::Logger::print_msg( 'ERROR', "[Plan] $pid is not blocked on #$num." );
        return RETURN_FAIL;
    }
    if ( $rc != RETURN_OK ) {
        AAPP::Logger::print_msg( 'ERROR', "[Plan] Could not update $rel." );
        return RETURN_FAIL;
    }
    AAPP::State::forget($pf);
    my ( $ok, $sha ) = AAPP::Plan::edit_commit( "plan(unblock): $pid from #$num", \%edit, $rel );
    if ( $ok != RETURN_OK ) {
        return RETURN_FAIL;
    }
    AAPP::Logger::print_msg( 'NOTICE', "📝 [Plan] $pid committed ($sha): unblocked from #$num" );
    my $still = AAPP::State::plan_field( $pf, 'Blocked On' );
    AAPP::Plan::say_line("   Still blocked: $still") if defined $still;
    %{$data} = ( plan_id => $pid, issue => "#$num", commit => $sha, blocked_on => $still // '' );
    return RETURN_OK;
}

1;
