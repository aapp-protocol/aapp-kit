package AAPP::Runner::Config;

use strict;
use warnings;
use utf8;
use 5.026;

use AAPP::Config       ();
use AAPP::ConfigWriter ();
use AAPP::Constants qw(RETURN_OK RETURN_FAIL RETURN_DENY CONFIG_PREFIX);
use AAPP::JSON     ();
use AAPP::Paths    ();
use AAPP::Runner   ();
use AAPP::Settings ();
use AAPP::Util     ();

# The words of 'aapp config'.
our @WORDS = qw(set add unset get list);

# Usage     : AAPP::Runner::Config->run( ( set | add | unset | get | list ) …)
# Purpose   : The config noun: reads its first parameter and runs AAPP::Runner::Config::<Word>; a bare
#             noun answers the advisory.
# Returns   : The word's result; a refusal for an unknown word.
sub run
{
    my ( $class, @args ) = @_;
    return AAPP::Runner::delegate( 'AAPP::Runner::Config', 'config word', \@WORDS, @args );
}

# Usage     : return AAPP::Runner::Config::change( 'set', @args )
# Purpose   : 'set', 'add' and 'unset': reads the arguments, has AAPP::ConfigWriter write the setting, and
#             where only root may, names the whole line to run.
# Returns   : The result: key, place, repo ('' for every repository), file, changed; or a refusal.
sub change
{
    my ( $action, @args ) = @_;
    # The value is taken out by its place: it may be empty or one of the command's own words
    my @value = $action eq 'unset' ? () : splice( @args, 1, 1 );
    my %spec  = (
        verb     => "config $action",
        targets  => [ { name => 'key', count => 'one' } ],
        keywords => { repo => 'optional' },
        tokens   => [ @AAPP::ConfigWriter::WRITE_PLACES, 'all' ],
        texts    => 0,
    );
    my ( $rc, $parsed ) = AAPP::Util::args_read( \%spec, @args );
    return AAPP::Runner::refusal($parsed) if $rc != RETURN_OK;
    return AAPP::Runner::refusal("'aapp config $action' needs a value after the key; see 'aapp help config'") if $action ne 'unset' && !@value;
    my ( $place, @more ) = grep { $parsed->{tokens}{$_} } @AAPP::ConfigWriter::WRITE_PLACES;
    return AAPP::Runner::refusal("A setting is written in one place: '$place' or '$more[0]'; see 'aapp help config'") if @more;

    my ($key) = @{ $parsed->{targets} };
    my %opt = ( place => $place, repo => $parsed->{keywords}{repo}, all => $parsed->{tokens}{all} );
    ( $rc, my $message, my $done ) = AAPP::ConfigWriter->can($action)->( $key, @value, \%opt );
    if ( $rc == RETURN_DENY ) {
        my @where = ( $place // (), $done->{repo} eq '' ? 'all' : ( 'repo', $done->{repo} ) );
        return AAPP::Runner::refusal( "$message " . _root_line( $action, substr( $done->{key}, length(CONFIG_PREFIX) ), @value, @where ) );
    }
    return AAPP::Runner::refusal("$message; see 'aapp help config'") if $rc != RETURN_OK;
    my %data;
    AAPP::JSON::set_key( \%data, $_, $done->{$_} ) foreach qw(key place repo file);
    AAPP::JSON::set_key( \%data, 'changed', $done->{changed} ? $AAPP::JSON::true : $AAPP::JSON::false );
    return { rc => RETURN_OK, message => $message, data => \%data };
}

# Usage     : my $text = _root_line('set', 'integrate', 'squash', 'repo', '/srv/shop')
# Purpose   : The line that does it as root, each word quoted for the shell. 'aapp' runs as root on a
#             system install only.
# Returns   : 'Run: sudo …', or without a system install what to do instead.
sub _root_line
{
    my (@words) = @_;
    return 'This machine has no system install, so edit that file as root.' if !AAPP::Paths::system_installed();
    require AAPP::Plan;
    require AAPP::SystemInstall;
    return 'Run: ' . AAPP::SystemInstall::command_line( join( ' ', 'config', map { AAPP::Plan::shell_quote($_) } @words ) );
}

# Usage     : my $row = AAPP::Runner::Config::row('aapp.integrate')
# Purpose   : A setting as 'get' and 'list' give it: its values, their level, and the levels that set it
#             and are not read.
# Returns   : { key, values, source, default, unread => [{ source, values }] }; 'source' is undef when no
#             level that counts sets it, 'default' when it has none.
sub row
{
    my ($name) = @_;
    my %row;
    AAPP::JSON::set_key( \%row, 'key',     $name );
    AAPP::JSON::set_key( \%row, 'values',  [ AAPP::Config::get_all($name) ] );
    AAPP::JSON::set_key( \%row, 'source',  AAPP::Config::source($name) );
    AAPP::JSON::set_key( \%row, 'default', AAPP::Settings::find($name)->{default} );
    my @unread;
    foreach my $level ( AAPP::Config::unread($name) ) {
        my ( $source, @values ) = @{$level};
        push @unread, { source => $source, values => \@values };
    }
    AAPP::JSON::set_key( \%row, 'unread', \@unread );
    return \%row;
}

# Usage     : my $text = AAPP::Runner::Config::level_text('system:repo')
# Purpose   : A level of the settings in words.
# Returns   : '/etc/aapp/main.conf, for this repository', or 'git config'.
sub level_text
{
    my ($source) = @_;
    return 'git config' if $source eq 'repository';
    my ( $level, $scope ) = split( /:/, $source );
    return AAPP::Config::main_conf($level) . ( $scope eq 'repo' ? ', for this repository' : ', for every repository' );
}

1;
