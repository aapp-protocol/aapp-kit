package AAPP::Runner::Plan::ConflictFree;

use strict;
use warnings;
use utf8;
use 5.026;

use File::Basename ();
use AAPP::Constants qw(RETURN_OK RETURN_FAIL);
use AAPP::JSON  ();
use AAPP::MiniPlan ();
use AAPP::Plan   ();
use AAPP::Runner ();
use AAPP::State  ();

# Usage     : AAPP::Runner::Plan::ConflictFree->run([$id | $group], ['json'])
# Purpose   : 'aapp plan conflict-free': without an id, the pending plans split by the ⚡ plans; with a
#             plan, the plans compatible with it; with a group, its members in waves. Informational.
# Returns   : RETURN_OK; RETURN_FAIL after an [ ERROR ] line for an unknown plan.
sub run
{
    my ( $class, @args ) = @_;
    my $json = $AAPP::Runner::global_json || grep { $_ eq 'json' } @args;
    my ($q) = grep { $_ ne 'json' } @args;
    if ( defined $q ) {
        my $f = AAPP::Plan::plan_file( $q, 'conflict-free' );
        if ( !defined $f ) {
            return RETURN_FAIL;
        }
        return AAPP::State::is_group_plan($f) ? waves( $f, $json ) : against( $f, $json );
    }
    my @fly = AAPP::Plan::inflight();
    my ( @free, @hit );
    foreach my $p ( _plans() ) {
        my $state = AAPP::Plan::conflict_state($p);
        if ( $state eq 'done' || AAPP::State::is_in_flight($p) ) {
            next;
        }
        my $label = AAPP::Config::plan_status_is( $p, 'blocked' ) ? _id($p) . ' (blocked)' : _id($p);
        my $col;
        foreach my $i (@fly) {
            my @c = AAPP::Plan::compare_targets( $p, $i );
            if (@c) {
                $col = [ $label, _id($i), $c[0] ];
                last;
            }
        }
        if ( defined $col ) {
            push @hit, $col;
        } else {
            push @free, $label;
        }
    }
    return report( 'Conflict-Free (can start now)', 'Conflicting (blocked by in-flight work)', \@free, \@hit, $json );
}

# Usage     : my @files = _plans()
# Purpose   : The plans in current/ the audit weighs: no ledgers, no mini plans, no group plans.
# Returns   : List of paths.
sub _plans
{
    return grep { !AAPP::MiniPlan::is_mini($_) && !AAPP::State::is_group_plan($_) } AAPP::Plan::current_files();
}

# Usage     : my $id = _id($file)
# Purpose   : A plan's ID as its header writes it.
# Returns   : The ID, or ''.
sub _id
{
    my ($f) = @_;
    return AAPP::State::plan_field( $f, 'Plan ID' ) // '';
}

# Usage     : my $rc = against($plan_file, $json)
# Purpose   : The other plans compatible with one plan.
# Returns   : RETURN_OK.
sub against
{
    my ( $ref, $json ) = @_;
    my ( @free, @hit );
    foreach my $p ( grep { !AAPP::Plan::same_file( $_, $ref ) } _plans() ) {
        my @c = AAPP::Plan::compare_targets( $ref, $p );
        if (@c) {
            push @hit, [ _id($p), _id($ref), $c[0] ];
        } else {
            push @free, _id($p);
        }
    }
    return report( 'Compatible with ' . _id($ref), 'Incompatible with ' . _id($ref), \@free, \@hit, $json );
}

# Usage     : my $rc = report($free_title, $hit_title, \@free, \@hit, $json)
# Purpose   : Prints the free plans and the colliding ones ([plan, other, target]).
# Returns   : RETURN_OK.
sub report
{
    my ( $free_title, $hit_title, $free, $hit, $json ) = @_;
    if ($json) {
        my @hj = map { AAPP::Plan::hook_data( plan => AAPP::JSON::json_str( $_->[0] ), collides_with => AAPP::JSON::json_str( $_->[1] ), target => AAPP::JSON::json_str( $_->[2] ) ) } @{$hit};
        print STDOUT AAPP::Plan::hook_data( conflict_free => AAPP::Plan::hook_list( @{$free} ), conflicting => '[' . join( ', ', @hj ) . ']' ), "\n";
        return RETURN_OK;
    }
    AAPP::Plan::say_line( "✔ $free_title:", @{$free} ? map {"    $_"} @{$free} : '    (none)' );
    AAPP::Plan::say_line( "✘ $hit_title:", @{$hit} ? map {"    $_->[0]: $_->[2] with $_->[1]"} @{$hit} : '    (none)' );
    return RETURN_OK;
}

# Usage     : my $rc = waves($group_file, $json)
# Purpose   : The group's pending members in waves, with the members held back and why.
# Returns   : RETURN_OK.
sub waves
{
    my ( $gf, $json ) = @_;
    my $gid = _id($gf);
    my ( $fly, $waves, $held ) = AAPP::Plan::waves($gf);
    my @fly = map { _id($_) } @{$fly};
    if ($json) {
        my @wj;
        foreach my $w ( 1 .. scalar( @{$waves} ) ) {
            my @hj = map { AAPP::Plan::hook_data( plan => AAPP::JSON::json_str( $_->[0] ), collides_with => AAPP::JSON::json_str( $_->[3] ), target => AAPP::JSON::json_str( $_->[2] ) ) }
                grep { $_->[1] == $w } @{$held};
            push @wj, AAPP::Plan::hook_data( wave => $w, plans => AAPP::Plan::hook_list( map { _id($_) } @{ $waves->[ $w - 1 ] } ), @hj ? ( held_back => '[' . join( ', ', @hj ) . ']' ) : () );
        }
        print STDOUT AAPP::Plan::hook_data( group => AAPP::JSON::json_str($gid), in_flight => AAPP::Plan::hook_list(@fly), waves => '[' . join( ', ', @wj ) . ']' ), "\n";
        return RETURN_OK;
    }
    my @out = ("🧭 Group $gid: implementation order");
    push @out, "  In flight: @fly" if @fly;
    if ( !@{$waves} ) {
        AAPP::Plan::say_line( @out, '  (no pending members)' );
        return RETURN_OK;
    }
    foreach my $w ( 1 .. scalar( @{$waves} ) ) {
        my $line = "  Wave $w: " . join( ', ', map { _id($_) } @{ $waves->[ $w - 1 ] } );
        $line .= "  ($_->[0] held back: $_->[2] with $_->[3])" foreach grep { $_->[1] == $w } @{$held};
        push @out, $line;
    }
    AAPP::Plan::say_line(@out);
    return RETURN_OK;
}

1;
