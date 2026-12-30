package AAPP::T::Core::EventTelemetry;

use strict;
use warnings;
use utf8;
use 5.026;

use Cwd ();
use File::Copy ();
use File::Path      ();
use AAPP::Doc       ();
use AAPP::Doc::Plan ();
use AAPP::JSON      ();
use AAPP::Tests     ();

# Each test_<name> sub is described by its line in lib/docs/core/event_telemetry.md. Run alone: prove -l t/core/event_telemetry.t

# The post-* events the sample logger is registered for.
our @EVENTS = qw(post-freeze post-start post-refine post-done post-abort post-active post-tdd
    post-commit post-issue post-pause post-resume post-sync post-implemented post-reopened);

our $LOGGER = '.agents/hooks/event-logger';

# Usage     : fixture($self)
# Purpose   : An initialized project with the sample event logger, not registered yet (posted does).
# Returns   : 1
sub fixture
{
    my ($self) = @_;
    $self->init_project();
    $self->ok_cmd( 'git', 'add', '-A' );
    $self->ok_cmd( 'git', 'commit', '-qm', 'init project', '--no-verify' );
    File::Path::make_path('.agents/hooks');
    File::Copy::copy( "$self->{kit}/examples/hooks/event-logger.sample", $LOGGER ) or die "cannot copy the event logger: $!\n";
    chmod( 0755, $LOGGER ) or die "cannot chmod $LOGGER: $!\n";
    $self->ok_cmd( 'git', '-C', '.agents', 'add', '-A' );
    $self->ok_cmd( 'git', '-C', '.agents', 'commit', '-qm', 'chore: add the event logger', '--no-verify' );
    return 1;
}

# Usage     : my $file = log_file()
# Purpose   : Where the logger writes in this test: inside the copy's Git data, outside the work tree.
# Returns   : The absolute path.
sub log_file { return Cwd::getcwd() . '/.git/events.jsonl'; }

# Usage     : last_has($self, $step, @texts)
# Purpose   : The last envelope the logger recorded holds every text, whether or not the envelope has a
#             space after its colons.
# Returns   : 1; dies naming the step and the missing text.
sub last_has
{
    my ( $self, $step, @texts ) = @_;
    my @lines = split( /\n/, AAPP::Tests::read_text( log_file() ) );
    my $last  = $lines[-1] // '';
    $self->true_or_die( AAPP::Tests::json_holds( $last, $_ ), "$step: the envelope holds $_", $last ) for @texts;
    return 1;
}

# Usage     : my ($id, $file) = drafted($slug)
# Purpose   : The id and file of the plan drafted under the slug.
# Returns   : (id, path); dies when there is none.
sub drafted
{
    my ($slug) = @_;
    my ($file) = glob(".plans/current/P*-$slug.md");
    die "no plan drafted as $slug\n" if !defined $file;
    my $id = AAPP::Tests::plan_value( $file, 'Plan ID' );
    return ( $id, $file );
}

# Usage     : ready_to_freeze($file)
# Purpose   : Ticks every open question and leaves main.py as the plan's one Target File.
# Returns   : 1
sub ready_to_freeze
{
    my ($file) = @_;
    AAPP::Tests::plan_change(
        $file,
        sub {
            my ($doc) = @_;
            my $q = $doc->section_list('Open Questions') // [];
            foreach my $i ( 1 .. $#{$q} ) {
                AAPP::Doc::replace( $q, undef, $i, 1, '* [x]' . substr( $q->[$i], 5 ) ) if !ref( $q->[$i] ) && index( $q->[$i], '* [ ]' ) == 0;
            }
            my $t = $doc->sub_block( 'Blast Radius', 'Target Files' ) or return 0;
            AAPP::Doc::replace( $t, undef, 1, $#{$t}, AAPP::Doc::Targets::target_render( { path => 'main.py', why => 'Target file.' } ) . "\n", "\n" );
            return 1;
        }
    );
    return 1;
}

# Usage     : my $r = posted($self, $step, @verb_args)
# Purpose   : Runs a verb that must succeed and dispatch the step to the logger, registered here for
#             every post-* event: its hook.dispatch event names the logger, the step and an ok status.
# Returns   : The call result; dies naming the verb and its output when it fails.
sub posted
{
    my ( $self, $step, @args ) = @_;
    if ( AAPP::Tests::registry_text() eq '' ) {
        AAPP::Tests::write_registry( join( '', map { AAPP::Tests::registry_line( $_, $LOGGER, 10, 'notify' ) } @EVENTS ) );
    }
    AAPP::Tests::tasks_ticked( $args[1] ) if $args[0] eq 'done';
    $self->enable_log( Cwd::getcwd() ) if !@{ $self->{logs} // [] };
    my $r = $self->verb_call(@args);
    $self->true_or_die( $r->{exit} == 0, "aapp @args exits 0", "exit $r->{exit}: $r->{out}$r->{err}" );
    $self->event_or_die( $r, 'hook', 'dispatch', kind => 'hook', name => $LOGGER, step => $step, called => 1, status => 'ok' );
    return $r;
}

sub test_plan_lifecycle_events
{
    my ($self) = @_;
    local $ENV{AAPP_LOG_FILE} = log_file();
    posted( $self, 'post-refine', 'draft', 'telemetry-feature' );
    last_has( $self, 'draft', '"event": "post-refine"', '"command": "plan"', '"event": "refine"', '"kind": "draft"', '"args": ["telemetry-feature"]' );
    my ( $id, $file ) = drafted('telemetry-feature');
    posted( $self, 'post-active', 'active', $id );
    last_has( $self, 'active set', '"event": "post-active"', '"command": "plan"', '"action": "set"' );
    posted( $self, 'post-active', 'active', 'clear' );
    last_has( $self, 'active clear', '"action": "clear"' );
    posted( $self, 'post-refine', 'draft', 'tdd-feature' );
    my ($tdd) = drafted('tdd-feature');
    posted( $self, 'post-tdd', 'tdd', $tdd );
    last_has( $self, 'tdd', '"event": "post-tdd"', '"command": "plan"', '"event": "tdd"' );
    posted( $self, 'post-abort', 'plan', 'abort', $tdd, 'reason', 'tdd check complete', 'confirm' );
    last_has( $self, 'abort', '"event": "post-abort"', '"command": "plan"', '"event": "abort"' );
    ready_to_freeze($file);
    posted( $self, 'post-refine', 'plan', 'commit', $id, 'resolve questions and targets' );
    last_has( $self, 'refine', '"event": "post-refine"', '"command": "plan"', '"event": "refine"' );
    posted( $self, 'post-freeze', 'freeze', $id );
    last_has( $self, 'freeze', '"event": "post-freeze"', '"command": "plan"', '"event": "freeze"' );
    posted( $self, 'post-start', 'start', $id );
    last_has( $self, 'start', '"event": "post-start"', '"command": "plan"', '"event": "start"' );
    AAPP::Tests::write_text( 'main.py', AAPP::Tests::read_text('main.py') . "# app update\n" );
    $self->ok_cmd( 'git', 'add', 'main.py' );
    posted( $self, 'post-commit', 'commit', 'agent', 'Antigravity', 'vendor', 'Google', 'model', 'gemini-3.8-flash', 'feat: update main' );
    last_has( $self, 'commit', '"event": "post-commit"', '"command": "commit"', '"agent": "Antigravity"' );
    posted( $self, 'post-done', 'done', $id );
    last_has( $self, 'done', '"event": "post-done"', '"command": "plan"', '"event": "done"' );
    return 1;
}

sub test_status_switch_events
{
    my ($self) = @_;
    local $ENV{AAPP_LOG_FILE} = log_file();
    posted( $self, 'post-refine', 'draft', 'switch-feature' );
    my ( $id, $file ) = drafted('switch-feature');
    ready_to_freeze($file);
    posted( $self, 'post-refine', 'plan', 'commit', $id, 'resolve questions and targets' );
    posted( $self, 'post-freeze', 'freeze', $id );
    posted( $self, 'post-start',  'start',  $id );
    $self->ok_cmd( 'aapp', 'commit', 'record', $self->ok_cmd( 'git', 'rev-parse', '--short', 'HEAD' )->{out} =~ s/\s+\z//r );
    my $text = AAPP::Tests::read_text($file);
    AAPP::Tests::plan_hand_edit( $file, $text =~ s/^- \[ \] Task/- [x] Task/mgr );
    posted( $self, 'post-implemented', 'plan', 'commit', $id, 'tick every task' );
    last_has( $self, 'implemented', '"event": "post-implemented"', '"command": "plan"', '"event": "implemented"', "\"plan_id\": \"$id\"", '"trigger": "plan commit"' );
    $text = AAPP::Tests::read_text($file);
    AAPP::Tests::plan_hand_edit( $file, $text =~ s/^- \[x\] Task/- [ ] Task/mr );
    posted( $self, 'post-reopened', 'plan', 'commit', $id, 'untick a task' );
    last_has( $self, 'reopened', '"event": "post-reopened"', '"command": "plan"', '"event": "reopened"', "\"plan_id\": \"$id\"", '"trigger": "plan commit"' );
    return 1;
}

sub test_refine_payload_shape
{
    my ($self) = @_;
    local $ENV{AAPP_LOG_FILE} = log_file();
    my @keys = map {"\"$_\":"} qw(plan_id kind args files r_num why commit);
    my $shape = sub {
        my ( $step, $kind ) = @_;
        last_has( $self, $step, '"event": "post-refine"', "\"kind\": \"$kind\"", '"r_num": ""', '"why": ""', @keys );
        return 1;
    };
    posted( $self, 'post-refine', 'group', 'draft', 'shape-group' );
    $shape->( 'draft of a group', 'draft' );
    my ($gid) = drafted('shape-group');
    posted( $self, 'post-refine', 'draft', 'shape-member' );
    $shape->( 'draft', 'draft' );
    my ( $id, $file ) = drafted('shape-member');
    posted( $self, 'post-refine', 'group', 'add', $gid, $id, 'last', 'the shape member' );
    $shape->( 'group add', 'group' );
    AAPP::Tests::plan_change( $file, sub { return $_[0]->change_log_add( '2026-01-01', 'Shape check.' ); } );
    posted( $self, 'post-refine', 'plan', 'commit', $id, 'shape check' );
    $shape->( 'plan commit', 'message' );
    return 1;
}

sub test_issue_lifecycle_events
{
    my ($self) = @_;
    local $ENV{AAPP_LOG_FILE} = log_file();
    File::Path::make_path('src');
    AAPP::Tests::write_text( 'src/issue1.txt', '' );
    $self->ok_cmd( 'git', 'add', 'src/issue1.txt' );
    $self->ok_cmd( 'git', 'commit', '-qm', 'feat: add issue1 file', '--no-verify' );
    posted( $self, 'post-issue', 'issue', 'log', 'Medium', 'CORE', 'file', 'src/issue1.txt', 'Telemetry issue symptom' );
    last_has( $self, 'log', '"event": "post-issue"', '"command": "issue"', '"event": "log"' );
    posted( $self, 'post-issue', 'issue', 'queue', '1', 'urgent' );
    last_has( $self, 'queue', '"command": "issue"', '"event": "queue"', '"level": "urgent"' );
    posted( $self, 'post-issue', 'issue', 'queue', '1', 'remove' );
    last_has( $self, 'unqueue', '"command": "issue"', '"event": "unqueue"' );
    $self->ok_cmd( 'aapp', 'issue', 'queue', '1' );
    posted( $self, 'post-issue', 'issue', 'fix', '1' );
    last_has( $self, 'fix', '"command": "issue"', '"event": "fix"' );
    $self->in_dir(
        '.workspace/fix-1',
        sub {
            AAPP::Tests::write_text( 'src/issue1.txt', "# fix 1\n" );
            $self->ok_cmd( 'git', 'add', 'src/issue1.txt' );
            $self->ok_cmd( 'aapp', 'commit', 'changelog', 'fixed telemetry issue', 'fix: fix issue 1' );
        }
    );
    posted( $self, 'post-issue', 'issue', 'close', '1' );
    last_has( $self, 'close', '"command": "issue"', '"event": "close"' );
    $self->ok_cmd( 'aapp', 'issue', 'log', 'Low', 'CORE', 'Withdrawn issue symptom' );
    posted( $self, 'post-issue', 'issue', 'abort', '2', 'reason', 'Not needed', 'confirm' );
    last_has( $self, 'abort', '"command": "issue"', '"event": "abort"' );
    return 1;
}

sub test_pause_resume_events
{
    my ($self) = @_;
    local $ENV{AAPP_LOG_FILE} = log_file();
    posted( $self, 'post-pause', 'pause', 'hold', 'reason', 'switching tasks' );
    last_has( $self, 'pause', '"event": "post-pause"', '"command": "pause"', '"event": "pause"' );
    posted( $self, 'post-resume', 'pause', 'resume' );
    last_has( $self, 'resume', '"event": "post-resume"', '"command": "pause"', '"event": "resume"' );
    return 1;
}

sub test_sync_event
{
    my ($self) = @_;
    local $ENV{AAPP_LOG_FILE} = log_file();
    my $remote = Cwd::getcwd() . '/.git/remote.git';
    $self->ok_cmd( 'git', 'init', '-q', '--bare', $remote );
    $self->ok_cmd( 'git', 'remote', 'add', 'origin', $remote );
    foreach my $wt (qw(.plans .agents .githooks)) {
        $self->ok_cmd( 'git', '-C', $wt, 'remote', 'add', 'origin', $remote ) if $self->run_cmd( 'git', '-C', $wt, 'remote', 'get-url', 'origin' )->{exit} != 0;
        $self->ok_cmd( 'git', '-C', $wt, 'push', '-q', '-u', 'origin', 'HEAD' );
    }
    $self->ok_cmd( 'git', 'push', '-q', '-u', 'origin', 'HEAD' );
    posted( $self, 'post-sync', 'sync', 'origin' );
    last_has( $self, 'sync', '"event": "post-sync"', '"command": "sync"', '"event": "sync"' );
    return 1;
}

sub test_hook_event_mode_and_reason
{
    my ($self) = @_;
    $self->enable_log( Cwd::getcwd() );
    require AAPP::Hook;
    my $script = sub {
        my ( $name, $exit ) = @_;
        my $path = "$self->{scratch}/$name.$$.sh";
        AAPP::Tests::write_text( $path, "#!/bin/sh\necho said >&2\nexit $exit\n" );
        chmod( 0755, $path ) or die "cannot chmod $path: $!\n";
        return $path;
    };
    my $dispatch = sub { return $self->verb_call( 'hooks', 'test', 'post-done' ); };
    my ( $ok, $bad ) = ( $script->( 'ok', 0 ), $script->( 'bad', 3 ) );
    my $line = sub { return AAPP::Tests::registry_line( 'post-done', $_[0], 10, $_[1] ); };

    AAPP::Tests::write_registry( $line->( $ok, 'gate' ) . $line->( $script->( 'quiet', 0 ), 'notify' ) . $line->( $bad, 'local' ) );
    my $r = $dispatch->();
    $self->event_or_die( $r, 'hook', 'dispatch', name => $ok, mode => 'gate', called => 1, exit => 0, status => 'ok' );
    $self->event_or_die( $r, 'hook', 'dispatch', mode => 'notify', called => 1, exit => 0, status => 'ok' );
    $self->event_or_die( $r, 'hook', 'dispatch', name => $bad, mode => 'local', called => 1, exit => 3, status => 'failed', stderr => "said\n" );

    foreach my $mode (qw(gate notify local)) {
        AAPP::Tests::write_registry( $line->( $bad, $mode ) );
        my %why = (
            sha_mismatch   => sub { AAPP::Tests::write_text( $bad, "#!/bin/sh\nexit 0\n" ); },
            not_executable => sub { chmod( 0644, $bad ); },
            missing        => sub { unlink($bad); },
        );
        foreach my $reason (qw(sha_mismatch not_executable missing)) {
            $why{$reason}->();
            my $data = $self->event_or_die( $dispatch->(), 'hook', 'dispatch', name => $bad, mode => $mode, called => 0, skip_reason => $reason, status => 'failed' );
            $self->true_or_die( !exists $data->{exit}, "$mode, $reason: no exit code, as it did not run" );
        }
        $script->( 'bad', 3 );
    }

    $self->ok_cmd( 'git', 'config', 'aapp.allowLocalHooks', 'false' );
    $self->event_or_die( $dispatch->(), 'hook', 'dispatch', name => $bad, mode => 'local', called => 0, skip_reason => 'local_disabled' );
    AAPP::Tests::write_registry('');
    AAPP::Tests::write_text( $AAPP::Hook::TEAM_REGISTRY, $line->( $ok, 'notify' ) );
    $self->event_or_die( $dispatch->(), 'hook', 'dispatch', name => $ok, mode => 'notify', called => 0, skip_reason => 'not_registered' );
    unlink($AAPP::Hook::TEAM_REGISTRY);
    $self->event_or_die( $dispatch->(), 'hook', 'dispatch', name => '', called => 0, skip_reason => 'none_registered' );
    return 1;
}

# Usage     : my $r = logging($self, $code)
# Purpose   : Runs Perl code with AAPP::Logger loaded in a process of its own, as a command logs.
# Returns   : { exit, out, err }.
sub logging { my ( $self, $code ) = @_; return $self->run_cmd( $^X, "-I$self->{kit}/lib", '-MAAPP::Logger', '-e', $code ); }

# Usage     : my ($file, $err) = log_place($self [, $setting])
# Purpose   : Where the kit logs, with aapp.logFile set so in the repository's config, or not set.
# Returns   : (the file, or '' for none; what was warned).
sub log_place
{
    my ( $self, $setting ) = @_;
    $self->run_cmd( 'git', 'config', '--unset-all', 'aapp.logFile' );
    $self->ok_cmd( 'git', 'config', 'aapp.logFile', $setting ) if defined $setting;
    my $r = $self->perl_call( {}, 'AAPP::Logger', 'log_file' );
    return ( $r->{ret}[0] // '', $r->{err} );
}

sub test_log_place_by_install
{
    my ($self) = @_;
    my $git  = Cwd::realpath('.git');
    my $away = "$self->{scratch}/away.$$";
    my $sys  = "$away/etc";
    my $user = "$away/user";
    File::Path::make_path( $sys, $user );
    local $ENV{AAPP_SYS_CONF_DIR}  = $sys;
    local $ENV{AAPP_USER_CONF_DIR} = $user;

    $self->eq_or_die( ( log_place( $self, $_->[0] ) )[0], $_->[1], "home install, git config: $_->[2]" )
        foreach [ 'aapp.log', "$git/aapp.log", 'a relative path' ], [ "$git/other.log", "$git/other.log", 'a path in the git folder' ], [ undef, '', 'unset' ], [ '', '', 'empty' ];
    foreach my $outside ( "$away/out.log", '../out.log', "$git/../out.log" ) {
        my ( $file, $err ) = log_place( $self, $outside );
        $self->true_or_die( $file eq '' && $err =~ /not in the repository's git folder/, "home install, git config: '$outside' is not used, with a warning", "$file $err" );
    }
    AAPP::Tests::write_text( "$user/main.conf", "[aapp]\nlogFile = $away/mine.log\n" );
    $self->eq_or_die( ( log_place( $self, 'aapp.log' ) )[0], "$away/mine.log", "home install: the user's main.conf names any path" );

    local $ENV{AAPP_SYSTEM_PREFIX} = "$away/usr";
    local $ENV{AAPP_SYS_LOG_DIR}   = "$away/log";
    AAPP::Tests::write_text( do { File::Path::make_path("$away/usr/share/aapp-kit/lib/AAPP"); "$away/usr/share/aapp-kit/lib/AAPP/JSON.pm" }, "1;\n" );
    $self->eq_or_die( ( log_place( $self, $_ ) )[0], "$away/log/kit.log", 'system install: one file, whatever git config and the user say' ) foreach 'aapp.log', '', undef;
    $self->perl_call( {}, 'AAPP::HookDispatcher', '_log_default' );
    $self->true_or_die( $self->run_cmd( 'git', 'config', 'aapp.logFile' )->{exit} != 0, 'and a hook run writes no setting' );
    AAPP::Tests::write_text( "$sys/main.conf", "[aapp]\nlogFile = $away/admin.log\n" );
    $self->eq_or_die( ( log_place( $self, 'aapp.log' ) )[0], "$away/admin.log", "system install: the system's main.conf names another" );
    return 1;
}

sub test_log_in_accented_folder
{
    my ($self) = @_;
    my $dir = "$self->{scratch}/caf\x{e9} \x{17e}.$$";
    utf8::encode($dir);
    File::Path::make_path($dir);
    my $r = $self->in_dir( $dir, sub { $self->init_repo(); $self->ok_cmd( 'git', 'config', 'aapp.logFile', 'aapp.log' ); return logging( $self, 'AAPP::Logger::print_msg(1, "hello", 0);' ); } );
    $self->eq_or_die( $r->{err}, '', 'no warning' );
    $self->match_or_die( AAPP::Tests::read_text("$dir/.git/aapp.log"), qr/^\S+ caf---\.\S+ \S+ \d+ \[ NOTICE \] hello$/m, 'the log is written' );
    return 1;
}

sub test_log_refuses_link
{
    my ($self) = @_;
    $self->ok_cmd( 'git', 'config', 'aapp.logFile', 'linked.log' );
    AAPP::Tests::write_text( '.git/target', "mine\n" );
    symlink( 'target', '.git/linked.log' ) or die "cannot link: $!\n";
    my $r = logging( $self, 'AAPP::Logger::print_msg(1, "one", 0); AAPP::Logger::log_event("demo", "two", {}); AAPP::Logger::print_msg(1, "three", 0);' );
    $self->eq_or_die( "$r->{exit} $r->{out}", "0 [ NOTICE ] one\n[ NOTICE ] three\n", 'the command goes on', $r->{err} );
    $self->eq_or_die( AAPP::Tests::read_text('.git/target'), "mine\n", 'the file behind the link is untouched' );
    $self->match_or_die( $r->{err}, qr/\A\[ WARN   \] Cannot write the log \S*linked\.log [^\n]*\n\z/, 'one warning' );
    return 1;
}

sub test_log_line_fields
{
    my ($self) = @_;
    $self->ok_cmd( 'git', 'config', 'aapp.logFile', 'fields.log' );
    my $r = logging( $self, '$AAPP::Logger::command = "demo"; AAPP::Logger::print_msg(1, "one\n   two", 0); AAPP::Logger::log_event("demo", "ev", { text => "a  b\nc" }); AAPP::Logger::clear_events();' );
    my @lines = split( /\n/, AAPP::Tests::read_text('.git/fields.log') );
    $self->eq_or_die( scalar(@lines), 2, 'a message of two lines and an event are one entry each', $r->{err} );
    my $user = getpwuid($>);
    my $repo = $self->lib_call( 'paths', 'repository_name' )->{ret}[0];
    my @first;
    foreach my $line (@lines) {
        $self->match_or_die( $line, qr/^\d{4}-\d\d-\d\dT\d\d:\d\d:\d\dZ \Q$repo $user\E \d+ \[ [A-Z ]{6} \] /, 'time, repository, user, process, tag' );
        push @first, join( ' ', ( split( / /, $line ) )[ 1 .. 3 ] );
    }
    $self->eq_or_die( $first[0], $first[1], 'a message and an event have the same first fields' );
    $self->match_or_die( $lines[0], qr/\[ NOTICE \] \[ demo \] one\\n   two$/, 'a line break is written as \n' );
    my ($json) = $lines[1] =~ /\[ EVENT  \] (.*)$/;
    my ( $rc, $event ) = AAPP::JSON::decode( $json // '' );
    $self->eq_or_die( ref($event) eq 'HASH' ? $event->{data}{text} : '', "a  b\nc", "the event's JSON is unchanged" );
    return 1;
}

sub test_log_two_writers
{
    my ($self) = @_;
    $self->ok_cmd( 'git', 'config', 'aapp.logFile', 'two.log' );
    my $r = logging( $self, '$AAPP::Logger::verbosity = 1; open(STDOUT, ">", "/dev/null"); my $pid = fork(); my $w = $pid ? "A" : "B";'
            . ' AAPP::Logger::print_msg(1, "$w$_ " . ($w x 20000) . " end", 0) for 1 .. 60; waitpid($pid, 0) if $pid;' );
    $self->eq_or_die( $r->{exit}, 0, 'two writers', $r->{err} );
    my @lines = split( /\n/, AAPP::Tests::read_text('.git/two.log') );
    $self->eq_or_die( scalar(@lines), 120, "both writers' entries are there" );
    $self->true_or_die( !( grep { !/^(?:\S+ ){4}\[ NOTICE \] ([AB])\d+ \1{20000} end$/ } @lines ), 'each whole' );
    return 1;
}

AAPP::Tests::run_file(__FILE__) unless caller;

1;
