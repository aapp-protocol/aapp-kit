package AAPP::Runner::Plan::Unblock;

use strict;
use warnings;
use utf8;
use 5.026;

use File::Basename ();
use AAPP::Constants qw(RETURN_OK RETURN_FAIL RETURN_NOT_FOUND);
use AAPP::Doc::Head ();
use AAPP::Issue  ();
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
    my ( $u_rc, $message ) = unblock( @{ $parsed->{targets} }, \%data );
    if ( $u_rc != RETURN_OK ) {
        return AAPP::Runner::refusal( $message, $u_rc );
    }
    return AAPP::Runner::Plan::result( $message, \%data );
}

# Usage     : my ( $rc, $message ) = unblock($id, $num, \%data)
# Purpose   : The checks, the Blocked On line and its commit; %data gets plan_id, issue, commit, blocked_on.
# Returns   : (RETURN_OK, message), or (RETURN_FAIL, message).
sub unblock
{
    my ( $query, $raw, $data ) = @_;
    my ( $b_rc, $num ) = AAPP::IssueId::issue_id_body($raw);
    if ( $b_rc != RETURN_OK ) {
        return ( RETURN_FAIL, $num );
    }
    my ( $p_rc, $pf ) = AAPP::Plan::plan_file( $query, 'unblock' );
    if ( $p_rc != RETURN_OK ) {
        return ( RETURN_FAIL, $pf );
    }
    my $pid  = AAPP::Plan::id_of($pf);
    my $rel  = 'current/' . File::Basename::basename($pf);
    my %edit = ( kind => 'unblocked', sub => 'unblocked', pid => $pid, args => [ 'unblocked', $raw ] );
    my ( $e_rc, $e_why ) = AAPP::Plan::edit_event( 'pre-refine', \%edit );
    if ( $e_rc != RETURN_OK ) {
        return ( RETURN_FAIL, $e_why );
    }
    if ( defined AAPP::Issue::issue_row($num) ) {
        return ( RETURN_FAIL, "#$num is still open; a plan is unblocked once its issue is closed ('aapp issue close $num')." );
    }
    my ( $rc, $why ) = AAPP::Issue::plan_unblock( $pf, $num );
    if ( $rc == RETURN_NOT_FOUND ) {
        return ( RETURN_FAIL, "$pid is not blocked on #$num." );
    }
    if ( $rc != RETURN_OK ) {
        return ( RETURN_FAIL, "Could not update $rel.\n   $why" );
    }
    AAPP::Util::forget($pf);
    my ( $ok, $sha ) = AAPP::Plan::edit_commit( "plan(unblock): $pid from #$num", \%edit, $rel );
    if ( $ok != RETURN_OK ) {
        return ( RETURN_FAIL, $sha );
    }
    my $still = AAPP::Doc::Head->plan_doc($pf)->header('Blocked On');
    %{$data} = ( plan_id => $pid, issue => "#$num", commit => $sha, blocked_on => $still // '' );
    return ( RETURN_OK, "$pid committed ($sha): unblocked from #$num" . ( defined $still ? "\n   Still blocked: $still" : '' ) );
}

1;
