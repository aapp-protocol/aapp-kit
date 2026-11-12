package AAPP::Runner::Companion;

use strict;
use warnings;
use utf8;
use 5.026;

use Cwd        ();
use File::Path ();
use POSIX      ();
use AAPP::Config ();
use AAPP::Constants qw(RETURN_OK RETURN_FAIL);
use AAPP::JSON   ();
use AAPP::Logger ();
use AAPP::Paths  ();
use AAPP::Plan   ();

# The words of 'aapp companion'; with none, list.
our %ACTIONS = (
    add    => \&add,
    status => \&status,
    push   => \&push_companion,
    remove => \&remove,
    rm     => \&remove,
    list   => \&list,
    ls     => \&list,
    help   => \&help,
    '-h'     => \&help,
    '--help' => \&help,
);

# A companion's name.
our $NAME_RE = qr/^[a-z0-9_-]+$/;

# A source that is cloned rather than registered.
our $URL_RE = qr{^(?:https?://|git@|ssh://)};

# Where worktree and clone companions go, below the current folder.
our $HOME_DIR = '.workspace/companion';

# Usage     : AAPP::Runner::Companion->run([add <name> <path> [worktree] | add <name> <url> | status [name] | push <name> | remove <name> [force] | list | help])
# Purpose   : 'aapp companion': registers, reports on, pushes and removes companion repositories in
#             three topologies (checkout, worktree, clone), each allowed to the write guard.
# Returns   : RETURN_OK; RETURN_FAIL when refused or git fails.
sub run
{
    my ( $class, $action, @args ) = @_;
    $action //= 'list';
    my $code = $ACTIONS{$action};
    if ( !defined $code ) {
        print STDERR "❌ [Companion] Unknown subcommand '$action'. Run 'aapp companion help'.\n";
        return RETURN_FAIL;
    }
    return $code->(@args);
}

# Usage     : add($name, $path_or_url [, 'worktree'])
# Purpose   : Registers an existing checkout where it is, makes a worktree of a non-AAPP repository, or
#             clones a URL, under .workspace/companion/<name>; records path and mode and allows the path.
# Returns   : RETURN_OK; RETURN_FAIL when refused.
sub add
{
    my ( $name, $source, $opt ) = @_;
    if ( ( $name // '' ) eq '' || ( $source // '' ) eq '' ) {
        return _refuse('Usage: aapp companion add <name> <path> [worktree] | aapp companion add <name> <url>');
    }
    if ( $name !~ $NAME_RE ) {
        return _refuse("Invalid companion name '$name': must contain only lowercase alphanumeric characters, dashes, or underscores.");
    }
    my $existing = git_config("aapp.companion.$name.path");
    return _refuse("Companion '$name' is already registered at '$existing'.") if $existing ne '';
    my $mode = ( $opt // '' ) eq 'worktree' ? 'worktree' : ( $source =~ $URL_RE || ( $source =~ /\.git$/ && !-d $source ) ) ? 'clone' : 'checkout';
    if ( $mode ne 'clone' && !_is_repository($source) ) {
        return _refuse("Path '$source' is not a valid Git repository.");
    }
    my $path;
    if ( $mode eq 'checkout' ) {
        $path = AAPP::Paths::abs_path($source);
    } else {
        $path = AAPP::Paths::abs_path("$HOME_DIR/$name");
        if ( $mode eq 'worktree' ) {
            my $from = AAPP::Paths::abs_path($source);
            if ( -f "$from/aapp" || -d "$from/.agents" || -d "$from/.plans" ) {
                return _refuse("$source uses AAPP. Raw worktrees lack linked kit hooks. Start the plan in $source ('aapp start <id>') and register its worktree here: 'aapp companion add $name <path-to-worktree>'.");
            }
            return _refuse("Destination '$path' already exists.") if -d $path;
            File::Path::make_path($HOME_DIR);
            if ( !( AAPP::Paths::git_capture( '-C', $from, 'worktree', 'add', $path, 'HEAD' ) )[0]
                && !( AAPP::Paths::git_capture( '-C', $from, 'worktree', 'add', $path ) )[0] )
            {
                return _refuse("Cannot create a worktree of '$source' at '$path'.");
            }
        } else {
            return _refuse("Destination '$path' already exists.") if -d $path;
            File::Path::make_path($HOME_DIR);
            return _refuse("Cannot clone '$source' into '$path'.") if system( 'git', 'clone', '-q', $source, $path ) != 0;
        }
    }
    AAPP::Config::set( "aapp.companion.$name.path", $path );
    AAPP::Config::set( "aapp.companion.$name.mode", $mode );
    system( 'git', 'config', '--local', '--add', 'aapp.allowPath', $path );
    my %said = ( checkout => "🔗 [Companion] Registered '$name' (checkout) at $path.", worktree => "🌳 [Companion] Created worktree for '$name' at $path.", clone => "📦 [Companion] Cloned '$name' into $path." );
    print "$said{$mode}\n";
    return observed( 'add', $name, $mode, $path );
}

# Usage     : status([name])
# Purpose   : Each companion's branch, ahead/behind its upstream, uncommitted count and last fetch,
#             read offline.
# Returns   : RETURN_OK; RETURN_FAIL for an unknown name.
sub status
{
    my ($target) = @_;
    my @names;
    if ( defined $target && $target ne '' ) {
        return _refuse("Companion '$target' not found.") if git_config("aapp.companion.$target.path") eq '';
        @names = ($target);
    } else {
        @names = names();
    }
    if ( !@names ) {
        print "No companion repositories registered. Run 'aapp companion add' to register one.\n";
        return RETURN_OK;
    }
    foreach my $name (@names) {
        my $path = git_config("aapp.companion.$name.path");
        my $mode = git_config("aapp.companion.$name.mode") || 'unknown';
        if ( !-d $path ) {
            printf( "  • %-14s [%s] missing at %s\n", $name, $mode, $path );
            next;
        }
        my $m       = metrics($path);
        my $fetched = _fetched_at($path);
        printf( "  • %-14s [%s] (%s) -> ahead: %d, behind: %d, dirty: %d%s\n",
            $name, $mode, $m->{branch}, $m->{ahead}, $m->{behind}, $m->{dirty}, $fetched eq '' ? '' : " (fetched: $fetched)" );
        observed( 'status', $name, $mode, $path, $m );
    }
    return RETURN_OK;
}

# Usage     : push_companion($name)
# Purpose   : Pushes a clean companion to its upstream branch.
# Returns   : RETURN_OK; RETURN_FAIL when refused or the push fails.
sub push_companion
{
    my ($name) = @_;
    return _refuse('Usage: aapp companion push <name>') if ( $name // '' ) eq '';
    my $path = git_config("aapp.companion.$name.path");
    return _refuse("Companion '$name' not found.") if $path eq '' || !-d $path;
    my $m = metrics($path);
    return _refuse("'$name' has $m->{dirty} uncommitted changes; commit or stash before push.") if $m->{dirty} > 0;
    return _refuse("'$name' has no configured upstream tracking branch.") if !$m->{upstream};
    return RETURN_FAIL if system( 'git', '-C', $path, 'push' ) != 0;
    return observed( 'push', $name, git_config("aapp.companion.$name.mode"), $path, $m );
}

# Usage     : remove($name [, 'force'])
# Purpose   : Unregisters a companion: a checkout is kept on disk; a worktree or clone is removed, unless
#             it holds uncommitted changes or unpushed commits and force is not given.
# Returns   : RETURN_OK; RETURN_FAIL when refused.
sub remove
{
    my ( $name, $force ) = @_;
    return _refuse('Usage: aapp companion remove <name> [force]') if ( $name // '' ) eq '';
    my $path = git_config("aapp.companion.$name.path");
    my $mode = git_config("aapp.companion.$name.mode") || 'checkout';
    return _refuse("Companion '$name' not found.") if $path eq '';
    if ( $mode eq 'checkout' ) {
        _unregister( $name, $path );
        print "🔓 [Companion] Unregistered '$name' (checkout preserved at $path).\n";
        return observed( 'remove', $name, $mode, $path );
    }
    my $m = { dirty => 0, ahead => 0, behind => 0 };
    if ( -d $path ) {
        $m = metrics($path);
        $m->{ahead} = _count( $path, 'HEAD' ) if !$m->{upstream};
    }
    if ( ( $force // '' ) ne 'force' && ( $m->{dirty} > 0 || $m->{ahead} > 0 ) ) {
        print STDERR "❌ [Companion] '$name' has uncommitted changes ($m->{dirty}) or unpushed commits ($m->{ahead}).\n",
            "   Use 'aapp companion remove $name force' to remove anyway.\n";
        return RETURN_FAIL;
    }
    if ( -d $path ) {
        if ( $mode ne 'worktree' || !( AAPP::Paths::git_capture( '-C', $path, 'worktree', 'remove', '--force', $path ) )[0] ) {
            File::Path::remove_tree($path);
        }
    }
    _unregister( $name, $path );
    print "🗑️  [Companion] Removed companion '$name' ($mode at $path).\n";
    return observed( 'remove', $name, $mode, $path, $m );
}

# Usage     : list()
# Purpose   : Each registered companion with its mode, branch and path.
# Returns   : RETURN_OK
sub list
{
    my @names = names();
    if ( !@names ) {
        print "No companion repositories registered.\n";
        return RETURN_OK;
    }
    foreach my $name (@names) {
        my $path   = git_config("aapp.companion.$name.path");
        my $mode   = git_config("aapp.companion.$name.mode") || 'unknown';
        my $branch = -d $path ? metrics($path)->{branch} : 'unknown';
        printf( "%-14s [%-8s] (%s) %s\n", $name, $mode, $branch, $path );
    }
    return RETURN_OK;
}

# Usage     : help()
# Purpose   : Prints the forms of 'aapp companion'.
# Returns   : RETURN_OK
sub help
{
    print "aapp companion add <name> <path> [worktree] | aapp companion add <name> <url>\n",
        "aapp companion status [name]\n", "aapp companion push <name>\n", "aapp companion remove <name> [force]\n", "aapp companion list\n";
    return RETURN_OK;
}

# Usage     : my @names = names()
# Purpose   : The registered companions, from aapp.companion.<name>.path.
# Returns   : The names, in config order.
sub names
{
    my ( undef, $out ) = AAPP::Paths::git_capture( 'config', '--get-regexp', '^aapp\.companion\..*\.path$' );
    return map { /^aapp\.companion\.([^.]+)\.path/ ? $1 : () } split( /\n/, $out // '' );
}

# Usage     : my $m = metrics($path)
# Purpose   : A companion's branch, uncommitted entry count, whether it has an upstream, and how far it
#             is ahead of and behind it.
# Returns   : { branch, dirty, upstream, ahead, behind }
sub metrics
{
    my ($path) = @_;
    my ( $ok, $branch ) = AAPP::Paths::git_capture( '-C', $path, 'rev-parse', '--abbrev-ref', 'HEAD' );
    my ( undef, $status ) = AAPP::Paths::git_capture( '-C', $path, 'status', '--porcelain' );
    my ($upstream) = AAPP::Paths::git_capture( '-C', $path, 'rev-parse', '--abbrev-ref', '--symbolic-full-name', '@{u}' );
    my ( $ahead, $behind ) = ( 0, 0 );
    if ($upstream) {
        my ( undef, $counts ) = AAPP::Paths::git_capture( '-C', $path, 'rev-list', '--left-right', '--count', 'HEAD...@{u}' );
        ( $ahead, $behind ) = ( ( $counts // '' ) =~ /(\d+)\s+(\d+)/ ) ? ( $1, $2 ) : ( 0, 0 );
    }
    return {
        branch   => $ok ? $branch =~ s/\s+\z//r : 'HEAD',
        dirty    => scalar( grep { $_ ne '' } split( /\n/, $status // '' ) ),
        upstream => $upstream ? 1 : 0,
        ahead    => $ahead,
        behind   => $behind,
    };
}

# Usage     : my $value = git_config($key)
# Purpose   : A setting read from git config directly, so a value written in this process is seen.
# Returns   : The value, or ''.
sub git_config
{
    my ($key) = @_;
    my ( undef, $value ) = AAPP::Paths::git_capture( 'config', '--get', $key );
    return ( $value // '' ) =~ s/\s+\z//r;
}

# Usage     : observed($action, $name, $mode, $path [, $metrics])
# Purpose   : The companion event and its post-companion-<action> hook.
# Returns   : RETURN_OK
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
        AAPP::Logger::print_msg( 'WARN', "[Companion] A post-companion-$action hook failed; the $action stands." );
    }
    return RETURN_OK;
}

# Usage     : _unregister($name, $path)
# Purpose   : Removes a companion's settings and its path from aapp.allowPath, keeping the other paths.
# Returns   : 1
sub _unregister
{
    my ( $name, $path ) = @_;
    my ( undef, $out ) = AAPP::Paths::git_capture( 'config', '--get-all', 'aapp.allowPath' );
    my @keep = grep { $_ ne '' && $_ ne $path } split( /\n/, $out // '' );
    AAPP::Paths::git_capture( 'config', '--local', '--unset-all', 'aapp.allowPath' );
    system( 'git', 'config', '--local', '--add', 'aapp.allowPath', $_ ) foreach @keep;
    AAPP::Paths::git_capture( 'config', '--local', '--unset-all', "aapp.companion.$name.$_" ) foreach qw(path mode);
    return 1;
}

# Usage     : if ( _is_repository($path) ) { ... }
# Purpose   : Tells whether a folder is in a git repository.
# Returns   : 1 or 0.
sub _is_repository
{
    my ($path) = @_;
    return ( -d $path && ( AAPP::Paths::git_capture( '-C', $path, 'rev-parse', '--git-dir' ) )[0] ) ? 1 : 0;
}

# Usage     : my $n = _count($path, $range)
# Purpose   : The number of commits in a range.
# Returns   : The count, 0 when git fails.
sub _count
{
    my ( $path, $range ) = @_;
    my ( $ok, $n ) = AAPP::Paths::git_capture( '-C', $path, 'rev-list', '--count', $range );
    return $ok && $n =~ /(\d+)/ ? $1 : 0;
}

# Usage     : my $when = _fetched_at($path)
# Purpose   : When the companion last fetched, from its FETCH_HEAD.
# Returns   : 'YYYY-MM-DD HH:MM:SS' in local time, or '' when it never fetched.
sub _fetched_at
{
    my ($path) = @_;
    my ( $ok, $dir ) = AAPP::Paths::git_capture( '-C', $path, 'rev-parse', '--git-dir' );
    return '' if !$ok;
    $dir = AAPP::Paths::abs_path( $dir =~ s/\s+\z//r, $path );
    my $mtime = ( stat("$dir/FETCH_HEAD") )[9] // return '';
    return POSIX::strftime( '%Y-%m-%d %H:%M:%S', localtime($mtime) );
}

# Usage     : return _refuse($message)
# Purpose   : Prints a companion refusal on stderr.
# Returns   : RETURN_FAIL
sub _refuse
{
    my ($message) = @_;
    print STDERR "❌ [Companion] $message\n";
    return RETURN_FAIL;
}

1;
