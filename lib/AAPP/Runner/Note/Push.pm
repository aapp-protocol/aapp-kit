package AAPP::Runner::Note::Push;

use strict;
use warnings;
use utf8;
use 5.026;

use AAPP::Runner::Note ();

# Usage     : AAPP::Runner::Note::Push->run( [ <remote> ] )
# Purpose   : 'aapp note push': the notes refs to the remote given, else aapp.notesRemote, never forced.
# Returns   : The result: remote, refs; a refusal.
sub run
{
    my ( $class, @args ) = @_;
    return AAPP::Runner::Note::transfer( 'note push', \&AAPP::Runner::Note::push_notes, @args );
}

1;
