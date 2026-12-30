package AAPP::Hook;

use strict;
use warnings;
use utf8;
use 5.026;

use Fcntl          ();
use File::Basename ();
use File::Path     ();
use AAPP::Config ();
use AAPP::Constants qw(RETURN_OK RETURN_FAIL DEFAULT_HOOK_TIMEOUT DEFAULT_ALLOW_LOCAL_HOOKS DEFAULT_UPSTREAM_URL);
use AAPP::Git            ();
use AAPP::Git::History   ();
use AAPP::Git::Index     ();
use AAPP::Git::Refs      ();
use AAPP::HookDispatcher ();
use AAPP::JSON           ();
use AAPP::Paths          ();

# The lifecycle events, in the catalog's three groups: [event, what it does].
our @GATES = (
    [ 'pre-freeze', 'Runs before locking plan into frozen backlog spec' ],
    [ 'pre-start',  'Runs before activating plan into ⚡ In Development' ],
    [ 'pre-done',   'Runs before archiving plan to .plans/done/' ],
    [ 'pre-refine', 'Runs before any refine commits (every kind)' ],
    [ 'pre-sync',   'Runs before synchronizing remote worktrees' ],
    [ 'pre-group',  'Runs before a group word without events of its own (info, next, check, spec, list, add, order, remove)' ],
    [ 'pre-pickup', 'Runs before a pickup command changes the queue' ],
    [ 'pre-release', 'Runs in the release pre-flight, before anything changes' ],
);
our @DELEGATES = (
    [ 'on-freeze',    'Action delegate for plan freeze, before its commit (rolls back on failure)' ],
    [ 'on-start',     'Action delegate for plan start (rolls back on failure)' ],
    [ 'on-done',      'Action delegate for plan done, after the landing and before the archive (rolls back on failure)' ],
    [ 'on-refine',    'In-transaction action of a refine (a failure commits nothing)' ],
    [ 'on-pickup',    'Brings ideas into pickup.md before a pickup command commits and before pickup list (notify: a failure puts the file back)' ],
    [ 'on-sync',      'Custom transport delegate when aapp.syncStrategy = hook' ],
    [ 'on-integrate', 'Custom integration of a plan on done, in place of squash or fast-forward' ],
    [ 'on-release',   'Changes the project version files during a release (rolls back on failure)' ],
);
our @OBSERVERS = (
    [ 'post-freeze', 'Runs after plan freeze commits land' ],
    [ 'post-refine', 'Runs after a refine commit lands' ],
    [ 'post-start',  'Runs after plan start commits land' ],
    [ 'post-implemented', 'Runs after a plan turns implemented (plan commit, review flag or fix, group membership, a member done)' ],
    [ 'post-reopened',    'Runs after an implemented plan goes back in development' ],
    [ 'post-done',   'Runs after plan done commits land' ],
    [ 'post-abort',  'Runs after a plan is archived to .plans/aborted/' ],
    [ 'post-active', 'Runs after the active plan buffer changes' ],
    [ 'post-tdd',    'Runs after failure tests are declared in a plan' ],
    [ 'post-amend',  'Runs after an amendment commit lands (request, archived, approve, refuse, withdraw, decision, deviation) and after an amendment lands (land)' ],
    [ 'post-group',  'Runs after a group word without events of its own succeeds (info, next, check, spec, list, add, order, remove)' ],
    [ 'post-commit', 'Runs after a plan-bound code commit lands' ],
    [ 'post-issue',  'Runs after an issue action lands (log, queue, unqueue, fix, close, hotfix, abort, commit, branch, note)' ],
    [ 'post-sync',   'Runs after worktree sync completes' ],
    [ 'post-pause',  'Runs after emergency pause stashes land' ],
    [ 'post-resume', 'Runs after emergency resume restore completes' ],
    [ 'post-restore', 'Runs after an archived plan is restored' ],
    [ 'post-pickup',  'Runs after a pickup command changes the queue' ],
    [ 'post-release', 'Runs after a release is tagged' ],
    [ 'post-ai-mode', 'Runs after the AI attribution settings change' ],
    ( map { [ "post-note-$_", "Runs after 'aapp note $_'" ] } qw(status stage push pull) ),
    ( map { [ "post-companion-$_", "Runs after 'aapp companion $_'" ] } qw(add remove status push) ),
);

# The team's registry, relative to the repository root: tracked in git, it runs nothing.
our $TEAM_REGISTRY = '.agents/hooks/registry.tsv';

# The folder of the machine's registries, below the settings folder of the system or of the user.
our $REGISTRY_FOLDER = 'hooks';

# The modes a registered hook runs in: a gate refuses the step on failure, notify only warns.
our @MODES = qw(gate notify);

# The mode of a person's own hook, in the machine's registry only: it observes, as notify does.
our $LOCAL_MODE = 'local';

# The setting that decides whether 'local' hooks run.
our $ALLOW_LOCAL_KEY = 'aapp.allowLocalHooks';

# The catalog's three groups: their key, title, and events.
our @CATALOG = (
    [ 'gates',     '1. Pre-Mutation Gates (Gating, exit != 0 aborts before state change):', \@GATES ],
    [ 'delegates', '2. Action Delegates (In-transaction execution, may abort or execute):',  \@DELEGATES ],
    [ 'observers', '3. Post-Mutation Observers (Non-blocking background or reporting):',     \@OBSERVERS ],
);

# The first lines of a team's registry the kit makes; a machine's names its project's folder.
our $TEAM_HEAD = join( "\n",
    "# The team's hooks. This file runs nothing: 'aapp hooks add' registers them on a machine.",
    "# Written by 'aapp hooks add <path> event <event>' and 'aapp hooks remove <path> event <event>'.",
    "# event<TAB>path<TAB>sha256:<hash><TAB>timeout<TAB>mode" );

# Skill folders that are never plugins of the project's own.
our @NOT_PLUGINS = qw(aapp plan node_modules vendor);

# Where the samples are documented when the kit has none on disk.
our $SAMPLES_URL = ( DEFAULT_UPSTREAM_URL() =~ s/\.git$//r ) . '/tree/main/examples';

# Usage     : my @names = events()
# Purpose   : Every lifecycle event, gates first, then delegates and observers.
# Returns   : List of event names.
sub events { return map { $_->[0] } @GATES, @DELEGATES, @OBSERVERS; }

# Usage     : my $mode = default_mode('post-done')
# Purpose   : The mode of a handler registered without one: notify for a post-* event and on-pickup (a
#             local idea is never blocked), else gate. The one rule 'hooks add' and the reader apply.
# Returns   : 'notify' or 'gate'.
sub default_mode
{
    my ($event) = @_;
    return ( $event // '' ) =~ /^(?:post-|on-pickup\z)/ ? 'notify' : 'gate';
}

# Usage     : my $file = registry_file()
# Purpose   : The machine's registry of this project, the only one that runs hooks: below the system's
#             settings folder on a system install, else below the user's. Linked worktrees share it.
# Returns   : The path, whether or not the file is there; undef outside a repository or without a
#             settings folder.
sub registry_file
{
    my $name = AAPP::Paths::repository_name();
    my $dir  = AAPP::Paths::system_installed() ? AAPP::Paths::sys_conf_dir() : AAPP::Paths::user_conf_dir();
    return if $name eq '-' || ( $dir // '' ) eq '';
    return "$dir/$REGISTRY_FOLDER/$name.tsv";
}

# Usage     : my ($rc, $rows) = registry_read($file [, { local => 1 }])
# Purpose   : The one reader of a registry, the machine's or the team's: every line of five columns, a
#             missing timeout or mode as its default. 'local' lines are read from the machine's only.
# Returns   : (RETURN_OK, [{ event, path, hash (without 'sha256:'), timeout, mode }]), empty without a
#             file; (RETURN_FAIL, $message) for a file that cannot be read or a malformed line.
sub registry_read
{
    my ( $file, $opt ) = @_;
    return ( RETURN_OK, [] ) if !defined $file || !-e $file;
    open( my $fh, '<:encoding(UTF-8)', $file ) or return ( RETURN_FAIL, "Cannot read the hook registry $file: $!" );
    my $text = do { local $/; <$fh> } // '';
    close($fh);
    return registry_rows( $text, $file, $opt );
}

# Usage     : my ($rc, $rows) = registry_rows($text, $name [, { local => 1 }])
# Purpose   : The hooks in a registry's text; 'name' is what a message calls it.
# Returns   : As registry_read.
sub registry_rows
{
    my ( $text, $name, $opt ) = @_;
    my @lines = split( /\r?\n/, $text );
    my @modes = ( @MODES, $opt->{local} ? $LOCAL_MODE : () );
    my @rows;
    foreach my $i ( 0 .. $#lines ) {
        my $line = $lines[$i];
        next if $line =~ /^\s*(?:#|\z)/;
        my ( $event, $path, $hash, $timeout, $mode, @more ) = split( /\t/, $line, -1 );
        $hash    = lc( ( $hash // '' ) =~ s/^sha256://r );
        $timeout = DEFAULT_HOOK_TIMEOUT   if ( $timeout // '' ) eq '';
        $mode    = default_mode($event) if ( $mode    // '' ) eq '';
        my $why
            = @more                               ? 'unexpected 6th field'
            : ( $path // '' ) eq ''               ? 'no path'
            : $hash !~ /\A[0-9a-f]{64}\z/         ? 'no SHA-256 hash'
            : $timeout !~ /\A[1-9][0-9]*\z/       ? "'$timeout' is no timeout"
            : !( grep { $_ eq $mode } @modes )    ? "'$mode' is no mode"
            :                                       undef;
        return ( RETURN_FAIL, "Malformed registry line in $name, line " . ( $i + 1 ) . ": $why" ) if defined $why;
        push @rows, { event => $event, path => $path, hash => $hash, timeout => $timeout + 0, mode => $mode };
    }
    return ( RETURN_OK, \@rows );
}

# Usage     : my ($rc, $rows) = registered_hooks([$event])
# Purpose   : The hooks this machine runs for the project, all or those of one event.
# Returns   : As registry_read.
sub registered_hooks
{
    my ($event) = @_;
    my ( $rc, $rows ) = registry_read( registry_file(), { local => 1 } );
    return ( $rc, $rows ) if $rc != RETURN_OK || !defined $event;
    return ( RETURN_OK, [ grep { $_->{event} eq $event } @{$rows} ] );
}

# Usage     : my $file = team_registry_file()
# Purpose   : The team's registry in the .agents worktree.
# Returns   : The path, whether or not the file is there; undef where .agents is not mounted.
sub team_registry_file
{
    my $agents = AAPP::Paths::resolve()->{agents_dir} // return;
    return $agents . '/' . $TEAM_REGISTRY =~ s{^\.agents/}{}r;
}

# Usage     : my ($rc, $found) = registry_differences()
# Purpose   : What differs between the team's registry and this machine's: a hook only the team has
#             ('new'), one with another hash, timeout or mode ('changed'), one only this machine has
#             ('gone'). 'local' lines do not count.
# Returns   : (RETURN_OK, [{ kind, hook, command }]), 'hook' the team's row (this machine's for 'gone') and
#             'command' what settles it; empty where .agents is not mounted; (RETURN_FAIL, $message).
sub registry_differences
{
    my $file = team_registry_file() // return ( RETURN_OK, [] );
    my ( $rc, $team ) = registry_read($file);
    return ( $rc, $team ) if $rc != RETURN_OK;
    ( $rc, my $here ) = registered_hooks();
    return ( $rc, $here ) if $rc != RETURN_OK;
    my $found = _rows_compared( [ grep { $_->{mode} ne $LOCAL_MODE } @{$here} ], $team );
    foreach my $one ( @{$found} ) {
        my $hook = $one->{hook};
        $one->{command} = $one->{kind} eq 'gone' ? command_text( 'remove', $hook->{path}, 'event', $hook->{event} ) : command_text('add');
    }
    return ( RETURN_OK, $found );
}

# Usage     : my $found = _rows_compared(\@old, \@new)
# Purpose   : The hooks, by event and path, that differ between two registries.
# Returns   : Array ref of { kind => 'new' | 'changed' | 'gone', hook => the new row, the old for 'gone' }.
sub _rows_compared
{
    my ( $old, $new ) = @_;
    my $key  = sub { return "$_[0]{event}\t$_[0]{path}"; };
    my $rest = sub { return join( "\t", @{ $_[0] }{qw(hash timeout mode)} ); };
    my %had  = map { $key->($_) => $_ } @{$old};
    my @found;
    foreach my $hook ( @{$new} ) {
        my $before = delete $had{ $key->($hook) };
        next if $before && $rest->($before) eq $rest->($hook);
        push @found, { kind => $before ? 'changed' : 'new', hook => $hook };
    }
    push @found, map { { kind => 'gone', hook => $_ } } grep { $had{ $key->($_) } } @{$old};
    return \@found;
}

# Usage     : my ($rc, $found) = registry_outgoing($remote)
# Purpose   : What the commits of .agents that the remote does not have, as git last saw it, do to the
#             team's registry. For a remote without the branch every hook is new.
# Returns   : (RETURN_OK, [{ kind, hook }]) as _rows_compared, empty where .agents is not mounted or on no
#             branch; (RETURN_FAIL, $message).
sub registry_outgoing
{
    my ($remote) = @_;
    my $dir    = AAPP::Paths::resolve()->{agents_dir} // return ( RETURN_OK, [] );
    my $branch = AAPP::Paths::branch_of($dir) // '';
    return ( RETURN_OK, [] ) if $branch eq '';
    my $theirs = "refs/remotes/$remote/$branch";
    my ( undef, $known ) = AAPP::Git::Refs::ref_exists( $theirs, { dir => $dir } );
    my $base = $known ? ( AAPP::Git::History::merge_base( $theirs, 'HEAD', { dir => $dir } ) )[1] : '';
    my $rel  = $TEAM_REGISTRY =~ s{^\.agents/}{}r;
    my @from = $base eq '' ? () : ("$base:$rel");
    my ( $rc, $texts ) = AAPP::Git::History::show_many( [ @from, "HEAD:$rel" ], { dir => $dir } );
    return ( RETURN_FAIL, "Cannot read $TEAM_REGISTRY as committed: " . AAPP::Git::last_error() ) if $rc != RETURN_OK;
    my @sides;
    foreach my $name ( $from[0] // '', "HEAD:$rel" ) {
        ( $rc, my $rows ) = registry_rows( $texts->{$name} // '', $TEAM_REGISTRY );
        return ( $rc, $rows ) if $rc != RETURN_OK;
        push @sides, $rows;
    }
    return ( RETURN_OK, _rows_compared(@sides) );
}

# Usage     : my ($rc, $rows) = team_stale()
# Purpose   : The hooks of the team's registry whose script here has another hash. A script that is not
#             here does not count.
# Returns   : As registry_read.
sub team_stale
{
    my ( $rc, $team ) = registry_read( team_registry_file() );
    return ( $rc, $team ) if $rc != RETURN_OK;
    my @stale;
    foreach my $hook ( @{$team} ) {
        my $script = script_file( $hook->{path} );
        next if !-f $script || ( AAPP::HookDispatcher::compute_file_sha256($script) // '' ) eq $hook->{hash};
        push @stale, $hook;
    }
    return ( RETURN_OK, \@stale );
}

# Usage     : my ($rc, $rows) = team_unregistered($event)
# Purpose   : The hooks of an event that the team's registry has and this machine has not registered, by
#             event and path. A 'local' line does not stand for the team's hook.
# Returns   : As registry_read.
sub team_unregistered
{
    my ($event) = @_;
    my ( $rc, $team ) = registry_read( team_registry_file() );
    return ( $rc, $team ) if $rc != RETURN_OK;
    my @wanted = grep { $_->{event} eq $event } @{$team};
    return ( RETURN_OK, [] ) if !@wanted;
    ( $rc, my $here ) = registered_hooks($event);
    return ( $rc, $here ) if $rc != RETURN_OK;
    my %known = map { $_->{path} => 1 } grep { $_->{mode} ne $LOCAL_MODE } @{$here};
    return ( RETURN_OK, [ grep { !$known{ $_->{path} } } @wanted ] );
}

# Usage     : if ( local_allowed() ) { ... }
# Purpose   : Whether 'local' hooks run (aapp.allowLocalHooks). On a system install only the system
#             main.conf decides it.
# Returns   : 1 or 0.
sub local_allowed
{
    my $value = AAPP::Config::get($ALLOW_LOCAL_KEY) // '';
    my $level = AAPP::Config::source($ALLOW_LOCAL_KEY) // '';
    $value = '' if AAPP::Paths::system_installed() && $level !~ /^system:/;
    return ( $value eq '' ? DEFAULT_ALLOW_LOCAL_HOOKS : $value ) eq 'false' ? 0 : 1;
}

# Usage     : my $line = command_text('add', $path, 'event', $event)
# Purpose   : The 'aapp hooks' command a message names, as this user must type it: on a system install
#             with sudo and the full path of aapp. A word with a '<placeholder>' stays as it is.
# Returns   : The line.
sub command_text
{
    require AAPP::Plan;
    my $words = join( ' ', 'hooks', map { /<[a-z]+>/ ? $_ : AAPP::Plan::shell_quote($_) } @_ );
    return "aapp $words" if !AAPP::Paths::system_installed();
    require AAPP::SystemInstall;
    return AAPP::SystemInstall::command_line($words);
}

# Usage     : my $line = add_command($hook)
# Purpose   : The command that registers a hook again as its row has it, with its script's hash of now.
# Returns   : The line, the timeout and the mode named where they are not the defaults.
sub add_command
{
    my ($hook) = @_;
    my @more = $hook->{timeout} == DEFAULT_HOOK_TIMEOUT ? () : ( 'timeout', $hook->{timeout} );
    push @more, $hook->{mode} eq $LOCAL_MODE ? $LOCAL_MODE : $hook->{mode} eq default_mode( $hook->{event} ) ? () : ( 'mode', $hook->{mode} );
    return command_text( 'add', $hook->{path}, 'event', $hook->{event}, @more );
}

# Usage     : my $file = script_file('.agents/hooks/gate.sh' [, $root])
# Purpose   : Where the script of a registered hook lies: below .agents, .plans or .githooks in that
#             worktree, wherever it is mounted, else below the checkout ('root', default this one).
# Returns   : The absolute path as bytes; it may not exist.
sub script_file
{
    my ( $path, $root ) = @_;
    my $dir = AAPP::Paths::kit_worktree($path);
    my $file
        = $path =~ m{^/} ? $path
        : defined $dir   ? $dir =~ s{/[^/]+\z}{}r . "/$path"
        :                  ( $root // _root() ) . "/$path";
    return AAPP::Paths::path_bytes($file);
}

# Usage     : my ($path, $file) = script_named($given)
# Purpose   : A script as the command names it (from the current folder, else as it is registered): its
#             path for the registry, relative to the project for one inside it.
# Returns   : ($path, $file); 'path' is absolute for a script outside the project, 'file' where it lies.
sub script_named
{
    my ($given) = @_;
    my $file = AAPP::Paths::path_bytes( AAPP::Paths::abs_path( AAPP::Paths::path_bytes($given) ) );
    $file = script_file($given) if $given !~ m{^/} && !-e $file;
    my $folder = File::Basename::dirname($file);
    $file = AAPP::Paths::path_bytes( AAPP::Paths::real_path($folder) // $folder ) . '/' . File::Basename::basename($file);
    my $p    = AAPP::Paths::resolve();
    my @tops = map { [ $p->{ $AAPP::Paths::KIT_WORKTREES{$_} }, "$_/" ] } sort keys %AAPP::Paths::KIT_WORKTREES;
    my $path = $file;
    foreach my $top ( @tops, [ $p->{root}, '' ], [ $p->{primary_root}, '' ] ) {
        next if !defined $top->[0];
        my $dir = AAPP::Paths::path_bytes( $top->[0] ) . '/';
        next if index( $file, $dir ) != 0;
        $path = $top->[1] . substr( $file, length($dir) );
        last;
    }
    utf8::decode($path);
    return ( $path, $file );
}

# Usage     : my $line = row_text($hook)
# Purpose   : A hook as its registry line.
# Returns   : The five columns, without a line end; undef for a row no registry may hold.
sub row_text
{
    my ($hook) = @_;
    my ( $event, $path, $hash, $timeout, $mode ) = map { $_ // '' } @{$hook}{qw(event path hash timeout mode)};
    return if !grep { $_ eq $event } events();
    return if !grep { $_ eq $mode } @MODES, $LOCAL_MODE;
    return if $path eq '' || $path =~ /[\t\r\n]/ || $hash !~ /\A[0-9a-f]{64}\z/ || $timeout !~ /\A[1-9][0-9]*\z/;
    return join( "\t", $event, $path, "sha256:$hash", $timeout, $mode );
}

# Usage     : my ($rc, $why) = registry_change($file, $head, { put => \@hooks, take => \@hooks })
# Purpose   : Changes a registry's lines: 'put' writes a hook in place of the line of the same event and
#             path, or at the end; 'take' removes that line. All other lines stay. A new file starts with
#             'head'. The file is replaced whole, with mode 0644.
# Returns   : (RETURN_OK, ''), or (RETURN_FAIL, $message), the file as it was.
sub registry_change
{
    my ( $file, $head, $change ) = @_;
    my $text = "$head\n";
    if ( -e $file ) {
        open( my $in, '<:encoding(UTF-8)', $file ) or return ( RETURN_FAIL, "Cannot read the hook registry $file: $!" );
        $text = do { local $/; <$in> } // '';
        close($in);
    }
    my ( %put, %take, @order );
    $take{"$_->{event}\t$_->{path}"} = 1 foreach @{ $change->{take} // [] };
    foreach my $hook ( @{ $change->{put} // [] } ) {
        my $line = row_text($hook) // return ( RETURN_FAIL, "No registry line can be made of the hook '" . ( $hook->{path} // '' ) . "'." );
        push @order, "$hook->{event}\t$hook->{path}";
        $put{ $order[-1] } = $line;
    }
    my ( @lines, %seen );
    foreach my $line ( split( /\r?\n/, $text ) ) {
        my $key = $line =~ /^\s*(?:#|\z)/ ? '' : join( "\t", map { $_ // '' } ( split( /\t/, $line, -1 ) )[ 0, 1 ] );
        next if $key ne '' && ( $take{$key} || $seen{$key}++ );
        push @lines, delete $put{$key} // $line;
    }
    push @lines, grep { defined $_ } map { delete $put{$_} } @order;
    my $new = "$file.new.$$";
    unlink($new);
    sysopen( my $out, $new, Fcntl::O_CREAT() | Fcntl::O_EXCL() | Fcntl::O_WRONLY(), 0644 ) or return ( RETURN_FAIL, "Cannot write the hook registry $file: $!" );
    binmode( $out, ':encoding(UTF-8)' );
    my $ok = print {$out} map {"$_\n"} @lines;
    $ok = close($out) && $ok && chmod( 0644, $new ) && rename( $new, $file );
    return ( RETURN_OK, '' ) if $ok;
    my $why = "Cannot write the hook registry $file: $!";
    unlink($new);
    return ( RETURN_FAIL, $why );
}

# Usage     : my ($rc, $why) = team_change(\%change, $subject [, $script])
# Purpose   : Changes the team's registry (registry_change) and commits it, with the script when it lies
#             in .agents, and nothing else. It is the kit's own commit: no hook of git judges it. A
#             registry with uncommitted edits refuses; after a failure the file is as it was.
# Returns   : (RETURN_OK, ''), or (RETURN_FAIL, $message).
sub team_change
{
    my ( $change, $subject, $script ) = @_;
    my $agents = AAPP::Paths::resolve()->{agents_dir};
    return ( RETURN_FAIL, "The .agents worktree is not mounted, so the team's registry cannot be written. Run 'aapp init', or register the hook for yourself with 'local'." ) if !defined $agents;
    my $file = team_registry_file();
    my $rel  = $TEAM_REGISTRY =~ s{^\.agents/}{}r;
    my @paths = ( $rel, ( $script // '' ) =~ m{^\.agents/(.+)}s ? $1 : () );
    my ( $s_rc, $edited ) = AAPP::Git::Index::has_changes( { dir => $agents, paths => [$rel] } );
    if ( $s_rc != RETURN_OK || $edited ) {
        return ( RETURN_FAIL, "$TEAM_REGISTRY has uncommitted edits; commit or undo them first." );
    }
    my $had = -e $file;
    File::Path::make_path( File::Basename::dirname($file), { error => \my $ignored } );
    my ( $rc, $why ) = registry_change( $file, $TEAM_HEAD, $change );
    return ( $rc, $why ) if $rc != RETURN_OK;
    ($rc) = AAPP::Git::Index::stage( \@paths, { dir => $agents } );
    ($rc) = AAPP::Git::Index::commit( $subject, { dir => $agents, paths => \@paths, hooks => 0, nothing_ok => 1, id => 0 } ) if $rc == RETURN_OK;
    return ( RETURN_OK, '' ) if $rc == RETURN_OK;
    $why = "Cannot commit $TEAM_REGISTRY: " . AAPP::Git::last_error();
    AAPP::Git::Index::unstage( \@paths, { dir => $agents } );
    if ($had) {
        AAPP::Git::Index::restore_head( [$rel], { dir => $agents } );
    } else {
        unlink($file);
    }
    return ( RETURN_FAIL, $why );
}

# Usage     : my ($rc, $done) = register($code)
# Purpose   : The two parts of 'hooks add' and 'hooks remove': 'code' (add_hook, add_team_hooks,
#             remove_hook) does the project's; then the machine's registry is changed as it answers. On a
#             system install each part runs as its own user (AAPP::SystemInstall::register_hooks).
# Returns   : (RETURN_OK, what 'code' answered), or (RETURN_FAIL, $message).
sub register
{
    my ($code) = @_;
    if ( AAPP::Paths::system_installed() ) {
        require AAPP::SystemInstall;
        return AAPP::SystemInstall::register_hooks($code);
    }
    my $file = registry_file() // return ( RETURN_FAIL, 'There is no settings folder to write the hook registry to: HOME is not set.' );
    File::Path::make_path( File::Basename::dirname($file), { error => \my $errors } );
    return ( RETURN_FAIL, 'Cannot create ' . File::Basename::dirname($file) . '.' ) if @{$errors};
    my ( $rc, $done ) = $code->();
    return ( $rc, $done ) if $rc != RETURN_OK;
    ( $rc, my $why ) = registry_change( $file, machine_head(), $done );
    return $rc == RETURN_OK ? ( RETURN_OK, $done ) : ( RETURN_FAIL, unfinished( $why, $done ) );
}

# Usage     : my $text = unfinished($why, $done)
# Purpose   : The message of a machine's registry that could not be written: what is done already, and the
#             command that does the rest.
# Returns   : The text.
sub unfinished
{
    my ( $why, $done ) = @_;
    return $done->{committed} ? "$why\n   The team's registry is written. The rest is done by: $done->{again}" : $why;
}

# Usage     : my $head = machine_head()
# Purpose   : The first line of this project's registry on the machine: which project it is of.
# Returns   : The line, without its end.
sub machine_head { return '# ' . ( AAPP::Paths::resolve()->{primary_root} // '' ); }

# Usage     : my @groups = catalog()
# Purpose   : The lifecycle events catalog: gates, action delegates, observers.
# Returns   : List of hash refs: key, title, events (list of { event, description }).
sub catalog
{
    my @groups;
    foreach my $group (@CATALOG) {
        my ( $key, $title, $events ) = @{$group};
        my @items;
        foreach my $pair ( @{$events} ) {
            my %item;
            AAPP::JSON::set_key( \%item, 'event',       $pair->[0] );
            AAPP::JSON::set_key( \%item, 'description', $pair->[1] );
            push @items, \%item;
        }
        my %one;
        AAPP::JSON::set_key( \%one, 'key',    $key );
        AAPP::JSON::set_key( \%one, 'title',  $title );
        AAPP::JSON::set_key( \%one, 'events', \@items );
        push @groups, \%one;
    }
    return @groups;
}

# Usage     : my ($rc, $data_or_message) = hook_list()
# Purpose   : Each hook this machine has registered, with its mode, timeout and state (valid,
#             inert_sample, missing, not_executable, sha_mismatch), and the hook samples the kit ships.
# Returns   : (RETURN_OK, hash ref: registry, hooks [{ event, path, mode, timeout, state }],
#             local_disabled (boolean), samples (see samples())), or (RETURN_FAIL, $message) for a
#             registry that cannot be read.
sub hook_list
{
    my ( $rc, $rows ) = registered_hooks();
    return ( $rc, $rows ) if $rc != RETURN_OK;
    my @hooks;
    foreach my $row ( @{$rows} ) {
        my %hook;
        AAPP::JSON::set_key( \%hook, $_, $row->{$_} ) foreach qw(event path mode timeout);
        AAPP::JSON::set_key( \%hook, 'state', _state($row) );
        push @hooks, \%hook;
    }
    my %data;
    AAPP::JSON::set_key( \%data, 'registry',       registry_file() // '' );
    AAPP::JSON::set_key( \%data, 'hooks',          \@hooks );
    AAPP::JSON::set_key( \%data, 'local_disabled', local_allowed() ? $AAPP::JSON::false : $AAPP::JSON::true );
    AAPP::JSON::set_key( \%data, 'samples',        samples('hooks') );
    return ( RETURN_OK, \%data );
}

# Usage     : my ($rc, $data_or_message) = plugin_list()
# Purpose   : The kit's reserved plugins (active, configured, reserved, sample_available or
#             not_installed, with a counter's fallback setting), the project's own plugins (a reserved
#             aapp- prefix marked), and the plugin samples the kit ships.
# Returns   : (RETURN_OK, hash ref: skills, kit [{ name, role, state, path, planned, sample_location,
#             counter, counter_value }], own [{ name, path, reserved_prefix }], samples), or
#             (RETURN_FAIL, $message) when the kit's plugin registry is missing.
sub plugin_list
{
    my $root     = _root();
    my $base     = _base();
    my $skills   = "$root/.agents/skills";
    my $registry = "$base/lib/plugins.tsv";
    my $fh;
    if ( !open( $fh, '<:encoding(UTF-8)', $registry ) ) {
        return ( RETURN_FAIL, "Kit plugin registry missing: $registry. Reinstall the kit: 'aapp install' (or 'aapp upgrade')." );
    }
    my ( %reserved, @kit );
    while ( my $line = <$fh> ) {
        $line =~ s/\r?\n\z//;
        my ( $name, $role, $state, undef, $counter, $sample ) = split( /\t/, $line );
        next if ( $name // '' ) eq '' || $name =~ /^#/;
        $reserved{$name} = 1;
        ( $role, $state, $counter, $sample ) = map { $_ // '' } ( $role, $state, $counter, $sample );
        my $dir     = "$skills/$name";
        my $planned = $state =~ /^planned:(.*)$/ ? $1 : '';
        my $entry   = -d $dir ? AAPP::HookDispatcher::resolve_plugin_entrypoint( $dir, $name ) : undef;
        my $has_sample = $sample ne '-' && $sample ne '' && -e "$base/$sample";
        my ( $kind, $path )
            = defined $entry     ? ( 'active',           _rel( $root, $entry ) )
            : -d $dir            ? ( 'configured',       ".agents/skills/$name/" )
            : $planned ne ''     ? ( 'reserved',         '' )
            : $has_sample        ? ( 'sample_available', '' )
            :                      ( 'not_installed',    '' );
        my %plugin;
        AAPP::JSON::set_key( \%plugin, 'name',            $name );
        AAPP::JSON::set_key( \%plugin, 'role',            $role );
        AAPP::JSON::set_key( \%plugin, 'state',           $kind );
        AAPP::JSON::set_key( \%plugin, 'path',            $path );
        AAPP::JSON::set_key( \%plugin, 'planned',         $planned );
        AAPP::JSON::set_key( \%plugin, 'installed',       -d $dir ? $AAPP::JSON::true : $AAPP::JSON::false );
        AAPP::JSON::set_key( \%plugin, 'sample_location', $has_sample ? _tilde($base) . '/' . File::Basename::dirname($sample) . '/' : '' );
        AAPP::JSON::set_key( \%plugin, 'counter',         ( $counter eq '-' ) ? '' : $counter );
        my $value = ( $counter eq '-' || $counter eq '' ) ? '' : AAPP::Config::git_get($counter) // 'unset';
        AAPP::JSON::set_key( \%plugin, 'counter_value', $value =~ /^[0-9]+\z/ ? $value + 0 : $value );
        push @kit, \%plugin;
    }
    close($fh);
    my @own;
    foreach my $dir ( sort glob("$skills/*") ) {
        next if !-d $dir;
        my $name = File::Basename::basename($dir);
        next if $reserved{$name} || ( grep { $_ eq $name } @NOT_PLUGINS ) || $name =~ /\.sample$/;
        my $entry = AAPP::HookDispatcher::resolve_plugin_entrypoint( $dir, $name ) // next;
        my %plugin;
        AAPP::JSON::set_key( \%plugin, 'name',            $name );
        AAPP::JSON::set_key( \%plugin, 'path',            _rel( $root, $entry ) );
        AAPP::JSON::set_key( \%plugin, 'reserved_prefix', $name =~ /^aapp-/ ? $AAPP::JSON::true : $AAPP::JSON::false );
        push @own, \%plugin;
    }
    my %data;
    AAPP::JSON::set_key( \%data, 'skills',  $skills );
    AAPP::JSON::set_key( \%data, 'kit',     \@kit );
    AAPP::JSON::set_key( \%data, 'own',     \@own );
    AAPP::JSON::set_key( \%data, 'samples', samples('plugins') );
    return ( RETURN_OK, \%data );
}

# Usage     : my $samples = samples('hooks')
# Purpose   : The kit's samples of a kind (examples/hooks files, examples/plugins folders); without them
#             on disk, where they are documented.
# Returns   : Hash ref: dir (the samples folder, '' without one), location (it with ~), names, url ('' when
#             the folder is there).
sub samples
{
    my ($kind) = @_;
    my $dir = _base() . "/examples/$kind";
    my %data;
    if ( !( $ENV{AAPP_IS_DROP_IN} // 0 ) && -d $dir ) {
        my $is_sample = $kind eq 'plugins' ? sub { -d $_[0] } : sub { -f $_[0] };
        AAPP::JSON::set_key( \%data, 'dir',      $dir );
        AAPP::JSON::set_key( \%data, 'location', _tilde( _base() ) . "/examples/$kind/" );
        AAPP::JSON::set_key( \%data, 'names',    [ map { File::Basename::basename($_) } grep { $is_sample->($_) } sort glob("$dir/*") ] );
        AAPP::JSON::set_key( \%data, 'url',      '' );
        return \%data;
    }
    AAPP::JSON::set_key( \%data, 'dir',      '' );
    AAPP::JSON::set_key( \%data, 'location', '' );
    AAPP::JSON::set_key( \%data, 'names',    [] );
    AAPP::JSON::set_key( \%data, 'url',      "$SAMPLES_URL/$kind" );
    return \%data;
}

# Usage     : my ($rc, $data) = test_hook($event [, $plan_id])
# Purpose   : 'aapp hooks test': dispatches an event as a dry run, "dry_run": true in its data and
#             AAPP_DRY_RUN=1 in each handler's environment (and the plan id, also in AAPP_PLAN_ID). The
#             handlers print as they run.
# Returns   : (RETURN_OK, data) when the handlers passed, (RETURN_FAIL, data) when one refused; data:
#             event, plan_id, handlers [{ handler, source, mode, status }].
sub test_hook
{
    my ( $event, $plan_id ) = @_;
    my @data = ( dry_run => AAPP::JSON::json_bool(1) );
    local $ENV{AAPP_PLAN_ID} = $ENV{AAPP_PLAN_ID};
    if ( ( $plan_id // '' ) ne '' ) {
        $ENV{AAPP_PLAN_ID} = $plan_id;
        unshift @data, plan_id => AAPP::JSON::json_str($plan_id);
    }
    my @handlers;
    my $failed = AAPP::HookDispatcher::dispatch_hook( $event, AAPP::JSON::json_obj(@data), _root(), \@handlers );
    my %result;
    AAPP::JSON::set_key( \%result, 'event',    $event );
    AAPP::JSON::set_key( \%result, 'plan_id',  $plan_id // '' );
    AAPP::JSON::set_key( \%result, 'handlers', \@handlers );
    return ( $failed == 0 ? RETURN_OK : RETURN_FAIL, \%result );
}

# Usage     : my ($rc, $done) = add_hook({ path => $given, event, timeout, mode })
# Purpose   : The project's part of 'hooks add <path>': checks the script, takes its hash, and writes and
#             commits its line in the team's registry; for the mode 'local' it writes nothing.
# Returns   : (RETURN_OK, { put => [hook], committed => 1|0, again => $command, warnings => [texts] }), or
#             (RETURN_FAIL, $message), nothing written.
sub add_hook
{
    my ($want) = @_;
    my ( $m_rc, $rows ) = registered_hooks();
    return ( $m_rc, $rows ) if $m_rc != RETURN_OK;
    my ( $path, $file ) = script_named( $want->{path} );
    my $local = $want->{mode} eq $LOCAL_MODE;
    return ( RETURN_FAIL, "$ALLOW_LOCAL_KEY is false: a hook of one's own cannot be registered here." ) if $local && !local_allowed();
    return ( RETURN_FAIL, "The script '$path' does not exist." ) if !-f $file;
    return ( RETURN_FAIL, "The script '$path' lies outside the project, where the team does not have it. Move it to .agents/hooks/, or register it for yourself with 'local'." )
        if !$local && $path =~ m{^/};
    return ( RETURN_FAIL, "The script '$path' is not executable. Make it so with 'chmod +x', then run this again." ) if !-x $file;
    my $hash = AAPP::HookDispatcher::compute_file_sha256($file) // return ( RETURN_FAIL, "The script '$path' cannot be read." );
    my %hook = ( event => $want->{event}, path => $path, hash => $hash, timeout => $want->{timeout}, mode => $want->{mode} );
    return ( RETURN_FAIL, "The path '$path' cannot be written to a registry." ) if !defined row_text( \%hook );
    return ( RETURN_OK, { put => [ \%hook ], committed => 0, warnings => [] } ) if $local;
    my ( $rc, $why ) = team_change( { put => [ \%hook ] }, 'rules(agents): register hook ' . File::Basename::basename($path) . " for $want->{event}", $path );
    return ( $rc, $why ) if $rc != RETURN_OK;
    my @warnings = $path =~ m{^\.agents/} || _is_committed($path) ? () : ("The script '$path' is not committed as it is on disk. Commit it: the others get its hash with the registry, not the script.");
    return ( RETURN_OK, { put => [ \%hook ], committed => 1, again => command_text('add'), warnings => \@warnings } );
}

# Usage     : my $yes = _is_committed($path)
# Purpose   : Whether a script of the project is in its last commit as it is on disk.
# Returns   : 1 or 0.
sub _is_committed
{
    my ($path) = @_;
    my $dir = AAPP::Paths::kit_worktree($path);
    my $rel = defined $dir ? $path =~ s{^[^/]+/}{}r : $path;
    my $opt = { dir => $dir // _root() };
    my ( undef, $tracked ) = AAPP::Git::Index::is_tracked( $rel, $opt );
    my ( $rc, $changed ) = AAPP::Git::Index::has_changes( { %{$opt}, paths => [$rel] } );
    return $tracked && $rc == RETURN_OK && !$changed ? 1 : 0;
}

# Usage     : my ($rc, $done) = add_team_hooks()
# Purpose   : The project's part of 'hooks add' alone: the hooks of the team's registry that this machine
#             lacks or has otherwise. A script that is not the team's refuses them all. Writes nothing.
# Returns   : (RETURN_OK, { put => [hooks], committed => 0, warnings => [] }), or (RETURN_FAIL, $message).
sub add_team_hooks
{
    my $file = team_registry_file();
    if ( !defined $file || !-e $file ) {
        return ( RETURN_FAIL, "The project has no $TEAM_REGISTRY. Register a hook with: " . command_text(qw(add <path> event <event>)) );
    }
    my ( $rc, $found ) = registry_differences();
    return ( $rc, $found ) if $rc != RETURN_OK;
    my @hooks = map { $_->{hook} } grep { $_->{kind} ne 'gone' } @{$found};
    my @wrong;
    foreach my $hook (@hooks) {
        my $script = script_file( $hook->{path} );
        my $why
            = !defined row_text($hook) ? 'the line is not one this kit knows'
            : !-f $script              ? 'the script is not here'
            : !-x $script              ? 'the script is not executable'
            : ( AAPP::HookDispatcher::compute_file_sha256($script) // '' ) ne $hook->{hash} ? "the script is not the team's (another hash)"
            :                            next;
        push @wrong, "   $hook->{event}  $hook->{path}: $why";
    }
    return ( RETURN_FAIL, join( "\n", 'Nothing is registered. Bring these scripts up to date first:', @wrong ) ) if @wrong;
    return ( RETURN_OK, { put => \@hooks, committed => 0, warnings => [] } );
}

# Usage     : my ($rc, $done) = remove_hook($given, $event)
# Purpose   : The project's part of 'hooks remove': takes the line out of the team's registry and commits
#             that, when it is there. For a 'local' line of this machine the team's is not touched.
# Returns   : (RETURN_OK, { take => [hook], committed => 1|0, again => $command, warnings => [] }), or
#             (RETURN_FAIL, $message) for a hook in neither registry.
sub remove_hook
{
    my ( $given, $event ) = @_;
    my ($path) = script_named($given);
    my $has = sub { my ($rows) = @_; return grep { $_->{event} eq $event && $_->{path} eq $path } @{$rows}; };
    my ( $rc, $rows ) = registered_hooks();
    return ( $rc, $rows ) if $rc != RETURN_OK;
    my ($here) = $has->($rows);
    my %done = ( take => [ $here // { event => $event, path => $path } ], committed => 0, warnings => [] );
    return ( RETURN_OK, \%done ) if $here && $here->{mode} eq $LOCAL_MODE;
    my $file = team_registry_file() // return ( RETURN_FAIL, "The .agents worktree is not mounted, so the team's registry cannot be written. Run 'aapp init'." );
    ( $rc, $rows ) = registry_read($file);
    return ( $rc, $rows ) if $rc != RETURN_OK;
    my ($team) = $has->($rows);
    return ( RETURN_FAIL, "No hook '$path' is registered for $event, on this machine or in $TEAM_REGISTRY; see 'aapp hooks list'." ) if !$here && !$team;
    return ( RETURN_OK, \%done ) if !$team;
    ( $rc, my $why ) = team_change( { take => [$team] }, 'rules(agents): remove hook ' . File::Basename::basename($path) . " for $event" );
    return ( $rc, $why ) if $rc != RETURN_OK;
    return ( RETURN_OK, { %done, committed => 1, again => command_text( 'remove', $path, 'event', $event ) } );
}

# Usage     : my $state = _state($hook)
# Purpose   : What 'hooks list' says of a registered hook's script.
# Returns   : 'inert_sample', 'missing', 'not_executable', 'sha_mismatch' or 'valid'.
sub _state
{
    my ($hook) = @_;
    return 'inert_sample' if $hook->{path} =~ /\.sample$/;
    my $file = script_file( $hook->{path} );
    return 'missing'        if !-f $file;
    return 'not_executable' if !-x $file;
    return ( AAPP::HookDispatcher::compute_file_sha256($file) // '' ) eq $hook->{hash} ? 'valid' : 'sha_mismatch';
}

# Usage     : my $root = _root()
# Purpose   : The repository root.
# Returns   : The path.
sub _root { return AAPP::Paths::resolve()->{root} // ''; }

# Usage     : my $base = _base()
# Purpose   : The kit folder this aapp runs from: AAPP_BASE, else the folder above lib/.
# Returns   : The path.
sub _base
{
    return $ENV{AAPP_BASE} if ( $ENV{AAPP_BASE} // '' ) ne '';
    return File::Basename::dirname( File::Basename::dirname( File::Basename::dirname( $INC{'AAPP/Hook.pm'} ) ) );
}

# Usage     : my $rel = _rel($root, $path)
# Purpose   : A path below the root written relative to it.
# Returns   : The path.
sub _rel { my ( $root, $path ) = @_; return $path =~ s{^\Q$root\E/}{}r; }

# Usage     : my $text = _tilde($path)
# Purpose   : A path with the home folder written as ~.
# Returns   : The path.
sub _tilde
{
    my ($path) = @_;
    my $home = AAPP::Paths::home_dir() // '';
    return $home ne '' && index( $path, $home ) == 0 ? '~' . substr( $path, length($home) ) : $path;
}

1;
