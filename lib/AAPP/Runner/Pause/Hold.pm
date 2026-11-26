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
        return { rc => RETURN_OK, message => "ℹ️  Already paused since $since: $why. Details: $AAPP::Pause::STATUS", data => $data, notices => [] };
    }
    if ( !$AAPP::Runner::global_json ) {
        print_hold($data);
    }
    return { rc => RETURN_OK, message => '', data => $data, notices => [] };
}

# Usage     : print_hold($data)
# Purpose   : The pause as text: reason, scope, each entry set aside, how to resume.
# Returns   : 1
sub print_hold
{
    my ($data) = @_;
    my @stashes = @{ $data->{stashes} };
    print "🛑 [Project Circuit Breaker] Project is now PAUSED.\n   Reason  : $data->{reason}\n",
        '   Scope   : ' . ( $data->{shared} ? 'Team-Wide (shared via .plans/PAUSED.md)' : 'Repo-Wide (this clone)' ) . "\n",
        '   Stashes : ' . scalar(@stashes) . " worktree(s) quarantined into SHA-addressed stashes\n",
        ( map { "     • $_->{worktree}: $_->{tag} (" . substr( $_->{sha}, 0, 8 ) . ")\n" } @stashes ),
        "   All codebase modifications and commits are strictly refused.\n   To resume: $AAPP::Pause::AGAIN\n";
    return 1;
}

1;
