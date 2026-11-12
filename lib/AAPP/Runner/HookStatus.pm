package AAPP::Runner::HookStatus;

use strict;
use warnings;
use utf8;
use 5.026;

use AAPP::Hook ();

# Usage     : AAPP::Runner::HookStatus->run([events])
# Purpose   : 'aapp hook-status': AAPP::Hook::hooks, as 'aapp hooks'.
# Returns   : RETURN_OK
sub run
{
    my ( $class, @args ) = @_;
    return AAPP::Hook::hooks(@args);
}

1;
