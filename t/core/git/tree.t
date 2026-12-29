package AAPP::T::Core::Git::Tree;

use strict;
use warnings;
use utf8;
use 5.026;

use AAPP::Constants qw(RETURN_OK RETURN_FAIL TEST_DEFAULT_BRANCH);
use AAPP::Tests ();

# Each test_<name> sub is described by its line in lib/docs/core/git.md. Run alone: prove -l t/core/git/tree.t
# Each test gets its own copy of a repository with one commit; AAPP::Git::Tree is called in-process and
# checked against git's own answers.

# Usage     : fixture($self)
# Purpose   : A repository with one commit of a.txt, in the module's fixture directory.
# Returns   : 1
sub fixture
{
    my ($self) = @_;
    $self->init_repo();
    $self->commit_in( '.', 'a.txt', "one\ntwo\nthree\n", 'first' );
    return 1;
}

# Usage     : my $text = git_out($self, @args)
# Purpose   : git's own answer, trailing white space removed.
# Returns   : The text.
sub git_out
{
    my ( $self, @args ) = @_;
    return $self->ok_cmd( 'git', @args )->{out} =~ s/\s+\z//r;
}

# Usage     : no_operation_or_die($self, 'after a merge conflict')
# Purpose   : Dies when a merge or rebase is left in progress, or the work tree is not clean.
# Returns   : 1
sub no_operation_or_die
{
    my ( $self, $when ) = @_;
    my $git_dir = git_out( $self, 'rev-parse', '--absolute-git-dir' );
    foreach my $mark (qw(MERGE_HEAD rebase-merge rebase-apply)) {
        $self->true_or_die( !-e "$git_dir/$mark", "no $mark $when" );
    }
    $self->eq_or_die( git_out( $self, 'status', '--porcelain', '--untracked-files=no' ), '', "a clean work tree $when" );
    return 1;
}

sub test_stash_by_id
{
    my ($self) = @_;
    require AAPP::Git::Tree;
    AAPP::Tests::write_text( 'a.txt', "mine\n" );
    AAPP::Tests::write_text( 'mine.txt', "untracked\n" );
    my ( $rc, $mine ) = AAPP::Git::Tree::stash_push('aapp-test-mine');
    $self->eq_or_die( $rc, RETURN_OK, 'stash pushed' );
    $self->eq_or_die( $mine, git_out( $self, 'rev-parse', 'stash@{0}' ), 'its commit id is returned' );
    $self->true_or_die( !-e 'mine.txt', 'untracked files go with it' );
    AAPP::Tests::write_text( 'a.txt', "other session\n" );
    $self->ok_cmd( 'git', 'stash', 'push', '-q', '-m', 'another session' );
    my $other = git_out( $self, 'rev-parse', 'stash@{0}' );
    ($rc) = AAPP::Git::Tree::stash_apply($mine);
    $self->eq_or_die( $rc, RETURN_OK, 'applied by its id' );
    $self->eq_or_die( AAPP::Tests::read_text('a.txt'), "mine\n", 'its own work is back, not the newer entry' );
    $self->true_or_die( -e 'mine.txt', 'its untracked file is back' );
    ($rc) = AAPP::Git::Tree::stash_drop($mine);
    $self->eq_or_die( $rc, RETURN_OK, 'dropped by its id' );
    $self->eq_or_die( git_out( $self, 'stash', 'list', '--format=%H' ), $other, 'the other session\'s entry stays' );
    $self->ok_cmd( 'git', 'checkout', '-q', '--', 'a.txt' );
    unlink('mine.txt') or die "unlink: $!";
    ( $rc, $mine ) = AAPP::Git::Tree::stash_push('aapp-test-clean');
    $self->eq_or_die( "$rc '$mine'", RETURN_OK . " ''", 'nothing to set aside: an empty answer' );
    ( $rc, $mine ) = AAPP::Git::Tree::stash_push('another session');
    $self->eq_or_die( "$rc '$mine'", RETURN_OK . " ''", 'nothing to set aside: an older entry with the message is not taken' );
    return 1;
}

sub test_merge_file_clean_and_conflict
{
    my ($self) = @_;
    require AAPP::Git::Tree;
    my $base   = "## Modüle 🧩\none\ntwo\nthree\nfour\nfive\n";
    my %labels = ( labels => [ 'P-9', 'base', 'develop' ] );
    my ( $rc, $m ) = AAPP::Git::Tree::merge_file( $base =~ s/one/mine/r, $base, $base =~ s/five/theirs/r, \%labels );
    $self->eq_or_die( "$rc $m->{conflicts}", RETURN_OK . ' 0', 'changes apart merge clean' );
    $self->eq_or_die( $m->{text}, "## Modüle 🧩\nmine\ntwo\nthree\nfour\ntheirs\n", 'both are in the text, non-ASCII intact' );
    ( $rc, $m ) = AAPP::Git::Tree::merge_file( $base =~ s/two/mine/r, $base, $base =~ s/two/theirs/r, \%labels );
    $self->eq_or_die( "$rc $m->{conflicts}", RETURN_OK . ' 1', 'a conflict is an answer, not a failure' );
    $self->match_or_die( $m->{text}, qr/^<<<<<<< P-9\nmine\n=======\ntheirs\n>>>>>>> develop$/m, 'its markers name the sides' );
    ( $rc, $m ) = AAPP::Git::Tree::merge_file( "a\0b\n", "x\0y\n", "c\0d\n", \%labels );
    $self->eq_or_die( "$rc $m->{text}", RETURN_FAIL . ' ', 'a text git cannot merge fails' );
    $self->true_or_die( AAPP::Git::last_error() ne '', 'with git\'s message' );
    return 1;
}

sub test_squash_merge_rebase
{
    my ($self) = @_;
    require AAPP::Git::Tree;
    my $main = TEST_DEFAULT_BRANCH;
    $self->ok_cmd( 'git', 'checkout', '-q', '-b', 'work' );
    $self->commit_in( '.', 'w1.txt', "w1\n", 'work one' );
    $self->commit_in( '.', 'w2.txt', "w2\n", 'work two' );
    $self->ok_cmd( 'git', 'checkout', '-q', $main );
    $self->ok_cmd( 'git', 'branch', 'squashed' );
    $self->ok_cmd( 'git', 'checkout', '-q', 'squashed' );
    my ( $rc, $sha ) = AAPP::Git::Tree::squash( 'work', 'one commit for work' );
    $self->eq_or_die( $rc, RETURN_OK, 'squash' );
    $self->eq_or_die( $sha, git_out( $self, 'rev-parse', 'HEAD' ), 'squash returns the commit it made' );
    $self->eq_or_die( git_out( $self, 'rev-list', '--count', "$main..HEAD" ), '1', 'one commit' );
    $self->eq_or_die( git_out( $self, 'log', '-1', '--format=%s' ), 'one commit for work', 'with the message given' );
    $self->eq_or_die( git_out( $self, 'show', '--name-only', '--format=', 'HEAD' ), "w1.txt\nw2.txt", 'holding the branch\'s changes' );
    $self->ok_cmd( 'git', 'checkout', '-q', $main );
    my $conflicts;
    ( $rc, $conflicts ) = AAPP::Git::Tree::merge( 'work', { ff_only => 1 } );
    $self->eq_or_die( "$rc " . scalar( @{$conflicts} ), RETURN_OK . ' 0', 'fast-forward merge' );
    $self->eq_or_die( git_out( $self, 'rev-parse', 'HEAD' ), git_out( $self, 'rev-parse', 'work' ), 'the branch moved to work' );
    $self->ok_cmd( 'git', 'checkout', '-q', '-b', 'late', 'HEAD~2' );
    $self->commit_in( '.', 'late.txt', "late\n", 'late work' );
    my $stop;
    ( $rc, $stop ) = AAPP::Git::Tree::rebase($main);
    $self->eq_or_die( "$rc " . scalar( @{ $stop->{conflicts} } ) . " '$stop->{stopped}'", RETURN_OK . " 0 ''", 'rebase' );
    $self->eq_or_die( git_out( $self, 'rev-parse', 'HEAD~1' ), git_out( $self, 'rev-parse', $main ), 'the branch sits on top of its new base' );
    $self->ok_cmd( 'git', 'checkout', '-q', '-b', 'clash', "$main~2" );
    $self->commit_in( '.', 'a.txt', "clash\n", 'clash on a' );
    $self->ok_cmd( 'git', 'checkout', '-q', 'late' );
    $self->commit_in( '.', 'a.txt', "late change\n", 'late on a' );
    my $before = git_out( $self, 'rev-parse', 'HEAD' );
    ( $rc, $conflicts ) = AAPP::Git::Tree::merge('clash');
    $self->eq_or_die( "$rc " . join( ',', @{$conflicts} ), RETURN_FAIL . ' a.txt', 'a merge conflict fails, naming the file' );
    no_operation_or_die( $self, 'after a merge conflict' );
    $self->eq_or_die( git_out( $self, 'rev-parse', 'HEAD' ), $before, 'the branch is where it was after the merge' );
    ( $rc, $stop ) = AAPP::Git::Tree::rebase('clash');
    $self->eq_or_die( "$rc " . join( ',', @{ $stop->{conflicts} } ), RETURN_FAIL . ' a.txt', 'a rebase conflict fails, naming the file' );
    $self->match_or_die( $stop->{stopped}, qr/\A[0-9a-f]{4,} late on a\z/, 'and the commit it stopped at' );
    no_operation_or_die( $self, 'after a rebase conflict' );
    $self->eq_or_die( git_out( $self, 'rev-parse', 'HEAD' ), $before, 'the branch is where it was after the rebase' );
    ( $rc, $sha ) = AAPP::Git::Tree::squash( 'clash', 'squash that clashes' );
    $self->eq_or_die( "$rc '$sha'", RETURN_FAIL . " ''", 'a squash conflict fails' );
    no_operation_or_die( $self, 'after a squash conflict' );
    $self->eq_or_die( git_out( $self, 'rev-parse', 'HEAD' ), $before, 'the branch is where it was after the squash' );
    return 1;
}

sub test_rebase_keep_continue_abort
{
    my ($self) = @_;
    require AAPP::Git::Tree;
    my $main = TEST_DEFAULT_BRANCH;
    $self->commit_in( '.', 'b.txt', "b\n", 'b is there' );
    $self->ok_cmd( 'git', 'checkout', '-q', '-b', 'kept' );
    my $one = $self->commit_in( '.', 'a.txt', "kept a\n", 'kept on a' );
    my $two = $self->commit_in( '.', 'b.txt', "kept b\n", 'kept on b' );
    $self->ok_cmd( 'git', 'checkout', '-q', $main );
    $self->commit_in( '.', 'a.txt', "main a\n", 'main on a' );
    $self->commit_in( '.', 'b.txt', "main b\n", 'main on b' );
    $self->ok_cmd( 'git', 'checkout', '-q', 'kept' );
    my $git_dir = git_out( $self, 'rev-parse', '--absolute-git-dir' );

    my ( $rc, $stop ) = AAPP::Git::Tree::rebase( $main, { keep => 1 } );
    $self->eq_or_die( "$rc @{ $stop->{conflicts} }", RETURN_FAIL . ' a.txt', 'a kept conflict fails, naming the file' );
    $self->eq_or_die( $stop->{commit}, $one, 'and the full id of the commit it stopped at' );
    $self->match_or_die( $stop->{stopped}, qr/\A[0-9a-f]{4,} kept on a\z/, 'and its short form' );
    $self->true_or_die( -d "$git_dir/rebase-merge", 'the rebase waits' );
    $self->match_or_die( AAPP::Tests::read_text('a.txt'), qr/^<{7} /m, 'the markers are on disk' );

    AAPP::Tests::write_text( 'a.txt', "both a\n" );
    $self->ok_cmd( 'git', 'add', 'a.txt' );
    ( $rc, $stop ) = AAPP::Git::Tree::rebase_continue();
    $self->eq_or_die( "$rc @{ $stop->{conflicts} } $stop->{commit}", RETURN_FAIL . " b.txt $two", 'continue stops at the next conflict, with the same hash' );
    $self->true_or_die( -d "$git_dir/rebase-merge", 'and the rebase waits again' );

    AAPP::Tests::write_text( 'b.txt', "main b\n" );
    $self->ok_cmd( 'git', 'add', 'b.txt' );
    ( $rc, $stop ) = AAPP::Git::Tree::rebase_continue();
    $self->eq_or_die( "$rc " . scalar( @{ $stop->{conflicts} } ) . " '$stop->{stopped}$stop->{commit}'", RETURN_OK . " 0 ''", 'the last continue finishes' );
    no_operation_or_die( $self, 'after the last continue' );
    $self->eq_or_die( git_out( $self, 'log', '--format=%s', "$main..kept" ), 'kept on a', 'a commit emptied by its resolution is dropped' );

    $self->ok_cmd( 'git', 'checkout', '-q', '-b', 'undone', $two );
    ($rc) = AAPP::Git::Tree::rebase( $main, { keep => 1 } );
    $self->eq_or_die( $rc, RETURN_FAIL, 'a second kept conflict' );
    ($rc) = AAPP::Git::Tree::rebase_abort();
    $self->eq_or_die( $rc, RETURN_OK, 'abort' );
    no_operation_or_die( $self, 'after abort' );
    $self->eq_or_die( git_out( $self, 'rev-parse', 'undone' ) . ' ' . git_out( $self, 'symbolic-ref', '--short', 'HEAD' ), "$two undone", 'the branch is at its tip and checked out' );
    ($rc) = AAPP::Git::Tree::rebase_abort();
    $self->eq_or_die( $rc, RETURN_FAIL, 'abort with no rebase in progress fails' );
    return 1;
}

sub test_staged_markers
{
    my ($self) = @_;
    require AAPP::Git::Tree;
    my $main   = TEST_DEFAULT_BRANCH;
    my $sample = "<<<<<<< a sample\n";
    my $lines  = join( '', map {"$_\n"} 1 .. 20 );
    $self->commit_in( '.', 'a.txt',    $lines,   'a is there' );
    $self->commit_in( '.', 'bin.dat',  "\0one",  'bin is there' );
    $self->commit_in( '.', 'gone.txt', "gone\n", 'gone is there' );
    $self->ok_cmd( 'git', 'checkout', '-q', '-b', 'mine' );
    AAPP::Tests::write_text( 'a.txt',    $lines =~ s/^2$/mine/mr =~ s/^15$/mine/mr );
    AAPP::Tests::write_text( 'bin.dat',  "\0mine" );
    AAPP::Tests::write_text( 'gone.txt', "mine\n" );
    $self->ok_cmd( 'git', 'add', '-A' );
    $self->commit_in( '.', 'sample.txt', $sample, 'mine' );
    $self->ok_cmd( 'git', 'checkout', '-q', $main );
    AAPP::Tests::write_text( 'a.txt',   $lines =~ s/^2$/main/mr =~ s/^15$/main/mr );
    AAPP::Tests::write_text( 'bin.dat', "\0main" );
    $self->ok_cmd( 'git', 'add', '-A' );
    $self->ok_cmd( 'git', 'rm',  '-q', 'gone.txt' );
    $self->commit_in( '.', 'other.txt', "other\n", 'main' );
    $self->ok_cmd( 'git', 'checkout', '-q', 'mine' );

    my %stop = (
        rebase => sub { return AAPP::Git::Tree::rebase( $main, { keep => 1 } ); },
        merge  => sub { return AAPP::Git::Tree::merge( $main, { keep => 1 } ); },
    );
    foreach my $how (qw(rebase merge)) {
        my ($rc) = $stop{$how}->();
        $self->eq_or_die( $rc, RETURN_FAIL, "the $how waits on its conflicts" );
        $self->ok_cmd( 'git', 'rm',  '-q', 'gone.txt' );
        $self->ok_cmd( 'git', 'add', '-A' );
        my $found;
        ( $rc, $found ) = AAPP::Git::Tree::staged_markers();
        $self->eq_or_die( "$rc " . join( ';', map {"$_->{path}: @{ $_->{lines} }"} @{$found} ), RETURN_OK . ' a.txt: 2 19', "$how: only the file with markers, not the deleted, binary or sample one" );
        AAPP::Tests::write_text( 'a.txt', "both\n" );
        ( undef, $found ) = AAPP::Git::Tree::staged_markers();
        $self->eq_or_die( scalar( @{$found} ), 1, "$how: corrected on disk only, the staged content still counts" );
        $self->ok_cmd( 'git', 'add', 'a.txt' );
        ( $rc, $found ) = AAPP::Git::Tree::staged_markers();
        $self->eq_or_die( "$rc " . scalar( @{$found} ), RETURN_OK . ' 0', "$how: none once staged again" );
        $self->ok_cmd( 'git', $how, '--abort' );
    }
    $self->eq_or_die( AAPP::Git::Tree::lines_label(7) . '; ' . AAPP::Git::Tree::lines_label( 2, 19 ), 'line 7; lines 2, 19', 'the label of one line and of more' );
    return 1;
}

sub test_resets_and_conflicts
{
    my ($self) = @_;
    require AAPP::Git::Tree;
    my $first  = git_out( $self, 'rev-parse', 'HEAD' );
    my $second = $self->commit_in( '.', 'b.txt', "b\n", 'second' );
    my ($rc) = AAPP::Git::Tree::reset_soft($first);
    $self->eq_or_die( "$rc " . git_out( $self, 'rev-parse', 'HEAD' ), RETURN_OK . " $first", 'soft: the branch moved' );
    $self->eq_or_die( git_out( $self, 'diff', '--cached', '--name-only' ), 'b.txt', 'soft: the index kept' );
    ($rc) = AAPP::Git::Tree::reset_hard($second);
    $self->eq_or_die( "$rc " . git_out( $self, 'status', '--porcelain' ), RETURN_OK . ' ', 'hard: a clean tree at the commit' );
    ($rc) = AAPP::Git::Tree::checkout($first);
    $self->eq_or_die( "$rc " . git_out( $self, 'rev-parse', 'HEAD' ), RETURN_OK . " $first", 'checkout of a commit' );
    ($rc) = AAPP::Git::Tree::checkout(TEST_DEFAULT_BRANCH);
    AAPP::Tests::write_text( 'a.txt', "scribbled\n" );
    ($rc) = AAPP::Git::Tree::checkout( undef, { force => 1 } );
    $self->eq_or_die( "$rc " . AAPP::Tests::read_text('a.txt'), RETURN_OK . " one\ntwo\nthree\n", 'a forced checkout puts the work tree back' );
    my $paths;
    ( $rc, $paths ) = AAPP::Git::Tree::conflicted_paths();
    $self->eq_or_die( "$rc " . scalar( @{$paths} ), RETURN_OK . ' 0', 'no conflicts' );
    AAPP::Tests::write_text( 'a.txt', "mine\n" );
    my $stash;
    ( $rc, $stash ) = AAPP::Git::Tree::stash_push('aapp-test-conflict');
    $self->commit_in( '.', 'a.txt', "theirs\n", 'theirs' );
    ($rc) = AAPP::Git::Tree::stash_apply($stash);
    ( undef, $paths ) = AAPP::Git::Tree::conflicted_paths();
    $self->eq_or_die( "$rc " . join( ',', @{$paths} ), RETURN_FAIL . ' a.txt', 'a stash apply that conflicts names the file' );
    return 1;
}

AAPP::Tests::run_file(__FILE__) unless caller;

1;
