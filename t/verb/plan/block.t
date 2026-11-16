package AAPP::T::Verb::Plan::Block;

use strict;
use warnings;
use utf8;
use 5.026;

use AAPP::Tests ();

# Each test_<name> sub is described by its line in lib/docs/verbs/plan.md. Run alone: perl -Ilib t/verb/plan/block.t

sub fixture
{
    my ($self) = @_;
    $self->init_project();
    $self->hookless();
    AAPP::Tests::write_text(
        '.plans/ISSUES.md',
        "| # | Sev | Type | Date | Location | Symptom / Problem | Target Plan / Fix | Status |\n"
      . "| :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- |\n"
      . "| #1 | High | CORE | 2026-11-15 | `lib/x.pm` | active blocker one | — | 🟠 Incubated |\n"
      . "| #2 | Medium | CORE | 2026-11-15 | `lib/y.pm` | active blocker two | — | 🔵 Planned |\n"
    );
    AAPP::Tests::write_text(
        '.plans/done/000-issues-archive.md',
        "| # | Sev | Type | Date | Location | Symptom / Problem | Target Plan / Fix | Status |\n"
      . "| :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- |\n"
      . "| #9 | Low | CORE | 2026-11-15 | `lib/z.pm` | already closed | fixed | ✅ Resolved |\n"
    );
    AAPP::Tests::write_text(
        '.plans/current/P1-demo.md',
        "# Plan P-1: Demo\n* **Target Issue / Milestone:** none\n* **Plan ID:** P-1\n* **Status:** 🔷 Frozen\n* **Base:** none\n"
    );
    $self->git_or_die(
        'stage seed',
        AAPP::Git::Index::stage( [ 'ISSUES.md', 'done/000-issues-archive.md', 'current/P1-demo.md' ], { dir => '.plans' } )
    );
    $self->git_or_die( 'commit seed', AAPP::Git::Index::commit( 'plan(draft): seed block fixture', { dir => '.plans', hooks => 0 } ) );
    return 1;
}

sub test_block_refuses_unknown_or_closed_issue
{
    my ($self) = @_;
    foreach my $args ( [ 'block', 'P-1' ], [ 'block', 'P-1', '999' ], [ 'block', 'P-1', '9' ] ) {
        my $r = $self->verb_call( 'plan', @$args );
        $self->true_or_die( $r->{exit} != 0, "block @$args refused" );
    }
    my $text = AAPP::Tests::read_text('.plans/current/P1-demo.md');
    $self->match_or_die( $text, qr/\*\*Status:\*\*\s+🔷 Frozen/, 'plan status unchanged' );
    return 1;
}

sub test_block_sets_status_appends_and_is_idempotent
{
    my ($self) = @_;
    my $r1 = $self->verb_call( 'plan', 'block', 'P-1', '1' );
    $self->eq_or_die( $r1->{exit}, 0, 'first block succeeds: ' . $r1->{err} );
    my $text = AAPP::Tests::read_text('.plans/current/P1-demo.md');
    $self->match_or_die( $text, qr/\*\*Status:\*\*\s+🟥 BLOCKED/, 'status becomes BLOCKED' );
    $self->match_or_die( $text, qr/\*\*Blocked On:\*\*.*#1/,      'Blocked On records #1' );

    my $r2 = $self->verb_call( 'plan', 'block', 'P-1', '2' );
    $self->eq_or_die( $r2->{exit}, 0, 'second block succeeds: ' . $r2->{err} );
    $text = AAPP::Tests::read_text('.plans/current/P1-demo.md');
    $self->match_or_die( $text, qr/\*\*Blocked On:\*\*.*#1.*#2/, '#2 appended to Blocked On' );

    my ( undef, $before ) = AAPP::Git::Refs::rev( 'HEAD', { dir => '.plans' } );
    my $noop = $self->verb_call( 'plan', 'block', 'P-1', '1' );
    $self->eq_or_die( $noop->{exit}, 0, 'duplicate block is exit 0' );
    my ( undef, $after ) = AAPP::Git::Refs::rev( 'HEAD', { dir => '.plans' } );
    $self->eq_or_die( $after, $before, 'duplicate block creates no commit' );
    return 1;
}

AAPP::Tests::run_file(__FILE__) unless caller;
