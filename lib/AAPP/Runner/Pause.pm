package AAPP::Runner::Pause;

use strict;
use warnings;
use utf8;
use 5.026;

use AAPP::Runner ();

# The words of 'aapp pause'.
our @WORDS = qw(hold status resume);

# Usage     : AAPP::Runner::Pause->run( ( hold | status | resume ) …)
# Purpose   : The pause noun: reads its first parameter and runs AAPP::Runner::Pause::<Word>; a bare noun
#             answers the advisory.
# Returns   : The word's result; a refusal for an unknown word.
sub run
{
    my ( $class, @args ) = @_;
    return AAPP::Runner::delegate( 'AAPP::Runner::Pause', 'pause word', \@WORDS, @args );
}

1;
