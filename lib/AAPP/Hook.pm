package AAPP::Hook;

use strict;
use warnings;
use utf8;
use 5.026;

use File::Basename ();
use AAPP::Config ();
use AAPP::Constants qw(RETURN_OK RETURN_FAIL DEFAULT_HOOK_TIMEOUT DEFAULT_UPSTREAM_URL);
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

# The hooks registry, relative to the repository root.
our $REGISTRY = '.agents/skills/aapp-hooks/registry.tsv';

# The modes a registered hook runs in: a gate refuses the step on failure, notify only warns.
our @MODES = qw(gate notify);

# The catalog's three groups: their key, title, and events.
our @CATALOG = (
    [ 'gates',     '1. Pre-Mutation Gates (Gating, exit != 0 aborts before state change):', \@GATES ],
    [ 'delegates', '2. Action Delegates (In-transaction execution, may abort or execute):',  \@DELEGATES ],
    [ 'observers', '3. Post-Mutation Observers (Non-blocking background or reporting):',     \@OBSERVERS ],
);

# The event 'hooks hash' registers when none is given.
our $DEFAULT_HASH_EVENT = 'pre-freeze';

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
#             local idea is never blocked), else gate. The one rule 'hooks hash', 'hooks list' and the
#             dispatcher apply.
# Returns   : 'notify' or 'gate'.
sub default_mode
{
    my ($event) = @_;
    return ( $event // '' ) =~ /^(?:post-|on-pickup\z)/ ? 'notify' : 'gate';
}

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

# Usage     : my $data = hook_list()
# Purpose   : Each registered hook (registry and git config overrides) with its mode, timeout and state
#             (valid, inert_sample, missing, not_executable, sha_mismatch), and the hook samples the kit
#             ships.
# Returns   : Hash ref: registry, hooks [{ event, path, mode, timeout, state }], local [{ event, path,
#             state }], local_disabled (boolean), samples (see samples()).
sub hook_list
{
    my $root = _root();
    my @hooks;
    if ( open( my $fh, '<:encoding(UTF-8)', "$root/$REGISTRY" ) ) {
        while ( my $line = <$fh> ) {
            $line =~ s/\r?\n\z//;
            my ( $event, $path, $hash, $timeout, $mode ) = split( /\t/, $line );
            next if ( $event // '' ) eq '' || $event =~ /^#/;
            my $state = _state( $root, $path // '' );
            if ( $state eq 'valid' && ( $hash // '' ) =~ s/^sha256://r ne '' ) {
                my $actual = AAPP::HookDispatcher::compute_file_sha256( _full( $root, $path ) ) // '';
                $state = 'sha_mismatch' if $hash =~ s/^sha256://r ne $actual;
            }
            my %hook;
            AAPP::JSON::set_key( \%hook, 'event',   $event );
            AAPP::JSON::set_key( \%hook, 'path',    $path // '' );
            AAPP::JSON::set_key( \%hook, 'mode',    ( $mode // '' ) eq '' ? default_mode($event) : $mode );
            AAPP::JSON::set_key( \%hook, 'timeout', ( ( $timeout // '' ) eq '' ? DEFAULT_HOOK_TIMEOUT : $timeout ) + 0 );
            AAPP::JSON::set_key( \%hook, 'state',   $state );
            push @hooks, \%hook;
        }
        close($fh);
    }
    my @local;
    foreach my $key ( AAPP::Config::keys_with_prefix('aapp.hook.') ) {
        foreach my $value ( AAPP::Config::git_get_all($key) ) {
            my %hook;
            AAPP::JSON::set_key( \%hook, 'event', $key =~ s/^aapp\.hook\.//r );
            AAPP::JSON::set_key( \%hook, 'path',  $value // '' );
            AAPP::JSON::set_key( \%hook, 'state', _state( $root, $value // '' ) );
            push @local, \%hook;
        }
    }
    my %data;
    AAPP::JSON::set_key( \%data, 'registry',       $REGISTRY );
    AAPP::JSON::set_key( \%data, 'hooks',          \@hooks );
    AAPP::JSON::set_key( \%data, 'local',          \@local );
    AAPP::JSON::set_key( \%data, 'local_disabled', ( AAPP::Config::get('aapp.allowLocalHooks') // 'true' ) eq 'false' ? $AAPP::JSON::true : $AAPP::JSON::false );
    AAPP::JSON::set_key( \%data, 'samples',        samples('hooks') );
    return \%data;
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

# Usage     : my ($rc, $data_or_message) = hash_line($path [, $event, $timeout, $mode])
# Purpose   : 'aapp hooks hash': the five-column registry line of a handler: event (default
#             $DEFAULT_HASH_EVENT), path, its SHA-256, timeout (default DEFAULT_HOOK_TIMEOUT) and mode
#             (default default_mode of the event).
# Returns   : (RETURN_OK, hash ref: event, path, sha256, timeout, mode, executable, line), or
#             (RETURN_FAIL, $message) for a missing file or one that cannot be hashed.
sub hash_line
{
    my ( $path, $event, $timeout, $mode ) = @_;
    my $root = _root();
    my $full = _full( $root, $path );
    if ( !-f $full ) {
        return ( RETURN_FAIL, "File '$path' does not exist." );
    }
    my $hash = AAPP::HookDispatcher::compute_file_sha256($full);
    if ( !defined $hash ) {
        return ( RETURN_FAIL, "Could not compute SHA256 for '$path'." );
    }
    $event   //= $DEFAULT_HASH_EVENT;
    $timeout //= DEFAULT_HOOK_TIMEOUT;
    $mode    //= default_mode($event);
    my $shown = $path =~ m{^/} ? $path =~ s{^\Q$root\E/}{}r : $path;
    my %data;
    AAPP::JSON::set_key( \%data, 'event',      $event );
    AAPP::JSON::set_key( \%data, 'path',       $shown );
    AAPP::JSON::set_key( \%data, 'sha256',     $hash );
    AAPP::JSON::set_key( \%data, 'timeout',    $timeout );
    AAPP::JSON::set_key( \%data, 'mode',       $mode );
    AAPP::JSON::set_key( \%data, 'executable', -x $full ? $AAPP::JSON::true : $AAPP::JSON::false );
    AAPP::JSON::set_key( \%data, 'line',       join( "\t", $event, $shown, "sha256:$hash", $timeout, $mode ) );
    return ( RETURN_OK, \%data );
}

# Usage     : my $state = _state($root, $path)
# Purpose   : A handler's state: inert sample, missing, not executable, or valid.
# Returns   : 'inert_sample', 'missing', 'not_executable' or 'valid'.
sub _state
{
    my ( $root, $path ) = @_;
    return 'inert_sample' if $path =~ /\.sample$/;
    my $full = _full( $root, $path );
    return 'missing'        if !-f $full;
    return 'not_executable' if !-x $full;
    return 'valid';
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

# Usage     : my $full = _full($root, $path)
# Purpose   : A path made absolute against the repository root.
# Returns   : The path.
sub _full { my ( $root, $path ) = @_; return $path =~ m{^/} ? $path : "$root/$path"; }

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
