package AAPP::T::Core::Signing;

use strict;
use warnings;
use utf8;
use 5.026;

use File::Path ();
use AAPP::Constants qw(RETURN_OK RETURN_FAIL);
use AAPP::Tests ();

# Each test_<name> sub is described by its line in lib/docs/core/signing.md. Run alone: prove -l t/core/signing.t
# AAPP::Signing runs in a forked child (perl_call), so every call reads the settings afresh.

# Usage     : fixture($self)
# Purpose   : A repository with one unsigned commit, the kit's hooks left out.
# Returns   : 1
sub fixture
{
    my ($self) = @_;
    $self->init_repo();
    $self->commit_in( '.', 'a.txt', "a\n", 'first' );
    $self->hookless();
    return 1;
}

# Usage     : my @ret = signing($self, 'will_sign', @args [, { env => {...} }])
# Purpose   : Calls an AAPP::Signing sub in a fresh child; a trailing hash ref gives its environment.
# Returns   : The sub's return values.
sub signing
{
    my ( $self, $sub, @args ) = @_;
    my $opt = ref( $args[-1] ) eq 'HASH' && exists $args[-1]{env} ? pop(@args) : {};
    my $r = $self->perl_call( $opt, 'AAPP::Signing', $sub, @args );
    die "AAPP::Signing::$sub died: $r->{err}\n" if !@{ $r->{ret} };
    return @{ $r->{ret} };
}

# Usage     : my $dir = conf_dir($self, $name, $text)
# Purpose   : A main.conf folder holding the text.
# Returns   : The folder.
sub conf_dir
{
    my ( $self, $name, $text ) = @_;
    my $dir = "$self->{scratch}/$name";
    File::Path::make_path($dir);
    AAPP::Tests::write_text( "$dir/main.conf", $text );
    return $dir;
}

sub test_required_from_upper_level
{
    my ($self) = @_;
    my $user  = conf_dir( $self, 'user_on', "[aapp]\nrequireGpgSigning = true\n" );
    my %on    = ( env => { AAPP_USER_CONF_DIR => $user } );
    my ( $rc, $req ) = signing( $self, 'required', \%on );
    $self->eq_or_die( "$rc $req", RETURN_OK . ' 1', 'the user main.conf requires signing' );
    $self->ok_cmd( 'git', 'config', 'aapp.requireGpgSigning', 'false' );
    ( $rc, $req ) = signing( $self, 'required', \%on );
    $self->eq_or_die( $req, 1, 'a repository false cannot lift it' );
    my $empty = conf_dir( $self, 'user_off', "[aapp]\n" );
    ( $rc, $req ) = signing( $self, 'required', { env => { AAPP_USER_CONF_DIR => $empty } } );
    $self->eq_or_die( $req, 0, 'nothing above and the repository false: not required' );
    $self->ok_cmd( 'git', 'config', 'aapp.requireGpgSigning', 'true' );
    ( $rc, $req ) = signing( $self, 'required', { env => { AAPP_USER_CONF_DIR => $empty } } );
    $self->eq_or_die( $req, 1, 'the repository can add the requirement' );

    my $usr = "$self->{scratch}/usr";
    File::Path::make_path("$usr/share/aapp-kit/lib/AAPP");
    AAPP::Tests::write_text( "$usr/share/aapp-kit/lib/AAPP/JSON.pm", "1;\n" );
    ( $rc, $req ) = signing( $self, 'required', { env => { AAPP_USER_CONF_DIR => $empty, AAPP_SYSTEM_PREFIX => $usr } } );
    $self->eq_or_die( $req, 1, 'on a system install too' );
    $self->ok_cmd( 'git', 'config', 'aapp.requireGpgSigning', 'false' );
    ( $rc, $req ) = signing( $self, 'required', { env => { AAPP_USER_CONF_DIR => $user, AAPP_SYSTEM_PREFIX => $usr } } );
    $self->eq_or_die( $req, 1, "where the user's main.conf adds it as well" );
    return 1;
}

sub test_will_sign_local_false_under_global_true
{
    my ($self) = @_;
    my $global = "$self->{scratch}/global.gitconfig";
    AAPP::Tests::write_text( $global, "[commit]\n\tgpgsign = true\n" );
    my %env = ( env => { GIT_CONFIG_GLOBAL => $global } );
    my ( $rc, $will ) = signing( $self, 'will_sign', '.', \%env );
    $self->eq_or_die( "$rc $will->{sign} $will->{scope}", RETURN_OK . ' 1 global', 'the global true signs' );
    $self->ok_cmd( 'git', 'config', 'commit.gpgsign', 'false' );
    ( $rc, $will ) = signing( $self, 'will_sign', '.', \%env );
    $self->eq_or_die( "$will->{sign} $will->{value} $will->{scope}", '0 false local', 'a local false beats it' );
    $self->match_or_die( $will->{file}, qr{\.git/config\z}, 'naming the file' );
    return 1;
}

sub test_will_sign_config_parameter
{
    my ($self) = @_;
    $self->ok_cmd( 'git', 'config', 'commit.gpgsign', 'true' );
    my ( $rc, $will ) = signing( $self, 'will_sign', '.', { env => { GIT_CONFIG_PARAMETERS => "'commit.gpgsign'='false'" } } );
    $self->eq_or_die( "$will->{sign} $will->{scope}", '0 command', 'a -c commit.gpgsign=false counts, scope command' );
    return 1;
}

sub test_required_invalid_value_refuses
{
    my ($self) = @_;
    $self->ok_cmd( 'git', 'config', 'aapp.requireGpgSigning', 'maybe' );
    my ( $rc, $why ) = signing( $self, 'required' );
    $self->eq_or_die( $rc, RETURN_FAIL, 'a value that is not a boolean is a failure, not off' );
    $self->match_or_die( $why, qr/aapp\.requireGpgSigning is 'maybe'/, 'naming the setting' );
    return 1;
}

sub test_is_signed
{
    my ($self) = @_;
    my $plain = $self->ok_cmd( 'git', 'rev-parse', 'HEAD' )->{out} =~ s/\s+\z//r;
    $self->fake_signer();
    my $signed = $self->commit_in( '.', 'b.txt', "b\n", 'signed' );
    my ( $rc, $answer ) = signing( $self, 'is_signed', [ $plain, $signed ], '.' );
    $self->eq_or_die( "$rc $answer->{$plain} $answer->{$signed}", RETURN_OK . ' 0 1', 'the plain commit unsigned, the signed one signed' );
    return 1;
}

sub test_unsigned_local
{
    my ($self) = @_;
    my $first = $self->ok_cmd( 'git', 'rev-parse', 'HEAD' )->{out} =~ s/\s+\z//r;
    my $main  = $self->ok_cmd( 'git', 'branch', '--show-current' )->{out} =~ s/\s+\z//r;
    $self->ok_cmd( 'git', 'branch', 'pushed' );
    $self->ok_cmd( 'git', 'update-ref', 'refs/remotes/origin/pushed', 'HEAD' );
    $self->ok_cmd( 'git', 'checkout', '-q', '-b', 'offline' );
    $self->commit_in( '.', 'o.txt', "o\n", 'offline audit' );
    $self->ok_cmd( 'git', 'checkout', '-q', '-b', 'plan/P1-signed', $main );
    $self->fake_signer();
    $self->commit_in( '.', 's.txt', "s\n", 'signed work' );
    $self->ok_cmd( 'git', 'config', 'commit.gpgsign', 'false' );
    $self->ok_cmd( 'git', 'checkout', '-q', $main );
    my $second = $self->commit_in( '.', 'c.txt', "c\n", 'unsigned work' );
    my ( $rc, $report ) = signing( $self, 'unsigned_local', '.' );
    my %by = map { $_->{branch} => $_ } @{$report};
    $self->eq_or_die( join( ' ', sort keys %by ), $main, 'only the branch with unpushed unsigned commits; offline, pushed and signed ones left out' );
    $self->eq_or_die( "$by{$main}{count} $by{$main}{oldest}", "1 $second", 'its count and oldest unsigned commit (the first one a remote-tracking ref holds)' );
    $self->ok_cmd( 'git', 'update-ref', '-d', 'refs/remotes/origin/pushed' );
    ( $rc, $report ) = signing( $self, 'unsigned_local', '.' );
    %by = map { $_->{branch} => $_ } @{$report};
    $self->eq_or_die( "$by{$main}{count} $by{$main}{oldest}", "2 $first", 'with no remote ref, both unsigned commits, the oldest first made' );
    return 1;
}

sub test_post_commit_reports_unsigned
{
    my ($self) = @_;
    $self->ok_cmd( 'git', 'config', 'aapp.requireGpgSigning', 'true' );
    my $sha = $self->commit_in( '.', 'd.txt', "d\n", 'slipped through' );
    my $r   = $self->perl_call( {}, 'AAPP::Hooks::PostCommit', 'run', 'AAPP::Hooks::PostCommit' );
    $self->match_or_die( $r->{err}, qr/Commit \Q${\ substr( $sha, 0, 12 )}\E is not signed, and aapp\.requireGpgSigning requires it\. Sign it: git commit --amend -S --no-edit/,
        'one error naming the commit and the fix' );
    $self->event_or_die( $r, 'signing', 'unsigned', sha => $sha );
    $self->eq_or_die( $self->ok_cmd( 'git', 'rev-parse', 'HEAD' )->{out} =~ s/\s+\z//r, $sha, 'the commit stays as made' );
    $self->ok_cmd( 'git', 'config', 'aapp.requireGpgSigning', 'false' );
    $r = $self->perl_call( {}, 'AAPP::Hooks::PostCommit', 'run', 'AAPP::Hooks::PostCommit' );
    $self->true_or_die( $r->{err} !~ /not signed/, 'not required: nothing reported' );
    return 1;
}

AAPP::Tests::run_file(__FILE__) unless caller;

1;
