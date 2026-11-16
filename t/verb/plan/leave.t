package AAPP::T::Verb::Plan::Leave;

use strict;
use warnings;
use utf8;
use 5.026;

use AAPP::Tests ();

# Each test_<name> sub is described by its line in lib/docs/verbs/plan.md. Run alone: perl -Ilib t/verb/plan/leave.t

sub fixture
{
    my ($self) = @_;
    $self->init_project();
    $self->hookless();
    my @plan = ( 'Target Issue / Milestone' => 'none' );
    AAPP::Tests::plan_write( '.plans/current/P1-member.md',
        AAPP::Tests::plan_fixture( 'Plan P-1: Member', [ @plan, 'Plan ID' => 'P-1', Status => '📝 Refining', Base => 'none', Group => 'P-10' ] ) );
    AAPP::Tests::plan_write( '.plans/current/P2-started.md',
        AAPP::Tests::plan_fixture( 'Plan P-2: Started', [ @plan, 'Plan ID' => 'P-2', Status => '⚡ In Development', Base => 'none', Group => 'P-10' ] ) );
    AAPP::Tests::plan_write( '.plans/current/P10-group.md',
        AAPP::Tests::plan_fixture( 'Group Plan P-10: Group', [ 'Plan ID' => 'P-10', Status => '📝 Refining', Base => 'none', Members => 'P-1, P-2' ] ) );
    $self->git_or_die(
        'stage seed',
        AAPP::Git::Index::stage( [ 'current/P1-member.md', 'current/P2-started.md', 'current/P10-group.md' ], { dir => '.plans' } )
    );
    $self->git_or_die( 'commit seed', AAPP::Git::Index::commit( 'plan(draft): seed leave fixture', { dir => '.plans', hooks => 0 } ) );
    return 1;
}

sub test_leave_refuses_started_and_removes_membership
{
    my ($self) = @_;
    my $bad = $self->verb_call( 'plan', 'leave', 'P-2' );
    $self->true_or_die( $bad->{exit} != 0, 'started plan cannot leave group' );

    my $r = $self->verb_call( 'plan', 'leave', 'P-1' );
    $self->eq_or_die( $r->{exit}, 0, 'leave succeeds: ' . $r->{err} );
    $self->true_or_die( !defined AAPP::Tests::plan_value( '.plans/current/P1-member.md', 'Group' ), 'plan Group cleared' );
    $self->eq_or_die( AAPP::Tests::plan_value( '.plans/current/P10-group.md', 'Members' ), 'P-2', 'group Members dropped P-1 and kept P-2' );

    my ( undef, $before ) = AAPP::Git::Refs::rev( 'HEAD', { dir => '.plans' } );
    my $noop = $self->verb_call( 'plan', 'leave', 'P-1' );
    $self->eq_or_die( $noop->{exit}, 0, 'leaving when in no group is exit 0' );
    my ( undef, $after ) = AAPP::Git::Refs::rev( 'HEAD', { dir => '.plans' } );
    $self->eq_or_die( $after, $before, 'duplicate leave creates no commit' );
    return 1;
}

AAPP::Tests::run_file(__FILE__) unless caller;
