package AAPP::T::Core::ConfigWriter;

use strict;
use warnings;
use utf8;
use 5.026;

use Cwd        ();
use File::Path ();
use AAPP::Config        ();
use AAPP::ConfigWriter  ();
use AAPP::Constants     qw(RETURN_OK RETURN_FAIL RETURN_DENY);
use AAPP::SystemInstall ();
use AAPP::Tests         ();

# Each test_<name> sub is described by its line in lib/docs/core/config_writer.md. Run alone: prove -l t/core/config_writer.t
# The suite never runs as root: who is running, who owns what and the switch of the user are passed in.

# Usage     : my $m = machine($self, $name [, $installed])
# Purpose   : A repository of its own, entered, with settings folders and a system prefix of its own; a system
#             kit when 'installed'. The environment names them until the test ends.
# Returns   : { repo, system, user, record }: the two main.conf paths, and the file the switches are noted in.
sub machine
{
    my ( $self, $name, $installed ) = @_;
    my $top = "$self->{scratch}/$name";
    File::Path::make_path("$top/shop");
    chdir("$top/shop") or die "cannot enter $top/shop: $!\n";
    $self->init_repo();
    @ENV{qw(AAPP_SYS_CONF_DIR AAPP_USER_CONF_DIR AAPP_SYSTEM_PREFIX)} = ( "$top/etc", "$top/user", "$top/usr" );
    if ($installed) {
        File::Path::make_path("$top/usr/share/aapp-kit/lib/AAPP");
        AAPP::Tests::write_text( "$top/usr/share/aapp-kit/lib/AAPP/JSON.pm", "1;\n" );
    }
    AAPP::Tests::write_text( "$top/record", '' );
    AAPP::Git::forget() if defined &AAPP::Git::forget;
    return { repo => Cwd::realpath("$top/shop"), system => "$top/etc/main.conf", user => "$top/user/main.conf", record => "$top/record" };
}

# Usage     : my ($rc, $message, $done) = as_root($machine, \%change, sub { … })
# Purpose   : Runs code as if root ran it on a machine where root owns every folder: 'owner' is the user and
#             group of each .git; other keys replace answers of %SYS. Switches go to the machine's record.
# Returns   : What the code returns.
sub as_root
{
    my ( $m, $change, $code ) = @_;
    my %more = %{$change};
    my ( $uid, $gid ) = @{ delete $more{owner} // [ 1000, 1000 ] };
    my $note = sub { open( my $fh, '>>', $m->{record} ) or die "cannot write $m->{record}: $!\n"; print {$fh} "@_\n"; close($fh); return 1; };
    my $last = sub { my ($word) = @_; return AAPP::Tests::read_text( $m->{record} ) =~ /.*^$word (\d+)$/ms ? $1 : 0; };
    local %AAPP::SystemInstall::SYS = (
        %AAPP::SystemInstall::SYS,
        euid       => sub { return 0; },
        user_by_id => sub { return $_[0] == 0 ? ( 'root', 'x', 0, 0, '', '', '', "$ENV{HOME}", '' ) : ( 'shop', 'x', $_[0], $_[0], '', '', '', "$ENV{HOME}", '' ); },
        members_of => sub { return; },
        folder     => sub { return ( 040755, 2, 0, 0 ); },
        file       => sub { my @s = lstat( $_[0] ); return @s ? ( @s[ 2, 3 ], $uid, $gid ) : (); },
        chown      => sub { return $note->( 'chown', "$_[0]:$_[1]" ); },
        set_groups => sub { return $note->( 'groups', @_ ); },
        set_gid    => sub { return $note->( 'gid', @_ ); },
        set_uid    => sub { return $_[0] == 0 ? undef : $note->( 'uid', @_ ); },
        ids        => sub { my ( $u, $g ) = map { $last->($_) } qw(uid gid); return ( $u, $u, $g, $g ); },
        %more,
    );
    return $code->();
}

# Usage     : my $text = after($machine, 'set', $key, $value, \%opt)
# Purpose   : Changes the user's main.conf, which must succeed.
# Returns   : The file's text; dies with the refusal.
sub after
{
    my ( $m, $action, @args ) = @_;
    my $opt = ref( $args[-1] ) ? pop(@args) : {};
    my ( $rc, $why ) = AAPP::ConfigWriter->can($action)->( @args, { place => 'user', %{$opt} } );
    die "$action @args: $why\n" if $rc != RETURN_OK;
    return AAPP::Tests::read_text( $m->{user} );
}

sub test_write_keeps_the_rest
{
    my ($self) = @_;
    local %ENV = %ENV;
    my $m    = machine( $self, 'keeps' );
    my $repo = $m->{repo};
    $self->eq_or_die( after( $m, 'set', 'integrate', 'ff', { all => 1 } ), "[aapp]\nintegrate = ff\n", 'a new file' );
    $self->eq_or_die( after( $m, 'set', 'aiNotes', 'true' ), "[aapp]\nintegrate = ff\n\n[aapp \"repo:$repo\"]\naiNotes = true\n", 'a new section for the current repository' );

    my $text = <<"EOF";
# our settings
[aapp]
\tIntegrate=ff   # as agreed
  allowPath = /srv/a ; data
allowPath = /srv/b
; the end of all

[aapp "repo:/srv/other"]
integrate = hook
[aapp "repo:$repo"]
# nothing yet

[aapp]
fixMaxFiles = 3
EOF
    my $put = sub { AAPP::Tests::write_text( $m->{user}, $text ); return 1; };
    my $is = sub {
        my ( $what, $from, $to, @change ) = @_;
        my $want = $text;
        $want =~ s/\Q$from\E/$to/ or die "no '$from' in the text\n";
        $put->();
        return $self->eq_or_die( after( $m, @change ), $want, $what );
    };
    $is->( 'the value alone changes, its comment stays', "\tIntegrate=ff   # as agreed\n", "\tIntegrate = squash   # as agreed\n", 'set', 'integrate', 'squash', { all => 1 } );
    $is->( 'a value for this repository in its section', "[aapp \"repo:$repo\"]\n", "[aapp \"repo:$repo\"]\nintegrate = manual\n", 'set', 'integrate', 'manual' );
    $is->( 'a new setting at the end of the last plain section', "fixMaxFiles = 3\n", "fixMaxFiles = 3\nfixMaxLines = 40\n", 'set', 'fixMaxLines', '40', { all => 1 } );
    $is->( 'one more value after the others', "allowPath = /srv/b\n", "allowPath = /srv/b\nallowPath = /srv/c\n", 'add', 'allowPath', '/srv/c', { all => 1 } );
    $is->( 'one value in place of several', "  allowPath = /srv/a ; data\nallowPath = /srv/b\n", "allowPath = /srv/c\n", 'set', 'allowPath', '/srv/c', { all => 1 } );
    $is->( 'unset takes out its lines only', "  allowPath = /srv/a ; data\nallowPath = /srv/b\n", '', 'unset', 'allowPath', { all => 1 } );
    $is->( 'one that is not there changes nothing', '# our', '# our', 'unset', 'governance', { all => 1 } );

    chmod( 0600, $m->{user} ) or die "cannot chmod: $!\n";
    $put->();
    after( $m, 'set', 'integrate', 'squash', { all => 1 } );
    $self->eq_or_die( sprintf( '%04o', ( stat( $m->{user} ) )[2] & 07777 ), '0600', 'the file keeps its mode' );
    AAPP::Tests::write_text( $m->{user}, "[aapp]\r\nintegrate = ff\r\naiNotes = true" );
    $self->eq_or_die( after( $m, 'set', 'bodyMaxLen', '5', { all => 1 } ), "[aapp]\r\nintegrate = ff\r\naiNotes = true\r\nbodyMaxLen = 5\r\n", 'line ends stay, a missing last one is made' );
    return 1;
}

sub test_write_reads_back
{
    my ($self) = @_;
    local %ENV = %ENV;
    my $m = machine( $self, 'back' );
    foreach my $value ( 'make test', 'make "all" # not a comment', '  spaces  ', 'a;b', 'C:\\tools\\make', '\\"', '"', '', "caf\x{e9} \x{17e}", '[x]', 'a = b' ) {
        after( $m, 'set', 'testCommand', $value, { all => 1 } );
        AAPP::Config::reset();
        $self->eq_or_die( AAPP::Config::get('aapp.testCommand'), $value, "'$value' comes back" );
    }
    my $text = AAPP::Tests::read_text( $m->{user} );
    my %job  = ( action => 'set', key => 'aapp.testCommand', repo => '', place => 'user' );
    my ( $rc, $why ) = AAPP::ConfigWriter::new_text( { %job, value => "a\nb = c" }, $text, 'main.conf' );
    $self->eq_or_die( $rc, RETURN_FAIL, 'a value the parser gives back otherwise is refused' );
    $self->match_or_die( $why, qr/^main\.conf could not hold this value of aapp\.testCommand/, 'naming the key' );
    return 1;
}

sub test_write_refusals
{
    my ($self) = @_;
    local %ENV = %ENV;
    my $m    = machine( $self, 'refuse', 1 );
    my $good = "[aapp]\naiNotes = true\n";
    my $user = { place => 'user', all => 1 };
    AAPP::Tests::write_text( do { File::Path::make_path( $ENV{AAPP_USER_CONF_DIR} ); $m->{user} }, $good );
    my $refused = sub {
        my ( $what, $like, $rc, $why ) = @_;
        $self->eq_or_die( $rc, RETURN_FAIL, "$what is refused" );
        return $self->match_or_die( $why, $like, "$what: the reason" );
    };
    $refused->( 'an unknown key',               qr/^Unknown setting 'nope'/,             AAPP::ConfigWriter::set( 'nope',        'x',      $user ) );
    $refused->( 'a value it does not take',     qr/must be true or false/,               AAPP::ConfigWriter::set( 'aiNotes',     'maybe',  $user ) );
    $refused->( 'a second value of a single one', qr/takes one value/,                   AAPP::ConfigWriter::add( 'aiNotes',     'true',   $user ) );
    $refused->( "a project's key in a main.conf", qr/project's git config only/,         AAPP::ConfigWriter::set( 'planId',      '5',      $user ) );
    $refused->( 'a key of one worktree',        qr/git config --worktree aapp\.aiModel/, AAPP::ConfigWriter::set( 'aiModel',     'x' ) );
    $refused->( "a guarded key in the user's file", qr/counts from the system's main\.conf only/, AAPP::ConfigWriter::set( 'integrate', 'ff', $user ) );
    $refused->( 'a guarded key in git config',  qr/counts from the system's main\.conf only/, AAPP::ConfigWriter::set( 'integrate', 'ff', { place => 'project' } ) );
    $refused->( "'all' for git config",         qr/for one repository/,                  AAPP::ConfigWriter::set( 'docs',        'false',  { all => 1 } ) );
    $refused->( 'an unknown place',             qr/is no place/,                         AAPP::ConfigWriter::set( 'aiNotes',     'true',   { place => 'world' } ) );

    $self->ok_cmd( 'git', 'commit', '--allow-empty', '-qm', 'one' );
    $self->ok_cmd( 'git', 'worktree', 'add', '-q', "$self->{scratch}/refuse/linked" );
    File::Path::make_path("$self->{scratch}/refuse/plain");
    $refused->( "$_ as repository", qr/is no main checkout/, AAPP::ConfigWriter::set( 'aiNotes', 'false', { place => 'user', repo => "$self->{scratch}/refuse/$_" } ) ) foreach qw(plain linked gone);
    $self->eq_or_die( AAPP::Tests::read_text( $m->{user} ), $good, 'the file is as it was' );

    AAPP::Tests::write_text( $m->{user}, "[aapp]\naiNotes true\n" );
    $refused->( 'a file that does not parse', qr/^\Q$m->{user}\E: line 2: .*Nothing was changed/s, AAPP::ConfigWriter::set( 'aiNotes', 'false', $user ) );
    $self->eq_or_die( AAPP::Tests::read_text( $m->{user} ), "[aapp]\naiNotes true\n", 'and left as it is' );
    AAPP::Tests::write_text( "$self->{scratch}/refuse/mine", $good );
    unlink( $m->{user} );
    symlink( "$self->{scratch}/refuse/mine", $m->{user} ) or die "cannot link: $!\n";
    $refused->( 'a file that is a link', qr/is a link/, AAPP::ConfigWriter::set( 'aiNotes', 'false', $user ) );
    $ENV{AAPP_USER_CONF_DIR} = "$self->{scratch}/refuse/there";
    symlink( "$self->{scratch}/refuse/plain", $ENV{AAPP_USER_CONF_DIR} ) or die "cannot link: $!\n";
    $refused->( 'a folder that is a link', qr/is a link/, AAPP::ConfigWriter::set( 'aiNotes', 'false', $user ) );
    $self->eq_or_die( AAPP::Tests::read_text("$self->{scratch}/refuse/mine") . join( ',', glob("$self->{scratch}/refuse/plain/*") ), $good, 'nothing behind a link is touched' );

    my $set = sub { return AAPP::ConfigWriter::set( 'integrate', 'ff', { all => 1 } ); };
    $refused->( 'a system folder everybody can write', qr/^Every user can write/, as_root( $m, { folder => sub { return ( 040777, 2, 0, 0 ); } }, $set ) );
    $refused->( "a system folder of another user's",   qr/^User shop can write/,  as_root( $m, { folder => sub { return ( 040755, 2, 1000, 0 ); } }, $set ) );
    $self->true_or_die( !-e $m->{system}, 'and no file is made there' );
    return 1;
}

sub test_two_writers
{
    my ($self) = @_;
    local %ENV = %ENV;
    my $m = machine( $self, 'two' );
    my @pids;
    foreach my $writer ( 1 .. 4 ) {
        my $pid = fork() // die "cannot fork: $!\n";
        if ( !$pid ) {
            my @rc = map { ( AAPP::ConfigWriter::add( 'allowPath', "/srv/$writer.$_", { place => 'user', all => 1 } ) )[0] } 1 .. 10;
            POSIX::_exit( ( grep { $_ != RETURN_OK } @rc ) ? 1 : 0 );
        }
        push @pids, $pid;
    }
    foreach my $pid (@pids) {
        waitpid( $pid, 0 );
        $self->eq_or_die( $?, 0, 'a writer succeeds' );
    }
    my @got = AAPP::Tests::read_text( $m->{user} ) =~ /^allowPath = (\S+)$/mg;
    $self->eq_or_die( join( ' ', sort @got ), join( ' ', sort map { my $w = $_; map {"/srv/$w.$_"} 1 .. 10 } 1 .. 4 ), 'every value is there' );
    $self->eq_or_die( join( ' ', map {s{.*/}{}r} glob("$ENV{AAPP_USER_CONF_DIR}/*") ), 'main.conf main.conf.lock', 'and no other file' );
    return 1;
}

sub test_effective_user
{
    my ($self) = @_;
    local %ENV = %ENV;
    my $m = machine( $self, 'who', 1 );
    my ( $rc, $why, $done ) = AAPP::ConfigWriter::set( 'integrate', 'squash' );
    $self->eq_or_die( "$rc $why", RETURN_DENY . " Only root writes $m->{system}.", 'a user is told that only root writes the file' );
    $self->eq_or_die( "$done->{place} $done->{repo} $done->{changed}", "system $m->{repo} 0", 'with the place and the repository' );
    $self->true_or_die( !-e $m->{system}, 'and nothing is written' );

    umask(077);
    ( $rc, $why, $done ) = as_root( $m, {}, sub { return AAPP::ConfigWriter::set( 'integrate', 'squash', { repo => $m->{repo} } ); } );
    $self->eq_or_die( "$rc $why", RETURN_OK . " aapp.integrate is set in $m->{system} for $m->{repo}: squash", 'root writes it' );
    $self->eq_or_die( AAPP::Tests::read_text( $m->{system} ), "[aapp \"repo:$m->{repo}\"]\nintegrate = squash\n", 'for that repository' );
    $self->eq_or_die( sprintf( '%04o %04o', map { ( stat($_) )[2] & 07777 } $m->{system}, $ENV{AAPP_SYS_CONF_DIR} ), '0644 0755', 'readable by all, whatever the umask' );
    $self->eq_or_die( AAPP::Tests::read_text( $m->{record} ), "chown 0:0\n", "the file is root's, and no user was switched to" );

    foreach my $case ( [ 'the system', 'integrate', 'ff', {} ], [ 'the user', 'aiNotes', 'true', { place => 'user' } ], [ "the user's all", 'aiNotes', 'true', { place => 'user', all => 1 } ], [ 'a project', 'docs', 'false', {} ] ) {
        my ( $what, $key, $value, $opt ) = @{$case};
        ( $rc, $why ) = as_root( $m, {}, sub { return AAPP::ConfigWriter::set( $key, $value, $opt ); } );
        $self->eq_or_die( $rc, RETURN_FAIL, "root must name the repository for $what" );
        $self->match_or_die( $why, qr/'repo <path>'/, "and is told how for $what" );
    }

    ($rc) = AAPP::ConfigWriter::set( 'aiNotes', 'true', { place => 'user' } );
    $self->eq_or_die( $rc, RETURN_OK, "a user writes the user's file" );
    ($rc) = AAPP::ConfigWriter::set( 'docs', 'false' );
    $self->eq_or_die( $rc . $self->ok_cmd( 'git', 'config', 'aapp.docs' )->{out}, RETURN_OK . "false\n", 'and git config' );
    $self->ok_cmd( 'git', 'config', '--add', 'aapp.allowPath', $_ ) foreach '/a', '/b';
    ( $rc, $why, $done ) = AAPP::ConfigWriter::unset( 'allowPath', { place => 'project' } );
    $self->eq_or_die( "$rc $done->{changed} " . $self->run_cmd( 'git', 'config', 'aapp.allowPath' )->{exit}, RETURN_OK . ' 1 1', 'a guarded value that is not read is cleared there' );
    ( $rc, $why, $done ) = AAPP::ConfigWriter::unset( 'allowPath', { place => 'project' } );
    $self->eq_or_die( "$rc $done->{changed}", RETURN_OK . ' 0', 'one that is not there is no failure' );
    return 1;
}

sub test_git_config_as_owner
{
    my ($self) = @_;
    local %ENV = %ENV;
    my $m   = machine( $self, 'owner', 1 );
    my $set = sub { my (@args) = @_; return sub { return AAPP::ConfigWriter::set( @args, { repo => $m->{repo} } ); }; };
    my $now = sub { return $self->run_cmd( 'git', 'config', 'aapp.changelogMode' )->{out}; };
    my ( $rc, $why ) = as_root( $m, { owner => [ 1000, 1200 ] }, $set->( 'changelogMode', 'commit' ) );
    $self->eq_or_die( $rc, RETURN_OK, "root writes a project's git config: $why" );
    $self->eq_or_die( $now->(), "commit\n", 'the value is there' );
    $self->eq_or_die( AAPP::Tests::read_text( $m->{record} ), "groups 1200\ngid 1200\nuid 1000\n", 'written as the owner of the .git folder, with its group' );

    AAPP::Tests::write_text( $m->{record}, '' );
    ( $rc, $why ) = as_root( $m, { owner => [ 1000, 1200 ], set_uid => sub { return; } }, $set->( 'changelogMode', 'plan' ) );
    $self->eq_or_die( $rc . $now->(), RETURN_FAIL . "commit\n", 'a failed switch writes nothing' );

    AAPP::Tests::write_text( $m->{record}, '' );
    ( $rc, $why ) = as_root( $m, { owner => [ 0, 0 ] }, $set->( 'changelogMode', 'plan' ) );
    $self->eq_or_die( $rc . $now->() . AAPP::Tests::read_text( $m->{record} ), RETURN_OK . "plan\n", "root's own project is written by root, without a switch" );

    delete $ENV{AAPP_USER_CONF_DIR};
    local $ENV{HOME} = "$self->{scratch}/owner/home";
    ( $rc, $why ) = as_root( $m, { owner => [ 1000, 1200 ] }, sub { return AAPP::ConfigWriter::set( 'aiNotes', 'true', { place => 'user', repo => $m->{repo} } ); } );
    $self->eq_or_die( $rc, RETURN_OK, "the user's main.conf: $why" );
    $self->eq_or_die( AAPP::Tests::read_text("$ENV{HOME}/.config/aapp/main.conf"), "[aapp \"repo:$m->{repo}\"]\naiNotes = true\n", "is the one in the owner's home" );
    $self->eq_or_die( AAPP::Tests::read_text( $m->{record} ), "groups 1000\ngid 1000\nuid 1000\n", "with the owner's own group" );
    return 1;
}

AAPP::Tests::run_file(__FILE__) unless caller;

1;
