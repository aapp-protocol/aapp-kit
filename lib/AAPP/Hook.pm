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
);
our @DELEGATES = (
    [ 'on-start',  'Action delegate for plan start (rolls back on failure)' ],
    [ 'on-refine', 'In-transaction action of a refine (a failure commits nothing)' ],
    [ 'on-sync',   'Custom transport delegate when aapp.syncStrategy = hook' ],
);
our @OBSERVERS = (
    [ 'post-freeze', 'Runs after plan freeze commits land' ],
    [ 'post-refine', 'Runs after a refine commit lands' ],
    [ 'post-start',  'Runs after plan start commits land' ],
    [ 'post-done',   'Runs after plan done commits land' ],
    [ 'post-abort',  'Runs after a plan is archived to .plans/aborted/' ],
    [ 'post-active', 'Runs after the active plan buffer changes' ],
    [ 'post-tdd',    'Runs after failure tests are declared in a plan' ],
    [ 'post-amend',  'Runs after an amendment commit lands (request, approve, refuse, withdraw, decision, deviation)' ],
    [ 'post-group',  'Runs after a group word without events of its own succeeds (info, next, check, spec, list, add, order, remove)' ],
    [ 'post-commit', 'Runs after a plan-bound code commit lands' ],
    [ 'post-land',   'Runs after group member commits land on feature branch' ],
    [ 'post-issue',  'Runs after issue state transitions (log, queue, fix, close, hotfix, withdraw)' ],
    [ 'post-sync',   'Runs after worktree sync completes' ],
    [ 'post-pause',  'Runs after emergency pause stashes land' ],
    [ 'post-resume', 'Runs after emergency resume restore completes' ],
);

# The hooks registry, relative to the repository root.
our $REGISTRY = '.agents/skills/aapp-hooks/registry.tsv';

# The default mode of a registered hook.
our $DEFAULT_MODE = 'gate';

# The event hook-hash registers when none is given.
our $DEFAULT_HASH_EVENT = 'pre-freeze';

# Skill folders that are never plugins of the project's own.
our @NOT_PLUGINS = qw(aapp plan node_modules vendor);

# Where the samples are documented when the kit has none on disk.
our $SAMPLES_URL = ( DEFAULT_UPSTREAM_URL() =~ s/\.git$//r ) . '/tree/main/examples';

# Usage     : my @names = events()
# Purpose   : Every lifecycle event, gates first, then delegates and observers.
# Returns   : List of event names.
sub events { return map { $_->[0] } @GATES, @DELEGATES, @OBSERVERS; }

# Usage     : catalog()
# Purpose   : Prints the lifecycle events catalog: gates, action delegates, observers.
# Returns   : RETURN_OK
sub catalog
{
    print "📋 Supported Lifecycle Events Catalog (Pre/On/Post Timing Taxonomy):\n\n";
    my @groups = (
        [ '1. Pre-Mutation Gates (Gating, exit != 0 aborts before state change):',           \@GATES ],
        [ '2. Action Delegates (In-transaction execution, may abort or execute):',            \@DELEGATES ],
        [ '3. Post-Mutation Observers (Non-blocking background or reporting):',               \@OBSERVERS ],
    );
    foreach my $i ( 0 .. $#groups ) {
        print "\n" if $i;
        print "  $groups[$i][0]\n";
        printf( "     • %-13s %s\n", @$_ ) foreach @{ $groups[$i][1] };
    }
    return RETURN_OK;
}

# Usage     : hooks([events])
# Purpose   : 'aapp hooks': each registered hook (registry and git config overrides) with its mode,
#             timeout and state (valid, inert sample, missing, not executable, SHA mismatch); the
#             catalog when none is registered; the samples the kit ships. 'events' prints the catalog.
# Returns   : RETURN_OK
sub hooks
{
    my ($what) = @_;
    return catalog() if defined $what && $what eq 'events';
    my $root  = _root();
    my $found = 0;
    print "🪝 AAPP Lifecycle Hooks ($REGISTRY)\n";
    if ( open( my $fh, '<:encoding(UTF-8)', "$root/$REGISTRY" ) ) {
        while ( my $line = <$fh> ) {
            $line =~ s/\r?\n\z//;
            my ( $event, $path, $hash, $timeout, $mode ) = split( /\t/, $line );
            next if ( $event // '' ) eq '' || $event =~ /^#/;
            $found++;
            my $state = _state( $root, $path // '' );
            if ( $state eq '✅ VALID' && ( $hash // '' ) =~ s/^sha256://r ne '' ) {
                my $actual = AAPP::HookDispatcher::compute_file_sha256( _full( $root, $path ) ) // '';
                $state = '⚠️  SHA MISMATCH' if $hash =~ s/^sha256://r ne $actual;
            }
            printf( "  • %-12s -> %-45s [%s, %ss] (%s)\n", $event, $path // '', ( $mode // '' ) eq '' ? $DEFAULT_MODE : $mode,
                ( $timeout // '' ) eq '' ? DEFAULT_HOOK_TIMEOUT : $timeout, $state );
        }
        close($fh);
    }
    my @local = map { my $key = $_; map {"$key $_"} AAPP::Config::git_get_all($key) } AAPP::Config::keys_with_prefix('aapp.hook.');
    if (@local) {
        print "\n🔧 Local Clone Overrides (git config aapp.hook.*, mode=notify)\n";
        if ( ( AAPP::Config::get('aapp.allowLocalHooks') // 'true' ) eq 'false' ) {
            print "  ⚠️  Local hooks disabled via git config aapp.allowLocalHooks false (CI confinement)\n";
        }
        foreach my $line (@local) {
            my ( $key, $value ) = split( / /, $line, 2 );
            $found++;
            printf( "  • %-12s -> %-45s [notify, git config] (%s)\n", $key =~ s/^aapp\.hook\.//r, $value // '', _state( $root, $value // '' ) );
        }
    }
    if ( !$found ) {
        print "  ℹ️  No lifecycle hooks registered in registry.tsv or git config.\n\n";
        catalog();
    }
    print "\n";
    _samples( 'hooks', 'Hook', sub { -f $_[0] }, sub {"cp \"$_[0]/<file>\" .githooks/ && aapp hook-hash ..."} );
    return RETURN_OK;
}

# Usage     : plugins()
# Purpose   : 'aapp plugins': the kit's reserved plugins (installed, configured, reserved or not
#             installed, with a counter's fallback value), the project's own plugins (a reserved
#             aapp- prefix warned), and the samples the kit ships.
# Returns   : RETURN_OK; RETURN_FAIL when the kit's plugin registry is missing.
sub plugins
{
    my $root     = _root();
    my $base     = _base();
    my $skills   = "$root/.agents/skills";
    my $registry = "$base/lib/plugins.tsv";
    my $fh;
    if ( !open( $fh, '<:encoding(UTF-8)', $registry ) ) {
        print STDERR "❌ [Plugins] Kit plugin registry missing: $registry\n   Reinstall the kit: 'aapp install' (or 'aapp upgrade').\n";
        return RETURN_FAIL;
    }
    print "🔌 AAPP Action Plugins & Extension Points (.agents/skills/)\n\n  Kit Plugins (reserved names, from the kit registry):\n";
    my %reserved;
    while ( my $line = <$fh> ) {
        $line =~ s/\r?\n\z//;
        my ( $name, $role, $state, undef, $counter, $sample ) = split( /\t/, $line );
        next if ( $name // '' ) eq '' || $name =~ /^#/;
        $reserved{$name} = 1;
        ( $role, $state, $counter, $sample ) = map { $_ // '' } ( $role, $state, $counter, $sample );
        my $dir     = "$skills/$name";
        my $planned = $state =~ /^planned:(.*)$/ ? $1 : undef;
        my $entry   = -d $dir ? AAPP::HookDispatcher::resolve_plugin_entrypoint( $dir, $name ) : undef;
        my $status
            = defined $entry   ? _rel( $root, $entry ) . ' (ACTIVE)'
            : -d $dir          ? ".agents/skills/$name/ (CONFIGURED BUT NOT EXECUTABLE)"
            : defined $planned ? "RESERVED (planned, $planned)"
            : ( $sample ne '-' && $sample ne '' && -e "$base/$sample" ) ? 'NOT INSTALLED (SAMPLE AVAILABLE in ' . _tilde($base) . '/' . File::Basename::dirname($sample) . '/)'
            :                    'NOT INSTALLED';
        my $note = ( defined $planned && -d $dir ) ? " — reserved for $planned; may be replaced" : '';
        printf( "    • %-18s %-24s -> %s%s\n", $name, "[$role]", $status, $note );
        if ( $status !~ /\(ACTIVE\)$|^RESERVED/ && $counter ne '-' && $counter ne '' ) {
            printf( "      %-18s (Fallback Active: local git config %s = %s)\n", '', $counter, AAPP::Config::git_get($counter) // 'unset' );
        }
    }
    close($fh);
    print "\n==========================\n\n  Your Plugins (installed in .agents/skills/, not managed by the kit):\n";
    my $own = 0;
    foreach my $dir ( sort glob("$skills/*") ) {
        next if !-d $dir;
        my $name = File::Basename::basename($dir);
        next if $reserved{$name} || ( grep { $_ eq $name } @NOT_PLUGINS ) || $name =~ /\.sample$/;
        my $entry = AAPP::HookDispatcher::resolve_plugin_entrypoint( $dir, $name ) // next;
        $own++;
        printf( "    • %-18s -> %s (executable via 'aapp %s')\n", $name, _rel( $root, $entry ), $name );
        if ( $name =~ /^aapp-/ ) {
            print "      ⚠️ $name uses the reserved aapp- prefix but is not a kit plugin.\n",
                "         A future kit release may claim this name and replace or shadow it; rename it.\n";
        }
    }
    print "    ℹ️  No plugins of your own installed.\n" if !$own;
    print "\n";
    _samples( 'plugins', 'Plugin', sub { -d $_[0] }, sub {"cp -r \"$_[0]/<name>\" \"$skills/\""} );
    return RETURN_OK;
}

# Usage     : test_hook($event [, $plan_id])
# Purpose   : 'aapp hook-test' and 'aapp hook-run': dispatches an event with test data (and the plan
#             id, also in AAPP_PLAN_ID) and says whether its handlers passed.
# Returns   : RETURN_OK; RETURN_FAIL without an event or when a handler refused.
sub test_hook
{
    my ( $event, $plan_id ) = @_;
    if ( ( $event // '' ) eq '' ) {
        print STDERR "❌ Error: Missing event name for hook-test.\nUsage: aapp hook-test <event> [plan-id]\n",
            'Available events: ' . join( ', ', events() ) . "\n";
        return RETURN_FAIL;
    }
    my @data = ( test => AAPP::JSON::json_bool(1) );
    local $ENV{AAPP_PLAN_ID} = $ENV{AAPP_PLAN_ID};
    if ( ( $plan_id // '' ) ne '' ) {
        $ENV{AAPP_PLAN_ID} = $plan_id;
        unshift @data, plan_id => AAPP::JSON::json_str($plan_id);
    }
    print "🧪 Testing lifecycle event '$event' (dry-run mode)...\n";
    if ( AAPP::HookDispatcher::dispatch_hook( $event, AAPP::JSON::json_obj(@data), _root() ) == 0 ) {
        print "✅ Hook execution succeeded for '$event'.\n";
        return RETURN_OK;
    }
    print STDERR "❌ Hook execution failed or rejected '$event'.\n";
    return RETURN_FAIL;
}

# Usage     : hash_line($path [, $event, $timeout, $mode])
# Purpose   : 'aapp hook-hash': prints the five-column registry line of a handler: event, path, its
#             SHA-256, timeout and mode; warns when the file is not executable.
# Returns   : RETURN_OK; RETURN_FAIL without a path, for a missing file, or when it cannot be hashed.
sub hash_line
{
    my ( $path, $event, $timeout, $mode ) = @_;
    if ( ( $path // '' ) eq '' ) {
        print STDERR "❌ Error: Missing handler file path.\nUsage: aapp hook-hash <path> [event] [timeout] [mode]\n",
            "Example: aapp hook-hash .agents/skills/migration-guard/scripts/check.sh pre-freeze 30 gate\n";
        return RETURN_FAIL;
    }
    my $root = _root();
    my $full = _full( $root, $path );
    if ( !-f $full ) {
        print STDERR "❌ Error: File '$path' does not exist.\n";
        return RETURN_FAIL;
    }
    print STDERR "⚠️  Warning: File '$path' is not executable. Run 'chmod +x $path'.\n" if !-x $full;
    my $hash = AAPP::HookDispatcher::compute_file_sha256($full);
    if ( !defined $hash ) {
        print STDERR "❌ Error: Could not compute SHA256 for '$path'.\n";
        return RETURN_FAIL;
    }
    print "📋 Generated 5-column line for $REGISTRY:\n";
    print join( "\t", $event // $DEFAULT_HASH_EVENT, ( $path =~ m{^/} ? $path =~ s{^\Q$root\E/}{}r : $path ), "sha256:$hash",
        $timeout // DEFAULT_HOOK_TIMEOUT, $mode // $DEFAULT_MODE ) . "\n";
    return RETURN_OK;
}

# Usage     : my $state = _state($root, $path)
# Purpose   : A handler's state: inert sample, missing, not executable, or valid.
# Returns   : The badge text.
sub _state
{
    my ( $root, $path ) = @_;
    return '⚠️  INERT SAMPLE' if $path =~ /\.sample$/;
    my $full = _full( $root, $path );
    return '❌ MISSING'        if !-f $full;
    return '❌ NOT EXECUTABLE' if !-x $full;
    return '✅ VALID';
}

# Usage     : _samples($kind, $label, $is_sample, $adopt)
# Purpose   : Lists the kit's samples of a kind (examples/hooks or examples/plugins) and how to adopt one;
#             without them, where they are documented.
# Returns   : 1
sub _samples
{
    my ( $kind, $label, $is_sample, $adopt ) = @_;
    my $dir = _base() . "/examples/$kind";
    if ( !( $ENV{AAPP_IS_DROP_IN} // 0 ) && -d $dir ) {
        my @names = map { File::Basename::basename($_) } grep { $is_sample->($_) } sort glob("$dir/*");
        if (@names) {
            print "  📦 Available $label Samples (" . scalar(@names) . "):\n", "    • Location:  " . _tilde( _base() ) . "/examples/$kind/\n",
                "    • Available: " . join( ', ', @names ) . "\n", "    • To adopt:  " . $adopt->($dir) . "\n";
        }
        return 1;
    }
    print "  📦 Reference Samples:\n    • Documented in MANUAL.md and at:\n      $SAMPLES_URL/$kind\n",
        "    • Install globally to retain local samples: 'aapp install'\n";
    return 1;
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
