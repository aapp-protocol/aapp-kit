package AAPP::Runner::Config::Add;

use strict;
use warnings;
use utf8;
use 5.026;

use AAPP::Runner::Config ();

# Usage     : AAPP::Runner::Config::Add->run( <key>, <value>, [ 'system' | 'user' | 'project' ], [ 'repo', <path> | 'all' ] )
# Purpose   : 'aapp config add': gives a setting that takes several values one more.
# Returns   : The result, or a refusal, which writes nothing (AAPP::Runner::Config::change).
sub run
{
    my ( $class, @args ) = @_;
    return AAPP::Runner::Config::change( 'add', @args );
}

1;
