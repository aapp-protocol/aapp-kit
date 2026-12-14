package AAPP::T::Verb::Plan::Rename;

use strict;
use warnings;
use utf8;
use 5.026;

use AAPP::Doc::Plan ();
use AAPP::Tests     ();

# Each test_<name> sub is described by its line in lib/docs/verbs/plan.md. Run alone: perl -Ilib t/verb/plan/rename.t

sub fixture
{
    my ($self) = @_;
    $self->init_project();
    $self->hookless();
    return 1;
}

sub seed_plans
{
    my ($self) = @_;
    my $p1 = AAPP::Tests::plan_fixture(
        'Plan P-1: Old Name',
        [   Created                    => '2026-11-15',
            'Last Refined'             => '2026-11-15',
            'Target Issue / Milestone' => '#1',
            'Plan ID'                  => 'P-1',
            Changelog                  => 'Added: old name',
            Status                     => '📝 Refining',
            Base                       => 'none',
            Group                      => 'none'
        ],
        [ 'Change Log', AAPP::Tests::field_line( '2026-11-15', 'Drafted.' ) ]
    );
    AAPP::Tests::plan_write( '.plans/current/P1-old-name.md', $p1 );
    AAPP::Tests::plan_write( '.plans/current/P2-taken.md',    AAPP::Tests::plan_fixture( 'Plan P-2: Existing', [ 'Plan ID' => 'P-2', Status => '📝 Refining' ] ) );
    AAPP::Tests::plan_write( '.plans/current/P1-taken.md',    AAPP::Tests::plan_fixture( 'Plan P-1: Collision', [] ) );
    AAPP::Tests::write_text(
        '.plans/ISSUES.md',
        "| # | Sev | Type | Date | Location | Symptom / Problem | Target Plan / Fix | Status |\n"
      . "| :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- |\n"
      . "| #1 | Medium | CORE | 2026-11-15 | `lib/x.pm` | keeps old observation | [P-1](current/P1-old-name.md) | 🔵 Planned |\n"
    );
    AAPP::Tests::write_text( '.plans/issues_road_map.md', "## 📋 Queued\n- #1 [P-1](current/P1-old-name.md)\n" );
    $self->git_or_die( 'stage seed',  AAPP::Git::Index::stage( [ 'current/P1-old-name.md', 'current/P2-taken.md', 'current/P1-taken.md', 'ISSUES.md', 'issues_road_map.md' ], { dir => '.plans' } ) );
    $self->git_or_die( 'commit seed', AAPP::Git::Index::commit( 'plan(draft): seed P-1 and P-2', { dir => '.plans', hooks => 0 } ) );
    return 1;
}

sub test_rename_refusals
{
    my ($self) = @_;
    seed_plans($self);
    foreach my $case (
        [ 'missing args',   [ 'rename', 'P-1' ] ],
        [ 'unknown plan',   [ 'rename', 'P-999', 'new-slug' ] ],
        [ 'empty slug',     [ 'rename', 'P-1', '---' ] ],
        [ 'plan word',      [ 'rename', 'P-1', 'commit' ] ],
        [ 'same name',      [ 'rename', 'P-1', 'old-name' ] ],
        [ 'existing file',  [ 'rename', 'P-1', 'taken' ] ],
    ) {
        my ( $label, $args ) = @$case;
        my $r = $self->verb_call( 'plan', @$args );
        $self->true_or_die( $r->{exit} != 0, "$label refused" );
    }

    AAPP::Tests::plan_hand_edit( '.plans/current/P1-old-name.md', ( AAPP::Doc::Plan->plan_read('.plans/current/P1-old-name.md') )[1]->text() . "\n" );
    my $dirty = $self->verb_call( 'plan', 'rename', 'P-1', 'clean-slug' );
    $self->true_or_die( $dirty->{exit} != 0, 'dirty uncommitted plan refused' );
    $self->true_or_die( -f '.plans/current/P1-old-name.md', 'plan file did not move on refusal' );
    return 1;
}

sub test_rename_moves_file_and_repairs_links
{
    my ($self) = @_;
    seed_plans($self);
    my ( undef, $gd ) = AAPP::Git::git_dir();
    AAPP::Tests::write_text( "$gd/aapp_active_plan", "P1-old-name.md\n" );

    my $r = $self->verb_call( 'plan', 'rename', 'P1-old-name.md', 'Fresh Slug!' );
    $self->eq_or_die( $r->{exit}, 0, 'rename succeeds: ' . $r->{err} );
    $self->true_or_die( !-f '.plans/current/P1-old-name.md',   'old plan file removed' );
    $self->true_or_die( -f '.plans/current/P1-fresh-slug.md',  'new normalized plan file created' );
    $self->match_or_die( AAPP::Tests::read_text('.plans/current/P1-fresh-slug.md'), qr/^# Plan P-1: Fresh Slug\b/m, 'H1 title updated to new slug' );

    my $issues = AAPP::Tests::read_text('.plans/ISSUES.md');
    $self->match_or_die( $issues, qr/keeps old observation.*current\/P1-fresh-slug\.md/, 'issue row relinked, observation untouched' );
    my $rm = AAPP::Tests::read_text('.plans/issues_road_map.md');
    $self->match_or_die( $rm, qr/current\/P1-fresh-slug\.md/, 'road-map link repaired' );
    $self->match_or_die( AAPP::Tests::read_text("$gd/aapp_active_plan"), qr/P1-fresh-slug/, 'active buffer updated' );
    my ( undef, $subj ) = AAPP::Git::History::message( 'HEAD', { dir => '.plans' } );
    $self->match_or_die( $subj, qr/\Aplan\(rename\): P-1 file renamed\n\nThe plan file is now current\/P1-fresh-slug\.md\./, 'rename commit subject and body' );
    return 1;
}

sub test_rename_long_slug_fits_subject
{
    my ($self) = @_;
    seed_plans($self);
    $self->ok_cmd( 'git', 'config', 'aapp.subjectMaxLen', '50' );
    my $slug = 'a-very-long-new-name-for-this-plan-that-overflows-the-subject';
    my $r    = $self->verb_call( 'plan', 'rename', 'P1-old-name.md', $slug );
    $self->eq_or_die( $r->{exit}, 0, 'a long slug still renames: ' . AAPP::Tests::output_text($r) );
    $self->true_or_die( -f ".plans/current/P1-$slug.md", 'the file has the whole slug' );
    my ( undef, $message ) = AAPP::Git::History::message( 'HEAD', { dir => '.plans' } );
    my ($subj) = split( /\n/, $message );
    $self->eq_or_die( $subj, 'plan(rename): P-1 file renamed', 'the subject says what happened, not cut' );
    $self->match_or_die( $message, qr/^The plan file is now current\/P1-\Q$slug\E\.md\.$/m, 'the body names the new file' );
    return 1;
}

AAPP::Tests::run_file(__FILE__) unless caller;
