package AAPP::Git::Refs;

use strict;
use warnings;
use utf8;
use 5.026;

use Exporter qw(import);
use AAPP::Constants qw(RETURN_OK RETURN_FAIL);
use AAPP::Git ();

# Revisions, refs and branches. Contract: lib/docs/core/git.md.

our @EXPORT_OK = qw(rev short current_branch ref_exists refs_present branch_create branch_delete update_ref delete_ref
    remote_head refs_containing valid_branch_name upstream latest_tag unmerged_branches tag_create tag_delete);

# Usage     : my ($rc, $sha) = rev('HEAD', \%opt)
# Purpose   : The full object id a revision names.
# Returns   : ($rc, string); RETURN_FAIL and '' for a missing ref.
sub rev
{
    AAPP::Git::list_only();
    my ( $ref, $opt ) = @_;
    my ( $code, $out ) = AAPP::Git::run_git( { dir => $opt->{dir} }, 'rev-parse', '--verify', '--quiet', $ref );
    if ( $code != 0 ) {
        return ( RETURN_FAIL, '' );
    }
    return ( RETURN_OK, $out =~ s/\s+\z//r );
}

# Usage     : my ($rc, $short) = short('HEAD', { len => 7, dir => $wt })
# Purpose   : The unambiguous short form of a commit id ('len' its least length, git's default otherwise).
# Returns   : ($rc, string); RETURN_FAIL and '' for a missing ref.
sub short
{
    AAPP::Git::list_only();
    my ( $ref, $opt ) = @_;
    my $flag = defined $opt->{len} ? "--short=$opt->{len}" : '--short';
    my ( $code, $out ) = AAPP::Git::run_git( { dir => $opt->{dir} }, 'rev-parse', '--verify', '--quiet', $flag, $ref );
    return $code == 0 ? ( RETURN_OK, $out =~ s/\s+\z//r ) : ( RETURN_FAIL, '' );
}

# Usage     : my ($rc, $branch) = current_branch(\%opt)
# Purpose   : The branch checked out in the directory's work tree, read from its HEAD file (asked of git
#             only when the file names no branch, as with reftable).
# Returns   : ($rc, string): the branch, or 'HEAD' when detached; RETURN_FAIL and '' outside a repository.
sub current_branch
{
    AAPP::Git::list_only();
    my ($opt) = @_;
    my $paths = AAPP::Git::repo_paths($opt) or return ( RETURN_FAIL, '' );
    if ( open( my $fh, '<', "$paths->{git_dir}/HEAD" ) ) {
        my $head = <$fh> // '';
        close($fh);
        return ( RETURN_OK, $1 ) if $head =~ m{\Aref: refs/heads/(.+?)\s*\z};
        return ( RETURN_OK, 'HEAD' ) if $head =~ /\A[0-9a-f]{40,64}\s*\z/;
    }
    my ( $code, $out ) = AAPP::Git::run_git( { dir => $opt->{dir} }, 'symbolic-ref', '-q', '--short', 'HEAD' );
    return ( RETURN_OK, $out =~ s/\s+\z//r ) if $code == 0;
    return ( RETURN_OK, 'HEAD' ) if $code == 1;
    return ( RETURN_FAIL, '' );
}

# Usage     : my ($rc, $found) = refs_present(['refs/heads/develop', 'refs/remotes/*/develop'], \%opt)
# Purpose   : Which of several full refs exist, through one git for-each-ref; a '*' stands for one path
#             part (a remote's name).
# Returns   : ($rc, hash ref): each ref asked => 1 or 0; a ref with '*' => array ref of the matching refs,
#             in git's order.
sub refs_present
{
    AAPP::Git::list_only();
    my ( $refs, $opt ) = @_;
    my %found;
    if ( !@{$refs} ) {
        return ( RETURN_OK, \%found );
    }
    my ( $code, $out ) = AAPP::Git::run_git( { dir => $opt->{dir} }, 'for-each-ref', '--format=%(refname)', @{$refs} );
    if ( $code != 0 ) {
        return ( RETURN_FAIL, \%found );
    }
    my @listed = split( /\n/, $out );
    foreach my $ref ( @{$refs} ) {
        if ( index( $ref, '*' ) >= 0 ) {
            my $re = join( '[^/]+', map {quotemeta} split( /\*/, $ref, -1 ) );
            $found{$ref} = [ grep {/\A$re\z/} @listed ];
        } else {
            $found{$ref} = ( grep { $_ eq $ref } @listed ) ? 1 : 0;
        }
    }
    return ( RETURN_OK, \%found );
}

# Usage     : my ($rc, $yes) = ref_exists('refs/heads/develop', \%opt)
# Purpose   : Whether one full ref exists (refs_present for a single ref).
# Returns   : ($rc, 1 or 0).
sub ref_exists
{
    AAPP::Git::list_only();
    my ( $ref, $opt ) = @_;
    my ( $rc, $found ) = refs_present( [$ref], $opt );
    return ( $rc, $found->{$ref} // 0 );
}

# Usage     : my ($rc, $yes) = valid_branch_name('plan/P160-git')
# Purpose   : Whether a name may be a branch (git check-ref-format --branch).
# Returns   : ($rc, 1 or 0).
sub valid_branch_name
{
    AAPP::Git::list_only();
    my ( $name, $opt ) = @_;
    my ($code) = AAPP::Git::run_git( { dir => $opt->{dir} }, 'check-ref-format', '--branch', $name );
    return ( RETURN_OK, $code == 0 ? 1 : 0 );
}

# Usage     : my ($rc) = update_ref('refs/heads/develop', $new, { old => $expected, dir => $wt })
# Purpose   : Points a ref at a commit; with 'old', only when the ref still holds that value (a lost
#             race fails).
# Returns   : ($rc, '').
sub update_ref
{
    AAPP::Git::list_only();
    my ( $ref, $new, $opt ) = @_;
    my ($code) = AAPP::Git::run_git( { dir => $opt->{dir} }, 'update-ref', $ref, $new, ( defined $opt->{old} ? $opt->{old} : () ) );
    return ( $code == 0 ? RETURN_OK : RETURN_FAIL, '' );
}

# Usage     : my ($rc) = delete_ref('refs/aapp/stash/P-12', \%opt)
# Purpose   : Deletes a ref; a ref that does not exist is no failure.
# Returns   : ($rc, '').
sub delete_ref
{
    AAPP::Git::list_only();
    my ( $ref, $opt ) = @_;
    my ($code) = AAPP::Git::run_git( { dir => $opt->{dir} }, 'update-ref', '-d', $ref );
    return ( $code == 0 ? RETURN_OK : RETURN_FAIL, '' );
}

# Usage     : my ($rc, $upstream) = upstream({ dir => $wt })
# Purpose   : The upstream of the checked-out branch ('origin/develop').
# Returns   : ($rc, string); '' when the branch has none (not a failure).
sub upstream
{
    AAPP::Git::list_only();
    my ($opt) = @_;
    my ( $code, $out ) = AAPP::Git::run_git( { dir => $opt->{dir} }, 'rev-parse', '--abbrev-ref', '--symbolic-full-name', '@{u}' );
    return ( RETURN_OK, $code == 0 ? $out =~ s/\s+\z//r : '' );
}

# Usage     : my ($rc, $branch) = remote_head('origin', \%opt)
# Purpose   : The branch a remote's HEAD names ('origin/main'), as the last fetch recorded it.
# Returns   : ($rc, string); '' when the remote records none.
sub remote_head
{
    AAPP::Git::list_only();
    my ( $remote, $opt ) = @_;
    my ( $code, $out ) = AAPP::Git::run_git( { dir => $opt->{dir} }, 'symbolic-ref', '-q', '--short', "refs/remotes/$remote/HEAD" );
    return ( RETURN_OK, $out =~ s/\s+\z//r ) if $code == 0;
    return ( $code == 1 ? RETURN_OK : RETURN_FAIL, '' );
}

# Usage     : my ($rc, $refs) = refs_containing($sha, ['refs/heads/', 'refs/tags/'], \%opt)
# Purpose   : The refs (under the given prefixes) whose history holds a commit.
# Returns   : ($rc, array ref of full ref names); RETURN_FAIL for a missing commit.
sub refs_containing
{
    AAPP::Git::list_only();
    my ( $sha, $patterns, $opt ) = @_;
    my ( $code, $out ) = AAPP::Git::run_git( { dir => $opt->{dir} }, 'for-each-ref', '--format=%(refname)', '--contains', $sha, @{ $patterns // [] } );
    return $code == 0 ? ( RETURN_OK, [ grep { $_ ne '' } split( /\n/, $out ) ] ) : ( RETURN_FAIL, [] );
}

# Usage     : my ($rc, $tag) = latest_tag(\%opt)
# Purpose   : The newest tag reachable from HEAD (git describe --tags --abbrev=0).
# Returns   : ($rc, string); '' when there is none (not a failure).
sub latest_tag
{
    AAPP::Git::list_only();
    my ($opt) = @_;
    my ( $code, $out ) = AAPP::Git::run_git( { dir => $opt->{dir} }, 'describe', '--tags', '--abbrev=0' );
    return ( RETURN_OK, $code == 0 ? $out =~ s/\s+\z//r : '' );
}

# Usage     : my ($rc, $branches) = unmerged_branches('develop', \%opt)
# Purpose   : The local branches whose commits a branch does not hold yet.
# Returns   : ($rc, array ref of branch names).
sub unmerged_branches
{
    AAPP::Git::list_only();
    my ( $branch, $opt ) = @_;
    my ( $code, $out ) = AAPP::Git::run_git( { dir => $opt->{dir} }, 'branch', '--format=%(refname:short)', '--no-merged', $branch );
    return $code == 0 ? ( RETURN_OK, [ grep { $_ ne '' } split( /\n/, $out ) ] ) : ( RETURN_FAIL, [] );
}

# Usage     : my ($rc) = tag_create('v1.2.0', 'Release v1.2.0', { sign => 1, dir => $wt })
# Purpose   : An annotated tag on HEAD ('sign': a signed one).
# Returns   : ($rc, ''); RETURN_FAIL when the tag exists or signing fails.
sub tag_create
{
    AAPP::Git::list_only();
    my ( $name, $message, $opt ) = @_;
    my ($code) = AAPP::Git::run_git( { dir => $opt->{dir} }, 'tag', ( $opt->{sign} ? '-s' : '-a' ), $name, '-m', $message );
    return ( $code == 0 ? RETURN_OK : RETURN_FAIL, '' );
}

# Usage     : my ($rc) = tag_delete('v1.2.0', \%opt)
# Purpose   : Deletes a local tag.
# Returns   : ($rc, '').
sub tag_delete
{
    AAPP::Git::list_only();
    my ( $name, $opt ) = @_;
    my ($code) = AAPP::Git::run_git( { dir => $opt->{dir} }, 'tag', '-d', $name );
    return ( $code == 0 ? RETURN_OK : RETURN_FAIL, '' );
}

# Usage     : my ($rc) = branch_create('plan/P160-git', 'develop', \%opt)
# Purpose   : A branch at a base, with no upstream; an existing branch is not touched.
# Returns   : ($rc, '').
sub branch_create
{
    AAPP::Git::list_only();
    my ( $name, $base, $opt ) = @_;
    my ($code) = AAPP::Git::run_git( { dir => $opt->{dir} }, 'branch', '--no-track', $name, $base );
    return ( $code == 0 ? RETURN_OK : RETURN_FAIL, '' );
}

# Usage     : my ($rc) = branch_delete('plan/P160-git', \%opt)
# Purpose   : Deletes a branch, merged or not.
# Returns   : ($rc, '').
sub branch_delete
{
    AAPP::Git::list_only();
    my ( $name, $opt ) = @_;
    my ($code) = AAPP::Git::run_git( { dir => $opt->{dir} }, 'branch', '-D', $name );
    return ( $code == 0 ? RETURN_OK : RETURN_FAIL, '' );
}

1;
