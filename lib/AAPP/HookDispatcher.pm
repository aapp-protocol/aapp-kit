package AAPP::HookDispatcher;

use strict;
use warnings;
use utf8;
use 5.026;

use Digest::SHA ();
use File::Spec ();
use File::Path ();
use File::Basename ();
use POSIX qw(:sys_wait_h);
use Time::HiRes qw(sleep);

use AAPP::Constants qw(RETURN_OK RETURN_WARN RETURN_ERROR RETURN_FAIL RETURN_NOT_FOUND DEFAULT_HOOK_TIMEOUT DEFAULT_LOG_FILE LOG_KEY);

# The most of a failing handler's error output its log line keeps: the last characters.
our $LOG_STDERR_MAX = 500;
use AAPP::Paths ();
use AAPP::Config ();
use AAPP::JSON ();
use AAPP::Logger ();

our $PROTOCOL_VERSION = '1.0';

# Usage     : my $hex = compute_file_sha256($target_file)
# Purpose   : Computes lowercase 64-char hex SHA256 of a file in-process via Digest::SHA.
# Returns   : Hex string on success, or undef if unreadable/missing.
sub compute_file_sha256
{
    my ($file) = @_;
    return undef unless defined $file && -f $file;
    open( my $fh, '<:raw', $file ) or return undef;
    my $digest = eval { Digest::SHA->new(256)->addfile($fh)->hexdigest };
    close($fh);
    return defined $digest ? lc($digest) : undef;
}

# Usage     : my ($rc, $stdout, $stderr) = execute_with_watchdog($max_time, $cmd, \@args, $stdin_str, \%env)
# Purpose   : Executes an external command in a dedicated process group with a timeout watchdog.
#             Its stdin and environment go out as UTF-8, its output is read as UTF-8.
#             TODO (Post-Port): Replace scratchfile redirection with an IPC::Open3 based general module.
# Returns   : ($exit_code, $stdout, $stderr). Exit code is 124 on timeout.
sub execute_with_watchdog
{
    my ( $max_time, $cmd, $args, $stdin_str, $env ) = @_;
    $args      //= [];
    $stdin_str //= '';
    $env       //= {};
    $max_time  = DEFAULT_HOOK_TIMEOUT unless defined $max_time && $max_time =~ /^[0-9]+$/ && $max_time > 0;

    my $scratch = AAPP::Paths::resolve()->{git_dir} // File::Spec->tmpdir();
    my $cmd_name = File::Basename::basename($cmd) =~ s{[^\w.-]}{_}gr;
    my $file_prefix = "watchdog.$$.${cmd_name}." . int( rand(100000) );
    my $in_f  = "$scratch/$file_prefix.in";
    my $out_f = "$scratch/$file_prefix.out";
    my $err_f = "$scratch/$file_prefix.err";

    my $fh;
    if ( !open( $fh, '>:raw', $in_f ) ) {
        return ( 1, '', "Cannot write input buffer: $!" );
    }
    utf8::encode($stdin_str);
    print {$fh} $stdin_str;
    close($fh);

    my $pid = fork();
    if ( !defined $pid ) {
        unlink( $in_f );
        return ( 1, '', "Cannot fork for execution: $!" );
    }

    if ( $pid == 0 ) {
        # Child process: establish dedicated process group
        POSIX::setpgid( 0, 0 );
        $SIG{$_} = 'DEFAULT' for qw(INT TERM HUP ALRM);

        foreach my $k ( keys %$env ) {
            if ( defined $env->{$k} ) {
                utf8::encode( $env->{$k} ) if utf8::is_utf8( $env->{$k} );    # a value of %ENV is bytes already
                $ENV{$k} = $env->{$k};
            } else {
                delete $ENV{$k};
            }
        }

        open( STDIN,  '<:raw', $in_f )  or POSIX::_exit(126);
        open( STDOUT, '>:raw', $out_f ) or POSIX::_exit(126);
        open( STDERR, '>:raw', $err_f ) or POSIX::_exit(126);

        exec { $cmd } $cmd, @$args or POSIX::_exit(127);
    }

    # Parent process: watchdog timeout loop
    POSIX::setpgid( $pid, $pid );
    my $timed_out = 0;
    my $rc        = 0;

    eval {
        local $SIG{ALRM} = sub {
            $timed_out = 1;
            kill( 'TERM', -$pid );
            select( undef, undef, undef, 0.1 );
            kill( 'KILL', -$pid );
            waitpid( $pid, POSIX::WNOHANG() );
            die "timeout\n";
        };
        alarm($max_time);
        waitpid( $pid, 0 );
        $rc = $?;
        alarm(0);
    };
    alarm(0);

    if ($timed_out) {
        waitpid( $pid, POSIX::WNOHANG() );
        $rc = 124 << 8;
    }

    my $exit_code = $rc >> 8;
    my $stdout    = -f $out_f ? do { open( my $f, '<:raw', $out_f ); local $/; my $c = <$f>; close($f); $c // '' } : '';
    my $stderr    = -f $err_f ? do { open( my $f, '<:raw', $err_f ); local $/; my $c = <$f>; close($f); $c // '' } : '';

    utf8::decode($_) for $stdout, $stderr;
    unlink( $in_f, $out_f, $err_f );
    return ( $exit_code, $stdout, $stderr );
}

# Usage     : my $remote = _envelope_remote($root)
# Purpose   : Resolves remote name and url without credentials.
# Returns   : Hashref with name and url keys, or undef.
sub _envelope_remote
{
    my ($root) = @_;
    # Read configured remote name in-process via AAPP::Config (default 'origin')
    my $name = AAPP::Config::get('aapp.remote') // 'origin';
    $name = 'origin' if $name eq '';

    my $url = AAPP::Config::remote_url($name);
    return undef if !defined $url || $url eq '';

    # Strip credentials: http://user:secret@host -> http://host, etc.
    $url =~ s{^(https?://)[^/@]*@}{$1};
    $url =~ s{^([a-z+]+://[^/:@]*):[^/@]*@}{$1@};

    return {
        name => $name,
        url  => $url,
    };
}

# Usage     : my $json = build_event_envelope($event, $data_json, $root)
# Purpose   : Generates the canonical JSON event envelope for lifecycle hooks and plugins.
# Returns   : The envelope as one line of JSON, or undef outside a repository.
sub build_event_envelope
{
    my ( $event, $data_json, $root ) = @_;
    $root //= AAPP::Paths::resolve()->{root};
    return undef if !defined $root || $root eq '';
    $data_json = '{}' if !defined $data_json || $data_json eq '';

    my $actor     = $ENV{AAPP_ACTOR} // 'developer';
    utf8::decode($actor);
    my $timestamp = AAPP::JSON::utc_now();
    my $branch = AAPP::Paths::branch_of($root) // 'unknown';

    my $remote = _envelope_remote($root);

    my ( $d_ok, $decoded_data ) = AAPP::JSON::decode($data_json);
    my $data = $d_ok && ref($decoded_data) eq 'HASH' ? $data_json : '{}';

    # One line, in the protocol's order; the data as the verb wrote it.
    return '{"version": ' . AAPP::JSON::json_str($PROTOCOL_VERSION) . ', "event": ' . AAPP::JSON::json_str($event)
        . ', "timestamp": ' . AAPP::JSON::json_str($timestamp) . ', "actor": ' . AAPP::JSON::json_str($actor)
        . ', "repository": {"root": ' . AAPP::JSON::json_str($root) . ', "branch": ' . AAPP::JSON::json_str($branch)
        . ', "remote": ' . ( defined $remote ? '{"name": ' . AAPP::JSON::json_str( $remote->{name} ) . ', "url": ' . AAPP::JSON::json_str( $remote->{url} ) . '}' : 'null' )
        . '}, "data": ' . $data . ', "extra": {}}';
}

# Usage     : my $path = resolve_plugin_entrypoint($pdir, $name)
# Purpose   : Extension-agnostic action plugin resolution across canonical paths and scripts/.
# Returns   : Executable file path string on success, undef if not found or muted.
sub resolve_plugin_entrypoint
{
    my ( $pdir, $name ) = @_;
    return undef if defined $ENV{AAPP_PLUGIN_MUTED} && $ENV{AAPP_PLUGIN_MUTED} eq $name;
    return undef unless defined $pdir && -d $pdir;

    # 1. Canonical extensionless
    if ( -f "$pdir/run" && -x "$pdir/run" ) {
        return "$pdir/run";
    }
    if ( -f "$pdir/$name" && -x "$pdir/$name" ) {
        return "$pdir/$name";
    }

    # 2. Subdirectory extensionless
    if ( -f "$pdir/scripts/run" && -x "$pdir/scripts/run" ) {
        return "$pdir/scripts/run";
    }
    if ( -f "$pdir/scripts/$name" && -x "$pdir/scripts/$name" ) {
        return "$pdir/scripts/$name";
    }

    # 3. Extension-agnostic search (skipping .sample, .bak, *~)
    opendir( my $dh, $pdir ) or return undef;
    my @files = sort readdir($dh);
    closedir($dh);

    foreach my $f (@files) {
        next if $f =~ /\.(?:sample|bak)$/ || $f =~ /~$/;
        if ( ( $f =~ /^\Q$name\E\./ || $f =~ /^run\./ ) && -f "$pdir/$f" && -x "$pdir/$f" ) {
            return "$pdir/$f";
        }
    }

    if ( -d "$pdir/scripts" ) {
        opendir( my $sdh, "$pdir/scripts" ) or return undef;
        my @sfiles = sort readdir($sdh);
        closedir($sdh);
        foreach my $f (@sfiles) {
            next if $f =~ /\.(?:sample|bak)$/ || $f =~ /~$/;
            if ( ( $f =~ /^\Q$name\E\./ || $f =~ /^run\./ ) && -f "$pdir/scripts/$f" && -x "$pdir/scripts/$f" ) {
                return "$pdir/scripts/$f";
            }
        }
    }

    return undef;
}

# Usage     : my ($rc, $status) = dispatch_single_handler($event, $handler, $hash, $timeout, $mode, $source,
#                                                         $payload, $root [, { dry_run => 1 }])
# Purpose   : Dispatches a single lifecycle hook handler with integrity verification; a dry run
#             ('aapp hooks test') sets AAPP_DRY_RUN=1 in its environment, any other run takes it away.
# Returns   : ($exit_code, $status, $run) where $exit_code is 0 (pass) or 1 (refusal), status is
#             ok/veto/timeout/failed, and $run, for a handler that ran, is { exit, stderr }.
sub dispatch_single_handler
{
    my ( $event, $handler_rel, $expected_hash, $timeout, $mode, $source_type, $payload, $root, $opt ) = @_;
    $root //= AAPP::Paths::resolve()->{root};
    return ( 1, 'failed' ) if !defined $root || $root eq '';

    my $handler_path = $handler_rel =~ m{^/} ? $handler_rel : "$root/$handler_rel";

    if ( !-f $handler_path || !-x $handler_path ) {
        if ( $mode eq 'gate' ) {
            AAPP::Logger::print_msg( RETURN_FAIL, "[Hook] Handler '$handler_rel' for event '$event' does not exist or is not executable.", 1 );
            return ( 1, 'failed' );
        } else {
            AAPP::Logger::print_msg( RETURN_WARN, "[Hook] Handler '$handler_rel' for event '$event' is missing or not executable (skipping).", 1 );
            return ( 0, 'failed' );
        }
    }

    if ( $source_type eq 'registry' && defined $expected_hash && $expected_hash ne '' ) {
        my $clean_expected = $expected_hash =~ s/^sha256://r;
        my $actual_hash    = compute_file_sha256($handler_path);
        if ( !defined $actual_hash ) {
            AAPP::Logger::print_msg( RETURN_FAIL, "[Hook Integrity] Failed to compute SHA256 for handler '$handler_rel'.", 1 );
            return ( 1, 'failed' );
        }
        if ( lc($clean_expected) ne lc($actual_hash) ) {
            AAPP::Logger::print_msg( RETURN_FAIL, join( "\n   ", "[Hook Integrity] SHA256 mismatch for handler '$handler_rel' (event: $event)!",
                "Expected : sha256:$clean_expected", "Computed : sha256:$actual_hash",
                'Tamper-evident gate: Handler script cannot be altered without updating registry.tsv.' ), 1 );
            return ( 1, 'failed' );
        }
    }

    my %env = (
        AAPP_EVENT     => $event,
        AAPP_PLAN_ID   => $ENV{AAPP_PLAN_ID}   // '',
        AAPP_PLAN_FILE => $ENV{AAPP_PLAN_FILE} // '',
        AAPP_ACTION    => $ENV{AAPP_ACTION}    // '',
        AAPP_REMOTE    => $ENV{AAPP_REMOTE}    // '',
        AAPP_MODE      => $mode,
        AAPP_TIMEOUT   => $timeout,
        AAPP_ACTOR     => $ENV{AAPP_ACTOR}     // 'developer',
        AAPP_DRY_RUN   => $opt->{dry_run} ? '1' : undef,
    );

    # While the verb holds leases, the hook gets them lent: 'locks' in its payload, AAPP_LOCK_LEASES for an
    # aapp it runs (its process only). The verb keeps them, and reads every leased file fresh afterwards.
    my $locks;
    if ( defined &AAPP::Lease::leases_lend ) {
        ( $locks, $timeout ) = AAPP::Lease::leases_lend($timeout);
    }
    if ( defined $locks ) {
        $env{AAPP_LOCK_LEASES} = $locks;
        $payload =~ s/, "extra": \{\}\}\z/, "locks": $locks, "extra": {}}/;
    }
    _log_default() if !$opt->{dry_run};
    my ( $rc, $out, $err ) = execute_with_watchdog( $timeout, $handler_path, [], $payload, \%env );
    AAPP::Lease::leases_back() if defined $locks;
    my $run = { exit => $rc, stderr => $err // '' };

    if ( $rc == 0 ) {
        _relay( $out, $err );
        return ( 0, 'ok', $run );
    } elsif ( $rc == 2 ) {
        AAPP::Logger::print_msg( RETURN_WARN, "[Hook] Handler '$handler_rel' emitted advisory warning (exit 2):", 1 );
        _relay( $out, $err );
        return ( 0, 'ok', $run );
    } elsif ( $rc == 124 ) {
        if ( $mode eq 'gate' ) {
            AAPP::Logger::print_msg( RETURN_FAIL, "[Hook Timeout Gate] Handler '$handler_rel' exceeded timeout (${timeout}s) during '$event'.", 1 );
            _relay( '', $err );
            return ( 1, 'timeout', $run );
        } else {
            AAPP::Logger::print_msg( RETURN_WARN, "[Hook Timeout] Handler '$handler_rel' exceeded timeout (${timeout}s) during '$event' (notify mode).", 1 );
            _relay( '', $err );
            return ( 0, 'timeout', $run );
        }
    } else {
        if ( $mode eq 'gate' ) {
            AAPP::Logger::print_msg( RETURN_FAIL, "[Hook Gate] Handler '$handler_rel' rejected event '$event' (exit $rc):", 1 );
            _relay( '', $err );
            # A pre-* handler refuses the step; an on-* handler did the step and failed.
            return ( 1, $event =~ /^pre-/ ? 'veto' : 'failed', $run );
        } else {
            AAPP::Logger::print_msg( RETURN_WARN, "[Hook] Handler '$handler_rel' failed for event '$event' (exit $rc, notify mode):", 1 );
            _relay( '', $err );
            return ( 0, 'failed', $run );
        }
    }
}

# Usage     : _log_default()
# Purpose   : The first handler run with aapp.logFile unset at every level turns the kit's log on: the
#             repository's config gets DEFAULT_LOG_FILE (in the common git dir), with one notice. A key
#             set to empty stays off. A system install has its log already: nothing is set.
# Returns   : 1
sub _log_default
{
    return 1 if defined AAPP::Config::get(LOG_KEY) || AAPP::Paths::system_installed();
    my ($rc) = AAPP::Config::set( LOG_KEY, DEFAULT_LOG_FILE );
    if ( $rc == RETURN_OK ) {
        AAPP::Logger::print_msg( RETURN_OK, 'Hook runs are logged in ' . ( AAPP::Logger::log_file() // DEFAULT_LOG_FILE ) . ' (aapp.logFile; set it empty to turn the log off).', 1 );
    }
    return 1;
}

# Usage     : my %fields = _run_fields($status, $run)
# Purpose   : What a handler run adds to its log line: its exit code, and on a failure, veto or timeout
#             its error output as one string, cut to its last $LOG_STDERR_MAX characters.
# Returns   : A list of key/value pairs; empty for a handler that did not run.
sub _run_fields
{
    my ( $status, $run ) = @_;
    return () if !$run;
    my @fields = ( exit => $run->{exit} );
    if ( $status ne 'ok' ) {
        my $err = $run->{stderr};
        push @fields, stderr => length($err) > $LOG_STDERR_MAX ? substr( $err, -$LOG_STDERR_MAX ) : $err;
    }
    return @fields;
}

# Usage     : _relay($out, $err)
# Purpose   : A handler's own output, passed through as it printed it: its stderr, then its stdout.
# Returns   : 1
sub _relay
{
    my ( $out, $err ) = @_;
    my %to = ( out => \*STDOUT, err => \*STDERR );
    AAPP::Logger::utf8_layer($_) for values %to;
    print { $to{err} } $err if defined $err && $err ne '';
    print { $to{out} } $out if defined $out && $out ne '';
    return 1;
}

# Usage     : my $rc = dispatch_hook($event, $data_json, $root [, \@report])
# Purpose   : Master lifecycle hook dispatcher. Data holding "dry_run": true (set by 'aapp hooks test'
#             only) runs each handler as a dry run; a registry line without a mode takes
#             AAPP::Hook::default_mode. Each handler run is pushed onto @report: { handler, source,
#             mode, status }.
# Returns   : 0 on success, 1 on gate refusal or error.
sub dispatch_hook
{
    my ( $event, $data_json, $root, $report ) = @_;
    $report //= [];
    $root //= AAPP::Paths::resolve()->{root};
    return 1 if !defined $root || $root eq '';
    $data_json = '{}' if !defined $data_json || $data_json eq '';

    my $payload  = build_event_envelope( $event, $data_json, $root );
    my $reg_file = "$root/.agents/skills/aapp-hooks/registry.tsv";
    my $handlers = 0;

    my ( $d_rc, $dec_data ) = AAPP::JSON::decode($data_json);
    my $payload_keys = ( $d_rc && ref($dec_data) eq 'HASH' ) ? [ sort keys %$dec_data ] : [];
    my $opt          = { dry_run => ( $d_rc && ref($dec_data) eq 'HASH' && $dec_data->{dry_run} ) ? 1 : 0 };

    if ( -f $reg_file ) {
        open( my $fh, '<:encoding(UTF-8)', $reg_file );
        if ($fh) {
            while ( my $line = <$fh> ) {
                $line =~ s/\r?\n\z//;
                next if $line =~ /^\s*$/ || $line =~ /^\s*#/;
                my @cols = split( /\t/, $line, -1 );
                if ( scalar(@cols) > 5 ) {
                    AAPP::Logger::print_msg( RETURN_FAIL, "Malformed registry line in $reg_file: unexpected 6th field", 1 );
                    close($fh);
                    AAPP::Logger::log_event( 'hook', 'dispatch', {
                        kind         => 'hook',
                        name         => 'registry',
                        step         => $event,
                        called       => 0,
                        skip_reason  => '',
                        status       => 'failed',
                        payload_keys => $payload_keys,
                        response     => { error => 'malformed registry line' },
                    } );
                    return 1;
                }
                my ( $ev, $hp, $expected_hash, $to, $md ) = @cols;
                if ( defined $ev && $ev eq $event ) {
                    $to = DEFAULT_HOOK_TIMEOUT if !defined $to || $to eq '';
                    if ( !defined $md || $md eq '' ) {
                        require AAPP::Hook;
                        $md = AAPP::Hook::default_mode($ev);
                    }
                    $handlers++;
                    my ( $h_rc, $status, $run ) = dispatch_single_handler( $event, $hp, $expected_hash, $to, $md, 'registry', $payload, $root, $opt );
                    push @{$report}, { handler => $hp, source => 'registry', mode => $md, status => $status };
                    AAPP::Logger::log_event( 'hook', 'dispatch', {
                        kind         => 'hook',
                        name         => $hp,
                        step         => $event,
                        called       => 1,
                        skip_reason  => '',
                        status       => $status,
                        payload_keys => $payload_keys,
                        response     => {},
                        _run_fields( $status, $run ),
                    } );
                    if ( $h_rc != 0 ) {
                        close($fh);
                        return 1;
                    }
                }
            }
            close($fh);
        }
    }

    # Local overrides via git config aapp.hook.<event>
    my $allow_local = AAPP::Config::get('aapp.allowLocalHooks') // 'true';
    $allow_local = 'true' if $allow_local eq '';
    if ( $allow_local ne 'false' ) {
        my $local_raw = join( "\n", AAPP::Config::git_get_all("aapp.hook.$event") );
        my $timeout = AAPP::Config::get('aapp.hookTimeout') // DEFAULT_HOOK_TIMEOUT;
        $timeout = DEFAULT_HOOK_TIMEOUT if $timeout !~ /^[0-9]+$/;

        foreach my $hp ( split( /\n/, $local_raw ) ) {
            $hp =~ s/^\s+|\s+$//g;
            next if $hp eq '';
            $handlers++;
            my ( undef, $status, $run ) = dispatch_single_handler( $event, $hp, '', $timeout, 'notify', 'local_config', $payload, $root, $opt );
            push @{$report}, { handler => $hp, source => 'local_config', mode => 'notify', status => $status };
            AAPP::Logger::log_event( 'hook', 'dispatch', {
                kind         => 'hook',
                name         => $hp,
                step         => $event,
                called       => 1,
                skip_reason  => '',
                status       => $status,
                payload_keys => $payload_keys,
                response     => {},
                _run_fields( $status, $run ),
            } );
        }
    }

    if ( $handlers == 0 ) {
        AAPP::Logger::log_event( 'hook', 'dispatch', {
            kind         => 'hook',
            name         => '',
            step         => $event,
            called       => 0,
            skip_reason  => 'none_registered',
            status       => 'ok',
            payload_keys => $payload_keys,
            response     => {},
        } );
    }

    return 0;
}

# Usage     : my ($rc, $stdout, $stderr) = run_action_plugin($entry, $root, $action, $event, $data_json, %extra_env)
# Purpose   : Runs an action plugin streaming the envelope to STDIN with timeout watchdog.
# Returns   : List of ($exit_code, $stdout, $stderr).
sub run_action_plugin
{
    my ( $entry, $root, $action, $event, $data_json, %extra_env ) = @_;
    $root //= AAPP::Paths::resolve()->{root};
    return ( 1, '', 'Repository root not found' ) if !defined $root || $root eq '';
    my $timeout = AAPP::Config::get('aapp.pluginTimeout') // DEFAULT_HOOK_TIMEOUT;
    $timeout = DEFAULT_HOOK_TIMEOUT if $timeout !~ /^[0-9]+$/;

    my $payload = build_event_envelope( $event, $data_json, $root );
    my %env = (
        AAPP_ACTION      => $action,
        AAPP_REPO_ROOT   => $root,
        AAPP_PLUGIN_STEP => $event,
        %extra_env,
    );

    return execute_with_watchdog( $timeout, $entry, [], $payload, \%env );
}

# Usage     : my ($rc, $res) = plugin_step($entry, $root, $action, $event, $data_json, %extra_env)
# Purpose   : Evaluates one step of the plugin protocol (P-77). An ok answer's `do` list is
#             left in do_file for the caller to run with plugin_run_do after its own work.
# Returns   : List of ($status_code, $result_hash_ref).
sub plugin_step
{
    my ( $entry, $root, $action, $event, $data_json, %extra_env ) = @_;
    $root //= AAPP::Paths::resolve()->{root};
    return ( 1, { status => 'failed', message => 'Repository root not found' } ) if !defined $root || $root eq '';
    my $pname = File::Basename::basename( File::Basename::dirname($entry) );

    my $scratch = AAPP::Paths::resolve()->{git_dir} // File::Spec->tmpdir();
    my $list_f  = "$scratch/plugin_list.$$.$pname";
    my $do_f    = "$scratch/plugin_do.$$.$pname";

    my ( $rc, $stdout, $stderr ) = run_action_plugin(
        $entry, $root, $action, $event, $data_json,
        AAPP_PLUGIN_LIST => $list_f,
        AAPP_PLUGIN_DO   => $do_f,
        %extra_env,
    );

    my ( $d_rc, $dec_data ) = AAPP::JSON::decode( $data_json // '{}' );
    my $payload_keys = ( $d_rc && ref($dec_data) eq 'HASH' ) ? [ sort keys %$dec_data ] : [];

    if ( $rc != 0 ) {
        my $msg = '';
        my ( $p_rc, $parsed ) = AAPP::JSON::decode($stdout);
        if ( $p_rc && ref($parsed) eq 'HASH' && defined $parsed->{error} ) {
            $msg = $parsed->{error};
        }
        if ( $rc == 124 ) {
            my $timeout = AAPP::Config::get('aapp.pluginTimeout') // DEFAULT_HOOK_TIMEOUT;
            $timeout = DEFAULT_HOOK_TIMEOUT if $timeout !~ /^[0-9]+$/;
            $msg = "no answer within ${timeout}s";
        }
        unlink( $list_f, $do_f );
        AAPP::Logger::log_event( 'hook', 'dispatch', {
            kind         => 'plugin',
            name         => $pname,
            step         => $event,
            called       => 1,
            skip_reason  => '',
            status       => ( $rc == 124 ? 'timeout' : 'failed' ),
            payload_keys => $payload_keys,
            response     => { error => $msg },
        } );
        return ( $rc, { status => 'failed', message => $msg, out => $stdout, err => $stderr } );
    }

    my ( $j_rc, $out_obj ) = AAPP::JSON::decode($stdout);
    $out_obj = {} unless $j_rc && ref($out_obj) eq 'HASH';

    my $ver = $out_obj->{version};
    if ( defined $ver && $ver ne '' ) {
        my @v = split( /\./, $ver );
        my @p = split( /\./, $PROTOCOL_VERSION );
        if ( ( $v[0] // 0 ) > ( $p[0] // 0 ) || ( ( $v[0] // 0 ) == ( $p[0] // 0 ) && ( $v[1] // 0 ) > ( $p[1] // 0 ) ) ) {
            unlink( $list_f, $do_f );
            my $v_err = "answer is protocol version $ver; this kit speaks $PROTOCOL_VERSION";
            AAPP::Logger::print_msg( RETURN_FAIL, "[Plugin] The plugin's $v_err.", 1 );
            return ( 1, { status => 'failed', message => $v_err, out => $stdout } );
        }
    }

    my $status  = $out_obj->{status} // 'ok';
    my $message = $out_obj->{message} // '';
    AAPP::Logger::print_msg( RETURN_OK, "[Plugin] $message", 1 ) if $message ne '';

    my @list_lines;
    if ( -f $list_f ) {
        open( my $lfh, '<:encoding(UTF-8)', $list_f );
        if ($lfh) {
            while ( my $l = <$lfh> ) {
                $l =~ s/\r?\n\z//;
                push @list_lines, $l if $l =~ /\S/;
            }
            close($lfh);
        }
    }

    unlink($list_f);
    my $keep_do = ( $status ne 'declined' && $status ne 'failed' && -s $do_f ) ? $do_f : '';
    unlink($do_f) if $keep_do eq '';

    AAPP::Logger::log_event( 'hook', 'dispatch', {
        kind         => 'plugin',
        name         => $pname,
        step         => $event,
        called       => 1,
        skip_reason  => '',
        status       => $status,
        payload_keys => $payload_keys,
        response     => $out_obj,
    } );

    if ( $status eq 'declined' ) {
        return ( 0, { status => 'declined', message => $message, out => $stdout, response => $out_obj } );
    } elsif ( $status eq 'failed' ) {
        return ( 1, { status => 'failed', message => $message, out => $stdout, response => $out_obj } );
    }

    return ( 0, {
        status     => 'ok',
        message    => $message,
        handled    => $out_obj->{handled} // '',
        out        => $stdout,
        response   => $out_obj,
        list_lines => \@list_lines,
        do_file    => $keep_do,
    } );
}

# Usage     : my $bool = plugin_handled($part, $handled_str)
# Purpose   : Checks if a comma-separated handled token list contains the specified token.
# Returns   : 1 if token is handled, 0 otherwise.
sub plugin_handled
{
    my ( $part, $handled_str ) = @_;
    return 0 unless defined $handled_str && defined $part;
    my %set = map { $_ => 1 } grep { $_ ne '' } split( /\s*,\s*/, $handled_str );
    return $set{$part} ? 1 : 0;
}

# Usage     : my $bin = aapp_command()
# Purpose   : The aapp to run another verb through: the one running now (AAPP_SCRIPT_DIR), else the
#             kit's, else the one on PATH.
# Returns   : The path or command name.
sub aapp_command
{
    foreach my $dir ( $ENV{AAPP_SCRIPT_DIR}, AAPP::Paths::kit_dir() ) {
        if ( defined $dir && $dir ne '' && -x "$dir/aapp" ) {
            return "$dir/aapp";
        }
    }
    return 'aapp';
}

# Usage     : my @args = do_words('issue abort 7 reason ""')
# Purpose   : A do line split into words without a shell; a quoted word, even empty, is one word.
# Returns   : The words.
sub do_words
{
    my ($line) = @_;
    my @words;
    while ( $line =~ /"([^"\\]*(?:\\.[^"\\]*)*)"|'([^'\\]*(?:\\.[^'\\]*)*)'|(\S+)/g ) {
        push @words, $1 // $2 // $3;
    }
    return @words;
}

# Usage     : plugin_run_do($subject, $plugin_name, $do_file, $root)
# Purpose   : Runs a step's `do` list (its result's do_file) after the word's own work; only
#             commands listed for $subject in lib/plugin_do.tsv run. Removes the file.
# Returns   : Void (nothing returned).
sub plugin_run_do
{
    my ( $subject, $name, $do_file, $root ) = @_;
    return unless defined $do_file && $do_file ne '';
    if ( !-s $do_file ) {
        unlink($do_file);
        return;
    }
    $root //= AAPP::Paths::resolve()->{root};

    my $kit = AAPP::Paths::kit_dir();
    my $tsv_file = ( defined $kit && -f "$kit/lib/plugin_do.tsv" ) ? "$kit/lib/plugin_do.tsv" : "$root/lib/plugin_do.tsv";
    my %allowed_cmds;
    if ( -f $tsv_file ) {
        open( my $tfh, '<:encoding(UTF-8)', $tsv_file );
        if ($tfh) {
            while ( my $line = <$tfh> ) {
                $line =~ s/\r?\n\z//;
                my ( $s, $cmd ) = split( /\t/, $line );
                if ( defined $s && defined $cmd && $s eq $subject ) {
                    $allowed_cmds{$cmd} = 1;
                }
            }
            close($tfh);
        }
    }

    open( my $dfh, '<:encoding(UTF-8)', $do_file ) or return;
    my @lines = <$dfh>;
    close($dfh);
    unlink($do_file);

    foreach my $line (@lines) {
        $line =~ s/\r?\n\z//;
        $line =~ s/^\s+|\s+$//g;
        next if $line eq '';

        my $is_allowed = 0;
        foreach my $cand ( keys %allowed_cmds ) {
            if ( $line eq $cand || $line =~ /^\Q$cand\E\s/ ) {
                $is_allowed = 1;
                last;
            }
        }

        if ( !$is_allowed ) {
            AAPP::Logger::print_msg( RETURN_WARN, "[Plugin] do: '$line' is not an accepted $subject command; skipped.", 1 );
            next;
        }

        # Tokenize line without shell injection
        my @args = do_words($line);
        if ( !@args ) {
            AAPP::Logger::print_msg( RETURN_WARN, "[Plugin] do: '$line' cannot be read as a command; skipped.", 1 );
            next;
        }

        AAPP::Logger::print_msg( RETURN_OK, "[Plugin] do: $line", 1 );
        local $ENV{AAPP_PLUGIN_MUTED} = $name;
        # Execute plugin action directly via array exec without invoking shell
        my $rc = system( aapp_command(), @args );
        if ( $rc == -1 ) {
            AAPP::Logger::print_msg( RETURN_WARN, "[Plugin] do: '$line' could not be run ($!).", 1 );
        } elsif ( $rc != 0 ) {
            my $code = $rc >> 8;
            AAPP::Logger::print_msg( RETURN_WARN, "[Plugin] do: '$line' was refused (exit $code).", 1 );
        }
    }
}

1;
