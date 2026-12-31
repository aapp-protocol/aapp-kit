package AAPP::Runner::Config::Unset;

use strict;
use warnings;
use utf8;
use 5.026;

use AAPP::Runner::Config ();

# Usage     : AAPP::Runner::Config::Unset->run( <key>, [ 'system' | 'user' | 'project' ], [ 'repo', <path> | 'all' ] )
# Purpose   : 'aapp config unset': takes a setting, with every value of it, out of one place.
# Returns   : The result, or a refusal, which writes nothing (AAPP::Runner::Config::change).
sub run
{
    my ( $class, @args ) = @_;
    return AAPP::Runner::Config::change( 'unset', @args );
}

1;
