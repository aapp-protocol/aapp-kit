package AAPP::Sync;

use strict;
use warnings;
use utf8;
use 5.026;

use File::Basename ();
use AAPP::Config ();
use AAPP::Constants qw(RETURN_OK RETURN_WARN RETURN_FAIL DEFAULT_REMOTE DEFAULT_SYNC_WORKTREES DEFAULT_PULL_STRATEGY);
use AAPP::Hook           ();
use AAPP::HookDispatcher ();
use AAPP::JSON           ();
use AAPP::Logger         ();
use AAPP::Paths          ();
use AAPP::Git::Refs      ();
use AAPP::Git::Index     ();
use AAPP::Git::Remote    ();
use AAPP::Runner         ();
use AAPP::Runner::Note   ();
use AAPP::Util           ();

# The sync strategies: core git, or a registered on-sync handler.
our @STRATEGIES = qw(builtin hook);

# Worktree names never pushed or pulled (P-75): the offline worktree holds temporary ids.
our @NEVER_SYNCED = qw(offline .offline);

# The telemetry action of each verb.
our %EVENT_ACTION = ( push => 'push', pull => 'pull', sync => 'pull_push' );

# Usage     : my $spec = spec('push')
# Purpose   : The spec of 'push | pull | sync [ <remote> ] [ builtin | hook ]': one optional remote, a
#             known one, and the strategy tokens, which win over a remote of the same name.
# Returns   : The spec.
sub spec
{
    my ($action) = @_;
    return { verb => $action, targets => [ { name => 'remote', count => 'optional', check => \&remote_known } ], tokens => [@STRATEGIES], texts => 0 };
}

# Usage     : if ( remote_known($name) ) { ... }
# Purpose   : The check of a <remote>: one of the repository's remotes.
# Returns   : 1 or 0.
sub remote_known
{
    my ($given) = @_;
    return ( grep { $_ eq $given } AAPP::Config::remotes() ) ? 1 : 0;
}

# Usage     : my $answer = AAPP::Sync::command('push', @args)
# Purpose   : 'aapp push | pull | sync': reads the arguments by spec(), then run().
# Returns   : The result: action, remote, strategy, worktrees (each name and outcome); a refusal.
sub command
{
    my ( $action, @args ) = @_;
    my ( $rc, $parsed ) = AAPP::Util::args_read( spec($action), @args );
    if ( $rc != RETURN_OK ) {
        return AAPP::Runner::refusal($parsed);
    }
    my @strategy = grep { $parsed->{tokens}{$_} } @STRATEGIES;
    if ( @strategy > 1 ) {
        return AAPP::Runner::refusal("'builtin' and 'hook' are one choice: give one; see 'aapp help $action'");
    }
    my ( $code, $message, $data ) = run( $action, $parsed->{targets}[0] // '', $strategy[0] // '' );
    return { rc => $code, message => $message, data => $data };
}

# Usage     : my ($code, $message, $data) = AAPP::Sync::run($action, $remote, $strategy)
# Purpose   : Moves the kit worktrees named by aapp.syncWorktrees to or from the remote ('' for the
#             default one), with core git or through the on-sync handler ('' for the configured
#             strategy); a pre-sync handler may refuse; pull and sync refuse a dirty worktree. Prints its
#             progress. Logs the sync event with its outcome and, after success, dispatches post-sync.
# Returns   : RETURN_OK or RETURN_FAIL, the refusal ('' on success), and the data: action, remote,
#             strategy, worktrees (each name and outcome).
sub run
{
    my ( $action, $remote, $strategy ) = @_;
    my $root = AAPP::Paths::resolve()->{root};
    my $s    = { action => $action, root => $root, remote => $remote, strategy => $strategy, worktrees => [], outcomes => {} };
    my ( $code, $message ) = _run($s);
    AAPP::Logger::log_event( 'sync', 'sync', {
        action    => $EVENT_ACTION{$action},
        remote    => $s->{remote},
        worktrees => [ map { _bare($_) } @{ $s->{worktrees} } ],
        status    => $code == RETURN_OK ? 'ok' : 'failed',
    } );
    my $data = {
        action    => $action,
        remote    => $s->{remote},
        strategy  => $s->{strategy},
        worktrees => [ map { { name => _bare($_), outcome => $s->{outcomes}{$_} // 'not reached' } } @{ $s->{worktrees} } ],
    };
    return ( $code, $message, $data );
}

# Usage     : my ($code, $message) = _run($s)
# Purpose   : The steps of run: remote, worktrees, strategy, pre-flight, transfer.
# Returns   : RETURN_OK and '', or RETURN_FAIL and the refusal.
sub _run
{
    my ($s) = @_;
    $s->{remote} = default_remote() if $s->{remote} eq '';
    if ( !remote_known( $s->{remote} ) ) {
        return ( RETURN_FAIL, "Git remote '$s->{remote}' does not exist. Configure a remote using 'git remote add $s->{remote} <url>'." );
    }
    my $wanted = worktree_setting();
    my @tokens = split( ' ', $wanted );
    if ( grep { my $t = $_; grep { $_ eq $t } @NEVER_SYNCED } @tokens ) {
        return ( RETURN_FAIL,
            "aapp.syncWorktrees names 'offline'. The .offline worktree is never pushed or pulled: it holds what was staged while a provider "
                . "was unreachable. Publish it with 'aapp offline sync', and remove 'offline' from the list: git config aapp.syncWorktrees \""
                . DEFAULT_SYNC_WORKTREES
                . '"' );
    }
    $s->{worktrees} = [ grep {defined} map { -d "$s->{root}/.$_" ? ".$_" : -d "$s->{root}/$_" ? $_ : undef } @tokens ];
    if ( !@{ $s->{worktrees} } ) {
        AAPP::Logger::print_msg( RETURN_WARN, "No active AAPP worktrees found on disk from '$wanted'.", 1 );
        return ( RETURN_OK, '' );
    }
    $s->{strategy} = resolve_strategy( $s->{root}, $s->{strategy} );
    if ( !grep { $_ eq $s->{strategy} } @STRATEGIES ) {
        return ( RETURN_FAIL, "Invalid sync strategy '$s->{strategy}'. Supported: 'builtin', 'hook'." );
    }
    my $handler = $s->{strategy} eq 'hook' ? on_sync_handler( $s->{root} ) : undef;
    if ( $s->{strategy} eq 'hook' && !defined $handler ) {
        return ( RETURN_FAIL, "aapp.syncStrategy=hook but this machine has no executable handler registered for on-sync. Register one: " . AAPP::Hook::command_text(qw(add <path> event on-sync)) );
    }
    if ( $s->{action} ne 'push' ) {
        foreach my $wt ( @{ $s->{worktrees} } ) {
            my ( undef, $dirty ) = AAPP::Git::Index::has_changes( { dir => "$s->{root}/$wt" } );
            next if !$dirty;
            return ( RETURN_FAIL,
                "Pre-flight check failed: uncommitted changes detected in $wt ($s->{root}/$wt). Aborting $s->{action} to preserve uncommitted work and prevent merge conflicts." );
        }
    }
    if ( AAPP::HookDispatcher::dispatch_hook( 'pre-sync', _data($s), $s->{root} ) != 0 ) {
        return ( RETURN_FAIL, "[pre-sync Refusal] Hook 'pre-sync' vetoed '$s->{action}'." );
    }
    my ( $code, $message ) = $s->{strategy} eq 'hook' ? _through_hook( $s, $handler ) : _builtin($s);
    return ( $code, $message ) if $code != RETURN_OK;
    AAPP::HookDispatcher::dispatch_hook( 'post-sync', _data( $s, command => 'sync', event => 'sync' ), $s->{root} );
    return ( RETURN_OK, '' );
}

# Usage     : my $names = AAPP::Sync::worktree_setting()
# Purpose   : The kit worktrees push, pull and sync move (aapp.syncWorktrees), DEFAULT_SYNC_WORKTREES when
#             unset or empty.
# Returns   : The space-separated names.
sub worktree_setting
{
    my $names = AAPP::Config::get('aapp.syncWorktrees') // '';
    return $names ne '' ? $names : DEFAULT_SYNC_WORKTREES;
}

# Usage     : my $remote = default_remote()
# Purpose   : aapp.remote, else the repository's first remote, else the default remote.
# Returns   : The remote name.
sub default_remote
{
    my $remote = AAPP::Config::get('aapp.remote') // '';
    return $remote if $remote ne '';
    return ( AAPP::Config::remotes() )[0] // DEFAULT_REMOTE;
}

# Usage     : my $strategy = resolve_strategy($root, $given)
# Purpose   : The strategy given on the command line, else aapp.syncStrategy, else 'hook' when an on-sync
#             handler is registered, else 'builtin'.
# Returns   : The strategy word (unchecked).
sub resolve_strategy
{
    my ( $root, $given ) = @_;
    return $given if $given ne '';
    my $set = AAPP::Config::get('aapp.syncStrategy') // '';
    return $set if $set ne '';
    return defined on_sync_handler($root) ? 'hook' : 'builtin';
}

# Usage     : my $path = on_sync_handler($root)
# Purpose   : The first executable on-sync handler this machine has registered.
# Returns   : Its absolute path, or undef.
sub on_sync_handler
{
    my ($root) = @_;
    my ( $rc, $hooks ) = AAPP::Hook::registered_hooks('on-sync');
    return if $rc != RETURN_OK;
    foreach my $file ( map { AAPP::Hook::script_file( $_->{path}, $root ) } @{$hooks} ) {
        return $file if -f $file && -x $file;
    }
    return;
}

# Usage     : my ($code, $message) = _through_hook($s, $handler)
# Purpose   : Hands the transfer to the on-sync handler, its action, remote and worktrees in the
#             environment and the envelope on its stdin.
# Returns   : RETURN_OK and '', or RETURN_FAIL and the refusal when the handler fails.
sub _through_hook
{
    my ( $s, $handler ) = @_;
    AAPP::Logger::print_msg( RETURN_OK, "Delegating '$s->{action}' transport to on-sync hook ($handler)...", 1 );
    local $ENV{AAPP_EVENT}     = 'on-sync';
    local $ENV{AAPP_ACTION}    = $s->{action};
    local $ENV{AAPP_REMOTE}    = $s->{remote};
    local $ENV{AAPP_WORKTREES} = join( ' ', @{ $s->{worktrees} } );
    local $ENV{AAPP_MODE}      = 'gate';
    _name_outgoing_hooks($s) if $s->{action} ne 'pull';
    if ( AAPP::HookDispatcher::dispatch_hook( 'on-sync', _data($s), $s->{root} ) != 0 ) {
        $s->{outcomes}{$_} = 'failed' foreach @{ $s->{worktrees} };
        return ( RETURN_FAIL, "Hook transport failed during $s->{action}." );
    }
    $s->{outcomes}{$_} = 'through the hook' foreach @{ $s->{worktrees} };
    _name_registry_changes($s) if $s->{action} ne 'push';
    AAPP::Logger::print_msg( RETURN_OK, 'All AAPP worktrees synchronized successfully via hook.', 1 );
    return ( RETURN_OK, '' );
}

# Usage     : my ($code, $message) = _builtin($s)
# Purpose   : Pulls and/or pushes each worktree with core git, then the notes when aapp.notesRemote is set.
# Returns   : RETURN_OK and '', or RETURN_FAIL and the refusal when a worktree fails.
sub _builtin
{
    my ($s)      = @_;
    my $strategy = AAPP::Config::get('aapp.pullStrategy') // DEFAULT_PULL_STRATEGY;
    my %start    = (
        pull => "Pulling AAPP worktrees from '$s->{remote}' (--$strategy)...",
        push => "Pushing AAPP worktrees to '$s->{remote}'...",
        sync => "Syncing AAPP worktrees with '$s->{remote}'...",
    );
    my %done = ( pull => 'pulled', push => 'pushed', sync => 'synchronized' );
    AAPP::Logger::print_msg( RETURN_OK, $start{ $s->{action} }, 1 );
    if ( $s->{action} ne 'push' ) {
        AAPP::Logger::print_msg( RETURN_OK, "Pulling updates (--$strategy)...", 1 ) if $s->{action} eq 'sync';
        foreach my $wt ( @{ $s->{worktrees} } ) {
            pull_worktree( $s, $wt, $strategy ) or return ( RETURN_FAIL, "Error pulling $wt from $s->{remote}. Fast-forward or network failure." );
        }
        _notes( 'pull', \&AAPP::Runner::Note::pull_notes );
        _name_registry_changes($s);
    }
    if ( $s->{action} ne 'pull' ) {
        _name_outgoing_hooks($s);
        AAPP::Logger::print_msg( RETURN_OK, 'Pushing worktrees...', 1 ) if $s->{action} eq 'sync';
        foreach my $wt ( @{ $s->{worktrees} } ) {
            push_worktree( $s, $wt ) or return ( RETURN_FAIL, "Error pushing $wt to $s->{remote}." );
        }
        _notes( 'push', \&AAPP::Runner::Note::push_notes );
    }
    AAPP::Logger::print_msg( RETURN_OK, "All AAPP worktrees $done{$s->{action}} successfully.", 1 );
    return ( RETURN_OK, '' );
}

# Usage     : _name_registry_changes($s)
# Purpose   : After a pull: names each hook whose line in the team's registry is not what this machine has
#             registered, with the command that settles it. It only reports.
# Returns   : 1
sub _name_registry_changes
{
    my ($s) = @_;
    return 1 if !_moves_agents($s);
    my %said = (
        new     => 'has a hook this machine has not registered',
        changed => 'has another hash, timeout or mode for a hook of this machine',
        gone    => 'no longer has a hook that still runs here',
    );
    my ( $rc, $found ) = AAPP::Hook::registry_differences();
    return _hook_warning($found) if $rc != RETURN_OK;
    _hook_warning("After the pull from '$s->{remote}' the team's registry $said{ $_->{kind} }: " . _hook_name( $_->{hook} ) . ". Review it, then: $_->{command}" ) foreach @{$found};
    return 1;
}

# Usage     : _name_outgoing_hooks($s)
# Purpose   : Before a push: names each hook whose script here is not the one the team's registry has, and
#             each one the commits to be pushed add, change or remove there. It only reports.
# Returns   : 1
sub _name_outgoing_hooks
{
    my ($s) = @_;
    return 1 if !_moves_agents($s);
    my ( $rc, $stale ) = AAPP::Hook::team_stale();
    return _hook_warning($stale) if $rc != RETURN_OK;
    foreach my $hook ( @{$stale} ) {
        _hook_warning( "The script of a hook is not the one the team's registry has: " . _hook_name($hook) . '. The others would have it refused; to register it as it is now: ' . AAPP::Hook::add_command($hook) );
    }
    my %said = ( new => 'adds a hook to', changed => 'changes a hook in', gone => 'removes a hook from' );
    ( $rc, my $found ) = AAPP::Hook::registry_outgoing( $s->{remote} );
    return _hook_warning($found) if $rc != RETURN_OK;
    _hook_warning( "The push to '$s->{remote}' $said{ $_->{kind} } the team's registry: " . _hook_name( $_->{hook} ) ) foreach @{$found};
    return 1;
}

# Usage     : if ( _moves_agents($s) ) { ... }
# Purpose   : Whether this run moves the .agents worktree, which holds the team's registry.
# Returns   : 1 or 0.
sub _moves_agents { my ($s) = @_; return ( grep { _bare($_) eq 'agents' } @{ $s->{worktrees} } ) ? 1 : 0; }

# Usage     : my $text = _hook_name($hook)
# Purpose   : A hook as these messages name it.
# Returns   : 'pre-done .agents/hooks/gate.sh'
sub _hook_name { my ($hook) = @_; return "$hook->{event} $hook->{path}"; }

# Usage     : _hook_warning($text)
# Purpose   : Prints one line about the hooks as a warning step.
# Returns   : 1
sub _hook_warning { my ($text) = @_; AAPP::Logger::print_msg( RETURN_WARN, $text, 1 ); return 1; }

# Usage     : my $ok = pull_worktree($s, $wt, $strategy)
# Purpose   : Pulls a worktree's branch from the remote with the pull strategy (--ff-only by default).
# Returns   : 1, or 0 after the error lines.
sub pull_worktree
{
    my ( $s, $wt, $strategy ) = @_;
    my $dir    = "$s->{root}/$wt";
    my $branch = _branch( $s, $wt ) // return 1;
    my $before = _head($dir);
    # Quiet: git's own error lines reach stderr as they are.
    if ( ( AAPP::Git::Remote::pull( $s->{remote}, $branch, { mode => $strategy, dir => $dir, show => 1, quiet => 1 } ) )[0] != RETURN_OK ) {
        AAPP::Logger::print_msg( RETURN_FAIL, "$wt/ --> pull failed", 1 );
        $s->{outcomes}{$wt} = 'failed';
        return 0;
    }
    $s->{outcomes}{$wt} = _head($dir) eq $before ? 'up to date' : 'updated';
    AAPP::Logger::print_msg( RETURN_OK, $s->{outcomes}{$wt} eq 'up to date' ? "$wt/ --> up to date" : "$wt/ --> updated from $s->{remote}/$branch", 1 );
    return 1;
}

# Usage     : my $ok = push_worktree($s, $wt)
# Purpose   : Pushes a worktree's branch to the remote, setting its upstream on the first push.
# Returns   : 1, or 0 after the error lines.
sub push_worktree
{
    my ( $s, $wt ) = @_;
    my $dir    = "$s->{root}/$wt";
    my $branch = _branch( $s, $wt ) // return 1;
    my ( undef, $tracked ) = AAPP::Git::Refs::upstream( { dir => $dir } );
    if ( ( AAPP::Git::Remote::push_refs( $s->{remote}, [$branch], { upstream => $tracked eq '' ? 1 : 0, dir => $dir, show => 1, quiet => 1 } ) )[0] != RETURN_OK ) {
        AAPP::Logger::print_msg( RETURN_FAIL, "$wt/ --> push failed", 1 );
        $s->{outcomes}{$wt} = 'failed';
        return 0;
    }
    $s->{outcomes}{$wt} = $s->{action} eq 'sync' ? 'synced' : 'pushed';
    AAPP::Logger::print_msg( RETURN_OK, "$wt/ --> $s->{remote}/$branch (synced)", 1 );
    return 1;
}

# Usage     : my $sha = _head($dir)
# Purpose   : A worktree's HEAD commit.
# Returns   : The id, or '' when it has none.
sub _head
{
    my ($dir) = @_;
    my ( undef, $sha ) = AAPP::Git::Refs::rev( 'HEAD', { dir => $dir } );
    return $sha;
}

# Usage     : my $branch = _branch($s, $wt)
# Purpose   : A worktree's checked-out branch; says so when it has none.
# Returns   : The branch, or undef.
sub _branch
{
    my ( $s, $wt ) = @_;
    my $branch = AAPP::Paths::branch_of("$s->{root}/$wt") // '';
    return $branch if $branch ne '';
    $s->{outcomes}{$wt} = 'skipped: no active branch';
    AAPP::Logger::print_msg( RETURN_WARN, "$wt/ --> (skip: no active branch)", 1 );
    return;
}

# Usage     : _notes($verb, $code)
# Purpose   : Pushes or pulls the notes refs with aapp.notesRemote when it is set; its message is a
#             step, a failure a warning step.
# Returns   : 1
sub _notes
{
    my ( $verb, $code ) = @_;
    my $remote = AAPP::Config::get('aapp.notesRemote') // '';
    return 1 if $remote eq '';
    my ( $rc, $msg ) = $code->($remote);
    if ( $rc == RETURN_OK || $rc == RETURN_WARN ) {
        AAPP::Logger::print_msg( RETURN_OK, $msg, 1 ) if $msg ne '';
        return 1;
    }
    AAPP::Logger::print_msg( RETURN_WARN, "Failed to $verb notes with '$remote': $msg", 1 );
    return 1;
}

# Usage     : my $json = _data($s [, %extra])
# Purpose   : The hook data of a sync step: the action, the remote and the worktrees by bare name.
# Returns   : A JSON object.
sub _data
{
    my ( $s, %extra ) = @_;
    return AAPP::JSON::encode( { %extra, action => $s->{action}, remote => $s->{remote}, worktrees => [ map { _bare($_) } @{ $s->{worktrees} } ] } );
}

# Usage     : my $name = _bare($wt)
# Purpose   : A worktree's name without its folder and leading dot.
# Returns   : The name.
sub _bare { return File::Basename::basename( $_[0] ) =~ s/^\.//r; }

1;
