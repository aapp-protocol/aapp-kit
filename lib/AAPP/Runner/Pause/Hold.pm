package AAPP::Runner::Pause::Hold;

use strict;
use warnings;
use utf8;
use 5.026;

use AAPP::Constants qw(RETURN_OK);
use AAPP::Pause  ();
use AAPP::Runner ();
use AAPP::Util   ();

# 'hold [ shared ] [ reason "<text>" ]'
our %SPEC = (
    verb     => 'pause hold',
    targets  => [],
    keywords => { reason => 'optional' },
    tokens   => ['shared'],
    texts    => 0,
);

# Usage     : AAPP::Runner::Pause::Hold->run( [ 'shared' ], [ 'reason', $text ] )
# Purpose   : 'aapp pause hold': engages the emergency brake through AAPP::Pause::hold; as text, the
#             pause and the work set aside; already paused, one line naming the first pause.
# Returns   : The result: already_paused, reason, shared, paused_at, user, stashes; a refusal on error.
sub run
{
    my ( $class, @args ) = @_;
    my ( $rc, $parsed ) = AAPP::Util::args_read( \%SPEC, @args );
    if ( $rc != RETURN_OK ) {
        return AAPP::Runner::refusal($parsed);
    }
    my ( $h_rc, $data ) = AAPP::Pause::hold( $parsed->{tokens}{shared}, $parsed->{keywords}{reason} );
    if ( $h_rc != RETURN_OK ) {
        return AAPP::Runner::refusal($data);
    }
    if ( $data->{already_paused} ) {
        my $since = $data->{paused_at} // 'unknown';
        my $why   = $data->{reason}    // 'unspecified';
        return { rc => RETURN_OK, message => "ℹ️  Already paused since $since: $why. Details: $AAPP::Pause::STATUS", data => $data };
    }
    return { rc => RETURN_OK, message => hold_message($data), data => $data };
}

# Usage     : my $message = hold_message($data)
# Purpose   : The pause as the final message: reason, scope, each entry set aside, how to resume.
# Returns   : The message, its lines after the first indented.
sub hold_message
{
    my ($data) = @_;
    my @stashes = @{ $data->{stashes} };
    return join( "\n",
        '🛑 [Project Circuit Breaker] Project is now PAUSED.',
        "   Reason  : $data->{reason}",
        '   Scope   : ' . ( $data->{shared} ? 'Team-Wide (shared via .plans/PAUSED.md)' : 'Repo-Wide (this clone)' ),
        '   Stashes : ' . scalar(@stashes) . ' worktree(s) quarantined into SHA-addressed stashes',
        ( map { "     • $_->{worktree}: $_->{tag} (" . substr( $_->{sha}, 0, 8 ) . ')' } @stashes ),
        '   All codebase modifications and commits are strictly refused.',
        "   To resume: $AAPP::Pause::AGAIN" );
}

1;
