package AAPP::Governance;

use strict;
use warnings;
use utf8;
use 5.026;

use AAPP::Constants qw(RETURN_OK RETURN_WARN RETURN_FAIL RETURN_ERROR DEFAULT_GOVERNANCE_MODE DEFAULT_GOVERNANCE_TIMEOUT);
use AAPP::Doc::Head ();
use AAPP::Doc::Targets ();
use AAPP::Config ();
use AAPP::HookDispatcher ();
use AAPP::JSON ();
use AAPP::Logger ();
use AAPP::Output ();
use AAPP::Paths ();
use AAPP::Plan ();
use AAPP::State ();

our $PROTOCOL_VERSION = '1.0';

# Usage     : my $mode = governance_mode()
# Purpose   : Returns configured governance mode ('hitl', 'strict', 'lax', 'autonomous'). Default: 'hitl'.
sub governance_mode
{
    my $mode = AAPP::Config::get('aapp.governance');
    if ( !defined $mode || $mode eq '' ) {
        $mode = DEFAULT_GOVERNANCE_MODE;
    }
    $mode = lc($mode);
    if ( $mode !~ /^(?:hitl|strict|lax|autonomous)$/ ) {
        return DEFAULT_GOVERNANCE_MODE;
    }
    return $mode;
}

# Usage     : my $handler = governance_handler()
# Purpose   : Returns path or command string of external governance handler, or '' if unset.
sub governance_handler
{
    return AAPP::Config::get('aapp.governanceHandler') // '';
}

# Usage     : my $seconds = governance_timeout()
# Purpose   : The execution timeout in seconds for the external governance handler; a wrong
#             aapp.governanceTimeout is said as a step's warning and the default taken.
# Returns   : The seconds.
sub governance_timeout
{
    my ( $rc, $seconds ) = AAPP::Config::get_int( 'aapp.governanceTimeout', DEFAULT_GOVERNANCE_TIMEOUT, 1 );
    if ( $rc != RETURN_OK ) {
        AAPP::Logger::print_msg( RETURN_WARN, "$seconds Using " . DEFAULT_GOVERNANCE_TIMEOUT . '.', 1 );
        return DEFAULT_GOVERNANCE_TIMEOUT;
    }
    return $seconds;
}

# Usage     : my ($rc, $message) = check_gate($action, $plan_id, $plan_file, %extra)
# Purpose   : Evaluates lifecycle transition gates ('freeze', 'start', 'done', 'abort') against governance policy.
# Returns   : (RETURN_OK, '') to allow; (RETURN_WARN, $message) when a lax-mode handler objects and the
#             step goes on; (RETURN_FAIL, $message) when refused.
sub check_gate
{
    my ( $action, $pid, $pf, %extra ) = @_;
    $action //= 'transition';
    $pid    //= ( defined $pf ? AAPP::Plan::id_of($pf) : 'P-0' );

    if ( $action eq 'verify_amendment' ) {
        return verify_amendment( $pid, $extra{decision_num}, $extra{token}, $extra{heading} );
    }

    my $mode = governance_mode();
    if ( $mode eq 'autonomous' ) {
        AAPP::Logger::log_event( 'governance', 'check', {
            action   => $action,
            mode     => 'autonomous',
            decision => 'allow',
            id       => $pid,
            reason   => 'autonomous_mode',
        } );
        return ( RETURN_OK, '' );
    }

    my $handler = governance_handler();
    my $root    = AAPP::Paths::resolve()->{root} // '';

    if ( $handler ne '' ) {
        my $timeout = governance_timeout();
        my $doc          = ( defined $pf && -f $pf ) ? AAPP::Doc::Head->plan_doc($pf) : undef;
        my @target_files = defined $doc ? AAPP::Doc::Targets::paths( $doc, 'targets' ) : ();
        my $unresolved   = defined $doc ? scalar( AAPP::Plan::open_questions($pf) ) : 0;
        my $plan_title   = defined $doc ? $doc->title_name() // '' : '';
        my $curr_status  = defined $doc ? ( $doc->header('Status') // '' ) : ( $extra{current_status} // '' );

        my %targets_for_action = (
            freeze => '🔷 Frozen',
            start  => '⚡ In Development',
            done   => '✅ Done',
            abort  => '🟥 Aborted',
        );
        my $target_status = $extra{target_status} // $targets_for_action{$action} // '';

        my $ingress_json = AAPP::JSON::json_obj(
            protocol_version          => AAPP::JSON::json_str($PROTOCOL_VERSION),
            event                     => AAPP::JSON::json_str('lifecycle_gate'),
            action                    => AAPP::JSON::json_str($action),
            plan_id                   => AAPP::JSON::json_str($pid),
            plan_title                => AAPP::JSON::json_str($plan_title),
            repo_root                 => AAPP::JSON::json_str($root),
            caller                    => AAPP::JSON::json_str( $extra{caller} // 'agent' ),
            governance_mode           => AAPP::JSON::json_str($mode),
            current_status            => AAPP::JSON::json_str($curr_status),
            target_status             => AAPP::JSON::json_str($target_status),
            target_files              => AAPP::JSON::json_list( map { AAPP::JSON::json_str($_) } @target_files ),
            unresolved_open_questions => AAPP::JSON::json_num($unresolved),
        );

        my %env = (
            AAPP_EVENT           => 'lifecycle_gate',
            AAPP_ACTION          => $action,
            AAPP_PLAN_ID         => $pid,
            AAPP_GOVERNANCE_MODE => $mode,
        );

        my ( $rc, $out, $err ) = AAPP::HookDispatcher::execute_with_watchdog( $timeout, $handler, [], $ingress_json, \%env );

        if ( $rc == 0 ) {
            AAPP::Logger::log_event( 'governance', 'check', {
                action   => $action,
                mode     => $mode,
                decision => 'allow',
                id       => $pid,
                reason   => 'handler_approved',
            } );
            return ( RETURN_OK, '' );
        }

        # Process refusal payload from stdout/stderr
        my ( $d_rc, $dec ) = AAPP::JSON::decode( $out // '' );
        my $reason             = ( $d_rc && ref($dec) eq 'HASH' && defined $dec->{reason} )             ? $dec->{reason}             : 'handler_rejected';
        my $review_url         = ( $d_rc && ref($dec) eq 'HASH' && defined $dec->{review_url} )         ? $dec->{review_url}         : '';
        my $prompt_instruction = ( $d_rc && ref($dec) eq 'HASH' && defined $dec->{prompt_instruction} ) ? $dec->{prompt_instruction} : '';

        if ( $rc == 124 ) {
            $reason = 'handler_timeout';
        }

        if ( $mode eq 'lax' ) {
            AAPP::Logger::log_event( 'governance', 'check', {
                action   => $action,
                mode     => 'lax',
                decision => 'warn',
                id       => $pid,
                reason   => $reason,
            } );
            return ( RETURN_WARN, AAPP::Output::gate_warning_message( $action, $pid, $mode, $reason, $review_url, $prompt_instruction ) );
        }

        AAPP::Logger::log_event( 'governance', 'check', {
            action   => $action,
            mode     => $mode,
            decision => 'deny',
            id       => $pid,
            reason   => $reason,
        } );
        return ( RETURN_FAIL, AAPP::Output::gate_refusal_message( $action, $pid, $mode, $reason, $review_url, $prompt_instruction ) );
    }

    # Handler unset
    if ( $mode eq 'strict' ) {
        AAPP::Logger::log_event( 'governance', 'check', {
            action   => $action,
            mode     => 'strict',
            decision => 'deny',
            id       => $pid,
            reason   => 'missing_handler',
        } );
        return ( RETURN_FAIL, "[Governance] Strict governance mode requires a configured 'aapp.governanceHandler'." );
    }

    if ( $mode eq 'lax' ) {
        AAPP::Logger::log_event( 'governance', 'check', {
            action   => $action,
            mode     => 'lax',
            decision => 'allow',
            id       => $pid,
            reason   => 'unconfigured_handler',
        } );
        return ( RETURN_OK, '' );
    }

    # Internal hitl mode
    AAPP::Logger::log_event( 'governance', 'check', {
        action   => $action,
        mode     => 'hitl',
        decision => 'allow',
        id       => $pid,
        reason   => 'hitl_internal',
    } );
    return ( RETURN_OK, '' );
}

# Usage     : my ($rc, $message) = verify_amendment($group_id, $decision_num, $token, $heading)
# Purpose   : Pre-commit verification for group plan amendment decisions touching locked sections.
# Returns   : (RETURN_OK, '') when verified, or (RETURN_FAIL, $message).
sub verify_amendment
{
    my ( $group_id, $decision_num, $token, $heading ) = @_;
    my $mode    = governance_mode();
    my $handler = governance_handler();
    my $root    = AAPP::Paths::resolve()->{root} // '';

    if ( $handler ne '' ) {
        my $timeout = governance_timeout();
        my $ingress_json = AAPP::JSON::json_obj(
            protocol_version => AAPP::JSON::json_str($PROTOCOL_VERSION),
            event            => AAPP::JSON::json_str('amendment_gate'),
            action           => AAPP::JSON::json_str('verify_amendment'),
            id               => AAPP::JSON::json_str($group_id),
            plan_id          => AAPP::JSON::json_str($group_id),
            group_id         => AAPP::JSON::json_str($group_id),
            decision_num     => AAPP::JSON::json_num( int( $decision_num // 0 ) ),
            token            => AAPP::JSON::json_str( $token // '' ),
            heading          => AAPP::JSON::json_str( $heading // '' ),
            repo_root        => AAPP::JSON::json_str($root),
        );

        my %env = (
            AAPP_EVENT           => 'amendment_gate',
            AAPP_ACTION          => 'verify_amendment',
            AAPP_ID              => $group_id,
            AAPP_PLAN_ID         => $group_id,
            AAPP_GROUP_ID        => $group_id,
            AAPP_DECISION_NUM    => $decision_num // 0,
            AAPP_GOVERNANCE_MODE => $mode,
        );

        my ( $rc, $out, $err ) = AAPP::HookDispatcher::execute_with_watchdog( $timeout, $handler, [], $ingress_json, \%env );

        if ( $rc == 0 ) {
            AAPP::Logger::log_event( 'governance', 'check', {
                action   => 'verify_amendment',
                mode     => $mode,
                decision => 'allow',
                id       => $group_id,
                reason   => 'token_verified',
            } );
            return ( RETURN_OK, '' );
        }

        AAPP::Logger::log_event( 'governance', 'check', {
            action   => 'verify_amendment',
            mode     => $mode,
            decision => 'deny',
            id       => $group_id,
            reason   => 'token_rejected',
        } );
        return ( RETURN_FAIL, "[Governance] The governance handler (aapp.governanceHandler) rejected the amendment of $group_id." );
    }

    # Manual fallback: verified via ledger approval
    AAPP::Logger::log_event( 'governance', 'check', {
        action   => 'verify_amendment',
        mode     => $mode,
        decision => 'allow',
        id       => $group_id,
        reason   => 'ledger_approved',
    } );
    return ( RETURN_OK, '' );
}

1;
