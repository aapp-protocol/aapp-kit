package AAPP::Runner::Plan::Start;

use strict;
use warnings;
use utf8;
use 5.026;

use File::Basename ();
use AAPP::CommitEngine ();
use AAPP::Config ();
use AAPP::Constants qw(RETURN_OK RETURN_FAIL RETURN_ERROR);
use AAPP::JSON   ();
use AAPP::Logger ();
use AAPP::Paths  ();
use AAPP::Plan   ();
use AAPP::State  ();

# Usage     : AAPP::Runner::Plan::Start->run($id, [worktree <path> [branch <name>]]) | run($group, [base <branch>])
# Purpose   : 'aapp plan start': a 🔷 Frozen plan goes ⚡ In Development, in its own branch and worktree
#             (aapp.planWorktrees, 'worktree', or a plan made for an issue) or in this checkout; a group
#             gets its feature branch. Refuses plans held elsewhere or colliding with in-flight work.
# Returns   : RETURN_OK; RETURN_FAIL or RETURN_ERROR after an [ ERROR ] line.
sub run
{
    my ( $class, $query, @args ) = @_;
    my $pf = AAPP::Plan::plan_file( $query, 'start' );
    if ( !defined $pf ) {
        return RETURN_FAIL;
    }
    if ( AAPP::State::is_group_plan($pf) ) {
        return AAPP::Plan::group_start( $pf, @args );
    }
    my ( $rc, $wt ) = AAPP::Plan::wt_tokens( 'Start Refusal', @args );
    if ( $rc != RETURN_OK || AAPP::Plan::refuse_planning_worktree('Start Refusal') != RETURN_OK ) {
        return RETURN_FAIL;
    }
    if ( !AAPP::Config::plan_status_is( $pf, 'frozen', 'in-development' ) ) {
        AAPP::Logger::print_msg( 'ERROR', '[Start Refusal] Plan is not frozen (current status: ' . AAPP::Config::plan_status_text($pf) . ').' );
        AAPP::Logger::print_msg( 'ERROR', "   Freeze the plan first with 'aapp plan freeze $query' or run 'aapp plan freeze-start $query'." );
        return RETURN_FAIL;
    }
    if ( !defined AAPP::State::plan_base($pf) && AAPP::Plan::member_group_check( $pf, 'Start Refusal', $wt->{mode} ) != RETURN_OK ) {
        return RETURN_FAIL;
    }
    if ( AAPP::Plan::activation_gate($pf) != RETURN_OK ) {
        return RETURN_FAIL;
    }
    my $pid = AAPP::Plan::id_of($pf);
    if ( held_elsewhere( $pid, 'Start Refusal', 'start' ) ) {
        return RETURN_FAIL;
    }
    require AAPP::Governance;
    if ( AAPP::Governance::check_gate( 'start', $pid, $pf ) != RETURN_OK ) {
        return RETURN_FAIL;
    }
    my $data = AAPP::Plan::gate_data( $pf, $pid );
    if ( AAPP::Plan::hook( 'pre-start', $data ) != RETURN_OK ) {
        AAPP::Logger::print_msg( 'ERROR', "[Start Refusal] pre-start hook vetoed activation of plan '$pid'." );
        return RETURN_FAIL;
    }
    if ( where( $pf, $pid, 'Start Refusal', $wt ) != RETURN_OK ) {
        return RETURN_FAIL;
    }
    if ( $wt->{mode} ) {
        return AAPP::Plan::start_in_worktree( $pf, $pid, 'Start', 'Plan activated into ⚡ In Development via start.', "plan(start): activate $pid into development", 0, $wt );
    }
    return in_place( $pf, $pid, 'Start', 'Plan activated into ⚡ In Development via start.', "plan(start): activate $pid into development", 0, $data );
}

# Usage     : if ( held_elsewhere('P-12', 'Start Refusal', 'start') ) { ... }
# Purpose   : Refuses a plan another worktree's buffer holds, naming where to resume it.
# Returns   : 1 after the [ ERROR ] lines, 0 when no other worktree holds it.
sub held_elsewhere
{
    my ( $pid, $label, $word ) = @_;
    my $holder = AAPP::Plan::holding_worktree($pid);
    if ( !defined $holder ) {
        return 0;
    }
    AAPP::Logger::print_msg( 'ERROR', "[$label] Plan '$pid' is already bound in worktree '$holder'." );
    AAPP::Logger::print_msg( 'ERROR', "   Resume it there: cd $holder && aapp plan $word $pid" );
    return 1;
}

# Usage     : my $rc = where($plan_file, 'P-12', 'Start Refusal', $wt)
# Purpose   : A plan made for an issue always gets a branch of its own; a plan started before keeps
#             where it lives (a 'worktree' for it is refused).
# Returns   : RETURN_OK with $wt->{mode} settled; RETURN_FAIL after an [ ERROR ] line.
sub where
{
    my ( $pf, $pid, $label, $wt ) = @_;
    if ( !$wt->{mode} && defined AAPP::Plan::made_for_issue($pf) ) {
        $wt->{mode} = 1;
    }
    if ( $wt->{mode} && defined AAPP::State::plan_base($pf) ) {
        if ( $wt->{req_path} ne '' ) {
            AAPP::Logger::print_msg( 'ERROR', "[$label] $pid was started before; its worktree is chosen at its first start." );
            return RETURN_FAIL;
        }
        $wt->{mode} = 0;
    }
    return RETURN_OK;
}

# Usage     : my $rc = in_place($plan_file, 'P-12', 'Start', $log_line, $subject, $freeze, $gate_json)
# Purpose   : The start in this checkout: Base from HEAD, the status, the buffer, on-start (a refusal
#             puts the plan and the buffer back), the commit, the observers.
# Returns   : RETURN_OK; RETURN_FAIL or RETURN_ERROR after an [ ERROR ] line.
sub in_place
{
    my ( $pf, $pid, $label, $log_line, $subject, $freeze, $data ) = @_;
    my $snap = AAPP::Plan::snapshot($pf);
    if ( !defined $snap ) {
        return RETURN_ERROR;
    }
    my $sha = AAPP::Plan::short_sha('HEAD') // 'none';
    my $br  = AAPP::Plan::git_out( 'rev-parse', '--abbrev-ref', 'HEAD' );
    $br = 'detached' if $br eq '' || $br eq 'HEAD';
    AAPP::Plan::write_plan_base( $pf, "`$sha` ($br)" );
    if ( AAPP::Plan::set_status( $pf, 'in-development' ) != RETURN_OK ) {
        return RETURN_ERROR;
    }
    AAPP::Plan::lock_marked($pf);
    AAPP::Plan::change_log_add( $pf, $log_line );
    my $buf = AAPP::State::active_buffer_file();
    AAPP::Plan::write_active_buffer( $pid, $buf );
    if ( AAPP::Plan::hook( 'on-start', $data ) != RETURN_OK ) {
        AAPP::Logger::print_msg( 'ERROR', "[$label Refusal] on-start action delegate failed for '$pid'." );
        AAPP::Plan::restore_file( $pf, $snap );
        unlink($buf);
        return RETURN_FAIL;
    }
    my $rel = 'current/' . File::Basename::basename($pf);
    if ( AAPP::CommitEngine::plans_commit( $subject, $rel ) != RETURN_OK ) {
        return RETURN_ERROR;
    }
    if ($freeze) {
        require AAPP::Runner::Plan::Freeze;
        AAPP::Runner::Plan::Freeze::observe( $pf, $pid );
    }
    AAPP::Plan::hook( 'post-start', AAPP::Plan::hook_data( command => '"plan"', event => '"start"', plan_id => AAPP::JSON::json_str($pid), plan_file => AAPP::JSON::json_str($rel),
        worktree => '"none"', branch => '"none"' ) );
    AAPP::Logger::log_event( 'start', 'start', { id => $pid, kind => 'plan', worktree => '', branch => $br, base_sha => $sha, base_branch => $br,
        group => AAPP::State::plan_field( $pf, 'Group' ) // '', restarted => 0 } );
    if ($freeze) {
        AAPP::Logger::print_msg( 'NOTICE', "⚡ [$label] Plan '$pid' frozen and activated into ⚡ In Development." );
        AAPP::Plan::say_line("   Blueprint    : $pf");
    } else {
        AAPP::Logger::print_msg( 'NOTICE', "⚡ [$label] Plan '$pid' activated into ⚡ In Development." );
    }
    AAPP::Plan::say_line("   Active Buffer: $buf");
    AAPP::Plan::member_guide($pf);
    return RETURN_OK;
}

1;
