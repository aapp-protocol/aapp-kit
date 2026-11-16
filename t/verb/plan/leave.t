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
    AAPP::Tests::write_text(
        '.plans/current/P1-member.md',
        "# Plan P-1: Member\n* **Target Issue / Milestone:** none\n* **Plan ID:** P-1\n* **Status:** 📝 Refining\n* **Base:** none\n* **Group:** P-10\n"
    );
    AAPP::Tests::write_text(
        '.plans/current/P2-started.md',
        "# Plan P-2: Started\n* **Target Issue / Milestone:** none\n* **Plan ID:** P-2\n* **Status:** ⚡ In Development\n* **Base:** none\n* **Group:** P-10\n"
    );
    AAPP::Tests::write_text(
        '.plans/current/P10-group.md',
        "# Group Plan P-10: Group\n* **Target Issue / Milestone:** none\n* **Plan ID:** P-10\n* **Status:** 📝 Refining\n* **Base:** none\n* **Members:** P-1, P-2\n"
    );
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
    $self->true_or_die( AAPP::Tests::read_text('.plans/current/P1-member.md') !~ /\*\*Group:\*\*/, 'plan Group cleared' );
    my $g = AAPP::Tests::read_text('.plans/current/P10-group.md');
    $self->true_or_die( $g !~ /\bP-1\b/ && $g =~ /\bP-2\b/, 'group Members dropped P-1 and kept P-2' );

    my ( undef, $before ) = AAPP::Git::Refs::rev( 'HEAD', { dir => '.plans' } );
    my $noop = $self->verb_call( 'plan', 'leave', 'P-1' );
    $self->eq_or_die( $noop->{exit}, 0, 'leaving when in no group is exit 0' );
    my ( undef, $after ) = AAPP::Git::Refs::rev( 'HEAD', { dir => '.plans' } );
    $self->eq_or_die( $after, $before, 'duplicate leave creates no commit' );
    return 1;
}

AAPP::Tests::run_file(__FILE__) unless caller;
