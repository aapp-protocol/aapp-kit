package AAPP::T::Verb::Plan::Unblock;

use strict;
use warnings;
use utf8;
use 5.026;

use AAPP::Config    ();
use AAPP::Doc::Plan ();
use AAPP::Tests     ();

# Each test_<name> sub is described by its line in lib/docs/verbs/plan.md. Run alone: perl -Ilib t/verb/plan/unblock.t

sub fixture
{
    my ($self) = @_;
    $self->init_project();
    $self->hookless();
    AAPP::Tests::write_text(
        '.plans/ISSUES.md',
        "| # | Sev | Type | Date | Location | Symptom / Problem | Target Plan / Fix | Status |\n"
      . "| :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- |\n"
      . "| #1 | High | CORE | 2026-11-15 | `lib/x.pm` | still open | — | 🟠 Incubated |\n"
    );
    AAPP::Tests::write_text(
        '.plans/done/000-issues-archive.md',
        "| # | Sev | Type | Date | Location | Symptom / Problem | Target Plan / Fix | Status |\n"
      . "| :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- |\n"
      . "| #2 | Medium | CORE | 2026-11-15 | `lib/y.pm` | resolved blocker | fixed | ✅ Resolved |\n"
      . "| #3 | Medium | CORE | 2026-11-15 | `lib/z.pm` | second resolved | fixed | ✅ Resolved |\n"
    );
    AAPP::Tests::plan_write(
        '.plans/current/P1-demo.md',
        AAPP::Tests::plan_fixture(
            'Plan P-1: Demo',
            [   'Target Issue / Milestone' => 'none',
                'Plan ID'                  => 'P-1',
                Status                     => AAPP::Config::plan_status_render('blocked'),
                'Blocked On'               => AAPP::Doc::Plan::blocked_on_render( [ '#2', '#3' ], '🔷 Frozen', '' ),
                Base                       => 'none'
            ]
        )
    );
    $self->git_or_die(
        'stage seed',
        AAPP::Git::Index::stage( [ 'ISSUES.md', 'done/000-issues-archive.md', 'current/P1-demo.md' ], { dir => '.plans' } )
    );
    $self->git_or_die( 'commit seed', AAPP::Git::Index::commit( 'plan(draft): seed unblock fixture', { dir => '.plans', hooks => 0 } ) );
    return 1;
}

sub test_unblock_refusals
{
    my ($self) = @_;
    foreach my $args ( [ 'unblock', 'P-1' ], [ 'unblock', 'P-1', '1' ], [ 'unblock', 'P-1', '999' ] ) {
        my $r = $self->verb_call( 'plan', @$args );
        $self->true_or_die( $r->{exit} != 0, "unblock @$args refused" );
    }
    return 1;
}

sub test_unblock_removes_and_restores_status
{
    my ($self) = @_;
    my $r1 = $self->verb_call( 'plan', 'unblock', 'P-1', '2' );
    $self->eq_or_die( $r1->{exit}, 0, 'unblock first blocker: ' . $r1->{err} );
    my ( undef, $subj ) = AAPP::Git::History::message( 'HEAD', { dir => '.plans' } );
    $self->match_or_die( $subj, qr/^plan\(unblock\): P-1 from #2$/m, 'the commit subject names its event' );
    $self->eq_or_die( AAPP::Tests::plan_value( '.plans/current/P1-demo.md', 'Status' ), AAPP::Config::plan_status_render('blocked'), 'still BLOCKED while #3 remains' );

    my $r2 = $self->verb_call( 'plan', 'unblock', 'P-1', '3' );
    $self->eq_or_die( $r2->{exit}, 0, 'unblock last blocker: ' . $r2->{err} );
    $self->eq_or_die( AAPP::Tests::plan_value( '.plans/current/P1-demo.md', 'Status' ), '🔷 Frozen', 'kept status restored when last blocker leaves' );
    return 1;
}

AAPP::Tests::run_file(__FILE__) unless caller;
