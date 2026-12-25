package AAPP::T::Verb::Plan::Queue;

use strict;
use warnings;
use utf8;
use 5.026;

use AAPP::Constants qw(RETURN_OK);
use AAPP::Tests ();

# Each test_<name> sub is described by its line in lib/docs/verbs/plan.md. Run alone: perl -Ilib t/verb/plan/queue.t

sub fixture
{
    my ($self) = @_;
    $self->init_project();
    $self->hookless();
    AAPP::Tests::plan_write( '.plans/current/P1-alpha.md', AAPP::Tests::plan_fixture( 'Plan P-1: Alpha', [ 'Plan ID' => 'P-1', Status => '📝 Refining' ] ) );
    AAPP::Tests::plan_write( '.plans/current/P2-beta.md',  AAPP::Tests::plan_fixture( 'Plan P-2: Beta',  [ 'Plan ID' => 'P-2', Status => '🔷 Frozen' ] ) );
    $self->git_or_die( 'stage seed',  AAPP::Git::Index::stage( [ 'current/P1-alpha.md', 'current/P2-beta.md' ], { dir => '.plans' } ) );
    $self->git_or_die( 'commit seed', AAPP::Git::Index::commit( 'plan(draft): seed queue fixture', { dir => '.plans', hooks => 0 } ) );
    return 1;
}

sub test_queue_refusals
{
    my ($self) = @_;
    foreach my $args (
        [ 'queue' ],
        [ 'queue', 'P-999' ],
        [ 'queue', 'P-1', 'bogus' ],
        [ 'queue', 'P-1', 'before' ],
        [ 'queue', 'P-1', 'before', 'P-1' ],
        [ 'queue', 'P-1', 'before', 'P-2' ],
        [ 'queue', 'P-1', 'remove' ],
    ) {
        my $r = $self->verb_call( 'plan', @$args );
        $self->true_or_die( $r->{exit} != 0, "queue @$args refused" );
    }
    return 1;
}

sub test_queue_seeds_places_moves_and_removes
{
    my ($self) = @_;
    unlink('.plans/plans_road_map.md');
    my $r1 = $self->verb_call( 'plan', 'queue', 'P-1', 'top' );
    $self->eq_or_die( $r1->{exit}, 0, 'queue top seeds and adds P-1: ' . $r1->{err} );
    $self->match_or_die( subject(), qr/^plan\(queue\): P-1 top$/, 'the queue commit names its event' );
    my $r2 = $self->verb_call( 'plan', 'queue', 'P-2', 'before', 'P-1' );
    $self->eq_or_die( $r2->{exit}, 0, 'queue before places P-2 above P-1: ' . $r2->{err} );
    $self->match_or_die( subject(), qr/^plan\(queue\): P-2 before P-1$/, 'the before commit names its event' );

    my $rm = AAPP::Tests::read_text('.plans/plans_road_map.md');
    $self->match_or_die( $rm, qr/### 🔺 Top.*- `P-2` Beta.*- `P-1` Alpha/s, 'P-2 placed before P-1 under Top' );

    my $same = $self->verb_call( 'plan', 'queue', 'P-1', 'top' );
    $self->true_or_die( $same->{exit} != 0, 'already at that level refused' );

    my $r3 = $self->verb_call( 'plan', 'queue', 'P-1', 'low' );
    $self->eq_or_die( $r3->{exit}, 0, 'queue low moves P-1: ' . $r3->{err} );
    $rm = AAPP::Tests::read_text('.plans/plans_road_map.md');
    $self->match_or_die( $rm, qr/### Low.*- `P-1` Alpha/s, 'P-1 moved under Low' );

    my $r4 = $self->verb_call( 'plan', 'queue', 'P-1', 'remove' );
    $self->eq_or_die( $r4->{exit}, 0, 'queue remove deletes P-1: ' . $r4->{err} );
    $self->match_or_die( subject(), qr/^plan\(queue\): P-1 removed$/, 'the remove commit names its event' );
    $rm = AAPP::Tests::read_text('.plans/plans_road_map.md');
    $self->true_or_die( $rm !~ /`P-1`/, 'P-1 removed from road map' );
    return 1;
}

sub test_queue_ignores_corrections_section
{
    my ($self) = @_;
    $self->eq_or_die( $self->verb_call( 'plan', 'queue', 'P-1', 'top' )->{exit}, 0, 'P-1 queued' );
    my $corrections = "\n## 🔧 Corrections\n- `P-152` C1 · by `P-210`\n- `P-90` C2 · by —\n";
    AAPP::Tests::write_text( '.plans/plans_road_map.md', AAPP::Tests::read_text('.plans/plans_road_map.md') . $corrections );
    $self->ok_cmd( 'git', '-C', '.plans', 'commit', '-qm', 'test: corrections', '--no-verify', '--', 'plans_road_map.md' );
    my $ids = $self->perl_call( {}, 'AAPP::Plan', 'queue_entries' )->{ret};
    $self->eq_or_die( join( ',', map { $_->{id} } @{$ids} ), 'P-1', 'queue_entries reads the Queued section only' );
    $self->eq_or_die( $self->verb_call( 'plan', 'queue', 'P-2', 'before', 'P-1' )->{exit}, 0, 'a reorder' );
    my $rm = AAPP::Tests::read_text('.plans/plans_road_map.md');
    $self->true_or_die( index( $rm, $corrections ) >= 0, 'the reorder keeps the Corrections lines', $rm );
    $self->match_or_die( $rm, qr/### 🔺 Top\n- `P-2` Beta[^\n]*\n- `P-1` Alpha/, 'and reorders the Queued section' );
    return 1;
}

sub test_corrections_read_and_write
{
    my ($self) = @_;
    $self->eq_or_die( $self->verb_call( 'plan', 'queue', 'P-1', 'top' )->{exit}, 0, 'P-1 queued' );
    my $before = AAPP::Tests::read_text('.plans/plans_road_map.md') =~ s/\n+## 🔧 Corrections\n*\z/\n/r;
    AAPP::Tests::write_text( '.plans/plans_road_map.md', $before );
    $self->true_or_die( $before !~ /^## 🔧 Corrections$/m, 'a queue seeded before the Corrections section', $before );
    my $none = $self->perl_call( {}, 'AAPP::Plan', 'corrections' )->{ret};
    $self->eq_or_die( scalar( @{$none} ), 0, 'no section: no corrections' );
    my $set = $self->perl_call( {}, 'AAPP::Plan', 'correction_set', { plan_id => 'P-152', correction => 1, by => 'P-210' }, { plan_id => 'P-90', correction => 2, by => '—' } );
    $self->eq_or_die( $set->{ret}[0], RETURN_OK, 'correction_set writes: ' . $set->{err} );
    my $rm = AAPP::Tests::read_text('.plans/plans_road_map.md');
    $self->eq_or_die( $rm, $before . "\n## 🔧 Corrections\n- `P-152` C1 · by `P-210`\n- `P-90` C2 · by —\n", 'the section added at the end; Queued byte-identical' );
    my $got = $self->perl_call( {}, 'AAPP::Plan', 'corrections' )->{ret};
    $self->eq_or_die( join( ' ', map {"$_->{plan_id}:$_->{correction}:$_->{by}"} @{$got} ), 'P-152:1:P-210 P-90:2:—', 'corrections reads each line back' );
    $set = $self->perl_call( {}, 'AAPP::Plan', 'correction_set', { plan_id => 'P-90', correction => 2, by => '—' } );
    $self->eq_or_die( AAPP::Tests::read_text('.plans/plans_road_map.md'), $before . "\n## 🔧 Corrections\n- `P-90` C2 · by —\n", 'a rewrite changes the section only' );
    $self->eq_or_die( scalar( @{ $self->perl_call( {}, 'AAPP::Plan', 'queue_entries' )->{ret} } ), 1, 'the queue still holds P-1' );
    return 1;
}

# Usage     : my $subject = subject()
# Purpose   : The subject of the plans worktree's last commit.
# Returns   : The subject line.
sub subject
{
    my ( undef, $message ) = AAPP::Git::History::message( 'HEAD', { dir => '.plans' } );
    return ( split( /\n/, $message // '' ) )[0] // '';
}

AAPP::Tests::run_file(__FILE__) unless caller;
