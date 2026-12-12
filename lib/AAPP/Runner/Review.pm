package AAPP::Runner::Review;

use strict;
use warnings;
use utf8;
use 5.026;

use AAPP::Runner ();

# The words of the review noun, in the order help shows them.
our @WORDS = qw(draft flag fix check);

# Usage     : AAPP::Runner::Review->run(@args)
# Purpose   : The review noun: hands its first parameter, the word, to the delegate step; a bare noun
#             answers the advisory; an unknown word is refused.
# Returns   : The word's result; the advisory for a bare noun; a refusal for an unknown word.
sub run
{
    my ( $class, @args ) = @_;
    return AAPP::Runner::delegate( 'AAPP::Runner::Review', 'review word', \@WORDS, @args );
}

1;
