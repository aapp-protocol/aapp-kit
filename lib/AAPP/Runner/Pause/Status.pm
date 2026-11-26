package AAPP::Runner::Pause::Status;

use strict;
use warnings;
use utf8;
use 5.026;

use AAPP::Constants qw(RETURN_OK);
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
# Returns   : The result: paused, shared, reason, paused_at, user, stashes, worktrees; a warning notice
#             for an unreadable snapshot; a refusal for an argument.
sub run
{
    my ( $class, @args ) = @_;
    my ( $rc, $parsed ) = AAPP::Util::args_read( \%SPEC, @args );
    if ( $rc != RETURN_OK ) {
        return AAPP::Runner::refusal($parsed);
    }
    my ( $state, $problem ) = AAPP::Pause::pause_state();
    my @notices = $problem ne '' ? ( [ 'warning', 'pause', $problem ] ) : ();
    if ( !$state->{paused} ) {
        return { rc => RETURN_OK, message => 'ℹ️  Project is active (not paused).', data => $state, notices => \@notices };
    }
    if ( !$AAPP::Runner::global_json ) {
        print_state($state);
    }
    return { rc => RETURN_OK, message => '', data => $state, notices => \@notices };
}

# Usage     : print_state($state)
# Purpose   : The pause as text: reason, time and user, scope, each entry set aside, each monitored
#             worktree's HEAD and staged/unstaged counts, how to resume.
# Returns   : 1
sub print_state
{
    my ($state) = @_;
    my @stashes = @{ $state->{stashes} };
    print "🛑 Project Status: PAUSED\n--------------------------------------------------\n",
        '   Reason  : ' . ( $state->{reason} // 'unspecified' ) . "\n",
        '   Paused  : ' . ( $state->{paused_at} // 'unknown' ) . ' by ' . ( $state->{user} // 'unknown' ) . "\n",
        '   Scope   : ' . ( $state->{shared} ? 'Team-Wide (shared in .plans/PAUSED.md)' : 'Repo-Wide (this clone)' ) . "\n",
        '   Stashes : ' . scalar(@stashes) . " worktree(s) quarantined\n",
        ( map { "     • $_->{worktree}: $_->{tag} (" . substr( $_->{sha}, 0, 8 ) . ")\n" } @stashes );
    my @trees = @{ $state->{worktrees} };
    print "   Worktrees Monitored:\n" if @trees;
    foreach my $w (@trees) {
        my @details = map { scalar( @{ $w->{$_} } ) . " $_" } grep { @{ $w->{$_} } } qw(staged unstaged);
        printf( "     • %s @ %s%s\n", $w->{name}, substr( $w->{head}, 0, 8 ), @details ? ' (' . join( ', ', @details ) . ')' : '' );
    }
    print "\nTo resume project velocity: $AAPP::Pause::AGAIN\n";
    return 1;
}

1;
