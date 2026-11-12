package AAPP::Runner::Pause::Status;

use strict;
use warnings;
use utf8;
use 5.026;

use AAPP::Constants qw(RETURN_FAIL);
use AAPP::Pause ();

# Usage     : AAPP::Runner::Pause::Status->run()
# Purpose   : 'aapp pause status': AAPP::Pause::status; it takes no arguments.
# Returns   : RETURN_OK; RETURN_FAIL for an argument.
sub run
{
    my ( $class, @args ) = @_;
    if (@args) {
        print STDERR "❌ [Pause] '$AAPP::Pause::STATUS' takes no arguments (got '$args[0]').\n";
        return RETURN_FAIL;
    }
    return AAPP::Pause::status();
}

1;
