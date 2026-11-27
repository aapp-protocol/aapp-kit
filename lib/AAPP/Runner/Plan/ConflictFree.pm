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
use AAPP::Util   ();

# 'conflict-free [ <id> ]': a plan id or a group id.
our %SPEC = (
    verb    => 'plan conflict-free',
    targets => [ { name => 'id', count => 'optional' } ],
    texts   => 0,
);

# Usage     : AAPP::Runner::Plan::ConflictFree->run([$id | $group])
# Purpose   : 'aapp plan conflict-free': without an id, every pending plan against the ⚡ plans; with a
#             plan id, every other plan against that plan; with a group id, the group's members in waves.
#             Informational; printed unless json.
# Returns   : The result: conflict_free and conflicting, or the group's waves; a refusal for an unknown plan.
sub run
{
    my ( $class, @args ) = @_;
    my ( $rc, $parsed ) = AAPP::Util::args_read( \%SPEC, @args );
    if ( $rc != RETURN_OK ) {
        return AAPP::Runner::refusal($parsed);
    }
    my $q    = $parsed->{targets}[0];
    my $json = $AAPP::Runner::global_json;
    if ( defined $q ) {
        my ( $f, $why ) = AAPP::Util::call_with_message( sub { return AAPP::Plan::plan_file( $q, 'conflict-free' ) } );
        if ( !defined $f ) {
            return AAPP::Runner::refusal( $why ne '' ? $why : "No plan '$q' in .plans/current/." );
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

# Usage     : my $result = against($plan_file, $json)
# Purpose   : The other plans compatible with one plan.
# Returns   : The result (report).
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

# Usage     : my $result = report($free_title, $hit_title, \@free, \@hit, $json)
# Purpose   : The free plans and the colliding ones ([plan, other, target]), printed unless json.
# Returns   : The result: conflict_free, conflicting.
sub report
{
    my ( $free_title, $hit_title, $free, $hit, $json ) = @_;
    my %data;
    AAPP::JSON::set_key( \%data, 'conflict_free', $free );
    AAPP::JSON::set_key( \%data, 'conflicting', [ map { +{ plan => $_->[0], collides_with => $_->[1], target => $_->[2] } } @{$hit} ] );
    if ( !$json ) {
        AAPP::Plan::say_line( "✔ $free_title:", @{$free} ? map {"    $_"} @{$free} : '    (none)' );
        AAPP::Plan::say_line( "✘ $hit_title:", @{$hit} ? map {"    $_->[0]: $_->[2] with $_->[1]"} @{$hit} : '    (none)' );
    }
    return { rc => RETURN_OK, message => '', data => \%data, notices => [] };
}

# Usage     : my $result = waves($group_file, $json)
# Purpose   : The group's pending members in waves, with the members held back and why; printed unless json.
# Returns   : The result: group, in_flight, waves ({ wave, plans, held_back }).
sub waves
{
    my ( $gf, $json ) = @_;
    my $gid = _id($gf);
    my ( $fly, $waves, $held ) = AAPP::Plan::waves($gf);
    my @fly = map { _id($_) } @{$fly};
    my @wd;
    foreach my $w ( 1 .. scalar( @{$waves} ) ) {
        my @hd = map { +{ plan => $_->[0], collides_with => $_->[3], target => $_->[2] } } grep { $_->[1] == $w } @{$held};
        my %wave;
        AAPP::JSON::set_key( \%wave, 'wave',  $w );
        AAPP::JSON::set_key( \%wave, 'plans', [ map { _id($_) } @{ $waves->[ $w - 1 ] } ] );
        AAPP::JSON::set_key( \%wave, 'held_back', \@hd ) if @hd;
        push @wd, \%wave;
    }
    my %data;
    AAPP::JSON::set_key( \%data, 'group',     $gid );
    AAPP::JSON::set_key( \%data, 'in_flight', \@fly );
    AAPP::JSON::set_key( \%data, 'waves',     \@wd );
    my $result = { rc => RETURN_OK, message => '', data => \%data, notices => [] };
    if ($json) {
        return $result;
    }
    my @out = ("🧭 Group $gid: implementation order");
    push @out, "  In flight: @fly" if @fly;
    if ( !@{$waves} ) {
        AAPP::Plan::say_line( @out, '  (no pending members)' );
        return $result;
    }
    foreach my $w ( 1 .. scalar( @{$waves} ) ) {
        my $line = "  Wave $w: " . join( ', ', map { _id($_) } @{ $waves->[ $w - 1 ] } );
        $line .= "  ($_->[0] held back: $_->[2] with $_->[3])" foreach grep { $_->[1] == $w } @{$held};
        push @out, $line;
    }
    AAPP::Plan::say_line(@out);
    return $result;
}

1;
