package AAPP::Runner::Issue::Queue;

use strict;
use warnings;
use utf8;
use 5.026;

use AAPP::Constants qw(RETURN_OK RETURN_FAIL RETURN_ERROR);
use AAPP::CommitEngine   ();
use AAPP::Config         ();
use AAPP::HookDispatcher ();
use AAPP::Issue          ();
use AAPP::JSON           ();
use AAPP::Logger         ();
use AAPP::Runner         ();
use AAPP::Runner::Issue  ();
use AAPP::State          ();
use AAPP::Util           ();

# 'queue <num> [ urgent | low | remove ]'; `normal` moves a queued issue back to the Normal level.
our %SPEC = (
    verb    => 'issue queue',
    targets => [$AAPP::Runner::Issue::ISSUE],
    tokens  => [qw(urgent normal low remove)],
    texts   => 0,
);

# Usage     : AAPP::Runner::Issue::Queue->run($num, [urgent | normal | low | remove])
# Purpose   : 'aapp issue queue': a person queues an Incubated or Planned issue for work at a level, moves
#             it, or takes it off the queue. Where a tracker keeps the record, its queue is the queue:
#             the step must succeed there.
# Returns   : The result: the issue and its level ('' when taken off); a refusal on error.
sub run
{
    my ( $class, @args ) = @_;
    my ( $rc, $parsed ) = AAPP::Util::args_read( \%SPEC, @args );
    if ( $rc != RETURN_OK ) {
        return AAPP::Runner::refusal($parsed);
    }
    my @words = grep { $parsed->{tokens}{$_} } @{ $SPEC{tokens} };
    if ( @words > 1 ) {
        return AAPP::Runner::refusal("'@words': give one of urgent, low or remove; see 'aapp help issue'");
    }
    my %data;
    ( $rc, my $message ) = queue( $parsed->{targets}[0], $words[0] // 'normal', \%data );
    if ( $rc != RETURN_OK ) {
        return AAPP::Runner::refusal( $message, $rc );
    }
    return AAPP::Runner::Issue::result( $message, \%data );
}

# Usage     : my ($rc, $message) = queue($num, $word, \%data)
# Purpose   : The checks, the work queue line and its commit; %data gets id and level.
# Returns   : (RETURN_OK, $message); (RETURN_FAIL or RETURN_ERROR, $message).
sub queue
{
    my ( $num, $word, $data ) = @_;
    my ( $b_rc, $n ) = AAPP::IssueId::issue_id_body($num);
    if ( $b_rc != RETURN_OK ) {
        return ( RETURN_FAIL, $n );
    }
    my ( $remove, $lv ) = $word eq 'remove' ? ( 1, 'normal' ) : ( 0, $word );
    if ( AAPP::Issue::enter_offline($n) != RETURN_OK ) {
        return ( RETURN_ERROR, "#$n is staged offline and the offline ledgers were not found; nothing was queued." );
    }
    my $row = AAPP::Issue::issue_row($n);
    if ( !defined $row ) {
        return ( RETURN_FAIL, "#$n is not an active issue in ISSUES.md." );
    }
    if ( AAPP::Config::issue_state_for_cell( $row->{status} ) !~ /^(?:incubated|planned)$/ ) {
        return ( RETURN_FAIL, "#$n is neither Incubated nor Planned; it cannot be queued." );
    }
    my ( $step, $subject );
    if ($remove) {
        if ( !grep { $_ eq $n } AAPP::Issue::queue_ids() ) {
            return ( RETURN_FAIL, "#$n is not queued." );
        }
        ( $step, $subject ) = ( 'unqueue', "issue(queue): #$n unqueued" );
    } else {
        my $cur = AAPP::Issue::queue_level($n);
        if ( defined $cur && $cur eq $lv ) {
            return ( RETURN_FAIL, "#$n is already queued ($lv)." );
        }
        if ( grep { $_ eq $n } AAPP::Issue::queue_blocker_ids() ) {
            return ( RETURN_FAIL, "#$n is a plan blocker already; 'aapp issue fix next-blocker' takes it." );
        }
        $step    = 'queue';
        $subject = defined $cur ? "issue(queue): #$n moved to $lv" : "issue(queue): #$n queued ($lv)";
    }
    my $issue = AAPP::Issue::issue_payload($n) // '"id": ' . AAPP::JSON::json_str("#$n");
    if ( !$remove ) {
        $issue .= ', "priority": ' . AAPP::JSON::json_str($lv);
    }
    my $external = !$ENV{AAPP_LEDGER_OFFLINE} && AAPP::Issue::ledger_record_external();
    if ($external) {
        my $rc = AAPP::Issue::issue_provider( $step, $issue, AAPP_ISSUE_ID => "#$n" );
        if ( $rc != RETURN_OK || ( $AAPP::Issue::LAST{status} // '' ) ne 'ok' ) {
            my $why = $AAPP::Issue::LAST{message} || $AAPP::Issue::LAST{status} || 'no answer';
            return ( RETURN_FAIL, "The tracker keeps the record and did not take '$step' for #$n ($why); nothing changed." );
        }
    }
    if ($remove) {
        my ( $p_rc, $p_why ) = AAPP::Issue::roadmap_prune($n);
        if ( $p_rc != RETURN_OK ) {
            return ( RETURN_ERROR, $p_why );
        }
    } else {
        my ( $q_rc, $q_why ) = AAPP::Issue::roadmap_queue_add( $n, $row->{symptom}, $lv );
        if ( $q_rc != RETURN_OK ) {
            return ( RETURN_ERROR, "Could not write 📋 Queued in issues_road_map.md.\n   $q_why" );
        }
    }
    if ( $ENV{AAPP_LEDGER_OFFLINE} ) {
        AAPP::Issue::offline_commit("$subject, offline");
    } elsif ( !$external ) {
        my @paths = AAPP::Issue::ledger_commit_paths('roadmap');
        my ( $c_rc, $c_why ) = @paths ? AAPP::CommitEngine::plans_commit( $subject, @paths ) : ( RETURN_OK, '' );
        if ( $c_rc != RETURN_OK ) {
            return ( RETURN_ERROR, $c_why );
        }
        AAPP::Issue::issue_step( $step, $n, $issue );
    }
    %{$data} = ( id => "#$n", level => $remove ? '' : $lv );
    if ($remove) {
        AAPP::HookDispatcher::dispatch_hook( 'post-issue', '{"command": "issue", "event": "unqueue", "issue_id": ' . AAPP::JSON::json_str("#$n") . '}' );
        return ( RETURN_OK, "#$n is off the work queue." );
    }
    AAPP::HookDispatcher::dispatch_hook( 'post-issue', '{"command": "issue", "event": "queue", "issue_id": ' . AAPP::JSON::json_str("#$n")
        . ', "level": ' . AAPP::JSON::json_str($lv) . '}' );
    return ( RETURN_OK, "#$n is queued for work ($lv): 'aapp issue fix $n' (or 'next-blocker') may take it." );
}

1;
