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

# Usage     : my $text = dev_plan($self, $commits)
# Purpose   : P-1 in development in its worktree .workspace/P1 (branch plan/P1-rb, from main),
#             committed in .plans, with the Commits value given.
# Returns   : The plan file.
sub dev_plan
{
    my ( $self, $commits ) = @_;
    my ( undef, $base_sha ) = AAPP::Git::Refs::short('main');
    my $pf = '.plans/current/P1-rb.md';
    AAPP::Tests::plan_write( $pf,
        AAPP::Tests::plan_fixture( 'Plan P-1: Rebase', [ 'Plan ID' => 'P-1', Status => '⚡ In Development', Base => "`$base_sha` (main)", Worktree => '.workspace/P1 (plan/P1-rb)', Commits => $commits ] ) );
    $self->git_or_die( 'stage P1',  AAPP::Git::Index::stage( ['current/P1-rb.md'], { dir => '.plans' } ) );
    $self->git_or_die( 'commit P1', AAPP::Git::Index::commit( 'plan(start): P-1', { dir => '.plans', hooks => 0 } ) );
    return $pf;
}

# Usage     : my $text = hand_edited($pf)
# Purpose   : An uncommitted hand edit of the plan: a Change Log line written outside the kit.
# Returns   : The edited text.
sub hand_edited
{
    my ($pf) = @_;
    my $text = AAPP::Tests::read_text($pf) . "* **2026-11-23:** a note by hand.\n";
    AAPP::Tests::plan_hand_edit( $pf, $text );
    return $text;
}

# Usage     : my $pf = clashing_plan($self)
# Purpose   : P-1 in development with two commits, on a.txt and on b.txt, that each clash with a commit
#             on main, and an uncommitted file dirty.txt.
# Returns   : The plan file.
sub clashing_plan
{
    my ($self) = @_;
    $self->commit_in( '.', 'a.txt', "a\n", 'a is there' );
    $self->commit_in( '.', 'b.txt', "b\n", 'b is there' );
    $self->git_or_die( 'wt P1', AAPP::Git::Worktree::worktree_add( '.workspace/P1', 'plan/P1-rb', { base => 'main' } ) );
    my $pf = dev_plan( $self, 'none' );
    $self->commit_in( '.workspace/P1', 'a.txt', "plan a\n", 'plan on a' );
    $self->commit_in( '.workspace/P1', 'b.txt', "plan b\n", 'plan on b' );
    $self->commit_in( '.', 'a.txt', "main a\n", 'main on a' );
    $self->commit_in( '.', 'b.txt', "main b\n", 'main on b' );
    AAPP::Tests::write_text( '.workspace/P1/dirty.txt', "keep me\n" );
    return $pf;
}

# Usage     : resolve($self, 'a.txt')
# Purpose   : Resolves a conflict in P-1's worktree: the file written and staged.
# Returns   : 1
sub resolve
{
    my ( $self, $file ) = @_;
    AAPP::Tests::write_text( ".workspace/P1/$file", "both\n" );
    $self->ok_cmd( 'git', '-C', '.workspace/P1', 'add', $file );
    return 1;
}

# Usage     : my $sha = rev_of($self, 'plan/P1-rb')
# Purpose   : The full commit id a revision names.
# Returns   : The id.
sub rev_of
{
    my ( $self, $rev ) = @_;
    return $self->ok_cmd( 'git', 'rev-parse', $rev )->{out} =~ s/\s+\z//r;
}

# Usage     : base_held_or_die($self, $pf)
# Purpose   : Checks the plan's Base names main's tip and that the plan branch holds it.
# Returns   : 1
sub base_held_or_die
{
    my ( $self, $pf ) = @_;
    my ( undef, $main ) = AAPP::Git::Refs::short( 'main', { dir => '.' } );
    $self->match_or_die( AAPP::Tests::read_text($pf), qr/\*\*Base:\*\*\s+`\Q$main\E`\s+\(main\)/, 'Base names the tip of main' );
    $self->ok_cmd( 'git', 'merge-base', '--is-ancestor', $main, 'plan/P1-rb' );
    return 1;
}

sub test_rebase_conflict_waits_then_finishes
{
    my ($self) = @_;
    my $pf  = clashing_plan($self);
    my $old = AAPP::Tests::read_text($pf);
    my $r   = $self->verb_call( 'plan', 'rebase', 'P-1' );
    $self->true_or_die( $r->{exit} != 0, 'the first conflict stops', $r->{out} . $r->{err} );
    foreach my $part ( 'The rebase of plan/P1-rb onto main waits in .workspace/P1', 'plan on a:', 'a.txt (line 1)', 'main on a', "'aapp plan rebase P-1' again", "'aapp plan rebase P-1 abort'" ) {
        $self->true_or_die( index( $r->{err}, $part ) >= 0, "the message holds: $part", $r->{err} );
    }
    $self->match_or_die( AAPP::Tests::read_text('.workspace/P1/a.txt'), qr/^<{7} /m, 'the markers are in the worktree' );
    $self->true_or_die( !-e '.workspace/P1/dirty.txt', 'the uncommitted work stays set aside' );
    $self->eq_or_die( AAPP::Tests::read_text($pf), $old, 'the plan is untouched while it waits' );

    $r = $self->verb_call( 'plan', 'rebase', 'P-1' );
    $self->true_or_die( $r->{exit} != 0, 'an unresolved run is refused' );
    $self->match_or_die( $r->{err}, qr/still has unmerged files:\n     a\.txt/, 'naming the file' );

    resolve( $self, 'a.txt' );
    $r = $self->verb_call( 'plan', 'rebase', 'P-1' );
    $self->true_or_die( $r->{exit} != 0, 'the second conflict stops the second run' );
    $self->match_or_die( $r->{err}, qr/plan on b:\n     b\.txt \(line 1\)\n        [0-9a-f]+ main on b/, 'naming the second commit and its clash' );

    resolve( $self, 'b.txt' );
    $r = $self->verb_call( 'plan', 'rebase', 'P-1' );
    $self->eq_or_die( $r->{exit}, 0, 'the third run finishes: ' . $r->{err} );
    $self->event_or_die( $r, 'plan', 'rebase', id => 'P-1', moved => 1 );
    base_held_or_die( $self, $pf );
    $self->eq_or_die( AAPP::Tests::read_text('.workspace/P1/dirty.txt'), "keep me\n", 'the uncommitted work is back' );
    $self->eq_or_die( $self->ok_cmd( 'git', 'log', '--format=%s', 'main..plan/P1-rb' )->{out}, "plan on b\nplan on a\n", 'both commits are on main' );
    return 1;
}

sub test_rebase_refuses_staged_markers
{
    my ($self) = @_;
    my $pf  = clashing_plan($self);
    my $old = AAPP::Tests::read_text($pf);
    my $tip = rev_of( $self, 'plan/P1-rb' );
    $self->verb_call( 'plan', 'rebase', 'P-1' );
    $self->ok_cmd( 'git', '-C', '.workspace/P1', 'add', 'a.txt' );
    my $r = $self->verb_call( 'plan', 'rebase', 'P-1' );
    $self->true_or_die( $r->{exit} != 0, 'staged markers are refused', $r->{out} . $r->{err} );
    foreach my $part ( "still has conflict markers in staged files:\n     a.txt (line 1)\n", "'aapp plan rebase P-1' again", "'aapp plan rebase P-1 abort'" ) {
        $self->true_or_die( index( $r->{err}, $part ) >= 0, "the message holds: $part", $r->{err} );
    }
    $self->eq_or_die( rev_of( $self, 'plan/P1-rb' ), $tip, 'the branch is untouched' );
    $self->eq_or_die( AAPP::Tests::read_text($pf), $old, 'so is the plan' );
    return 1;
}

sub test_rebase_parent_moved_while_waiting
{
    my ($self) = @_;
    my $pf = clashing_plan($self);
    $self->verb_call( 'plan', 'rebase', 'P-1' );
    $self->commit_in( '.', 'late.txt', "late\n", 'main moves on' );
    resolve( $self, 'a.txt' );
    $self->verb_call( 'plan', 'rebase', 'P-1' );
    resolve( $self, 'b.txt' );
    my $r = $self->verb_call( 'plan', 'rebase', 'P-1' );
    $self->eq_or_die( $r->{exit}, 0, 'the last run finishes: ' . $r->{err} );
    base_held_or_die( $self, $pf );
    $self->true_or_die( -f '.workspace/P1/late.txt', "the parent's new commit is in the branch" );
    $self->eq_or_die( AAPP::Tests::read_text('.workspace/P1/dirty.txt'), "keep me\n", 'the uncommitted work is back' );
    return 1;
}

sub test_rebase_abort_undoes_waiting_rebase
{
    my ($self) = @_;
    my $pf  = clashing_plan($self);
    my $old = AAPP::Tests::read_text($pf);
    my $tip = rev_of( $self, 'plan/P1-rb' );
    my $r   = $self->verb_call( 'plan', 'rebase', 'P-1', 'abort' );
    $self->true_or_die( $r->{exit} != 0, 'abort with no rebase in progress is refused' );
    $self->match_or_die( $r->{err}, qr/no rebase .*in \.workspace\/P1/i, 'saying so' );
    $self->eq_or_die( rev_of( $self, 'plan/P1-rb' ), $tip, 'the branch is untouched' );
    $self->true_or_die( -f '.workspace/P1/dirty.txt', 'so is the work' );

    $self->verb_call( 'plan', 'rebase', 'P-1' );
    resolve( $self, 'a.txt' );
    $self->verb_call( 'plan', 'rebase', 'P-1' );
    $r = $self->verb_call( 'plan', 'rebase', 'P-1', 'abort' );
    $self->eq_or_die( $r->{exit}, 0, 'abort at the second conflict: ' . $r->{err} );
    $self->eq_or_die( $self->ok_cmd( 'git', '-C', '.workspace/P1', 'symbolic-ref', '--short', 'HEAD' )->{out}, "plan/P1-rb\n", 'the branch is checked out' );
    $self->eq_or_die( rev_of( $self, 'plan/P1-rb' ), $tip, 'at its tip' );
    $self->eq_or_die( AAPP::Tests::read_text('.workspace/P1/dirty.txt'), "keep me\n", 'the uncommitted work is back' );
    $self->eq_or_die( AAPP::Tests::read_text($pf), $old, 'the plan is as it was' );
    return 1;
}

sub test_rebase_refuses_dirty_plan
{
    my ($self) = @_;
    $self->git_or_die( 'wt P1', AAPP::Git::Worktree::worktree_add( '.workspace/P1', 'plan/P1-rb', { base => 'main' } ) );
    my $pf = dev_plan( $self, 'none' );
    $self->commit_in( '.', 'upstream.txt', "u1\n", 'upstream change' );
    my $text = hand_edited($pf);
    my $r    = $self->verb_call( 'plan', 'rebase', 'P-1' );
    $self->true_or_die( $r->{exit} != 0, 'refused', $r->{err} );
    $self->true_or_die( index( $r->{out} . $r->{err}, "has uncommitted edits; commit them with 'aapp plan commit P-1" ) >= 0, 'naming aapp plan commit', $r->{out} . $r->{err} );
    $self->true_or_die( !-f '.workspace/P1/upstream.txt', 'nothing rebased' );
    $self->eq_or_die( AAPP::Tests::read_text($pf), $text, 'the plan as it was' );
    return 1;
}

sub test_rebase_accepts_implemented_plan
{
    my ($self) = @_;
    $self->git_or_die( 'wt P1', AAPP::Git::Worktree::worktree_add( '.workspace/P1', 'plan/P1-rb', { base => 'main' } ) );
    my $pf = dev_plan( $self, 'none' );
    AAPP::Tests::plan_set( $pf, Status => '🏁 Implemented' );
    $self->ok_cmd( 'git', '-C', '.plans', 'commit', '-qam', 'P-1 implemented' );
    $self->commit_in( '.', 'upstream.txt', "u1\n", 'upstream change' );
    my $r = $self->verb_call( 'plan', 'rebase', 'P-1' );
    $self->eq_or_die( $r->{exit}, 0, 'an implemented plan rebases: ' . $r->{out} . $r->{err} );
    $self->true_or_die( -f '.workspace/P1/upstream.txt', 'upstream file rebased in' );
    return 1;
}

sub test_rebase_group_names_group_merge
{
    my ($self) = @_;
    my ($gid) = $self->group_drafted('rbgroup');
    my $r = $self->verb_call( 'plan', 'rebase', $gid );
    $self->true_or_die( $r->{exit} != 0, 'a group is refused', $r->{out} . $r->{err} );
    $self->true_or_die( index( $r->{out} . $r->{err}, "aapp group merge $gid" ) >= 0, 'naming aapp group merge', $r->{out} . $r->{err} );
    return 1;
}

sub test_post_rewrite_dirty_plan_warns_and_logs
{
    my ($self) = @_;
    $self->git_or_die( 'wt P1', AAPP::Git::Worktree::worktree_add( '.workspace/P1', 'plan/P1-rb', { base => 'main' } ) );
    $self->commit_in( '.workspace/P1', 'a.txt', "a\n", 'work a' );
    my ( undef, $old ) = AAPP::Git::Refs::rev( 'HEAD', { dir => '.workspace/P1' } );
    my ( undef, $old_short ) = AAPP::Git::Refs::short( $old, { dir => '.workspace/P1' } );
    my $pf = dev_plan( $self, AAPP::Doc::Head::commits_render($old_short) );
    $self->commit_in( '.workspace/P1', 'b.txt', "b\n", 'work b' );
    my ( undef, $new ) = AAPP::Git::Refs::rev( 'HEAD', { dir => '.workspace/P1' } );
    my ( undef, $gd ) = AAPP::Git::git_dir( { dir => '.workspace/P1' } );
    AAPP::Tests::write_text( "$gd/aapp_active_plan", "P-1\n" );
    my $text = hand_edited($pf);
    my $r = $self->in_dir( '.workspace/P1', sub { $self->perl_call( { stdin => "$old $new\n" }, 'AAPP::Hooks::PostRewrite', 'run', 'AAPP::Hooks::PostRewrite', 'amend' ) } );
    $self->true_or_die( index( $r->{err}, 'P-1 has uncommitted edits; its Commits were not rewritten after the amend' ) >= 0, 'it warns', $r->{err} );
    $self->true_or_die( index( $r->{err}, "aapp plan commit P-1" ) >= 0, 'naming the repair', $r->{err} );
    $self->eq_or_die( AAPP::Tests::read_text($pf), $text, 'the plan left as it was' );
    $self->event_or_die( $r, 'commits', 'record', status => 'refused', reason => 'uncommitted', plan_id => 'P-1' );
    return 1;
}

AAPP::Tests::run_file(__FILE__) unless caller;
