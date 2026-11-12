package AAPP::Runner::Pause;

use strict;
use warnings;
use utf8;
use 5.026;

use AAPP::Pause  ();
use AAPP::Runner ();

# The words of 'aapp pause'; any other first word starts the reason.
our @WORDS = qw(status resume);

# Usage     : AAPP::Runner::Pause->run([shared] [<reason>…] | status | resume)
# Purpose   : The pause noun: 'status' and 'resume' go to their modules (AAPP::Runner::Pause::*);
#             anything else engages the pause with AAPP::Pause::pause.
# Returns   : RETURN_OK; RETURN_FAIL when refused.
sub run
{
    my ( $class, @args ) = @_;
    if ( @args && grep { $_ eq $args[0] } @WORDS ) {
        return AAPP::Runner::delegate( 'AAPP::Runner::Pause', 'pause word', \@WORDS, @args );
    }
    return AAPP::Pause::pause(@args);
}

1;
