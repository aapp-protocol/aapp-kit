package AAPP::Runner::Issue;

use strict;
use warnings;
use utf8;
use 5.026;

use AAPP::Constants qw(RETURN_OK);
use AAPP::Runner ();
use AAPP::Runner::Plan ();
use AAPP::State ();

# The words of the issue noun, in the order help shows them.
our @WORDS = qw(log hotfix fix queue close abort list commit branch note);

# The target every word naming one issue takes: a number or a tracker's key (79, #79, PROJ-101).
our $ISSUE = { name => 'num', count => 'one', check => sub { return defined AAPP::State::issue_id_body( $_[0] ) ? 1 : 0; } };

# Usage     : AAPP::Runner::Issue->run(@args)
# Purpose   : The issue noun: hands its first parameter, the word, to the delegate step; a bare noun answers
#             the advisory.
# Returns   : The word's result; the advisory for a bare noun; a refusal for an unknown word.
sub run
{
    my ( $class, @args ) = @_;
    return AAPP::Runner::delegate( 'AAPP::Runner::Issue', 'issue word', \@WORDS, @args );
}

# Usage     : return outcome(sub { ... }, 'Nothing changed.' [, sub { \%data }])
# Purpose   : An issue word's answer from engine steps that print their own lines, through the one
#             AAPP::Runner::Plan::outcome; its notices are the issue lane's.
# Returns   : The result.
sub outcome
{
    my $result = AAPP::Runner::Plan::outcome(@_);
    $_->[1] = 'issues' foreach @{ $result->{notices} };
    return $result;
}

# Usage     : return result($message, \%data [, @notices])
# Purpose   : An issue word's success as a result; each notice a text, shown as an info line.
# Returns   : { rc => RETURN_OK, message, data, notices }.
sub result
{
    my ( $message, $data, @notices ) = @_;
    return { rc => RETURN_OK, message => $message, data => $data // {}, notices => [ map { [ 'info', 'issues', $_ ] } @notices ] };
}

1;
