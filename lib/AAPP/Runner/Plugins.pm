package AAPP::Runner::Plugins;

use strict;
use warnings;
use utf8;
use 5.026;

use AAPP::Hook ();

# Usage     : AAPP::Runner::Plugins->run()
# Purpose   : 'aapp plugins': AAPP::Hook::plugins.
# Returns   : RETURN_OK; RETURN_FAIL when the kit's plugin registry is missing.
sub run
{
    my ($class) = @_;
    return AAPP::Hook::plugins();
}

1;
