package AAPP::Runner::Plan::Leave;

use strict;
use warnings;
use utf8;
use 5.026;

use AAPP::Constants qw(RETURN_FAIL);
use AAPP::Logger ();
use AAPP::Runner::Plan::Join ();

# Usage     : AAPP::Runner::Plan::Leave->run($id)
# Purpose   : 'aapp plan leave': a plan not started yet leaves its group; plan and group in one commit.
# Returns   : RETURN_OK (also when in no group); RETURN_FAIL after an [ ERROR ] line.
sub run
{
    my ( $class, $query, @rest ) = @_;
    if ( !defined $query || $query eq '' || @rest ) {
        AAPP::Logger::print_msg( 'ERROR', '[Plan] Usage: aapp plan leave <id>' );
        return RETURN_FAIL;
    }
    return AAPP::Runner::Plan::Join::regroup( $query, undef );
}

1;
