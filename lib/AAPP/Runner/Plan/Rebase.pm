package AAPP::Runner::Plan::Rebase;

use strict;
use warnings;
use utf8;
use 5.026;

use File::Basename ();
use AAPP::CommitEngine ();
use AAPP::Config ();
use AAPP::Constants qw(RETURN_OK RETURN_FAIL STASH_REF_PREFIX);
use AAPP::Doc::Plan ();
use AAPP::Logger ();
use AAPP::Plan   ();
use AAPP::Rebase ();
use AAPP::State  ();

# Usage     : AAPP::Runner::Plan::Rebase->run($id)
# Purpose   : 'aapp plan rebase': rebases a plan in development onto its parent (its '* **Base:**'
#             branch) in its worktree, the uncommitted work set aside and put back by id. Run again after
#             a conflicting put-back was resolved, it finishes and drops the kept work.
# Returns   : RETURN_OK; RETURN_FAIL after an [ ERROR ] or [ WARN ] line.
sub run
{
    my ( $class, $query, @rest ) = @_;
    if ( !defined $query || $query eq '' || @rest ) {
        AAPP::Logger::print_msg( 'ERROR', '[Plan] Usage: aapp plan rebase <id>' );
        return RETURN_FAIL;
    }
    my $pf = AAPP::Plan::plan_file( $query, 'rebase' );
    if ( !defined $pf || AAPP::Plan::refuse_uncommitted( $pf, 'Rebase' ) != RETURN_OK ) {
        return RETURN_FAIL;
    }
    my $pid = AAPP::Plan::id_of($pf);
    if ( ( AAPP::Config::plan_status_slug($pf) // '' ) ne 'in-development' ) {
        AAPP::Logger::print_msg( 'ERROR', "[Plan] $pid is not ⚡ In Development (current status: " . AAPP::Config::plan_status_text($pf) . '); only a plan in development is rebased.' );
        return RETURN_FAIL;
    }
    my ( $wt, $br, $rel ) = AAPP::Plan::worktree_abs($pf);
    if ( !defined $wt || !-d $wt ) {
        AAPP::Logger::print_msg( 'ERROR', "[Plan] $pid has no plan worktree: its commits are on the branch it was started on, which is rebased like any branch." );
        return RETURN_FAIL;
    }
    my $parent = AAPP::State::plan_base_branch($pf);
    my $ref    = defined $parent ? AAPP::State::branch_ref($parent) : undef;
    if ( !defined $ref ) {
        AAPP::Logger::print_msg( 'ERROR', "[Plan] $pid has no parent branch to rebase onto (its * **Base:** names " . ( $parent // 'none' ) . ').' );
        return RETURN_FAIL;
    }
    my $again = "aapp plan rebase $pid";
    if ( defined AAPP::Plan::full_sha( STASH_REF_PREFIX . $pid, $wt ) ) {
        # A kept put-back: finish it.
        if ( AAPP::Rebase::put_back( $wt, $pid, $again ) != RETURN_OK ) {
            return RETURN_FAIL;
        }
        return RETURN_FAIL if _sync_base( $pf, $pid, $parent, $ref ) != RETURN_OK;
        AAPP::Logger::print_msg( 'NOTICE', "🔄 [Plan] The work set aside for $pid is back in $rel." );
        return RETURN_OK;
    }
    my $before = AAPP::Plan::full_sha( 'HEAD', $wt );
    if ( AAPP::Rebase::rebase_onto( $wt, $ref, $pid, $again ) != RETURN_OK ) {
        return RETURN_FAIL;
    }
    return RETURN_FAIL if _sync_base( $pf, $pid, $parent, $ref ) != RETURN_OK;
    my $after = AAPP::Plan::full_sha( 'HEAD', $wt );
    AAPP::Logger::log_event( 'plan', 'rebase', { id => $pid, parent => $parent, moved => ( $before // '' ) ne ( $after // '' ) ? 1 : 0 } );
    if ( ( $before // '' ) eq ( $after // '' ) ) {
        AAPP::Logger::print_msg( 'INFO', "[Plan] $br already holds $parent; nothing to rebase." );
    } else {
        AAPP::Logger::print_msg( 'NOTICE', "🔄 [Plan] $br rebased onto $parent (" . AAPP::Plan::short_sha( $ref ) . ').' );
    }
    return RETURN_OK;
}

sub _sync_base
{
    my ( $pf, $pid, $parent, $ref ) = @_;
    my $sha = AAPP::Plan::short_sha($ref) // '';
    return RETURN_OK if $sha eq '' || ( AAPP::State::plan_field( $pf, 'Base' ) // '' ) eq AAPP::Doc::Plan::base_render( $sha, $parent );
    return RETURN_FAIL if AAPP::Plan::write_plan_base( $pf, $sha, $parent, 1 ) != RETURN_OK;
    return AAPP::CommitEngine::plans_commit( "plan(rebase): $pid base to $sha", 'current/' . File::Basename::basename($pf) );
}

1;
