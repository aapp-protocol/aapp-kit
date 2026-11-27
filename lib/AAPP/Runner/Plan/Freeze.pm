package AAPP::Runner::Plan::Freeze;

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
    return AAPP::Runner::Plan::outcome( sub { return freeze( $parsed->{targets}[0], \%data ) }, 'The plan was not frozen.', sub { return \%data } );
}

# Usage     : my $rc = freeze($id, \%data)
# Purpose   : The checks, the status and its commit; %data gets the plan's fields (lifecycle_data).
# Returns   : RETURN_OK; RETURN_FAIL or RETURN_ERROR after an [ ERROR ] line.
sub freeze
{
    my ( $query, $data ) = @_;
    my $pf = AAPP::Plan::plan_file( $query, 'freeze' );
    if ( !defined $pf ) {
        return RETURN_FAIL;
    }
    my $pid = AAPP::Plan::id_of($pf);
    if ( AAPP::Plan::refuse_unless_incubator( $pf, 'Freeze' ) != RETURN_OK || AAPP::Plan::refuse_uncommitted( $pf, 'Freeze' ) != RETURN_OK ) {
        return RETURN_FAIL;
    }
    if ( checks( $pf, 'Freeze' ) != RETURN_OK || group_check( $pf, 'Freeze Refusal' ) != RETURN_OK ) {
        return RETURN_FAIL;
    }
    require AAPP::Governance;
    if ( AAPP::Governance::check_gate( 'freeze', $pid, $pf ) != RETURN_OK ) {
        return RETURN_FAIL;
    }
    if ( AAPP::Plan::hook( 'pre-freeze', AAPP::Plan::gate_data( $pf, $pid ) ) != RETURN_OK ) {
        AAPP::Logger::print_msg( 'ERROR', "[Freeze Refusal] pre-freeze hook vetoed freezing of plan '$pid'." );
        return RETURN_FAIL;
    }
    my $was_blocked = AAPP::Config::plan_status_is( $pf, 'blocked' );
    if ($was_blocked) {
        require AAPP::Doc::Plan;
        my ( $ids, undef, $perm ) = AAPP::Doc::Plan::blocked_on_parse( AAPP::State::plan_field( $pf, 'Blocked On' ) // '' );
        my $frozen_txt = AAPP::Config::plan_status_render('frozen');
        my $rendered   = AAPP::Doc::Plan::blocked_on_render( $ids, $frozen_txt, $perm );
        if ( AAPP::Plan::write_plan_field( $pf, 'Blocked On', $rendered ) != RETURN_OK ) {
            return RETURN_ERROR;
        }
        AAPP::State::forget($pf);
    } elsif ( AAPP::Plan::set_status( $pf, 'frozen' ) != RETURN_OK ) {
        return RETURN_ERROR;
    }
    AAPP::Plan::lock_marked($pf);
    my $log_msg = $was_blocked ? 'Plan locked and frozen (was 🔷 Frozen) while 🟥 BLOCKED via freeze.' : 'Plan locked and frozen into 🔷 Frozen via freeze.';
    AAPP::Plan::change_log_add( $pf, $log_msg );
    my $rel = 'current/' . File::Basename::basename($pf);
    if ( AAPP::CommitEngine::plans_commit( "plan(freeze): lock blast radius and greenlight $pid", $rel ) != RETURN_OK ) {
        return RETURN_ERROR;
    }
    observe( $pf, $pid );
    %{$data} = %{ AAPP::Runner::Plan::lifecycle_data($pf) };
    my $notice = $was_blocked
        ? "🔷 [Freeze] Plan '$pid' locked and frozen (stays 🟥 BLOCKED with (was 🔷 Frozen))."
        : "🔷 [Freeze] Plan '$pid' locked and transitioned to 🔷 Frozen.";
    AAPP::Logger::print_msg( 'NOTICE', $notice );
    AAPP::Plan::say_line("   Blueprint    : $pf");
    return RETURN_OK;
}

# Usage     : my $rc = checks($plan_file, 'Freeze')
# Purpose   : What freezing needs: every §5 question checked off, Target Files none of which its
#             Out of Bounds covers, the declared tests matching, a valid changelog entry.
# Returns   : RETURN_OK; RETURN_FAIL after an [ ERROR ] line.
sub checks
{
    my ( $pf, $label ) = @_;
    my $verb = lc($label);
    my @open = AAPP::Plan::open_questions($pf);
    if (@open) {
        AAPP::Logger::print_msg( 'ERROR', "[$label Refusal] Plan has unresolved open questions in ## ❓ 5. Open Questions:" );
        AAPP::Logger::print_msg( 'ERROR', "     $_" ) foreach @open;
        AAPP::Logger::print_msg( 'ERROR', "   All open questions must be resolved and checked off ([x]) before $verb." );
        return RETURN_FAIL;
    }
    if ( !AAPP::State::plan_target_paths($pf) ) {
        AAPP::Logger::print_msg( 'ERROR', "[$label Refusal] Plan declares no Target Files under '### 📂 Target Files'." );
        return RETURN_FAIL;
    }
    my @covered = AAPP::State::oob_covered( $pf, AAPP::State::plan_target_paths($pf) );
    if (@covered) {
        AAPP::Logger::print_msg( 'ERROR',
            "[$label Refusal] Target File '$_->[0]' is under Out of Bounds '$_->[1]'; the write guard would refuse it. Narrow the Out of Bounds entry or drop the Target File." )
            foreach @covered;
        return RETURN_FAIL;
    }
    if ( AAPP::State::plan_tdd_correspondence( $pf, "$label Refusal" ) != RETURN_OK ) {
        return RETURN_FAIL;
    }
    require AAPP::Health;
    if ( AAPP::Health::check_plan_block_order( $pf, "$label Refusal" ) ) {
        return RETURN_FAIL;
    }
    return AAPP::Plan::changelog_check( $pf, "$label Refusal" );
}

# Usage     : my $rc = group_check($plan_file, 'Freeze Refusal')
# Purpose   : A group plan keeps its '## Architecture & Codemap' section.
# Returns   : RETURN_OK; RETURN_FAIL after an [ ERROR ] line.
sub group_check
{
    my ( $pf, $label ) = @_;
    if ( !AAPP::State::is_group_plan($pf) || AAPP::State::plan_section( $pf, 'Architecture & Codemap' ) ) {
        return RETURN_OK;
    }
    AAPP::Logger::print_msg( 'ERROR', "[$label] Group plan " . File::Basename::basename( $pf, '.md' )
            . " has no '## Architecture & Codemap' section; write the changed sections, or 'No changes.' under each file." );
    return RETURN_FAIL;
}

# Usage     : observe($plan_file, 'P-12')
# Purpose   : The post-freeze hook and its event.
# Returns   : RETURN_OK.
sub observe
{
    my ( $pf, $pid ) = @_;
    my $rel = 'current/' . File::Basename::basename($pf);
    AAPP::Plan::hook( 'post-freeze', AAPP::Plan::hook_data( command => '"plan"', event => '"freeze"', plan_id => AAPP::JSON::json_str($pid), plan_file => AAPP::JSON::json_str($rel) ) );
    my ( undef, $cl ) = AAPP::State::plan_changelog_decl($pf);
    AAPP::Logger::log_event( 'freeze', 'freeze', {
        id => $pid, kind => AAPP::State::is_group_plan($pf) ? 'group' : 'plan', target_files => [ AAPP::State::plan_target_paths($pf) ], changelog => $cl // '' } );
    return RETURN_OK;
}

1;
