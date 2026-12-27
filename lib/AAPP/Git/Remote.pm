package AAPP::Git::Remote;

use strict;
use warnings;
use utf8;
use 5.026;

use Exporter qw(import);
use AAPP::Constants qw(RETURN_OK RETURN_FAIL);
use AAPP::Git ();

# Remotes: fetch, pull, push, clone, the refs a remote holds. git never prompts for credentials here. Contract: lib/docs/core/git.md.

our @EXPORT_OK = qw(fetch pull push_refs clone remote_add remote_refs);

# Usage     : AAPP::Git::run_git( _run($opt), ... )
# Purpose   : The runner options every remote call takes: 'dir', and 'show' (git writes to the terminal).
# Returns   : Hash ref.
sub _run
{
    my ($opt) = @_;
    return { dir => $opt->{dir}, show => $opt->{show} };
}

# Usage     : AAPP::Git::run_git( ..., 'push', _quiet($opt), ... )
# Purpose   : '-q' unless the call shows git's output (then its progress and summary are wanted); with
#             'show' and 'quiet' git stays brief and only its errors reach the terminal.
# Returns   : List: ('-q') or ().
sub _quiet
{
    my ($opt) = @_;
    return $opt->{show} && !$opt->{quiet} ? () : ('-q');
}

# Usage     : my ($rc) = fetch('origin', ['refs/notes/*:refs/notes/*'], \%opt)
# Purpose   : Fetches from a remote (its default refspecs when none is given).
# Returns   : ($rc, '').
sub fetch
{
    AAPP::Git::list_only();
    my ( $remote, $specs, $opt ) = @_;
    my ($code) = AAPP::Git::run_git( _run($opt), 'fetch', _quiet($opt), $remote, @{ $specs // [] } );
    return ( $code == 0 ? RETURN_OK : RETURN_FAIL, '' );
}

# Usage     : my ($rc) = pull('origin', 'develop', { mode => 'ff-only', dir => $wt })
# Purpose   : Pulls a branch of a remote into the checked-out one (both undef: its upstream); 'mode' is
#             git pull's way to join them ('ff-only', 'rebase', 'no-rebase').
# Returns   : ($rc, '').
sub pull
{
    AAPP::Git::list_only();
    my ( $remote, $branch, $opt ) = @_;
    my @args = ( 'pull', _quiet($opt) );
    push @args, $remote if defined $remote;
    push @args, $branch if defined $remote && defined $branch;
    push @args, "--$opt->{mode}" if defined $opt->{mode};
    my ($code) = AAPP::Git::run_git( _run($opt), @args );
    return ( $code == 0 ? RETURN_OK : RETURN_FAIL, '' );
}

# Usage     : my ($rc) = push_refs('origin', ['develop'], { upstream => 1, dir => $wt })
# Purpose   : Pushes refs to a remote ('upstream' sets each branch's upstream); remote undef: the checked-
#             out branch to its upstream, as a plain git push does.
# Returns   : ($rc, ''); RETURN_FAIL when the remote refuses or is missing.
sub push_refs
{
    AAPP::Git::list_only();
    my ( $remote, $refs, $opt ) = @_;
    my ($code) = AAPP::Git::run_git( _run($opt), 'push', _quiet($opt), ( $opt->{upstream} ? '-u' : () ), ( defined $remote ? ( $remote, @{ $refs // [] } ) : () ) );
    return ( $code == 0 ? RETURN_OK : RETURN_FAIL, '' );
}

# Usage     : my ($rc) = remote_add('origin', $url, \%opt)
# Purpose   : Adds a remote with git's default fetch refspec.
# Returns   : ($rc, ''); RETURN_FAIL when the remote exists.
sub remote_add
{
    AAPP::Git::list_only();
    my ( $name, $url, $opt ) = @_;
    my ($code) = AAPP::Git::run_git( { dir => $opt->{dir} }, 'remote', 'add', $name, $url );
    AAPP::Git::Config::forget() if defined &AAPP::Git::Config::forget;
    return ( $code == 0 ? RETURN_OK : RETURN_FAIL, '' );
}

# Usage     : my ( $rc, $present ) = remote_refs('origin', ['refs/notes/commits', 'refs/notes/ai'], \%opt)
# Purpose   : Which of the given full refs the remote holds, asked in one ls-remote; its output is read,
#             so it takes no 'show'.
# Returns   : ($rc, array ref of the refs found, in the order given); RETURN_FAIL and none when ls-remote
#             fails.
sub remote_refs
{
    AAPP::Git::list_only();
    my ( $remote, $refs, $opt ) = @_;
    my ( $code, $out ) = AAPP::Git::run_git( { dir => $opt->{dir} }, 'ls-remote', $remote, @{$refs} );
    return ( RETURN_FAIL, [] ) if $code != 0;
    my %held = map { ( ( split /\t/ )[1] // '' ) => 1 } split( /\n/, $out // '' );
    return ( RETURN_OK, [ grep { $held{$_} } @{$refs} ] );
}

# Usage     : my ($rc) = clone($url, $dir, { depth => 1 })
# Purpose   : Clones a repository into $dir ('depth': that many commits).
# Returns   : ($rc, '').
sub clone
{
    AAPP::Git::list_only();
    my ( $url, $dir, $opt ) = @_;
    my ($code) = AAPP::Git::run_git( { show => $opt->{show} }, 'clone', _quiet($opt), ( $opt->{depth} ? ( '--depth', $opt->{depth} ) : () ), $url, $dir );
    return ( $code == 0 ? RETURN_OK : RETURN_FAIL, '' );
}

1;
