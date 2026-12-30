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

our $DELIM = '==========================';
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
    return join( '', map { AAPP::Tests::registry_line( @{$_} ) } @rows );
}

# Usage     : my $value = registered($text, sub { ... })
# Purpose   : Runs the code with the registry holding the text (or the rows given as array refs), then
#             puts the registry back as it was.
# Returns   : What the code returns.
sub registered
{
    my ( $lines, $code ) = @_;
    my $text = ref($lines) eq 'ARRAY' ? rows( @{$lines} ) : $lines;
    my $kept = AAPP::Tests::registry_text();
    AAPP::Tests::write_registry($text);
    return undoing( $code, sub { AAPP::Tests::write_registry($kept) } );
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
# Purpose   : Runs aapp hooks test.
# Returns   : The call result, with 'all'.
sub hook_test { my ( $self, @args ) = @_; return both( $self->verb_call( 'hooks', 'test', @args ) ); }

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
# Purpose   : The hook.dispatch event of a hooks test call, with the data wanted.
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
    return rows( [ 'pre-done', script( 'test-gate.sh', $sample, $self->{scratch} ), $timeout // 20, 'gate' ] );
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
        AAPP::Tests::tasks_ticked($PLAN);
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

# A580: pre-refine, on-refine and post-refine hooks (the first two copy their envelope to .git/rf-pre.json
# and .git/rf-on.json and fail while .git/rf-veto or .git/rf-fail exists, the third copies its envelope to
# .git/rf-post.json) and a drafted plan with an uncommitted note.
act(
    'A580',
    [],
    sub {
        my ($self) = @_;
        my $flags = Cwd::getcwd() . '/.git';
        my $dir   = $self->{scratch};
        script( 'rf-pre.sh',  "#!/usr/bin/env bash\ncat > \"$flags/rf-pre.json\"\n[ ! -f \"$flags/rf-veto\" ]\n", $dir );
        script( 'rf-on.sh',   "#!/usr/bin/env bash\ncat > \"$flags/rf-on.json\"\n[ ! -f \"$flags/rf-fail\" ]\n", $dir );
        script( 'rf-post.sh', "#!/usr/bin/env bash\ncat > \"$flags/rf-post.json\"\n", $dir );
        my $lines = rows( [ 'pre-refine', "$dir/rf-pre.sh", 10, 'gate' ], [ 'on-refine', "$dir/rf-on.sh", 10, 'gate' ], [ 'post-refine', "$dir/rf-post.sh", 10, 'notify' ] );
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

# Usage     : my $r = draft_with($self, $lines, $flag, $slug)
# Purpose   : A draft with the hook lines registered and the flag set (rf-veto, rf-fail or none); the
#             envelopes the A580 handlers kept are cleared first.
# Returns   : The draft's result, with the plans HEAD before and after, the drafted file (or '') and the
#             envelopes as facts.
sub draft_with
{
    my ( $self, $lines, $flag, $slug ) = @_;
    my $flagf = Cwd::getcwd() . "/.git/$flag";
    unlink( map {".git/rf-$_.json"} qw(pre on post) );
    AAPP::Tests::write_text( $flagf, '' ) if $flag ne '';
    my $before = plans_head($self);
    my $r      = undoing( sub { registered( $lines, sub { both( $self->verb_call( 'draft', $slug ) ) } ) }, sub { unlink($flagf) if $flag ne '' } );
    my ($file) = glob(".plans/current/P*-$slug.md");
    my %env    = map { ( $_ => AAPP::Tests::read_text(".git/rf-$_.json") ) } qw(pre on post);
    return { %{$r}, facts => { before => $before, after => plans_head($self), file => $file // '', %env } };
}

# A587: a draft vetoed by pre-refine.
act( 'A587', ['A585'], sub { draft_with( $_[0], $_[0]->action('A580')->{facts}{lines}, 'rf-veto', 'rf-vetoed' ) } );

# A588: a draft through the three refine hooks; the commit it made.
act(
    'A588',
    ['A587'],
    sub {
        my ($self) = @_;
        my $r = draft_with( $self, $self->action('A580')->{facts}{lines}, '', 'rf-drafted' );
        $r->{facts}{commit} = $self->ok_cmd( 'git', '-C', '.plans', 'rev-parse', '--short', 'HEAD' )->{out} =~ s/\s+\z//r;
        return $r;
    }
);

# A589: a draft whose on-refine handler (an aapp process) adds a Change Log line to the new plan.
act(
    'A589',
    ['A588'],
    sub {
        my ($self) = @_;
        my $code = 'my $in = do { local $/; <STDIN> }; my ($f) = $in =~ /"files"\s*:\s*\[\s*"([^"]+)"/ or exit 2;'
            . ' ( AAPP::Plan::plan_edit( AAPP::State::plans_root() . "/$f", sub { $_[0]->change_log_add( "2026-11-22", "shaped by on-refine" ) } ) )[0] == RETURN_OK or exit 3;';
        my $path  = script( 'rf-shape.sh', "#!/bin/sh\n" . child_line( $self, $code ) . "\n", $self->{scratch} );
        my $r     = draft_with( $self, rows( [ 'on-refine', $path, 30, 'gate' ] ), '', 'rf-shaped' );
        my $rel   = $r->{facts}{file} =~ s{^\.plans/}{}r;
        $r->{facts}{committed} = $rel ne '' ? $self->run_cmd( 'git', '-C', '.plans', 'show', "HEAD:$rel" )->{out} : '';
        $r->{facts}{dirty}     = $rel ne '' ? $self->run_cmd( 'git', '-C', '.plans', 'status', '--porcelain', '--', $rel )->{out} : '';
        return $r;
    }
);

sub test_post_amend_in_catalog
{
    my ($self) = @_;
    repo($self);
    require AAPP::Hook;
    $self->true_or_die( ( grep { $_ eq 'post-amend' } AAPP::Hook::events() ) ? 1 : 0, 'post-amend is a lifecycle event' );
    my $catalog = verb_all( $self, 'hooks', 'events' );
    $self->match_or_die( $catalog, qr/post-amend/, 'the catalog lists post-amend' );
    return 1;
}

sub test_group_noun_events_in_catalog
{
    my ($self) = @_;
    repo($self);
    require AAPP::Hook;
    my $catalog = verb_all( $self, 'hooks', 'events' );
    foreach my $event (qw(pre-group post-group)) {
        $self->true_or_die( ( grep { $_ eq $event } AAPP::Hook::events() ) ? 1 : 0, "$event is a lifecycle event" );
        $self->match_or_die( $catalog, qr/\Q$event\E/, "the catalog lists $event" );
    }
    return 1;
}

sub test_file_hash
{
    my ($self) = @_;
    my $file = script( 'test_script.sh', "echo \"hello\"\n", $self->{scratch} );
    my $sha  = AAPP::HookDispatcher::compute_file_sha256($file);
    $self->match_or_die( $sha, qr/\A[0-9a-f]{64}\z/, 'compute_file_sha256 gives a 64-character hash' );
    $self->eq_or_die( $sha, sha_of($file), 'the SHA-256 of the file' );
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
    dispatched( $self, $r, name => $hook, step => 'pre-freeze', called => 0, status => 'failed', skip_reason => 'sha_mismatch' );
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
    my $call = 'exit( ( AAPP::HookDispatcher::dispatch_single_handler( "pre-done", { path => $ARGV[0], hash => $ARGV[2], timeout => 10, mode => "gate" }, "{}", $ARGV[1] ) )[0] )';
    my $r    = $self->run_cmd( $^X, '-CSA', "-I$self->{kit}/lib", '-MAAPP::Hook', '-e', $call, $hook, Cwd::getcwd(), sha_of($hook) );
    $self->eq_or_die( $r->{exit}, 0,          'the handler passes' );
    $self->eq_or_die( $r->{out},  "✅ out\n", 'its output on a UTF-8 STDOUT is encoded once' );
    return 1;
}

sub test_handler_text_is_utf8_both_ways
{
    my ($self) = @_;
    repo($self);
    my $hook = script( 'echo.sh', "#!/bin/sh\ncat > got\nprintf '%s' \"\$V\" >> got\ncat got\n" );
    my $r    = $self->lib_call( 'hook_dispatcher', 'execute_with_watchdog', 5, $hook, [], 'é →', { V => 'ü' } );
    $self->eq_or_die( AAPP::Tests::read_text('got') . "|$r->{ret}[1]", 'é →ü|é →ü', 'stdin, environment and answer' );
    $r = $self->lib_call( { env => { AAPP_ACTOR => "Jos\303\251" } }, 'hook_dispatcher', 'build_event_envelope', 'x', '{}' );
    $self->match_or_die( $r->{ret}[0], qr/"actor": "José"/, 'the actor, read from the environment' );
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

sub test_local_hooks
{
    my ($self) = @_;
    repo($self);
    my ( $own, $team ) = ( fail_hook($self), pass_hook($self) );
    registered(
        [ [ 'pre-freeze', $own, 10, 'local' ], [ 'pre-freeze', $team, 10, 'gate' ] ],
        sub {
            my $r = hook_test( $self, 'pre-freeze' );
            $self->eq_or_die( $r->{exit}, 0, "a local hook's failure stops nothing", $r->{all} );
            $self->match_or_die( $r->{all}, qr/Quality gate rejected transition/, 'but it runs' );
            $self->match_or_die( $r->{all}, qr/PASS_HOOK/, "and the team's hook after it" );
            undoing(
                sub {
                    $self->ok_cmd( 'git', 'config', 'aapp.allowLocalHooks', 'false' );
                    $r = hook_test( $self, 'pre-freeze' );
                    $self->true_or_die( $r->{exit} == 0 && $r->{all} !~ /Quality gate/ && $r->{all} =~ /PASS_HOOK/, "with aapp.allowLocalHooks false only the team's hook runs", $r->{all} );
                    dispatched( $self, $r, name => $own, called => 0, skip_reason => 'local_disabled' );
                    $self->match_or_die( verb_all( $self, 'hooks', 'list' ), qr/Hooks of mode 'local' do not run/, 'and the list says so' );
                },
                sub { $self->run_cmd( 'git', 'config', '--unset-all', 'aapp.allowLocalHooks' ) }
            );
            AAPP::Tests::write_text( $own, AAPP::Tests::read_text($own) . "# changed\n" );
            $r = hook_test( $self, 'pre-freeze' );
            $self->true_or_die( $r->{exit} == 0 && $r->{all} !~ /Quality gate/, 'a changed one does not run and stops nothing', $r->{all} );
            $self->match_or_die( $r->{all}, qr/aapp hooks add \Q$own\E event pre-freeze local/, 'the warning names the command' );
            unlink($own);
            $r = hook_test( $self, 'pre-freeze' );
            $self->true_or_die( $r->{exit} == 0 && $r->{all} =~ /is missing or not executable/, 'nor does a missing one', $r->{all} );
        }
    );
    return 1;
}

# Usage     : with_team($text, sub { ... })
# Purpose   : Runs the code with the team's registry holding the text, then puts it back.
# Returns   : What the code returns.
sub with_team
{
    my ( $text, $code ) = @_;
    my $file = $AAPP::Hook::TEAM_REGISTRY;
    my $kept = -f $file ? AAPP::Tests::read_text($file) : undef;
    File::Path::make_path('.agents/hooks');
    AAPP::Tests::write_text( $file, $text );
    return undoing( $code, sub { defined $kept ? AAPP::Tests::write_text( $file, $kept ) : unlink($file) } );
}

sub test_team_hook_not_registered
{
    my ($self) = @_;
    repo($self);
    require AAPP::Hook;
    my $hook = pass_hook($self);
    foreach my $event (qw(pre-freeze on-start)) {
        my $r = with_team( rows( [ $event, $hook, 10, 'gate' ] ), sub { registered( '', sub { hook_test( $self, $event ) } ) } );
        $self->true_or_die( $r->{exit} != 0 && $r->{all} !~ /PASS_HOOK/, "$event: the step refuses and the hook does not run", $r->{all} );
        $self->match_or_die( $r->{all}, qr/\Q$hook\E.* is not registered on this machine\. Run: aapp hooks add$/m, 'naming the command' );
        dispatched( $self, $r, name => $hook, step => $event, called => 0, skip_reason => 'not_registered' );
        $r = with_team( rows( [ $event, $hook, 10, 'gate' ] ), sub { registered( [ [ $event, $hook, 10, 'local' ] ], sub { hook_test( $self, $event ) } ) } );
        $self->true_or_die( $r->{exit} != 0, "$event: a local line does not stand for the team's hook", $r->{all} );
    }
    my $r = with_team( rows( [ 'post-done', $hook, 10, 'notify' ] ), sub { registered( '', sub { hook_test( $self, 'post-done' ) } ) } );
    $self->true_or_die( $r->{exit} == 0 && $r->{all} =~ /is not registered on this machine/ && $r->{all} !~ /PASS_HOOK/, 'a post-* event warns', $r->{all} );
    $r = with_team( '', sub { registered( [ [ 'pre-freeze', $hook, 10, 'gate' ] ], sub { hook_test( $self, 'pre-freeze' ) } ) } );
    $self->match_or_die( $r->{all}, qr/PASS_HOOK/, "a registered hook the team's registry lacks runs" );
    $r = with_team( rows( [ 'pre-freeze', $hook, 10, 'gate' ] ), sub { registered( [ [ 'pre-freeze', $hook, 20, 'notify' ] ], sub { hook_test( $self, 'pre-freeze' ) } ) } );
    $self->match_or_die( $r->{all}, qr/PASS_HOOK: event=pre-freeze mode=notify/, 'one with another mode runs as registered here' );
    return 1;
}

sub test_registry_place
{
    my ($self) = @_;
    my $top   = "$self->{scratch}/place.$$";
    my $place = sub { my ($dir) = @_; return AAPP::Tests::registry_place($dir); };
    foreach my $dir ( "$top/a/app", "$top/b/app" ) {
        File::Path::make_path($dir);
        $self->in_dir( $dir, sub { $self->init_repo(); $self->ok_cmd( 'git', 'commit', '-q', '--allow-empty', '-m', 'one' ); } );
    }
    $self->ok_cmd( 'git', '-C', "$top/a/app", 'worktree', 'add', '-q', "$top/linked" );
    local $ENV{AAPP_USER_CONF_DIR} = "$top/user";
    local $ENV{AAPP_SYS_CONF_DIR}  = "$top/etc";
    my $home = $place->("$top/a/app");
    $self->match_or_die( $home, qr{\A\Q$top\E/user/hooks/app\.[0-9a-f]{12}\.tsv\z}, "a home install: the user's settings folder" );
    $self->eq_or_die( $place->("$top/linked"), $home, 'the same from a linked worktree' );
    $self->true_or_die( $place->("$top/b/app") ne $home, 'two projects of one name differ' );
    local $ENV{AAPP_SYSTEM_PREFIX} = "$top/usr";
    File::Path::make_path("$top/usr/share/aapp-kit/lib/AAPP");
    AAPP::Tests::write_text( "$top/usr/share/aapp-kit/lib/AAPP/JSON.pm", "1;\n" );
    $self->eq_or_die( $place->("$top/a/app"), $home =~ s{/user/}{/etc/}r, "a system kit is there: the system's settings folder, whichever aapp runs" );
    return 1;
}

sub test_registry_readers
{
    my ($self) = @_;
    repo($self);
    require AAPP::Sync;
    require AAPP::Plan;
    my $hook = pass_hook($self);
    my $sees = sub { return ( AAPP::Sync::on_sync_handler( Cwd::getcwd() ) // '' ) . '|' . AAPP::Plan::ig_hook_registered(); };
    $self->eq_or_die( registered( '', $sees ), '|0', 'no handler registered' );
    $self->eq_or_die( registered( [ [ 'on-sync', $hook, 10, 'gate' ], [ 'on-integrate', $hook, 10, 'gate' ] ], $sees ), "$hook|1", 'sync and done find theirs' );
    my $r = registered( "pre-freeze\t$hook\t\t10\tgate\n", sub { hook_test( $self, 'pre-freeze' ) } );
    $self->true_or_die( $r->{exit} != 0 && $r->{all} =~ /no SHA-256 hash/ && $r->{all} !~ /PASS_HOOK/, 'a line without a hash is refused', $r->{all} );
    return 1;
}

sub test_hooks_inspector_audits_hashes
{
    my ($self) = @_;
    repo($self);
    my $out = registered( [ [ 'pre-freeze', pass_hook($self), 10, 'gate' ] ], sub { verb_all( $self, 'hooks', 'list' ) } );
    $self->match_or_die( $out, qr/pre-freeze/, 'the hook is listed' );
    $self->match_or_die( $out, qr/VALID/,      'with its hash check' );
    return 1;
}

sub test_plugins_inspector_discovers_plugins
{
    my ($self) = @_;
    repo($self);
    my $out = installed( [ tools() ], sub { verb_all( $self, 'plugins', 'list' ) } );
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
    my $hooks = registered( join( "\t", 'pre-freeze', 'examples/hooks/fallback-ratchet.sh.sample', 'sha256:' . ( '0' x 64 ), '10', 'gate' ) . "\n", sub { verb_all( $self, 'hooks', 'list' ) } );
    $self->match_or_die( $hooks, qr/INERT SAMPLE/,                    'a registered sample is marked inert' );
    $self->match_or_die( $hooks, qr/Hook Samples|Reference Samples/, 'aapp hooks list shows the samples available' );
    my $plugins = verb_all( $self, 'plugins', 'list' );
    $self->match_or_die( $plugins, qr/Kit Plugins/, 'aapp plugins list shows the extension points' );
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
            verb_all( $self, 'plugins', 'list' );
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
            verb_all( $self, 'plugins', 'list' );
        }
    );
    ($review) = grep { index( $_, '• aapp-adversarial-review ' ) >= 0 } split( /\n/, $early );
    $self->match_or_die( $review // '', qr/ACTIVE.*reserved for P-15/, 'a reserved name installed early shows its state' );

    my $empty_out = verb_all( $self, 'plugins', 'list' );
    $self->true_or_die( grep( { $_ eq $DELIM } split( /\n/, $empty_out ) ) && $empty_out =~ /No plugins of your own installed/,
        'with no plugins of your own: the delimiter and the empty note', $empty_out );

    my $clone = "$self->{scratch}/kit-no-registry";
    File::Path::make_path($clone);
    File::Copy::copy( "$self->{kit}/aapp", "$clone/aapp" ) or die "cannot copy aapp: $!\n";
    chmod( 0755, "$clone/aapp" ) or die "cannot chmod the clone's aapp: $!\n";
    AAPP::Tests::copy_tree( "$self->{kit}/$_", "$clone/$_" ) for qw(lib templates examples);
    unlink("$clone/lib/plugins.tsv") or die "cannot remove the registry: $!\n";
    my $r = both( $self->run_cmd( "$clone/aapp", 'plugins', 'list' ) );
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
                    [ 'Blast Radius', $AAPP::Doc::Targets::TARGETS_HEADING, AAPP::Doc::Targets::target_render( { path => 'main.py' } ) ],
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

    my $sync = registered( [ [ 'pre-sync', $veto, 10, 'gate' ] ], sub { both( $self->verb_call('sync') ) } );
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

sub test_pre_done_test_gate_docs_only
{
    my ($self) = @_;
    my $dir = "$self->{scratch}/docs-gate";
    File::Path::make_path( map {"$dir/$_"} qw(docs lib/docs src seeds) );
    chdir($dir) or die "cannot enter $dir: $!\n";
    $self->init_repo();
    my %sha = (
        docs => $self->commit_in( '.', 'docs/a.md',     "a\n", 'docs' ),
        top  => $self->commit_in( '.', 'README.md',     "r\n", 'readme' ),
        lib  => $self->commit_in( '.', 'lib/docs/x.md', "x\n", 'contract' ),
        code => $self->commit_in( '.', 'src/s.py',      "s\n", 'code' ),
        seed => $self->commit_in( '.', 'seeds/A.md',    "s\n", 'named seed' ),
        twin => $self->commit_in( '.', 'seeds/B.md',    "t\n", 'other seed' ),
    );
    my $sample = AAPP::Tests::read_text("$self->{kit}/examples/hooks/test-gate.sh.sample");
    $sample =~ s/^TEST_CMD=.*$/TEST_CMD='echo FULL-SUITE'/m;
    $sample =~ s/^DOCS_PATHS=.*$/DOCS_PATHS='docs\/ *.md seeds\/A.md'/m;
    my $gate = script( 'docs-gate.sh', $sample =~ s/^DOCS_TEST_CMD=.*$/DOCS_TEST_CMD='echo DOCS-ONLY'/mr, $self->{scratch} );
    my $run  = sub {
        my ( $script, @commits ) = @_;
        my $list = join( ', ', map {"\"$sha{$_}\""} @commits );
        return both( $self->run_cmd( { stdin => qq({"plan_id": "P-9", "commits": [$list], "worktree": "$dir"}) }, 'bash', $script ) );
    };
    my $r = $run->( $gate, qw(docs top) );
    $self->true_or_die( $r->{exit} == 0 && $r->{all} =~ /DOCS-ONLY/ && $r->{all} !~ /FULL-SUITE/, 'docs-only commits run DOCS_TEST_CMD alone', $r->{all} );
    $self->match_or_die( $r->{all}, qr/docs only \(2 files\)/, 'saying so' );
    $r = $run->( $gate, qw(docs lib) );
    $self->true_or_die( $r->{all} =~ /FULL-SUITE/ && $r->{all} !~ /DOCS-ONLY/, 'lib/docs/ does not match docs/', $r->{all} );
    $self->match_or_die( $r->{all}, qr/lib\/docs\/x\.md is not documentation/, 'naming the file' );
    $r = $run->( $gate, qw(docs seed) );
    $self->true_or_die( $r->{all} =~ /DOCS-ONLY/ && $r->{all} !~ /FULL-SUITE/, 'a path with / inside names its file', $r->{all} );
    $r = $run->( $gate, qw(seed twin) );
    $self->match_or_die( $r->{all}, qr/seeds\/B\.md is not documentation/, 'and that file only' );
    $r = $run->( $gate, qw(top code) );
    $self->true_or_die( $r->{all} =~ /FULL-SUITE/, 'a code change runs TEST_CMD', $r->{all} );
    $r = $run->($gate);
    $self->true_or_die( $r->{all} =~ /FULL-SUITE/ && $r->{all} =~ /no recorded commits/, 'no commits run TEST_CMD, saying why', $r->{all} );
    my $unset = script( 'docs-gate-unset.sh', $sample =~ s/^DOCS_TEST_CMD=.*$/DOCS_TEST_CMD=''/mr, $self->{scratch} );
    $r = $run->( $unset, qw(docs) );
    $self->true_or_die( $r->{exit} != 0 && $r->{all} =~ /DOCS_TEST_CMD is not/, 'DOCS_PATHS without DOCS_TEST_CMD refuses', $r->{all} );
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

sub test_draft_runs_refine_hooks
{
    my ($self) = @_;
    repo($self);
    my $r = $self->action('A588');
    $self->eq_or_die( $r->{exit}, 0, 'the draft commits', $r->{out} . $r->{err} );
    my $f = $r->{facts};
    my $rel = $f->{file} =~ s{^\.plans/}{}r;
    foreach my $ev (qw(pre on post)) {
        $self->true_or_die( AAPP::Tests::json_holds( $f->{$ev}, '"kind": "draft"' ), "$ev-refine sees kind draft", $f->{$ev} );
        $self->true_or_die( AAPP::Tests::json_holds( $f->{$ev}, '"args": ["rf-drafted"]' ), "$ev-refine sees the draft's arguments", $f->{$ev} );
    }
    $self->true_or_die( AAPP::Tests::json_holds( $f->{post}, qq{"files": ["$rel"]} ),          'post-refine names the drafted file', $f->{post} );
    $self->true_or_die( AAPP::Tests::json_holds( $f->{post}, qq{"commit": "$f->{commit}"} ), 'and the draft\'s commit',           $f->{post} );
    return 1;
}

sub test_draft_on_refine_shapes_plan
{
    my ($self) = @_;
    repo($self);
    my $r = $self->action('A589');
    $self->eq_or_die( $r->{exit}, 0, 'the draft commits', $r->{out} . $r->{err} );
    $self->match_or_die( $r->{facts}{committed}, qr/shaped by on-refine/, 'the handler\'s edit is in the draft\'s commit' );
    $self->eq_or_die( $r->{facts}{dirty}, '', 'nothing of the plan is left uncommitted' );
    return 1;
}

sub test_draft_pre_refine_refusal_writes_nothing
{
    my ($self) = @_;
    repo($self);
    my $r = $self->action('A587');
    $self->true_or_die( $r->{exit} != 0, 'the draft is stopped' );
    $self->eq_or_die( $r->{facts}{after}, $r->{facts}{before}, 'nothing is committed' );
    $self->eq_or_die( $r->{facts}{file},  '',                  'no plan file is written' );
    $self->match_or_die( $r->{out} . $r->{err}, qr/pre-refine/, 'naming the hook' );
    return 1;
}

sub test_event_logger_sample
{
    my ($self) = @_;
    repo($self);
    File::Path::make_path('.agents/hooks');
    File::Copy::copy( "$self->{kit}/examples/hooks/event-logger.sample", '.agents/hooks/event-logger' ) or die "cannot copy the logger: $!\n";
    chmod( 0755, '.agents/hooks/event-logger' ) or die "cannot chmod the logger: $!\n";
    my $log = $self->ok_cmd( 'git', 'rev-parse', '--git-path', 'aapp_events.jsonl' )->{out} =~ s/\s+\z//r;
    my $custom = Cwd::getcwd() . '/.git/custom_events.jsonl';
    registered(
        [ [ 'post-refine', '.agents/hooks/event-logger', 10, 'notify' ] ],
        sub {
            undoing(
                sub {
                    unlink($log);
                    $self->run_cmd( 'git', 'config', '--unset', 'aapp.logFile' );
                    my $dry = hook_test( $self, 'post-refine', 'P-999' );
                    $self->match_or_die( $dry->{all}, qr/Dry run: would append to '\Q$log\E': .*"plan_id": ?"P-999"/, 'under hooks test it prints the line it would write' );
                    $self->true_or_die( !-e $log, 'and writes no file' );
                    verb_ok( $self, 'draft', 'logged-one' );
                    my $kit_log = AAPP::Tests::common_dir_of('.') . '/aapp.log';
                    my @lines   = grep {/logged-one/} split( /\n/, AAPP::Tests::read_text($log) );
                    $self->eq_or_die( scalar(@lines), 1, 'a real event: one line in a file of its own' );
                    $self->true_or_die( !( grep {/^\{/} split( /\n/, AAPP::Tests::read_text($kit_log) ) ), "and none in the kit's log" );
                    my ( $rc, $event ) = AAPP::JSON::decode( $lines[0] // '' );
                    $self->eq_or_die( ref($event) eq 'HASH' ? $event->{event} // '' : '', 'post-refine', 'a JSON line naming the event' );
                    $self->true_or_die( AAPP::Tests::json_holds( $lines[0], '"kind": "draft"' ), 'and its data', $lines[0] // '' );
                    local $ENV{AAPP_LOG_FILE} = $custom;
                    verb_ok( $self, 'draft', 'logged-two' );
                    $self->match_or_die( AAPP::Tests::read_text($custom), qr/logged-two/, 'AAPP_LOG_FILE names the destination' );
                },
                sub { $self->run_cmd( 'git', 'config', 'aapp.logFile', 'aapp.log' ); unlink( '.agents/hooks/event-logger', $custom, $log ) }
            );
        }
    );
    return 1;
}

sub test_hook_run_logged
{
    my ($self) = @_;
    repo($self);
    my $loud = script( 'hook_loud.sh', "#!/bin/sh\ni=0\nwhile [ \$i -lt 80 ]; do echo \"line \$i of noise\" >&2; i=\$((i+1)); done\necho 'the last word' >&2\nexit 1\n", $self->{scratch} );
    my $pass = pass_hook($self);
    registered(
        [ [ 'post-refine', $loud, 10, 'notify' ], [ 'post-refine', $pass, 10, 'notify' ] ],
        sub {
            my $r    = $self->verb_call( 'draft', 'logged-run' );
            my $fail = dispatched( $self, $r, name => $loud, status => 'failed', exit => '1' );
            my $err  = $fail->{stderr} // '';
            $self->true_or_die( length($err) <= 500 && length($err) > 400, 'the error output, cut to its last 500 characters', length($err) );
            $self->match_or_die( $err, qr/line 79 of noise\nthe last word\n\z/, 'the end of it kept, newlines in the one string' );
            my $ok = dispatched( $self, $r, name => $pass, status => 'ok', exit => '0' );
            $self->true_or_die( !exists $ok->{stderr}, 'a run that passed logs no error output' );
            my @raw = grep { /\[ EVENT  \].*hook_loud/ } split( /\n/, AAPP::Tests::read_text( AAPP::Tests::common_dir_of('.') . '/aapp.log' ) );
            $self->true_or_die( ( grep {/the last word/} @raw ) == 1, 'one run, one log line' );
        }
    );
    return 1;
}

sub test_log_file_set_on_first_run
{
    my ($self) = @_;
    repo($self);
    my $pass = pass_hook($self);
    registered(
        [ [ 'post-refine', $pass, 10, 'notify' ] ],
        sub {
            undoing(
                sub {
                    $self->run_cmd( 'git', 'config', '--unset', 'aapp.logFile' );
                    my $dry = hook_test( $self, 'post-refine', 'P-999' );
                    $self->true_or_die( $self->run_cmd( 'git', 'config', 'aapp.logFile' )->{exit} != 0, 'a dry run sets nothing' );
                    my $r = verb_ok( $self, 'draft', 'first-run' );
                    $self->eq_or_die( $self->ok_cmd( 'git', 'config', 'aapp.logFile' )->{out} =~ s/\s+\z//r, 'aapp.log', 'the first handler run sets aapp.logFile' );
                    $self->match_or_die( $r->{all}, qr/Hook runs are logged in \S*aapp\.log \(aapp\.logFile/, 'with one notice naming the file' );
                    $self->ok_cmd( 'git', 'config', 'aapp.logFile', '' );
                    verb_ok( $self, 'draft', 'second-run' );
                    $self->eq_or_die( $self->ok_cmd( 'git', 'config', 'aapp.logFile' )->{out} =~ s/\s+\z//r, '', 'a key set to empty stays off' );
                },
                sub { $self->run_cmd( 'git', 'config', 'aapp.logFile', 'aapp.log' ) }
            );
        }
    );
    return 1;
}

sub test_dry_run_only_from_hooks_test
{
    my ($self) = @_;
    repo($self);
    my $seen = "$self->{scratch}/real";
    my $h    = script( 'real.sh', "#!/bin/sh\ncat > '$seen.json'\necho \"DRY=\${AAPP_DRY_RUN:-unset}\" > '$seen.env'\n", $self->{scratch} );
    registered(
        [ [ 'post-refine', $h, 10, 'notify' ] ],
        sub {
            local $ENV{AAPP_DRY_RUN} = '1';
            verb_ok( $self, 'draft', 'real-event' );
        }
    );
    my $payload = AAPP::Tests::read_text("$seen.json");
    $self->true_or_die( $payload !~ /"dry_run"/, 'a real lifecycle event carries no dry_run', $payload );
    $self->eq_or_die( AAPP::Tests::read_text("$seen.env"), "DRY=unset\n", 'and no AAPP_DRY_RUN, even set in the caller' );
    return 1;
}

sub test_hooks_events_catalog
{
    my ($self) = @_;
    repo($self);
    my $out = verb_all( $self, 'hooks', 'events' );
    $self->match_or_die( $out, qr/Supported Lifecycle Events Catalog/, 'the catalog' );
    my @order = map { index( $out, $_ ) } ( '1. Pre-Mutation Gates', 'pre-freeze', '2. Action Delegates', 'on-sync', '3. Post-Mutation Observers', 'post-freeze' );
    $self->true_or_die( !grep( { $_ < 0 } @order ) && join( ',', @order ) eq join( ',', sort { $a <=> $b } @order ), 'gates, delegates and observers, in the catalog order', $out );
    return 1;
}

# ------------------------------------------------------------------------------
# Lent leases (P-180 §2.9): a hook called while its verb holds plan locks. Each test runs in a project of
# its own; the "verb" is a Perl process that leases the plan, dispatches on-refine and commits.
# ------------------------------------------------------------------------------

our $LENT_PLAN = '.plans/current/P7-lent.md';

# Usage     : lent_project($self, $name, sub { my ($dir) = @_; ... })
# Purpose   : Runs code in a new initialised project (hooks off) holding a committed plan, $LENT_PLAN.
# Returns   : What the code returns.
sub lent_project
{
    my ( $self, $name, $code ) = @_;
    my $dir = "$self->{scratch}/lent-$name-$$";
    File::Path::make_path($dir);
    return $self->in_dir(
        $dir,
        sub {
            $self->init_project();
            $self->hookless();
            $self->hookless('.plans');
            AAPP::Tests::plan_hand_edit( $LENT_PLAN, "# 🗺️ Plan P-7: Lent\n* **Plan ID:** P-7\n* **Status:** 🟣 Under Review\n* **Base:** none\n* **Commits:** none\n<!-- AAPP-PROTOCOL:START v0.9.0 -->\n<!-- AAPP-PROTOCOL:END -->\n\n## 1. Context & Architectural Goal\n- goal\n" );
            $self->ok_cmd( 'git', '-C', '.plans', 'add', 'current/P7-lent.md' );
            $self->ok_cmd( 'git', '-C', '.plans', 'commit', '-qm', 'test: lent plan' );
            return $code->($dir);
        }
    );
}

# Usage     : my $path = lent_handler($self, $body, $timeout)
# Purpose   : Registers a shell handler for on-refine (gate, the timeout given, default 30) in the project.
# Returns   : The handler's path.
sub lent_handler
{
    my ( $self, $body, $timeout ) = @_;
    my $path = script( 'lent-hook.sh', "#!/bin/sh\n$body\n", Cwd::getcwd() . '/.git' );
    AAPP::Tests::write_registry( rows( [ 'on-refine', $path, $timeout // 30, 'gate' ] ) );
    return $path;
}

# Usage     : my $text = child_line($self, $perl)
# Purpose   : A shell line that runs Perl code as an aapp of the sandbox kit (for a handler to run).
# Returns   : The line.
sub child_line
{
    my ( $self, $perl ) = @_;
    my @cmd = $self->kit_command($perl);
    return join( ' ', map { "'" . s/'/'\\''/gr . "'" } @cmd );
}

# Usage     : my $perl = verb_code($extra)
# Purpose   : The verb: leases the plan (sets Base), prints its PID, identity and token, dispatches
#             on-refine, prints the hook's answer and whether AAPP_LOCK_LEASES leaked into its own
#             environment, runs $extra, and commits.
# Returns   : The Perl code.
sub verb_code
{
    my ($extra) = @_;
    $extra //= '';
    return "(AAPP::Plan::plan_edit('$LENT_PLAN', sub { \$_[0]->set_header('Base', 'verb'); 1 }))[0] == RETURN_OK or die \"edit\\n\";"
        . " my \$e = AAPP::Lease::lease_of('$LENT_PLAN'); print \"verb=\$\$ id=\$e->{id} token=\$e->{token}\\n\";"
        . " require AAPP::HookDispatcher; my \$rc = AAPP::HookDispatcher::dispatch_hook('on-refine', '{}');"
        . " print \"hook=\$rc env=\" . (defined \$ENV{AAPP_LOCK_LEASES} ? 'leaked' : 'clean') . \"\\n\"; $extra"
        . " print 'commit=' . (AAPP::CommitEngine::plans_commit('test: verb', 'current/P7-lent.md'))[0] . \"\\n\";";
}

# Usage     : my $r = run_verb($self, $extra)
# Purpose   : Runs the verb and waits for it.
# Returns   : { exit, out, err, all }.
sub run_verb
{
    my ( $self, $extra ) = @_;
    return both( $self->run_cmd( $self->kit_command( verb_code($extra) ) ) );
}

sub test_hook_payload_carries_locks
{
    my ($self) = @_;
    lent_project(
        $self, 'payload',
        sub {
            lent_handler( $self, 'cat > "$(dirname "$0")/payload.json"' );
            my $r = run_verb($self);
            my ( $pid, $id, $token ) = $r->{out} =~ /verb=(\d+) id=(\S+) token=(\S+)/;
            my $payload = AAPP::Tests::read_text('.git/payload.json');
            $self->true_or_die( defined $token && $r->{out} =~ /hook=0/, 'the verb leased the plan and the hook passed', $r->{all} );
            my ( $ok, $env ) = AAPP::JSON::decode($payload);
            my ($lock) = @{ $env->{locks} // [] };
            $self->true_or_die( $ok && $lock, 'the payload carries a locks list', $payload );
            $self->eq_or_die( join( ' ', map { $lock->{$_} } qw(domain identity token lender) ), "plans $id $token $pid", 'domain, identity, token and lender' );
            $self->true_or_die( $lock->{path} =~ m{/\.plans/current/P7-lent\.md\z} && $lock->{size} > 0 && $lock->{mtime} =~ /^[0-9.]+$/, 'path, size and mtime', $payload );
        }
    );
    return 1;
}

sub test_envelope_not_in_verb_env
{
    my ($self) = @_;
    lent_project(
        $self, 'env',
        sub {
            lent_handler( $self, 'printf "%s" "$AAPP_LOCK_LEASES" > "$(dirname "$0")/leases.txt"' );
            my $r = run_verb($self);
            $self->true_or_die( index( AAPP::Tests::read_text('.git/leases.txt'), '"domain": "plans"' ) >= 0, 'the hook\'s process gets AAPP_LOCK_LEASES' );
            $self->true_or_die( $r->{out} =~ /env=clean/, 'the verb\'s own environment does not', $r->{all} );
        }
    );
    return 1;
}

sub test_third_process_waits_during_hook
{
    my ($self) = @_;
    lent_project(
        $self, 'third',
        sub {
            my $ready = Cwd::getcwd() . '/.git/hook-running';
            lent_handler( $self, "touch '$ready'; sleep 3" );
            $self->ok_cmd( 'git', 'config', 'aapp.lockWait', '1' );
            my @cmd  = $self->kit_command( verb_code() );
            my $verb = fork() // die "cannot fork: $!\n";
            if ( $verb == 0 ) {
                open( STDOUT, '>', '.git/verb.out' ) or POSIX::_exit(126);
                open( STDERR, '>&', \*STDOUT )      or POSIX::_exit(126);
                exec {$^X} @cmd or POSIX::_exit(127);
            }
            my $until = time() + 20;
            select( undef, undef, undef, 0.05 ) while !-e $ready && time() < $until;
            my $third = both( $self->run_cmd( $self->kit_command("my (\$rc, \$why) = AAPP::Plan::plan_edit('$LENT_PLAN', sub { \$_[0]->set_header('Commits', 'third'); 1 }); print \"rc=\$rc\\n\$why\\n\";") ) );
            waitpid( $verb, 0 );
            $self->true_or_die( index( $third->{out}, 'rc=' . AAPP::Constants::RETURN_FAIL() ) >= 0, 'a process outside the hook cannot write while it runs', $third->{all} );
            $self->true_or_die( index( $third->{all}, "is held by PID $verb" ) >= 0, 'it waited for the verb', $third->{all} );
            $self->true_or_die( AAPP::Tests::read_text('.git/verb.out') =~ /commit=1/, 'and the verb committed after the hook', AAPP::Tests::read_text('.git/verb.out') );
        }
    );
    return 1;
}

sub test_hook_timeout_capped_while_lent
{
    my ($self) = @_;
    lent_project(
        $self, 'cap',
        sub {
            lent_handler( $self, 'exit 0', 99999 );
            my $r   = run_verb($self);
            my $cap = $self->lib_call( 'paths', 'lock_max_age' )->{ret}[0] - 300;
            $self->true_or_die( index( $r->{all}, "lowered from 99999s to ${cap}s" ) >= 0, 'a configured timeout above the cap is lowered, with a notice', $r->{all} );
        }
    );
    return 1;
}

sub test_hook_child_writes_lent_file
{
    my ($self) = @_;
    lent_project(
        $self, 'child',
        sub {
            $self->ok_cmd( 'git', 'config', 'aapp.lockWait', '1' );
            lent_handler( $self, child_line( $self, "(AAPP::Plan::plan_edit('$LENT_PLAN', sub { \$_[0]->set_header('Commits', 'child'); 1 }))[0] == RETURN_OK or exit 3; (AAPP::CommitEngine::plans_commit('test: child', 'current/P7-lent.md'))[0] == RETURN_OK or exit 4;" ) );
            my $r = run_verb( $self, "my (\$held) = AAPP::LockBroker::check(AAPP::Lease::lease_list('plans'), '$LENT_PLAN', \$e->{token}); print \"held=\$held\\n\";" );
            $self->true_or_die( $r->{out} =~ /hook=0/, 'the aapp the hook runs writes and commits the lent file without waiting', $r->{all} );
            $self->true_or_die( $r->{out} =~ /held=1/, 'the verb still holds its lease after the child\'s commit', $r->{all} );
            my $show = $self->ok_cmd( 'git', '-C', '.plans', 'log', '-1', '-p', '--format=%s', '--grep=test: child' )->{out};
            $self->true_or_die( index( $show, '+* **Commits:** child' ) >= 0 && index( $show, '+* **Base:** verb' ) >= 0, 'the child, the verb\'s delegate for the lent file, commits it as it stands', $show );
        }
    );
    return 1;
}

sub test_hook_direct_edit_then_aapp_accepted
{
    my ($self) = @_;
    lent_project(
        $self, 'direct',
        sub {
            my $plan = Cwd::getcwd() . "/$LENT_PLAN";
            lent_handler( $self, "printf -- '- added by the hook\\n' >> '$plan'\n" . child_line( $self, "(AAPP::Plan::plan_edit('$LENT_PLAN', sub { \$_[0]->set_header('Commits', 'child'); 1 }))[0] == RETURN_OK or exit 3;" ) );
            my $r = run_verb($self);
            $self->true_or_die( $r->{out} =~ /hook=0/, 'the hook\'s direct edit is no foreign write to the aapp it runs', $r->{all} );
            my $text = AAPP::Tests::read_text($LENT_PLAN);
            $self->true_or_die( index( $text, '- added by the hook' ) >= 0 && index( $text, '**Commits:** child' ) >= 0, 'both changes are in the plan', $text );
        }
    );
    return 1;
}

sub test_stale_envelope_refused
{
    my ($self) = @_;
    lent_project(
        $self, 'stale',
        sub {
            my $r = both( $self->run_cmd( $self->kit_command( "AAPP::Plan::plan_edit('$LENT_PLAN', sub { \$_[0]->set_header('Base', 'gone'); 1 }); print AAPP::Lease::lease_records_json(AAPP::Lease::lease_records()), \"\\n\"; AAPP::CommitEngine::plans_commit('test: released', 'current/P7-lent.md');" ) ) );
            my $released = ( split( /\n/, $r->{out} ) )[0];
            my $child    = "my (\$rc, \$why) = AAPP::Plan::plan_edit('$LENT_PLAN', sub { \$_[0]->set_header('Commits', 'late'); 1 }); print \"rc=\$rc\\n\$why\\n\";";
            my $late     = do { local $ENV{AAPP_LOCK_LEASES} = $released; both( $self->run_cmd( $self->kit_command($child) ) ) };
            $self->true_or_die( index( $late->{out}, 'rc=' . AAPP::Constants::RETURN_FAIL() ) >= 0 && index( $late->{all}, 'has ended' ) >= 0, 'a lease the verb released is refused, never locked anew', $late->{all} );
            $self->eq_or_die( AAPP::Tests::read_text('.git/aapp-locker/plans'), '', 'no lock is taken' );
            my $gone = do { my $p = fork() // die "cannot fork\n"; POSIX::_exit(0) if !$p; waitpid( $p, 0 ); $p };
            my $id   = join( ':', ( stat($LENT_PLAN) )[ 0, 1 ] );
            AAPP::Tests::write_text( '.git/aapp-locker/plans', "$id · tok · 1 · 1.0 · $gone · · " . time() . " · . · verb\n" );
            my $env  = $released =~ s/"identity": "[^"]*"/"identity": "$id"/r =~ s/"token": "[^"]*"/"token": "tok"/r =~ s/"lender": "[^"]*"/"lender": "$gone"/r;
            my $dead = do { local $ENV{AAPP_LOCK_LEASES} = $env; both( $self->run_cmd( $self->kit_command($child) ) ) };
            $self->true_or_die( index( $dead->{out}, 'rc=' . AAPP::Constants::RETURN_FAIL() ) >= 0 && index( $dead->{all}, "lent by PID $gone has ended" ) >= 0, 'a lease whose lender is dead is refused', $dead->{all} );
        }
    );
    return 1;
}

sub test_verb_sees_hook_change
{
    my ($self) = @_;
    lent_project(
        $self, 'sees',
        sub {
            my $plan = Cwd::getcwd() . "/$LENT_PLAN";
            lent_handler( $self, "printf -- '- written by the hook\\n' >> '$plan'" );
            my $r = run_verb($self);
            $self->true_or_die( $r->{out} =~ /commit=1/, 'the verb commits after the hook changed its file', $r->{all} );
            my $show = $self->ok_cmd( 'git', '-C', '.plans', 'show', 'HEAD' )->{out};
            $self->true_or_die( index( $show, '+- written by the hook' ) >= 0 && index( $show, '+* **Base:** verb' ) >= 0, 'its commit holds the hook\'s change and its own', $show );
        }
    );
    return 1;
}

sub test_pre_done_payload_carries_type_and_files
{
    my ($self) = @_;
    my $dir = "$self->{scratch}/pre-done-payload";
    File::Path::make_path("$dir/docs");
    chdir($dir) or die "cannot enter $dir: $!\n";
    $self->init_repo();
    my $sha = $self->commit_in( '.', 'docs/guide.md', "hi\n", 'docs change' );
    my ($short) = substr( $sha, 0, 7 );

    my $kit = $self->{kit};
    my $plan_json  = $self->ok_cmd( 'perl', "-I$kit/lib", '-MAAPP::Plan', '-e',
        'print AAPP::Plan::pre_done_data(plan_id => "P-1", plan_file => ".plans/current/P1.md", type => "plan", commit_hash => $ARGV[0], commits => [$ARGV[0]], worktree => "")', $short )->{out};
    my $group_json = $self->ok_cmd( 'perl', "-I$kit/lib", '-MAAPP::Plan', '-e',
        'print AAPP::Plan::pre_done_data(plan_id => "P-2", plan_file => ".plans/current/P2.md", type => "group", commit_hash => $ARGV[0], commits => [], worktree => "", files => ["docs/guide.md"])', $short )->{out};
    $self->match_or_die( $plan_json,  qr/"type": *"plan"/,          'plan payload has type plan' );
    $self->match_or_die( $plan_json,  qr/"files": *\["docs\/guide\.md"\]/, 'plan payload derives files from commits' );
    $self->match_or_die( $group_json, qr/"type": *"group"/,         'group payload has type group' );
    $self->match_or_die( $group_json, qr/"files": *\["docs\/guide\.md"\]/, 'group payload carries explicit files' );

    my $sample = AAPP::Tests::read_text("$self->{kit}/examples/hooks/test-gate.sh.sample");
    $sample =~ s/^TEST_CMD=.*$/TEST_CMD='echo FULL-SUITE'/m;
    $sample =~ s/^DOCS_PATHS=.*$/DOCS_PATHS='docs\/'/m;
    $sample =~ s/^DOCS_TEST_CMD=.*$/DOCS_TEST_CMD='echo DOCS-ONLY'/m;
    my $gate = script( 'files-gate.sh', $sample, $self->{scratch} );
    my $r   = $self->run_cmd( { stdin => qq({"plan_id": "P-2", "type": "group", "commits": [], "files": ["docs/guide.md"], "worktree": "$dir"}) }, 'bash', $gate );
    my $out = $r->{out} . $r->{err};
    $self->match_or_die( $out, qr/DOCS-ONLY/, 'sample gate uses files from payload even when commits is empty' );
    return 1;
}

AAPP::Tests::run_file(__FILE__) unless caller;

1;
