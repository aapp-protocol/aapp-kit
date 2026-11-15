package AAPP::T::Core::Git::Repo;

use strict;
use warnings;
use utf8;
use 5.026;

use Cwd ();
use File::Path ();
use AAPP::Constants qw(RETURN_OK RETURN_FAIL);
use AAPP::Tests ();

# Each test_<name> sub is described by its line in lib/docs/core/git.md. Run alone: prove -l t/core/git/repo.t
# Each test gets its own copy of a repository with one commit; AAPP::Git is called in-process.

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

sub test_paths_in_checkout_and_worktree
{
    my ($self) = @_;
    require AAPP::Git;
    my $top = Cwd::abs_path('.');
    $self->ok_cmd( 'git', 'worktree', 'add', '-q', '-b', 'side', "$top/.workspace/side" );
    my $wt = Cwd::abs_path("$top/.workspace/side");
    my %want = (
        main => [ $top, "$top/.git", "$top/.git" ],
        wt   => [ $wt,  "$top/.git/worktrees/side", "$top/.git" ],
    );
    foreach my $where ( [ main => {} ], [ wt => { dir => $wt } ] ) {
        my ( $name, $opt ) = @{$where};
        my @got;
        foreach my $sub (qw(toplevel git_dir common_dir)) {
            my ( $rc, $path ) = AAPP::Git->can($sub)->($opt);
            $self->eq_or_die( $rc, RETURN_OK, "$sub in $name answers" );
            push @got, $path;
        }
        $self->eq_or_die( join( ' | ', @got ), join( ' | ', @{ $want{$name} } ), "top level, git dir and common dir in $name" );
    }
    my ( $rc, $path ) = AAPP::Git::git_path( 'info/exclude', { dir => $wt } );
    $self->eq_or_die( "$rc $path", RETURN_OK . " $top/.git/info/exclude", 'git_path answers absolute, shared paths from the common dir' );
    return 1;
}

sub test_init_repo
{
    my ($self) = @_;
    require AAPP::Git;
    my $dir = "$self->{scratch}/new-repo";
    my ($rc) = AAPP::Git::init_repo( $dir, { branch => 'develop' } );
    $self->eq_or_die( $rc, RETURN_OK, 'a repository made' );
    $self->eq_or_die( $self->ok_cmd( 'git', '-C', $dir, 'symbolic-ref', '--short', 'HEAD' )->{out} =~ s/\s+\z//r, 'develop', 'on the branch named' );
    my $top;
    ( $rc, $top ) = AAPP::Git::toplevel( { dir => $dir } );
    $self->eq_or_die( "$rc $top", RETURN_OK . ' ' . Cwd::abs_path($dir), 'its paths answer at once' );
    return 1;
}

sub test_failure_is_an_answer
{
    my ($self) = @_;
    require AAPP::Git;
    require AAPP::Git::Refs;
    my $outside = "$self->{scratch}/not-a-repo";
    File::Path::make_path($outside);
    foreach my $sub (qw(toplevel git_dir common_dir)) {
        my @r = eval { AAPP::Git->can($sub)->( { dir => $outside } ) };
        $self->eq_or_die( $@, '', "$sub outside a repository does not die" );
        $self->eq_or_die( scalar(@r), 2, "$sub returns two values" );
        $self->eq_or_die( "$r[0] '$r[1]'", RETURN_FAIL . " ''", "$sub outside a repository fails with an empty answer" );
    }
    my @r = eval { AAPP::Git::Refs::rev('refs/heads/no-such-branch') };
    $self->eq_or_die( $@, '', 'a missing ref does not die' );
    $self->eq_or_die( "$r[0] '$r[1]'", RETURN_FAIL . " ''", 'a missing ref fails with an empty answer' );
    my ( $rc, $sha ) = AAPP::Git::Refs::rev('HEAD');
    $self->eq_or_die( $rc, RETURN_OK, 'the next call answers again' );
    $self->match_or_die( $sha, qr/\A[0-9a-f]{40,64}\z/, 'a full commit id' );
    return 1;
}

sub test_runner_keeps_callers_handles
{
    my ($self) = @_;
    require AAPP::Git;
    my $said = '';
    open( my $fh, '>', \$said ) or die "cannot open a string handle: $!";
    my @r;
    {
        local *STDOUT = $fh;
        local *STDERR = $fh;
        @r = AAPP::Git::run_git( {}, 'rev-parse', '--verify', '--quiet', 'refs/heads/none-such' );
        print "still open\n";
    }
    close($fh);
    $self->eq_or_die( $said, "still open\n", 'git wrote nothing to the caller\'s handles, which stay open' );
    $self->eq_or_die( $r[0], 1, 'the exit code is still read' );
    my $names = join( '', map {"HEAD:none-$_\n"} 1 .. 20000 );
    my ( $code, $out ) = AAPP::Git::run_git( { stdin => $names }, 'cat-file', '--batch' );
    $self->eq_or_die( $code . ' ' . scalar( () = $out =~ /missing$/mg ), '0 20000', 'a large stdin and stdout pass without blocking' );
    return 1;
}

sub test_list_context_only
{
    my ($self) = @_;
    require AAPP::Git;
    my $top = eval { AAPP::Git::toplevel() };
    $self->match_or_die( $@, qr/list context/, 'a scalar call dies' );
    $self->match_or_die( $@, qr/repo\.t/, 'the message names the caller' );
    eval { AAPP::Git::toplevel(); 1 };
    $self->match_or_die( $@, qr/list context/, 'a void call dies' );
    my @r = eval { AAPP::Git::toplevel() };
    $self->eq_or_die( $@, '', 'a list call answers' );
    my $error = eval { AAPP::Git::last_error() };
    $self->eq_or_die( $@, '', 'last_error is a plain scalar' );
    return 1;
}

AAPP::Tests::run_file(__FILE__) unless caller;

1;
