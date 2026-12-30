package AAPP::T::Core::Sync;

use strict;
use warnings;
use utf8;
use 5.026;

use Cwd ();
use File::Path ();
use AAPP::JSON  ();
use AAPP::Tests ();

# Each test_<name> sub is described by its line in lib/docs/core/sync.md. Run alone: prove -l t/core/sync.t

# Usage     : fixture($self)
# Purpose   : An initialized project with one commit.
# Returns   : 1
sub fixture { my ($self) = @_; return $self->init_project(); }

# Usage     : my ($origin, $upstream) = remotes($self)
# Purpose   : Two bare repositories inside the Git data, added as origin and upstream.
# Returns   : Their paths.
sub remotes
{
    my ($self) = @_;
    my @paths = map { Cwd::getcwd() . "/.git/$_.git" } qw(origin upstream);
    foreach my $i ( 0, 1 ) {
        $self->ok_cmd( 'git', 'init', '--bare', '-q', $paths[$i] );
        $self->ok_cmd( 'git', 'remote', 'add', (qw(origin upstream))[$i], $paths[$i] );
    }
    return @paths;
}

# Usage     : my $all = aapp_all($self, $ok, $verb, @args)
# Purpose   : Runs a sync verb (push, pull, sync); with $ok it must succeed, with 0 it must fail, with
#             undef either. Once the verb is ported, a known outcome logs its sync event: the action
#             (pull_push for sync), the remote when one is named, and ok or failed.
# Returns   : Its two streams together.
sub aapp_all
{
    my ( $self, $ok, $verb, @args ) = @_;
    $self->enable_log( Cwd::getcwd() ) if !@{ $self->{logs} // [] };
    my $r   = $self->verb_call( $verb, @args );
    my $all = $r->{out} . $r->{err};
    if ( defined $ok ) {
        $self->true_or_die( ( $r->{exit} == 0 ) == ( $ok ? 1 : 0 ), "aapp $verb @args " . ( $ok ? 'succeeds' : 'fails' ), "exit $r->{exit}: $all" );
        my %want = ( action => $verb eq 'sync' ? 'pull_push' : $verb, status => $ok ? 'ok' : 'failed' );
        $want{remote} = $args[0] if @args && $args[0] ne 'hook';
        $self->event_or_die( $r, 'sync', 'sync', %want );
    }
    return $all;
}

# Usage     : commit_in($self, $dir, $file, $text, $message)
# Purpose   : Appends text to a file of a checkout and commits it.
# Returns   : 1
sub commit_in
{
    my ( $self, $dir, $file, $text, $message ) = @_;
    AAPP::Tests::write_text( "$dir/$file", AAPP::Tests::read_text("$dir/$file") . $text );
    $self->ok_cmd( 'git', '-C', $dir, 'add', $file );
    $self->ok_cmd( 'git', '-C', $dir, 'commit', '-qm', $message );
    return 1;
}

# Usage     : my $name = branch_on($self, $bare, $branch)
# Purpose   : Whether a bare repository has the branch.
# Returns   : The branch name, or ''.
sub branch_on { my ( $self, $bare, $branch ) = @_; return $self->ok_cmd( 'git', '-C', $bare, 'branch', '--list', $branch )->{out} =~ s/[\s*]//gr; }

# Usage     : my $hook = on_sync_hook($self)
# Purpose   : A registered on-sync handler that prints its action, remote and event, and the envelope.
# Returns   : Its path.
sub on_sync_hook
{
    my ($self) = @_;
    my $hook = Cwd::getcwd() . '/mock_on_sync.sh';
    AAPP::Tests::write_text( $hook,
        "#!/usr/bin/env bash\nINPUT=\"\$(cat)\"\necho \"HOOK_INVOKED: action=\$AAPP_ACTION remote=\$AAPP_REMOTE event=\$AAPP_EVENT\"\necho \"HOOK_PAYLOAD: \$INPUT\"\n" );
    chmod( 0755, $hook ) or die "cannot chmod the hook: $!\n";
    AAPP::Tests::write_registry( AAPP::Tests::registry_line( 'on-sync', $hook, 10, 'gate' ) );
    return $hook;
}

# Usage     : refused_before_transfer($self, $verb, $origin)
# Purpose   : '<verb> nosuch' exits 1 naming the remote and 'aapp help <verb>', logs no sync event and
#             leaves the remote without the kit branches.
# Returns   : 1
sub refused_before_transfer
{
    my ( $self, $verb, $origin ) = @_;
    $self->enable_log( Cwd::getcwd() ) if !@{ $self->{logs} // [] };
    my $r   = $self->verb_call( $verb, 'nosuch' );
    my $all = $r->{out} . $r->{err};
    $self->true_or_die( $r->{exit} == 1, "$verb nosuch exits 1", $all );
    $self->match_or_die( $all, qr/<remote> 'nosuch' is not accepted; see 'aapp help \Q$verb\E'/, 'naming the remote and the help' );
    $self->no_event_or_die( $r, 'sync', 'sync' );
    $self->eq_or_die( branch_on( $self, $origin, 'plans' ), '', 'nothing reached the remote' );
    return 1;
}

sub test_init_seeds_sync_defaults
{
    my ($self) = @_;
    my %want = ( 'aapp.remote' => 'origin', 'aapp.syncWorktrees' => 'plans agents githooks', 'aapp.pullStrategy' => 'ff-only', 'aapp.syncStrategy' => 'builtin' );
    $self->eq_or_die( $self->ok_cmd( 'git', 'config', $_ )->{out}, "$want{$_}\n", $_ ) for sort keys %want;
    return 1;
}

sub test_push_pull_sync_round_trip
{
    my ($self) = @_;
    my ( $origin, $upstream ) = remotes($self);
    commit_in( $self, '.plans',  'test.md', "test plan\n", 'add test plan' );
    commit_in( $self, '.agents', 'test.md', "test rule\n", 'add test rule' );
    $self->match_or_die( aapp_all( $self, 1, 'push' ), qr/All AAPP worktrees pushed successfully/, 'push succeeds' );
    $self->eq_or_die( branch_on( $self, $origin, 'plans' ),  'plans',  'the remote has plans' );
    $self->eq_or_die( branch_on( $self, $origin, 'agents' ), 'agents', 'and agents' );
    $self->eq_or_die( $self->ok_cmd( 'git', '-C', '.plans', 'rev-parse', '--abbrev-ref', '@{u}' )->{out}, "origin/plans\n", 'with upstream tracking' );

    my $clone = Cwd::getcwd() . '/.git/tmp_clone';
    $self->ok_cmd( 'git', 'clone', '-q', $origin, '-b', 'plans', $clone );
    commit_in( $self, $clone, 'test.md', "updated from clone\n", 'update plan from remote' );
    $self->ok_cmd( 'git', '-C', $clone, 'push', '-q', 'origin', 'plans' );
    aapp_all( $self, 1, 'pull' );
    $self->match_or_die( AAPP::Tests::read_text('.plans/test.md'), qr/updated from clone/, 'pull fast-forwards' );

    commit_in( $self, $clone, 'test.md', "remote line 2\n", 'update remote line 2' );
    $self->ok_cmd( 'git', '-C', $clone, 'push', '-q', 'origin', 'plans' );
    commit_in( $self, '.agents', 'test.md', "local agent rule\n", 'local agent update' );
    aapp_all( $self, 1, 'sync' );
    $self->match_or_die( AAPP::Tests::read_text('.plans/test.md'), qr/remote line 2/, 'sync pulls' );

    AAPP::Tests::write_text( '.plans/test.md', AAPP::Tests::read_text('.plans/test.md') . "uncommitted dirty content\n" );
    $self->match_or_die( aapp_all( $self, 0, $_ ), qr/Pre-flight check failed/, "a dirty worktree stops $_" ) for qw(pull sync);
    $self->ok_cmd( 'git', '-C', '.plans', 'checkout', '--', 'test.md' );

    aapp_all( $self, 1, 'push', 'upstream' );
    $self->eq_or_die( branch_on( $self, $upstream, 'plans' ), 'plans', 'push <remote> chooses the remote' );

    $self->ok_cmd( 'git', 'config', 'aapp.syncWorktrees', 'plans' );
    my $out = aapp_all( $self, undef, 'push' );
    $self->true_or_die( $out =~ m{\.plans/} && $out !~ m{\.agents/}, 'aapp.syncWorktrees chooses what', $out );
    return 1;
}

sub test_hook_strategy_and_precedence
{
    my ($self) = @_;
    remotes($self);
    $self->true_or_die(
        index( aapp_all( $self, 0, 'push', 'hook' ),
            'aapp.syncStrategy=hook but this machine has no executable handler registered for on-sync. Register one: aapp hooks add <path> event on-sync' ) >= 0,
        'the hook strategy without a handler is refused'
    );
    my $hook = on_sync_hook($self);
    $self->ok_cmd( 'git', 'config', '--unset', 'aapp.syncStrategy' );
    $self->enable_log( Cwd::getcwd() ) if !@{ $self->{logs} // [] };
    my $r   = $self->verb_call('push');
    my $out = $r->{out} . $r->{err};
    $self->true_or_die( $r->{exit} == 0, 'push through the hook succeeds', $out );
    $self->event_or_die( $r, 'hook', 'dispatch', name => $hook, step => 'on-sync', called => 1, status => 'ok' );
    $self->match_or_die( $out, qr/HOOK_INVOKED: action=push remote=origin event=on-sync/, 'the registered handler gets the action' );
    $self->true_or_die( AAPP::Tests::json_holds( $out, '"action": "push"' ) && $out =~ /"worktrees":/, 'and the envelope', $out );
    $self->ok_cmd( 'git', 'config', 'aapp.syncStrategy', 'builtin' );
    $out = aapp_all( $self, undef, 'push' );
    $self->true_or_die( $out !~ /HOOK_INVOKED/ && $out =~ /All AAPP worktrees pushed successfully/, 'git config overrides the registry', $out );
    $self->match_or_die( aapp_all( $self, undef, 'push', 'origin', 'hook' ), qr/HOOK_INVOKED: action=push remote=origin/, 'a CLI token overrides git config' );
    return 1;
}

sub test_push_remote_and_strategy
{
    my ($self) = @_;
    my ( $origin, $upstream ) = remotes($self);
    on_sync_hook($self);
    $self->ok_cmd( 'git', 'config', 'aapp.remote', 'upstream' );
    my $r   = $self->verb_call( 'push', 'origin', 'hook', 'json' );
    my $all = $r->{out} . $r->{err};
    $self->true_or_die( $r->{exit} == 0, 'push origin hook succeeds', $all );
    $self->match_or_die( $r->{err}, qr/HOOK_INVOKED: action=push remote=origin/, 'the handler gets the remote given, its lines on stderr under json' );
    my ( undef, $doc ) = AAPP::JSON::decode( $r->{out} );
    $self->true_or_die( ref($doc) eq 'HASH' && $doc->{remote} eq 'origin' && $doc->{strategy} eq 'hook' && $doc->{action} eq 'push', 'the result names the remote and strategy', $r->{out} );
    $self->true_or_die( ( grep { $_->{name} eq 'plans' && $_->{outcome} eq 'through the hook' } @{ $doc->{worktrees} } ) ? 1 : 0, 'and each worktree\'s outcome', $r->{out} );
    $self->match_or_die( aapp_all( $self, undef, 'push', 'hook' ), qr/HOOK_INVOKED: action=push remote=upstream/, 'push hook: the default remote with the hook strategy' );
    refused_before_transfer( $self, 'push', $origin );
    return 1;
}

sub test_pull_unknown_remote_refused
{
    my ($self) = @_;
    my ($origin) = remotes($self);
    refused_before_transfer( $self, 'pull', $origin );
    return 1;
}

sub test_sync_unknown_remote_refused
{
    my ($self) = @_;
    my ($origin) = remotes($self);
    refused_before_transfer( $self, 'sync', $origin );
    return 1;
}

# Usage     : script($path [, $body])
# Purpose   : Writes an executable script.
# Returns   : The path.
sub script
{
    my ( $path, $body ) = @_;
    File::Path::make_path( $path =~ s{/[^/]+\z}{}r );
    AAPP::Tests::write_text( $path, $body // "#!/bin/sh\nexit 0\n" );
    chmod( 0755, $path ) or die "cannot chmod $path: $!\n";
    return $path;
}

# Usage     : hooks_ok($self, @args)
# Purpose   : Runs 'aapp hooks …', which must succeed.
# Returns   : 1
sub hooks_ok
{
    my ( $self, @args ) = @_;
    my $r = $self->verb_call( 'hooks', @args );
    return $self->eq_or_die( $r->{exit}, 0, "hooks @args exits 0: $r->{out}$r->{err}" );
}

# Usage     : team_edit($self, $remote_path, sub { ... })
# Purpose   : A teammate's change: in a fresh clone of the remote's agents branch, 'code' gets the text of
#             the team's registry and returns the new one; everything there is committed and pushed.
# Returns   : 1
sub team_edit
{
    my ( $self, $remote, $code ) = @_;
    my $clone = Cwd::getcwd() . '/.git/teammate';
    File::Path::remove_tree($clone);
    $self->ok_cmd( 'git', 'clone', '-q', $remote, '-b', 'agents', $clone );
    my $file = "$clone/hooks/registry.tsv";
    my $text = $self->in_dir( $clone, sub { return $code->( AAPP::Tests::read_text($file) ); } );
    AAPP::Tests::write_text( $file, $text );
    $self->ok_cmd( 'git', '-C', $clone, 'add', '-A' );
    $self->ok_cmd( 'git', '-C', $clone, 'commit', '-qm', 'the team changes its hooks' );
    $self->ok_cmd( 'git', '-C', $clone, 'push', '-q', 'origin', 'agents' );
    return 1;
}

# Usage     : my @lines = said($all, qr/After the pull/)
# Purpose   : The lines of an output that match.
# Returns   : The lines.
sub said { my ( $all, $what ) = @_; return grep { $_ =~ $what } split( /\n/, $all ); }

sub test_pull_names_registry_changes
{
    my ($self) = @_;
    my ( $origin, $upstream ) = remotes($self);
    my $pulled = qr/After the pull/;
    hooks_ok( $self, 'add', script('.agents/hooks/gate.sh'), 'event', 'pre-done' );
    hooks_ok( $self, 'add', script('.agents/hooks/old.sh'),  'event', 'post-done' );
    aapp_all( $self, 1, 'push' );
    aapp_all( $self, 1, 'push', 'upstream' );
    $self->eq_or_die( scalar( said( aapp_all( $self, 1, 'pull' ), $pulled ) ), 0, 'nothing is named when the registries agree' );

    my $add_line = sub {
        my ( $text, $event, $name ) = @_;
        script("hooks/$name");
        return $text . AAPP::Tests::registry_line( $event, "hooks/$name", 10, 'gate' ) =~ s{\thooks/}{\t.agents/hooks/}r;
    };
    team_edit( $self, $origin, sub {
        my ($text) = @_;
        $text =~ s/^(pre-done\t.*\t)10\tgate$/${1}900\tgate/m or die "no gate line\n";
        $text =~ s/^post-done\t.*\n//m or die "no old line\n";
        return $add_line->( $text, 'pre-start', 'new.sh' );
    } );
    my $before = AAPP::Tests::registry_text();
    foreach my $verb (qw(pull sync)) {
        my @lines = said( aapp_all( $self, 1, $verb ), $pulled );
        my $all   = join( "\n", @lines );
        $self->eq_or_die( scalar(@lines), 3, "$verb names each difference once: $all" );
        $self->match_or_die( $all, qr{'origin'.*not registered: pre-start \.agents/hooks/new\.sh\. .*: aapp hooks add$}m,  "$verb: the new hook and its command" );
        $self->match_or_die( $all, qr{'origin'.*another hash, timeout or mode.*: pre-done \.agents/hooks/gate\.sh\. .*: aapp hooks add$}m, "$verb: the changed one" );
        $self->match_or_die( $all, qr{'origin'.*still runs here: post-done \.agents/hooks/old\.sh\. .*: aapp hooks remove \.agents/hooks/old\.sh event post-done$}m, "$verb: the removed one" );
    }
    $self->eq_or_die( AAPP::Tests::registry_text(), $before, "the machine's registry is as it was" );

    hooks_ok( $self, 'add' );
    hooks_ok( $self, 'remove', '.agents/hooks/old.sh', 'event', 'post-done' );
    hooks_ok( $self, 'add', script("$self->{scratch}/own.sh"), 'event', 'post-done', 'local' );
    $self->eq_or_die( scalar( said( aapp_all( $self, 1, 'pull' ), $pulled ) ), 0, 'nothing once they agree, a local hook apart' );

    aapp_all( $self, 1, 'push', 'upstream' );
    team_edit( $self, $upstream, sub { return $add_line->( $_[0], 'pre-freeze', 'second.sh' ); } );
    my @lines = said( aapp_all( $self, 1, 'pull', 'upstream' ), $pulled );
    $self->true_or_die( @lines == 1 && $lines[0] =~ /'upstream'.*pre-freeze/, 'a second remote is named', "@lines" );
    hooks_ok( $self, 'add' );

    my $carrier = "#!/bin/sh\ncat >/dev/null\n[ \"\$AAPP_ACTION\" = push ] || git -C .agents pull -q --ff-only \"\$AAPP_REMOTE\" agents\n";
    hooks_ok( $self, 'add', script( '.agents/hooks/carry.sh', $carrier ), 'event', 'on-sync' );
    aapp_all( $self, 1, 'push', 'origin', 'builtin' );
    team_edit( $self, $origin, sub { return $add_line->( $_[0], 'pre-refine', 'third.sh' ); } );
    @lines = said( aapp_all( $self, 1, 'pull', 'hook' ), $pulled );
    $self->true_or_die( @lines == 1 && $lines[0] =~ /pre-refine/, 'the same when an on-sync handler moves the files', "@lines" );

    $self->ok_cmd( 'git', 'config', 'aapp.syncWorktrees', 'plans' );
    $self->eq_or_die( scalar( said( aapp_all( $self, 1, 'pull', 'origin', 'builtin' ), $pulled ) ), 0, 'nothing when .agents is not synced' );
    return 1;
}

sub test_push_names_changed_hooks
{
    my ($self) = @_;
    my ($origin) = remotes($self);
    my $named = qr/The push to|The script of a hook/;
    my $gate  = script('.agents/hooks/gate.sh');
    hooks_ok( $self, 'add', $gate, 'event', 'pre-done', 'timeout', '900' );
    hooks_ok( $self, 'add', script('.agents/hooks/note.sh'), 'event', 'post-done' );
    my @lines = said( aapp_all( $self, 1, 'push' ), $named );
    $self->true_or_die( @lines == 2 && !( grep { !/The push to 'origin' adds a hook to the team's registry/ } @lines ), 'a first push names every hook', "@lines" );
    $self->eq_or_die( scalar( said( aapp_all( $self, 1, 'push' ), $named ) ), 0, 'nothing when no hook changed' );

    script( $gate, "#!/bin/sh\n# changed\nexit 0\n" );
    $self->ok_cmd( 'git', '-C', '.agents', 'commit', '-qam', 'change the gate' );
    @lines = said( aapp_all( $self, 1, 'push' ), $named );
    $self->true_or_die( @lines == 1 && $lines[0] =~ m{pre-done \Q$gate\E.*: aapp hooks add \Q$gate\E event pre-done timeout 900$}, 'a script not registered again is named with its command, and the push succeeds', "@lines" );

    hooks_ok( $self, 'add', $gate, 'event', 'pre-done', 'timeout', '900' );
    hooks_ok( $self, 'remove', '.agents/hooks/note.sh', 'event', 'post-done' );
    hooks_ok( $self, 'add', script('.agents/hooks/start.sh'), 'event', 'pre-start' );
    my $all = join( "\n", said( aapp_all( $self, 1, 'push' ), $named ) );
    $self->match_or_die( $all, qr/changes a hook in the team's registry: pre-done/,       'a changed line of the commits to be pushed' );
    $self->match_or_die( $all, qr/removes a hook from the team's registry: post-done/, 'a removed one' );
    $self->match_or_die( $all, qr/adds a hook to the team's registry: pre-start/,         'an added one' );

    team_edit( $self, $origin, sub { return $_[0] =~ s/^(pre-start\t.*\t)10\tgate$/${1}20\tgate/mr; } );
    $self->eq_or_die( scalar( said( aapp_all( $self, 1, 'sync' ), $named ) ), 0, 'nothing for a hook sync has just pulled' );

    hooks_ok( $self, 'add', script('.agents/hooks/last.sh'), 'event', 'pre-freeze' );
    $self->ok_cmd( 'git', 'config', 'aapp.syncWorktrees', 'plans' );
    $self->eq_or_die( scalar( said( aapp_all( $self, 1, 'push' ), $named ) ), 0, 'nothing when .agents is not synced' );
    $self->ok_cmd( 'git', 'config', 'aapp.syncWorktrees', 'plans agents githooks' );
    hooks_ok( $self, 'add', script( '.agents/hooks/carry.sh', "#!/bin/sh\ncat >/dev/null\n" ), 'event', 'on-sync' );
    @lines = said( aapp_all( $self, 1, 'push', 'hook' ), $named );
    $self->true_or_die( ( grep {/adds a hook to .*: pre-freeze/} @lines ) == 1, 'named too when an on-sync handler pushes', "@lines" );
    return 1;
}

AAPP::Tests::run_file(__FILE__) unless caller;

1;
