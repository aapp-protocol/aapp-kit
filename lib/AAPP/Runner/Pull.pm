package AAPP::Runner::Pull;

use strict;
use warnings;
use utf8;
use 5.026;

use AAPP::Sync ();

# Usage     : AAPP::Runner::Pull->run([remote] [strategy])
# Purpose   : 'aapp pull': AAPP::Sync::run with the pull action.
# Returns   : RETURN_OK; RETURN_FAIL when refused or a transfer fails.
sub run
{
    my ( $class, @args ) = @_;
    return AAPP::Sync::run( 'pull', @args );
}

1;
