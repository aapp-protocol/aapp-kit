package AAPP::T::Core::Git::Remote;

use strict;
use warnings;
use utf8;
use 5.026;

use AAPP::Constants qw(RETURN_OK RETURN_FAIL TEST_DEFAULT_BRANCH);
use AAPP::Tests ();

# Each test_<name> sub is described by its line in lib/docs/core/git.md. Run alone: prove -l t/core/git/remote.t
# Each test gets its own copy of a repository with one commit and a bare remote in the scratch folder;
# AAPP::Git::Remote is called in-process.

# Usage     : fixture($self)
# Purpose   : A repository with one commit, in the module's fixture directory.
# Returns   : 1
sub fixture
{
    my ($self) = @_;
    $self->init_repo();
    $self->commit_in( '.', 'a.txt', "a\n", 'first' );
    return 1;
}

# Usage     : my $sha = rev_in($self, $dir, 'HEAD')
# Purpose   : git's own answer for a revision in a repository.
# Returns   : The full commit id.
sub rev_in
{
    my ( $self, $dir, $rev ) = @_;
    return $self->ok_cmd( 'git', '-C', $dir, 'rev-parse', $rev )->{out} =~ s/\s+\z//r;
}

sub test_push_and_fetch
{
    my ($self) = @_;
    require AAPP::Git::Remote;
    my $main  = TEST_DEFAULT_BRANCH;
    my $bare  = "$self->{scratch}/remote-$$.git";
    my $clone = "$self->{scratch}/clone-$$";
    my ($made) = AAPP::Git::init_repo( $bare, { bare => 1 } );
    $self->eq_or_die( $self->ok_cmd( 'git', '-C', $bare, 'rev-parse', '--is-bare-repository' )->{out} =~ s/\s+\z//r, 'true', 'a bare repository made' );
    my ($added) = AAPP::Git::Remote::remote_add( 'origin', $bare );
    $self->eq_or_die( "$made $added " . ( $self->ok_cmd( 'git', 'remote', 'get-url', 'origin' )->{out} =~ s/\s+\z//r ), RETURN_OK . ' ' . RETURN_OK . " $bare", 'the remote added' );
    ($added) = AAPP::Git::Remote::remote_add( 'origin', $bare );
    $self->eq_or_die( $added, RETURN_FAIL, 'a remote that exists is not added again' );
    require AAPP::Git::Refs;
    my ( $u_rc, $up ) = AAPP::Git::Refs::upstream();
    $self->eq_or_die( "$u_rc '$up'", RETURN_OK . " ''", 'no upstream yet: an empty answer' );
    my ($rc) = AAPP::Git::Remote::push_refs( 'origin', [$main], { upstream => 1 } );
    ( undef, $up ) = AAPP::Git::Refs::upstream();
    $self->eq_or_die( $up, "origin/$main", 'the upstream the push set' );
    $self->eq_or_die( $rc, RETURN_OK, 'pushed' );
    $self->eq_or_die( rev_in( $self, $bare, $main ), rev_in( $self, '.', 'HEAD' ), 'the remote holds the commit' );
    $self->eq_or_die( $self->ok_cmd( 'git', 'rev-parse', '--abbrev-ref', "$main\@{upstream}" )->{out} =~ s/\s+\z//r, "origin/$main", 'upstream set' );
    ($rc) = AAPP::Git::Remote::clone( $bare, $clone );
    $self->eq_or_die( $rc, RETURN_OK, 'cloned' );
    my $second = $self->commit_in( '.', 'b.txt', "b\n", 'second' );
    ($rc) = AAPP::Git::Remote::push_refs( 'origin', [$main] );
    $self->eq_or_die( $rc, RETURN_OK, 'pushed again' );
    ($rc) = AAPP::Git::Remote::fetch( 'origin', [], { dir => $clone } );
    $self->eq_or_die( $rc, RETURN_OK, 'fetched' );
    $self->eq_or_die( rev_in( $self, $clone, "origin/$main" ), $second, 'the clone sees the pushed commit' );
    ($rc) = AAPP::Git::Remote::pull( 'origin', $main, { mode => 'ff-only', dir => $clone } );
    $self->eq_or_die( $rc, RETURN_OK, 'the clone pulls the pushed commit' );
    $self->eq_or_die( rev_in( $self, $clone, 'HEAD' ), $second, 'and is at it' );
    $self->commit_in( $clone, 'c.txt', "c\n", 'from the clone' );
    ($rc) = AAPP::Git::Remote::push_refs( 'origin', [$main], { dir => $clone } );
    $self->eq_or_die( $rc, RETURN_OK, 'the clone pushes on top' );
    $self->commit_in( '.', 'd.txt', "d\n", 'diverged' );
    ($rc) = AAPP::Git::Remote::push_refs( 'origin', [$main] );
    $self->eq_or_die( $rc, RETURN_FAIL, 'a refused push fails' );
    $self->true_or_die( AAPP::Git::last_error() ne '', 'with git\'s message kept' );
    ($rc) = AAPP::Git::Remote::push_refs( 'nowhere', [$main] );
    $self->eq_or_die( $rc, RETURN_FAIL, 'a push to a missing remote fails' );
    return 1;
}

sub test_remote_refs
{
    my ($self) = @_;
    require AAPP::Git::Remote;
    my @notes = ( 'refs/notes/commits', 'refs/notes/ai' );
    my $bare  = "$self->{scratch}/notes-$$.git";
    my $empty = "$self->{scratch}/empty-$$.git";
    foreach my $dir ( $bare, $empty ) {
        my ($made) = AAPP::Git::init_repo( $dir, { bare => 1 } );
        $self->eq_or_die( $made, RETURN_OK, "bare repository $dir made" );
    }
    $self->ok_cmd( 'git', 'notes', '--ref=refs/notes/commits', 'add', '-m', 'a review', 'HEAD' );
    $self->ok_cmd( 'git', 'push', '-q', $bare, 'refs/notes/commits' );
    my ( $rc, $present ) = AAPP::Git::Remote::remote_refs( $bare, \@notes );
    $self->eq_or_die( "$rc @{$present}", RETURN_OK . ' refs/notes/commits', 'a remote with one of the refs gives that one' );
    ( $rc, $present ) = AAPP::Git::Remote::remote_refs( $empty, \@notes );
    $self->eq_or_die( "$rc " . scalar( @{$present} ), RETURN_OK . ' 0', 'a remote with none gives none' );
    ( $rc, $present ) = AAPP::Git::Remote::remote_refs( "$self->{scratch}/no-repo-$$", \@notes );
    $self->eq_or_die( "$rc " . scalar( @{$present} ), RETURN_FAIL . ' 0', 'a path that is no repository fails' );
    return 1;
}

AAPP::Tests::run_file(__FILE__) unless caller;

1;
