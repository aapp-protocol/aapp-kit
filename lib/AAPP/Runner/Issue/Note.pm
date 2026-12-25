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
use AAPP::Runner         ();
use AAPP::Runner::Issue  ();
use AAPP::State          ();
use AAPP::Util           ();

# 'note <num> "<text>"'.
our %SPEC = (
    verb    => 'issue note',
    targets => [$AAPP::Runner::Issue::ISSUE],
    texts   => 1,
);

# Usage     : AAPP::Runner::Issue::Note->run($num, $text)
# Purpose   : 'aapp issue note': adds a dated, signed note to an active issue: sent to the tracker with the
#             row; kept in the kit's store (outside Git, never in the ledger) when the tracker does not take it.
# Returns   : The result: the issue, the note's author and date; a refusal on error.
sub run
{
    my ( $class, @args ) = @_;
    my ( $rc, $parsed ) = AAPP::Util::args_read( \%SPEC, @args );
    if ( $rc != RETURN_OK ) {
        return AAPP::Runner::refusal($parsed);
    }
    my %data;
    ( $rc, my $message ) = note( $parsed->{targets}[0], $parsed->{texts}[0], \%data );
    if ( $rc != RETURN_OK ) {
        return AAPP::Runner::refusal( $message, $rc );
    }
    return AAPP::Runner::Issue::result( $message, \%data );
}

# Usage     : my ($rc, $message) = note($num, $text, \%data)
# Purpose   : The note on an active issue, its refine step and the post-issue hook; %data gets id, author
#             and date.
# Returns   : (RETURN_OK, $message); (RETURN_FAIL, $message).
sub note
{
    my ( $num, $text, $data ) = @_;
    my ( $b_rc, $n ) = AAPP::IssueId::issue_id_body($num);
    if ( $b_rc != RETURN_OK ) {
        return ( RETURN_FAIL, $n );
    }
    if ( !defined AAPP::Issue::issue_row($n) ) {
        return ( RETURN_FAIL, "#$n is not an active issue in ISSUES.md." );
    }
    AAPP::Issue::issue_refine_step( $n, $text );
    my ( $author, $date ) = ( AAPP::Issue::issue_author(), AAPP::Issue::today() );
    AAPP::HookDispatcher::dispatch_hook( 'post-issue', '{"command": "issue", "event": "note", "issue_id": ' . AAPP::JSON::json_str("#$n")
        . ', "author": ' . AAPP::JSON::json_str($author) . ', "date": ' . AAPP::JSON::json_str($date) . '}' );
    %{$data} = ( id => "#$n", author => $author, date => $date );
    return ( RETURN_OK, "#$n: note added." );
}

1;
