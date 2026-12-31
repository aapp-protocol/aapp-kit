package AAPP::SystemInstall;

use strict;
use warnings;
use utf8;
use 5.026;

use Cwd            ();
use Fcntl          ();
use File::Basename ();
use POSIX          ();
use AAPP::Constants qw(RETURN_OK RETURN_WARN RETURN_FAIL SYSTEM_USER SYSTEM_GROUP SYSTEM_LOG_FILE DATA_HOME_DEFAULT BIN_HOME_DEFAULT KIT_DIR_NAME);
use AAPP::Config   ();
use AAPP::KitFiles ();
use AAPP::Logger   ();
use AAPP::Paths    ();

# Every question to the system and every change of an owner or a user goes through these, so a test that
# is not root can put its own in their place.
our %SYS = (
    euid         => sub { return $>; },
    user_by_id   => sub { return getpwuid( $_[0] ); },
    user_by_name => sub { return getpwnam( $_[0] ); },
    group_by_name => sub { return getgrnam( $_[0] ); },
    groups_of    => \&_groups_of,
    members_of   => \&_members_of,
    file         => sub { my @s = lstat( $_[0] ); return @s ? @s[ 2 .. 5 ] : (); },
    folder       => sub { my @s = stat( $_[0] );  return @s ? @s[ 2 .. 5 ] : (); },
    chown        => sub { my ( $uid, $gid, $path ) = @_; return chown( $uid, $gid, $path ); },
    has_tool     => sub { return -x $_[0] && !-d _ ? 1 : 0; },
    run          => sub { my (@command) = @_; return system { $command[0] } @command; },
    set_groups   => sub { my ($gid) = @_; $! = 0; $) = "$gid $gid"; return $! ? 0 : 1; },
    set_gid      => sub { return POSIX::setgid( $_[0] ); },
    set_uid      => sub { return POSIX::setuid( $_[0] ); },
    ids          => sub { return ( $<, $>, $( + 0, $) + 0 ); },
);

# The commands that create the kit's user and add one to its group, by system: each word a list of paths
# takes the first that exists. A system not named here must have the user already.
our @LINUX_USERADD  = qw(/usr/sbin/useradd /sbin/useradd);
our @LINUX_USERMOD  = qw(/usr/sbin/usermod /sbin/usermod);
our @LINUX_NOLOGIN  = qw(/usr/sbin/nologin /sbin/nologin /bin/false);
our $FREEBSD_PW     = '/usr/sbin/pw';

# The commands that may run under sudo, by their canonical names.
our @ROOT_COMMANDS = qw(install upgrade uninstall version help);

# The commands with their first word that root runs on a system install: they change the machine's hooks
# and settings.
our @ROOT_WORD_COMMANDS = ( 'hooks add', 'hooks remove', 'config set', 'config add', 'config unset' );

# The commands that root without sudo runs with the word 'system'.
our @SYSTEM_WORD_COMMANDS = qw(install upgrade uninstall);

# The user a changed owner is tried with where no user called sudo.
our $NOBODY_UID = 65534;

# Usage     : my $user = sudo_caller(\%env)
# Purpose   : The user who started this command through sudo (SUDO_UID) or doas (DOAS_USER, a name); 'env'
#             is this process's when left out.
# Returns   : { name, uid, gid, home } from the user database; undef for a plain user, for root without
#             sudo, and for root calling sudo.
sub sudo_caller
{
    my ($env) = @_;
    $env //= \%ENV;
    return if $SYS{euid}->() != 0;
    my @found;
    if ( ( $env->{SUDO_UID} // '' ) =~ /^[0-9]+$/ ) {
        @found = $SYS{user_by_id}->( $env->{SUDO_UID} );
    } elsif ( ( $env->{DOAS_USER} // '' ) ne '' ) {
        @found = $SYS{user_by_name}->( $env->{DOAS_USER} );
    }
    my $user = _user(@found) // return;
    return $user->{uid} == 0 ? undef : $user;
}

# Usage     : my $why = root_run( 'hooks', 'list' )
# Purpose   : Asked by the entry, with a command and its first word, before it runs as root: under sudo only
#             @ROOT_COMMANDS and, on a system install, @ROOT_WORD_COMMANDS may, so no hook, plugin or test of
#             a project runs as root. Those, and a refusal, read the system main.conf only, no repository,
#             and write no log ($AAPP::Config::system_only).
# Returns   : Why the command is refused, or undef when it may run (always for a user that is not root).
sub root_run
{
    my ( $command, $word ) = @_;
    return if $SYS{euid}->() != 0;
    my $allowed = grep { $_ eq $command } @ROOT_COMMANDS;
    $allowed ||= AAPP::Paths::system_installed() && grep { $_ eq "$command " . ( $word // '' ) } @ROOT_WORD_COMMANDS;
    my $caller  = sudo_caller();
    return if !$allowed && !$caller;
    $AAPP::Config::system_only = 1;
    return if $allowed;
    return "'aapp $command' does not run under sudo: it would run the project's hooks and plugins as root. Run it as $caller->{name}, without sudo.";
}

# Usage     : my ($rc, $target) = target('upgrade', $word)
# Purpose   : Which kit install, upgrade or uninstall works on: the system's under sudo, or as root with
#             the word 'system'; else the home's. Refuses 'system' without root, and an upgrade or
#             uninstall of a system kit without the rights for it, printing the command that has them.
# Returns   : (RETURN_OK, { system => 1|0, caller => $user or undef }), or (RETURN_FAIL, $message).
sub target
{
    my ( $verb, $word ) = @_;
    my $root   = $SYS{euid}->() == 0;
    my $caller = sudo_caller();
    if ( $caller || ( $root && $word ) ) {
        return ( RETURN_OK, { system => 1, caller => $caller } );
    }
    if ( $word || ( $verb ne 'install' && AAPP::Paths::system_installed() ) ) {
        return ( RETURN_FAIL, "The system's kit is changed by root only. Run: " . command_line($verb) );
    }
    return ( RETURN_OK, { system => 0, caller => undef } );
}

# Usage     : my $line = command_line('upgrade')
# Purpose   : A command of root, as this user must type it, with the full path of aapp: not every sudo
#             looks in the system's bin folder. An install starts from this aapp.
# Returns   : The line.
sub command_line
{
    my ($verb) = @_;
    my $aapp = ( $verb eq 'install' ? $ENV{AAPP_SCRIPT_DIR} // '.' : AAPP::Paths::system_bin_dir() ) . '/aapp';
    return "sudo $aapp $verb" if $SYS{euid}->() != 0;
    return "$aapp $verb" . ( ( grep { $_ eq $verb } @SYSTEM_WORD_COMMANDS ) ? ' system' : '' );
}

# Usage     : my @paths = home_install($caller)
# Purpose   : What is left of a home install (the caller's, or this user's without one) beside a system kit.
# Returns   : The paths that exist, links too.
sub home_install
{
    my ($caller) = @_;
    my ( $kit, $bin ) = $caller
        ? ( "$caller->{home}/" . DATA_HOME_DEFAULT . '/' . KIT_DIR_NAME, "$caller->{home}/" . BIN_HOME_DEFAULT )
        : ( AAPP::Paths::install_dir(), AAPP::Paths::bin_dir() );
    return grep { -e $_ || -l $_ } defined $kit ? ( $kit, "$bin/aapp" ) : ();
}

# Usage     : my $user = _user(getpwnam('aapp'))
# Purpose   : An entry of the user database by the names of its fields.
# Returns   : { name, uid, gid, home }, or undef for an empty entry.
sub _user
{
    my (@entry) = @_;
    return @entry ? { name => $entry[0], uid => $entry[2], gid => $entry[3], home => $entry[7] } : undef;
}

# Usage     : my @gids = _groups_of($user)
# Purpose   : The groups a user belongs to: its own and those listing it.
# Returns   : List of group ids.
sub _groups_of
{
    my ($user) = @_;
    my @gids = ( $user->{gid} );
    setgrent();
    while ( my ( undef, undef, $gid, $members ) = getgrent() ) {
        push @gids, $gid if grep { $_ eq $user->{name} } split( ' ', $members );
    }
    endgrent();
    return @gids;
}

# Usage     : my @names = _members_of($gid)
# Purpose   : The users of a group but root: those it lists and those whose own group it is.
# Returns   : List of user names.
sub _members_of
{
    my ($gid) = @_;
    my ( undef, undef, undef, $listed ) = getgrgid($gid);
    my @names = split( ' ', $listed // '' );
    setpwent();
    while ( my ( $name, undef, undef, $own ) = getpwent() ) {
        push @names, $name if $own == $gid;
    }
    endpwent();
    return grep { $_ ne 'root' } @names;
}

# Usage     : my $why = place_refusal($caller)
# Purpose   : Why the kit cannot be installed for the system here, nothing changed: a folder above it or
#             above its link that the caller can write (without a caller: anyone but root), a disk that
#             keeps no owner, or no way to have the kit's user.
# Returns   : The sentence, or undef when it can.
sub place_refusal
{
    my ($caller) = @_;
    my $open = open_folder($caller);
    return "$open, so the kit there would not be protected. Give the folder to root, or install for yourself without sudo." if defined $open;
    my $where = _nearest( File::Basename::dirname( AAPP::Paths::system_kit_dir() ) );
    if ( !_keeps_owner( $where, $caller ? $caller->{uid} : $NOBODY_UID ) ) {
        return "The disk of $where does not keep the owner of a file; the kit cannot be protected there.";
    }
    if ( !_user( $SYS{user_by_name}->(SYSTEM_USER) ) && !user_command() ) {
        return "The user '" . SYSTEM_USER . "' does not exist and cannot be created on this system. Create it without a login and without a password, then run this again.";
    }
    return;
}

# Usage     : my $open = open_folder($caller [, @paths])
# Purpose   : The first folder above the paths (the system kit and its link when left out) that the caller
#             (without one: anyone but root) can write: root must not work there.
# Returns   : Words for a message ('User lorand can write /usr/local/share'), or undef when there is none.
sub open_folder
{
    my ( $caller, @paths ) = @_;
    @paths = ( AAPP::Paths::system_kit_dir(), AAPP::Paths::system_bin_dir() . '/aapp' ) if !@paths;
    my %seen;
    foreach my $dir ( grep { !$seen{$_}++ } map { _above($_) } @paths ) {
        my $who = _writer( $dir, $caller );
        return "$who can write $dir" if defined $who;
    }
    return;
}

# Usage     : my @dirs = _above($path)
# Purpose   : The existing folders above a path, as it is written and by the real path of its folder. The
#             path itself is not followed: a link is replaced or removed where it lies.
# Returns   : List of folders, '/' first.
sub _above
{
    my ($path) = @_;
    my $folder = File::Basename::dirname($path);
    my @dirs;
    foreach my $start ( $folder, AAPP::Paths::real_path($folder) // $folder ) {
        my $dir = '';
        push @dirs, '/';
        foreach my $part ( grep { $_ ne '' } split( m{/}, $start ) ) {
            $dir .= "/$part";
            push @dirs, $dir if -d $dir;
        }
    }
    return @dirs;
}

# Usage     : my $dir = _nearest($dir)
# Purpose   : A folder, or the nearest one above it that exists.
# Returns   : The folder.
sub _nearest
{
    my ($dir) = @_;
    $dir = File::Basename::dirname($dir) while !-d $dir && $dir ne '/';
    return $dir;
}

# Usage     : my $who = _writer($dir, $caller)
# Purpose   : Who can write a folder: the caller, or without one anybody but root.
# Returns   : Words for a message ('User lorand'), or undef when nobody who counts can.
sub _writer
{
    my ( $dir, $caller ) = @_;
    my ( $mode, undef, $uid, $gid ) = $SYS{folder}->($dir);
    return 'Every user' if $mode & Fcntl::S_IWOTH();
    if ($caller) {
        my $can = $uid == $caller->{uid} || ( $mode & Fcntl::S_IWGRP() && grep { $_ == $gid } $SYS{groups_of}->($caller) );
        return $can ? "User $caller->{name}" : undef;
    }
    return 'User ' . ( ( $SYS{user_by_id}->($uid) )[0] // $uid ) if $uid != 0;
    my @members = $mode & Fcntl::S_IWGRP() ? $SYS{members_of}->($gid) : ();
    return @members ? "User $members[0]" : undef;
}

# Usage     : my $yes = _keeps_owner($dir, $uid)
# Purpose   : Whether a file in a folder keeps an owner it is given, tried with an empty file.
# Returns   : 1 or 0.
sub _keeps_owner
{
    my ( $dir, $uid ) = @_;
    my $file = "$dir/.aapp-owner-test.$$";
    sysopen( my $fh, $file, Fcntl::O_CREAT() | Fcntl::O_EXCL() | Fcntl::O_WRONLY(), 0600 ) or return 0;
    close($fh);
    my $ok = $SYS{chown}->( $uid, 0, $file ) && ( $SYS{file}->($file) )[2] == $uid;
    unlink($file);
    return $ok ? 1 : 0;
}

# Usage     : my @command = user_command([$os, $uname])
# Purpose   : The command that creates the kit's user (no login, no password, no home), by system.
# Returns   : The command's words, the program by its full path; an empty list where there is none.
sub user_command
{
    my ( $os, $uname ) = @_;
    $os    //= AAPP::Paths::aapp_os();
    $uname //= ( POSIX::uname() )[0];
    if ( $os eq 'linux' || $os eq 'wsl' ) {
        my ($add)     = grep { $SYS{has_tool}->($_) } @LINUX_USERADD;
        my ($nologin) = grep { $SYS{has_tool}->($_) } @LINUX_NOLOGIN;
        return defined $add && defined $nologin ? ( $add, '-U', '-r', '-M', '-s', $nologin, SYSTEM_USER ) : ();
    }
    if ( $uname eq 'FreeBSD' && $SYS{has_tool}->($FREEBSD_PW) ) {
        return ( $FREEBSD_PW, 'useradd', SYSTEM_USER, '-d', '/nonexistent', '-s', '/usr/sbin/nologin' );
    }
    return;
}

# Usage     : my ($rc, $user) = system_user()
# Purpose   : The kit's user: the one there is, used as it is, else a new one.
# Returns   : (RETURN_OK, { name, uid, gid, home }), or (RETURN_FAIL, $message).
sub system_user
{
    my $user = _user( $SYS{user_by_name}->(SYSTEM_USER) );
    return ( RETURN_OK, $user ) if $user;
    my @command = user_command();
    if ( !@command || $SYS{run}->(@command) != 0 ) {
        return ( RETURN_FAIL, "Cannot create the user '" . SYSTEM_USER . "'" . ( @command ? " (@command)" : '' ) . '.' );
    }
    $user = _user( $SYS{user_by_name}->(SYSTEM_USER) );
    return $user ? ( RETURN_OK, $user ) : ( RETURN_FAIL, "The user '" . SYSTEM_USER . "' was created but is not found." );
}

# Usage     : my ($rc, $why) = switch_user($uid, $gid)
# Purpose   : Makes this process another user's for good: the groups, the group, then the user, each real,
#             effective and saved; then makes sure that root cannot be regained.
# Returns   : (RETURN_OK, ''), or (RETURN_FAIL, $message): the process must then stop.
sub switch_user
{
    my ( $uid, $gid ) = @_;
    return ( RETURN_FAIL, 'The user to switch to is root.' ) if $uid == 0;
    if ( !$SYS{set_groups}->($gid) || !$SYS{set_gid}->($gid) || !$SYS{set_uid}->($uid) ) {
        return ( RETURN_FAIL, "Cannot switch to user $uid: $!" );
    }
    if ( grep { $_ } $SYS{set_uid}->(0) ) {
        return ( RETURN_FAIL, "Root could be regained after the switch to user $uid." );
    }
    my ( $r_uid, $e_uid, $r_gid, $e_gid ) = $SYS{ids}->();
    if ( $r_uid != $uid || $e_uid != $uid || $r_gid != $gid || $e_gid != $gid ) {
        return ( RETURN_FAIL, "The switch to user $uid is not complete." );
    }
    return ( RETURN_OK, '' );
}

# Usage     : my ($rc, $why) = install({ caller => $user, as => 'caller' | 'aapp' | 'root', fill => sub { … } })
# Purpose   : The three steps: a new folder beside the installed kit; 'fill' puts the kit into it, in a
#             process of the caller, of the kit's user, or here as root; then the folder is checked, given
#             to the kit's user and put in place. A failure leaves the installed kit as it was. Then the
#             folder of the hook registries is made (hooks_folder); without it the kit still works.
# Returns   : (RETURN_OK, ''), or (RETURN_FAIL, $message).
sub install
{
    my ($opt) = @_;
    my $kit = AAPP::Paths::system_kit_dir();
    my ( $u_rc, $owner ) = system_user();
    return ( RETURN_FAIL, $owner ) if $u_rc != RETURN_OK;
    my $worker = $opt->{as} eq 'caller' ? $opt->{caller} : $opt->{as} eq 'aapp' ? $owner : undef;
    foreach my $dir ( File::Basename::dirname($kit), AAPP::Paths::system_bin_dir() ) {
        my ( $rc, $why ) = make_folder($dir);
        return ( $rc, $why ) if $rc != RETURN_OK;
    }
    my $new = "$kit.new.$$";
    if ( !mkdir( $new, 0700 ) || ( $worker && !$SYS{chown}->( $worker->{uid}, $worker->{gid}, $new ) ) ) {
        my $why = "Cannot create $new: $!";
        rmdir($new);
        return ( RETURN_FAIL, $why );
    }
    my ( $rc, $why ) = $worker ? run_as( $worker, sub { return $opt->{fill}->($new); } ) : $opt->{fill}->($new);
    $why = "The kit could not be copied as user $worker->{name}; the installed kit is as it was." if $rc != RETURN_OK && $worker;
    ( $rc, $why ) = _take( $new, $owner ) if $rc == RETURN_OK;
    ( $rc, $why ) = _put_in_place( $new, $kit ) if $rc == RETURN_OK;
    if ( $rc != RETURN_OK ) {
        AAPP::KitFiles::remove($new);
        return ( $rc, $why );
    }
    my ( $h_rc, $h_why ) = hooks_folder();
    AAPP::Logger::print_msg( RETURN_WARN, $h_why, 1 ) if $h_rc != RETURN_OK;
    return ( RETURN_OK, '' );
}

# Usage     : my ($rc, $why) = make_folder($dir)
# Purpose   : Makes a missing folder and those above it, writable by its owner only whatever the umask.
# Returns   : (RETURN_OK, ''), or (RETURN_FAIL, $message).
sub make_folder
{
    my ($dir) = @_;
    return ( RETURN_OK, '' ) if -d $dir;
    my ( $rc, $why ) = make_folder( File::Basename::dirname($dir) );
    return ( $rc, $why ) if $rc != RETURN_OK;
    return mkdir($dir) && chmod( 0755, $dir ) ? ( RETURN_OK, '' ) : ( RETURN_FAIL, "Cannot create $dir: $!" );
}

# Usage     : my ($rc, $why) = run_as($user, sub { … } [, { root => 1 }])
# Purpose   : Runs code in a process of its own that is another user's for good, with that user's home
#             (the kit's user has none: a temporary folder) and none of root's settings folders. With
#             'root' the user may be root itself; else that is refused.
# Returns   : (RETURN_OK, ''), or (RETURN_FAIL, $message) when the code returns or dies of a failure; the
#             process has said why.
sub run_as
{
    my ( $user, $code, $opt ) = @_;
    my $pid = fork() // return ( RETURN_FAIL, "Cannot start a process: $!" );
    if ( !$pid ) {
        my $stays = $opt->{root} && $user->{uid} == 0;
        my ( $rc, $why ) = $stays ? ( RETURN_OK, '' ) : switch_user( $user->{uid}, $user->{gid} );
        if ( $rc == RETURN_OK ) {
            require File::Temp;
            my $temp = $user->{name} eq SYSTEM_USER ? File::Temp::tempdir( 'aapp-home-XXXXXX', TMPDIR => 1, CLEANUP => 0 ) : undef;
            delete @ENV{ grep {/^XDG_/} keys %ENV };
            @ENV{qw(HOME USER LOGNAME)} = ( $temp // $user->{home}, $user->{name}, $user->{name} );
            ( $rc, $why ) = eval { $code->() };
            ( $rc, $why ) = ( RETURN_FAIL, "Stopped: $@" ) if $@;
            AAPP::KitFiles::remove($temp) if defined $temp;
        }
        AAPP::Logger::print_msg( RETURN_FAIL, $why, 1 ) if $rc != RETURN_OK;
        STDOUT->flush();    # _exit drops what a pipe has not been given yet
        POSIX::_exit( $rc == RETURN_OK ? 0 : 1 );
    }
    waitpid( $pid, 0 );
    return $? == 0 ? ( RETURN_OK, '' ) : ( RETURN_FAIL, "A step of user $user->{name} failed." );
}

# Usage     : my ($rc, $text) = hooks_folder()
# Purpose   : Makes the folder of the machine's hook registries below the system's settings folder: owned by
#             the kit's user, readable by all. The registries in it stay.
# Returns   : (RETURN_OK, ''), or (RETURN_FAIL, why hooks cannot be registered).
sub hooks_folder
{
    my $dir   = _hooks_dir();
    my $owner = _user( $SYS{user_by_name}->(SYSTEM_USER) );
    return ( RETURN_FAIL, "The user '" . SYSTEM_USER . "' does not exist, so no hook can be registered." ) if !$owner;
    my ( $rc, $why ) = make_folder( File::Basename::dirname($dir) );
    return ( $rc, $why ) if $rc != RETURN_OK;
    mkdir( $dir, 0755 );
    my ($mode) = $SYS{file}->($dir);
    if ( !defined $mode || !Fcntl::S_ISDIR($mode) || !$SYS{chown}->( $owner->{uid}, $owner->{gid}, $dir ) || !chmod( 0755, $dir ) ) {
        return ( RETURN_FAIL, "$dir cannot be made a folder of the user '" . SYSTEM_USER . "'; no hook can be registered." );
    }
    return ( RETURN_OK, '' );
}

# Usage     : my $dir = _hooks_dir()
# Purpose   : The folder of the machine's hook registries on a system install.
# Returns   : The path.
sub _hooks_dir
{
    require AAPP::Hook;
    return AAPP::Paths::sys_conf_dir() . "/$AAPP::Hook::REGISTRY_FOLDER";
}

# Usage     : my ($rc, $user) = project_owner([$dir])
# Purpose   : Who the project of a folder (the current one when left out) belongs to: the owner of the
#             nearest .git, from the file system. No git runs.
# Returns   : (RETURN_OK, { name, uid, gid, home, git_gid }), git_gid the group of the .git (the user's own
#             where that is root's); or (RETURN_FAIL, $message).
sub project_owner
{
    my ($given) = @_;
    my $dir = $given // Cwd::getcwd() // '/';
    while (1) {
        my @entry = $SYS{file}->( $dir eq '/' ? '/.git' : "$dir/.git" );
        if (@entry) {
            my $user = _user( $SYS{user_by_id}->( $entry[2] ) );
            $user->{git_gid} = $entry[3] || $user->{gid} if $user;
            return $user ? ( RETURN_OK, $user ) : ( RETURN_FAIL, "The project's owner (user $entry[2]) is not known on this system." );
        }
        last if $dir eq '/';
        $dir = File::Basename::dirname($dir);
    }
    return ( RETURN_FAIL, defined $given ? "$given is in no Git repository." : "'aapp hooks' must be run inside a Git repository." );
}

# Usage     : my ($rc, $done) = register_hooks($code)
# Purpose   : AAPP::Hook::register on a system install, for root: 'code' runs in a process of the project's
#             owner, its answer comes back as text, and a process of the kit's user changes the machine's
#             registry. Root itself only starts the two.
# Returns   : (RETURN_OK, what 'code' answered), or (RETURN_FAIL, $message).
sub register_hooks
{
    my ($code) = @_;
    my $dir   = _hooks_dir();
    my $aapp  = _user( $SYS{user_by_name}->(SYSTEM_USER) );
    my @there = $SYS{file}->($dir);
    if ( !$aapp || !@there || !Fcntl::S_ISDIR( $there[0] ) || $there[2] != $aapp->{uid} ) {
        return ( RETURN_FAIL, "$dir is missing or is not the folder of the user '" . SYSTEM_USER . "'. Make it with: " . command_line('upgrade') );
    }
    my ( $rc, $owner ) = project_owner();
    return ( $rc, $owner ) if $rc != RETURN_OK;
    ( $rc, my $answer ) = answer_of( $owner, sub { return _project_part($code); } );
    return ( $rc, $answer ) if $rc != RETURN_OK;
    return ( RETURN_FAIL, $answer->{refusal} ) if defined $answer->{refusal};
    my ( $name, $head, $done ) = @{$answer}{qw(name head done)};
    if ( ( $name // '' ) !~ /\A[A-Za-z0-9._-]+\.[0-9a-f]{12}\z/ || ( $head // '' ) !~ /\A# [^\r\n]*\z/ || ref($done) ne 'HASH' ) {
        return ( RETURN_FAIL, "The process of user $owner->{name} gave no usable answer; this machine's registry is as it was." );
    }
    ($rc) = run_as( $aapp, sub { return AAPP::Hook::registry_change( "$dir/$name.tsv", $head, $done ); } );
    return $rc == RETURN_OK ? ( RETURN_OK, $done ) : ( RETURN_FAIL, AAPP::Hook::unfinished( "This machine's registry could not be written.", $done ) );
}

# Usage     : my ($rc, \%answer) = _project_part($code)
# Purpose   : In the process of the project's owner: looks for the repository, then runs the project's part.
# Returns   : (RETURN_OK, { refusal }) or (RETURN_OK, { name, head, done }).
sub _project_part
{
    my ($code) = @_;
    my $name = AAPP::Paths::repository_name();
    return ( RETURN_OK, { refusal => "'aapp hooks' must be run inside a Git repository." } ) if $name eq '-';
    my ( $rc, $done ) = $code->();
    return ( RETURN_OK, $rc == RETURN_OK ? { name => $name, head => AAPP::Hook::machine_head(), done => $done } : { refusal => $done } );
}

# Usage     : my ($rc, \%answer) = answer_of($user, sub { … })
# Purpose   : Runs code as another user (run_as; root itself where the project is root's), who reads paths
#             and settings as any command of that user does, and brings back the hash it answers, as JSON
#             through an unnamed file both processes hold open.
# Returns   : (RETURN_OK, hash ref), or (RETURN_FAIL, $message).
sub answer_of
{
    my ( $user, $code ) = @_;
    require AAPP::JSON;
    open( my $fh, '+>', undef ) or return ( RETURN_FAIL, "Cannot open a temporary file: $!" );
    binmode( $fh, ':encoding(UTF-8)' );
    my $write = sub {
        $AAPP::Config::system_only = 0;
        %AAPP::Paths::paths        = ();
        AAPP::Config::reset();
        my ( $rc, $answer ) = $code->();
        return ( $rc, $answer ) if $rc != RETURN_OK;
        return ( print {$fh} AAPP::JSON::encode($answer) ) && $fh->flush() ? ( RETURN_OK, '' ) : ( RETURN_FAIL, "Cannot hand over the answer: $!" );
    };
    my ( $rc, $why ) = run_as( $user, $write, { root => 1 } );
    return ( $rc, $why ) if $rc != RETURN_OK;
    seek( $fh, 0, 0 );
    my $text = do { local $/; <$fh> } // '';
    ( $rc, my $answer ) = AAPP::JSON::decode($text);
    return $rc == RETURN_OK && ref($answer) eq 'HASH' ? ( RETURN_OK, $answer ) : ( RETURN_FAIL, "The process of user $user->{name} gave no usable answer." );
}

# Usage     : my ($rc, $removed_or_message) = uninstall($caller)
# Purpose   : Removes the system kit and its link. The kit is first taken by root under another name, so
#             nobody changes it while it goes. The kit's user and the logs stay.
# Returns   : (RETURN_OK, array ref of the paths removed), or (RETURN_FAIL, $message).
sub uninstall
{
    my ($caller) = @_;
    my $open = open_folder($caller);
    return ( RETURN_FAIL, "$open: nothing is removed there as root. Give the folder to root first." ) if defined $open;
    my $kit  = AAPP::Paths::system_kit_dir();
    my $link = AAPP::Paths::system_bin_dir() . '/aapp';
    my @removed;
    if ( -l $link || -e $link ) {
        unlink($link) or return ( RETURN_FAIL, "Cannot remove $link: $!" );
        push @removed, $link;
    }
    if ( -l $kit || -e $kit ) {
        my $old = "$kit.old.$$";
        rename( $kit, $old ) or return ( RETURN_FAIL, "Cannot remove $kit: $!" );
        if ( !-l $old ) {
            $SYS{chown}->( 0, 0, $old );
            chmod( 0700, $old );
        }
        AAPP::KitFiles::remove($old);
        return ( RETURN_FAIL, "Part of the kit is left at $old; remove it by hand." ) if -e $old || -l $old;
        push @removed, $kit;
    }
    return ( RETURN_OK, \@removed );
}

# Usage     : my ($rc, $text) = make_log($caller)
# Purpose   : Makes the system's log: its folder (root's), its file, which the group 'aapp' writes, and the
#             caller a member of that group. A log that is there keeps its lines; its owner and mode are set.
# Returns   : (RETURN_OK, what to tell, or ''), or (RETURN_FAIL, why there is no log).
sub make_log
{
    my ($caller) = @_;
    my ( $dir, $group ) = ( AAPP::Paths::sys_log_dir(), SYSTEM_GROUP );
    my $gid = ( $SYS{group_by_name}->($group) )[2];
    return ( RETURN_FAIL, "The group '$group' does not exist, so the kit writes no log. Create it, then run 'upgrade'." ) if !defined $gid;
    my ( $rc, $why ) = make_folder($dir);
    return ( $rc, $why ) if $rc != RETURN_OK;
    my ( $mode, undef, $uid ) = $SYS{file}->($dir);
    if ( !Fcntl::S_ISDIR($mode) || $uid != 0 ) {
        return ( RETURN_FAIL, "$dir is not a folder of root, so the kit writes no log there." );
    }
    chmod( 0755, $dir );
    my $file = "$dir/" . SYSTEM_LOG_FILE;
    if ( sysopen( my $fh, $file, Fcntl::O_CREAT() | Fcntl::O_EXCL() | Fcntl::O_WRONLY(), 0600 ) ) {
        close($fh);
    }
    ( $mode, my $names ) = $SYS{file}->($file);
    if ( !defined $mode || !Fcntl::S_ISREG($mode) || $names != 1 || !$SYS{chown}->( 0, $gid, $file ) || !chmod( 0660, $file ) ) {
        return ( RETURN_FAIL, "$file cannot be made a file that the group '$group' writes; the kit writes no log there." );
    }
    return ( RETURN_OK, _join_group( $caller, $group, $gid ) );
}

# Usage     : my $text = _join_group($caller, 'aapp', $gid)
# Purpose   : Makes the caller a member of the group, with the system's own tool.
# Returns   : What to tell: that it counts from the next login, or what to do by hand; '' for a member.
sub _join_group
{
    my ( $caller, $group, $gid ) = @_;
    return '' if $caller && grep { $_ == $gid } $SYS{groups_of}->($caller);
    my $name    = $caller ? $caller->{name} : '<user>';
    my @command = group_command($name);
    if ( $caller && @command && $SYS{run}->(@command) == 0 ) {
        return "User $name is now in the group '$group', which writes the log; that counts from the next login.";
    }
    return "Who runs aapp must be in the group '$group' to write the log. " . ( @command ? "Run as root: @command" : "Add '$name' to it with your system's tool." );
}

# Usage     : my @command = group_command('lorand' [, $os, $uname])
# Purpose   : The command that adds a user to the group 'aapp', by system.
# Returns   : The command's words, the program by its full path; an empty list where there is none.
sub group_command
{
    my ( $name, $os, $uname ) = @_;
    $os    //= AAPP::Paths::aapp_os();
    $uname //= ( POSIX::uname() )[0];
    if ( $os eq 'linux' || $os eq 'wsl' ) {
        my ($mod) = grep { $SYS{has_tool}->($_) } @LINUX_USERMOD;
        return defined $mod ? ( $mod, '-aG', SYSTEM_GROUP, $name ) : ();
    }
    if ( $uname eq 'FreeBSD' && $SYS{has_tool}->($FREEBSD_PW) ) {
        return ( $FREEBSD_PW, 'groupmod', SYSTEM_GROUP, '-m', $name );
    }
    return;
}

# Usage     : my ($rc, $why) = _take($new, $owner)
# Purpose   : Takes the filled folder from the user who filled it, then gives what it holds to the kit's
#             user, from the top down: a folder is out of the other user's reach before it is read. A
#             link, a second name of a file and anything but files and folders refuse.
# Returns   : (RETURN_OK, ''), or (RETURN_FAIL, $message).
sub _take
{
    my ( $new, $owner ) = @_;
    if ( !$SYS{chown}->( 0, 0, $new ) || !chmod( 0700, $new ) ) {
        return ( RETURN_FAIL, "Cannot take $new: $!" );
    }
    my @todo = _entries($new);
    while (@todo) {
        my $path = shift @todo;
        my ( $mode, $names ) = $SYS{file}->($path);
        my $is_dir = defined $mode && Fcntl::S_ISDIR($mode);
        if ( !defined $mode || !( $is_dir || ( Fcntl::S_ISREG($mode) && $names == 1 ) ) ) {
            return ( RETURN_FAIL, "The new kit holds " . substr( $path, length($new) + 1 ) . ', which is a link or no plain file; nothing was installed.' );
        }
        my $right = $is_dir || $mode & 0111 ? 0755 : 0644;
        if ( !$SYS{chown}->( $owner->{uid}, $owner->{gid}, $path ) || !chmod( $right, $path ) ) {
            return ( RETURN_FAIL, "Cannot set the owner and mode of $path: $!" );
        }
        push @todo, _entries($path) if $is_dir;
    }
    if ( !-r "$new/lib/AAPP/JSON.pm" || !-x "$new/aapp" ) {
        return ( RETURN_FAIL, 'The new folder holds no complete kit; nothing was installed.' );
    }
    if ( !$SYS{chown}->( $owner->{uid}, $owner->{gid}, $new ) || !chmod( 0755, $new ) ) {
        return ( RETURN_FAIL, "Cannot set the owner and mode of $new: $!" );
    }
    return ( RETURN_OK, '' );
}

# Usage     : my @paths = _entries($dir)
# Purpose   : What a folder holds, hidden entries too.
# Returns   : List of paths.
sub _entries
{
    my ($dir) = @_;
    opendir( my $dh, $dir ) or return;
    my @paths = map {"$dir/$_"} grep { $_ ne '.' && $_ ne '..' } readdir($dh);
    closedir($dh);
    return @paths;
}

# Usage     : my ($rc, $why) = _put_in_place($new, $kit)
# Purpose   : Puts the new kit in the installed one's place and sets the link in the bin folder; when a
#             step fails, the installed kit comes back.
# Returns   : (RETURN_OK, ''), or (RETURN_FAIL, $message).
sub _put_in_place
{
    my ( $new, $kit ) = @_;
    my $old = "$kit.old.$$";
    my $had = -e $kit || -l $kit;
    if ( $had && !rename( $kit, $old ) ) {
        return ( RETURN_FAIL, "Cannot move $kit aside: $!" );
    }
    my $link = AAPP::Paths::system_bin_dir() . '/aapp';
    my $ok   = rename( $new, $kit );
    my $why  = $ok ? '' : "Cannot put the new kit at $kit: $!";
    if ($ok) {
        unlink("$link.new.$$");
        $ok  = symlink( "$kit/aapp", "$link.new.$$" ) && rename( "$link.new.$$", $link );
        $why = "Cannot set the link $link: $!" if !$ok;
        unlink("$link.new.$$")  if !$ok;
        rename( $kit, $new ) if !$ok;
    }
    if ( !$ok ) {
        if ( $had && !rename( $old, $kit ) ) {
            $why .= " The kit that was installed is at $old; move it back by hand.";
        }
        return ( RETURN_FAIL, $why );
    }
    AAPP::KitFiles::remove($old) if $had;
    return ( RETURN_OK, '' );
}

1;
