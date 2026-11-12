package AAPP::Runner::Push;

use strict;
use warnings;
use utf8;
use 5.026;

use AAPP::Sync ();

# Usage     : AAPP::Runner::Push->run([remote] [strategy])
# Purpose   : 'aapp push': AAPP::Sync::run with the push action.
# Returns   : RETURN_OK; RETURN_FAIL when refused or a transfer fails.
sub run
{
    my ( $class, @args ) = @_;
    return AAPP::Sync::run( 'push', @args );
}

1;
