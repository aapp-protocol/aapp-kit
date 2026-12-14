package AAPP::Runner::Companion;

use strict;
use warnings;
use utf8;
use 5.026;

use POSIX ();
use AAPP::Config ();
use AAPP::Constants qw(RETURN_OK RETURN_WARN);
use AAPP::JSON   ();
use AAPP::Logger ();
use AAPP::Paths  ();
use AAPP::Plan   ();
use AAPP::Runner ();
use AAPP::Git          ();
use AAPP::Git::Refs    ();
use AAPP::Git::History ();
use AAPP::Git::Index   ();

# The words of 'aapp companion'.
our @WORDS = qw(add list status push remove);

# A companion's name.
our $NAME_RE = qr/^[a-z0-9_-]+$/;

# A source that is cloned rather than registered.
our $URL_RE = qr{^(?:https?://|git@|ssh://)};

# Where worktree and clone companions go, below the current folder.
our $HOME_DIR = '.workspace/companion';

# The <name> target of every companion word: a lowercase word of letters, digits, '-' and '_'.
our $NAME = { name => 'name', count => 'one', check => \&name_ok };

# Usage     : AAPP::Runner::Companion->run( ( add | list | status | push | remove ) …)
# Purpose   : The companion noun: reads its first parameter and runs AAPP::Runner::Companion::<Word>; a
#             bare noun answers the advisory. Companions come in three topologies (checkout, worktree,
#             clone), each allowed to the write guard.
# Returns   : The word's result; a refusal for an unknown word.
sub run
{
    my ( $class, @args ) = @_;
    return AAPP::Runner::delegate( 'AAPP::Runner::Companion', 'companion word', \@WORDS, @args );
}

# Usage     : if ( name_ok($name) ) { ... }
# Purpose   : The check of a <name>: $NAME_RE.
# Returns   : 1 or 0.
sub name_ok { my ($given) = @_; return ( $given // '' ) =~ $NAME_RE ? 1 : 0; }

# Usage     : my @names = names()
# Purpose   : The registered companions, from aapp.companion.<name>.path.
# Returns   : The names, sorted.
sub names
{
    return map { /^aapp\.companion\.([^.]+)\.path$/ && AAPP::Config::git_get_all($_) ? $1 : () } AAPP::Config::keys_with_prefix('aapp.companion.');
}

# Usage     : my $m = metrics($path)
# Purpose   : A companion's branch, uncommitted entry count, whether it has an upstream, and how far it
#             is ahead of and behind it.
# Returns   : { branch, dirty, upstream, ahead, behind }
sub metrics
{
    my ($path) = @_;
    my $branch = AAPP::Paths::branch_of($path);
    my ( undef, $status )   = AAPP::Git::Index::status( { dir => $path } );
    my ( undef, $upstream ) = AAPP::Git::Refs::upstream( { dir => $path } );
    my ( $ahead, $behind ) = ( 0, 0 );
    if ( $upstream ne '' ) {
        my ( undef, $counts ) = AAPP::Git::History::ahead_behind( 'HEAD', '@{u}', { dir => $path } );
        ( $ahead, $behind ) = @{$counts};
    }
    return {
        branch   => $branch // 'HEAD',
        dirty    => scalar( @{$status} ),
        upstream => $upstream ne '' ? 1 : 0,
        ahead    => $ahead,
        behind   => $behind,
    };
}

# Usage     : my $value = git_config($key)
# Purpose   : A setting as git holds it (AAPP::Config's writes keep it current in this process).
# Returns   : The value, or ''.
sub git_config
{
    my ($key) = @_;
    return ( AAPP::Config::git_get($key) // '' ) =~ s/\s+\z//r;
}

# Usage     : observed($action, $name, $mode, $path [, $metrics])
# Purpose   : The companion event and its post-companion-<action> hook; a failed hook is a warning step.
# Returns   : RETURN_OK, or RETURN_WARN when the hook failed.
sub observed
{
    my ( $action, $name, $mode, $path, $m ) = @_;
    $m //= { dirty => 0, ahead => 0, behind => 0 };
    my %data = ( name => $name, mode => $mode, path => $path, dirty => $m->{dirty} + 0, ahead => $m->{ahead} + 0, behind => $m->{behind} + 0 );
    AAPP::Logger::log_event( 'companion', $action, \%data );
    my $json = AAPP::Plan::hook_data(
        command => '"companion"',
        event   => AAPP::JSON::json_str($action),
        ( map { $_ => AAPP::JSON::json_str( $data{$_} ) } qw(name mode path) ),
        ( map { $_ => AAPP::JSON::json_num( $data{$_} ) } qw(dirty ahead behind) ),
    );
    if ( AAPP::Plan::hook( "post-companion-$action", $json ) != RETURN_OK ) {
        AAPP::Logger::print_msg( RETURN_WARN, "[Companion] A post-companion-$action hook failed; the $action stands.", 1 );
        return RETURN_WARN;
    }
    return RETURN_OK;
}

# Usage     : unregister($name, $path)
# Purpose   : Removes a companion's settings and its path from aapp.allowPath, keeping the other paths.
# Returns   : 1
sub unregister
{
    my ( $name, $path ) = @_;
    my @keep = grep { $_ ne '' && $_ ne $path } AAPP::Config::git_get_all('aapp.allowPath');
    AAPP::Config::unset('aapp.allowPath');
    foreach my $path_kept (@keep) {
        my ( $rc, $message ) = AAPP::Config::add( 'aapp.allowPath', $path_kept );
        AAPP::Logger::print_msg( $rc, $message, 1 ) if $rc != RETURN_OK;
    }
    AAPP::Config::unset("aapp.companion.$name.$_") foreach qw(path mode);
    return 1;
}

# Usage     : if ( is_repository($path) ) { ... }
# Purpose   : Tells whether a folder is in a git repository.
# Returns   : 1 or 0.
sub is_repository
{
    my ($path) = @_;
    return ( -d $path && ( AAPP::Git::git_dir( { dir => $path } ) )[0] == RETURN_OK ) ? 1 : 0;
}

# Usage     : my $n = commit_count($path, $range)
# Purpose   : The number of commits in a range.
# Returns   : The count, 0 when git fails.
sub commit_count
{
    my ( $path, $range ) = @_;
    my ( undef, $n ) = AAPP::Git::History::count( $range, { dir => $path } );
    return $n;
}

# Usage     : my $when = fetched_at($path)
# Purpose   : When the companion last fetched, from its FETCH_HEAD.
# Returns   : 'YYYY-MM-DD HH:MM:SS' in local time, or '' when it never fetched.
sub fetched_at
{
    my ($path) = @_;
    my ( $ok, $dir ) = AAPP::Git::git_dir( { dir => $path } );
    return '' if $ok != RETURN_OK;
    my $mtime = ( stat("$dir/FETCH_HEAD") )[9] // return '';
    return POSIX::strftime( '%Y-%m-%d %H:%M:%S', localtime($mtime) );
}

1;
