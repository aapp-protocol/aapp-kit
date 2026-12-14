package AAPP::Runner::Pause::Status;

use strict;
use warnings;
use utf8;
use 5.026;

use AAPP::Constants qw(RETURN_OK RETURN_WARN);
use AAPP::Logger ();
use AAPP::Pause  ();
use AAPP::Runner ();
use AAPP::Util   ();

# 'status'
our %SPEC = (
    verb    => 'pause status',
    targets => [],
    texts   => 0,
);

# Usage     : AAPP::Runner::Pause::Status->run()
# Purpose   : 'aapp pause status': the pause state from AAPP::Pause::pause_state; as text, the pause (reason,
#             time and user, the entries set aside, the monitored worktrees) or that the project is active.
# Returns   : The result: paused, shared, reason, paused_at, user, stashes, worktrees; a warning step
#             for an unreadable snapshot; a refusal for an argument.
sub run
{
    my ( $class, @args ) = @_;
    my ( $rc, $parsed ) = AAPP::Util::args_read( \%SPEC, @args );
    if ( $rc != RETURN_OK ) {
        return AAPP::Runner::refusal($parsed);
    }
    my ( $state, $problem ) = AAPP::Pause::pause_state();
    my $answer = RETURN_OK;
    if ( $problem ne '' ) {
        AAPP::Logger::print_msg( RETURN_WARN, "[pause] $problem", 1 );
        $answer = RETURN_WARN;
    }
    if ( !$state->{paused} ) {
        return { rc => $answer, message => 'ℹ️  Project is active (not paused).', data => $state };
    }
    return { rc => $answer, message => '', data => $state, view => [ state_view($state) ] };
}

# Usage     : my @lines = state_view($state)
# Purpose   : The pause as text: reason, time and user, scope, each entry set aside, each monitored
#             worktree's HEAD and staged/unstaged counts, how to resume.
# Returns   : The view's lines.
sub state_view
{
    my ($state) = @_;
    my @stashes = @{ $state->{stashes} };
    my @lines   = (
        '🛑 Project Status: PAUSED', '--------------------------------------------------',
        '   Reason  : ' . ( $state->{reason} // 'unspecified' ),
        '   Paused  : ' . ( $state->{paused_at} // 'unknown' ) . ' by ' . ( $state->{user} // 'unknown' ),
        '   Scope   : ' . ( $state->{shared} ? 'Team-Wide (shared in .plans/PAUSED.md)' : 'Repo-Wide (this clone)' ),
        '   Stashes : ' . scalar(@stashes) . ' worktree(s) quarantined',
        ( map { "     • $_->{worktree}: $_->{tag} (" . substr( $_->{sha}, 0, 8 ) . ')' } @stashes ),
    );
    my @trees = @{ $state->{worktrees} };
    push @lines, '   Worktrees Monitored:' if @trees;
    foreach my $w (@trees) {
        my @details = map { scalar( @{ $w->{$_} } ) . " $_" } grep { @{ $w->{$_} } } qw(staged unstaged);
        push @lines, sprintf( '     • %s @ %s%s', $w->{name}, substr( $w->{head}, 0, 8 ), @details ? ' (' . join( ', ', @details ) . ')' : '' );
    }
    push @lines, '', "To resume project velocity: $AAPP::Pause::AGAIN";
    return @lines;
}

1;
