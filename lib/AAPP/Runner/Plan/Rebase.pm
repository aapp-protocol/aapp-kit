package AAPP::Runner::Plan::Rebase;

use strict;
use warnings;
use utf8;
use 5.026;

use File::Basename ();
use AAPP::CommitEngine ();
use AAPP::Config ();
use AAPP::Constants qw(RETURN_OK RETURN_FAIL STASH_REF_PREFIX);
use AAPP::Doc::Head ();
use AAPP::Logger ();
use AAPP::Plan   ();
use AAPP::Rebase ();
use AAPP::Runner ();
use AAPP::Runner::Plan ();
use AAPP::State  ();
use AAPP::Util   ();

# 'rebase <id>'
our %SPEC = (
    verb    => 'plan rebase',
    targets => [$AAPP::Runner::Plan::PLAN],
    texts   => 0,
);

# Usage     : AAPP::Runner::Plan::Rebase->run($id)
# Purpose   : 'aapp plan rebase': rebases a plan in development onto its parent (its '* **Base:**'
#             branch) in its worktree, the uncommitted work set aside and put back by id. Run again after
#             a conflicting put-back was resolved, it finishes and drops the kept work.
# Returns   : The result: plan_id, branch, parent, head, commit (the plans commit of a new Base, '' when
#             none); a refusal on error.
sub run
{
    my ( $class, @args ) = @_;
    my ( $rc, $parsed ) = AAPP::Util::args_read( \%SPEC, @args );
    if ( $rc != RETURN_OK ) {
        return AAPP::Runner::refusal($parsed);
    }
    my %data;
    my ( $r_rc, $message ) = rebase( $parsed->{targets}[0], \%data );
    if ( $r_rc != RETURN_OK ) {
        return AAPP::Runner::refusal( $message, $r_rc );
    }
    return AAPP::Runner::Plan::result( $message, \%data );
}

# Usage     : my ( $rc, $message ) = rebase($id, \%data)
# Purpose   : The checks and the rebase (or the put-back's finish); %data gets the plan's branch fields.
# Returns   : (RETURN_OK, message), or (RETURN_FAIL, message).
sub rebase
{
    my ( $query, $data ) = @_;
    my ( $p_rc, $pf ) = AAPP::Plan::plan_file( $query, 'rebase' );
    if ( $p_rc != RETURN_OK ) {
        return ( RETURN_FAIL, $pf );
    }
    my ( $u_rc, $u_why ) = AAPP::Plan::refuse_uncommitted( $pf, 'Rebase' );
    if ( $u_rc != RETURN_OK ) {
        return ( RETURN_FAIL, $u_why );
    }
    my $pid = AAPP::Plan::id_of($pf);
    my $doc = AAPP::Doc::Head->plan_doc($pf);
    if ( ( $doc->type() // '' ) eq 'group' ) {
        return ( RETURN_FAIL, "$pid is a group: its feature branch takes its parent by merge, not by rebase. Run: aapp group merge $pid" );
    }
    require AAPP::Implemented;
    if ( !AAPP::Implemented::holds_targets($pf) ) {
        return ( RETURN_FAIL,
            "$pid is not ⚡ In Development (current status: " . AAPP::Config::plan_status_text($pf) . '); only a plan in development or implemented is rebased.' );
    }
    my ( $wt, $br, $rel ) = AAPP::Plan::worktree_abs($pf);
    if ( !defined $wt || !-d $wt ) {
        return ( RETURN_FAIL, "$pid has no plan worktree: its commits are on the branch it was started on, which is rebased like any branch." );
    }
    my $parent = $doc->base_branch();
    my $ref    = defined $parent ? AAPP::State::branch_ref($parent) : undef;
    if ( !defined $ref ) {
        return ( RETURN_FAIL, "$pid has no parent branch to rebase onto (its * **Base:** names " . ( $parent // 'none' ) . ').' );
    }
    my $again = "aapp plan rebase $pid";
    my $plans_head = AAPP::Plan::full_sha( 'HEAD', AAPP::State::plans_root() ) // '';
    my $fill = sub {
        my $now = AAPP::Plan::full_sha( 'HEAD', AAPP::State::plans_root() ) // '';
        %{$data} = ( plan_id => $pid, branch => $br, parent => $parent, head => AAPP::Plan::full_sha( 'HEAD', $wt ) // '', commit => $now ne $plans_head ? $now : '' );
        return;
    };
    if ( defined AAPP::Plan::full_sha( STASH_REF_PREFIX . $pid, $wt ) ) {
        # A kept put-back: finish it.
        my ( $b_rc, $b_why ) = AAPP::Rebase::put_back( $wt, $pid, $again );
        if ( $b_rc != RETURN_OK ) {
            return ( RETURN_FAIL, $b_why );
        }
        my ( $s_rc, $s_why ) = _sync_base( $pf, $pid, $parent, $ref );
        if ( $s_rc != RETURN_OK ) {
            return ( RETURN_FAIL, $s_why );
        }
        $fill->();
        return ( RETURN_OK, "The work set aside for $pid is back in $rel." );
    }
    my $before = AAPP::Plan::full_sha( 'HEAD', $wt );
    my ( $rb_rc, $rb_why ) = AAPP::Rebase::rebase_onto( $wt, $ref, $pid, $again );
    if ( $rb_rc != RETURN_OK ) {
        return ( RETURN_FAIL, $rb_why );
    }
    my ( $s_rc, $s_why ) = _sync_base( $pf, $pid, $parent, $ref );
    if ( $s_rc != RETURN_OK ) {
        return ( RETURN_FAIL, $s_why );
    }
    my $after = AAPP::Plan::full_sha( 'HEAD', $wt );
    AAPP::Logger::log_event( 'plan', 'rebase', { id => $pid, parent => $parent, moved => ( $before // '' ) ne ( $after // '' ) ? 1 : 0 } );
    $fill->();
    if ( ( $before // '' ) eq ( $after // '' ) ) {
        return ( RETURN_OK, "$br already holds $parent; nothing to rebase." );
    }
    return ( RETURN_OK, "$br rebased onto $parent (" . AAPP::Plan::short_sha($ref) . ').' );
}

# Usage     : my ( $rc, $message ) = _sync_base($plan_file, 'P-12', $parent, $ref)
# Purpose   : The plan's Base line set to the parent's commit and committed, when it names another.
# Returns   : (RETURN_OK, ''), or (rc, message).
sub _sync_base
{
    my ( $pf, $pid, $parent, $ref ) = @_;
    my $sha = AAPP::Plan::short_sha($ref) // '';
    return ( RETURN_OK, '' ) if $sha eq '' || ( AAPP::Doc::Head->plan_doc($pf)->header('Base') // '' ) eq AAPP::Doc::Head::base_render( $sha, $parent );
    my ( $w_rc, $w_why ) = AAPP::Plan::write_plan_base( $pf, $sha, $parent, 1 );
    if ( $w_rc != RETURN_OK ) {
        return ( RETURN_FAIL, $w_why );
    }
    my ( $c_rc, $c_why ) = AAPP::CommitEngine::plans_commit( "plan(rebase): $pid base to $sha", 'current/' . File::Basename::basename($pf) );
    return $c_rc == RETURN_OK ? ( RETURN_OK, '' ) : ( $c_rc, $c_why );
}

1;
