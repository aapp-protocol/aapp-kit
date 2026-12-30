package AAPP::T::Verb::Hooks;

use strict;
use warnings;
use utf8;
use 5.026;

use Cwd        ();
use File::Path ();
use Digest::SHA ();
use AAPP::Constants ();
use AAPP::JSON  ();
use AAPP::SystemInstall ();
use AAPP::Tests ();

# The team's registry, in the .agents worktree.
our $TEAM = '.agents/hooks/registry.tsv';

# Each test_<name> sub is described by its line in lib/docs/verbs/hooks.md. Run alone: perl -Ilib t/verb/hooks.t

sub fixture
{
    my ($self) = @_;
    $self->init_project();
    $self->hookless();
    return 1;
}

# Usage     : my $path = handler($self, $name, $body)
# Purpose   : An executable handler in the scratch folder.
# Returns   : Its absolute path.
sub handler
{
    my ( $self, $name, $body ) = @_;
    my $path = "$self->{scratch}/$name";
    AAPP::Tests::write_text( $path, $body );
    chmod( 0755, $path ) or die "cannot chmod $path: $!\n";
    return $path;
}

# Usage     : registered([$event, $path, $mode], ...)
# Purpose   : Makes these handlers, with a timeout of 10, the machine's whole registry.
# Returns   : 1
sub registered
{
    my (@hooks) = @_;
    AAPP::Tests::write_registry( join( '', map { AAPP::Tests::registry_line( $_->[0], $_->[1], 10, $_->[2] ) } @hooks ) );
    return 1;
}

sub test_hooks_bare_advisory
{
    my ($self) = @_;
    my $r = $self->verb_call('hooks');
    $self->eq_or_die( $r->{exit}, 0, 'a bare hooks exits 0' );
    $self->match_or_die( $r->{out}, qr/aapp hooks <word>: list, events, test, add, remove; see 'aapp help hooks'/, 'it answers the advisory, naming its words' );
    return 1;
}

sub test_hooks_list_states
{
    my ($self) = @_;
    my $ok      = handler( $self, 'ok.sh',   "#!/bin/sh\nexit 0\n" );
    my $missing = join( "\t", 'post-done', '.agents/hooks/gone.sh', 'sha256:' . ( '0' x 64 ), '', '' );
    my $file    = AAPP::Tests::write_registry( AAPP::Tests::registry_line( 'pre-freeze', $ok, 10, 'gate' ) . "$missing\n" . AAPP::Tests::registry_line( 'post-start', $ok, 10, 'local' ) );
    my $r       = $self->verb_call( 'hooks', 'list' );
    $self->eq_or_die( $r->{exit}, 0, "hooks list exits 0: $r->{err}" );
    $self->match_or_die( $r->{out}, qr/AAPP Lifecycle Hooks \(\Q$file\E\)/, "the machine's registry is named" );
    $self->match_or_die( $r->{out}, qr/pre-freeze\s+->\s+\Q$ok\E\s+\[gate, 10s\] \(✅ VALID\)/, 'a valid hook with its mode and timeout' );
    $self->match_or_die( $r->{out}, qr/post-done\s+->\s+\.agents\/hooks\/gone\.sh\s+\[notify, 10s\] \(❌ MISSING\)/, 'a missing one, its blank mode notify for post-*' );
    $self->match_or_die( $r->{out}, qr/post-start\s+->\s+\Q$ok\E\s+\[local, 10s\] \(✅ VALID\)/, "a hook of one's own" );
    $self->match_or_die( $r->{out}, qr/Hook Samples|Reference Samples/, 'the samples' );
    my $j = $self->verb_call( 'hooks', 'list', 'json' );
    $self->eq_or_die( $j->{exit}, 0, "hooks list json exits 0: $j->{err}" );
    my ( $rc, $doc ) = AAPP::JSON::decode( $j->{out} );
    $self->true_or_die( $rc && ref($doc) eq 'HASH', 'one JSON document', $j->{out} );
    my @hooks = @{ $doc->{hooks} // [] };
    $self->eq_or_die( join( ',', map {"$_->{event}:$_->{mode}:$_->{timeout}:$_->{state}"} @hooks ), 'pre-freeze:gate:10:valid,post-done:notify:10:missing,post-start:local:10:valid', 'the hooks in the data' );
    $self->match_or_die( $j->{out}, qr/"timeout": 10,/, 'timeout is a number', $j->{out} );
    $self->true_or_die( ref( $doc->{samples} ) eq 'HASH', 'the samples in the data' );
    return 1;
}

sub test_hooks_test_sets_dry_run
{
    my ($self) = @_;
    my $seen = "$self->{scratch}/seen";
    my $h    = handler( $self, 'dry.sh', "#!/bin/sh\ncat > '$seen.json'\necho \"DRY=\${AAPP_DRY_RUN:-unset}\" > '$seen.env'\nexit 0\n" );
    registered( [ 'pre-start', $h, 'gate' ] );
    my $r = $self->verb_call( 'hooks', 'test', 'pre-start', 'P-7' );
    $self->eq_or_die( $r->{exit}, 0, "hooks test exits 0: $r->{err}" );
    $self->true_or_die( AAPP::Tests::json_holds( AAPP::Tests::read_text("$seen.json"), '"dry_run": true' ), 'the payload carries dry_run', AAPP::Tests::read_text("$seen.json") );
    $self->eq_or_die( AAPP::Tests::read_text("$seen.env"), "DRY=1\n", 'AAPP_DRY_RUN=1 in its environment' );
    $self->match_or_die( "$r->{out}$r->{err}", qr/Handlers ran with dry_run set; a handler that ignores it acts for real\./, 'the command says it' );
    my $j = $self->verb_call( 'hooks', 'test', 'pre-start', 'json' );
    my ( $rc, $doc ) = AAPP::JSON::decode( $j->{out} );
    $self->true_or_die( $rc && ref($doc) eq 'HASH', 'under json one document', $j->{out} );
    $self->eq_or_die( join( ',', map {"$_->{source}:$_->{mode}:$_->{status}"} @{ $doc->{handlers} // [] } ), 'registry:gate:ok', 'the handlers in the data' );
    return 1;
}

sub test_hooks_test_unknown_event_refused
{
    my ($self) = @_;
    my $r = $self->verb_call( 'hooks', 'test', 'pre-nothing' );
    $self->eq_or_die( $r->{exit}, 1, 'an event outside the catalog is refused' );
    $self->match_or_die( "$r->{out}$r->{err}", qr/<event> 'pre-nothing' is not accepted; see 'aapp help hooks'/, 'by its check' );
    return 1;
}

sub test_hooks_status_switch_events
{
    my ($self) = @_;
    my $seen = "$self->{scratch}/switch";
    my $h    = handler( $self, 'switch.sh', "#!/bin/sh\ncat >> '$seen.json'\nexit 0\n" );
    registered( map { [ $_, $h, 'notify' ] } qw(post-implemented post-reopened) );
    foreach my $event (qw(post-implemented post-reopened)) {
        my $r = $self->verb_call( 'hooks', 'test', $event, 'P-7' );
        $self->eq_or_die( $r->{exit}, 0, "$event is in the catalog: $r->{out}$r->{err}" );
    }
    my $list = $self->verb_call( 'hooks', 'list' );
    $self->match_or_die( $list->{out}, qr/post-implemented\s+->.*\n.*post-reopened\s+->/, 'both listed', $list->{out} );
    return 1;
}

# Usage     : my $path = project_script($path, $body)
# Purpose   : Writes an executable script inside the project.
# Returns   : The path as given.
sub project_script
{
    my ( $path, $body ) = @_;
    File::Path::make_path( $path =~ s{/[^/]+\z}{}r );
    AAPP::Tests::write_text( $path, $body // "#!/bin/sh\nexit 0\n" );
    chmod( 0755, $path ) or die "cannot chmod $path: $!\n";
    return $path;
}

# Usage     : my $line = line_of($path, $event, $timeout, $mode)
# Purpose   : The registry line a script must get, its hash taken here.
# Returns   : The line, with its end.
sub line_of
{
    my ( $path, $event, $timeout, $mode ) = @_;
    return join( "\t", $event, $path, 'sha256:' . Digest::SHA->new(256)->addfile( $path, 'b' )->hexdigest, $timeout, $mode ) . "\n";
}

# Usage     : my $lines = lines($text)
# Purpose   : A registry's hooks, without its comments.
# Returns   : The text.
sub lines { return join( '', grep { !/^#/ } split( /^/, $_[0] ) ); }

# Usage     : my $text = team()
# Purpose   : The hooks of the team's registry.
# Returns   : The text; '' without the file.
sub team { return -f $TEAM ? lines( AAPP::Tests::read_text($TEAM) ) : ''; }

# Usage     : my $text = here()
# Purpose   : The hooks of this machine's registry.
# Returns   : The text.
sub here { return lines( AAPP::Tests::registry_text() ); }

# Usage     : my $sha = agents_head($self)
# Purpose   : The last commit of .agents, to see whether a command made one.
# Returns   : The id.
sub agents_head { my ($self) = @_; return $self->ok_cmd( 'git', '-C', '.agents', 'rev-parse', 'HEAD' )->{out}; }

# Usage     : my $all = hooks_ok($self, @args)
# Purpose   : Runs 'aapp hooks …', which must succeed.
# Returns   : Its two streams together.
sub hooks_ok
{
    my ( $self, @args ) = @_;
    my $r = $self->verb_call( 'hooks', @args );
    $self->eq_or_die( $r->{exit}, 0, "hooks @args exits 0: $r->{out}$r->{err}" );
    return $r->{out} . $r->{err};
}

# Usage     : refused($self, qr/why/, @args)
# Purpose   : Runs 'aapp hooks …', which must refuse with that text and leave both registries, .agents and
#             its history as they were.
# Returns   : 1
sub refused
{
    my ( $self, $why, @args ) = @_;
    my $state = sub { return join( '|', here(), team(), agents_head($self), $self->ok_cmd( 'git', '-C', '.agents', 'status', '--porcelain', '-uall' )->{out} ); };
    my $before = $state->();
    my $r      = $self->verb_call( 'hooks', @args );
    $self->eq_or_die( $r->{exit}, 1, "hooks @args is refused: $r->{out}$r->{err}" );
    $self->match_or_die( "$r->{out}$r->{err}", $why, "hooks @args says why" );
    $self->eq_or_die( $state->(), $before, "hooks @args writes nothing" );
    return 1;
}

# Usage     : unmounted($self, sub { ... })
# Purpose   : Runs the code while the .agents worktree is away.
# Returns   : 1
sub unmounted
{
    my ( $self, $code ) = @_;
    rename( '.agents', '.agents.away' ) or die "cannot move .agents: $!\n";
    my $ok    = eval { $code->(); 1 };
    my $error = $@;
    rename( '.agents.away', '.agents' ) or die "cannot bring .agents back: $!\n";
    die $error if !$ok;
    return 1;
}

sub test_hooks_add
{
    my ($self) = @_;
    my $gate = project_script('.agents/hooks/gate.sh');
    AAPP::Tests::write_text( '.agents/hooks/other.txt', "not the hook\n" );
    $self->ok_cmd( 'git', 'config', 'aapp.aiAttribution', 'strict' );
    $self->ok_cmd( 'git', 'config', '--unset-all', 'core.hooksPath' );
    my $all = hooks_ok( $self, 'add', $gate, 'event', 'pre-done' );
    $self->true_or_die( $all =~ /pre-done  \Q$gate\E \[gate, 10s\]/ && $all !~ /not committed/, 'it says what is registered', $all );
    $self->eq_or_die( here(), line_of( $gate, 'pre-done', 10, 'gate' ), "the machine's line has the script's hash and the defaults" );
    $self->eq_or_die( team(), here(), "the team's is the same" );
    $self->match_or_die( AAPP::Tests::registry_text(), qr/\A# \Q@{[ Cwd::getcwd() ]}\E\n/, "the machine's file names its project" );
    $self->eq_or_die( $self->ok_cmd( 'git', '-C', '.agents', 'show', '--name-only', '--format=%s', 'HEAD' )->{out},
        "rules(agents): register hook gate.sh for pre-done\n\nhooks/gate.sh\nhooks/registry.tsv\n", 'the commit holds the script and the line, no more' );

    project_script( $gate, "#!/bin/sh\n# changed\nexit 0\n" );
    hooks_ok( $self, 'add', $gate, 'event', 'post-done' );
    hooks_ok( $self, 'add', Cwd::getcwd() . "/$gate", 'event', 'pre-done', 'timeout', '900', 'mode', 'notify' );
    $self->eq_or_die( here(), line_of( $gate, 'pre-done', 900, 'notify' ) . line_of( $gate, 'post-done', 10, 'notify' ), 'adding again replaces the line, by an absolute path too; post-* is notify' );
    $self->eq_or_die( team(), here(), "in the team's too" );

    my $code = project_script('tools/check.sh');
    $all = hooks_ok( $self, 'add', $code, 'event', 'pre-freeze' );
    $self->match_or_die( $all, qr{'tools/check\.sh' is not committed as it is on disk}, 'an uncommitted script of the code branch gives a warning' );
    $self->ok_cmd( 'git', 'add', $code );
    $self->ok_cmd( 'git', 'commit', '-qm', 'add the check', '--no-verify' );
    $self->true_or_die( hooks_ok( $self, 'add', $code, 'event', 'pre-freeze' ) !~ /not committed/, 'a committed one gives none' );
    $self->in_dir( 'tools', sub { hooks_ok( $self, 'add', 'check.sh', 'event', 'pre-freeze', 'json' ); } );
    $self->eq_or_die( scalar( grep {/^pre-freeze\t/} split( /\n/, here() ) ), 1, 'named from a folder below, it is the same script' );

    AAPP::Tests::write_text( 'tools/plain.sh', "#!/bin/sh\n" );
    my $outside = handler( $self, 'outside.sh', "#!/bin/sh\n" );
    refused( $self, qr/registered for an event/,                   'add', $gate );
    refused( $self, qr/Unknown event 'pre-nothing'/,               'add', $gate, 'event', 'pre-nothing' );
    refused( $self, qr/'block' is not one of: gate, notify/,       'add', $gate, 'event', 'pre-done', 'mode', 'block' );
    refused( $self, qr/'local' is not one of/,                     'add', $gate, 'event', 'pre-done', 'mode', 'local' );
    refused( $self, qr/timeout '0'/,                               'add', $gate, 'event', 'pre-done', 'timeout', '0' );
    refused( $self, qr/Unknown argument 'gate'/,                   'add', $gate, 'event', 'pre-done', 'gate' );
    refused( $self, qr/needs the script's path/,                   'add', 'event', 'pre-done' );
    refused( $self, qr/does not exist/,                            'add', '.agents/hooks/none.sh', 'event', 'pre-done' );
    refused( $self, qr/is not executable/,                         'add', 'tools/plain.sh', 'event', 'pre-done' );
    refused( $self, qr/outside the project.*'local'/,              'add', $outside, 'event', 'pre-done' );
    AAPP::Tests::write_text( $TEAM, AAPP::Tests::read_text($TEAM) . "# an edit\n" );
    refused( $self, qr/registry\.tsv has uncommitted edits/, 'add', $gate, 'event', 'pre-start' );
    $self->ok_cmd( 'git', '-C', '.agents', 'checkout', '-q', '--', 'hooks/registry.tsv' );
    my $before = here();
    unmounted( $self, sub {
        my $r = $self->verb_call( 'hooks', 'add', $code, 'event', 'pre-start' );
        $self->true_or_die( $r->{exit} == 1 && "$r->{out}$r->{err}" =~ /\.agents worktree is not mounted/, 'an unmounted .agents refuses', "$r->{out}$r->{err}" );
    } );
    $self->eq_or_die( here(), $before, 'and writes nothing' );
    return 1;
}

sub test_hooks_add_in_linked_worktree
{
    my ($self) = @_;
    my $seen = "$self->{scratch}/linked";
    my $hook = project_script( '.agents/hooks/linked.sh', "#!/bin/sh\npwd > '$seen'\n" );
    $self->ok_cmd( 'git', 'worktree', 'add', '-q', '.workspace/side', '-b', 'side' );
    my $side = Cwd::getcwd() . '/.workspace/side';
    $self->in_dir( $side, sub {
        hooks_ok( $self, 'add', $hook, 'event', 'pre-start' );
        hooks_ok( $self, 'test', 'pre-start' );
    } );
    $self->eq_or_die( here(), line_of( $hook, 'pre-start', 10, 'gate' ), "it is in the main checkout's registry, by the same path" );
    $self->eq_or_die( AAPP::Tests::read_text($seen), "$side\n", 'and runs in the linked worktree' );
    return 1;
}

sub test_hooks_add_local
{
    my ($self) = @_;
    my $own  = handler( $self, 'own.sh', "#!/bin/sh\nexit 0\n" );
    my $mine = project_script('tools/mine.sh');
    my $head = agents_head($self);
    hooks_ok( $self, 'add', $own, 'event', 'post-commit', 'local' );
    unmounted( $self, sub { hooks_ok( $self, 'add', $mine, 'event', 'pre-done', 'timeout', '5', 'local' ); } );
    hooks_ok( $self, 'add', $own, 'event', 'on-pickup', 'local' );
    $self->eq_or_die( here(), line_of( $own, 'post-commit', 10, 'local' ) . line_of( $mine, 'pre-done', 5, 'local' ) . line_of( $own, 'on-pickup', 10, 'local' ),
        "each is in the machine's registry, one outside the project by its absolute path" );
    $self->true_or_die( !-e $TEAM && agents_head($self) eq $head, "not in the team's, and nothing is committed" );

    refused( $self, qr/'local' hook cannot be registered for on-start/, 'add', $own, 'event', 'on-start', 'local' );
    refused( $self, qr/exclude each other/, 'add', $own, 'event', 'pre-done', 'mode', 'gate', 'local' );
    chmod( 0644, $mine ) or die "cannot chmod $mine: $!\n";
    refused( $self, qr/is not executable/, 'add', $mine, 'event', 'pre-done', 'local' );
    $self->ok_cmd( 'git', 'config', 'aapp.allowLocalHooks', 'false' );
    refused( $self, qr/aapp\.allowLocalHooks is false/, 'add', $own, 'event', 'post-done', 'local' );
    return 1;
}

sub test_hooks_remove
{
    my ($self) = @_;
    my ( $gate, $own ) = ( project_script('.agents/hooks/gate.sh'), handler( $self, 'own.sh', "#!/bin/sh\nexit 0\n" ) );
    hooks_ok( $self, 'add', $gate, 'event', $_ ) foreach qw(pre-done pre-start pre-freeze);
    hooks_ok( $self, 'add', $own, 'event', 'pre-done', 'local' );
    my %line = map { $_ => line_of( $gate, $_, 10, 'gate' ) } qw(pre-done pre-start pre-freeze);
    my $local = line_of( $own, 'pre-done', 10, 'local' );

    hooks_ok( $self, 'remove', $gate, 'event', 'pre-done' );
    $self->eq_or_die( here(), "$line{'pre-start'}$line{'pre-freeze'}$local", 'only that line goes from the machine' );
    $self->eq_or_die( team(), "$line{'pre-start'}$line{'pre-freeze'}", "and from the team's" );
    $self->eq_or_die( $self->ok_cmd( 'git', '-C', '.agents', 'show', '--name-only', '--format=%s', 'HEAD' )->{out},
        "rules(agents): remove hook gate.sh for pre-done\n\nhooks/registry.tsv\n", 'which is committed' );
    $self->true_or_die( -x $gate, 'the script stays' );

    my $head = agents_head($self);
    hooks_ok( $self, 'remove', $own, 'event', 'pre-done' );
    $self->eq_or_die( here(), "$line{'pre-start'}$line{'pre-freeze'}", 'a local one goes' );
    $self->eq_or_die( agents_head($self), $head, 'without a commit' );

    AAPP::Tests::write_text( $TEAM, $line{'pre-freeze'} );
    $self->ok_cmd( 'git', '-C', '.agents', 'commit', '-qam', 'the team took one out', '--no-verify' );
    $head = agents_head($self);
    unlink($gate);
    hooks_ok( $self, 'remove', $gate, 'event', 'pre-start' );
    $self->eq_or_die( here(), $line{'pre-freeze'}, "one gone from the team's already leaves the machine's, its script gone too" );
    $self->eq_or_die( agents_head($self), $head, 'without a commit' );
    refused( $self, qr/No hook '\Q$gate\E' is registered for pre-start/, 'remove', $gate, 'event', 'pre-start' );
    refused( $self, qr/registered for an event/,                         'remove', $gate );
    return 1;
}

sub test_hooks_add_from_team
{
    my ($self) = @_;
    refused( $self, qr/has no \.agents\/hooks\/registry\.tsv\. Register a hook with: aapp hooks add <path> event <event>/, 'add' );
    my ( $gate, $note ) = map { project_script(".agents/hooks/$_.sh") } qw(gate note);
    hooks_ok( $self, 'add', $gate, 'event', 'pre-done' );
    hooks_ok( $self, 'add', $note, 'event', 'post-done' );
    my ( $wanted, $head ) = ( team(), agents_head($self) );
    $self->match_or_die( hooks_ok( $self, 'add' ), qr/Every hook of the team's registry is registered/, 'nothing to do is no failure' );

    my $local = AAPP::Tests::registry_line( 'post-start', $note, 10, 'local' );
    AAPP::Tests::write_registry( AAPP::Tests::registry_line( 'pre-done', $gate, 99, 'gate' ) . $local );
    my $all = hooks_ok( $self, 'add' );
    $self->true_or_die( $all =~ /pre-done  \Q$gate\E \[gate, 10s\]/ && $all =~ /post-done  \Q$note\E \[notify, 10s\]/, 'each is named', $all );
    $self->eq_or_die( here(), ( split( /^/, $wanted ) )[0] . $local . ( split( /^/, $wanted ) )[1], "a missing and a changed one are the team's now; a local one stays" );
    $self->eq_or_die( agents_head($self) . team(), $head . $wanted, "the team's registry is as it was, without a commit" );

    AAPP::Tests::write_registry('');
    project_script( $note, "#!/bin/sh\n# another\n" );
    refused( $self, qr/Nothing is registered.*post-done  \Q$note\E: the script is not the team's/s, 'add' );
    return 1;
}

# Usage     : my $m = system_machine($self, $name, $owner, %env)
# Purpose   : A machine with a system kit whose commands run as root (AAPP::T::Core::SystemInstall): the
#             project's .git belongs to user id 'owner', the hooks folder is made. A process that becomes
#             another user notes its process id. A user's home is the sandbox's.
# Returns   : The machine; its record tells which process was whose.
sub system_machine
{
    my ( $self, $name, $owner ) = @_;
    require "$self->{kit}/t/core/system_install.t";
    my $m = AAPP::T::Core::SystemInstall::machine($name);
    my ( $file, $uid ) = @{ $m->{sys} }{qw(file set_uid)};
    $m->{sys}{file}    = sub { my @s = $file->(@_); @s[ 2, 3 ] = ( $owner, $owner ) if @s && $_[0] =~ m{/\.git\z}; return @s; };
    my ( $user, $home ) = ( $m->{sys}{user_by_id}, $ENV{HOME} );
    $m->{sys}{user_by_id} = sub { my @u = $user->(@_); $u[7] = $home if @u; return @u; };
    $m->{sys}{set_uid} = sub { my $ok = $uid->(@_); $m->{sys}{run}->("process $$ is $_[0]") if $ok; return $ok; };
    AAPP::T::Core::SystemInstall::fill( $m->{kit}, 'the system kit' );
    return $m;
}

sub test_hooks_add_on_system_install
{
    my ($self) = @_;
    my $gate = project_script('.agents/hooks/gate.sh');
    my $repo = Cwd::getcwd();
    my $m    = $self->in_dir( $self->{scratch}, sub { return system_machine( $self, "machine.$$", 1000 ); } );
    my $etc  = "$self->{scratch}/machine.$$/etc";
    local $ENV{AAPP_SYS_CONF_DIR} = $etc;

    # A git that notes which process started it.
    my $bin = "$self->{scratch}/bin.$$";
    my ($git) = grep { -x $_ } map {"$_/git"} split( /:/, $ENV{PATH} );
    project_script( "$bin/git", "#!/bin/sh\necho \$PPID >> '$bin/log'\nexec '$git' \"\$@\"\n" );

    my $as_root = sub {
        my ( $caller, @args ) = @_;
        AAPP::Tests::write_text( $m->{record}, '' );
        AAPP::Tests::write_text( "$bin/log",   '' );
        local $AAPP::Config::system_only = 1;    # as root_run sets it before the command
        local $ENV{PATH} = "$bin:$ENV{PATH}";
        local @ENV{qw(SUDO_UID HOME)} = ( $caller, $ENV{HOME} );
        delete local $ENV{SUDO_UID} if !defined $caller;
        return AAPP::T::Core::SystemInstall::on( $m, sub { return $self->perl_call( {}, 'AAPP::Runner', 'call_module', 'AAPP::Runner::Hooks', @args ); } );
    };
    my $said = sub { return "$_[0]{out}$_[0]{err}"; };

    my $r = $as_root->( 1000, 'add', $gate, 'event', 'pre-done' );
    $self->true_or_die( !-e $TEAM && $said->($r) =~ m{\Q$etc\E/hooks is missing.*/usr/bin/aapp upgrade system}s, 'a missing hooks folder refuses, naming the upgrade', $said->($r) );

    AAPP::T::Core::SystemInstall::on( $m, sub { return AAPP::SystemInstall::hooks_folder(); } );
    my $user = $m->{sys}{euid};
    $m->{sys}{euid} = sub { return 1000; };
    AAPP::T::Core::SystemInstall::on( $m, sub { refused( $self, qr{changed by root only\. Run: sudo \Q$m->{prefix}\E/bin/aapp hooks add \Q$gate\E event pre-done timeout 20$}m, 'add', $gate, 'event', 'pre-done', 'timeout', '20' ); } );
    $m->{sys}{euid} = $user;

    my $place = sub { return AAPP::T::Core::SystemInstall::on( $m, sub { return AAPP::Tests::registry_place(); } ); };
    foreach my $case ( [ 1000, 'pre-done', 'behind sudo' ], [ undef, 'pre-start', 'root without a caller' ] ) {
        my ( $caller, $event, $what ) = @{$case};
        my $mask = umask(077);
        $r = $as_root->( $caller, 'add', $gate, 'event', $event );
        umask($mask);
        $self->eq_or_die( $r->{ret}[0], AAPP::Constants::RETURN_OK(), "$what: registered: " . $said->($r) );
        my $record = AAPP::Tests::read_text( $m->{record} );
        my ($project) = $record =~ /^run process (\d+) is 1000$/m;
        my ($kit)     = $record =~ /^run process (\d+) is 990$/m;
        $self->true_or_die( $project && $kit && $project != $kit && $record !~ /\bis 0$/m, "$what: one process is the project's owner, one is 'aapp'", $record );
        my %parents = map { $_ => 1 } split( ' ', AAPP::Tests::read_text("$bin/log") );
        $self->eq_or_die( join( ' ', sort keys %parents ), $project, "$what: only the owner's process runs git" );
        $self->match_or_die( lines( AAPP::Tests::read_text( $place->() ) ), qr/^\Q@{[ line_of( $gate, $event, 10, 'gate' ) ]}\E/m, "$what: the machine's registry has the line" );
        $self->eq_or_die( sprintf( '%04o', ( stat( $place->() ) )[2] & 07777 ), '0644', "$what: readable by all, whatever the umask" );
    }
    $self->match_or_die( $place->(), qr{\A\Q$etc\E/hooks/}, "it lies in the system's settings folder" );
    $self->eq_or_die( team(), lines( AAPP::Tests::read_text( $place->() ) ), "the team's registry is the same" );

    $r = $as_root->( 1000, 'remove', $gate, 'event', 'pre-start' );
    $self->eq_or_die( lines( AAPP::Tests::read_text( $place->() ) ), line_of( $gate, 'pre-done', 10, 'gate' ), 'remove works the same way: ' . $said->($r) );
    $r = $as_root->( 1000, 'add', '.agents/hooks/none.sh', 'event', 'pre-done' );
    $self->match_or_die( $said->($r), qr/none\.sh' does not exist/, "the owner's process brings back a refusal" );
    $r = $self->in_dir( $self->{scratch}, sub { return $as_root->( 1000, 'add' ); } );
    $self->match_or_die( $said->($r), qr/must be run inside a Git repository/, 'outside a repository it refuses' );
    return 1;
}

AAPP::Tests::run_file(__FILE__) unless caller;
