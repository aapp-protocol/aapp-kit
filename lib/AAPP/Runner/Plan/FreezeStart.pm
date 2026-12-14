package AAPP::Runner::Plan::FreezeStart;

use strict;
use warnings;
use utf8;
use 5.026;

use AAPP::Constants qw(RETURN_OK RETURN_FAIL);
use AAPP::Logger ();
use AAPP::Plan   ();
use AAPP::Runner ();
use AAPP::Runner::Plan ();
use AAPP::State  ();
use AAPP::Util   ();
use AAPP::Runner::Plan::Start  ();

# 'freeze-start <id> [ worktree <path> [ branch <name> ] ]'
our %SPEC = ( %AAPP::Runner::Plan::Start::SPEC, verb => 'plan freeze-start' );

# Usage     : AAPP::Runner::Plan::FreezeStart->run($id, [worktree <path> [branch <name>]])
# Purpose   : 'aapp plan freeze-start': freeze and start in one step, every check of both first. A group is
#             frozen, then started by 'aapp group start', through the kind switch of AAPP::Runner::Plan.
# Returns   : The result: plan_id, file, status, branch, commit; a refusal before any change on error.
sub run
{
    my ( $class, @args ) = @_;
    my ( $rc, $parsed ) = AAPP::Util::args_read( \%SPEC, @args );
    if ( $rc != RETURN_OK ) {
        return AAPP::Runner::refusal($parsed);
    }
    my %data;
    my ( $s_rc, $message ) = freeze_start( $parsed, \%data );
    if ( $s_rc != RETURN_OK ) {
        return AAPP::Runner::refusal( $message, $s_rc );
    }
    return AAPP::Runner::Plan::result( $message, \%data );
}

# Usage     : my ( $rc, $message ) = freeze_start(\%parsed, \%data)
# Purpose   : Every check of freeze and start, then the activation; %data gets the plan's fields.
# Returns   : (RETURN_OK, message), or (RETURN_FAIL or RETURN_ERROR, message).
sub freeze_start
{
    my ( $parsed, $result ) = @_;
    my $query = $parsed->{targets}[0];
    my ( $p_rc, $pf ) = AAPP::Plan::plan_file( $query, 'freeze-start' );
    if ( $p_rc != RETURN_OK ) {
        return ( RETURN_FAIL, $pf );
    }
    if ( AAPP::Config::plan_status_is( $pf, 'blocked' ) ) {
        my $pid = AAPP::Plan::id_of($pf);
        my $bon = AAPP::State::plan_field( $pf, 'Blocked On' ) // '';
        my $why = $bon ne '' ? " (Blocked On: $bon)" : '';
        return ( RETURN_FAIL, "[Freeze-Start Refusal] Plan $pid is 🟥 BLOCKED$why and cannot start yet; run 'aapp plan freeze $pid' to lock it while waiting." );
    }
    foreach my $gate ( \&AAPP::Plan::refuse_unless_incubator, \&AAPP::Plan::refuse_uncommitted ) {
        my ( $g_rc, $g_why ) = $gate->( $pf, 'Freeze-Start' );
        if ( $g_rc != RETURN_OK ) {
            return ( RETURN_FAIL, $g_why );
        }
    }
    my ( $rc, $wt ) = AAPP::Plan::wt_request( 'Freeze-Start Refusal', $parsed->{keywords}{worktree}, $parsed->{keywords}{branch} );
    if ( $rc != RETURN_OK ) {
        return ( RETURN_FAIL, $wt );
    }
    my ( $w_rc, $w_why ) = AAPP::Plan::refuse_planning_worktree('Freeze-Start Refusal');
    if ( $w_rc != RETURN_OK ) {
        return ( RETURN_FAIL, $w_why );
    }
    my @open = AAPP::Plan::open_questions($pf);
    if (@open) {
        return ( RETURN_FAIL, join( "\n", '[Freeze-Start Refusal] Plan has unresolved open questions in ## ❓ 5. Open Questions:', ( map {"     $_"} @open ),
            '   All open questions must be resolved and checked off ([x]) before freeze-start.' ) );
    }
    if ( !AAPP::State::plan_target_paths($pf) ) {
        return ( RETURN_FAIL, "[Freeze-Start Refusal] Plan declares no Target Files under '### 📂 Target Files'." );
    }
    my ( $a_rc, $a_why ) = AAPP::Plan::activation_gate($pf);
    if ( $a_rc != RETURN_OK ) {
        return ( RETURN_FAIL, $a_why );
    }
    my ( $t_rc, $t_why ) = AAPP::State::plan_tdd_correspondence( $pf, 'Freeze-Start Refusal' );
    if ( $t_rc != RETURN_OK ) {
        return ( RETURN_FAIL, $t_why );
    }
    my ( $c_rc, $c_why ) = AAPP::Plan::changelog_check( $pf, 'Freeze-Start Refusal' );
    if ( $c_rc != RETURN_OK ) {
        return ( RETURN_FAIL, $c_why );
    }
    my ( $m_rc, $m_why ) = AAPP::Plan::member_group_check( $pf, 'Freeze-Start Refusal', $wt->{mode} );
    if ( $m_rc != RETURN_OK ) {
        return ( RETURN_FAIL, $m_why );
    }
    my $pid  = AAPP::Plan::id_of($pf);
    my $held = AAPP::Runner::Plan::Start::held_elsewhere( $pid, 'Freeze-Start Refusal', 'freeze-start' );
    if ( $held ne '' ) {
        return ( RETURN_FAIL, $held );
    }
    my $data = AAPP::Plan::gate_data( $pf, $pid );
    if ( AAPP::Plan::hook( 'pre-freeze', $data ) != RETURN_OK ) {
        return ( RETURN_FAIL, "[Freeze-Start Refusal] pre-freeze hook vetoed freezing of plan '$pid'." );
    }
    if ( AAPP::Plan::hook( 'pre-start', $data ) != RETURN_OK ) {
        return ( RETURN_FAIL, "[Freeze-Start Refusal] pre-start hook vetoed activation of plan '$pid'." );
    }
    my ( $h_rc, $h_why ) = AAPP::Runner::Plan::Start::where( $pf, $pid, 'Freeze-Start Refusal', $wt );
    if ( $h_rc != RETURN_OK ) {
        return ( RETURN_FAIL, $h_why );
    }
    my $line    = 'Plan frozen and activated into ⚡ In Development via freeze-start.';
    my $subject = "plan(start): freeze and activate $pid into development";
    my ( $s_rc, $message ) = AAPP::Runner::Plan::Start::activate( $pf, $pid, 'Freeze-Start', $line, $subject, 1, $wt, $data );
    if ( $s_rc == RETURN_OK ) {
        %{$result} = %{ AAPP::Runner::Plan::lifecycle_data($pf) };
    }
    return ( $s_rc, $message );
}

1;
