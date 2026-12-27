package AAPP::T::Core::Git::Config;

use strict;
use warnings;
use utf8;
use 5.026;

use AAPP::Constants qw(RETURN_OK);
use AAPP::Tests ();

# Each test_<name> sub is described by its line in lib/docs/core/git.md. Run alone: prove -l t/core/git/config.t
# AAPP::Git::Config is called in-process; git config itself reads back what the subs wrote.

# Usage     : fixture($self)
# Purpose   : An empty repository in the module's fixture directory.
# Returns   : 1
sub fixture
{
    my ($self) = @_;
    return $self->init_repo();
}

sub test_config_round_trip
{
    my ($self) = @_;
    require AAPP::Git::Config;
    my ( $rc, $value ) = AAPP::Git::Config::config_get('aapp.testKey');
    $self->eq_or_die( "$rc '$value'", RETURN_OK . " ''", 'a key not set is no answer, not a failure' );
    ($rc) = AAPP::Git::Config::config_set( 'aapp.testKey', 'one' );
    $self->eq_or_die( $rc, RETURN_OK, 'set' );
    ( $rc, $value ) = AAPP::Git::Config::config_get('aapp.testKey');
    $self->eq_or_die( "$rc $value", RETURN_OK . ' one', 'get reads the value just set (the cache follows the write)' );
    $self->eq_or_die( $self->ok_cmd( 'git', 'config', '--get', 'aapp.testKey' )->{out} =~ s/\s+\z//r, 'one', 'git holds the value' );
    $self->ok_cmd( 'git', 'config', 'aapp.testKey', 'moved' );
    ( undef, $value ) = AAPP::Git::Config::config_get('aapp.testKey');
    my ( undef, $fresh ) = AAPP::Git::Config::config_get( 'aapp.testKey', { fresh => 1 } );
    $self->eq_or_die( "$value $fresh", 'one moved', 'another process moved the value: the cache keeps it, fresh reads it again' );
    ($rc) = AAPP::Git::Config::config_set( 'aapp.testKey', 'one' );
    $self->eq_or_die( $rc, RETURN_OK, 'set back' );
    foreach my $value (qw(a b c)) {
        ($rc) = AAPP::Git::Config::config_set( 'aapp.testList', $value, { add => 1 } );
        $self->eq_or_die( $rc, RETURN_OK, "add $value" );
    }
    my $all;
    ( $rc, $all ) = AAPP::Git::Config::config_all('aapp.testList');
    $self->eq_or_die( "$rc " . join( ',', @{$all} ), RETURN_OK . ' a,b,c', 'get all reads every value, in order' );
    ( $rc, $all ) = AAPP::Git::Config::config_all('aapp.noList');
    $self->eq_or_die( "$rc " . scalar( @{$all} ), RETURN_OK . ' 0', 'get all of a key not set is an empty list' );
    ($rc) = AAPP::Git::Config::config_unset('aapp.testList');
    $self->eq_or_die( $rc, RETURN_OK, 'unset' );
    ( $rc, $all ) = AAPP::Git::Config::config_all('aapp.testList');
    $self->eq_or_die( scalar( @{$all} ), 0, 'unset removes every value' );
    $self->fail_cmd( 'git', 'config', '--get-all', 'aapp.testList' );
    return 1;
}

sub test_scope_reads_one_file
{
    my ($self) = @_;
    require AAPP::Git::Config;
    $self->ok_cmd( 'git', 'config', 'extensions.worktreeConfig', 'true' );
    $self->ok_cmd( 'git', 'config', '--worktree', 'aapp.aiAgent', 'Wt' );
    $self->ok_cmd( 'git', 'config', 'aapp.aiVendor', 'Repo' );
    my ( $rc, $value ) = AAPP::Git::Config::config_get( 'aapp.aiAgent', { scope => 'worktree' } );
    $self->eq_or_die( "$rc $value", RETURN_OK . ' Wt', 'a worktree setting in the worktree scope' );
    ( $rc, $value ) = AAPP::Git::Config::config_get( 'aapp.aiVendor', { scope => 'worktree' } );
    $self->eq_or_die( "$rc '$value'", RETURN_OK . " ''", 'a repository setting is not in the worktree scope' );
    ( $rc, $value ) = AAPP::Git::Config::config_get('aapp.aiVendor');
    $self->eq_or_die( "$rc $value", RETURN_OK . ' Repo', 'every level without a scope' );
    return 1;
}

sub test_config_origin
{
    my ($self) = @_;
    require AAPP::Git::Config;
    my ( $rc, $o ) = AAPP::Git::Config::config_origin('aapp.originKey');
    $self->eq_or_die( "$rc '$o->{value}' '$o->{scope}' '$o->{file}'", RETURN_OK . " '' '' ''", 'a key not set: empty answers, no failure' );
    $self->ok_cmd( 'git', 'config', 'aapp.originKey', 'false' );
    ( $rc, $o ) = AAPP::Git::Config::config_origin('aapp.originKey');
    $self->eq_or_die( "$rc $o->{value} $o->{scope}", RETURN_OK . ' false local', 'the value and its level' );
    $self->match_or_die( $o->{file}, qr{\.git/config\z}, 'and the file that set it' );
    {
        local $ENV{GIT_CONFIG_PARAMETERS} = "'aapp.originkey'='true'";
        ( $rc, $o ) = AAPP::Git::Config::config_origin('aapp.originKey');
        $self->eq_or_die( "$o->{value} $o->{scope}", 'true command', 'a -c value of the process wins, scope command' );
    }
    return 1;
}

AAPP::Tests::run_file(__FILE__) unless caller;

1;
