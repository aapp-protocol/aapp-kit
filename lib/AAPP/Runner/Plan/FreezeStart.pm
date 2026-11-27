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
    return AAPP::Runner::Plan::outcome( sub { return freeze_start( $parsed, \%data ) }, 'The plan was not frozen or started.', sub { return \%data } );
}

# Usage     : my $rc = freeze_start(\%parsed, \%data)
# Purpose   : Every check of freeze and start, then the activation; %data gets the plan's fields.
# Returns   : RETURN_OK; RETURN_FAIL or RETURN_ERROR after an [ ERROR ] line.
sub freeze_start
{
    my ( $parsed, $result ) = @_;
    my $query = $parsed->{targets}[0];
    my $pf    = AAPP::Plan::plan_file( $query, 'freeze-start' );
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
    my ( $rc, $wt ) = AAPP::Plan::wt_request( 'Freeze-Start Refusal', $parsed->{keywords}{worktree}, $parsed->{keywords}{branch} );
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
    my $started = AAPP::Runner::Plan::Start::activate( $pf, $pid, 'Freeze-Start', $line, $subject, 1, $wt, $data );
    if ( $started == RETURN_OK ) {
        %{$result} = %{ AAPP::Runner::Plan::lifecycle_data($pf) };
    }
    return $started;
}

1;
