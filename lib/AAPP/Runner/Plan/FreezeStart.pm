package AAPP::Runner::Plan::FreezeStart;

use strict;
use warnings;
use utf8;
use 5.026;

use AAPP::Constants qw(RETURN_OK RETURN_FAIL);
use AAPP::Logger ();
use AAPP::Plan   ();
use AAPP::State  ();
use AAPP::Runner::Plan::Freeze ();
use AAPP::Runner::Plan::Start  ();

# Usage     : AAPP::Runner::Plan::FreezeStart->run($id, [worktree <path> [branch <name>]]) | run($group, [base <branch>])
# Purpose   : 'aapp plan freeze-start': freeze and start in one step, every check of both first; a group
#             is frozen, then started.
# Returns   : RETURN_OK; RETURN_FAIL or RETURN_ERROR after an [ ERROR ] line.
sub run
{
    my ( $class, $query, @args ) = @_;
    my $pf = AAPP::Plan::plan_file( $query, 'freeze-start' );
    if ( !defined $pf ) {
        return RETURN_FAIL;
    }
    if ( AAPP::Config::plan_status_is( $pf, 'blocked' ) ) {
        my $pid = AAPP::Plan::id_of($pf);
        my $bon = AAPP::State::plan_field( $pf, 'Blocked On' ) // '';
        my $why = $bon ne '' ? " (Blocked On: $bon)" : '';
        AAPP::Logger::print_msg( 'ERROR', "[Freeze-Start Refusal] Plan $pid is 🟥 BLOCKED$why and cannot start yet; run 'aapp plan freeze $pid' to lock it while waiting." );
        return RETURN_FAIL;
    }
    if ( AAPP::Plan::refuse_unless_incubator( $pf, 'Freeze-Start' ) != RETURN_OK || AAPP::Plan::refuse_uncommitted( $pf, 'Freeze-Start' ) != RETURN_OK ) {
        return RETURN_FAIL;
    }
    if ( AAPP::State::is_group_plan($pf) ) {
        if ( AAPP::Runner::Plan::Freeze->run($query) != RETURN_OK ) {
            return RETURN_FAIL;
        }
        return AAPP::Plan::group_start( $pf, @args );
    }
    my ( $rc, $wt ) = AAPP::Plan::wt_tokens( 'Freeze-Start Refusal', @args );
    if ( $rc != RETURN_OK || AAPP::Plan::refuse_planning_worktree('Freeze-Start Refusal') != RETURN_OK ) {
        return RETURN_FAIL;
    }
    my @open = AAPP::Plan::open_questions($pf);
    if (@open) {
        AAPP::Logger::print_msg( 'ERROR', '[Freeze-Start Refusal] Plan has unresolved open questions in ## ❓ 5. Open Questions:' );
        AAPP::Logger::print_msg( 'ERROR', "     $_" ) foreach @open;
        AAPP::Logger::print_msg( 'ERROR', '   All open questions must be resolved and checked off ([x]) before freeze-start.' );
        return RETURN_FAIL;
    }
    if ( !AAPP::State::plan_target_paths($pf) ) {
        AAPP::Logger::print_msg( 'ERROR', "[Freeze-Start Refusal] Plan declares no Target Files under '### 📂 Target Files'." );
        return RETURN_FAIL;
    }
    if ( AAPP::Plan::activation_gate($pf) != RETURN_OK
        || AAPP::State::plan_tdd_correspondence( $pf, 'Freeze-Start Refusal' ) != RETURN_OK
        || AAPP::Plan::changelog_check( $pf, 'Freeze-Start Refusal' ) != RETURN_OK
        || AAPP::Plan::member_group_check( $pf, 'Freeze-Start Refusal', $wt->{mode} ) != RETURN_OK )
    {
        return RETURN_FAIL;
    }
    my $pid = AAPP::Plan::id_of($pf);
    if ( AAPP::Runner::Plan::Start::held_elsewhere( $pid, 'Freeze-Start Refusal', 'freeze-start' ) ) {
        return RETURN_FAIL;
    }
    my $data = AAPP::Plan::gate_data( $pf, $pid );
    if ( AAPP::Plan::hook( 'pre-freeze', $data ) != RETURN_OK ) {
        AAPP::Logger::print_msg( 'ERROR', "[Freeze-Start Refusal] pre-freeze hook vetoed freezing of plan '$pid'." );
        return RETURN_FAIL;
    }
    if ( AAPP::Plan::hook( 'pre-start', $data ) != RETURN_OK ) {
        AAPP::Logger::print_msg( 'ERROR', "[Freeze-Start Refusal] pre-start hook vetoed activation of plan '$pid'." );
        return RETURN_FAIL;
    }
    if ( AAPP::Runner::Plan::Start::where( $pf, $pid, 'Freeze-Start Refusal', $wt ) != RETURN_OK ) {
        return RETURN_FAIL;
    }
    my $line    = 'Plan frozen and activated into ⚡ In Development via freeze-start.';
    my $subject = "plan(start): freeze and activate $pid into development";
    return AAPP::Runner::Plan::Start::activate( $pf, $pid, 'Freeze-Start', $line, $subject, 1, $wt, $data );
}

1;
