package AAPP::Runner::Plan::Closes;

use strict;
use warnings;
use utf8;
use 5.026;

use File::Basename ();
use AAPP::Constants qw(RETURN_OK RETURN_FAIL);
use AAPP::Logger ();
use AAPP::Plan   ();
use AAPP::State  ();

our $USAGE = "aapp plan closes add <id> <num> | closes remove <id> <num> (an issue's id without the '#')";

# Usage     : AAPP::Runner::Plan::Closes->run('add' | 'remove', $id, $num)
# Purpose   : 'aapp plan closes': adds an active issue to the plan's '* **Also Closes:**' list (its `done`
#             closes it too), or takes one off; the issue's row is not touched. One commit.
# Returns   : RETURN_OK (also when already listed); RETURN_FAIL after an [ ERROR ] line.
sub run
{
    my ( $class, $how, $query, $raw, @rest ) = @_;
    my $num = defined $raw && !@rest ? AAPP::Plan::silently( sub { return AAPP::State::issue_id_body($raw) } ) : undef;
    if ( !defined $how || ( $how ne 'add' && $how ne 'remove' ) || !defined $num ) {
        AAPP::Logger::print_msg( 'ERROR', "[Plan] Usage: $USAGE" );
        return RETURN_FAIL;
    }
    my $pf = AAPP::Plan::plan_file( $query, 'closes' );
    if ( !defined $pf ) {
        return RETURN_FAIL;
    }
    my $pid  = AAPP::Plan::id_of($pf);
    my %edit = ( kind => 'closes', sub => 'closes', pid => $pid, args => [ 'closes', $raw, $how eq 'remove' ? ('remove') : () ] );
    if ( AAPP::Plan::edit_event( 'pre-refine', \%edit ) != RETURN_OK ) {
        return RETURN_FAIL;
    }
    my @list = map { s/^#//r } AAPP::State::plan_also_closes($pf);
    my $what;
    if ( $how eq 'remove' ) {
        if ( !grep { $_ eq $num } @list ) {
            AAPP::Logger::print_msg( 'ERROR', "[Plan] $pid does not list #$num in its Also Closes." );
            return RETURN_FAIL;
        }
        @list = grep { $_ ne $num } @list;
        $what = "no longer closes #$num";
    } else {
        if ( grep { $_ eq $num } @list ) {
            AAPP::Logger::print_msg( 'INFO', "[Plan] $pid already closes #$num; nothing changed." );
            return RETURN_OK;
        }
        if ( !defined AAPP::State::ledger_row($num) ) {
            AAPP::Logger::print_msg( 'ERROR', "[Plan] #$num is not an active issue in ISSUES.md." );
            return RETURN_FAIL;
        }
        if ( ( AAPP::Plan::target_issue($pf) // '' ) eq $num ) {
            AAPP::Logger::print_msg( 'ERROR', "[Plan] #$num is ${pid}'s own Target Issue: 'aapp plan done' closes it already." );
            return RETURN_FAIL;
        }
        push @list, $num;
        $what = "closes #$num";
    }
    if ( AAPP::Plan::write_plan_field( $pf, 'Also Closes', join( ', ', map {"#$_"} @list ), 'Target Issue / Milestone' ) != RETURN_OK ) {
        return RETURN_FAIL;
    }
    my ( $rc, $sha ) = AAPP::Plan::edit_commit( "plan(refine): $pid $what", \%edit, 'current/' . File::Basename::basename($pf) );
    if ( $rc != RETURN_OK ) {
        return RETURN_FAIL;
    }
    AAPP::Logger::print_msg( 'NOTICE', "📝 [Plan] $pid committed ($sha): $what" );
    return RETURN_OK;
}

1;
