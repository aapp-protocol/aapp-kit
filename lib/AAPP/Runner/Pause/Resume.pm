package AAPP::Runner::Pause::Resume;

use strict;
use warnings;
use utf8;
use 5.026;

use AAPP::Constants qw(RETURN_OK RETURN_WARN);
use AAPP::Logger ();
use AAPP::Pause  ();
use AAPP::Runner ();
use AAPP::Util   ();

# 'resume'
our %SPEC = (
    verb    => 'pause resume',
    targets => [],
    texts   => 0,
);

# Usage     : AAPP::Runner::Pause::Resume->run()
# Purpose   : 'aapp pause resume': lifts the brake through AAPP::Pause::resume; as text, the drift, the
#             files that were staged, a health warning and the work put back; not paused, one line.
# Returns   : The result: resumed, drift, restored, staged, health_violations; a refusal for an argument,
#             an unreadable snapshot or a conflicting put-back.
sub run
{
    my ( $class, @args ) = @_;
    my ( $rc, $parsed ) = AAPP::Util::args_read( \%SPEC, @args );
    if ( $rc != RETURN_OK ) {
        return AAPP::Runner::refusal($parsed);
    }
    my ( $r_rc, $data ) = AAPP::Pause::resume();
    if ( $r_rc != RETURN_OK ) {
        return AAPP::Runner::refusal($data);
    }
    if ( !$data->{resumed} ) {
        return { rc => RETURN_OK, message => 'ℹ️  Project is already active (not paused).', data => $data };
    }
    my $answer = RETURN_OK;
    foreach my $d ( @{ $data->{drift} } ) {
        AAPP::Logger::print_msg( RETURN_WARN, "[Forensic Drift Notice] Worktree '$d->{worktree}' moved while project was paused:\n     Expected : "
                . substr( $d->{expected}, 0, 8 ) . "\n     Current  : " . substr( $d->{current}, 0, 8 ), 1 );
        $answer = RETURN_WARN;
    }
    foreach my $s ( @{ $data->{staged} } ) {
        AAPP::Logger::print_msg( RETURN_OK, join( "\n", "ℹ️  Note: The following files were staged in '$s->{worktree}' prior to pause:", ( map {"     • $_"} @{ $s->{files} } ), '     (Restored as unstaged for review)' ), 1 );
    }
    if ( $data->{health_violations} ) {
        AAPP::Logger::print_msg( RETURN_WARN, '[pause] Planning health check reported integrity warnings.', 1 );
        $answer = RETURN_WARN;
    }
    return { rc => $answer, message => resume_message($data), data => $data };
}

# Usage     : my $message = resume_message($data)
# Purpose   : The resume as the final message: the entries put back, no drift, the status.
# Returns   : The message, its lines after the first indented.
sub resume_message
{
    my ($data) = @_;
    my $restored = scalar( @{ $data->{restored} } );
    return join( "\n",
        '✨ [Project Resumed] Emergency brake disengaged. Full velocity restored.',
        ( $restored ? "   Restored : $restored worktree stash(es)" : () ),
        ( @{ $data->{drift} } ? () : '   Drift    : 0 foreign changes detected while paused' ),
        '   Status   : Active' );
}

1;
