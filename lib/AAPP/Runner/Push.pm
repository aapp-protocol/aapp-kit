package AAPP::Runner::Push;

use strict;
use warnings;
use utf8;
use 5.026;

use AAPP::Sync ();

# Usage     : if ( AAPP::Runner::Push->stream() ) { ... }
# Purpose   : Declares the run a stream: the progress and git's own lines, to stderr under json.
# Returns   : 1
sub stream { return 1; }

# Usage     : AAPP::Runner::Push->run( [ <remote> ], [ builtin | hook ] )
# Purpose   : 'aapp push': the kit worktrees to the remote, through AAPP::Sync::command.
# Returns   : The result: action, remote, strategy, worktrees; a refusal.
sub run
{
    my ( $class, @args ) = @_;
    return AAPP::Sync::command( 'push', @args );
}

1;
