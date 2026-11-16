package AAPP::T::Verb::Plan::Join;

use strict;
use warnings;
use utf8;
use 5.026;

use AAPP::Tests ();

# Each test_<name> sub is described by its line in lib/docs/verbs/plan.md. Run alone: perl -Ilib t/verb/plan/join.t

sub fixture
{
    my ($self) = @_;
    $self->init_project();
    $self->hookless();
    AAPP::Tests::write_text(
        '.plans/current/P1-solo.md',
        "# Plan P-1: Solo Plan\n* **Target Issue / Milestone:** none\n* **Plan ID:** P-1\n* **Status:** 📝 Refining\n* **Base:** none\n"
    );
    AAPP::Tests::write_text(
        '.plans/current/P2-started.md',
        "# Plan P-2: Started\n* **Target Issue / Milestone:** none\n* **Plan ID:** P-2\n* **Status:** ⚡ In Development\n* **Base:** none\n* **Group:** none\n"
    );
    AAPP::Tests::write_text(
        '.plans/current/P10-group.md',
        "# Group Plan P-10: Group\n* **Target Issue / Milestone:** none\n* **Plan ID:** P-10\n* **Status:** ⚡ In Development\n* **Base:** none\n* **Members:** none\n\n## 📋 Amendments Ledger\n"
    );
    AAPP::Tests::write_text(
        '.plans/current/P11-other-group.md',
        "# Group Plan P-11: Other Group\n* **Target Issue / Milestone:** none\n* **Plan ID:** P-11\n* **Status:** 📝 Refining\n* **Base:** none\n* **Members:** none\n"
    );
    $self->git_or_die(
        'stage seed',
        AAPP::Git::Index::stage( [ 'current/P1-solo.md', 'current/P2-started.md', 'current/P10-group.md', 'current/P11-other-group.md' ], { dir => '.plans' } )
    );
    $self->git_or_die( 'commit seed', AAPP::Git::Index::commit( 'plan(draft): seed join fixture', { dir => '.plans', hooks => 0 } ) );
    return 1;
}

sub test_join_refusals
{
    my ($self) = @_;
    foreach my $args ( [ 'join', 'P-1' ], [ 'join', 'P-10', 'P-11' ], [ 'join', 'P-2', 'P-10' ] ) {
        my $r = $self->verb_call( 'plan', @$args );
        $self->true_or_die( $r->{exit} != 0, "join @$args refused" );
    }
    my $strict = $self->verb_call( { config => { 'aapp.governance' => 'strict' } }, 'plan', 'join', 'P-1', 'P-10' );
    $self->true_or_die( $strict->{exit} != 0, 'strict join into in-dev group requires why' );
    return 1;
}

sub test_join_updates_group_and_strict_why
{
    my ($self) = @_;
    my $r = $self->verb_call( { config => { 'aapp.governance' => 'strict' } }, 'plan', 'join', 'P-1', 'P-10', 'why', 'needed in group' );
    $self->eq_or_die( $r->{exit}, 0, 'join succeeds: ' . $r->{err} );
    $self->match_or_die( AAPP::Tests::read_text('.plans/current/P1-solo.md'),   qr/\*\*Group:\*\*\s+P-10/,   'plan Group set' );
    $self->match_or_die( AAPP::Tests::read_text('.plans/current/P10-group.md'), qr/\*\*Members:\*\*.*P-1/,   'group Members lists P-1' );
    $self->match_or_die( AAPP::Tests::read_text('.plans/current/P10-group.md'), qr/new member P-1.*applied/, 'join recorded in ledger' );

    my ( undef, $before ) = AAPP::Git::Refs::rev( 'HEAD', { dir => '.plans' } );
    my $noop = $self->verb_call( 'plan', 'join', 'P-1', 'P-10' );
    $self->eq_or_die( $noop->{exit}, 0, 'duplicate join is exit 0' );
    my ( undef, $after ) = AAPP::Git::Refs::rev( 'HEAD', { dir => '.plans' } );
    $self->eq_or_die( $after, $before, 'duplicate join creates no commit' );
    return 1;
}

AAPP::Tests::run_file(__FILE__) unless caller;
