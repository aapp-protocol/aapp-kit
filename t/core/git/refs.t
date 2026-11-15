package AAPP::T::Core::Git::Refs;

use strict;
use warnings;
use utf8;
use 5.026;

use AAPP::Constants qw(RETURN_OK RETURN_FAIL TEST_DEFAULT_BRANCH);
use AAPP::Tests ();

# Each test_<name> sub is described by its line in lib/docs/core/git.md. Run alone: prove -l t/core/git/refs.t
# Each test gets its own copy of a repository with one commit on the default branch; AAPP::Git::Refs and
# AAPP::Git::History are called in-process and checked against git's own answers.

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

# Usage     : my $sha = git_rev($self, 'HEAD')
# Purpose   : git's own answer for a revision, to compare with.
# Returns   : The full commit id.
sub git_rev
{
    my ( $self, $rev ) = @_;
    return $self->ok_cmd( 'git', 'rev-parse', $rev )->{out} =~ s/\s+\z//r;
}

sub test_refs_and_branches
{
    my ($self) = @_;
    require AAPP::Git::Refs;
    require AAPP::Git::History;
    my $main = TEST_DEFAULT_BRANCH;
    my $base = git_rev( $self, 'HEAD' );
    $self->ok_cmd( 'git', 'checkout', '-q', '-b', 'side' );
    my $side = $self->commit_in( '.', 'b.txt', "b\n", 'side work' );
    my ( $rc, $value ) = AAPP::Git::Refs::current_branch();
    $self->eq_or_die( "$rc $value", RETURN_OK . ' side', 'current branch' );
    ( $rc, $value ) = AAPP::Git::Refs::rev('side');
    $self->eq_or_die( "$rc $value", RETURN_OK . " $side", 'rev of a branch' );
    ( $rc, $value ) = AAPP::Git::Refs::ref_exists("refs/heads/$main");
    $self->eq_or_die( "$rc $value", RETURN_OK . ' 1', 'ref exists: yes' );
    ( $rc, $value ) = AAPP::Git::Refs::ref_exists('refs/heads/none');
    $self->eq_or_die( "$rc $value", RETURN_OK . ' 0', 'ref exists: no is an answer, not a failure' );
    ( $rc, $value ) = AAPP::Git::Refs::refs_present( [ "refs/heads/$main", 'refs/heads/side', 'refs/heads/none' ] );
    $self->eq_or_die( $rc, RETURN_OK, 'refs present answers' );
    $self->eq_or_die( join( ',', map {"$_=$value->{$_}"} sort keys %{$value} ), "refs/heads/$main=1,refs/heads/none=0,refs/heads/side=1", 'refs present, each ref' );
    ( $rc, $value ) = AAPP::Git::History::merge_base( $main, 'side' );
    $self->eq_or_die( "$rc $value", RETURN_OK . " $base", 'merge base' );
    ( $rc, $value ) = AAPP::Git::History::is_ancestor( $main, 'side' );
    $self->eq_or_die( "$rc $value", RETURN_OK . ' 1', 'ancestry: yes' );
    ( $rc, $value ) = AAPP::Git::History::is_ancestor( 'side', $main );
    $self->eq_or_die( "$rc $value", RETURN_OK . ' 0', 'ancestry: no is an answer, not a failure' );
    ( $rc, $value ) = AAPP::Git::History::is_ancestor( 'none', $main );
    $self->eq_or_die( $rc, RETURN_FAIL, 'ancestry of a missing ref fails' );
    $self->ok_cmd( 'git', 'checkout', '-q', '--detach' );
    ( $rc, $value ) = AAPP::Git::Refs::current_branch();
    $self->eq_or_die( "$rc $value", RETURN_OK . ' HEAD', 'a detached checkout is HEAD' );
    return 1;
}

sub test_branch_create_and_delete
{
    my ($self) = @_;
    require AAPP::Git::Refs;
    my $first  = git_rev( $self, 'HEAD' );
    my $second = $self->commit_in( '.', 'b.txt', "b\n", 'second' );
    my ( $rc, $valid ) = AAPP::Git::Refs::valid_branch_name('plan/P1-ok');
    my ( undef, $invalid ) = AAPP::Git::Refs::valid_branch_name('bad..name');
    $self->eq_or_die( "$rc $valid $invalid", RETURN_OK . ' 1 0', 'a valid and an invalid branch name' );
    ($rc) = AAPP::Git::Refs::branch_create( 'made', $first );
    $self->eq_or_die( $rc, RETURN_OK, 'branch created' );
    $self->eq_or_die( git_rev( $self, 'made' ), $first, 'at the given base' );
    $self->eq_or_die( git_rev( $self, 'HEAD' ), $second, 'the checkout stays where it was' );
    $self->fail_cmd( 'git', 'rev-parse', '--abbrev-ref', 'made@{upstream}' );
    ($rc) = AAPP::Git::Refs::branch_create( 'made', $first );
    $self->eq_or_die( $rc, RETURN_FAIL, 'a branch that exists is not created again' );
    ($rc) = AAPP::Git::Refs::branch_delete('made');
    $self->eq_or_die( $rc, RETURN_OK, 'branch deleted' );
    $self->fail_cmd( 'git', 'rev-parse', '--verify', '--quiet', 'refs/heads/made' );
    return 1;
}

sub test_tags_and_unmerged_branches
{
    my ($self) = @_;
    require AAPP::Git::Refs;
    my ( $rc, $tag ) = AAPP::Git::Refs::latest_tag();
    $self->eq_or_die( "$rc '$tag'", RETURN_OK . " ''", 'no tag yet: an empty answer' );
    ($rc) = AAPP::Git::Refs::tag_create( 'v1.0.0', 'Release v1.0.0' );
    ( undef, $tag ) = AAPP::Git::Refs::latest_tag();
    $self->eq_or_die( "$rc $tag", RETURN_OK . ' v1.0.0', 'an annotated tag made and found' );
    $self->eq_or_die( $self->ok_cmd( 'git', 'cat-file', '-t', 'v1.0.0' )->{out} =~ s/\s+\z//r, 'tag', 'annotated' );
    ($rc) = AAPP::Git::Refs::tag_create( 'v1.0.0', 'again' );
    $self->eq_or_die( $rc, RETURN_FAIL, 'a tag that exists is not made again' );
    ($rc) = AAPP::Git::Refs::tag_delete('v1.0.0');
    $self->true_or_die( $rc == RETURN_OK && !( AAPP::Git::Refs::ref_exists('refs/tags/v1.0.0') )[1], 'tag deleted' );
    $self->ok_cmd( 'git', 'checkout', '-q', '-b', 'plan/P1-x' );
    $self->commit_in( '.', 'x.txt', "x\n", 'plan work' );
    $self->ok_cmd( 'git', 'checkout', '-q', TEST_DEFAULT_BRANCH );
    my $list;
    ( $rc, $list ) = AAPP::Git::Refs::unmerged_branches(TEST_DEFAULT_BRANCH);
    $self->eq_or_die( "$rc " . join( ',', @{$list} ), RETURN_OK . ' plan/P1-x', 'the branch not merged yet' );
    return 1;
}

sub test_short_ids
{
    my ($self) = @_;
    require AAPP::Git::Refs;
    my $head = git_rev( $self, 'HEAD' );
    my ( $rc, $short ) = AAPP::Git::Refs::short( 'HEAD', { len => 10 } );
    $self->eq_or_die( "$rc $short", RETURN_OK . ' ' . substr( $head, 0, 10 ), 'the short id at the length asked' );
    ( $rc, $short ) = AAPP::Git::Refs::short('HEAD');
    $self->true_or_die( $rc == RETURN_OK && index( $head, $short ) == 0 && length($short) >= 4, 'git\'s default length' );
    ( $rc, $short ) = AAPP::Git::Refs::short('refs/heads/none');
    $self->eq_or_die( "$rc '$short'", RETURN_FAIL . " ''", 'a missing ref fails' );
    return 1;
}

sub test_update_delete_and_find_refs
{
    my ($self) = @_;
    require AAPP::Git::Refs;
    my $first  = git_rev( $self, 'HEAD' );
    my $second = $self->commit_in( '.', 'b.txt', "b\n", 'second' );
    my ($rc) = AAPP::Git::Refs::update_ref( 'refs/aapp/test', $first );
    $self->eq_or_die( "$rc " . git_rev( $self, 'refs/aapp/test' ), RETURN_OK . " $first", 'a ref is set' );
    ($rc) = AAPP::Git::Refs::update_ref( 'refs/aapp/test', $second, { old => $second } );
    $self->eq_or_die( "$rc " . git_rev( $self, 'refs/aapp/test' ), RETURN_FAIL . " $first", 'a stale old value refuses the move' );
    ($rc) = AAPP::Git::Refs::update_ref( 'refs/aapp/test', $second, { old => $first } );
    $self->eq_or_die( "$rc " . git_rev( $self, 'refs/aapp/test' ), RETURN_OK . " $second", 'the right old value moves it' );
    my $refs;
    ( $rc, $refs ) = AAPP::Git::Refs::refs_containing( $first, [ 'refs/heads/', 'refs/aapp/' ] );
    $self->eq_or_die( "$rc " . join( ',', sort @{$refs} ), RETURN_OK . ' refs/aapp/test,refs/heads/' . TEST_DEFAULT_BRANCH, 'the refs whose history holds the commit' );
    ($rc) = AAPP::Git::Refs::delete_ref('refs/aapp/test');
    $self->eq_or_die( $rc, RETURN_OK, 'deleted' );
    $self->fail_cmd( 'git', 'rev-parse', '--verify', '--quiet', 'refs/aapp/test' );
    ($rc) = AAPP::Git::Refs::delete_ref('refs/aapp/test');
    $self->eq_or_die( $rc, RETURN_OK, 'deleting a missing ref is no failure' );
    my $head;
    ( $rc, $head ) = AAPP::Git::Refs::remote_head('origin');
    $self->eq_or_die( "$rc '$head'", RETURN_OK . " ''", 'no remote HEAD recorded: an empty answer' );
    $self->ok_cmd( 'git', 'update-ref', 'refs/remotes/origin/' . TEST_DEFAULT_BRANCH, $second );
    $self->ok_cmd( 'git', 'symbolic-ref', 'refs/remotes/origin/HEAD', 'refs/remotes/origin/' . TEST_DEFAULT_BRANCH );
    ( $rc, $head ) = AAPP::Git::Refs::remote_head('origin');
    $self->eq_or_die( "$rc $head", RETURN_OK . ' origin/' . TEST_DEFAULT_BRANCH, 'the branch the remote HEAD names' );
    return 1;
}

AAPP::Tests::run_file(__FILE__) unless caller;

1;
