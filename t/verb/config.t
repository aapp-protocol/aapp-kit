package AAPP::T::Verb::Config;

use strict;
use warnings;
use utf8;
use 5.026;

use Cwd        ();
use File::Path ();
use AAPP::Constants     qw(RETURN_OK RETURN_FAIL);
use AAPP::JSON          ();
use AAPP::SystemInstall ();
use AAPP::Tests         ();

# Each test_<name> sub is described by its line in lib/docs/verbs/config.md. Run alone: prove -l t/verb/config.t

# Usage     : my $m = place($self, $name [, $installed])
# Purpose   : A repository of its own, entered, with settings folders and a system prefix of its own; a system
#             kit when 'installed'. The environment names them until the test ends.
# Returns   : { top, repo, system, user }: the test's folder, the checkout and the two main.conf paths.
sub place
{
    my ( $self, $name, $installed ) = @_;
    my $top = "$self->{scratch}/$name";
    File::Path::make_path("$top/shop");
    chdir("$top/shop") or die "cannot enter $top/shop: $!\n";
    $self->init_repo();
    $self->ok_cmd( 'git', 'commit', '--allow-empty', '-qm', 'one' );
    @ENV{qw(AAPP_SYS_CONF_DIR AAPP_USER_CONF_DIR AAPP_SYSTEM_PREFIX)} = ( "$top/etc", "$top/user", "$top/usr" );
    if ($installed) {
        File::Path::make_path("$top/usr/share/aapp-kit/lib/AAPP");
        AAPP::Tests::write_text( "$top/usr/share/aapp-kit/lib/AAPP/JSON.pm", "1;\n" );
    }
    return { top => $top, repo => Cwd::realpath("$top/shop"), system => "$top/etc/main.conf", user => "$top/user/main.conf" };
}

# Usage     : my $said = config($self, 0, 'set', $key, $value)
# Purpose   : Runs 'aapp config' and checks its exit code.
# Returns   : What it printed.
sub config
{
    my ( $self, $exit, @args ) = @_;
    my $r = $self->verb_call( 'config', @args );
    $self->eq_or_die( $r->{exit}, $exit, "config @args: $r->{out}$r->{err}" );
    return "$r->{out}$r->{err}";
}

# Usage     : my $value = git_value($self, $key)
# Purpose   : What the project's git config holds for a setting.
# Returns   : Its values, a line each; '' when it is not set.
sub git_value { my ( $self, $key ) = @_; return $self->run_cmd( 'git', 'config', '--get-all', "aapp.$key" )->{out}; }

# Usage     : my $text = text_of($file)
# Purpose   : A file's text.
# Returns   : The text; '' when there is no file.
sub text_of { my ($file) = @_; return -e $file ? AAPP::Tests::read_text($file) : ''; }

# Usage     : my $answer = as_root($self, $m, $owner, @args)
# Purpose   : Runs 'aapp config' as root with a system kit there (AAPP::T::Core::SystemInstall's machine): each
#             .git belongs to user id 'owner'. A git that notes who started it stands first in the path.
# Returns   : { exit, said, record, git }: the switches made, and the ids of the processes that ran git.
sub as_root
{
    my ( $self, $m, $owner, @args ) = @_;
    require "$self->{kit}/t/core/system_install.t";
    my $machine = $self->in_dir( $m->{top}, sub { return AAPP::T::Core::SystemInstall::machine('machine'); } );
    my ( $file, $user, $uid ) = @{ $machine->{sys} }{qw(file user_by_id set_uid)};
    my $home = $ENV{HOME};
    $machine->{sys}{file}       = sub { my @s = $file->(@_); @s[ 2, 3 ] = ( $owner, $owner ) if @s && $_[0] =~ m{/\.git\z}; return @s; };
    $machine->{sys}{user_by_id} = sub { my @u = $user->(@_); $u[7] = $home if @u; return @u; };
    $machine->{sys}{set_uid}    = sub { my $ok = $uid->(@_); $machine->{sys}{run}->("process $$ is $_[0]") if $ok; return $ok; };
    AAPP::T::Core::SystemInstall::fill( $machine->{kit}, 'the system kit' );

    my $bin = "$m->{top}/bin";
    if ( !-d $bin ) {
        my ($git) = grep { -x $_ } map {"$_/git"} split( /:/, $ENV{PATH} );
        File::Path::make_path($bin);
        AAPP::Tests::write_text( "$bin/git", "#!/bin/sh\necho \$PPID >> '$bin/log'\nexec '$git' \"\$@\"\n" );
        chmod( 0755, "$bin/git" ) or die "cannot chmod the git: $!\n";
    }
    AAPP::Tests::write_text( "$bin/log", '' );
    local $AAPP::Config::system_only = 1;    # as root_run sets it before the command
    local $ENV{PATH} = "$bin:$ENV{PATH}";
    my $r = AAPP::T::Core::SystemInstall::on( $machine, sub { return $self->perl_call( {}, 'AAPP::Runner', 'call_module', 'AAPP::Runner::Config', @args ); } );
    my %ran = map { $_ => 1 } split( ' ', text_of("$bin/log") );
    return { rc => $r->{ret}[0], said => "$r->{out}$r->{err}", record => text_of( $machine->{record} ), git => join( ' ', sort keys %ran ) };
}

sub test_config_set_places
{
    my ($self) = @_;
    local %ENV = %ENV;
    my $home = place( $self, 'home' );
    config( $self, 0, 'set', 'integrate',      'ff' );
    config( $self, 0, 'set', 'aapp.aiNotes',   'true' );
    config( $self, 0, 'set', 'Changelogmode',  'commit' );
    $self->eq_or_die( join( '', map { git_value( $self, $_ ) } qw(integrate aiNotes changelogMode) ), "ff\ntrue\ncommit\n", 'on a home install each kind of key goes to git config' );
    $self->true_or_die( !-e $home->{user} && !-e $home->{system}, 'and no main.conf is made' );
    config( $self, 0, 'set', 'aiNotes',   'false', 'user' );
    config( $self, 0, 'set', 'integrate', 'hook',  'user', 'all' );
    $self->eq_or_die( text_of( $home->{user} ), "[aapp \"repo:$home->{repo}\"]\naiNotes = false\n\n[aapp]\nintegrate = hook\n", "'user' and 'all'" );
    config( $self, 0, 'add', 'allowPath', $_ ) foreach '/srv/a', '/srv/b';
    $self->eq_or_die( git_value( $self, 'allowPath' ), "/srv/a\n/srv/b\n", "'add' puts one more" );
    config( $self, 0, 'set', 'allowPath', '/srv/c' );
    $self->eq_or_die( git_value( $self, 'allowPath' ), "/srv/c\n", "'set' gives one in place of both" );
    config( $self, 0, 'set', 'testCommand', $_ ), $self->eq_or_die( git_value( $self, 'testCommand' ), "$_\n", "the value '$_' is taken as it is" ) foreach 'all', 'repo', '', 'make "x" # y';

    my $other = "$home->{top}/other";
    $self->ok_cmd( 'git', 'init', '-q', $other );
    $self->in_dir( $home->{top}, sub {
        config( $self, 0, 'set', 'bodyMaxLen', '9', 'user', 'all' );
        config( $self, 0, 'set', 'docs', 'false', 'repo', $other );
        $self->match_or_die( config( $self, 1, 'set', 'docs', 'false' ), qr/No repository here; name one with 'repo <path>'/, 'outside a repository one is named' );
    } );
    $self->match_or_die( text_of( $home->{user} ), qr/^\[aapp\]\nintegrate = hook\nbodyMaxLen = 9$/m, "'all' works outside a repository" );
    $self->eq_or_die( $self->ok_cmd( 'git', '-C', $other, 'config', 'aapp.docs' )->{out} . git_value( $self, 'docs' ), "false\n", "'repo' writes to that repository alone" );

    my @refused = (
        [ qr/'all' is for a main\.conf/,            'set', 'docs',      'false', 'all' ],
        [ qr/'all' and 'repo' exclude each other/,  'set', 'aiNotes',   'true',  'user', 'all', 'repo', $other ],
        [ qr/one place: 'system' or 'user'/,        'set', 'aiNotes',   'true',  'user', 'system' ],
        [ qr/project's git config only/,            'set', 'docs',      'false', 'user' ],
        [ qr/needs a value after the key/,          'set', 'docs' ],
        [ qr/Unknown argument 'more'/,              'set', 'docs',      'false', 'more' ],
        [ qr/takes one value; use 'set'/,           'add', 'integrate', 'ff' ],
        [ qr/must be one of squash, ff/,            'set', 'integrate', 'merge' ],
        [ qr/git config --worktree aapp\.aiAgent/,  'set', 'aiAgent',   'x' ],
        [ qr/Unknown setting 'nope'/,               'unset', 'nope' ],
    );
    my $before = text_of('.git/config') . text_of( $home->{user} );
    foreach my $case (@refused) {
        my ( $why, @args ) = @{$case};
        $self->match_or_die( config( $self, 1, @args ), $why, "config @args says why" );
    }
    $self->eq_or_die( text_of('.git/config') . text_of( $home->{user} ), $before, 'and nothing is written' );

    my $system = place( $self, 'system', 1 );
    config( $self, 0, 'set', 'aiNotes', 'true' );
    $self->eq_or_die( git_value( $self, 'aiNotes' ), "true\n", 'on a system install a key that is not guarded still goes to git config' );
    foreach my $where (qw(project user)) {
        $self->match_or_die( config( $self, 1, 'set', 'integrate', 'ff', $where ), qr/counts from the system's main\.conf only/, "a guarded key with '$where' refuses" );
    }
    my $r = as_root( $self, $system, 1000, 'set', 'integrate', 'squash', 'repo', $system->{repo} );
    $r = as_root( $self, $system, 1000, 'set', 'integrate', 'ff', 'all' ) if $r->{rc} == RETURN_OK;
    $self->eq_or_die( $r->{rc}, RETURN_OK, "root sets a guarded key: $r->{said}" );
    $self->eq_or_die( text_of( $system->{system} ), "[aapp \"repo:$system->{repo}\"]\nintegrate = squash\n\n[aapp]\nintegrate = ff\n", "in the system's file, for one repository or all" );
    return 1;
}

sub test_config_unset_project
{
    my ($self) = @_;
    local %ENV = %ENV;
    $self->init_project();
    my $repo = Cwd::getcwd();
    my $etc  = "$self->{scratch}/unset/etc";
    @ENV{qw(AAPP_SYS_CONF_DIR AAPP_SYSTEM_PREFIX)} = ( $etc, "$self->{scratch}/unset/usr" );
    File::Path::make_path( $etc, "$ENV{AAPP_SYSTEM_PREFIX}/share/aapp-kit/lib/AAPP" );
    AAPP::Tests::write_text( "$ENV{AAPP_SYSTEM_PREFIX}/share/aapp-kit/lib/AAPP/JSON.pm", "1;\n" );
    AAPP::Tests::write_text( "$etc/main.conf", "[aapp]\nintegrate = squash\n" );
    $self->ok_cmd( 'git', 'config', 'aapp.integrate', 'manual' );
    my $line = sub { return $self->verb_call('status')->{out} =~ /Settings that do not count/ ? 'named' : 'none'; };
    $self->eq_or_die( $line->(), 'named', 'aapp status names the value that is not read' );
    $self->match_or_die( config( $self, 0, 'unset', 'integrate', 'project' ), qr/aapp\.integrate is taken out of the git config of \Q$repo\E/, 'unset says where' );
    $self->eq_or_die( git_value( $self, 'integrate' ), '', 'the value is gone' );
    $self->eq_or_die( text_of("$etc/main.conf"), "[aapp]\nintegrate = squash\n", "the system's file is as it was" );
    $self->eq_or_die( $line->(), 'none', 'and so is the line' );
    $self->match_or_die( config( $self, 0, 'unset', 'integrate', 'project' ), qr/is not set in/, 'a second time it says there is none' );
    return 1;
}

sub test_config_set_prints_sudo_line
{
    my ($self) = @_;
    local %ENV = %ENV;
    my $m    = place( $self, "sudo it's", 1 );
    my $aapp = "$ENV{AAPP_SYSTEM_PREFIX}/bin/aapp";
    my $repo = $m->{repo} =~ s/'/'\\''/gr;
    my $line = "sudo $aapp config set testCommand 'make \"all\"; true' repo '$repo'";
    $self->ok_cmd( 'git', 'worktree', 'add', '-q', "$m->{top}/linked" );
    foreach my $dir ( $m->{repo}, "$m->{top}/linked" ) {
        my $said = $self->in_dir( $dir, sub { return config( $self, 1, 'set', 'testCommand', 'make "all"; true' ); } );
        $self->true_or_die( index( $said, "Only root writes $m->{system}. Run: $line" ) >= 0, "the whole line, from $dir", $said );
    }
    my $said = config( $self, 1, 'add', 'allowPath', '/srv/data', 'system', 'all' );
    $self->true_or_die( index( $said, "Run: sudo $aapp config add allowPath /srv/data system all" ) >= 0, "with the place and 'all' as given", $said );
    $said = config( $self, 1, 'unset', 'integrate' );
    $self->true_or_die( index( $said, "config unset integrate repo '$repo'" ) >= 0, 'unset too', $said );
    $self->true_or_die( !-e $m->{system}, 'nothing is written' );

    place( $self, 'no kit' );
    $said = config( $self, 1, 'set', 'integrate', 'ff', 'system' );
    $self->true_or_die( $said =~ /has no system install, so edit that file as root/ && $said !~ /sudo/, 'without a system install no such line is printed', $said );
    return 1;
}

sub test_config_as_root
{
    my ($self) = @_;
    local %ENV = %ENV;
    my $m = place( $self, 'root', 1 );
    foreach my $args ( [ 'set', 'integrate', 'ff' ], [ 'set', 'docs', 'false' ], [ 'set', 'aiNotes', 'true', 'user' ], [ 'set', 'aiNotes', 'true', 'user', 'all' ], [ 'unset', 'integrate' ] ) {
        my $r = as_root( $self, $m, 1000, @{$args} );
        $self->eq_or_die( $r->{rc}, RETURN_FAIL, "config @{$args} refuses" );
        $self->match_or_die( $r->{said}, qr/'repo <path>'/, "config @{$args} names 'repo'" );
        $self->eq_or_die( "$r->{git}$r->{record}", '', "config @{$args} runs no git and is no other user" );
    }
    my $r = as_root( $self, $m, 1000, 'set', 'integrate', 'ff', 'repo', $m->{repo} );
    $self->eq_or_die( "$r->{rc} $r->{git}", RETURN_OK . ' ', "the system's file is written without git: $r->{said}" );

    $r = as_root( $self, $m, 1000, 'set', 'docs', 'false', 'repo', $m->{repo} );
    $self->eq_or_die( $r->{rc} . git_value( $self, 'docs' ), RETURN_OK . "false\n", "git config is written: $r->{said}" );
    my ($owner) = $r->{record} =~ /^run process (\d+) is 1000$/m;
    $self->eq_or_die( $r->{git}, $owner // 'none', "by the process of the project's owner alone" );
    $r = as_root( $self, $m, 1000, 'set', 'docs', 'false', 'repo', $m->{top} );
    $self->match_or_die( $r->{said}, qr/is no main checkout/, 'a folder that is no main checkout refuses' );
    $self->eq_or_die( "$r->{rc}$r->{git}", RETURN_FAIL, 'without a git run' );
    return 1;
}

sub test_config_get_and_list
{
    my ($self) = @_;
    local %ENV = %ENV;
    my $m = place( $self, 'get', 1 );
    File::Path::make_path( $ENV{AAPP_SYS_CONF_DIR} );
    AAPP::Tests::write_text( $m->{system}, "[aapp]\nintegrate = squash\nallowPath = /srv/a\nallowPath = /srv/b\n" );
    $self->ok_cmd( 'git', 'config', 'aapp.integrate',           'ff' );
    $self->ok_cmd( 'git', 'config', 'aapp.testCommand',         'evil' );
    $self->ok_cmd( 'git', 'config', 'aapp.companion.Lib.path',  '/srv/lib' );

    $self->eq_or_die( config( $self, 0, 'get', 'integrate' ), "aapp.integrate = squash\n   from: $m->{system}, for every repository\n   not read: ff (git config)\n", 'the value, its origin and the one that is not read' );
    $self->eq_or_die( config( $self, 0, 'get', 'aapp.testCommand' ), "aapp.testCommand is not set\n   not read: evil (git config)\n", 'a value that does not count is no value' );
    $self->eq_or_die( config( $self, 0, 'get', 'governance' ), "aapp.governance is not set; the default is hitl\n", 'the default' );
    $self->match_or_die( config( $self, 1, 'get', 'nope' ), qr/Unknown setting 'nope'; 'aapp config list all' names them/, 'an unknown key refuses' );

    my $list = config( $self, 0, 'list' );
    $self->true_or_die( index( $list, $_ ) >= 0, "list has: $_", $list ) foreach "aapp.integrate = squash  ($m->{system}, for every repository)\n   not read: ff (git config)\n", "aapp.testCommand  (not set)\n   not read: evil", "aapp.allowPath = /srv/a", "aapp.allowPath = /srv/b", 'aapp.companion.Lib.path = /srv/lib  (git config)';
    $self->true_or_die( $list !~ /aapp\.governance /, 'but none that is not set' );
    $self->match_or_die( config( $self, 0, 'list', 'all' ), qr/^aapp\.governance = hitl  \(default\)$/m, "'all' adds the defaults" );

    my ( $rc, $doc ) = AAPP::JSON::decode( $self->verb_call( 'config', 'get', 'integrate', 'json' )->{out} );
    $self->eq_or_die( "$rc $doc->{key} @{ $doc->{values} } $doc->{source} $doc->{default} $doc->{unread}[0]{source} @{ $doc->{unread}[0]{values} }", RETURN_OK . ' aapp.integrate squash system:global manual repository ff', 'get as json' );
    ( $rc, $doc ) = AAPP::JSON::decode( $self->verb_call( 'config', 'list', 'json' )->{out} );
    my ($allow) = grep { $_->{key} eq 'aapp.allowPath' } @{ $doc->{settings} };
    $self->eq_or_die( "@{ $allow->{values} }", '/srv/a /srv/b', 'list as json' );

    local $ENV{AAPP_PLUGIN_STEP} = 'issue.log';
    $self->eq_or_die( $self->run_aapp( 'config', @{$_} )->{exit}, 0, "a plugin step may run 'config $_->[0]'" ) foreach [ 'get', 'integrate' ], ['list'];
    my $r = $self->run_aapp( 'config', 'set', 'docs', 'false' );
    $self->true_or_die( $r->{exit} == 1 && "$r->{out}$r->{err}" =~ /cannot run during a plugin step/, "but not 'config set'", "$r->{out}$r->{err}" );
    return 1;
}

AAPP::Tests::run_file(__FILE__) unless caller;

1;
