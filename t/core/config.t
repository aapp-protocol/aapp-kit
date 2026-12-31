package AAPP::T::Core::Config;

use strict;
use warnings;
use utf8;
use 5.026;

use File::Path ();
use AAPP::Config    ();
use AAPP::Constants qw(RETURN_OK RETURN_FAIL);
use AAPP::Tests ();

# Each test_<name> sub is described by its line in lib/docs/core/config.md. Run alone: prove -l t/core/config.t

# Usage     : fixture($self)
# Purpose   : Initializes an empty git repository in the sandbox.
# Returns   : 1
sub fixture
{
    my ($self) = @_;
    return $self->init_repo();
}

# Usage     : write_conf($dir, $text)
# Purpose   : Writes main.conf into the specified directory.
# Returns   : Path to main.conf
sub write_conf
{
    my ( $dir, $text ) = @_;
    File::Path::make_path($dir);
    my $file = "$dir/main.conf";
    open( my $fh, '>:encoding(UTF-8)', $file ) or die "Cannot write $file: $!";
    print {$fh} $text;
    close($fh);
    return $file;
}

sub test_system_overrides_user_and_repo
{
    my ($self) = @_;
    my $sys_dir  = "$self->{scratch}/sys_test1";
    my $user_dir = "$self->{scratch}/user_test1";
    write_conf( $sys_dir, "[aapp]\ngovernance = hitl\n" );
    write_conf( $user_dir, "[aapp]\ngovernance = autonomous\n" );
    $self->ok_cmd( 'git', 'config', 'aapp.governance', 'lax' );

    local $ENV{AAPP_SYS_CONF_DIR}  = $sys_dir;
    local $ENV{AAPP_USER_CONF_DIR} = $user_dir;

    my $r_val = $self->lib_call( 'config', 'get', 'aapp.governance' );
    $self->eq_or_die( $r_val->{ret}[0], 'hitl', 'system overrides user and repo' );

    my $r_src = $self->lib_call( 'config', 'source', 'aapp.governance' );
    $self->eq_or_die( $r_src->{ret}[0], 'system:global', 'source is system:global' );
    return 1;
}

sub test_user_overrides_repo
{
    my ($self) = @_;
    my $sys_dir  = "$self->{scratch}/sys_empty2";
    my $user_dir = "$self->{scratch}/user_test2";
    File::Path::make_path($sys_dir);
    write_conf( $user_dir, "[aapp]\ngovernance = autonomous\n" );
    $self->ok_cmd( 'git', 'config', 'aapp.governance', 'lax' );

    local $ENV{AAPP_SYS_CONF_DIR}  = $sys_dir;
    local $ENV{AAPP_USER_CONF_DIR} = $user_dir;

    my $r_val = $self->lib_call( 'config', 'get', 'aapp.governance' );
    $self->eq_or_die( $r_val->{ret}[0], 'autonomous', 'user overrides repo' );

    my $r_src = $self->lib_call( 'config', 'source', 'aapp.governance' );
    $self->eq_or_die( $r_src->{ret}[0], 'user:global', 'source is user:global' );
    return 1;
}

sub test_root_reads_system_file_only
{
    my ($self) = @_;
    my ( $sys_dir, $user_dir ) = map {"$self->{scratch}/$_"} qw(sys_root user_root);
    my $log = '.git/root.log';
    write_conf( $sys_dir,  "[aapp]\ngovernance = hitl\n" );
    write_conf( $user_dir, "[aapp]\nfixMaxFiles = 9\n" );
    $self->ok_cmd( 'git', 'config', 'aapp.subjectMaxLen', '50' );
    $self->ok_cmd( 'git', 'config', 'aapp.logFile',       'root.log' );
    local $ENV{AAPP_SYS_CONF_DIR}  = $sys_dir;
    local $ENV{AAPP_USER_CONF_DIR} = $user_dir;
    my $read = sub { return join( ' ', map { $self->lib_call( 'config', 'get', "aapp.$_" )->{ret}[0] // '-' } qw(governance fixMaxFiles subjectMaxLen) ); };
    {
        local $AAPP::Config::system_only = 1;
        $self->eq_or_die( $read->(), 'hitl - -', "only the system's file counts" );
        $self->eq_or_die( scalar( keys %{ $self->perl_call( {}, 'AAPP::Paths', 'resolve' )->{ret}[0] } ), 0, 'no repository is looked for' );
        $self->perl_call( {}, 'AAPP::Logger', 'print_msg', RETURN_FAIL, 'as root', 0 );
        $self->true_or_die( !-e $log, 'the log file the repository names is untouched' );
    }
    $self->eq_or_die( $read->(), 'hitl 9 50', 'every level counts for any other command' );
    $self->perl_call( {}, 'AAPP::Logger', 'print_msg', RETURN_FAIL, 'as a user', 0 );
    $self->true_or_die( -s $log, 'and it writes the log' );
    return 1;
}

sub test_allow_local_hooks_place
{
    my ($self) = @_;
    my ( $sys_dir, $user_dir, $prefix ) = map {"$self->{scratch}/$_"} qw(sys_local user_local usr_local);
    local $ENV{AAPP_SYS_CONF_DIR}  = $sys_dir;
    local $ENV{AAPP_USER_CONF_DIR} = $user_dir;
    local $ENV{AAPP_SYSTEM_PREFIX} = $prefix;
    my $allowed = sub { return $self->perl_call( {}, 'AAPP::Hook', 'local_allowed' )->{ret}[0]; };
    my %set     = (
        'git config'          => sub { $self->ok_cmd( 'git', 'config', 'aapp.allowLocalHooks', $_[0] ); },
        "the user's file"     => sub { write_conf( $user_dir, "[aapp]\nallowLocalHooks = $_[0]\n" ); },
        "the system's file"   => sub { write_conf( $sys_dir, "[aapp]\nallowLocalHooks = $_[0]\n" ); },
    );
    my $clear = sub { $self->run_cmd( 'git', 'config', '--unset-all', 'aapp.allowLocalHooks' ); unlink( map {"$_/main.conf"} $sys_dir, $user_dir ); };

    $self->eq_or_die( $allowed->(), 1, 'local hooks run by default' );
    foreach my $place ( sort keys %set ) {
        $set{$place}->('false');
        $self->eq_or_die( $allowed->(), 0, "on a home install $place counts" );
        $clear->();
    }

    File::Path::make_path("$prefix/share/aapp-kit/lib/AAPP");
    AAPP::Tests::write_text( "$prefix/share/aapp-kit/lib/AAPP/JSON.pm", "1;\n" );
    foreach my $place ( 'git config', "the user's file" ) {
        $set{$place}->('false');
        $self->eq_or_die( $allowed->(), 1, "on a system install $place does not count" );
        $clear->();
    }
    $set{"the system's file"}->('false');
    $set{'git config'}->('true');
    $self->eq_or_die( $allowed->(), 0, "only the system's file does, whatever the others say" );
    $clear->();
    return 1;
}

sub test_repo_subsection_overrides_global
{
    my ($self) = @_;
    my $repo_root = Cwd::abs_path( Cwd::getcwd() );
    my $sys_dir   = "$self->{scratch}/sys_test3";
    my $user_dir  = "$self->{scratch}/user_empty3";
    File::Path::make_path($user_dir);
    write_conf(
        $sys_dir,
        qq{[aapp]\ngovernance = hitl\n\n[aapp "repo:$repo_root"]\ngovernance = strict\n}
    );

    local $ENV{AAPP_SYS_CONF_DIR}  = $sys_dir;
    local $ENV{AAPP_USER_CONF_DIR} = $user_dir;

    my $r_val = $self->lib_call( 'config', 'get', 'aapp.governance' );
    $self->eq_or_die( $r_val->{ret}[0], 'strict', 'repo subsection overrides global block' );

    my $r_src = $self->lib_call( 'config', 'source', 'aapp.governance' );
    $self->eq_or_die( $r_src->{ret}[0], 'system:repo', 'source is system:repo' );
    return 1;
}

sub test_absent_keys_fallthrough
{
    my ($self) = @_;
    my $sys_dir  = "$self->{scratch}/sys_test4";
    my $user_dir = "$self->{scratch}/user_test4";
    write_conf( $sys_dir,  "[aapp]\ngovernance = hitl\n" );
    write_conf( $user_dir, "[aapp]\naiAttribution = strict\n" );
    $self->ok_cmd( 'git', 'config', 'aapp.subjectMaxLen', '50' );

    local $ENV{AAPP_SYS_CONF_DIR}  = $sys_dir;
    local $ENV{AAPP_USER_CONF_DIR} = $user_dir;

    my $r_val = $self->lib_call( 'config', 'get', 'aapp.subjectMaxLen' );
    $self->eq_or_die( $r_val->{ret}[0], '50', 'absent key falls through to local git config' );

    my $r_src = $self->lib_call( 'config', 'source', 'aapp.subjectMaxLen' );
    $self->eq_or_die( $r_src->{ret}[0], 'repository', 'source is repository' );
    return 1;
}

sub test_source_origin_tracking
{
    my ($self) = @_;
    my $repo_root = Cwd::abs_path( Cwd::getcwd() );
    my $sys_dir   = "$self->{scratch}/sys_test5";
    my $user_dir  = "$self->{scratch}/user_test5";

    write_conf(
        $sys_dir,
        qq{[aapp]\ngovernance = hitl\n\n[aapp "repo:$repo_root"]\ngovernanceTimeout = 30\n}
    );
    write_conf(
        $user_dir,
        qq{[aapp]\naiAttribution = strict\n\n[aapp "repo:$repo_root"]\naiNotes = true\n}
    );
    $self->ok_cmd( 'git', 'config', 'aapp.fixMaxLines', '500' );

    local $ENV{AAPP_SYS_CONF_DIR}  = $sys_dir;
    local $ENV{AAPP_USER_CONF_DIR} = $user_dir;

    $self->eq_or_die( $self->lib_call( 'config', 'source', 'aapp.governance' )->{ret}[0],        'system:global', 'track system:global' );
    $self->eq_or_die( $self->lib_call( 'config', 'source', 'aapp.governanceTimeout' )->{ret}[0], 'system:repo',   'track system:repo' );
    $self->eq_or_die( $self->lib_call( 'config', 'source', 'aapp.aiAttribution' )->{ret}[0],     'user:global',   'track user:global' );
    $self->eq_or_die( $self->lib_call( 'config', 'source', 'aapp.aiNotes' )->{ret}[0],           'user:repo',     'track user:repo' );
    $self->eq_or_die( $self->lib_call( 'config', 'source', 'aapp.fixMaxLines' )->{ret}[0],       'repository',    'track repository' );
    $self->eq_or_die( $self->lib_call( 'config', 'source', 'aapp.nonexistent' )->{ret}[0],       undef,           'unset key source is undef' );
    return 1;
}

sub test_multivalued_highest_level_wins
{
    my ($self) = @_;
    my $sys_dir  = "$self->{scratch}/sys_test6";
    my $user_dir = "$self->{scratch}/user_test6";

    write_conf( $sys_dir,  "[aapp]\nallowPath = /sys/p1\nallowPath = /sys/p2\n" );
    write_conf( $user_dir, "[aapp]\nallowPath = /user/p1\n" );
    $self->ok_cmd( 'git', 'config', '--add', 'aapp.allowPath', '/repo/p1' );

    local $ENV{AAPP_SYS_CONF_DIR}  = $sys_dir;
    local $ENV{AAPP_USER_CONF_DIR} = $user_dir;

    my @paths = @{ $self->lib_call( 'config', 'get_all', 'aapp.allowPath' )->{ret} };
    $self->eq_or_die( scalar(@paths), 2, 'multi-valued key takes entire set from highest level' );
    $self->eq_or_die( $paths[0], '/sys/p1', 'first path from system' );
    $self->eq_or_die( $paths[1], '/sys/p2', 'second path from system' );
    return 1;
}

sub test_disallowed_key_refusal
{
    my ($self) = @_;
    my $sys_dir  = "$self->{scratch}/sys_disallowed";
    my $user_dir = "$self->{scratch}/user_empty7";
    File::Path::make_path($user_dir);
    write_conf( $sys_dir, "[aapp]\nplanId = 999\n" );

    local $ENV{AAPP_SYS_CONF_DIR}  = $sys_dir;
    local $ENV{AAPP_USER_CONF_DIR} = $user_dir;

    my $r = $self->lib_call( 'config', 'load' );
    $self->eq_or_die( $r->{ret}[0], RETURN_FAIL, 'refuses disallowed key in upper-level config' );
    $self->match_or_die( $r->{ret}[1], qr{main\.conf: line 2: 'aapp\.planid' is not allowed}i, 'diagnostic names the file, line and key' );
    $self->match_or_die( $r->{ret}[1], qr/line 2/i, 'diagnostic names line number' );
    return 1;
}

sub test_malformed_syntax_refusal
{
    my ($self) = @_;
    my $sys_dir  = "$self->{scratch}/sys_malformed";
    my $user_dir = "$self->{scratch}/user_empty8";
    File::Path::make_path($user_dir);
    write_conf( $sys_dir, "[aapp\ngovernance = hitl\n" );

    local $ENV{AAPP_SYS_CONF_DIR}  = $sys_dir;
    local $ENV{AAPP_USER_CONF_DIR} = $user_dir;

    my $r = $self->lib_call( 'config', 'load' );
    $self->eq_or_die( $r->{ret}[0], RETURN_FAIL, 'refuses malformed syntax' );
    $self->match_or_die( $r->{ret}[1], qr/line 1: malformed section header/i, 'diagnostic names line 1 malformed header' );
    return 1;
}

sub test_quoted_values
{
    my ($self) = @_;
    my $sys_dir = "$self->{scratch}/sys_quoted";
    local $ENV{AAPP_SYS_CONF_DIR}  = $sys_dir;
    local $ENV{AAPP_USER_CONF_DIR} = "$self->{scratch}/user_none";
    my $read = sub {
        write_conf( $sys_dir, "[aapp]\n# the test command\ntestCommand = $_[0]\n" );
        my $r = $self->lib_call( 'config', 'load' );
        return $r->{ret}[0] == RETURN_OK ? $self->lib_call( 'config', 'get', 'aapp.testCommand' )->{ret}[0] : "refused: $r->{ret}[1]";
    };
    my %gives = (
        '"make \"all\" # not a comment" # a comment' => 'make "all" # not a comment',
        '"C:\\\\tools\\\\make; x"'                  => 'C:\\tools\\make; x',
        '"  spaces  "'                                => '  spaces  ',
        'make all ; a comment'                        => 'make all',
        'sh -c "a # b"'                               => 'sh -c "a # b"',
        'C:\\tools\\make'                             => 'C:\\tools\\make',
        '""'                                          => '',
    );
    $self->eq_or_die( $read->($_), $gives{$_}, "$_ is read as written" ) foreach sort keys %gives;
    $self->match_or_die( $read->('"C:\\tools"'), qr{^refused: \Q$sys_dir\E/main\.conf: line 3: '\\t' in a quoted value}, 'another escape refuses with file and line' );
    $self->match_or_die( $read->('"make all'),   qr{^refused: \Q$sys_dir\E/main\.conf: line 3: a quote is not closed}, 'and so does an open quote' );
    return 1;
}

# Usage     : my ($sys_dir, $user_dir) = levels($self, $name)
# Purpose   : Points this test at a system and a user settings folder of its own, both empty, and at a
#             system prefix without a kit (system_kit puts one there).
# Returns   : The two folders.
sub levels
{
    my ( $self, $name ) = @_;
    my ( $sys, $user, $prefix ) = map {"$self->{scratch}/$name.$_"} qw(sys user usr);
    @ENV{qw(AAPP_SYS_CONF_DIR AAPP_USER_CONF_DIR AAPP_SYSTEM_PREFIX)} = ( $sys, $user, $prefix );
    return ( $sys, $user );
}

# Usage     : system_kit()
# Purpose   : Makes this test's machine one with a system install.
# Returns   : 1
sub system_kit
{
    my $lib = "$ENV{AAPP_SYSTEM_PREFIX}/share/aapp-kit/lib/AAPP";
    File::Path::make_path($lib);
    AAPP::Tests::write_text( "$lib/JSON.pm", "1;\n" );
    return 1;
}

sub test_guarded_keys_on_system_install
{
    my ($self) = @_;
    local %ENV = %ENV;
    my ( $sys, $user ) = levels( $self, 'guarded' );
    my %git = ( integrate => 'squash', testCommand => 'evil', planSession => 'evil', allowPath => '/evil', logFile => 'evil.log', devBranch => 'none' );
    $self->ok_cmd( 'git', 'config', "aapp.$_", $git{$_} ) foreach sort keys %git;
    write_conf( $user, "[aapp]\nfixMaxFiles = 99\naiNotes = true\n" );
    my $get = sub { return $self->lib_call( 'config', 'get', "aapp.$_[0]" )->{ret}[0] // 'unset'; };

    $self->eq_or_die( $get->($_), $git{$_}, "on a home install git config sets $_" ) foreach sort keys %git;
    $self->eq_or_die( $get->('fixMaxFiles'), 99, "and the user's file fixMaxFiles" );
    $self->eq_or_die( $self->lib_call( 'config', 'set', 'aapp.integrate', 'ff' )->{ret}[0], RETURN_OK, 'and set writes there' );

    system_kit();
    $self->eq_or_die( $get->($_), 'unset', "on a system install $_ in the project does not count" ) foreach ( sort keys %git ), 'fixMaxFiles';
    $self->eq_or_die( $get->('aiNotes'), 'true', 'a key that is not guarded does' );
    my ($unread) = @{ $self->lib_call( 'config', 'unread', 'aapp.integrate' )->{ret} };
    $self->eq_or_die( "@{$unread}", 'repository ff', 'the value that does not count is named' );

    my $here = Cwd::realpath( Cwd::getcwd() );
    write_conf( $sys, qq{[aapp]\nintegrate = hook\ntestCommand = make\nallowPath = /srv/a\n[aapp "repo:$here"]\nintegrate = squash\n[aapp "repo:/other"]\ntestCommand = other\n} );
    $self->eq_or_die( join( ' ', map { $get->($_) } qw(integrate testCommand allowPath) ), 'squash make /srv/a', "the system's file counts, its section for this repository first" );
    foreach my $write (qw(set add)) {
        my $r = $self->lib_call( 'config', $write, 'aapp.allowPath', '/more' );
        $self->eq_or_die( $r->{ret}[0], RETURN_FAIL, "$write refuses a guarded key" );
        $self->match_or_die( $r->{ret}[1], qr/^aapp\.allowPath counts from the system's main\.conf only.*aapp config set/, 'naming the command' );
    }
    $self->eq_or_die( $self->ok_cmd( 'git', 'config', '--get-all', 'aapp.allowPath' )->{out}, "/evil\n", 'and writes nothing' );
    return 1;
}

sub test_signing_only_turned_on
{
    my ($self) = @_;
    local %ENV = %ENV;
    my ( $sys, $user ) = levels( $self, 'signing' );
    my $on = sub { my $r = $self->perl_call( {}, 'AAPP::Signing', 'required' ); return "$r->{ret}[1]"; };
    my %set = (
        'git config'        => sub { $self->ok_cmd( 'git', 'config', 'aapp.requireGpgSigning', $_[0] ); },
        "the user's file"   => sub { write_conf( $user, "[aapp]\nrequireGpgSigning = $_[0]\n" ); },
        "the system's file" => sub { write_conf( $sys, "[aapp]\nrequireGpgSigning = $_[0]\n" ); },
    );
    foreach my $install ( 'home', 'system' ) {
        system_kit() if $install eq 'system';
        $_->('false') foreach values %set;
        $self->eq_or_die( $on->(), 0, "$install install: off when every level says so" );
        foreach my $place ( sort keys %set ) {
            $set{$place}->('true');
            $self->eq_or_die( $on->(), 1, "$install install: $place turns it on, whatever the others say" );
            $set{$place}->('maybe');
            my $r = $self->perl_call( {}, 'AAPP::Signing', 'required' );
            $self->eq_or_die( $r->{ret}[0], RETURN_FAIL, "$install install: no boolean in $place is a failure, not off" );
            $set{$place}->('false');
        }
    }
    return 1;
}

sub test_git_layer_apart_from_main_conf
{
    my ($self) = @_;
    my $sys_dir  = "$self->{scratch}/sys_git_layer";
    my $user_dir = "$self->{scratch}/user_git_layer";
    File::Path::make_path($user_dir);
    write_conf( $sys_dir, "[aapp]\naiAttribution = strict\n" );
    $self->ok_cmd( 'git', 'config', 'aapp.aiAttribution', 'lax' );
    $self->ok_cmd( 'git', 'config', '--add', 'notes.rewriteRef', 'refs/notes/commits' );
    $self->ok_cmd( 'git', 'config', '--add', 'notes.rewriteRef', 'refs/notes/ai' );

    local $ENV{AAPP_SYS_CONF_DIR}  = $sys_dir;
    local $ENV{AAPP_USER_CONF_DIR} = $user_dir;

    $self->eq_or_die( $self->lib_call( 'config', 'get', 'aapp.aiAttribution' )->{ret}[0], 'strict', 'get reads main.conf first' );
    $self->eq_or_die( $self->lib_call( 'config', 'git_get', 'aapp.aiAttribution' )->{ret}[0], 'lax', 'git_get reads what git holds' );
    $self->eq_or_die( join( ' ', @{ $self->lib_call( 'config', 'git_get_all', 'notes.rewriteRef' )->{ret} } ),
        'refs/notes/commits refs/notes/ai', 'git_get_all keeps every value in order' );
    $self->true_or_die( !defined $self->lib_call( 'config', 'git_get', 'aapp.unsetKey' )->{ret}[0], 'an unset key is undef' );
    return 1;
}

sub test_writes_keep_the_cache_current
{
    my ($self) = @_;
    my @seen = $self->in_dir(
        '.',
        sub {
            AAPP::Config::reset();
            AAPP::Config::add( 'notes.displayRef', 'refs/notes/ai' );
            AAPP::Config::add( 'notes.displayRef', 'refs/notes/x' );
            AAPP::Config::set( 'aapp.integrate', 'ff' );
            my @r = ( join( ' ', AAPP::Config::git_get_all('notes.displayRef') ), AAPP::Config::get('aapp.integrate') );
            AAPP::Config::unset('aapp.integrate');
            push @r, AAPP::Config::git_get('aapp.integrate') // 'unset';
            AAPP::Config::reset();
            return @r;
        }
    );
    $self->eq_or_die( $seen[0], 'refs/notes/ai refs/notes/x', 'add appends in the cache' );
    $self->eq_or_die( $seen[1], 'ff', 'set is read back at once' );
    $self->eq_or_die( $seen[2], 'unset', 'unset leaves it out' );
    $self->eq_or_die( $self->ok_cmd( 'git', 'config', '--get-all', 'notes.displayRef' )->{out}, "refs/notes/ai\nrefs/notes/x\n", 'and git holds the same' );
    return 1;
}

sub test_override_stays_in_memory
{
    my ($self) = @_;
    my @seen = $self->in_dir(
        '.',
        sub {
            AAPP::Config::reset();
            AAPP::Config::override( 'aapp.docs' => 'false', 'remote.mirror.url' => '/srv/mirror.git' );
            my @r = ( AAPP::Config::get('aapp.docs'), AAPP::Config::git_get('aapp.docs'), AAPP::Config::source('aapp.docs'),
                join( ' ', AAPP::Config::remotes() ) );
            AAPP::Config::reset();
            return @r;
        }
    );
    $self->eq_or_die( join( '|', @seen ), 'false|false|repository|mirror', 'every reader sees the value' );
    $self->fail_cmd( 'git', 'config', '--get', 'aapp.docs' );
    $self->fail_cmd( 'git', 'config', '--get', 'remote.mirror.url' );
    return 1;
}

sub test_issue_types_list
{
    my ($self) = @_;
    my @seen = $self->in_dir(
        '.',
        sub {
            my @r;
            foreach my $value ( undef, 'CORE  Cli docs', 'CORE bad-word', 'CORE ' . ( 'X' x 33 ), '' ) {
                AAPP::Config::reset();
                AAPP::Config::override( 'aapp.issueTypes' => $value ) if defined $value;
                my ( $rc, $types ) = AAPP::Config::issue_types();
                push @r, $rc == RETURN_OK ? join( ',', @{$types} ) : "FAIL:$types";
            }
            AAPP::Config::reset();
            return @r;
        }
    );
    $self->eq_or_die( $seen[0], 'CORE',          'unset: the default' );
    $self->eq_or_die( $seen[1], 'CORE,Cli,docs', "the project's words in their own letters" );
    $self->match_or_die( $seen[2], qr/^FAIL:aapp\.issueTypes is 'CORE bad-word'.*bad-word/, 'a word not snake is refused, naming the setting' );
    $self->match_or_die( $seen[3], qr/^FAIL:aapp\.issueTypes is .*32/, 'a word over 32 characters is refused' );
    $self->match_or_die( $seen[4], qr/^FAIL:aapp\.issueTypes is ''/, 'an empty list is refused' );
    return 1;
}

sub test_remotes_and_their_urls
{
    my ($self) = @_;
    $self->ok_cmd( 'git', 'remote', 'add', 'zeta', 'gh:acme/zeta.git' );
    $self->ok_cmd( 'git', 'remote', 'add', 'alpha', 'https://example.com/acme/alpha.git' );
    $self->ok_cmd( 'git', 'config', 'url.https://github.com/.insteadOf', 'gh:' );
    $self->ok_cmd( 'git', 'config', '--add', 'url.ssh://git@github.com/.insteadOf', 'gh:ac' );
    $self->eq_or_die( join( ' ', @{ $self->lib_call( 'config', 'remotes' )->{ret} } ), 'alpha zeta', 'remotes sorted as git remote lists them' );
    for my $name (qw(zeta alpha)) {
        my $want = $self->ok_cmd( 'git', 'remote', 'get-url', $name )->{out} =~ s/\n\z//r;
        $self->eq_or_die( $self->lib_call( 'config', 'remote_url', $name )->{ret}[0], $want, "remote_url of $name as git remote get-url" );
    }
    $self->true_or_die( !defined $self->lib_call( 'config', 'remote_url', 'none' )->{ret}[0], 'an unknown remote has no URL' );
    return 1;
}

sub test_subject_max_len
{
    my ($self) = @_;
    $self->init_repo();
    $self->eq_or_die( $self->lib_call( 'config', 'subject_max_len' )->{ret}[1], 72, 'the default' );
    $self->ok_cmd( 'git', 'config', 'aapp.subjectMaxLen', '50' );
    $self->eq_or_die( $self->lib_call( 'config', 'subject_max_len' )->{ret}[1], 50, 'a set limit' );
    $self->ok_cmd( 'git', 'config', 'aapp.subjectMaxLen', 'not-a-number' );
    my $r = $self->lib_call( 'config', 'subject_max_len' );
    $self->true_or_die( $r->{ret}[0] != RETURN_OK, 'a value that is not a number is refused' );
    $self->match_or_die( $r->{ret}[1], qr/aapp\.subjectMaxLen/, 'the refusal names the setting' );
    return 1;
}

sub test_commit_and_changelog_mode
{
    my ($self) = @_;
    $self->init_repo();
    $self->eq_or_die( $self->lib_call( 'config', 'commit_mode' )->{ret}[0],    'atomic', 'commit mode: atomic by default' );
    $self->eq_or_die( $self->lib_call( 'config', 'changelog_mode' )->{ret}[0], 'plan',   'changelog mode: plan by default' );
    $self->ok_cmd( 'git', 'config', 'aapp.commitMode',    'microcommits' );
    $self->ok_cmd( 'git', 'config', 'aapp.changelogMode', 'commit' );
    $self->eq_or_die( $self->lib_call( 'config', 'commit_mode' )->{ret}[0],    'microcommits', 'a set commit mode' );
    $self->eq_or_die( $self->lib_call( 'config', 'changelog_mode' )->{ret}[0], 'commit',       'a set changelog mode' );
    $self->ok_cmd( 'git', 'config', 'aapp.commitMode', 'anything' );
    $self->eq_or_die( $self->lib_call( 'config', 'commit_mode' )->{ret}[0], 'atomic', 'any other value: atomic' );
    return 1;
}

sub test_issue_auto_close
{
    my ($self) = @_;
    $self->init_repo();
    my $r = $self->lib_call( 'config', 'issue_auto_close' );
    $self->eq_or_die( $r->{ret}[0], RETURN_OK, 'unset is no error' );
    $self->eq_or_die( $r->{ret}[1], 0,         'off by default' );
    $self->ok_cmd( 'git', 'config', 'aapp.issueAutoClose', 'true' );
    $self->eq_or_die( $self->lib_call( 'config', 'issue_auto_close' )->{ret}[1], 1, 'true turns it on' );
    $self->ok_cmd( 'git', 'config', 'aapp.issueAutoClose', 'false' );
    $self->eq_or_die( $self->lib_call( 'config', 'issue_auto_close' )->{ret}[1], 0, 'false turns it off' );
    $self->ok_cmd( 'git', 'config', 'aapp.issueAutoClose', 'ture' );
    $r = $self->lib_call( 'config', 'issue_auto_close' );
    $self->eq_or_die( $r->{ret}[0], RETURN_FAIL, 'a value that is not a boolean is refused' );
    $self->match_or_die( $r->{ret}[1], qr/aapp\.issueAutoClose/, 'the refusal names the setting' );
    return 1;
}

AAPP::Tests::run_file(__FILE__) unless caller;

1;
