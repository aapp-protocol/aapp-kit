package AAPP::T::Core::Git::Worktree;

use strict;
use warnings;
use utf8;
use 5.026;

use Cwd ();
use AAPP::Constants qw(RETURN_OK RETURN_FAIL TEST_DEFAULT_BRANCH);
use AAPP::Git::Worktree ();
use AAPP::Tests ();

# Each test_<name> sub is described by its line in lib/docs/core/git.md. Run alone: prove -l t/core/git/worktree.t
# Each test gets its own copy of a repository with one commit; AAPP::Git::Worktree is called in-process and
# checked against git's own answers.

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

# Usage     : my %wt = listed($self)
# Purpose   : worktree_list's records by path.
# Returns   : Hash: path => record.
sub listed
{
    my ($self) = @_;
    my ( $rc, $list ) = AAPP::Git::Worktree::worktree_list();
    $self->eq_or_die( $rc, RETURN_OK, 'worktree list answers' );
    return map { $_->{path} => $_ } @{$list};
}

sub test_worktree_add_list_remove
{
    my ($self) = @_;
    require AAPP::Git::Worktree;
    my $top  = Cwd::abs_path('.');
    my $path = "$top/.workspace/w1";
    my $head = $self->ok_cmd( 'git', 'rev-parse', 'HEAD' )->{out} =~ s/\s+\z//r;
    my ($rc) = AAPP::Git::Worktree::worktree_add( $path, 'w1', { base => 'HEAD' } );
    $self->eq_or_die( $rc, RETURN_OK, 'worktree added' );
    $self->eq_or_die( $self->ok_cmd( 'git', '-C', $path, 'symbolic-ref', '--short', 'HEAD' )->{out} =~ s/\s+\z//r, 'w1', 'on its new branch' );
    $self->fail_cmd( 'git', 'rev-parse', '--abbrev-ref', 'w1@{upstream}' );
    my %wt = listed($self);
    $self->eq_or_die( "$wt{$top}{kind} $wt{$top}{branch}", 'main ' . TEST_DEFAULT_BRANCH, 'the main checkout is listed as main' );
    $self->eq_or_die( "$wt{$path}{kind} $wt{$path}{branch} $wt{$path}{head}", "work w1 $head", 'the new worktree is listed as work, with its branch and head' );
    ($rc) = AAPP::Git::Worktree::worktree_add( "$top/.workspace/w2", 'w1' );
    $self->eq_or_die( $rc, RETURN_FAIL, 'a branch checked out elsewhere is not added again' );
    AAPP::Tests::write_text( "$path/a.txt", "uncommitted\n" );
    ($rc) = AAPP::Git::Worktree::worktree_remove($path);
    $self->true_or_die( $rc == RETURN_FAIL && -d $path, 'uncommitted work refuses the removal' );
    ($rc) = AAPP::Git::Worktree::worktree_remove( $path, { force => 1 } );
    $self->true_or_die( $rc == RETURN_OK && !-e $path, 'force removes it' );
    %wt = listed($self);
    $self->true_or_die( !$wt{$path}, 'no longer listed' );
    return 1;
}

sub test_kit_mounts_apart
{
    my ($self) = @_;
    require AAPP::Git::Worktree;
    my $top = Cwd::abs_path('.');
    foreach my $case ( [ '.offline', 'aapp-test-new', undef ], [ '.plans', 'aapp-test-old', 0 ] ) {
        my ( $name, $branch, $flag ) = @{$case};
        my $how = defined $flag ? 'through commit-tree' : 'on this git';
        local $AAPP::Git::Worktree::ORPHAN_FLAG = $flag;
        my ( $rc, $mounted ) = AAPP::Git::Worktree::mount_orphan( $name, $branch );
        $self->eq_or_die( "$rc $mounted", RETURN_OK . ' orphan', "$name mounted $how, on a new orphan branch" );
        $self->true_or_die( -e "$top/$name/.git", "$name is a worktree" );
        $self->eq_or_die( $self->ok_cmd( 'git', '-C', "$top/$name", 'symbolic-ref', '--short', 'HEAD' )->{out} =~ s/\s+\z//r, $branch, "$name on its branch" );
        $self->fail_cmd( 'git', 'merge-base', 'HEAD', $branch );
    }
    $self->eq_or_die( $self->ok_cmd( 'git', 'rev-list', '--count', 'aapp-test-old' )->{out} =~ s/\s+\z//r, '1', 'the commit-tree path makes one empty commit' );
    $self->ok_cmd( 'git', 'worktree', 'add', '-q', '-b', 'code', "$top/.workspace/code" );
    my %wt = listed($self);
    $self->eq_or_die( join( ',', map { $wt{$_}{kind} } ( $top, "$top/.offline", "$top/.plans", "$top/.workspace/code" ) ), 'main,kit,kit,work', 'worktree list tells the kinds apart' );
    my ($rc) = AAPP::Git::Worktree::worktree_remove( "$top/.plans", { force => 1 } );
    $self->true_or_die( $rc == RETURN_FAIL && -e "$top/.plans/.git", 'worktree_remove refuses a kit mount' );
    symlink( $top, "$top/.workspace/link" ) or die "symlink: $!\n";
    {
        my $back = Cwd::getcwd();
        chdir("$top/.workspace/code") or die "chdir: $!\n";
        ($rc) = AAPP::Git::Worktree::worktree_remove( '.plans', { dir => $top, force => 1 } );
        $self->true_or_die( $rc == RETURN_FAIL && -e "$top/.plans/.git", 'a relative path is read against dir, not the current folder' );
        ($rc) = AAPP::Git::Worktree::worktree_remove( "$top/.workspace/link/.plans", { force => 1 } );
        $self->true_or_die( $rc == RETURN_FAIL && -e "$top/.plans/.git", 'a kit mount named through a link is refused' );
        chdir($back) or die "chdir: $!\n";
    }
    unlink("$top/.workspace/link") or die "unlink: $!\n";
    ($rc) = AAPP::Git::Worktree::mount_orphan( '.agents', TEST_DEFAULT_BRANCH );
    $self->true_or_die( $rc == RETURN_FAIL && !-e "$top/.agents", 'mount_orphan refuses a code branch' );
    ($rc) = AAPP::Git::Worktree::mount_orphan( 'elsewhere', 'aapp-test-other' );
    $self->true_or_die( $rc == RETURN_FAIL && !-e "$top/elsewhere", 'mount_orphan refuses a name that is no kit mount' );
    my $mounted;
    ( $rc, $mounted ) = AAPP::Git::Worktree::mount_orphan( '.offline', 'aapp-test-new' );
    $self->eq_or_die( "$rc $mounted", RETURN_OK . ' mounted', 'a mounted kit worktree is left as it is' );
    ($rc) = AAPP::Git::Worktree::unmount_orphan('.plans');
    $self->true_or_die( $rc == RETURN_OK && !-e "$top/.plans", 'unmount_orphan takes it down' );
    ( $rc, $mounted ) = AAPP::Git::Worktree::mount_orphan( '.plans', 'aapp-test-old' );
    $self->eq_or_die( "$rc $mounted", RETURN_OK . ' local', 'mounted again from its local branch' );
    $self->ok_cmd( 'git', 'rev-parse', '--verify', '--quiet', 'refs/heads/aapp-test-old' );
    return 1;
}

AAPP::Tests::run_file(__FILE__) unless caller;

1;
