package AAPP::Sync;

use strict;
use warnings;
use utf8;
use 5.026;

use File::Basename ();
use AAPP::Config ();
use AAPP::Constants qw(RETURN_OK RETURN_FAIL DEFAULT_REMOTE DEFAULT_SYNC_WORKTREES DEFAULT_PULL_STRATEGY);
use AAPP::HookDispatcher ();
use AAPP::JSON           ();
use AAPP::Logger         ();
use AAPP::Paths          ();
use AAPP::Runner::Note   ();

# The sync strategies: core git, or a registered on-sync handler.
our @STRATEGIES = qw(builtin hook);

# Worktree names never pushed or pulled (P-75): the offline worktree holds temporary ids.
our @NEVER_SYNCED = qw(offline .offline);

# The telemetry action of each verb.
our %EVENT_ACTION = ( push => 'push', pull => 'pull', sync => 'pull_push' );

# Usage     : my $code = AAPP::Sync::run($action, @args)
# Purpose   : 'aapp push|pull|sync [remote] [strategy]': moves the kit worktrees named by
#             aapp.syncWorktrees to or from the remote, with core git or through the on-sync handler;
#             a pre-sync handler may refuse; pull and sync refuse a dirty worktree. Logs the sync
#             event with its outcome and, after success, dispatches post-sync.
# Returns   : RETURN_OK; RETURN_FAIL when refused or a transfer fails.
sub run
{
    my ( $action, @args ) = @_;
    if ( grep { $_ eq '-h' || $_ eq '--help' } @args ) {
        help($action);
        return RETURN_OK;
    }
    my $root = AAPP::Paths::resolve()->{root};
    my $s    = { action => $action, root => $root, remote => '', worktrees => [] };
    my $code = _run($s, @args);
    AAPP::Logger::log_event( 'sync', 'sync', {
        action    => $EVENT_ACTION{$action},
        remote    => $s->{remote},
        worktrees => [ map { _bare($_) } @{ $s->{worktrees} } ],
        status    => $code == RETURN_OK ? 'ok' : 'failed',
    } );
    return $code;
}

# Usage     : my $code = _run($s, @args)
# Purpose   : The steps of run: arguments, remote, worktrees, strategy, pre-flight, transfer.
# Returns   : RETURN_OK or RETURN_FAIL.
sub _run
{
    my ( $s, @args ) = @_;
    my ( $remote, $strategy ) = parse_args( $s, @args );
    return RETURN_FAIL if !defined $remote;
    $s->{remote} = $remote eq '' ? default_remote( $s->{root} ) : $remote;
    if ( !grep { $_ eq $s->{remote} } remotes( $s->{root} ) ) {
        print STDERR "❌ Error: Git remote '$s->{remote}' does not exist.\n   Configure a remote using 'git remote add $s->{remote} <url>'.\n";
        return RETURN_FAIL;
    }
    my $wanted = AAPP::Config::get('aapp.syncWorktrees') // DEFAULT_SYNC_WORKTREES;
    my @tokens = split( ' ', $wanted );
    if ( grep { my $t = $_; grep { $_ eq $t } @NEVER_SYNCED } @tokens ) {
        print STDERR "❌ Error: aapp.syncWorktrees names 'offline'. The .offline worktree is never pushed or pulled:\n",
            "   it holds what was staged while a provider was unreachable. Publish it with 'aapp offline sync',\n",
            "   and remove 'offline' from the list: git config aapp.syncWorktrees \"" . DEFAULT_SYNC_WORKTREES . "\"\n";
        return RETURN_FAIL;
    }
    $s->{worktrees} = [ grep {defined} map { -d "$s->{root}/.$_" ? ".$_" : -d "$s->{root}/$_" ? $_ : undef } @tokens ];
    if ( !@{ $s->{worktrees} } ) {
        print "⚠️  No active AAPP worktrees found on disk from '$wanted'.\n";
        return RETURN_OK;
    }
    $strategy = resolve_strategy( $s->{root}, $strategy );
    if ( !grep { $_ eq $strategy } @STRATEGIES ) {
        print STDERR "❌ Error: Invalid sync strategy '$strategy'. Supported: 'builtin', 'hook'.\n";
        return RETURN_FAIL;
    }
    my $handler = $strategy eq 'hook' ? on_sync_handler( $s->{root} ) : undef;
    if ( $strategy eq 'hook' && !defined $handler ) {
        print STDERR "❌ aapp.syncStrategy=hook but no executable handler is registered for on-sync in .agents/skills/aapp-hooks/registry.tsv or git config.\n";
        return RETURN_FAIL;
    }
    if ( $s->{action} ne 'push' ) {
        foreach my $wt ( @{ $s->{worktrees} } ) {
            my ( undef, $dirty ) = AAPP::Paths::git_capture( '-C', "$s->{root}/$wt", 'status', '--porcelain' );
            next if ( $dirty // '' ) eq '';
            print STDERR "❌ Pre-flight check failed: uncommitted changes detected in $wt ($s->{root}/$wt).\n",
                "   Aborting $s->{action} to preserve uncommitted work and prevent merge conflicts.\n";
            return RETURN_FAIL;
        }
    }
    if ( AAPP::HookDispatcher::dispatch_hook( 'pre-sync', _data($s), $s->{root} ) != 0 ) {
        print STDERR "❌ [pre-sync Refusal] Hook 'pre-sync' vetoed '$s->{action}'.\n";
        return RETURN_FAIL;
    }
    my $code = $strategy eq 'hook' ? _through_hook( $s, $handler ) : _builtin($s);
    return $code if $code != RETURN_OK;
    AAPP::HookDispatcher::dispatch_hook( 'post-sync', _data( $s, command => 'sync', event => 'sync' ), $s->{root} );
    return RETURN_OK;
}

# Usage     : my ($remote, $strategy) = parse_args($s, @args)
# Purpose   : Reads [remote] [strategy]: a strategy word is the strategy unless a remote of that name
#             exists and no remote was given yet.
# Returns   : The remote ('' when none) and the strategy ('' when none); undef after an error line.
sub parse_args
{
    my ( $s, @args ) = @_;
    my ( $remote, $strategy ) = ( '', '' );
    foreach my $arg (@args) {
        if ( grep { $_ eq $arg } @STRATEGIES ) {
            if ( $remote eq '' && grep { $_ eq $arg } remotes( $s->{root} ) ) {
                $remote = $arg;
            } else {
                $strategy = $arg;
            }
        } elsif ( $remote eq '' ) {
            $remote = $arg;
        } elsif ( $strategy eq '' ) {
            $strategy = $arg;
        } else {
            print STDERR "❌ Error: Unexpected argument '$arg'.\nUsage: aapp $s->{action} [remote] [strategy]\n";
            return;
        }
    }
    return ( $remote, $strategy );
}

# Usage     : my $remote = default_remote($root)
# Purpose   : aapp.remote, else the repository's first remote, else the default remote.
# Returns   : The remote name.
sub default_remote
{
    my ($root) = @_;
    my $remote = AAPP::Config::get('aapp.remote') // '';
    return $remote if $remote ne '';
    return ( remotes($root) )[0] // DEFAULT_REMOTE;
}

# Usage     : my @names = remotes($root)
# Purpose   : The repository's git remotes.
# Returns   : The names, in git's order.
sub remotes
{
    my ($root) = @_;
    my ( undef, $out ) = AAPP::Paths::git_capture( '-C', $root, 'remote' );
    return split( ' ', $out // '' );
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
# Purpose   : The first executable on-sync handler: in the hooks registry, then in aapp.hook.on-sync.
# Returns   : Its absolute path, or undef.
sub on_sync_handler
{
    my ($root) = @_;
    my @paths;
    my $registry = "$root/.agents/skills/aapp-hooks/registry.tsv";
    if ( open( my $fh, '<:encoding(UTF-8)', $registry ) ) {
        while ( my $line = <$fh> ) {
            $line =~ s/\r?\n\z//;
            my ( $event, $path ) = split( /\t/, $line );
            push @paths, $path if defined $event && $event eq 'on-sync' && defined $path && $path ne '';
        }
        close($fh);
    }
    push @paths, grep { $_ ne '' } map { s/^\s+|\s+$//gr } AAPP::Config::get_all('aapp.hook.on-sync');
    foreach my $path (@paths) {
        my $full = $path =~ m{^/} ? $path : "$root/$path";
        return $full if -f $full && -x $full;
    }
    return;
}

# Usage     : my $code = _through_hook($s, $handler)
# Purpose   : Hands the transfer to the on-sync handler, its action, remote and worktrees in the
#             environment and the envelope on its stdin.
# Returns   : RETURN_OK, or RETURN_FAIL when the handler fails.
sub _through_hook
{
    my ( $s, $handler ) = @_;
    print "🚀 Delegating '$s->{action}' transport to on-sync hook ($handler)...\n";
    local $ENV{AAPP_EVENT}     = 'on-sync';
    local $ENV{AAPP_ACTION}    = $s->{action};
    local $ENV{AAPP_REMOTE}    = $s->{remote};
    local $ENV{AAPP_WORKTREES} = join( ' ', @{ $s->{worktrees} } );
    local $ENV{AAPP_MODE}      = 'gate';
    if ( AAPP::HookDispatcher::dispatch_hook( 'on-sync', _data($s), $s->{root} ) != 0 ) {
        print STDERR "❌ Hook transport failed during $s->{action}.\n";
        return RETURN_FAIL;
    }
    print "✨ All AAPP worktrees synchronized successfully via hook.\n";
    return RETURN_OK;
}

# Usage     : my $code = _builtin($s)
# Purpose   : Pulls and/or pushes each worktree with core git, then the notes when aapp.notesRemote is set.
# Returns   : RETURN_OK, or RETURN_FAIL when a worktree fails.
sub _builtin
{
    my ($s)      = @_;
    my $strategy = AAPP::Config::get('aapp.pullStrategy') // DEFAULT_PULL_STRATEGY;
    my %start    = (
        pull => "🚀 Pulling AAPP worktrees from '$s->{remote}' (--$strategy)...",
        push => "🚀 Pushing AAPP worktrees to '$s->{remote}'...",
        sync => "🚀 Syncing AAPP worktrees with '$s->{remote}'...",
    );
    my %done = ( pull => 'pulled', push => 'pushed', sync => 'synchronized' );
    print "$start{$s->{action}}\n";
    if ( $s->{action} ne 'push' ) {
        print "  📥 Pulling updates (--$strategy)...\n" if $s->{action} eq 'sync';
        foreach my $wt ( @{ $s->{worktrees} } ) {
            pull_worktree( $s, $wt, $strategy ) or return RETURN_FAIL;
        }
        _notes( 'pull', \&AAPP::Runner::Note::pull_notes );
    }
    if ( $s->{action} ne 'pull' ) {
        print "  📤 Pushing worktrees...\n" if $s->{action} eq 'sync';
        foreach my $wt ( @{ $s->{worktrees} } ) {
            push_worktree( $s, $wt ) or return RETURN_FAIL;
        }
        _notes( 'push', \&AAPP::Runner::Note::push_notes );
    }
    print "✨ All AAPP worktrees $done{$s->{action}} successfully.\n";
    return RETURN_OK;
}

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
    if ( system( 'git', '-C', $dir, 'pull', '-q', $s->{remote}, $branch, "--$strategy" ) != 0 ) {
        print STDERR "    • $wt/    --> ❌ pull failed\n", "❌ Error pulling $wt from $s->{remote}/$branch. Fast-forward or network failure.\n";
        return 0;
    }
    print( _head($dir) eq $before ? "    • $wt/    --> up to date\n" : "    • $wt/    --> updated from $s->{remote}/$branch\n" );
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
    my ($tracked) = AAPP::Paths::git_capture( '-C', $dir, 'rev-parse', '--abbrev-ref', '--symbolic-full-name', '@{u}' );
    if ( system( 'git', '-C', $dir, 'push', '-q', ( $tracked ? () : '-u' ), $s->{remote}, $branch ) != 0 ) {
        print STDERR "    • $wt/    --> ❌ push failed\n", "❌ Error pushing $wt to $s->{remote}/$branch.\n";
        return 0;
    }
    print "    • $wt/    --> $s->{remote}/$branch (synced)\n";
    return 1;
}

# Usage     : my $sha = _head($dir)
# Purpose   : A worktree's HEAD commit.
# Returns   : The id, or '' when it has none.
sub _head
{
    my ($dir) = @_;
    my ( $ok, $sha ) = AAPP::Paths::git_capture( '-C', $dir, 'rev-parse', 'HEAD' );
    return $ok ? ( $sha // '' ) =~ s/\s+\z//r : '';
}

# Usage     : my $branch = _branch($s, $wt)
# Purpose   : A worktree's checked-out branch; says so when it has none.
# Returns   : The branch, or undef.
sub _branch
{
    my ( $s, $wt ) = @_;
    my ( $ok, $branch ) = AAPP::Paths::git_capture( '-C', "$s->{root}/$wt", 'rev-parse', '--abbrev-ref', 'HEAD' );
    $branch = $ok ? ( $branch // '' ) =~ s/\s+\z//r : '';
    return $branch if $branch ne '';
    print "    • $wt/    --> (skip: no active branch)\n";
    return;
}

# Usage     : _notes($verb, $code)
# Purpose   : Pushes or pulls the notes refs with aapp.notesRemote when it is set; a failure warns.
# Returns   : 1
sub _notes
{
    my ( $verb, $code ) = @_;
    my $remote = AAPP::Config::get('aapp.notesRemote') // '';
    return 1 if $remote eq '';
    print STDERR "⚠️  [Warning] Failed to $verb notes with '$remote'.\n" if $code->($remote) != RETURN_OK;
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

# Usage     : help($action)
# Purpose   : Prints the usage of push, pull or sync.
# Returns   : 1
sub help
{
    my ($action) = @_;
    print "Usage: aapp $action [remote] [strategy]\n\n",
        "Synchronize active AAPP worktrees (.plans, .agents, .githooks) with remote.\n\n",
        "Arguments:\n",
        "  [remote]    Target git remote (default: git config aapp.remote or '" . DEFAULT_REMOTE . "')\n",
        "  [strategy]  Sync transport strategy: 'builtin' (core git) or 'hook' (delegated)\n\n",
        "Examples:\n", map {"  aapp $action$_\n"} ( '', ' origin', ' origin builtin', ' hook' );
    return 1;
}

1;
