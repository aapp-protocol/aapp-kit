package AAPP::Runner::Issue;

use strict;
use warnings;
use utf8;
use 5.026;

use AAPP::Constants qw(RETURN_OK);
use AAPP::Runner ();
use AAPP::State ();

# The words of the issue noun, in the order help shows them.
our @WORDS = qw(log hotfix fix queue close abort list commit branch note);

# The target every word naming one issue takes: a number or a tracker's key (79, #79, PROJ-101).
our $ISSUE = { name => 'num', count => 'one', check => sub { return AAPP::IssueId::issue_id_valid( $_[0] ); } };

# Usage     : AAPP::Runner::Issue->run(@args)
# Purpose   : The issue noun: hands its first parameter, the word, to the delegate step; a bare noun answers
#             the advisory.
# Returns   : The word's result; the advisory for a bare noun; a refusal for an unknown word.
sub run
{
    my ( $class, @args ) = @_;
    return AAPP::Runner::delegate( 'AAPP::Runner::Issue', 'issue word', \@WORDS, @args );
}

# Usage     : return result($message, \%data)
# Purpose   : An issue word's success as a result.
# Returns   : { rc => RETURN_OK, message, data }.
sub result
{
    my ( $message, $data ) = @_;
    return { rc => RETURN_OK, message => $message, data => $data // {} };
}

1;
