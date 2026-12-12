package AAPP::Runner::Plugins;

use strict;
use warnings;
use utf8;
use 5.026;

use AAPP::Runner ();

# The words of 'aapp plugins'.
our @WORDS = qw(list);

# Usage     : AAPP::Runner::Plugins->run( list )
# Purpose   : The plugins noun: reads its first parameter and runs AAPP::Runner::Plugins::<Word>; a bare
#             noun answers the advisory.
# Returns   : The word's result; a refusal for an unknown word.
sub run
{
    my ( $class, @args ) = @_;
    return AAPP::Runner::delegate( 'AAPP::Runner::Plugins', 'plugins word', \@WORDS, @args );
}

1;
