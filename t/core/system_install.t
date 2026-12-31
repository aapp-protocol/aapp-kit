package AAPP::T::Core::SystemInstall;

use strict;
use warnings;
use utf8;
use 5.026;

use Cwd             ();
use File::Path      ();
use AAPP::Constants qw(RETURN_OK RETURN_FAIL);
use AAPP::KitFiles  ();
use AAPP::SystemInstall ();
use AAPP::Tests     ();

# Each test_<name> sub is described by its line in lib/docs/core/system_install.md. Run alone: prove -l t/core/system_install.t
# The suite never runs as root: every test runs with a machine() of its own in place of the system's
# answers, and reads what would have been done from its record.

# The users of that machine, as the user database gives them.
our %USERS = (
    lorand => [ 'lorand', 'x', 1000, 1000, '', '', '', '/home/lorand', '/bin/sh' ],
    root   => [ 'root',   'x', 0,    0,    '', '', '', '/root',        '/bin/sh' ],
    aapp   => [ 'aapp',   'x', 990,  980,  '', '', '', '/nonexistent', '/bin/false' ],
);

# Usage     : my $m = machine($name [, %change])
# Purpose   : A system place under the test's folder and answers for AAPP::SystemInstall: root is running,
#             root owns every folder, the user 'aapp' exists. 'change' replaces an answer.
# Returns   : { sys, prefix, kit, logs, record }: 'record' is the file the calls are written to, one a line.
sub machine
{
    my ( $name, %change ) = @_;
    my $top    = Cwd::getcwd() . "/$name";
    my $record = "$top/record";
    File::Path::make_path("$top/usr/share");
    AAPP::Tests::write_text( $record, '' );
    my $note = sub { open( my $fh, '>>', $record ) or die "cannot write $record: $!\n"; print {$fh} "@_\n"; close($fh); return 1; };
    my %owner;
    my %sys = (
        euid         => sub { return 0; },
        user_by_id   => sub { my ($u) = grep { $_->[2] == $_[0] } values %USERS; return $u ? @{$u} : (); },
        user_by_name => sub { return @{ $USERS{ $_[0] } // [] }; },
        group_by_name => sub { return $_[0] eq 'aapp' ? ( 'aapp', 'x', 980, '' ) : (); },
        groups_of    => sub { return $_[0]{gid}; },
        members_of   => sub { return; },
        folder       => sub { return ( 040755, 2, 0, 0 ); },
        file         => sub { my @s = lstat( $_[0] ); return @s ? ( @s[ 2, 3 ], @{ $owner{ $_[0] } // [ 0, 0 ] } ) : (); },
        chown        => sub { my ( $u, $g, $path ) = @_; $owner{$path} = [ $u, $g ]; return $note->( 'chown', "$u:$g", $path =~ s{^\Q$top\E/usr/}{}r =~ s/\.$$\b//r ); },
        has_tool     => sub { return 1; },
        run          => sub { $note->( 'run', @_ ); return 0; },
        set_groups   => sub { return $note->( 'groups', @_ ); },
        set_gid      => sub { return $note->( 'gid', @_ ); },
        set_uid      => sub { return $_[0] == 0 ? undef : $note->( 'uid', @_ ); },
        ids          => sub { my ( $u, $g ) = map { AAPP::Tests::read_text($record) =~ /.*^$_ (\d+)$/ms ? $1 : 0 } qw(uid gid); return ( $u, $u, $g, $g ); },
        %change,
    );
    return { sys => \%sys, prefix => "$top/usr", kit => "$top/usr/share/aapp-kit", logs => "$top/log/aapp", record => $record };
}

# Usage     : my @result = on($machine, sub { … })
# Purpose   : Runs code with that machine's answers and system place.
# Returns   : What the code returns, in list context.
sub on
{
    my ( $m, $code ) = @_;
    local %AAPP::SystemInstall::SYS = ( %AAPP::SystemInstall::SYS, %{ $m->{sys} } );
    local $ENV{AAPP_SYSTEM_PREFIX} = $m->{prefix};
    local $ENV{AAPP_SYS_LOG_DIR}   = $m->{logs};
    return $code->();
}

# Usage     : my $text = record($machine)
# Purpose   : The calls recorded so far.
# Returns   : The text, a call a line.
sub record { my ($m) = @_; return AAPP::Tests::read_text( $m->{record} ); }

# Usage     : my ($rc, $why) = fill($dir, $mark)
# Purpose   : Puts the least that counts as a kit into a folder, 'mark' in its aapp.
# Returns   : (RETURN_OK, '').
sub fill
{
    my ( $dir, $mark ) = @_;
    File::Path::make_path("$dir/lib/AAPP");
    AAPP::Tests::write_text( "$dir/lib/AAPP/JSON.pm", "1;\n" );
    AAPP::Tests::write_text( "$dir/aapp",             "$mark\n" );
    chmod( 0755, "$dir/aapp" ) or die "cannot chmod: $!\n";
    return ( RETURN_OK, '' );
}

# Usage     : my $user = caller_user()
# Purpose   : The user behind sudo, as sudo_caller gives them.
# Returns   : { name, uid, gid, home }.
sub caller_user { return { name => 'lorand', uid => 1000, gid => 1000, home => '/home/lorand' }; }

# Usage     : my $mode = mode_of($path)
# Purpose   : A path's permission bits.
# Returns   : Four octal digits.
sub mode_of { my ($path) = @_; return sprintf( '%04o', ( lstat($path) )[2] & 07777 ); }

# Usage     : my @left = leftovers($machine)
# Purpose   : What a run left beside the kit: new or old folders, the owner test's file.
# Returns   : List of names.
sub leftovers { my ($m) = @_; return map {s{.*/}{}r} grep { !m{/aapp-kit$} && !m{/\.\.?$} } glob("$m->{prefix}/share/{*,.*}"); }

sub test_sudo_caller
{
    my ($self) = @_;
    my $m   = machine('caller');
    my $ask = sub { my ($env) = @_; my ($u) = on( $m, sub { return AAPP::SystemInstall::sudo_caller($env); } ); return $u ? "$u->{name} $u->{uid}:$u->{gid} $u->{home}" : 'none'; };
    $self->eq_or_die( $ask->( { SUDO_UID => 1000 } ),       'lorand 1000:1000 /home/lorand', 'the user behind sudo' );
    $self->eq_or_die( $ask->( { DOAS_USER => 'lorand' } ),  'lorand 1000:1000 /home/lorand', 'the user behind doas, by name' );
    $self->eq_or_die( $ask->( {} ),                         'none',                          'root without sudo' );
    $self->eq_or_die( $ask->( { SUDO_UID => 0 } ),          'none',                          'root calling sudo' );
    $self->eq_or_die( $ask->( { DOAS_USER => 'root' } ),    'none',                          'root calling doas' );
    $self->eq_or_die( $ask->( { SUDO_UID => 'x; rm' } ),    'none',                          'a value that is no number' );
    $m->{sys}{euid} = sub { return 1000; };
    $self->eq_or_die( $ask->( { SUDO_UID => 1000 } ), 'none', 'a plain user, whatever the variables say' );
    return 1;
}

sub test_system_place_checks
{
    my ($self) = @_;
    my $why = sub { my ( $m, $caller ) = @_; my ($text) = on( $m, sub { return AAPP::SystemInstall::place_refusal($caller); } ); return $text // ''; };
    my $good = machine('place');
    $self->eq_or_die( $why->( $good, caller_user() ), '', 'a place only root can write is right' );
    $self->eq_or_die( $why->($good),                  '', 'also without a caller' );
    $self->eq_or_die( join( ',', leftovers($good) ), '', 'the check leaves nothing' );
    $self->true_or_die( !-e "$good->{prefix}/bin", 'and makes no folder' );

    my $share = "$good->{prefix}/share";
    my $as    = sub { my ( $path, @answer ) = @_; return ( folder => sub { return $_[0] eq $path ? @answer : ( 040755, 2, 0, 0 ); } ); };
    my $own   = machine( 'place', $as->( $share, 040755, 2, 1000, 1000 ) );
    $self->match_or_die( $why->( $own, caller_user() ), qr/^User lorand can write \Q$share\E,/, "the caller's own folder" );
    $self->match_or_die( $why->($own), qr/^User lorand can write/, 'without a caller, any other owner' );
    my $there = machine('there');
    fill( $there->{kit}, 'installed' );
    File::Path::make_path("$there->{prefix}/bin");
    symlink( "$there->{kit}/aapp", "$there->{prefix}/bin/aapp" ) or die "cannot link: $!\n";
    $there->{sys}{folder} = sub { return $_[0] eq Cwd::abs_path( $there->{kit} ) ? ( 040755, 2, 990, 980 ) : ( 040755, 2, 0, 0 ); };
    $self->eq_or_die( $why->($there), '', "the installed kit, owned by 'aapp', is no reason, without a caller" );
    my $brew = machine( 'place', $as->( $share, 040775, 2, 0, 80 ), groups_of => sub { return ( 1000, 80 ); }, members_of => sub { return 'lorand'; } );
    $self->match_or_die( $why->( $brew, caller_user() ), qr/^User lorand can write/, 'a group of the caller' );
    $self->match_or_die( $why->($brew), qr/^User lorand can write/, 'without a caller, a group with a member' );
    my $staff = machine( 'place', $as->( $share, 040775, 2, 0, 50 ) );
    $self->eq_or_die( $why->( $staff, caller_user() ) . $why->($staff), '', 'a group nobody is in does no harm' );
    $self->match_or_die( $why->( machine( 'place', $as->( '/', 041777, 2, 0, 0 ) ), caller_user() ), qr/^Every user can write \//, 'a folder everybody can write' );

    my $disk = machine( 'place', file => sub { return ( 0100600, 1, 0, 0 ); } );
    $self->match_or_die( $why->( $disk, caller_user() ), qr/does not keep the owner/, 'a disk that keeps no owner' );
    my $mac = machine( 'place', user_by_name => sub { return; }, has_tool => sub { return 0; } );
    $self->match_or_die( $why->( $mac, caller_user() ), qr/The user 'aapp' does not exist and cannot be created/, 'no way to have the user' );
    $self->true_or_die( !-e "$good->{prefix}/bin" && !leftovers($good) && record($mac) !~ /^run/m, 'nothing changed by a refusal' );
    return 1;
}

sub test_system_user_by_os
{
    my ($self) = @_;
    my $has     = sub { my %there = map { ( $_ => 1 ) } @_; return ( has_tool => sub { return $there{ $_[0] } // 0; } ); };
    my $command = sub { my ( $m, @system ) = @_; return join( ' ', on( $m, sub { return AAPP::SystemInstall::user_command(@system); } ) ); };
    my $linux   = machine( 'user', $has->(qw(/usr/sbin/useradd /sbin/useradd /usr/sbin/nologin /bin/false)) );
    $self->eq_or_die( $command->( $linux, 'linux', 'Linux' ), '/usr/sbin/useradd -U -r -M -s /usr/sbin/nologin aapp', 'Linux' );
    $self->eq_or_die( $command->( machine( 'user', $has->(qw(/sbin/useradd /bin/false)) ), 'wsl', 'Linux' ), '/sbin/useradd -U -r -M -s /bin/false aapp', 'WSL, by the paths there are' );
    $self->eq_or_die( $command->( machine('user'), 'bsd', 'FreeBSD' ), '/usr/sbin/pw useradd aapp -d /nonexistent -s /usr/sbin/nologin', 'FreeBSD' );
    $self->eq_or_die( $command->( machine('user'), 'bsd', 'OpenBSD' ) . $command->( machine('user'), 'darwin', 'Darwin' ), '', 'none elsewhere' );
    $self->eq_or_die( $command->( machine( 'user', $has->() ), 'linux', 'Linux' ), '', 'none without the tool' );

    my $there = machine('user');
    my ( $rc, $user ) = on( $there, sub { return AAPP::SystemInstall::system_user(); } );
    $self->true_or_die( $rc == RETURN_OK && $user->{uid} == 990 && record($there) eq '', 'a user there is used, nothing run' );
    my $made = 0;
    my $new  = machine( 'user', user_by_name => sub { return $made ? @{ $USERS{aapp} } : (); }, run => sub { $made = 1; return 0; } );
    ( $rc, $user ) = on( $new, sub { return AAPP::SystemInstall::system_user(); } );
    $self->true_or_die( $rc == RETURN_OK && $user->{gid} == 980, 'a missing one is created and looked up' );
    ( $rc, $user ) = on( machine( 'user', user_by_name => sub { return; }, run => sub { return 256; } ), sub { return AAPP::SystemInstall::system_user(); } );
    $self->true_or_die( $rc == RETURN_FAIL && $user =~ /^Cannot create the user 'aapp'/, 'a tool that fails refuses', $user );
    return 1;
}

sub test_switch_user
{
    my ($self) = @_;
    my $switch = sub { my ( $m, @ids ) = @_; return on( $m, sub { return AAPP::SystemInstall::switch_user(@ids); } ); };
    my $m = machine('switch');
    my ( $rc, $why ) = $switch->( $m, 1234, 5678 );
    $self->eq_or_die( "$rc " . record($m), RETURN_OK . " groups 5678\ngid 5678\nuid 1234\n", 'groups, group, user, in that order' );
    ( $rc, $why ) = $switch->( machine( 'switch', set_uid => sub { return 1; } ), 1234, 5678 );
    $self->true_or_die( $rc == RETURN_FAIL && $why =~ /Root could be regained/, 'root that can be regained refuses', $why );
    ( $rc, $why ) = $switch->( machine( 'switch', set_groups => sub { return 0; } ), 1234, 5678 );
    $self->eq_or_die( $rc, RETURN_FAIL, 'groups that cannot be cleared refuse' );
    ( $rc, $why ) = $switch->( machine( 'switch', ids => sub { return ( 1234, 1234, 0, 0 ); } ), 1234, 5678 );
    $self->true_or_die( $rc == RETURN_FAIL && $why =~ /not complete/, "a group that is still root's refuses", $why );
    ( $rc, $why ) = $switch->( machine('switch'), 0, 0 );
    $self->eq_or_die( $rc, RETURN_FAIL, 'root is no user to switch to' );
    return 1;
}

sub test_steps_and_failure
{
    my ($self) = @_;
    my $m   = machine('steps');
    my $run = sub { my ( $machine, $opt ) = @_; return on( $machine, sub { return AAPP::SystemInstall::install( { caller => caller_user(), as => 'caller', %{$opt} } ); } ); };
    my $filled = sub { my ( $mark, $machine ) = @_; return sub { $machine->{sys}{run}->("fill as $$ home $ENV{HOME}"); return fill( $_[0], $mark ); }; };
    my ( $rc, $why ) = $run->( $m, { fill => $filled->( 'one', $m ) } );
    $self->eq_or_die( $rc, RETURN_OK, 'the first install', $why );
    my $record = record($m);
    $self->match_or_die( $record,
        qr{\Achown 1000:1000 share/aapp-kit\.new\ngroups 1000\ngid 1000\nuid 1000\nrun fill as (\d+) home /home/lorand\nchown 0:0 share/aapp-kit\.new\n(?:chown 990:980 share/aapp-kit\.new/.*\n)+chown 990:980 share/aapp-kit\.new\nchown 990:980 \S+/hooks\n\z},
        'the folder given to the caller, filled as the caller, taken by root, given to aapp; then the hooks folder' );
    $self->true_or_die( $record !~ /fill as $$ /, 'the filling runs in a process of its own' );
    $self->eq_or_die( AAPP::Tests::read_text("$m->{kit}/aapp"), "one\n", 'the kit is in place' );
    $self->eq_or_die( readlink("$m->{prefix}/bin/aapp"), "$m->{kit}/aapp", 'the link names its aapp' );

    ( $rc, $why ) = $run->( $m, { fill => $filled->( 'two', $m ) } );
    $self->eq_or_die( "$rc " . AAPP::Tests::read_text("$m->{kit}/aapp"), RETURN_OK . " two\n", 'an install over it replaces it' );

    my $by_aapp = machine('steps_aapp');
    ( $rc, $why ) = $run->( $by_aapp, { as => 'aapp', caller => undef, fill => $filled->( 'three', $by_aapp ) } );
    $self->true_or_die( $rc == RETURN_OK && record($by_aapp) =~ m{\Achown 990:980 .*^uid 990\nrun fill as \d+ home (?!/nonexistent)(\S+)}ms && !-e $1, "as the kit's user, with a temporary home that is gone", record($by_aapp) );
    my $by_root = machine('steps_root');
    ( $rc, $why ) = $run->( $by_root, { as => 'root', caller => undef, fill => $filled->( 'four', $by_root ) } );
    $self->true_or_die( $rc == RETURN_OK && record($by_root) !~ /^uid/m, 'as root itself, without a switch' );

    my %broken = (
        'a failed copy'         => [ {}, sub { return ( RETURN_FAIL, 'no disk' ); } ],
        'a copy that dies'      => [ {}, sub { die "broken\n"; } ],
        'a kit that is not one' => [ {}, sub { return ( RETURN_OK, '' ); } ],
        'a failed user switch'  => [ { set_gid => sub { return; } }, undef ],
        'a regained root'       => [ { set_uid => sub { return 1; } }, undef ],
    );
    foreach my $what ( sort keys %broken ) {
        my ( $change, $fill ) = @{ $broken{$what} };
        my $bad = { %{$m}, sys => { %{ $m->{sys} }, %{$change} } };
        my $touched = "$m->{prefix}/../touched";
        $fill //= sub { AAPP::Tests::write_text( $touched, 'x' ); return fill( $_[0], 'bad' ); };
        my ($r) = on( $bad, sub { return $self->lib_call( 'system_install', 'install', { caller => caller_user(), as => 'caller', fill => $fill } ); } );
        $self->eq_or_die( $r->{ret}[0], RETURN_FAIL, "$what refuses" );
        $self->eq_or_die( AAPP::Tests::read_text("$m->{kit}/aapp"), "two\n", "$what leaves the installed kit" );
        $self->eq_or_die( join( ',', leftovers($m) ), '', "$what leaves nothing beside it" );
        $self->true_or_die( !-e $touched, "$what: nothing is copied as root" );
    }
    return 1;
}

sub test_system_hooks_folder
{
    my ($self) = @_;
    my $m   = machine('hooks');
    my $etc = Cwd::getcwd() . '/hooks/etc/aapp';
    local $ENV{AAPP_SYS_CONF_DIR} = $etc;
    my $install = sub { my ( $as, $mark ) = @_; return on( $m, sub { return AAPP::SystemInstall::install( { caller => caller_user(), as => $as, fill => sub { return fill( $_[0], $mark ); } } ); } ); };
    my $owned   = sub { return record($m) =~ m{^chown 990:980 \Q$etc\E/hooks$}m ? 1 : 0; };
    my $mask    = umask(077);
    my ( $rc, $why ) = $install->( 'root', 'one' );
    umask($mask);
    $self->eq_or_die( $rc, RETURN_OK, 'install', $why );
    $self->eq_or_die( mode_of($etc) . ' ' . mode_of("$etc/hooks"), '0755 0755', 'the folder is made, readable by all whatever the umask' );
    $self->true_or_die( $owned->(), "and given to 'aapp'", record($m) );

    AAPP::Tests::write_text( "$etc/hooks/app.0123456789ab.tsv", "# /srv/app\n" );
    chmod( 0700, "$etc/hooks" ) or die "cannot chmod: $!\n";
    AAPP::Tests::write_text( $m->{record}, '' );
    ( $rc, $why ) = $install->( 'caller', 'two' );
    $self->true_or_die( $rc == RETURN_OK && mode_of("$etc/hooks") eq '0755' && $owned->(), 'an upgrade sets its owner and mode right', record($m) );
    $self->eq_or_die( AAPP::Tests::read_text("$etc/hooks/app.0123456789ab.tsv"), "# /srv/app\n", 'a registry in it is kept' );

    my $outside = Cwd::getcwd() . '/hooks/outside';
    File::Path::make_path($outside);
    chmod( 0700, $outside ) or die "cannot chmod: $!\n";
    rename( "$etc/hooks", "$etc/hooks.old" ) or die "cannot rename: $!\n";
    symlink( $outside, "$etc/hooks" ) or die "cannot link: $!\n";
    AAPP::Tests::write_text( $m->{record}, '' );
    my $r = on( $m, sub { return $self->perl_call( {}, 'AAPP::SystemInstall', 'hooks_folder' ); } );
    $self->true_or_die( $r->{ret}[0] == RETURN_FAIL && !$owned->() && mode_of($outside) eq '0700', 'a link in its place refuses, the folder behind it untouched', $r->{ret}[1] );
    return 1;
}

sub test_new_folder_checked
{
    my ($self) = @_;
    my $m       = machine('checked');
    my $outside = Cwd::getcwd() . '/checked/secret';
    AAPP::Tests::write_text( $outside, "secret\n" );
    chmod( 0600, $outside ) or die "cannot chmod: $!\n";
    my $run = sub { my ($more) = @_; return on( $m, sub { return AAPP::SystemInstall::install( { as => 'root', fill => sub { fill( $_[0], 'ok' ); $more->( $_[0] ); return ( RETURN_OK, '' ); } } ); } ); };

    my ( $rc, $why ) = $run->( sub { symlink( $outside, "$_[0]/lib/link" ) or die "cannot link: $!\n"; } );
    $self->true_or_die( $rc == RETURN_FAIL && $why =~ m{lib/link, which is a link}, 'a link refuses, named', $why );
    ( $rc, $why ) = $run->( sub { link( $outside, "$_[0]/lib/twin" ) or die "cannot link: $!\n"; } );
    $self->true_or_die( $rc == RETURN_FAIL && $why =~ m{lib/twin}, 'a second name of a file outside refuses', $why );
    $self->true_or_die( mode_of($outside) eq '0600' && record($m) !~ /secret|link|twin/ && !-e $m->{kit}, 'the file outside is untouched, nothing installed' );

    my $mask = umask(077);
    ( $rc, $why ) = $run->( sub {
            my ($new) = @_;
            File::Path::make_path("$new/lib/deep");
            AAPP::Tests::write_text( "$new/lib/deep/$_", "x\n" ) foreach qw(plain wide suid .hidden);
            chmod( 0666,  "$new/lib/deep/wide" );
            chmod( 04755, "$new/lib/deep/suid" );
            chmod( 02777, "$new/lib/deep" );
        } );
    umask($mask);
    $self->eq_or_die( $rc, RETURN_OK, 'a kit made under umask 077', $why );
    my %want = ( '' => '0755', '/aapp' => '0755', '/lib' => '0755', '/lib/deep' => '0755', '/lib/deep/plain' => '0644', '/lib/deep/wide' => '0644', '/lib/deep/suid' => '0755', '/lib/deep/.hidden' => '0644' );
    $self->eq_or_die( mode_of("$m->{kit}$_"), $want{$_}, "the mode of the kit's '$_'" ) foreach sort keys %want;
    $self->eq_or_die( mode_of("$m->{prefix}/bin"), '0755', 'a bin folder made there' );

    # A new folder that vanished cannot be renamed in: the installed kit must come back.
    ( $rc, $why ) = on( $m, sub { return AAPP::SystemInstall::_put_in_place( "$m->{kit}.none", $m->{kit} ); } );
    $self->true_or_die( $rc == RETURN_FAIL && AAPP::Tests::read_text("$m->{kit}/aapp") eq "ok\n", 'a failed second rename brings the old kit back', $why );
    $self->eq_or_die( join( ',', leftovers($m) ), '', 'and leaves nothing beside it' );
    return 1;
}

sub test_system_log_made
{
    my ($self) = @_;
    my $m    = machine('log');
    my $file = "$m->{logs}/kit.log";
    my $make = sub { my ( $machine, $caller ) = @_; return on( $machine, sub { return AAPP::SystemInstall::make_log($caller); } ); };
    my $mask = umask(077);
    my ( $rc, $text ) = $make->( $m, caller_user() );
    umask($mask);
    $self->eq_or_die( $rc, RETURN_OK, 'the log is made', $text );
    $self->eq_or_die( mode_of( $m->{logs} ) . ' ' . mode_of($file), '0755 0660', 'the modes of the folder and the file' );
    $self->match_or_die( record($m), qr{^chown 0:980 \S+/kit\.log$}m, 'the file is root\'s, its group aapp' );
    $self->match_or_die( record($m), qr{^run /usr/sbin/usermod -aG aapp lorand$}m, 'the caller joins the group' );
    $self->match_or_die( $text, qr/User lorand is now in the group 'aapp'.*next login/, 'and is told when it counts' );

    AAPP::Tests::write_text( $file, "a line\n" );
    chmod( 0600, $file ) or die "cannot chmod: $!\n";
    my $member = machine( 'log', groups_of => sub { return ( 1000, 980 ); } );
    ( $rc, $text ) = $make->( $member, caller_user() );
    $self->eq_or_die( "$rc '$text' " . AAPP::Tests::read_text($file) . mode_of($file), RETURN_OK . " '' a line\n0660", 'an existing log keeps its lines, its mode set right' );
    $self->true_or_die( record($member) !~ /^run/m, 'a member is not added again' );

    my $alone = machine('log');
    ( $rc, $text ) = $make->($alone);
    $self->true_or_die( $rc == RETURN_OK && $text =~ m{Run as root: /usr/sbin/usermod -aG aapp <user>} && record($alone) !~ /^run/m, 'without a caller the command is printed', $text );
    ( $rc, $text ) = $make->( machine( 'log', has_tool => sub { return 0; } ), caller_user() );
    $self->true_or_die( $rc == RETURN_OK && $text =~ /Add 'lorand' to it/, 'without a tool it says what to do', $text );
    $self->eq_or_die( join( ' ', on( $m, sub { return AAPP::SystemInstall::group_command( 'lorand', 'bsd', 'FreeBSD' ); } ) ), '/usr/sbin/pw groupmod aapp -m lorand', 'the command of FreeBSD' );

    ( $rc, $text ) = $make->( machine( 'log', group_by_name => sub { return; } ), caller_user() );
    $self->true_or_die( $rc == RETURN_FAIL && $text =~ /group 'aapp' does not exist/, 'no group, no log', $text );
    my $outside = Cwd::getcwd() . '/log/outside';
    AAPP::Tests::write_text( $outside, "mine\n" );
    chmod( 0600, $outside ) or die "cannot chmod: $!\n";
    unlink($file);
    symlink( $outside, $file ) or die "cannot link: $!\n";
    ( $rc, $text ) = $make->( $m, caller_user() );
    $self->true_or_die( $rc == RETURN_FAIL && mode_of($outside) eq '0600', 'a link in its place refuses, the file behind it untouched', $text );
    return 1;
}

sub test_project_owner
{
    my ($self) = @_;
    my $top = Cwd::getcwd() . '/owned';
    File::Path::make_path( "$top/shop/.git", "$top/shop/src/deep", "$top/none" );
    my $ask = sub {
        my ( $uid, $gid, @dir ) = @_;
        my $m = machine( 'owned/machine', file => sub { return $_[0] eq "$top/shop/.git" ? ( 040755, 2, $uid, $gid ) : (); } );
        my ( $rc, $user ) = on( $m, sub { return AAPP::SystemInstall::project_owner(@dir); } );
        return $rc == RETURN_OK ? "$user->{name} $user->{gid} $user->{git_gid}" : $user;
    };
    $self->eq_or_die( $ask->( 1000, 1200, "$top/shop/src/deep" ), 'lorand 1000 1200', 'the owner and the group of the nearest .git' );
    $self->eq_or_die( $ask->( 1000, 0,    "$top/shop" ),          'lorand 1000 1000', "the user's own group in place of root's" );
    $self->eq_or_die( $self->in_dir( "$top/shop/src", sub { return $ask->( 1000, 1200 ); } ), 'lorand 1000 1200', 'from the current folder' );
    $self->match_or_die( $ask->( 4711, 4711, "$top/shop" ), qr/user 4711\) is not known/, 'an unknown user refuses' );
    $self->eq_or_die( $ask->( 1000, 1000, "$top/none" ), "$top/none is in no Git repository.", 'and a folder in no repository' );
    return 1;
}

AAPP::Tests::run_file(__FILE__) unless caller;

1;
