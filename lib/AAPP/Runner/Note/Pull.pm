package AAPP::Runner::Note::Pull;

use strict;
use warnings;
use utf8;
use 5.026;

use AAPP::Runner::Note ();

# Usage     : AAPP::Runner::Note::Pull->run( [ <remote> ] )
# Purpose   : 'aapp note pull': the remote's notes, given or aapp.notesRemote, merged into the local refs.
# Returns   : The result: remote, refs; a refusal.
sub run
{
    my ( $class, @args ) = @_;
    return AAPP::Runner::Note::transfer( 'note pull', \&AAPP::Runner::Note::pull_notes, @args );
}

1;
