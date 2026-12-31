package AAPP::Runner::Config::Get;

use strict;
use warnings;
use utf8;
use 5.026;

use AAPP::Config    ();
use AAPP::Constants qw(RETURN_OK);
use AAPP::Runner    ();
use AAPP::Runner::Config ();
use AAPP::Settings  ();
use AAPP::Util      ();

# 'get <key>'
our %SPEC = ( verb => 'config get', targets => [ { name => 'key', count => 'one' } ], texts => 0 );

# Usage     : AAPP::Runner::Config::Get->run( <key> )
# Purpose   : 'aapp config get': a setting's value, where it comes from, and the values that are set and
#             not read.
# Returns   : The result: key, values, source, default, unread; a refusal for an unknown key.
sub run
{
    my ( $class, @args ) = @_;
    my ( $rc, $parsed ) = AAPP::Util::args_read( \%SPEC, @args );
    return AAPP::Runner::refusal($parsed) if $rc != RETURN_OK;
    ( $rc, my $setting ) = AAPP::Settings::check( $parsed->{targets}[0] );
    return AAPP::Runner::refusal("$setting; 'aapp config list all' names them") if $rc != RETURN_OK;
    ( $rc, my $why ) = AAPP::Config::load();
    return AAPP::Runner::refusal($why) if $rc != RETURN_OK;

    my $row  = AAPP::Runner::Config::row( $setting->{name} );
    my @view = map {"$row->{key} = $_"} @{ $row->{values} };
    if (@view) {
        push @view, '   from: ' . AAPP::Runner::Config::level_text( $row->{source} );
    } else {
        push @view, "$row->{key} is not set" . ( defined $row->{default} ? "; the default is $row->{default}" : '' );
    }
    foreach my $level ( @{ $row->{unread} } ) {
        push @view, map { "   not read: $_ (" . AAPP::Runner::Config::level_text( $level->{source} ) . ')' } @{ $level->{values} };
    }
    return { rc => RETURN_OK, message => '', data => $row, view => \@view };
}

1;
