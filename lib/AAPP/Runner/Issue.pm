package AAPP::Runner::Issue;

use strict;
use warnings;
use utf8;
use 5.026;

use AAPP::Constants qw(RETURN_FAIL);
use AAPP::Logger ();
use AAPP::Runner ();

# The words of the issue noun, in the order help shows them.
our @WORDS = qw(log hotfix fix queue close abort list commit branch note);

# Usage     : AAPP::Runner::Issue->run(@args)
# Purpose   : The issue noun: hands its first parameter, the word, to the delegate step; with no word,
#             names the words and refuses.
# Returns   : The word's return number; RETURN_FAIL for an unknown or missing word.
sub run
{
    my ( $class, @args ) = @_;
    if ( !@args ) {
        AAPP::Logger::print_msg( 'ERROR', 'aapp issue <word>: ' . join( ', ', @WORDS ) . '. Arguments: aapp help issue.' );
        return RETURN_FAIL;
    }
    return AAPP::Runner::delegate( 'AAPP::Runner::Issue', 'issue word', \@WORDS, @args );
}

1;
