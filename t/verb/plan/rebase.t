package AAPP::T::Verb::Plan::Rebase;

use strict;
use warnings;
use utf8;
use 5.026;

use AAPP::Tests ();

# Each test_<name> sub is described by its line in lib/docs/verbs/plan.md. Run alone: perl -Ilib t/verb/plan/rebase.t

sub fixture
{
    my ($self) = @_;
    $self->init_project();
    $self->hookless();
    return 1;
}

sub test_rebase_refusals
{
    my ($self) = @_;
    AAPP::Tests::plan_write( '.plans/current/P1-frozen.md', AAPP::Tests::plan_fixture( 'Plan P-1: Frozen', [ 'Plan ID' => 'P-1', Status => '🔷 Frozen',         Base => 'main' ] ) );
    AAPP::Tests::plan_write( '.plans/current/P2-nowt.md',   AAPP::Tests::plan_fixture( 'Plan P-2: No WT',  [ 'Plan ID' => 'P-2', Status => '⚡ In Development', Base => 'main' ] ) );
    AAPP::Tests::plan_write( '.plans/current/P3-nobase.md',
        AAPP::Tests::plan_fixture( 'Plan P-3: No Base', [ 'Plan ID' => 'P-3', Status => '⚡ In Development', Base => 'none', Worktree => '.workspace/P3' ] ) );
    $self->git_or_die( 'stage seed',  AAPP::Git::Index::stage( [ 'current/P1-frozen.md', 'current/P2-nowt.md', 'current/P3-nobase.md' ], { dir => '.plans' } ) );
    $self->git_or_die( 'commit seed', AAPP::Git::Index::commit( 'plan(draft): seed rebase refusals', { dir => '.plans', hooks => 0 } ) );

    foreach my $pid (qw(P-1 P-2 P-3 P-999)) {
        my $r = $self->verb_call( 'plan', 'rebase', $pid );
        $self->true_or_die( $r->{exit} != 0, "rebase $pid refused" );
    }
    return 1;
}

sub test_rebase_stashes_rebases_and_resolves_conflict
{
    my ($self) = @_;
    $self->git_or_die( 'wt P1', AAPP::Git::Worktree::worktree_add( '.workspace/P1', 'plan/P1-rb', { base => 'main' } ) );
    my ( undef, $base_sha ) = AAPP::Git::Refs::short('main');
    AAPP::Tests::plan_write( '.plans/current/P1-rb.md',
        AAPP::Tests::plan_fixture( 'Plan P-1: Rebase', [ 'Plan ID' => 'P-1', Status => '⚡ In Development', Base => "`$base_sha` (main)", Worktree => '.workspace/P1 (plan/P1-rb)' ] ) );
    $self->git_or_die( 'stage P1',  AAPP::Git::Index::stage( ['current/P1-rb.md'], { dir => '.plans' } ) );
    $self->git_or_die( 'commit P1', AAPP::Git::Index::commit( 'plan(start): P-1', { dir => '.plans', hooks => 0 } ) );

    # Advance main on a disjoint file, add commit + uncommitted file in worktree
    $self->commit_in( '.', 'upstream.txt', "u1\n", 'upstream change' );
    $self->commit_in( '.workspace/P1', 'work.txt', "w1\n", 'plan work' );
    AAPP::Tests::write_text( '.workspace/P1/dirty.txt', "keep me\n" );

    my $clean = $self->verb_call( 'plan', 'rebase', 'P-1' );
    $self->eq_or_die( $clean->{exit}, 0, 'clean rebase succeeds: ' . $clean->{err} );
    $self->true_or_die( -f '.workspace/P1/upstream.txt', 'upstream file rebased in' );
    $self->true_or_die( -f '.workspace/P1/dirty.txt',    'uncommitted work restored' );
    my ( undef, $main_sha ) = AAPP::Git::Refs::short( 'main', { dir => '.' } );
    $self->true_or_die( scalar( AAPP::Tests::read_text('.plans/current/P1-rb.md') =~ /\*\*Base:\*\*\s+`\Q$main_sha\E`\s+\(main\)/ ), 'clean rebase updates Base SHA' );

    # Conflicting put-back of tracked dirty.txt
    $self->commit_in( '.', 'dirty.txt', "main dirty\n", 'main dirty' );
    AAPP::Tests::write_text( '.workspace/P1/dirty.txt', "branch uncommitted\n" );
    $self->git_or_die( 'stage branch dirty', AAPP::Git::Index::stage( ['dirty.txt'], { dir => '.workspace/P1' } ) );
    my $conf = $self->verb_call( 'plan', 'rebase', 'P-1' );
    $self->true_or_die( $conf->{exit} != 0, 'conflicting put-back stops with exit 1' );

    AAPP::Tests::write_text( '.workspace/P1/dirty.txt', "resolved dirty\n" );
    $self->git_or_die( 'stage resolved', AAPP::Git::Index::stage( ['dirty.txt'], { dir => '.workspace/P1' } ) );

    my $finish = $self->verb_call( 'plan', 'rebase', 'P-1' );
    $self->eq_or_die( $finish->{exit}, 0, 'second-run rebase finishes and drops stash: ' . $finish->{err} );
    $self->eq_or_die( AAPP::Tests::read_text('.workspace/P1/dirty.txt'), "resolved dirty\n", 'resolved work preserved after conflict resolution' );
    ( undef, $main_sha ) = AAPP::Git::Refs::short( 'main', { dir => '.' } );
    $self->true_or_die( scalar( AAPP::Tests::read_text('.plans/current/P1-rb.md') =~ /\*\*Base:\*\*\s+`\Q$main_sha\E`\s+\(main\)/ ), 'conflict-resolved rebase updates Base SHA' );
    return 1;
}

AAPP::Tests::run_file(__FILE__) unless caller;
