package AAPP::Runner::Issue::Note;

use strict;
use warnings;
use utf8;
use 5.026;

use AAPP::Constants qw(RETURN_OK RETURN_FAIL);
use AAPP::HookDispatcher ();
use AAPP::Issue          ();
use AAPP::JSON           ();
use AAPP::Logger         ();
use AAPP::State          ();

our $USAGE = 'aapp issue note <num> "<text>"';

# Usage     : AAPP::Runner::Issue::Note->run($num, $text)
# Purpose   : 'aapp issue note': adds a dated, signed note to an active issue: sent to the tracker with the
#             row; kept in the kit's store (outside Git, never in the ledger) when the tracker does not take it.
# Returns   : RETURN_OK, or RETURN_FAIL after an [ ERROR ] line.
sub run
{
    my ( $class, $num, $text, @rest ) = @_;
    if ( !defined $text || $text eq '' || @rest ) {
        AAPP::Logger::print_msg( 'ERROR', "Usage: $USAGE" );
        return RETURN_FAIL;
    }
    my $n = AAPP::State::issue_id_body($num);
    if ( !defined $n ) {
        return RETURN_FAIL;
    }
    if ( !defined AAPP::State::ledger_row($n) ) {
        AAPP::Logger::print_msg( 'ERROR', "#$n is not an active issue in ISSUES.md." );
        return RETURN_FAIL;
    }
    AAPP::Issue::issue_refine_step( $n, $text );
    AAPP::Logger::print_msg( 'NOTICE', "#$n: note added." );
    AAPP::HookDispatcher::dispatch_hook( 'post-issue', '{"command": "issue", "event": "note", "issue_id": ' . AAPP::JSON::json_str("#$n")
        . ', "author": ' . AAPP::JSON::json_str( AAPP::Issue::issue_author() ) . ', "date": ' . AAPP::JSON::json_str( AAPP::Issue::today() ) . '}' );
    return RETURN_OK;
}

1;
