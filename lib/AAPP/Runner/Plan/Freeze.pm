package AAPP::Runner::Plan::Freeze;

use strict;
use warnings;
use utf8;
use 5.026;

use File::Basename ();
use AAPP::CommitEngine ();
use AAPP::Config ();
use AAPP::Constants qw(RETURN_OK RETURN_WARN RETURN_FAIL RETURN_ERROR);
use AAPP::Doc::Head ();
use AAPP::Doc::Plan ();
use AAPP::Doc::Targets ();
use AAPP::JSON   ();
use AAPP::Logger ();
use AAPP::Plan   ();
use AAPP::Runner ();
use AAPP::Runner::Plan ();
use AAPP::State  ();
use AAPP::Util   ();

# 'freeze <id>'
our %SPEC = (
    verb    => 'plan freeze',
    targets => [$AAPP::Runner::Plan::PLAN],
    texts   => 0,
);

# Usage     : AAPP::Runner::Plan::Freeze->run($id)
# Purpose   : 'aapp plan freeze': locks an incubator plan's design as 🔷 Frozen, once its questions are
#             answered, its Target Files declared, its tests and changelog entry valid; one commit.
# Returns   : The result: plan_id, file, status, commit; a refusal before any change on error.
sub run
{
    my ( $class, @args ) = @_;
    my ( $rc, $parsed ) = AAPP::Util::args_read( \%SPEC, @args );
    if ( $rc != RETURN_OK ) {
        return AAPP::Runner::refusal($parsed);
    }
    my %data;
    my ( $f_rc, $message ) = freeze( $parsed->{targets}[0], \%data );
    if ( $f_rc != RETURN_OK ) {
        return AAPP::Runner::refusal( $message, $f_rc );
    }
    return AAPP::Runner::Plan::result( $message, \%data );
}

# Usage     : my ( $rc, $message ) = freeze($id, \%data)
# Purpose   : The checks, the status and its commit; %data gets the plan's fields (lifecycle_data).
# Returns   : (RETURN_OK, message), or (RETURN_FAIL or RETURN_ERROR, message).
sub freeze
{
    my ( $query, $data ) = @_;
    my ( $p_rc, $pf ) = AAPP::Plan::plan_file( $query, 'freeze' );
    if ( $p_rc != RETURN_OK ) {
        return ( RETURN_FAIL, $pf );
    }
    my $pid = AAPP::Plan::id_of($pf);
    foreach my $gate ( \&AAPP::Plan::refuse_unless_incubator, \&AAPP::Plan::refuse_uncommitted ) {
        my ( $g_rc, $g_why ) = $gate->( $pf, 'Freeze' );
        if ( $g_rc != RETURN_OK ) {
            return ( RETURN_FAIL, $g_why );
        }
    }
    foreach my $check ( [ checks( $pf, 'Freeze' ) ], [ group_check($pf) ] ) {
        if ( $check->[0] != RETURN_OK ) {
            return ( RETURN_FAIL, $check->[1] );
        }
    }
    require AAPP::Governance;
    my ( $g_rc, $g_why ) = AAPP::Governance::check_gate( 'freeze', $pid, $pf );
    if ( $g_rc == RETURN_FAIL ) {
        return ( RETURN_FAIL, $g_why );
    }
    AAPP::Logger::print_msg( $g_rc, $g_why, 1 );
    if ( AAPP::Plan::hook( 'pre-freeze', AAPP::Plan::gate_data( $pf, $pid ) ) != RETURN_OK ) {
        return ( RETURN_FAIL, "pre-freeze hook vetoed freezing of plan '$pid'." );
    }
    my $snap = AAPP::Plan::snapshot($pf);
    if ( !defined $snap ) {
        return ( RETURN_ERROR, "Cannot read $pf." );
    }
    my $was_blocked = AAPP::Config::plan_status_is( $pf, 'blocked' );
    if ($was_blocked) {
        my ( $ids, undef, $perm ) = AAPP::Doc::Head::blocked_on_parse( AAPP::Doc::Head->plan_doc($pf)->header('Blocked On') // '' );
        my $frozen_txt = AAPP::Config::plan_status_render('frozen');
        my $rendered   = AAPP::Doc::Head::blocked_on_render( $ids, $frozen_txt, $perm );
        my ( $w_rc, $w_why ) = AAPP::Plan::write_plan_field( $pf, 'Blocked On', $rendered );
        if ( $w_rc != RETURN_OK ) {
            return ( RETURN_ERROR, $w_why );
        }
    } else {
        my ( $t_rc, $t_why ) = AAPP::Plan::set_status( $pf, 'frozen' );
        if ( $t_rc != RETURN_OK ) {
            return ( RETURN_ERROR, $t_why );
        }
    }
    my $log_msg = $was_blocked ? 'Plan locked and frozen (was 🔷 Frozen) while 🟥 BLOCKED via freeze.' : 'Plan locked and frozen into 🔷 Frozen via freeze.';
    my ( $log_rc, $log_why ) = AAPP::Plan::change_log_add( $pf, $log_msg );
    AAPP::Logger::print_msg( RETURN_WARN, $log_why, 1 ) if $log_rc != RETURN_OK;
    if ( AAPP::Plan::hook( 'on-freeze', AAPP::Plan::gate_data( $pf, $pid ) ) != RETURN_OK ) {
        require AAPP::Runner::Plan::Start;
        AAPP::Runner::Plan::Start::rollback( $pf, $snap );
        return ( RETURN_FAIL, "on-freeze action delegate failed for '$pid'." );
    }
    my $rel = 'current/' . File::Basename::basename($pf);
    my ( $c_rc, $c_why ) = AAPP::CommitEngine::plans_commit( "plan(freeze): lock blast radius and greenlight $pid", $rel );
    if ( $c_rc != RETURN_OK ) {
        return ( RETURN_ERROR, $c_why );
    }
    observe( $pf, $pid );
    %{$data} = %{ AAPP::Runner::Plan::lifecycle_data($pf) };
    my $notice = $was_blocked
        ? "Plan '$pid' locked and frozen (stays 🟥 BLOCKED with (was 🔷 Frozen))."
        : "Plan '$pid' locked and transitioned to 🔷 Frozen.";
    return ( RETURN_OK, "$notice\n   Blueprint    : $pf" );
}

# Usage     : my ( $rc, $message ) = checks($plan_file, 'Freeze')
# Purpose   : What freezing needs: every §5 question checked off, Target Files none of which its
#             Out of Bounds covers, the declared tests matching, a valid changelog entry.
# Returns   : (RETURN_OK, ''), or (RETURN_FAIL, message).
sub checks
{
    my ( $pf, $label ) = @_;
    my $verb = lc($label);
    my @open = AAPP::Plan::open_questions($pf);
    if (@open) {
        return ( RETURN_FAIL,
            join( "\n", "Plan has unresolved open questions in '5. Open Questions':", ( map {"     $_"} @open ), "   All open questions must be resolved and checked off ([x]) before $verb." ) );
    }
    my $doc     = AAPP::Doc::Head->plan_doc($pf);
    my @targets = AAPP::Doc::Targets::paths( $doc, 'targets' );
    if ( !@targets ) {
        return ( RETURN_FAIL, "Plan declares no Target Files." );
    }
    my @covered = AAPP::Doc::Targets::oob_covered( $doc, @targets );
    if (@covered) {
        return ( RETURN_FAIL, join( "\n   ",
            map {"Target File '$_->[0]' is under Out of Bounds '$_->[1]'; the write guard would refuse it. Narrow the Out of Bounds entry or drop the Target File."} @covered ) );
    }
    my ( $t_rc, $t_why ) = AAPP::Doc::Plan::tdd_correspondence($doc);
    if ( $t_rc != RETURN_OK ) {
        return ( RETURN_FAIL, $t_why );
    }
    require AAPP::Health;
    my ( $o_rc, $o_why ) = AAPP::Health::check_plan_block_order($pf);
    if ( $o_rc != RETURN_OK ) {
        return ( RETURN_FAIL, $o_why );
    }
    my ( $c_rc, $c_why ) = AAPP::Plan::changelog_check( $pf, "$label Refusal" );
    if ( $c_rc != RETURN_OK ) {
        return ( RETURN_FAIL, $c_why );
    }
    return ( RETURN_OK, '' );
}

# Usage     : my ( $rc, $message ) = group_check($plan_file)
# Purpose   : A group plan keeps its '## Architecture & Codemap' section.
# Returns   : (RETURN_OK, ''), or (RETURN_FAIL, message).
sub group_check
{
    my ($pf) = @_;
    my $doc = AAPP::Doc::Head->plan_doc($pf);
    if ( ( $doc->type() // '' ) ne 'group' || $doc->section_text('Architecture & Codemap') ) {
        return ( RETURN_OK, '' );
    }
    return ( RETURN_FAIL, "Group plan " . File::Basename::basename( $pf, '.md' )
            . " has no '## Architecture & Codemap' section; write the changed sections, or 'No changes.' under each file." );
}

# Usage     : observe($plan_file, 'P-12')
# Purpose   : The post-freeze hook and its event.
# Returns   : RETURN_OK.
sub observe
{
    my ( $pf, $pid ) = @_;
    my $rel = 'current/' . File::Basename::basename($pf);
    AAPP::Plan::hook( 'post-freeze', AAPP::Plan::hook_data( command => '"plan"', event => '"freeze"', plan_id => AAPP::JSON::json_str($pid), plan_file => AAPP::JSON::json_str($rel) ) );
    my $doc = AAPP::Doc::Head->plan_doc($pf);
    my ( undef, $cl ) = $doc->changelog_decl();
    AAPP::Logger::log_event( 'freeze', 'freeze', {
        id => $pid, type => ( $doc->type() // '' ) eq 'group' ? 'group' : 'plan', target_files => [ AAPP::Doc::Targets::paths( $doc, 'targets' ) ], changelog => $cl // '' } );
    return RETURN_OK;
}

1;
