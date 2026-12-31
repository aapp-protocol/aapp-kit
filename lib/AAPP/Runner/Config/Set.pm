package AAPP::Runner::Config::Set;

use strict;
use warnings;
use utf8;
use 5.026;

use AAPP::Runner::Config ();

# Usage     : AAPP::Runner::Config::Set->run( <key>, <value>, [ 'system' | 'user' | 'project' ], [ 'repo', <path> | 'all' ] )
# Purpose   : 'aapp config set': gives a setting one value where it belongs, or in the place given.
# Returns   : The result, or a refusal, which writes nothing (AAPP::Runner::Config::change).
sub run
{
    my ( $class, @args ) = @_;
    return AAPP::Runner::Config::change( 'set', @args );
}

1;
