package AAPP::Runner::HookTest;

use strict;
use warnings;
use utf8;
use 5.026;

use AAPP::Hook ();

# Usage     : AAPP::Runner::HookTest->run(<event> [plan-id])
# Purpose   : 'aapp hook-test': AAPP::Hook::test_hook.
# Returns   : RETURN_OK; RETURN_FAIL without an event or when a handler refused.
sub run
{
    my ( $class, @args ) = @_;
    return AAPP::Hook::test_hook(@args);
}

1;
