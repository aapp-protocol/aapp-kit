package AAPP::Runner::Pause::Resume;

use strict;
use warnings;
use utf8;
use 5.026;

use AAPP::Constants qw(RETURN_FAIL);
use AAPP::Pause ();

# Usage     : AAPP::Runner::Pause::Resume->run()
# Purpose   : 'aapp pause resume': AAPP::Pause::resume; it takes no arguments.
# Returns   : RETURN_OK; RETURN_FAIL for an argument, an unreadable snapshot or a conflicting put-back.
sub run
{
    my ( $class, @args ) = @_;
    if (@args) {
        print STDERR "❌ [Pause] '$AAPP::Pause::AGAIN' takes no arguments (got '$args[0]').\n";
        return RETURN_FAIL;
    }
    return AAPP::Pause::resume();
}

1;
