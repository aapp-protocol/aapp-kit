package AAPP::Runner::Plan::ConflictCheck;

use strict;
use warnings;
use utf8;
use 5.026;

use AAPP::Constants qw(RETURN_OK RETURN_FAIL);
use AAPP::JSON   ();
use AAPP::Logger ();
use AAPP::Plan   ();
use AAPP::Runner ();
use AAPP::State  ();
use AAPP::Util   ();

# 'conflict-check <id> [ <id> ]...': a group id counts as its members.
our %SPEC = (
    verb    => 'plan conflict-check',
    targets => [ { name => 'id', count => 'one-plus' } ],
    texts   => 0,
);

# Usage     : AAPP::Runner::Plan::ConflictCheck->run($id [, $id]...)
# Purpose   : 'aapp plan conflict-check': whether plans can be in development at the same time: every
#             group id expands to its members, then fewer than two plans are refused; the Target Files
#             each pair shares, shared docs exempt. Read-only; printed unless json.
# Returns   : The result: clean, plans, collisions, shared_docs; RETURN_FAIL with them on a collision; a
#             refusal for an unknown plan or fewer than two.
sub run
{
    my ( $class, @args ) = @_;
    my ( $rc, $parsed ) = AAPP::Util::args_read( \%SPEC, @args );
    if ( $rc != RETURN_OK ) {
        return AAPP::Runner::refusal($parsed);
    }
    my @files;
    foreach my $q ( @{ $parsed->{targets}[0] } ) {
        my ( $f, $why ) = AAPP::Util::call_with_message( sub { return AAPP::Plan::plan_file( $q, 'conflict-check' ) } );
        if ( !defined $f ) {
            return AAPP::Runner::refusal( $why ne '' ? $why : "No plan '$q' in .plans/current/." );
        }
        push @files, AAPP::State::is_group_plan($f) ? AAPP::Plan::member_files($f) : $f;
    }
    if ( @files < 2 ) {
        return AAPP::Runner::refusal("conflict-check needs two or more plans (a group id counts as its members); see 'aapp help plan'");
    }
    my @ids = map { AAPP::State::plan_field( $_, 'Plan ID' ) // '' } @files;
    my @cols;
    foreach my $i ( 0 .. $#files ) {
        foreach my $j ( $i + 1 .. $#files ) {
            push @cols, map { [ $ids[$i], $ids[$j], $_ ] } AAPP::Plan::compare_targets( $files[$i], $files[$j] );
        }
    }
    my %count;
    foreach my $f (@files) {
        my %seen;
        $count{$_}++ foreach grep { !$seen{$_}++ } AAPP::Plan::targets( $f, 'shared' );
    }
    my @shared = sort grep { $count{$_} > 1 } keys %count;
    my %data;
    AAPP::JSON::set_key( \%data, 'clean',       @cols ? $AAPP::JSON::false : $AAPP::JSON::true );
    AAPP::JSON::set_key( \%data, 'plans',       \@ids );
    AAPP::JSON::set_key( \%data, 'collisions',  [ map { +{ plan_a => $_->[0], plan_b => $_->[1], target => $_->[2] } } @cols ] );
    AAPP::JSON::set_key( \%data, 'shared_docs', \@shared );
    if ( !@cols ) {
        AAPP::Plan::say_line( "✔ Plans @ids are disjoint and can run concurrently.", map {"  ℹ️  [Shared Doc] $_ (exempt; union merge)"} @shared ) if !$AAPP::Runner::global_json;
        return { rc => RETURN_OK, message => '', data => \%data, notices => [] };
    }
    AAPP::Plan::say_line( map {"✘ Collision between $_->[0] and $_->[1]: $_->[2]"} @cols ) if !$AAPP::Runner::global_json;
    return { rc => RETURN_FAIL, message => 'These plans cannot be in development at the same time.', data => \%data, notices => [] };
}

1;
