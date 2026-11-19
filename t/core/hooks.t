package AAPP::T::Core::Hooks;

use strict;
use warnings;
use utf8;
use 5.026;

use Cwd ();
use Digest::SHA ();
use File::Copy ();
use File::Path ();
use AAPP::Doc::Plan ();
use AAPP::JSON      ();
use AAPP::Tests     ();
use AAPP::HookDispatcher ();

# Each test_<name> sub is described by its line in lib/docs/core/hooks.md. Run alone: prove -l t/core/hooks.t
# The tests share one copy of the prepared repository (Pool K). Each test restores the registry, the settings
# and the files it changes; the hook scripts it registers live in the scratch folder. The plan steps are
# actions, each run once and recording as facts what its checks read:
#   A580  the refine hooks and a drafted plan        A583-A585  the refine vetoed, failed, then committed
#   A581  P-55's start vetoed, then started and its target committed
#   A582  P-55's done refused by a pre-done veto and by the test gate four ways
#   A586  P-55 archived through the test gate

our $REGISTRY = '.agents/skills/aapp-hooks/registry.tsv';
our $DELIM    = '==========================';
our ( $PLAN, $TARGET ) = ( 'P-55', 'src/k06.py' );

# Usage     : my $root = repo($self)
# Purpose   : Moves the test into the file's copy of the prepared repository and watches its log.
# Returns   : The repository's path.
sub repo
{
    my ($self) = @_;
    my $root = $self->prepared_repo();
    chdir($root) or die "cannot enter $root: $!\n";
    $self->enable_log($root) if !@{ $self->{logs} // [] };
    return $root;
}

# Usage     : my $value = undoing(sub { ... }, sub { ... })
# Purpose   : Runs the code, then the undo step, also when the code dies.
# Returns   : What the code returns; dies with its error after the undo.
sub undoing
{
    my ( $code, $undo ) = @_;
    my @r     = eval { $code->() };
    my $error = $@;
    $undo->();
    die $error if $error ne '';
    return $r[0];
}

# Usage     : my $path = script($name, $body, $dir)
# Purpose   : Writes an executable script (in $dir, default the cwd) from its body.
# Returns   : The absolute path.
sub script
{
    my ( $name, $body, $dir ) = @_;
    my $path = ( $dir // Cwd::getcwd() ) . "/$name";
    AAPP::Tests::write_text( $path, $body );
    chmod( 0755, $path ) or die "cannot chmod $path: $!\n";
    return $path;
}

# Usage     : my $hex = sha_of($path)
# Purpose   : A file's SHA-256, as the registry records it.
# Returns   : The hex digest.
sub sha_of { my ($path) = @_; return Digest::SHA->new(256)->addfile( $path, 'b' )->hexdigest; }

# Usage     : my $text = rows([$event, $path, $timeout, $mode, @extra], ...)
# Purpose   : Registry lines, each hash taken from the file now.
# Returns   : The text.
sub rows
{
    my (@rows) = @_;
    return join( '', map { my ( $event, $path, $timeout, $mode, @extra ) = @{$_}; join( "\t", $event, $path, 'sha256:' . sha_of($path), $timeout, $mode, @extra ) . "\n" } @rows );
}

# Usage     : my $value = registered($text, sub { ... })
# Purpose   : Runs the code with the registry holding the text (or the rows given as array refs), then
#             puts the registry back as it was.
# Returns   : What the code returns.
sub registered
{
    my ( $lines, $code ) = @_;
    my $text = ref($lines) eq 'ARRAY' ? rows( @{$lines} ) : $lines;
    my $kept = -f $REGISTRY ? AAPP::Tests::read_text($REGISTRY) : undef;
    File::Path::make_path( $REGISTRY =~ s{/[^/]+\z}{}r );
    AAPP::Tests::write_text( $REGISTRY, $text );
    return undoing( $code, sub { defined $kept ? AAPP::Tests::write_text( $REGISTRY, $kept ) : unlink($REGISTRY) } );
}

# Usage     : my $value = installed($self, [$dir, ...], sub { ... })
# Purpose   : Runs the code, then removes the folders it installs (plugins, samples).
# Returns   : What the code returns.
sub installed { my ( $dirs, $code ) = @_; return undoing( $code, sub { File::Path::remove_tree( @{$dirs} ) } ); }

# Usage     : my $r = both($r)
# Purpose   : Adds 'all': stdout and stderr together.
# Returns   : The result.
sub both { my ($r) = @_; $r->{all} = $r->{out} . $r->{err}; return $r; }

# Usage     : my $r = hook_test($self, @args)
# Purpose   : Runs aapp hook-test.
# Returns   : The call result, with 'all'.
sub hook_test { my ( $self, @args ) = @_; return both( $self->verb_call( 'hook-test', @args ) ); }

# Usage     : my $all = verb_all($self, @args)
# Purpose   : Runs a verb and gives its two streams together.
# Returns   : The text.
sub verb_all { my ( $self, @args ) = @_; return both( $self->verb_call(@args) )->{all}; }

# Usage     : my $all = plugin_all($self, @args)
# Purpose   : Runs aapp with a word that is no verb (a plugin) and gives its two streams together.
# Returns   : The text.
sub plugin_all { my ( $self, @args ) = @_; return both( $self->run_cmd( 'aapp', @args ) )->{all}; }

# Usage     : my $r = verb_ok($self, 'start', 'P-50')
# Purpose   : Runs a verb that must succeed.
# Returns   : The call result; dies naming the verb and its output when it fails.
sub verb_ok
{
    my ( $self, @args ) = @_;
    my $r = both( $self->verb_call(@args) );
    $self->true_or_die( $r->{exit} == 0, "aapp @args exits 0", "exit $r->{exit}: $r->{all}" );
    return $r;
}

# Usage     : dispatched($self, $r, %want)
# Purpose   : The hook.dispatch event of a hook-test call, with the data wanted, once hook-test is ported.
# Returns   : 1
sub dispatched
{
    my ( $self, $r, %want ) = @_;
    return $self->event_or_die( $r, 'hook', 'dispatch', kind => 'hook', %want );
}

# The hooks the exit-code tests register, in the scratch folder.
sub pass_hook { my ($self) = @_; return script( 'hook_pass.sh', "#!/bin/sh\nINPUT=\"\$(cat)\"\necho \"PASS_HOOK: event=\$AAPP_EVENT mode=\$AAPP_MODE plan=\$AAPP_PLAN_ID\"\necho \"PAYLOAD: \$INPUT\"\nexit 0\n", $self->{scratch} ); }
sub fail_hook { my ($self) = @_; return script( 'hook_fail.sh', "#!/bin/sh\necho \"Quality gate rejected transition: unlisted fallback detected\" >&2\nexit 1\n", $self->{scratch} ); }
sub warn_hook { my ($self) = @_; return script( 'hook_warn.sh', "#!/bin/sh\necho \"Advisory warning from hook\" >&2\nexit 2\n", $self->{scratch} ); }
sub slow_hook { my ($self) = @_; return script( 'hook_slow.sh', "#!/bin/sh\nsleep 5\nexit 0\n", $self->{scratch} ); }
sub veto_hook { my ($self) = @_; return script( 'hook_veto.sh', "#!/bin/sh\necho \"Pre-mutation gate veto: quality policy violation\" >&2\nexit 1\n", $self->{scratch} ); }

# Usage     : my @dirs = tools()
# Purpose   : Two action plugins: tool-bin (extensionless run, with help and SKILL.md) and tool-pl (a Perl script).
# Returns   : Their folders.
sub tools
{
    my @dirs = ( '.agents/skills/tool-bin', '.agents/skills/tool-pl' );
    File::Path::make_path( '.agents/skills/tool-bin', '.agents/skills/tool-pl/scripts' );
    script( 'run', <<'EOF', Cwd::getcwd() . '/.agents/skills/tool-bin' );
#!/bin/sh
if [ "${1:-}" = "--help" ] || [ "${1:-}" = "help" ]; then
  echo "Usage: aapp tool-bin [options]"
  exit 0
fi
echo "EXEC_TOOL_BIN: args=$* root=${AAPP_REPO_ROOT:-missing}"
exit 0
EOF
    AAPP::Tests::write_text( '.agents/skills/tool-bin/SKILL.md',
        "---\nname: tool-bin\ndescription: Binary execution tool for unit tests.\n---\n# Tool Bin\nFull documentation for tool-bin.\n" );
    script( 'tool-pl.pl', "#!/usr/bin/env perl\nprint 'EXEC_TOOL_PL: args=' . join( ' ', \@ARGV ) . \"\\n\";\n", Cwd::getcwd() . '/.agents/skills/tool-pl/scripts' );
    return @dirs;
}

# Usage     : my $text = tg_lines($self, $command, $timeout)
# Purpose   : The sample test gate as test-gate.sh in the scratch folder, running $command.
# Returns   : Its pre-done registry line.
sub tg_lines
{
    my ( $self, $command, $timeout ) = @_;
    my $sample = AAPP::Tests::read_text("$self->{kit}/examples/hooks/test-gate.sh.sample");
    $sample =~ s/^TEST_CMD=.*$/TEST_CMD='$command'/m;
    my $gate = script( 'test-gate.sh', $sample, $self->{scratch} );
    my $out  = verb_ok( $self, 'hook-hash', $gate, 'pre-done', $timeout // 20, 'gate' )->{out};
    return join( '', map {"$_\n"} grep {/^pre-done\t/} split( /\n/, $out ) );
}

# Usage     : my $r = commit_target($self, $file, $text)
# Purpose   : Writes a plan's target file and commits it with aapp commit.
# Returns   : The commit's call result.
sub commit_target
{
    my ( $self, $file, $text ) = @_;
    AAPP::Tests::write_text( $file, $text );
    $self->ok_cmd( 'git', 'add', $file );
    return verb_ok( $self, 'commit', "feat: $file" );
}

# Usage     : my $file = archived($id)
# Purpose   : The plan's file in .plans/done/, if it is there.
# Returns   : The path, or undef.
sub archived { my ($id) = @_; my ($n) = $id =~ /([0-9]+)/; my ($file) = glob(".plans/done/P$n-*.md"); return $file; }

# Usage     : my $file = current($id)
# Purpose   : The plan's file in .plans/current/, if it is there.
# Returns   : The path, or undef.
sub current { my ($id) = @_; my ($n) = $id =~ /([0-9]+)/; my ($file) = glob(".plans/current/P$n-*.md"); return $file; }

# Usage     : my $head = plans_head($self)
# Purpose   : The plans worktree's HEAD.
# Returns   : The SHA.
sub plans_head { my ($self) = @_; return $self->ok_cmd( 'git', '-C', '.plans', 'rev-parse', 'HEAD' )->{out} =~ s/\s+\z//r; }

# Usage     : agents_commit($self, $message)
# Purpose   : Commits the registry in the .agents worktree, past its hooks (a test's setup, not a change under test).
# Returns   : 1
sub agents_commit
{
    my ( $self, $message ) = @_;
    my $path = $REGISTRY =~ s{^\.agents/}{}r;
    $self->ok_cmd( 'git', '-C', '.agents', 'add', $path );
    return 1 if $self->run_cmd( 'git', '-C', '.agents', 'diff', '--cached', '--quiet' )->{exit} == 0;
    $self->ok_cmd( 'git', '-C', '.agents', 'commit', '-qm', $message, '--no-verify' );
    return 1;
}

# Usage     : act($id, [$after], sub { my ($self) = @_; ... })
# Purpose   : Registers one plan step; it needs the steps named, and runs in the repository.
# Returns   : 1
sub act { my ( $id, $after, $code ) = @_; return AAPP::Tests::register_action( $id, epoch => 'E0', depends => $after, code => $code ); }

# A581: P-55's start vetoed by pre-start, then started without a worktree and its target committed.
act(
    'A581',
    [],
    sub {
        my ($self) = @_;
        $self->ok_cmd( 'git', 'config', 'aapp.planWorktrees', 'off' );
        my $buffer = sub { -f '.git/aapp_active_plan' ? AAPP::Tests::read_text('.git/aapp_active_plan') : '' };
        my $before = $buffer->();
        my $veto   = registered( [ [ 'pre-start', veto_hook($self), 10, 'gate' ] ], sub { both( $self->verb_call( 'start', $PLAN ) ) } );
        my %facts  = ( bound_kept => $buffer->() eq $before ? 1 : 0, frozen => ( AAPP::Tests::plan_value( current($PLAN), 'Status' ) // '' ) eq '🔷 Frozen' ? 1 : 0 );
        my $start  = verb_ok( $self, 'start', $PLAN );
        my $commit = commit_target( $self, $TARGET, "v=1\n" );
        return { results => { veto => $veto, start => $start, commit => $commit }, facts => \%facts };
    }
);

# A582: P-55's done refused by a vetoing pre-done hook and by the test gate (a failing command, a dirty
# tracked file, an unset command, a timeout); each refusal leaves the plan in current.
act(
    'A582',
    ['A581'],
    sub {
        my ($self) = @_;
        my ( %results, %facts );
        my $refused = sub {
            my ( $name, $lines, $before ) = @_;
            $results{$name} = registered( $lines, sub { $before->() if $before; both( $self->verb_call( 'done', $PLAN ) ) } );
            $facts{"kept_$name"} = current($PLAN) && !archived($PLAN) ? 1 : 0;
        };
        $refused->( 'veto', rows( [ 'pre-done', veto_hook($self), 10, 'gate' ] ) );
        $refused->( 'failing', tg_lines( $self, 'echo boom-output; exit 3' ) );
        undoing( sub { $refused->( 'dirty', tg_lines( $self, 'true' ), sub { AAPP::Tests::write_text( $TARGET, "v=2\n" ) } ) },
            sub { $self->ok_cmd( 'git', 'checkout', '-q', '--', $TARGET ) } );
        $refused->( 'unset',   tg_lines( $self, '' ) );
        $refused->( 'timeout', tg_lines( $self, 'sleep 4', 1 ) );
        return { results => \%results, facts => \%facts };
    }
);

# A586: P-55 archived through the test gate with a passing command, after its refusals.
act(
    'A586',
    ['A582'],
    sub {
        my ($self) = @_;
        my $done = registered( tg_lines( $self, 'true' ), sub { both( $self->verb_call( 'done', $PLAN ) ) } );
        return { %{$done}, facts => { archived => archived($PLAN) ? 1 : 0 } };
    }
);

# A580: pre-refine, on-refine and post-refine hooks (the first two fail while .git/rf-veto or .git/rf-fail
# exists, the third copies its envelope to .git/rf-post.json) and a drafted plan with an uncommitted note.
act(
    'A580',
    [],
    sub {
        my ($self) = @_;
        my $flags = Cwd::getcwd() . '/.git';
        my $dir   = $self->{scratch};
        script( 'rf-pre.sh',  "#!/usr/bin/env bash\ncat > /dev/null\n[ ! -f \"$flags/rf-veto\" ]\n", $dir );
        script( 'rf-on.sh',   "#!/usr/bin/env bash\ncat > /dev/null\n[ ! -f \"$flags/rf-fail\" ]\n", $dir );
        script( 'rf-post.sh', "#!/usr/bin/env bash\ncat > \"$flags/rf-post.json\"\n", $dir );
        my $lines = '';
        foreach my $h ( [ 'rf-pre.sh', 'pre-refine', 'gate' ], [ 'rf-on.sh', 'on-refine', 'gate' ], [ 'rf-post.sh', 'post-refine', 'notify' ] ) {
            my $out = verb_ok( $self, 'hook-hash', "$dir/$h->[0]", $h->[1], '10', $h->[2] )->{out};
            $lines .= join( '', map {"$_\n"} grep {/^\Q$h->[1]\E\t/} split( /\n/, $out ) );
        }
        my $num   = $self->ok_cmd( 'git', 'config', 'aapp.planId' )->{out} =~ s/\s+\z//r;
        my $draft = verb_ok( $self, 'draft', 'rf-plan' );
        my ($file) = glob(".plans/current/P$num-*.md");
        AAPP::Tests::plan_change( $file, sub { return $_[0]->change_log_add( '2026-11-16', 'note one' ); } );
        return { %{$draft}, facts => { id => "P-$num", lines => $lines } };
    }
);

# Usage     : my $r = refine_with($self, $flag, sub { ... })
# Purpose   : An action's refine: the refine hooks registered and the flag set (rf-veto, rf-fail or none).
# Returns   : The refine's result, with the plans HEAD before and after as facts.
sub refine_with
{
    my ( $self, $flag ) = @_;
    my $setup = $self->action('A580');
    my $flagf = Cwd::getcwd() . "/.git/$flag";
    AAPP::Tests::write_text( $flagf, '' ) if $flag ne '';
    my $before = plans_head($self);
    my $r      = undoing( sub { registered( $setup->{facts}{lines}, sub { both( $self->verb_call( 'plan', 'commit', $setup->{facts}{id}, 'note one' ) ) } ) }, sub { unlink($flagf) if $flag ne '' } );
    return { %{$r}, facts => { id => $setup->{facts}{id}, before => $before, after => plans_head($self) } };
}

act( 'A583', ['A580'], sub { refine_with( $_[0], 'rf-veto' ) } );
act( 'A584', ['A583'], sub { refine_with( $_[0], 'rf-fail' ) } );
act(
    'A585',
    ['A584'],
    sub {
        my ($self) = @_;
        my $r = refine_with( $self, '' );
        $r->{facts}{commit} = $self->ok_cmd( 'git', '-C', '.plans', 'rev-parse', '--short', 'HEAD' )->{out} =~ s/\s+\z//r;
        $r->{facts}{post}   = AAPP::Tests::read_text('.git/rf-post.json');
        return $r;
    }
);

sub test_hook_hash_formats_registry_line
{
    my ($self) = @_;
    repo($self);
    my $file = script( 'test_script.sh', "echo \"hello\"\n" );
    undoing(
        sub {
            my $sha = AAPP::HookDispatcher::compute_file_sha256($file) =~ s/\s+\z//r;
            $self->match_or_die( $sha, qr/^[0-9a-f]{64}$/, 'compute_file_sha256 gives a 64-character hash' );
            $self->eq_or_die( $sha, sha_of($file), 'the SHA-256 of the file' );
            my $out = verb_all( $self, 'hook-hash', 'test_script.sh', 'pre-freeze', '25', 'gate' );
            $self->match_or_die( $out, qr/^pre-freeze\ttest_script\.sh\tsha256:\Q$sha\E\t25\tgate$/m, 'hook-hash prints the five-column line' );
        },
        sub { unlink($file) }
    );
    return 1;
}

sub test_gate_hook_receives_envelope_and_environment
{
    my ($self) = @_;
    repo($self);
    my $hook = pass_hook($self);
    my $r    = registered( [ [ 'pre-freeze', $hook, 10, 'gate' ] ], sub { hook_test( $self, 'pre-freeze', 'P-99' ) } );
    $self->eq_or_die( $r->{exit}, 0, 'the step proceeds' );
    $self->match_or_die( $r->{all}, qr/PASS_HOOK: event=pre-freeze mode=gate plan=P-99/, 'the event is in the environment' );
    $self->match_or_die( $r->{all}, qr/PAYLOAD: \{/,                                     'the envelope arrives on stdin' );
    dispatched( $self, $r, name => $hook, step => 'pre-freeze', called => 1, status => 'ok' );
    return 1;
}

sub test_tampered_hook_aborts
{
    my ($self) = @_;
    repo($self);
    my $hook = pass_hook($self);
    my $r    = registered(
        [ [ 'pre-freeze', $hook, 10, 'gate' ] ],
        sub {
            AAPP::Tests::write_text( $hook, AAPP::Tests::read_text($hook) . "echo \"tampered\"\n" );
            hook_test( $self, 'pre-freeze' );
        }
    );
    $self->true_or_die( $r->{exit} != 0, 'the step aborts' );
    $self->match_or_die( $r->{all}, qr/SHA256 mismatch/, 'naming the integrity violation' );
    dispatched( $self, $r, name => $hook, step => 'pre-freeze', called => 1, status => 'failed' );
    return 1;
}

sub test_gate_hook_failure_halts
{
    my ($self) = @_;
    repo($self);
    my $hook = fail_hook($self);
    my $r    = registered( [ [ 'pre-freeze', $hook, 10, 'gate' ] ], sub { hook_test( $self, 'pre-freeze' ) } );
    $self->true_or_die( $r->{exit} != 0, 'the step halts' );
    $self->match_or_die( $r->{all}, qr/Quality gate rejected transition/, "the hook's stderr is shown" );
    dispatched( $self, $r, name => $hook, step => 'pre-freeze', called => 1, status => 'veto' );
    return 1;
}

sub test_notify_hook_failure_warns
{
    my ($self) = @_;
    repo($self);
    my $hook = fail_hook($self);
    my $r    = registered( [ [ 'pre-freeze', $hook, 10, 'notify' ] ], sub { hook_test( $self, 'pre-freeze' ) } );
    $self->eq_or_die( $r->{exit}, 0, 'the step proceeds' );
    $self->match_or_die( $r->{all}, qr/Quality gate rejected transition/, 'with the warning' );
    dispatched( $self, $r, name => $hook, step => 'pre-freeze', called => 1, status => 'failed' );
    return 1;
}

sub test_exit_two_warns_in_gate_mode
{
    my ($self) = @_;
    repo($self);
    my $hook = warn_hook($self);
    my $r    = registered( [ [ 'pre-freeze', $hook, 10, 'gate' ] ], sub { hook_test( $self, 'pre-freeze' ) } );
    $self->eq_or_die( $r->{exit}, 0, 'the step proceeds' );
    $self->match_or_die( $r->{all}, qr/Advisory warning from hook/, 'with the warning' );
    dispatched( $self, $r, name => $hook, step => 'pre-freeze', called => 1, status => 'ok' );
    return 1;
}

sub test_handler_output_prints_once_encoded
{
    my ($self) = @_;
    repo($self);
    my $hook = script( 'hook_utf8.sh', "#!/bin/sh\necho \"✅ out\"\n", $self->{scratch} );
    my $call = 'exit( ( AAPP::HookDispatcher::dispatch_single_handler( "pre-done", $ARGV[0], "", 10, "gate", "local", "{}", $ARGV[1] ) )[0] )';
    my $r    = $self->run_cmd( $^X, '-CSA', "-I$self->{kit}/lib", '-MAAPP::HookDispatcher', '-e', $call, $hook, Cwd::getcwd() );
    $self->eq_or_die( $r->{exit}, 0,          'the handler passes' );
    $self->eq_or_die( $r->{out},  "✅ out\n", 'its output on a UTF-8 STDOUT is encoded once' );
    return 1;
}

sub test_watchdog_timeout
{
    my ($self) = @_;
    repo($self);
    my $slow = slow_hook($self);
    my $r    = registered( [ [ 'pre-freeze', $slow, 1, 'gate' ] ], sub { hook_test( $self, 'pre-freeze' ) } );
    $self->true_or_die( $r->{exit} != 0, 'a gate past its timeout halts' );
    $self->match_or_die( $r->{all}, qr/exceeded timeout/, 'naming the timeout' );
    dispatched( $self, $r, name => $slow, step => 'pre-freeze', called => 1, status => 'timeout' );
    $r = registered( [ [ 'pre-freeze', $slow, 1, 'notify' ] ], sub { hook_test( $self, 'pre-freeze' ) } );
    $self->eq_or_die( $r->{exit}, 0, 'a notify hook past its timeout warns' );
    $self->match_or_die( $r->{all}, qr/exceeded timeout/, 'naming the timeout' );
    dispatched( $self, $r, name => $slow, step => 'pre-freeze', called => 1, status => 'timeout' );
    return 1;
}

sub test_malformed_registry_line_refused
{
    my ($self) = @_;
    repo($self);
    my $r = registered( [ [ 'pre-freeze', warn_hook($self), 10, 'gate', 'unexpected_6th_field' ] ], sub { hook_test( $self, 'pre-freeze' ) } );
    $self->true_or_die( $r->{exit} != 0, 'the line is refused' );
    $self->match_or_die( $r->{all}, qr/unexpected 6th field/, 'naming the sixth field' );
    dispatched( $self, $r, name => 'registry', step => 'pre-freeze', called => 0, status => 'failed' );
    return 1;
}

sub test_local_config_hooks
{
    my ($self) = @_;
    repo($self);
    my $hook = fail_hook($self);
    registered(
        "\n",
        sub {
            undoing(
                sub {
                    $self->ok_cmd( 'git', 'config', '--add', 'aapp.hook.post-done', $hook );
                    my $r = hook_test( $self, 'post-done' );
                    $self->eq_or_die( $r->{exit}, 0, 'a local hook cannot gate' );
                    $self->match_or_die( $r->{all}, qr/Quality gate rejected transition/, 'but runs, in notify mode' );
                    $self->ok_cmd( 'git', 'config', 'aapp.allowLocalHooks', 'false' );
                    $self->true_or_die( hook_test( $self, 'post-done' )->{all} !~ /Quality gate rejected transition/, 'aapp.allowLocalHooks false turns them off' );
                },
                sub { $self->run_cmd( 'git', 'config', '--unset-all', $_ ) for qw(aapp.hook.post-done aapp.allowLocalHooks) }
            );
        }
    );
    return 1;
}

sub test_hooks_inspector_audits_hashes
{
    my ($self) = @_;
    repo($self);
    my $out = registered( [ [ 'pre-freeze', pass_hook($self), 10, 'gate' ] ], sub { verb_all( $self, 'hooks' ) } );
    $self->match_or_die( $out, qr/pre-freeze/, 'the hook is listed' );
    $self->match_or_die( $out, qr/VALID/,      'with its hash check' );
    return 1;
}

sub test_plugins_inspector_discovers_plugins
{
    my ($self) = @_;
    repo($self);
    my $out = installed( [ tools() ], sub { verb_all( $self, 'plugins' ) } );
    $self->match_or_die( $out, qr/tool-bin/, 'the extensionless plugin' );
    $self->match_or_die( $out, qr/tool-pl/,  'the Perl plugin' );
    return 1;
}

sub test_action_plugin_fallthrough
{
    my ($self) = @_;
    my $root = repo($self);
    installed(
        [ tools() ],
        sub {
            $self->match_or_die( plugin_all( $self, 'tool-bin', 'foo', 'bar' ), qr/EXEC_TOOL_BIN: args=foo bar root=\Q$root\E/, 'aapp <plugin> runs it with AAPP_REPO_ROOT' );
            my $help = verb_all( $self, 'help', 'tool-bin' );
            $self->match_or_die( $help, qr/Usage: aapp tool-bin \[options\]/,             'aapp help <plugin> shows its help' );
            $self->match_or_die( $help, qr/Full skill documentation: aapp help tool-bin full/, 'and points to the full text' );
            $self->match_or_die( plugin_all( $self, 'tool-bin', 'help' ), qr/Usage: aapp tool-bin \[options\]/, 'aapp <plugin> help shows its help' );
            $self->match_or_die( verb_all( $self, 'help', 'tool-bin', 'full' ), qr/Full documentation for tool-bin/, 'help <plugin> full shows SKILL.md' );
            $self->match_or_die( plugin_all( $self, 'tool-pl', 'alpha', 'beta' ), qr/EXEC_TOOL_PL: args=alpha beta/, 'a plugin in another language runs' );
        }
    );
    return 1;
}

sub test_sample_plugins_never_run
{
    my ($self) = @_;
    repo($self);
    my $dir = Cwd::getcwd() . '/.agents/skills/sample-tool';
    installed(
        [$dir],
        sub {
            File::Path::make_path($dir);
            script( 'run.sample', "#!/bin/sh\necho \"SAMPLE_TOOL_SHOULD_NOT_RUN\"\n", $dir );
            $self->eq_or_die( AAPP::HookDispatcher::resolve_plugin_entrypoint( $dir, 'sample-tool' ) // '', '', 'run.sample is no entry point' );
            my $out = plugin_all( $self, 'sample-tool' );
            $self->true_or_die( $out !~ /SAMPLE_TOOL_SHOULD_NOT_RUN/, 'the sample does not run', $out );
            $self->match_or_die( $out, qr/Unknown command/, 'aapp refuses it' );
        }
    );
    return 1;
}

sub test_inspectors_show_samples
{
    my ($self) = @_;
    repo($self);
    my $hooks = registered( join( "\t", 'pre-freeze', 'examples/hooks/fallback-ratchet.sh.sample', 'sha256:' . ( '0' x 64 ), '10', 'gate' ) . "\n", sub { verb_all( $self, 'hooks' ) } );
    $self->match_or_die( $hooks, qr/INERT SAMPLE/,                    'a registered sample is marked inert' );
    $self->match_or_die( $hooks, qr/Hook Samples|Reference Samples/, 'aapp hooks shows the samples available' );
    my $plugins = verb_all( $self, 'plugins' );
    $self->match_or_die( $plugins, qr/Kit Plugins/, 'aapp plugins shows the extension points' );
    $self->match_or_die( $plugins, qr/aapp-planid/, 'and the plugins available' );
    return 1;
}

sub test_plugin_registry_listing
{
    my ($self) = @_;
    repo($self);
    my @names = map { ( split(/\t/) )[0] } grep { !/^#/ && /\S/ } split( /\n/, AAPP::Tests::read_text("$self->{kit}/lib/plugins.tsv") );
    my $out   = installed(
        ['.agents/skills/aapp-deploy'],
        sub {
            File::Path::make_path('.agents/skills/aapp-deploy');
            script( 'run', "#!/bin/sh\necho deploy\n", Cwd::getcwd() . '/.agents/skills/aapp-deploy' );
            verb_all( $self, 'plugins' );
        }
    );
    my @lines = split( /\n/, $out );
    my ($kit_n)   = grep { $lines[$_] =~ /Kit Plugins/ } 0 .. $#lines;
    my ($delim_n) = grep { $lines[$_] eq $DELIM } 0 .. $#lines;
    my ($your_n)  = grep { $lines[$_] =~ /Your Plugins/ } 0 .. $#lines;
    $self->true_or_die( defined $kit_n && defined $delim_n && defined $your_n && $kit_n < $delim_n && $delim_n < $your_n
            && $lines[ $delim_n - 1 ] eq '' && $lines[ $delim_n + 1 ] eq '',
        'Kit Plugins, a blank line, the delimiter, a blank line, Your Plugins', $out );
    my $kit_part  = join( "\n", @lines[ 0 .. $delim_n ] );
    my $your_part = join( "\n", @lines[ $delim_n .. $#lines ] );
    foreach my $name (@names) {
        $self->true_or_die( index( $kit_part, "• $name " ) >= 0, "$name is listed under Kit Plugins", $out );
        $self->true_or_die( index( $your_part, "• $name " ) < 0, "$name is not listed under Your Plugins", $out );
    }
    my ($review) = grep { index( $_, '• aapp-adversarial-review ' ) >= 0 } split( /\n/, $kit_part );
    $self->match_or_die( $review // '', qr/RESERVED \(planned, P-15\)/, 'a planned row is RESERVED' );
    $self->match_or_die( $your_part, qr/aapp-deploy uses the reserved aapp- prefix/, 'an unregistered aapp-* plugin is warned about' );
    $self->eq_or_die( scalar( () = $out =~ /uses the reserved aapp- prefix/g ), 1, 'kit skills without an entry point are not' );

    my $early = installed(
        ['.agents/skills/aapp-adversarial-review'],
        sub {
            File::Path::make_path('.agents/skills/aapp-adversarial-review');
            script( 'run', "#!/bin/sh\nexit 0\n", Cwd::getcwd() . '/.agents/skills/aapp-adversarial-review' );
            verb_all( $self, 'plugins' );
        }
    );
    ($review) = grep { index( $_, '• aapp-adversarial-review ' ) >= 0 } split( /\n/, $early );
    $self->match_or_die( $review // '', qr/ACTIVE.*reserved for P-15/, 'a reserved name installed early shows its state' );

    my $empty_out = verb_all( $self, 'plugins' );
    $self->true_or_die( grep( { $_ eq $DELIM } split( /\n/, $empty_out ) ) && $empty_out =~ /No plugins of your own installed/,
        'with no plugins of your own: the delimiter and the empty note', $empty_out );

    my $clone = "$self->{scratch}/kit-no-registry";
    File::Path::make_path($clone);
    File::Copy::copy( "$self->{kit}/aapp", "$clone/aapp" ) or die "cannot copy aapp: $!\n";
    chmod( 0755, "$clone/aapp" ) or die "cannot chmod the clone's aapp: $!\n";
    AAPP::Tests::copy_tree( "$self->{kit}/$_", "$clone/$_" ) for qw(lib templates examples);
    unlink("$clone/lib/plugins.tsv") or die "cannot remove the registry: $!\n";
    my $r = both( $self->run_cmd( "$clone/aapp", 'plugins' ) );
    $self->true_or_die( $r->{exit} != 0, 'a missing plugins.tsv fails closed' );
    $self->match_or_die( $r->{all}, qr/plugins\.tsv/, 'naming the file' );
    return 1;
}

sub test_event_envelope
{
    my ($self) = @_;
    my $repo = "$self->{scratch}/envelope-repo";
    File::Path::make_path($repo);
    $self->ok_cmd( 'git', 'init', '-q', $repo );
    $self->ok_cmd( 'git', '-C', $repo, 'remote', 'add', 'origin', 'https://bot:s3cret@example.com/acme/app.git' );
    local $ENV{REPO_ROOT} = $repo;
    my $envelope = sub {
        my @args = @_;
        return $self->in_dir( $repo, sub { AAPP::HookDispatcher::build_event_envelope(@args) } );
    };
    my $e = $envelope->( 'issue.close', '{"id": "#7"}' );
    my ( $rc1, $d1 ) = AAPP::JSON::decode($e);
    $self->true_or_die( $rc1 && ref($d1) eq 'HASH', 'the envelope decodes as valid JSON', $e );
    $self->eq_or_die( $d1->{version}, '1.0', 'the protocol version' );
    $self->eq_or_die( $d1->{event}, 'issue.close', 'the event name' );
    $self->eq_or_die( $d1->{actor}, 'developer', 'the default actor' );
    $self->eq_or_die( $d1->{repository}{remote}{name}, 'origin', 'the remote name' );
    $self->eq_or_die( $d1->{repository}{remote}{url}, 'https://example.com/acme/app.git', 'the remote without credentials' );
    $self->true_or_die( index( $e, 's3cret' ) < 0, 'no secret' );
    $self->eq_or_die( $d1->{data}{id}, '#7', 'the data as given' );
    $self->true_or_die( ref($d1->{extra}) eq 'HASH' && !keys %{$d1->{extra}}, 'the reserved extra' );

    $self->ok_cmd( 'git', '-C', $repo, 'remote', 'remove', 'origin' );
    AAPP::Config::reset();    # the settings as a new process reads them
    $e = $envelope->('post-done');
    my ( $rc2, $d2 ) = AAPP::JSON::decode($e);
    $self->true_or_die( $rc2 && ref($d2) eq 'HASH', 'the envelope decodes as valid JSON without remote', $e );
    $self->true_or_die( !defined $d2->{repository}{remote}, 'no remote is null' );
    $self->true_or_die( ref($d2->{data}) eq 'HASH' && !keys %{$d2->{data}}, 'empty data is {}' );
    return 1;
}

sub test_pre_hooks_abort_with_no_change
{
    my ($self) = @_;
    repo($self);
    my $veto = veto_hook($self);
    my $plan = '.plans/current/P90-pre-gate.md';
    my $base = plans_head($self);
    undoing(
        sub {
            AAPP::Tests::plan_write(
                $plan,
                AAPP::Tests::plan_fixture(
                    '🗺️ Plan P-90: Pre Gate Test',
                    [ 'Plan ID' => 'P-90', Status => '🟣 Under Review', Commits => 'none', Changelog => 'Added: pre gate test' ],
                    [ 'Technical Blueprint',  'Design details.' ],
                    [ 'Implementation Steps', '- [ ] Step 1' ],
                    [ 'Blast Radius', $AAPP::Doc::Plan::TARGETS_HEADING, AAPP::Doc::Plan::target_render( { path => 'main.py' } ) ],
                    [ 'Open Questions', '* [x] Question 1 resolved' ],
                    ['Change Log']
                )
            );
            $self->ok_cmd( 'git', '-C', '.plans', 'add', 'current/P90-pre-gate.md' );
            $self->ok_cmd( 'git', '-C', '.plans', 'commit', '-qm', 'add P-90' );
            my $before = plans_head($self);
            my $r      = registered( [ [ 'pre-freeze', $veto, 10, 'gate' ] ], sub { $self->verb_call( 'freeze', 'P-90' ) } );
            $self->true_or_die( $r->{exit} != 0, 'pre-freeze stops the freeze' );
            $self->eq_or_die( plans_head($self), $before, 'no plans commit' );
            $self->eq_or_die( AAPP::Tests::plan_value( $plan, 'Status' ), '🟣 Under Review', 'the plan is unchanged' );
        },
        sub { $self->ok_cmd( 'git', '-C', '.plans', 'reset', '-q', '--hard', $base ) }
    );

    my $started = $self->action('A581');
    $self->true_or_die( $started->{results}{veto}{exit} != 0, 'pre-start stops the start' );
    $self->true_or_die( $started->{facts}{bound_kept}, 'no plan is bound' );
    $self->true_or_die( $started->{facts}{frozen},     'the plan stays frozen' );

    my $refused = $self->action('A582');
    $self->true_or_die( $refused->{results}{veto}{exit} != 0, 'pre-done stops done' );
    $self->true_or_die( $refused->{facts}{kept_veto}, 'nothing is archived' );

    my $kept = AAPP::Tests::read_text($REGISTRY);
    my $sync = undoing(
        sub {
            AAPP::Tests::write_text( $REGISTRY, rows( [ 'pre-sync', $veto, 10, 'gate' ] ) );
            agents_commit( $self, 'register pre-sync' );
            both( $self->verb_call( 'sync', 'origin' ) );
        },
        sub { AAPP::Tests::write_text( $REGISTRY, $kept ); agents_commit( $self, 'unregister pre-sync' ) }
    );
    $self->true_or_die( $sync->{exit} != 0, 'pre-sync stops the sync' );
    $self->match_or_die( $sync->{all}, qr/pre-sync/, 'naming the hook' );
    return 1;
}

sub test_pre_done_test_gate_sample
{
    my ($self) = @_;
    repo($self);
    my $refused = $self->action('A582');
    my $case    = sub {
        my ( $name, $label ) = @_;
        my $r = $refused->{results}{$name};
        my $all = $r->{out} . $r->{err};
        $self->true_or_die( $r->{exit} != 0 && $refused->{facts}{"kept_$name"}, $label, $all );
        return $all;
    };
    my $all = $case->( 'failing', 'a failing command refuses' );
    $self->match_or_die( $all, qr/boom-output/, 'with the output tail' );
    $self->match_or_die( $all, qr/exit 3/,      'and the status' );
    $self->match_or_die( $case->( 'dirty', 'a dirty tracked file refuses' ), qr/uncommitted/i, 'naming it' );
    $self->match_or_die( $case->( 'unset', 'an unset command refuses' ),     qr/TEST_CMD/,     'with the instruction' );
    $case->( 'timeout', 'a timeout refuses' );

    my $done = $self->action('A586');
    $all = $done->{out} . $done->{err};
    $self->true_or_die( $done->{exit} == 0 && $done->{facts}{archived}, 'a passing command lets done archive', $all );
    $self->match_or_die( $all, qr/tests green/, 'saying so' );
    return 1;
}

sub test_pre_refine_gate_vetoes_the_refine
{
    my ($self) = @_;
    repo($self);
    my $r = $self->action('A583');
    $self->true_or_die( $r->{exit} != 0, 'the refine is stopped' );
    $self->eq_or_die( $r->{facts}{after}, $r->{facts}{before}, 'nothing is committed' );
    $self->match_or_die( $r->{out} . $r->{err}, qr/pre-refine/, 'naming the hook' );
    return 1;
}

sub test_on_refine_failure_commits_nothing
{
    my ($self) = @_;
    repo($self);
    my $r = $self->action('A584');
    $self->true_or_die( $r->{exit} != 0, 'the refine fails' );
    $self->eq_or_die( $r->{facts}{after}, $r->{facts}{before}, 'nothing is committed' );
    $self->match_or_die( $r->{out} . $r->{err}, qr/on-refine/, 'naming the handler' );
    return 1;
}

sub test_post_refine_receives_kind_and_commit
{
    my ($self) = @_;
    repo($self);
    my $r = $self->action('A585');
    $self->eq_or_die( $r->{exit}, 0, 'the refine commits' );
    my ( $id, $sha, $pj ) = @{ $r->{facts} }{qw(id commit post)};
    $self->true_or_die( AAPP::Tests::json_holds( $pj, qq{"plan_id": "$id"} ), 'the plan id', $pj );
    $self->true_or_die( AAPP::Tests::json_holds( $pj, '"kind": "message"' ),  'the kind',    $pj );
    $self->true_or_die( AAPP::Tests::json_holds( $pj, qq{"commit": "$sha"} ), 'the commit',  $pj );
    $self->true_or_die( index( $pj, '"note one"' ) >= 0,         'the notes',   $pj );
    return 1;
}

sub test_event_logger_sample
{
    my ($self) = @_;
    repo($self);
    File::Path::make_path('.agents/hooks');
    File::Copy::copy( "$self->{kit}/examples/hooks/event-logger.sample", '.agents/hooks/event-logger' ) or die "cannot copy the logger: $!\n";
    chmod( 0755, '.agents/hooks/event-logger' ) or die "cannot chmod the logger: $!\n";
    my ($line) = grep {/^post-freeze\t/} split( /\n/, verb_ok( $self, 'hook-hash', '.agents/hooks/event-logger', 'post-freeze', '10', 'notify' )->{out} );
    $self->match_or_die( $line // '', qr/^post-freeze\s+\.agents\/hooks\/event-logger\s+sha256:[0-9a-f]{64}\s+10\s+notify$/, 'the registration line' );
    my $log = $self->ok_cmd( 'git', 'rev-parse', '--git-path', 'aapp_events.jsonl' )->{out} =~ s/\s+\z//r;
    my $custom = Cwd::getcwd() . '/.git/custom_events.jsonl';
    registered(
        "$line\n",
        sub {
            undoing(
                sub {
                    unlink($log);
                    $self->run_cmd( 'git', 'config', '--unset', 'aapp.logFile' );
                    hook_test( $self, 'post-freeze', 'P-999' );
                    my @lines = split( /\n/, AAPP::Tests::read_text($log) );
                    $self->eq_or_die( scalar(@lines), 1, 'one line in the git dir by default' );
                    my ( $rc, $event ) = AAPP::JSON::decode( $lines[0] // '' );
                    $self->eq_or_die( ref($event) eq 'HASH' ? $event->{event} // '' : '', 'post-freeze', 'a JSON line naming the event' );
                    $self->true_or_die( AAPP::Tests::json_holds( $lines[0], '"plan_id": "P-999"' ), 'and the plan', $lines[0] // '' );
                    $self->ok_cmd( 'git', 'config', 'aapp.logFile', $custom );
                    hook_test( $self, 'post-freeze', 'P-888' );
                    $self->true_or_die( AAPP::Tests::json_holds( AAPP::Tests::read_text($custom), '"plan_id": "P-888"' ), 'aapp.logFile names the destination' );
                },
                sub { $self->run_cmd( 'git', 'config', 'aapp.logFile', 'aapp.log' ); unlink( '.agents/hooks/event-logger', $custom ) }
            );
        }
    );
    return 1;
}

AAPP::Tests::run_file(__FILE__) unless caller;

1;
