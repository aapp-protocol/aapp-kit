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
use AAPP::State  ();

our $USAGE = "aapp plan unblock <id> <num> (an issue's id without the '#': a number or a tracker's key, e.g. 101 or PROJ-101)";

# Usage     : AAPP::Runner::Plan::Unblock->run($id, $num)
# Purpose   : 'aapp plan unblock': the manual unblock, for a fix that reached the plan's parent as another
#             commit (a squash, a cherry-pick, a rebase) the kit does not recognise. An open issue is refused.
# Returns   : RETURN_OK; RETURN_FAIL after an [ ERROR ] line.
sub run
{
    my ( $class, $query, $raw, @rest ) = @_;
    my $num = defined $raw && !@rest ? AAPP::Plan::silently( sub { return AAPP::State::issue_id_body($raw) } ) : undef;
    if ( !defined $num ) {
        AAPP::Logger::print_msg( 'ERROR', "[Plan] Usage: $USAGE" );
        return RETURN_FAIL;
    }
    my $pf = AAPP::Plan::plan_file( $query, 'unblock' );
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
    my ( $ok, $sha ) = AAPP::Plan::edit_commit( "plan(refine): $pid unblocked from #$num", \%edit, $rel );
    if ( $ok != RETURN_OK ) {
        return RETURN_FAIL;
    }
    AAPP::Logger::print_msg( 'NOTICE', "📝 [Plan] $pid committed ($sha): unblocked from #$num" );
    my $still = AAPP::State::plan_field( $pf, 'Blocked On' );
    AAPP::Plan::say_line("   Still blocked: $still") if defined $still;
    return RETURN_OK;
}

1;
