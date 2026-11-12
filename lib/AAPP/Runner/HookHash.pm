package AAPP::Runner::HookHash;

use strict;
use warnings;
use utf8;
use 5.026;

use AAPP::Hook ();

# Usage     : AAPP::Runner::HookHash->run(<path> [event] [timeout] [mode])
# Purpose   : 'aapp hook-hash': AAPP::Hook::hash_line.
# Returns   : RETURN_OK; RETURN_FAIL without a path or for a missing file.
sub run
{
    my ( $class, @args ) = @_;
    return AAPP::Hook::hash_line(@args);
}

1;
