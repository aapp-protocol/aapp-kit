package AAPP::Runner::Pickup;

use strict;
use warnings;
use utf8;
use 5.026;

use AAPP::Constants qw(RETURN_FAIL);
use AAPP::Logger ();
use AAPP::Runner ();

our @WORDS = qw(list categories add edit delete draft commit);

# Usage     : AAPP::Runner::Pickup->run(@args)
# Purpose   : The pickup noun: dispatches to subcommands (list, categories, add, edit, delete, draft, commit).
#             With no arguments, defaults to 'list'.
# Returns   : Command return status number.
sub run
{
    my ( $class, @args ) = @_;
    if ( !@args ) {
        return AAPP::Runner::delegate( 'AAPP::Runner::Pickup', 'pickup word', \@WORDS, 'list' );
    }
    return AAPP::Runner::delegate( 'AAPP::Runner::Pickup', 'pickup word', \@WORDS, @args );
}

1;
