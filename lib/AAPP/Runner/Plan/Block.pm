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
use AAPP::State  ();

our $USAGE = "aapp plan block <id> <num> (an issue's id without the '#': a number or a tracker's key, e.g. 101 or PROJ-101)";

# Usage     : AAPP::Runner::Plan::Block->run($id, $num)
# Purpose   : 'aapp plan block': the plan waits for an active issue: its Status becomes 🟥 BLOCKED and the
#             issue joins its '* **Blocked On:**' line (the status it had is kept there), one commit.
# Returns   : RETURN_OK (also when already blocked on it); RETURN_FAIL after an [ ERROR ] line.
sub run
{
    my ( $class, $query, $raw, @rest ) = @_;
    my $num = defined $raw && !@rest ? AAPP::Plan::silently( sub { return AAPP::State::issue_id_body($raw) } ) : undef;
    if ( !defined $num ) {
        AAPP::Logger::print_msg( 'ERROR', "[Plan] Usage: $USAGE" );
        return RETURN_FAIL;
    }
    my $pf = AAPP::Plan::plan_file( $query, 'block' );
    if ( !defined $pf ) {
        return RETURN_FAIL;
    }
    my $pid  = AAPP::Plan::id_of($pf);
    my %edit = ( kind => 'blocked', sub => 'blocked', pid => $pid, args => [ 'blocked', $raw ] );
    if ( AAPP::Plan::edit_event( 'pre-refine', \%edit ) != RETURN_OK ) {
        return RETURN_FAIL;
    }
    my $subject = "plan(refine): $pid blocked on #$num";
    if ( AAPP::Plan::check_subject( $subject, "blocked on #$num" ) != RETURN_OK ) {
        return RETURN_FAIL;
    }
    if ( !defined AAPP::State::ledger_row($num) ) {
        AAPP::Logger::print_msg( 'ERROR', "[Plan] #$num is not an active issue in ISSUES.md." );
        return RETURN_FAIL;
    }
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
    AAPP::Logger::print_msg( 'NOTICE', "📝 [Plan] $pid committed ($sha): blocked on #$num" );
    return RETURN_OK;
}

1;
