package AAPP::Runner::Plan::Join;

use strict;
use warnings;
use utf8;
use 5.026;

use File::Basename ();
use AAPP::Config ();
use AAPP::Constants qw(RETURN_OK RETURN_FAIL);
use AAPP::Logger ();
use AAPP::Plan   ();
use AAPP::State  ();

# Usage     : AAPP::Runner::Plan::Join->run($id, $group, [why => "<text>"])
# Purpose   : 'aapp plan join': a plan not started yet joins a group (leaving the one it was in); the plan
#             and the groups change in one commit. Into a group in development under 'strict' governance
#             the why is required and the group's ledger records the join (P-130).
# Returns   : RETURN_OK (also when already in it); RETURN_FAIL after an [ ERROR ] line.
sub run
{
    my ( $class, $query, $group, @rest ) = @_;
    my $why;
    if ( @rest == 2 && $rest[0] eq 'why' ) {
        $why = $rest[1];
    } elsif (@rest) {
        $group = undef;
    }
    if ( !defined $group || $group eq '' ) {
        AAPP::Logger::print_msg( 'ERROR', '[Plan] Usage: aapp plan join <id> <group> [why "<text>"]' );
        return RETURN_FAIL;
    }
    return regroup( $query, $group, $why );
}

# Usage     : my $rc = regroup($id, $group | undef, [$why])
# Purpose   : Moves a plan into a group, or (undef) out of its group, until it is started.
# Returns   : RETURN_OK; RETURN_FAIL after an [ ERROR ] line.
sub regroup
{
    my ( $query, $group, $why ) = @_;
    my $pf = AAPP::Plan::plan_file( $query, defined $group ? 'join' : 'leave' );
    if ( !defined $pf ) {
        return RETURN_FAIL;
    }
    my $pid  = AAPP::Plan::id_of($pf);
    my %edit = ( kind => 'group', sub => 'group', pid => $pid, args => [ 'group', $group // 'none' ] );
    if ( AAPP::Plan::edit_event( 'pre-refine', \%edit ) != RETURN_OK ) {
        return RETURN_FAIL;
    }
    if ( AAPP::State::is_group_plan($pf) ) {
        AAPP::Logger::print_msg( 'ERROR', "[Plan] $pid is a group plan; groups do not nest." );
        return RETURN_FAIL;
    }
    my $slug = AAPP::Config::plan_status_slug($pf) // '';
    if ( $slug eq 'in-development' || $slug eq 'blocked' ) {
        AAPP::Logger::print_msg( 'ERROR', "[Plan] $pid is already started; its group can no longer change." );
        return RETURN_FAIL;
    }
    my $cur = AAPP::State::plan_field( $pf, 'Group' ) // '';
    my ( $gf, $gid ) = ( undef, '' );
    if ( defined $group ) {
        $gf = AAPP::Plan::group_file( $group, 'Plan' );
        if ( !defined $gf ) {
            return RETURN_FAIL;
        }
        $gid = AAPP::Plan::id_of($gf);
    }
    if ( $cur eq $gid ) {
        AAPP::Logger::print_msg( 'INFO', "[Plan] $pid is already " . ( $gid ne '' ? "in $gid" : 'in no group' ) . '; nothing changed.' );
        return RETURN_OK;
    }
    if ( defined $gf ) {
        my $jrc;
        ( $jrc, $edit{r_num} ) = AAPP::Plan::join_record( $gf, $pid, AAPP::Plan::title_of($pf), $why );
        if ( $jrc != RETURN_OK ) {
            return RETURN_FAIL;
        }
        $edit{why} = $why;
    }
    my @paths = ( 'current/' . File::Basename::basename($pf) );
    if ( $cur ne '' ) {
        my $old = AAPP::Plan::plan_file( $cur, 'refine' );
        if ( !defined $old || AAPP::Plan::set_member( $old, $pid, 'remove' ) != RETURN_OK ) {
            return RETURN_FAIL;
        }
        push @paths, 'current/' . File::Basename::basename($old);
    }
    if ( AAPP::Plan::write_plan_field( $pf, 'Group', $gid, 'Base' ) != RETURN_OK ) {
        return RETURN_FAIL;
    }
    my $subject;
    if ( defined $gf ) {
        if ( AAPP::Plan::set_member( $gf, $pid, 'add' ) != RETURN_OK ) {
            return RETURN_FAIL;
        }
        push @paths, 'current/' . File::Basename::basename($gf);
        $subject = "plan(refine): $pid joins group $gid";
    } else {
        $subject = "plan(refine): $pid leaves group $cur";
    }
    my %seen;
    my ($rc) = AAPP::Plan::edit_commit( $subject, \%edit, grep { !$seen{$_}++ } @paths );
    if ( $rc != RETURN_OK ) {
        return RETURN_FAIL;
    }
    AAPP::Logger::print_msg( 'NOTICE', '📝 [Plan] ' . ( $subject =~ s/^plan\(refine\): //r ) . '.' );
    return RETURN_OK;
}

1;
