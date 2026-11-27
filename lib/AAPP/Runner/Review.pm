package AAPP::Runner::Review;

use strict;
use warnings;
use utf8;
use 5.026;

use AAPP::Constants qw(RETURN_OK);
use AAPP::Runner ();

# The words of the review noun, in the order help shows them.
our @WORDS = qw(draft flag fix check);

# Usage     : AAPP::Runner::Review->run(@args)
# Purpose   : The review noun: hands its first parameter, the word, to the delegate step; a bare noun
#             answers with a short advisory naming its words and its help; an unknown word is refused.
# Returns   : The word's result; the advisory's result for a bare noun; a refusal for an unknown word.
sub run
{
    my ( $class, @args ) = @_;
    if ( !@args ) {
        return { rc => RETURN_OK, message => 'aapp review <word>: ' . join( ', ', @WORDS ) . "; see 'aapp help review'", data => {}, notices => [] };
    }
    return AAPP::Runner::delegate( 'AAPP::Runner::Review', 'review word', \@WORDS, @args );
}

1;
