package AAPP::Git::Worktree;

use strict;
use warnings;
use utf8;
use 5.026;

use Cwd ();
use File::Basename ();
use File::Spec ();
use Exporter qw(import);
use AAPP::Constants qw(RETURN_OK RETURN_FAIL);
use AAPP::Git ();

# Two kinds of worktree, never mixed: work worktrees (a code branch cut from a base) and kit mounts
# (the kit's orphan branches, in the main checkout). Contract: lib/docs/core/git.md.

our @EXPORT_OK = qw(worktree_add worktree_remove worktree_list mount_orphan unmount_orphan);

# The kit mounts: folders of the main checkout, each on an orphan branch.
our @KIT_MOUNTS = qw(.plans .agents .githooks .offline);

# Whether 'worktree add' takes --orphan (git 2.42 and later); undef: asked of git once.
our $ORPHAN_FLAG;

# Usage     : my $top = main_top($opt)
# Purpose   : The main checkout's top level: the folder holding the common dir.
# Returns   : The path, or undef outside a repository or in a bare one.
sub main_top
{
    my ($opt) = @_;
    my $paths = AAPP::Git::repo_paths($opt) or return;
    return if File::Basename::basename( $paths->{common} ) ne '.git';
    return File::Basename::dirname( $paths->{common} );
}

# Usage     : if ( is_kit_mount($path, $top, $opt) ) { ... }
# Purpose   : Whether a path is one of the kit mounts of the main checkout at $top; a relative path is
#             read against the call's directory, as git reads it, and links are followed on both sides.
# Returns   : 1 or 0.
sub is_kit_mount
{
    my ( $path, $top, $opt ) = @_;
    return 0 if !defined $top;
    my $abs = File::Spec->rel2abs( $path, AAPP::Git::dir_key($opt) );
    $abs = Cwd::abs_path($abs) // $abs;
    $abs =~ s{/+\z}{};
    my $real_top = Cwd::abs_path($top) // $top;
    return ( grep { $abs eq "$real_top/$_" } @KIT_MOUNTS ) ? 1 : 0;
}

# Usage     : my ($rc) = worktree_add($path, 'plan/P160-git', { base => 'develop', dir => $repo })
# Purpose   : A work worktree at $path on $branch ('HEAD': the current commit, detached; undef: git's
#             default); with 'base', the branch is created there, with no upstream.
# Returns   : ($rc, ''); RETURN_FAIL when git refuses (the branch is checked out elsewhere, the path is
#             taken).
sub worktree_add
{
    AAPP::Git::list_only();
    my ( $path, $branch, $opt ) = @_;
    my @args = defined $opt->{base} ? ( '--no-track', '-b', $branch, $path, $opt->{base} ) : ( $path, ( defined $branch ? $branch : () ) );
    my ($code) = AAPP::Git::run_git( { dir => $opt->{dir} }, 'worktree', 'add', '-q', @args );
    return ( $code == 0 ? RETURN_OK : RETURN_FAIL, '' );
}

# Usage     : my ($rc) = worktree_remove($path, { force => 1, dir => $repo })
# Purpose   : Removes a work worktree ('force' drops its uncommitted work); its branch stays. A kit mount
#             is refused.
# Returns   : ($rc, '').
sub worktree_remove
{
    AAPP::Git::list_only();
    my ( $path, $opt ) = @_;
    if ( is_kit_mount( $path, main_top($opt), $opt ) ) {
        AAPP::Git::set_error("$path is a kit mount; only unmount_orphan takes it down");
        return ( RETURN_FAIL, '' );
    }
    my ($code) = AAPP::Git::run_git( { dir => $opt->{dir} }, 'worktree', 'remove', ( $opt->{force} ? '--force' : () ), $path );
    return ( $code == 0 ? RETURN_OK : RETURN_FAIL, '' );
}

# Usage     : my ($rc, $list) = worktree_list(\%opt)
# Purpose   : The repository's worktrees, from one git worktree list --porcelain, each with its kind:
#             'main' (the main checkout), 'kit' (a kit mount) or 'work'.
# Returns   : ($rc, array ref of { path, head, branch, kind }); branch '' when detached.
sub worktree_list
{
    AAPP::Git::list_only();
    my ($opt) = @_;
    my ( $code, $out ) = AAPP::Git::run_git( { dir => $opt->{dir} }, 'worktree', 'list', '--porcelain' );
    if ( $code != 0 ) {
        return ( RETURN_FAIL, [] );
    }
    my @list;
    foreach my $line ( split( /\n/, $out ) ) {
        if ( $line =~ /\Aworktree (.*)\z/ ) {
            push @list, { path => $1, head => '', branch => '', kind => @list ? 'work' : 'main' };
        } elsif ( @list && $line =~ /\AHEAD (\S+)\z/ ) {
            $list[-1]{head} = $1;
        } elsif ( @list && $line =~ m{\Abranch refs/heads/(.+)\z} ) {
            $list[-1]{branch} = $1;
        } elsif ( @list && $line eq 'bare' ) {
            $list[-1]{kind} = 'bare';
        }
    }
    my $top = @list && $list[0]{kind} eq 'main' ? $list[0]{path} : undef;
    foreach my $wt ( @list[ 1 .. $#list ] ) {
        $wt->{kind} = 'kit' if defined $top && grep { $wt->{path} eq "$top/$_" } @KIT_MOUNTS;
    }
    return ( RETURN_OK, \@list );
}

# Usage     : if ( orphan_flag($opt) ) { ... }
# Purpose   : Whether this git's 'worktree add' takes --orphan; asked once, unless $ORPHAN_FLAG is set.
# Returns   : 1 or 0.
sub orphan_flag
{
    my ($opt) = @_;
    if ( !defined $ORPHAN_FLAG ) {
        my ( undef, $out, $err ) = AAPP::Git::run_git( { dir => $opt->{dir} }, 'worktree', 'add', '-h' );
        $ORPHAN_FLAG = index( $out . $err, '--orphan' ) >= 0 ? 1 : 0;
    }
    return $ORPHAN_FLAG;
}

# Usage     : my ($rc, $how) = mount_orphan('.plans', 'plans', \%opt)
# Purpose   : Mounts a kit branch in the main checkout: the local branch, else the remote's (tracked),
#             else a new orphan branch. A mounted one is left as it is. Refused: a name that is no kit
#             mount, a plain folder in its place, a branch sharing history with HEAD.
# Returns   : ($rc, string): how it is mounted, 'mounted' (already), 'local', 'origin' or 'orphan' (new);
#             '' on a refusal.
sub mount_orphan
{
    AAPP::Git::list_only();
    my ( $name, $branch, $opt ) = @_;
    my $top = main_top($opt);
    if ( !defined $top || !grep { $_ eq $name } @KIT_MOUNTS ) {
        AAPP::Git::set_error( "'$name' is no kit mount (" . join( ', ', @KIT_MOUNTS ) . ')' );
        return ( RETURN_FAIL, '' );
    }
    my $dir = "$top/$name";
    return ( RETURN_OK, 'mounted' ) if -e "$dir/.git";
    if ( -e $dir ) {
        AAPP::Git::set_error("'$dir' exists and is not a worktree");
        return ( RETURN_FAIL, '' );
    }
    my %run = ( dir => $top );
    require AAPP::Git::Refs;
    my ( $rc, $found ) = AAPP::Git::Refs::refs_present( [ "refs/heads/$branch", "refs/remotes/origin/$branch" ], \%run );
    return ( RETURN_FAIL, '' ) if $rc != RETURN_OK;
    my $start = $found->{"refs/heads/$branch"} ? $branch : $found->{"refs/remotes/origin/$branch"} ? "origin/$branch" : undef;
    my @add;
    if ( defined $start ) {
        my ($code) = AAPP::Git::run_git( \%run, 'merge-base', 'HEAD', $start );
        if ( $code == 0 ) {
            AAPP::Git::set_error("'$branch' shares history with HEAD; a kit mount needs an orphan branch");
            return ( RETURN_FAIL, '' );
        }
        @add = $start eq $branch ? ( $dir, $branch ) : ( '--track', '-b', $branch, $dir, $start );
    } elsif ( orphan_flag( \%run ) ) {
        @add = ( '--orphan', '-b', $branch, $dir );
    } else {
        my ( $code, $tree ) = AAPP::Git::run_git( { %run, stdin => '' }, 'hash-object', '-t', 'tree', '--stdin' );
        return ( RETURN_FAIL, '' ) if $code != 0;
        my $commit;
        ( $code, $commit ) = AAPP::Git::run_git( \%run, 'commit-tree', $tree =~ s/\s+\z//r, '-m', "chore: initialize orphan $branch branch" );
        return ( RETURN_FAIL, '' ) if $code != 0;
        ($code) = AAPP::Git::run_git( \%run, 'branch', $branch, $commit =~ s/\s+\z//r );
        return ( RETURN_FAIL, '' ) if $code != 0;
        @add = ( $dir, $branch );
    }
    my ($code) = AAPP::Git::run_git( \%run, 'worktree', 'add', '-q', @add );
    my $how = !defined $start ? 'orphan' : $start eq $branch ? 'local' : 'origin';
    return $code == 0 ? ( RETURN_OK, $how ) : ( RETURN_FAIL, '' );
}

# Usage     : my ($rc) = unmount_orphan('.plans', { force => 1 })
# Purpose   : Takes a kit mount down (uninstall); its branch stays.
# Returns   : ($rc, '').
sub unmount_orphan
{
    AAPP::Git::list_only();
    my ( $name, $opt ) = @_;
    my $top = main_top($opt);
    if ( !defined $top || !grep { $_ eq $name } @KIT_MOUNTS ) {
        AAPP::Git::set_error("'$name' is no kit mount");
        return ( RETURN_FAIL, '' );
    }
    my ($code) = AAPP::Git::run_git( { dir => $top }, 'worktree', 'remove', ( $opt->{force} ? '--force' : () ), "$top/$name" );
    return ( $code == 0 ? RETURN_OK : RETURN_FAIL, '' );
}

1;
