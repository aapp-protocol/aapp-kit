package AAPP::Runner::Hooks;

use strict;
use warnings;
use utf8;
use 5.026;

use AAPP::Hook ();

# Usage     : AAPP::Runner::Hooks->run([events])
# Purpose   : 'aapp hooks': AAPP::Hook::hooks.
# Returns   : RETURN_OK
sub run
{
    my ( $class, @args ) = @_;
    return AAPP::Hook::hooks(@args);
}

1;
