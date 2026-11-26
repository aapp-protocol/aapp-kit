package AAPP::Runner::Pause::Resume;

use strict;
use warnings;
use utf8;
use 5.026;

use AAPP::Constants qw(RETURN_OK);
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
        return { rc => RETURN_OK, message => 'ℹ️  Project is already active (not paused).', data => $data, notices => [] };
    }
    my @notices = $data->{health_violations} ? ( [ 'warning', 'pause', 'Planning health check reported integrity warnings.' ] ) : ();
    if ( !$AAPP::Runner::global_json ) {
        print_resume($data);
    }
    return { rc => RETURN_OK, message => '', data => $data, notices => \@notices };
}

# Usage     : print_resume($data)
# Purpose   : The resume as text: each worktree that moved while paused, the files that were staged, the
#             entries put back.
# Returns   : 1
sub print_resume
{
    my ($data) = @_;
    foreach my $d ( @{ $data->{drift} } ) {
        print "⚠️  [Forensic Drift Notice] Worktree '$d->{worktree}' moved while project was paused:\n     Expected : "
            . substr( $d->{expected}, 0, 8 ) . "\n     Current  : " . substr( $d->{current}, 0, 8 ) . "\n";
    }
    foreach my $s ( @{ $data->{staged} } ) {
        print "   ℹ️  Note: The following files were staged in '$s->{worktree}' prior to pause:\n", ( map {"     • $_\n"} @{ $s->{files} } ), "     (Restored as unstaged for review)\n";
    }
    my $restored = scalar( @{ $data->{restored} } );
    print "\n✨ [Project Resumed] Emergency brake disengaged. Full velocity restored.\n";
    print "   Restored : $restored worktree stash(es)\n" if $restored;
    print "   Drift    : 0 foreign changes detected while paused\n" if !@{ $data->{drift} };
    print "   Status   : Active\n";
    return 1;
}

1;
