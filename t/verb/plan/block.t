package AAPP::T::Verb::Plan::Block;

use strict;
use warnings;
use utf8;
use 5.026;

use AAPP::Config    ();
use AAPP::Doc::Plan ();
use AAPP::Tests     ();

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
    AAPP::Tests::plan_write( '.plans/current/P1-demo.md',
        AAPP::Tests::plan_fixture( 'Plan P-1: Demo', [ 'Target Issue / Milestone' => 'none', 'Plan ID' => 'P-1', Status => '🔷 Frozen', Base => 'none' ] ) );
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
    $self->eq_or_die( AAPP::Tests::plan_value( '.plans/current/P1-demo.md', 'Status' ), '🔷 Frozen', 'plan status unchanged' );
    return 1;
}

# Usage     : my @ids = blocked_on($file)
# Purpose   : The issue ids of a plan's Blocked On field, through its parser.
# Returns   : The ids.
sub blocked_on
{
    my ($file) = @_;
    my ($ids) = AAPP::Doc::Plan::blocked_on_parse( AAPP::Tests::plan_value( $file, 'Blocked On' ) // '' );
    return @{ $ids // [] };
}

sub test_block_sets_status_appends_and_is_idempotent
{
    my ($self) = @_;
    my $r1 = $self->verb_call( 'plan', 'block', 'P-1', '1' );
    $self->eq_or_die( $r1->{exit}, 0, 'first block succeeds: ' . $r1->{err} );
    my $pf = '.plans/current/P1-demo.md';
    $self->eq_or_die( AAPP::Tests::plan_value( $pf, 'Status' ), AAPP::Config::plan_status_render('blocked'), 'status becomes BLOCKED' );
    $self->eq_or_die( join( ' ', blocked_on($pf) ), '#1', 'Blocked On records #1' );
    my ( undef, $subj ) = AAPP::Git::History::message( 'HEAD', { dir => '.plans' } );
    $self->match_or_die( $subj, qr/^plan\(block\): P-1 on #1$/m, 'the commit subject names its event' );

    my $r2 = $self->verb_call( 'plan', 'block', 'P-1', '2' );
    $self->eq_or_die( $r2->{exit}, 0, 'second block succeeds: ' . $r2->{err} );
    $self->eq_or_die( join( ' ', blocked_on($pf) ), '#1 #2', '#2 appended to Blocked On' );

    my ( undef, $before ) = AAPP::Git::Refs::rev( 'HEAD', { dir => '.plans' } );
    my $noop = $self->verb_call( 'plan', 'block', 'P-1', '1' );
    $self->eq_or_die( $noop->{exit}, 0, 'duplicate block is exit 0' );
    my ( undef, $after ) = AAPP::Git::Refs::rev( 'HEAD', { dir => '.plans' } );
    $self->eq_or_die( $after, $before, 'duplicate block creates no commit' );
    return 1;
}

AAPP::Tests::run_file(__FILE__) unless caller;
