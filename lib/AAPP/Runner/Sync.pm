package AAPP::Runner::Sync;

use strict;
use warnings;
use utf8;
use 5.026;

use AAPP::Sync ();

# Usage     : AAPP::Runner::Sync->run([remote] [strategy])
# Purpose   : 'aapp sync': AAPP::Sync::run with the sync action (pull, then push).
# Returns   : RETURN_OK; RETURN_FAIL when refused or a transfer fails.
sub run
{
    my ( $class, @args ) = @_;
    return AAPP::Sync::run( 'sync', @args );
}

1;
