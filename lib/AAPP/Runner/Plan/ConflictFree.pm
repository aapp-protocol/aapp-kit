package AAPP::Runner::Plan::ConflictFree;

use strict;
use warnings;
use utf8;
use 5.026;

use File::Basename ();
use AAPP::Constants qw(RETURN_OK RETURN_FAIL);
use AAPP::Doc::Head ();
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
#             Informational; its view printed unless json.
# Returns   : The result: conflict_free and conflicting, or the group's waves; a refusal for an unknown plan.
sub run
{
    my ( $class, @args ) = @_;
    my ( $rc, $parsed ) = AAPP::Util::args_read( \%SPEC, @args );
    if ( $rc != RETURN_OK ) {
        return AAPP::Runner::refusal($parsed);
    }
    my $q = $parsed->{targets}[0];
    if ( defined $q ) {
        my ( $f_rc, $f ) = AAPP::Plan::plan_file( $q, 'conflict-free' );
        if ( $f_rc != RETURN_OK ) {
            return AAPP::Runner::refusal($f);
        }
        return ( AAPP::Doc::Head->plan_doc($f)->type() // '' ) eq 'group' ? waves($f) : against($f);
    }
    my @fly = AAPP::Plan::inflight();
    my ( @free, @hit );
    foreach my $p ( _plans() ) {
        my $state = AAPP::Plan::conflict_state($p);
        if ( $state eq 'done' || AAPP::Doc::Head->plan_doc($p)->in_flight() ) {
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
    return report( 'Conflict-Free (can start now)', 'Conflicting (blocked by in-flight work)', \@free, \@hit );
}

# Usage     : my @files = _plans()
# Purpose   : The plans in current/ the audit weighs: no ledgers, no mini plans, no group plans.
# Returns   : List of paths.
sub _plans
{
    return grep { !AAPP::MiniPlan::is_mini($_) && ( AAPP::Doc::Head->plan_doc($_)->type() // '' ) ne 'group' } AAPP::Plan::current_files();
}

# Usage     : my $id = _id($file)
# Purpose   : A plan's ID as its header writes it.
# Returns   : The ID, or ''.
sub _id
{
    my ($f) = @_;
    return AAPP::Doc::Head->plan_doc($f)->header('Plan ID') // '';
}

# Usage     : my $result = against($plan_file)
# Purpose   : The other plans compatible with one plan.
# Returns   : The result (report).
sub against
{
    my ($ref) = @_;
    my ( @free, @hit );
    foreach my $p ( grep { !AAPP::Plan::same_file( $_, $ref ) } _plans() ) {
        my @c = AAPP::Plan::compare_targets( $ref, $p );
        if (@c) {
            push @hit, [ _id($p), _id($ref), $c[0] ];
        } else {
            push @free, _id($p);
        }
    }
    return report( 'Compatible with ' . _id($ref), 'Incompatible with ' . _id($ref), \@free, \@hit );
}

# Usage     : my $result = report($free_title, $hit_title, \@free, \@hit)
# Purpose   : The free plans and the colliding ones ([plan, other, target]), as data and view.
# Returns   : The result: conflict_free, conflicting.
sub report
{
    my ( $free_title, $hit_title, $free, $hit ) = @_;
    my %data;
    AAPP::JSON::set_key( \%data, 'conflict_free', $free );
    AAPP::JSON::set_key( \%data, 'conflicting', [ map { +{ plan => $_->[0], collides_with => $_->[1], target => $_->[2] } } @{$hit} ] );
    my @view = ( "✔ $free_title:", @{$free} ? map {"    $_"} @{$free} : '    (none)' );
    push @view, ( "✘ $hit_title:", @{$hit} ? map {"    $_->[0]: $_->[2] with $_->[1]"} @{$hit} : '    (none)' );
    return { rc => RETURN_OK, message => '', data => \%data, view => \@view };
}

# Usage     : my $result = waves($group_file)
# Purpose   : The group's pending members in waves, with the members held back and why, as data and view.
# Returns   : The result: group, in_flight, waves ({ wave, plans, held_back }).
sub waves
{
    my ($gf) = @_;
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
    my @out = ("🧭 Group $gid: implementation order");
    push @out, "  In flight: @fly" if @fly;
    push @out, '  (no pending members)' if !@{$waves};
    foreach my $w ( 1 .. scalar( @{$waves} ) ) {
        my $line = "  Wave $w: " . join( ', ', map { _id($_) } @{ $waves->[ $w - 1 ] } );
        $line .= "  ($_->[0] held back: $_->[2] with $_->[3])" foreach grep { $_->[1] == $w } @{$held};
        push @out, $line;
    }
    return { rc => RETURN_OK, message => '', data => \%data, view => \@out };
}

1;
